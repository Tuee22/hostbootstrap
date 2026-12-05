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
--     ('discoverHostRegistryAuth') and forwarded over stdin
--     ('dockerAuthStdinWrapper') or an environment variable ('registryAuthEnvVar')
--     that the in-container binary consumes into a transient @DOCKER_CONFIG@
--     ('withForwardedRegistryAuth') removed when the action ends.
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
    dockerAuthStdinWrapper,
    withForwardedRegistryAuth,
    registryAuthLiftPlan,
    liftSubcommandWithAuth,
  )
where

import Control.Exception (SomeException)
import Control.Exception.Safe (bracket, try)
import qualified Data.Aeson as A
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import HostBootstrap.Ensure (runToolWithStdin)
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.HostTool (HostTool (Docker), toolCommandName)
import HostBootstrap.Lift
  ( SelfRef,
    LiftDispatch (DispatchTool),
    LiftLeaf (RawCmd),
    foldLeaf,
    liftSubcommand,
    shellQuoteArgs,
  )
import HostBootstrap.Lift.Context
  ( LiftContext,
    liftContextFromLayers,
    liftLayers,
    terminalContainer,
  )
import System.Directory
  ( doesFileExist,
    getHomeDirectory,
    removePathForcibly,
  )
#ifndef mingw32_HOST_OS
import System.Directory (getTemporaryDirectory)
#endif
import System.Environment (lookupEnv, setEnv, unsetEnv)
import System.Exit (ExitCode)
import System.FilePath ((</>))
#ifndef mingw32_HOST_OS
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

-- | Wrap a POSIX-@sh@ command so it pulls with a forwarded credential read from
-- @stdin@: materialise a throwaway @DOCKER_CONFIG@ from the piped payload, run the
-- inner command with it, and remove it on exit (even on failure, via @trap@).
-- Pure — the secret is /not/ in the returned string; the caller pipes it on
-- @stdin@. With an empty @stdin@ (no host login) the config is empty and Docker
-- pulls anonymously, so this wrapper is safe to apply unconditionally.
--
-- This is the VM-boundary forwarding seam: a raw in-VM @docker build@/@docker
-- pull@ is wrapped here and the host pipes 'registryConfigPayload' to it.
dockerAuthStdinWrapper :: String -> String
dockerAuthStdinWrapper inner =
  "__hbcfg=$(mktemp -d); trap 'rm -rf \"$__hbcfg\"' EXIT; "
    ++ "cat > \"$__hbcfg/config.json\"; export DOCKER_CONFIG=\"$__hbcfg\"; "
    ++ inner

-- | Describe the supported VM-to-container registry-auth lift without accepting
-- or exposing a credential. Only the stable environment-variable name appears
-- in the nested @docker run@ argv; the opaque payload is supplied later on
-- @stdin@ by 'liftSubcommandWithAuth'. Unsupported context shapes have no plan.
registryAuthLiftPlan :: LiftContext -> [String] -> Maybe (HostTool, [String])
registryAuthLiftPlan context subcommand =
  case (liftLayers context, terminalContainer context, subcommand) of
    ([provider, container], Just _, innerExe : innerArgs) -> do
      containerContext <- either (const Nothing) Just (liftContextFromLayers [container])
      providerContext <- either (const Nothing) Just (liftContextFromLayers [provider])
      -- The fold owns both crossings. Registry inserts only the credential
      -- policy between them: read stdin in the provider before Docker starts.
      DispatchTool Docker containerArgs <-
        pure (foldLeaf containerContext (RawCmd innerExe innerArgs))
      let script =
            "export "
              ++ registryAuthEnvVar
              ++ "=\"$(cat)\"; exec "
              ++ shellQuoteArgs (toolCommandName Docker : containerArgs)
      case foldLeaf providerContext (RawCmd "bash" ["-lc", script]) of
        DispatchTool tool args | tool /= Docker -> Just (tool, args)
        _ -> Nothing
    _ -> Nothing

-- | Execute a registry-aware lift planned by 'registryAuthLiftPlan'. The pure
-- plan contains only the stable environment-variable name; the opaque payload
-- remains on @stdin@ at this effect seam.
liftSubcommandWithAuth ::
  HostConfig ->
  Maybe RegistryAuth ->
  SelfRef ->
  LiftContext ->
  [String] ->
  IO (Either String (ExitCode, String, String))
liftSubcommandWithAuth cfg Nothing self context subcommand =
  liftSubcommand cfg self context subcommand
liftSubcommandWithAuth cfg (Just auth) self context subcommand =
  case registryAuthLiftPlan context subcommand of
    Just (tool, args) ->
      runToolWithStdin cfg tool args (T.unpack (registryConfigPayload auth))
    Nothing -> liftSubcommand cfg self context subcommand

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
  bracket acquireDir removePathForcibly $ \dir -> do
    BS.writeFile (dir </> "config.json") (TE.encodeUtf8 payload)
    bracket (activate dir) restore (const action)
  where
    acquireDir = do
#ifdef mingw32_HOST_OS
      -- This branch materialises the transient DOCKER_CONFIG on the frame that
      -- *consumes* a forwarded credential — which is always the in-VM /Linux/
      -- container binary, never the Windows metal host. On Windows the host only
      -- *discovers* the credential and pipes it over stdin ('dockerAuthStdinWrapper',
      -- which runs in the WSL2 Linux shell); it never sets HOSTBOOTSTRAP_REGISTRY_AUTH
      -- for itself, so 'withForwardedRegistryAuth' is a no-op there and this code is
      -- unreachable. If it ever fires on Windows the env var was set in the wrong frame.
      fail "withForwardedRegistryAuth: the ephemeral DOCKER_CONFIG is only consumed inside the in-VM Linux container, never on the Windows metal host (which forwards over stdin); HOSTBOOTSTRAP_REGISTRY_AUTH must not be set on a Windows frame"
#else
      base <- getTemporaryDirectory
      mkdtemp (base </> "hb-registry-")
#endif
    activate dir = do
      previous <- lookupEnv "DOCKER_CONFIG"
      setEnv "DOCKER_CONFIG" dir
      -- Drop the forwarded secret from the environment so it is not re-exported
      -- to grandchildren or visible for longer than the pull needs it.
      unsetEnv registryAuthEnvVar
      pure previous
    restore previous = maybe (unsetEnv "DOCKER_CONFIG") (setEnv "DOCKER_CONFIG") previous
