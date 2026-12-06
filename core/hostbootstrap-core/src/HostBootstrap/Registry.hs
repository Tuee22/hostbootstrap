{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE CPP #-}

-- | Docker Hub registry credentials as an /effect-only/ capability that the library
-- never writes into Dhall, a @show@-based log, or a generated artifact.
--
-- The composition model (see @development_plan_standards.md § U@) says every
-- project binary at every level knows where it sits in the lift chain. Pulling an
-- image from Docker Hub from inside a nested context hits Docker Hub's
-- unauthenticated rate limit, so the host's Docker Hub login is /forwarded/ down the
-- lift. What the type guarantees, and no more:
--
--   * 'RegistryAuth' has a hidden constructor, a redacted 'Show', and no
--     @FromDhall@\/@ToDhall@ or JSON instance, so the library itself never puts it in
--     a @\<project\>.dhall@, a @show@-based log, or a generated file.
--   * 'registryConfigPayload' returns the raw bytes; a caller holding them can log or
--     persist them, and nothing here prevents that.
--   * It is discovered at run time from the host's own Docker config
--     ('discoverHostRegistryAuth') and passed over standard input to the binary's
--     typed Docker operation. That operation gives the Docker child an ephemeral
--     config for pulls and builds, or forwards it through 'registryAuthEnvVar'.
--     The container binary consumes that variable through 'withForwardedRegistryAuth'.
--
-- The payload is the minimal @config.json@ holding only Docker Hub entries with an
-- inline credential. When the host is not logged in, discovery yields 'Nothing' and
-- every caller degrades to anonymous pulls.
module HostBootstrap.Registry
  ( -- * The opaque credential
    RegistryAuth,
    registryConfigPayload,

    -- * Discovery (host-only)
    discoverHostRegistryAuth,
    dockerHubAuthFromConfig,

    -- * Ephemeral forwarding
    registryAuthEnvVar,
    RegistryDockerOperation (RegistryDockerBuild, RegistryDockerPull),
    registryDockerInVM,
    runRegistryDockerEntry,
    registryDockerForwardEnvironment,
    registryHandoffArgument,
    writeRegistryHandoffAuth,
    withRegistryHandoffAuth,
    withForwardedRegistryAuth,
    registryAuthLiftPlan,
    liftSubcommandWithAuth,
    liftSubcommandWithAuthWith,
  )
where

import Control.Exception (SomeException)
import Control.Monad (when)
import Data.Bifunctor (first)
import Control.Exception.Safe (bracket, try)
import qualified Data.Aeson as A
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as BL
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import HostBootstrap.Effect.Interpreter (interpretHostCommand)
import HostBootstrap.Effect.Run (
    CapturedRun (..),
    capturedTriple,
    renderRunFailure,
    runCapturedWithEnvironment,
 )
import HostBootstrap.Effect.Vocabulary (HostCommand, hostCommand, withCommandStdin)
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.HostTool (HostTool (Docker), absExePath, discover, toolCommandName)
import HostBootstrap.Lift (
    LiftDispatch (DispatchTool),
    LiftLeaf (RawCmd, SelfSub),
    SelfRef,
    foldLeaf,
    liftLeaf,
    liftLeafWithStdin,
    liftLeafWithStdinWith,
 )
import HostBootstrap.Lift.Context (
    ContainerLift (clConfigDelivery, clExtraArgs),
    LiftContext,
    LiftLayer (ViaContainer),
    liftContextFromLayers,
    liftLayers,
 )
import System.Directory
  ( doesFileExist,
    getHomeDirectory,
    removePathForcibly,
  )
#ifndef mingw32_HOST_OS
import System.Directory (getTemporaryDirectory)
#endif
import System.Environment (getEnvironment, lookupEnv, setEnv, unsetEnv)
import System.Exit (ExitCode, die, exitWith)
import System.FilePath ((</>))
import System.IO (Handle, hFlush, hPutStr, hSetBinaryMode, stderr, stdin, stdout)
#ifndef mingw32_HOST_OS
import System.Posix.IO.ByteString (fdRead, stdInput)
import System.Posix.Temp (mkdtemp)
#endif

-- | An opaque Docker Hub credential: a minimal @config.json@ carrying only the
-- Docker Hub auth entries. The constructor is intentionally /not/ exported, there
-- is no @FromDhall@/@ToDhall@ instance, and 'Show' is redacted, so the library
-- never writes the secret into Dhall, a @show@-based log, or a generated artifact.
-- 'registryConfigPayload' hands out the raw bytes, so a caller can still leak them.
newtype RegistryAuth = RegistryAuth Text

-- | Redacted: a 'RegistryAuth' never prints its payload (so it is safe in any
-- @show@-based log or error path).
instance Show RegistryAuth where
  show _ = "RegistryAuth <redacted>"

-- | The minimal @config.json@ payload (Docker Hub auths only) this credential
-- forwards. The only accessor; used by the ephemeral-forwarding seams below.
registryConfigPayload :: RegistryAuth -> Text
registryConfigPayload (RegistryAuth payload) = payload

-- | The environment variable a parent uses to forward the credential into a
-- container. It carries the minimal @config.json@ for the duration of the
-- container only; 'withForwardedRegistryAuth' consumes it into a transient
-- @DOCKER_CONFIG@ and it is never persisted.
registryAuthEnvVar :: String
registryAuthEnvVar = "HOSTBOOTSTRAP_REGISTRY_AUTH"

-- | Docker Hub registry keys in a @config.json@ @auths@ map: exactly
-- @index.docker.io/v1@, @index.docker.io@, @docker.io@, and
-- @registry-1.docker.io@, after dropping an @https:\/\/@ or @http:\/\/@ prefix and
-- a trailing @\/@ and lowercasing. Any other key (a private registry, a local
-- Harbor, a host merely containing @docker.io@) stays out of the forwarded payload.
isDockerHubKey :: K.Key -> Bool
isDockerHubKey k = normalised `elem` hubNames
  where
    lowered = T.toLower (T.pack (K.toString k))
    noScheme = maybe lowered id (T.stripPrefix "https://" lowered `orElse` T.stripPrefix "http://" lowered)
    normalised = T.dropWhileEnd (== '/') noScheme
    orElse (Just a) _ = Just a
    orElse Nothing b = b
    hubNames = ["index.docker.io/v1", "index.docker.io", "docker.io", "registry-1.docker.io"]

-- | Parse a Docker @config.json@ and project out a minimal config holding only
-- the Docker Hub auth entries. Pure, so the projection is unit-tested. Yields
-- 'Nothing' when the bytes do not parse, carry no @auths@, or carry no Docker Hub
-- entry (e.g. the host is logged in only to other registries, or uses a
-- credential store with no inline token).
dockerHubAuthFromConfig :: BL.ByteString -> Maybe RegistryAuth
dockerHubAuthFromConfig raw = do
  value <- A.decode raw
  object <- asObject value
  auths <- KM.lookup "auths" object >>= asObject
  let hub = KM.filterWithKey (\k v -> isDockerHubKey k && hasInlineCredential v) auths
  if KM.null hub
    then Nothing
    else
      Just . RegistryAuth . TE.decodeUtf8 . BL.toStrict $
        A.encode (A.Object (KM.singleton "auths" (A.Object hub)))
  where
    asObject (A.Object o) = Just o
    asObject _ = Nothing
    -- A Docker Hub entry authenticates only if it carries an inline token. A bare
    -- @{}@ (the Docker Desktop credential-store default) keeps its token in the OS
    -- keychain, not here, so forwarding it would authenticate anonymously — treat
    -- it as "not logged in" ('Nothing') rather than a usable credential.
    hasInlineCredential (A.Object o) =
      nonEmptyText (KM.lookup "auth" o) || nonEmptyText (KM.lookup "identitytoken" o)
    hasInlineCredential _ = False
    nonEmptyText (Just (A.String s)) = not (T.null s)
    nonEmptyText _ = False

-- | Discover the host's Docker Hub credential, if the host is logged in. Reads
-- @$DOCKER_CONFIG/config.json@ (or @~\/.docker\/config.json@) — the host is where
-- the credential legitimately lives. Any failure (no file, no Docker Hub entry,
-- unreadable) yields 'Nothing', and callers fall back to anonymous pulls. This is
-- the only place the credential is read, and only ever on the host.
discoverHostRegistryAuth :: IO (Maybe RegistryAuth)
discoverHostRegistryAuth = do
  path <- dockerConfigPath
  exists <- doesFileExist path
  if not exists
    then pure Nothing
    else do
      readResult <- try (BL.readFile path) :: IO (Either SomeException BL.ByteString)
      pure $ case readResult of
        Left _ -> Nothing
        Right bytes -> dockerHubAuthFromConfig bytes

-- | The host Docker config path: @$DOCKER_CONFIG/config.json@ when set, else
-- @~\/.docker\/config.json@.
dockerConfigPath :: IO FilePath
dockerConfigPath = do
  override <- lookupEnv "DOCKER_CONFIG"
  case override of
    Just dir | not (null dir) -> pure (dir </> "config.json")
    _ -> do
      home <- getHomeDirectory
      pure (home </> ".docker" </> "config.json")

-- | The Docker operations the binary can run with a forwarded credential.
-- Container dispatch comes from the lift fold, while callers can describe builds and pulls.
data RegistryDockerOperation
  = RegistryDockerRun [String]
  | RegistryDockerBuild [String]
  | RegistryDockerPull String

registryDockerArguments :: RegistryDockerOperation -> [String]
registryDockerArguments (RegistryDockerRun args) = "run" : args
registryDockerArguments (RegistryDockerBuild args) = "build" : args
registryDockerArguments (RegistryDockerPull image) = ["pull", image]

registryDockerEntryMarker :: String
registryDockerEntryMarker = "--hostbootstrap-registry-docker"

registryDockerLeaf :: SelfRef -> RegistryDockerOperation -> LiftLeaf
registryDockerLeaf self operation =
  SelfSub self (registryDockerEntryMarker : registryDockerArguments operation)

-- | Build or pull in the provider frame. The guest binary is already installed
-- at the provider path in 'SelfRef'. Only its measured Docker child receives the
-- temporary credential configuration.
registryDockerInVM ::
  HostConfig ->
  Maybe RegistryAuth ->
  SelfRef ->
  LiftContext ->
  RegistryDockerOperation ->
  IO (Either String (ExitCode, String, String))
registryDockerInVM cfg auth self context operation = case auth of
  Nothing -> liftLeaf cfg context (RawCmd (toolCommandName Docker) (registryDockerArguments operation))
  Just credential ->
    liftLeafWithStdin cfg context (registryDockerLeaf self operation) (T.unpack (registryConfigPayload credential))

-- | Describe the authenticated provider-to-container launch. The container's
-- ordinary lift supplies the Docker arguments and the provider's lift supplies
-- the binary path. A configuration delivery needs standard input itself.
registryAuthLiftPlan :: SelfRef -> LiftContext -> [String] -> Maybe (HostTool, [String])
registryAuthLiftPlan self context subcommand = case (liftLayers context, subcommand) of
  ([provider, ViaContainer container], _ : _)
    | Nothing <- clConfigDelivery container -> do
        let forwarding = container{clExtraArgs = clExtraArgs container <> ["-e", registryAuthEnvVar]}
        containerContext <- either (const Nothing) Just (liftContextFromLayers [ViaContainer forwarding])
        providerContext <- either (const Nothing) Just (liftContextFromLayers [provider])
        DispatchTool Docker ("run" : containerArgs) <-
          pure (foldLeaf containerContext (SelfSub self subcommand))
        case foldLeaf providerContext (registryDockerLeaf self (RegistryDockerRun containerArgs)) of
          DispatchTool tool args | tool /= Docker -> Just (tool, args)
          _ -> Nothing
  _ -> Nothing

-- | Run the registry-aware lift through the shared described-command interpreter.
liftSubcommandWithAuth ::
  HostConfig ->
  Maybe RegistryAuth ->
  SelfRef ->
  LiftContext ->
  [String] ->
  IO (Either String (ExitCode, String, String))
liftSubcommandWithAuth cfg = liftSubcommandWithAuthWith (interpretHostCommand cfg)

-- | Interpret the same lift with an explicit runner.
liftSubcommandWithAuthWith ::
  (HostCommand -> IO (Either String CapturedRun)) ->
  Maybe RegistryAuth ->
  SelfRef ->
  LiftContext ->
  [String] ->
  IO (Either String (ExitCode, String, String))
liftSubcommandWithAuthWith run auth self context subcommand =
  case (auth, registryAuthLiftPlan self context subcommand) of
    (Just credential, Just (tool, arguments)) ->
      fmap capturedTriple <$> run (withCommandStdin (T.unpack (registryConfigPayload credential)) (hostCommand tool arguments))
    _ -> liftLeafWithStdinWith run context (SelfSub self subcommand) ""

-- | The child-only environment used to forward the Docker Hub payload to a
-- container. Docker reads the value named by its name-only environment option.
registryDockerForwardEnvironment :: RegistryAuth -> IO [(String, String)]
registryDockerForwardEnvironment credential =
  replaceEnv registryAuthEnvVar (T.unpack (registryConfigPayload credential)) <$> getEnvironment

replaceEnv :: String -> String -> [(String, String)] -> [(String, String)]
replaceEnv name value environment = (name, value) : filter ((/= name) . fst) environment

-- | Dispatch the binary's private stdin credential operation.
runRegistryDockerEntry :: [String] -> Maybe (IO ())
runRegistryDockerEntry (marker : args)
  | marker == registryDockerEntryMarker =
      Just $ do
        operation <- case args of
          "run" : firstArg : rest -> pure (RegistryDockerRun (firstArg : rest))
          "build" : firstArg : rest -> pure (RegistryDockerBuild (firstArg : rest))
          ["pull", image] -> pure (RegistryDockerPull image)
          _ -> die "registry Docker operation: expected a run, build, or pull"
        hSetBinaryMode stdin True
        payload <- BS.hGet stdin (maximumRegistryAuthBytes + 1)
        when (BS.length payload > maximumRegistryAuthBytes) (die "registry Docker operation: credential exceeds its size bound")
        credential <- either die pure (decodeRegistryAuth payload)
        executable <- discover Docker >>= maybe (die "registry Docker operation: Docker is unavailable") (pure . absExePath)
        let runDocker environment =
              first renderRunFailure <$> runCapturedWithEnvironment (Just environment) executable (registryDockerArguments operation) ""
        result <- case operation of
          RegistryDockerRun _ -> registryDockerForwardEnvironment credential >>= runDocker
          _ -> withRegistryConfigDirectory (registryConfigPayload credential) $ \directory -> do
            environment <- filter ((/= registryAuthEnvVar) . fst) <$> getEnvironment
            runDocker (replaceEnv "DOCKER_CONFIG" directory environment)
        CapturedRun code output diagnostic <- either die pure result
        hPutStr stdout output
        hPutStr stderr diagnostic
        exitWith code
runRegistryDockerEntry _ = Nothing

maximumRegistryAuthBytes :: Int
maximumRegistryAuthBytes = 1024 * 1024

decodeRegistryAuth :: BS.ByteString -> Either String RegistryAuth
decodeRegistryAuth payload =
  maybe (Left "registry operation: invalid Docker Hub credential") Right (dockerHubAuthFromConfig (BL.fromStrict payload))

-- | Select the credential prelude on a provider frame's private lifecycle pipe.
registryHandoffArgument :: String
registryHandoffArgument = "--hostbootstrap-lifecycle-registry-auth"

-- | Write one bounded credential before the provider starts its handoff exchange.
writeRegistryHandoffAuth :: Handle -> RegistryAuth -> IO ()
writeRegistryHandoffAuth pipe credential = do
  let payload = TE.encodeUtf8 (registryConfigPayload credential)
      size = BS.length payload
  when (size > maximumRegistryAuthBytes) (ioError (userError "registry handoff: credential exceeds its size bound"))
  hSetBinaryMode pipe True
  BL.hPut pipe (Builder.toLazyByteString (Builder.word32BE (fromIntegral size) <> Builder.byteString payload))
  hFlush pipe

-- | Consume the provider prelude, then make its credential available to that
-- frame's nested launches and enable the frame's own Docker pulls.
withRegistryHandoffAuth :: (RegistryAuth -> IO a) -> IO a
#ifdef mingw32_HOST_OS
withRegistryHandoffAuth _ =
  die "registry handoff: the credential is consumed inside the Linux guest"
#else
withRegistryHandoffAuth use = do
  header <- readCredentialInput 4
  when (BS.length header /= 4) (die "registry handoff: incomplete credential size")
  let size = BS.foldl' (\total byte -> total * 256 + toInteger byte) 0 header
  when (size == 0 || size > toInteger maximumRegistryAuthBytes) (die "registry handoff: invalid credential size")
  payload <- readCredentialInput (fromInteger size)
  when (BS.length payload /= fromInteger size) (die "registry handoff: incomplete credential")
  credential <- either die pure (decodeRegistryAuth payload)
  withEphemeralDockerConfig (registryConfigPayload credential) (use credential)

-- Read from the descriptor before the handoff takes ownership of the Handle.
-- Each read stops at the remaining credential length, leaving the offer in the pipe.
readCredentialInput :: Int -> IO BS.ByteString
readCredentialInput size = go size []
  where
    go 0 chunks = pure (BS.concat (reverse chunks))
    go remaining chunks = do
      chunk <- fdRead stdInput (fromIntegral remaining)
      if BS.null chunk
        then pure (BS.concat (reverse chunks))
        else go (remaining - BS.length chunk) (chunk : chunks)
#endif

-- | Run an action with the forwarded Docker Hub credential active for any Docker
-- pulls the action triggers. Reads 'registryAuthEnvVar' (set by a parent that
-- forwarded the credential into this container); when present it writes the
-- minimal @config.json@ into a transient @mkdtemp@ directory, points
-- @DOCKER_CONFIG@ at it for the duration, and removes it afterwards (via
-- 'bracket', so the credential never outlives the action). When the variable is
-- absent (the normal host case, or no host login) it is a no-op and pulls remain
-- anonymous.
--
-- This is the in-container side of forwarding: the in-container binary calls this
-- once at startup so its nested @kind@/@docker@ pulls authenticate without the
-- credential ever being written to a persisted file.
withForwardedRegistryAuth :: IO a -> IO a
withForwardedRegistryAuth action = do
  forwarded <- lookupEnv registryAuthEnvVar
  case forwarded of
    Just payload | not (null payload) -> withEphemeralDockerConfig (T.pack payload) action
    _ -> action

-- | Materialise a throwaway @DOCKER_CONFIG@ directory from the payload, point the
-- process at it, run the action, then scrub the directory and restore the
-- environment — whatever happens.
withEphemeralDockerConfig :: Text -> IO a -> IO a
withEphemeralDockerConfig payload action =
  withRegistryConfigDirectory payload $ \directory ->
    bracket (activate directory) restore (const action)
  where
    activate directory = do
      previous <- lookupEnv "DOCKER_CONFIG"
      setEnv "DOCKER_CONFIG" directory
      unsetEnv registryAuthEnvVar
      pure previous
    restore previous = maybe (unsetEnv "DOCKER_CONFIG") (setEnv "DOCKER_CONFIG") previous

withRegistryConfigDirectory :: Text -> (FilePath -> IO a) -> IO a
withRegistryConfigDirectory payload use =
  bracket acquireDir removePathForcibly $ \directory -> do
    BS.writeFile (directory </> "config.json") (TE.encodeUtf8 payload)
    use directory
  where
    acquireDir = do
#ifdef mingw32_HOST_OS
      fail "registry Docker operation: the forwarded configuration is consumed inside the Linux guest"
#else
      base <- getTemporaryDirectory
      mkdtemp (base </> "hb-registry-")
#endif
