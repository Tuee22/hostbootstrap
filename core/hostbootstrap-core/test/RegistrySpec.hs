{-# LANGUAGE OverloadedStrings #-}

{- | Docker Hub credential selection, ephemeral consumption, and the exact
provider dispatch of the private binary operation.
-}
module RegistrySpec (tests, registryDockerProbeVariable, runRegistryDockerProbe) where

import Control.Exception (SomeException, finally, throwIO, try)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.Char (isAlphaNum, toUpper)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isPrefixOf)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Effect (CapturedRun (..), HostCommand (commandArguments))
import HostBootstrap.Effect.Run (RunFailure, runCapturedWithEnvironment)
import HostBootstrap.HostTool (HostTool (Incus, Lima, Wsl))
import HostBootstrap.Lift (
    ConfigDelivery (..),
    ContainerLift (..),
    ContainerPlacement (ProviderGuestContainer),
    InVMSelfPath (InVMSelfPath),
    IncusVM (..),
    LiftDispatch (..),
    LiftLeaf (SelfSub),
    LimaVM (..),
    LocalSelfPath (LocalSelfPath),
    Wsl2VM (..),
    blobHeadLeaf,
    blobUploadFinishLeaf,
    blobUploadPatchLeaf,
    blobUploadSessionLeaf,
    foldLeaf,
    inContainer,
    inLimaVM,
    inVM,
    inWsl2VM,
    liftLeafWithStdinWith,
    localContext,
    mkSelfRef,
 )
import HostBootstrap.Lift.Context (emptyVMStack, vmContext)
import HostBootstrap.Registry (
    discoverHostRegistryAuth,
    dockerHubAuthFromConfig,
    liftSubcommandWithAuthWith,
    registryAuthEnvVar,
    registryAuthLiftPlan,
    registryConfigPayload,
    withForwardedRegistryAuth,
 )
import qualified RecursiveLifecycleSpec
import qualified SourceGuard
import System.Directory (
    copyFile,
    copyPermissions,
    createDirectory,
    doesDirectoryExist,
    doesFileExist,
    getCurrentDirectory,
    getTemporaryDirectory,
    listDirectory,
 )
import System.Environment (getExecutablePath, lookupEnv, setEnv, unsetEnv)
import System.Exit (ExitCode (ExitFailure, ExitSuccess))
import System.FilePath (takeExtension, (</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)

-- A host config.json logged in to Docker Hub AND a private registry. The Docker
-- Hub secrets are the only ones that should ever be forwarded.
multiRegistryConfig :: BL.ByteString
multiRegistryConfig =
    BL.concat
        [ "{\"auths\":{"
        , "\"https://index.docker.io/v1/\":{\"auth\":\"ZG9ja2VyOnB1bGw=\",\"identitytoken\":\"HUB-IDENTITY-TOKEN\"},"
        , "\"localhost:30002\":{\"auth\":\"cHJpdmF0ZTpzZWNyZXQ=\"}"
        , "}}"
        ]

has :: T.Text -> T.Text -> Bool
has = T.isInfixOf

hasStr :: T.Text -> String -> Bool
hasStr needle haystack = T.isInfixOf needle (T.pack haystack)

present :: BL.ByteString -> Bool
present = maybe False (const True) . dockerHubAuthFromConfig

authContainer :: ContainerLift
authContainer =
    ContainerLift
        { clImage = "demo:local"
        , clPlacement = ProviderGuestContainer
        , clMounts = []
        , clExtraArgs = []
        , clRemoveAfter = True
        , clConfigDelivery = Nothing
        }

authSubcommand :: [String]
authSubcommand = ["project", "up"]

binaryForwardArguments :: [String]
binaryForwardArguments =
    [ "/usr/local/bin/hostbootstrap-registry-spec"
    , "--hostbootstrap-registry-docker"
    , "run"
    , "--rm"
    , "-e"
    , "HOSTBOOTSTRAP_REGISTRY_AUTH"
    , "demo:local"
    , "project"
    , "up"
    ]

hubCases :: TestTree
hubCases =
    testGroup
        "Docker Hub key selection and credential lifecycle"
        [ testCase "each exact Hub spelling is selected" $
            mapM_
                (\k -> present (hubConfig k "{\"auth\":\"eA==\"}") @?= True)
                ["https://index.docker.io/v1/", "index.docker.io", "docker.io", "registry-1.docker.io", "HTTP://Docker.IO/"]
        , testCase "non-credential and look-alike entries are not selected" $ do
            present "{\"auths\":{\"https://index.docker.io/v1/\":{}}}" @?= False
            present (hubConfig "docker.io" "{\"auth\":\"\"}") @?= False
            present (hubConfig "docker.io.mirror.corp:5000" "{\"auth\":\"eA==\"}") @?= False
            present (hubConfig "harbor.docker.io.corp.example" "{\"auth\":\"eA==\"}") @?= False
        , testCase "a throwing action sees the payload and leaves nothing behind" $ do
            tmp <- getTemporaryDirectory
            before <- hbDirs tmp
            seen <- newIORef Nothing
            setEnv "DOCKER_CONFIG" "/prev"
            setEnv "HOSTBOOTSTRAP_REGISTRY_AUTH" "{\"auths\":{\"docker.io\":{\"auth\":\"\233\"}}}"
            r <-
                try
                    ( withForwardedRegistryAuth $ do
                        auth <- lookupEnv "HOSTBOOTSTRAP_REGISTRY_AUTH"
                        Just dir <- lookupEnv "DOCKER_CONFIG"
                        bytes <- BS.readFile (dir </> "config.json")
                        writeIORef seen (Just (auth, dir, bytes))
                        throwIO (userError "boom")
                    ) ::
                    IO (Either SomeException ())
            (case r of Left _ -> True; Right _ -> False) @?= True
            Just (auth, dir, bytes) <- readIORef seen
            auth @?= Nothing
            bytes @?= TE.encodeUtf8 "{\"auths\":{\"docker.io\":{\"auth\":\"\233\"}}}"
            lookupEnv "DOCKER_CONFIG" >>= (@?= Just "/prev")
            doesDirectoryExist dir >>= (@?= False)
            hbDirs tmp >>= (@?= before)
            unsetEnv "DOCKER_CONFIG"
        , testCase "an unset DOCKER_CONFIG is unset again afterwards" $ do
            unsetEnv "DOCKER_CONFIG"
            setEnv "HOSTBOOTSTRAP_REGISTRY_AUTH" "{}"
            withForwardedRegistryAuth (pure ())
            lookupEnv "DOCKER_CONFIG" >>= (@?= Nothing)
            unsetEnv "HOSTBOOTSTRAP_REGISTRY_AUTH"
        , testCase "discovery reads a valid config and refuses absent or directory config" $
            withSystemTempDirectory "hb-discover" $ \d -> do
                setEnv "DOCKER_CONFIG" d
                ( do
                        discoverHostRegistryAuth >>= (\a -> fmap registryConfigPayload a @?= Nothing)
                        createDirectory (d </> "config.json")
                        discoverHostRegistryAuth >>= (\a -> fmap registryConfigPayload a @?= Nothing)
                        BS.writeFile (d </> "x.json") "{}"
                    )
                    `finally` unsetEnv "DOCKER_CONFIG"
        , testCase "discovery yields a valid Hub config" $
            withSystemTempDirectory "hb-discover" $ \d -> do
                BS.writeFile (d </> "config.json") (BS.pack (map (fromIntegral . fromEnum) (BL.unpack (hubConfig "docker.io" "{\"auth\":\"eA==\"}"))))
                setEnv "DOCKER_CONFIG" d
                (discoverHostRegistryAuth >>= (\a -> fmap (const ()) a @?= Just ())) `finally` unsetEnv "DOCKER_CONFIG"
        ]
  where
    hbDirs tmp = filter ("hb-registry-" `isPrefixOf`) <$> listDirectory tmp
    hubConfig k v = BL.pack ("{\"auths\":{\"" <> k <> "\":" <> v <> "}}")

registryDockerProbeVariable :: String
registryDockerProbeVariable = "HOSTBOOTSTRAP_TEST_REGISTRY_DOCKER"

runRegistryDockerProbe :: [String] -> IO ()
runRegistryDockerProbe arguments = do
    payload <- lookupEnv registryAuthEnvVar
    config <- lookupEnv "DOCKER_CONFIG"
    contents <- case config of
        Nothing -> pure Nothing
        Just directory -> do
            let path = directory </> "config.json"
            configExists <- doesFileExist path
            if configExists then Just <$> readFile' path else pure Nothing
    input <- getContents
    print (arguments, payload, config, contents, input)

registryEntryCases :: TestTree
registryEntryCases =
    testGroup
        "private registry Docker entry"
        [ testCase "the Docker run child receives the forwarded value and empty input" $
            withRegistryDockerProbe $ \previous payload invoke -> do
                let arguments = ["run", "--rm", "-e", registryAuthEnvVar, "demo:local", "project", "up"]
                result <- invoke arguments
                let expected = show (arguments, Just payload, Just previous, Nothing :: Maybe String, "" :: String)
                result @?= Right (CapturedRun ExitSuccess (expected <> "\n") "")
        , testCase "the pull child reads a temporary configuration and cleanup removes it" $
            withRegistryDockerProbe $ \previous payload invoke -> do
                let arguments = ["pull", "demo:local"]
                result <- invoke arguments
                if os == "mingw32"
                    then case result of
                        Right (CapturedRun (ExitFailure _) "" diagnostic) ->
                            assertBool diagnostic (hasStr "configuration is consumed inside the Linux guest" diagnostic)
                        _ -> assertFailure "expected the native Windows registry entry to refuse guest config consumption"
                    else case result of
                        Right (CapturedRun ExitSuccess output "") ->
                            case readMaybe output of
                                Just (sent, auth, Just directory, config, input) -> do
                                    sent @?= arguments
                                    (auth :: Maybe String) @?= Nothing
                                    config @?= Just payload
                                    (input :: String) @?= ""
                                    assertBool "the Docker child uses a new config directory" (directory /= previous)
                                    doesDirectoryExist directory >>= (@?= False)
                                _ -> assertFailure "the Docker child did not report its configuration"
                        _ -> assertFailure "the registry pull entry did not complete"
        ]

withRegistryDockerProbe ::
    (FilePath -> String -> ([String] -> IO (Either RunFailure CapturedRun)) -> IO ()) -> IO ()
withRegistryDockerProbe use =
    withSystemTempDirectory "hb-registry-entry" $ \directory -> do
        executable <- getExecutablePath
        let docker = directory </> ("docker" <> takeExtension executable)
            previous = directory </> "previous"
        copyFile executable docker
        copyPermissions executable docker
        createDirectory previous
        environment <-
            RecursiveLifecycleSpec.fixtureToolEnvironment
                directory
                [(registryDockerProbeVariable, "1"), ("DOCKER_CONFIG", previous)]
        auth <- maybe (assertFailure "the Docker Hub fixture is absent") pure (dockerHubAuthFromConfig multiRegistryConfig)
        let payload = T.unpack (registryConfigPayload auth)
            scoped = filter ((/= registryAuthEnvVar) . map toUpper . fst) environment
            invoke arguments =
                runCapturedWithEnvironment (Just scoped) executable ("--hostbootstrap-registry-docker" : arguments) payload
        use previous payload invoke

tests :: TestTree
tests =
    testGroup
        "RegistrySpec"
        [ hubCases
        , registryEntryCases
        , testCase "the ordinary lifecycle route omits forwarding for an anonymous host" $
            RecursiveLifecycleSpec.registryCredentialRouteCase Nothing
        , testCase "the host credential crosses the provider and reaches the container launch" $ do
            credential <- maybe (assertFailure "the Docker Hub fixture is absent") pure (dockerHubAuthFromConfig multiRegistryConfig)
            RecursiveLifecycleSpec.registryCredentialRouteCase
                (Just (BL.unpack multiRegistryConfig, T.unpack (registryConfigPayload credential)))
        , testGroup
            "dockerHubAuthFromConfig projects out only the Docker Hub auth"
            [ testCase "keeps the index.docker.io entry and its token" $ do
                let payload = fmap registryConfigPayload (dockerHubAuthFromConfig multiRegistryConfig)
                assertBool "payload present" (payload /= Nothing)
                assertBool "carries the Docker Hub registry key" (maybe False (has "index.docker.io") payload)
                assertBool "carries the Docker Hub auth value" (maybe False (has "ZG9ja2VyOnB1bGw=") payload)
                assertBool "carries the Docker Hub identity token" (maybe False (has "HUB-IDENTITY-TOKEN") payload)
            , testCase "drops the host's other registry credentials" $ do
                let payload = fmap registryConfigPayload (dockerHubAuthFromConfig multiRegistryConfig)
                assertBool "drops the private registry host" (maybe False (not . has "localhost:30002") payload)
                assertBool "drops the private registry secret" (maybe False (not . has "cHJpdmF0ZTpzZWNyZXQ=") payload)
            ]
        , testGroup
            "no Docker Hub credential yields Nothing (anonymous fallback)"
            [ testCase "empty object" $ present "{}" @?= False
            , testCase "auths without a Docker Hub entry" $
                present "{\"auths\":{\"localhost:30002\":{\"auth\":\"eA==\"}}}" @?= False
            , testCase "invalid JSON" $ present "not-json" @?= False
            ]
        , testGroup
            "blob delivery leaves have one exact crossing shape"
            [ testCase "upload session" $
                foldLeaf localContext (blobUploadSessionLeaf "http://registry/v2/repo/blobs/uploads/")
                    @?= DispatchLocalRaw
                        "curl"
                        ["-sS", "-m", "15", "-o", "/dev/null", "-D", "-", "-X", "POST", "http://registry/v2/repo/blobs/uploads/"]
            , testCase "upload patch" $
                foldLeaf localContext (blobUploadPatchLeaf "payload" "http://registry/session")
                    @?= DispatchLocalRaw
                        "curl"
                        [ "-sS"
                        , "-m"
                        , "15"
                        , "-o"
                        , "/dev/null"
                        , "-D"
                        , "-"
                        , "-X"
                        , "PATCH"
                        , "-H"
                        , "Content-Type:application/octet-stream"
                        , "-d"
                        , "payload"
                        , "http://registry/session"
                        ]
            , testCase "upload finish" $
                foldLeaf localContext (blobUploadFinishLeaf "http://registry/session?digest=sha256:abc")
                    @?= DispatchLocalRaw
                        "curl"
                        ["-fsS", "-m", "15", "-o", "/dev/null", "-X", "PUT", "http://registry/session?digest=sha256:abc"]
            , testCase "blob head" $
                foldLeaf localContext (blobHeadLeaf "http://registry/v2/repo/blobs/sha256:abc")
                    @?= DispatchLocalRaw
                        "curl"
                        [ "-sS"
                        , "-m"
                        , "10"
                        , "-o"
                        , "/dev/null"
                        , "-I"
                        , "-w"
                        , "%{http_code} %{redirect_url}"
                        , "http://registry/v2/repo/blobs/sha256:abc"
                        ]
            ]
        , testCase "the credential never leaks through Show" $
            case dockerHubAuthFromConfig multiRegistryConfig of
                Nothing -> assertBool "expected a credential" False
                Just auth -> do
                    show auth @?= "RegistryAuth <redacted>"
                    assertBool "shown form omits the identity token" (not (hasStr "HUB-IDENTITY-TOKEN" (show auth)))
        , testCase "the forwarding env var name is stable" $
            registryAuthEnvVar @?= "HOSTBOOTSTRAP_REGISTRY_AUTH"
        , testGroup
            "registry-aware lift planning"
            [ testCase "Incus invokes the guest binary with the exact authenticated Docker argv" $
                registryAuthLiftPlan self incusContainer authSubcommand
                    @?= Just (Incus, ["exec", "incus-vm", "--"] <> binaryForwardArguments)
            , testCase "Lima invokes the guest binary with the exact authenticated Docker argv" $
                registryAuthLiftPlan
                    self
                    (inContainer authContainer (inLimaVM (LimaVM "lima-vm") emptyVMStack))
                    authSubcommand
                    @?= Just (Lima, ["shell", "lima-vm", "--", "sudo", "-H"] <> binaryForwardArguments)
            , testCase "WSL2 invokes the guest binary with the exact authenticated Docker argv" $
                registryAuthLiftPlan
                    self
                    (inContainer authContainer (inWsl2VM (Wsl2VM "wsl-distro") emptyVMStack))
                    authSubcommand
                    @?= Just (Wsl, ["-d", "wsl-distro", "--exec"] <> binaryForwardArguments)
            , testCase "an empty subcommand has no authenticated plan" $
                registryAuthLiftPlan self incusContainer [] @?= Nothing
            , testCase "a configuration delivery reserves standard input for its config" $
                registryAuthLiftPlan
                    self
                    ( inContainer
                        (authContainer{clConfigDelivery = Just (ConfigDelivery "/app/project.dhall" "projection")})
                        incusStack
                    )
                    authSubcommand
                    @?= Nothing
            , testCase "unsupported contexts have no authenticated plan" $
                mapM_
                    (\context -> registryAuthLiftPlan self context authSubcommand @?= Nothing)
                    [ localContext
                    , inContainer authContainer emptyVMStack
                    , vmContext (inVM (IncusVM "inner" "image") (inVM (IncusVM "outer" "image") emptyVMStack))
                    , inContainer authContainer (inLimaVM (LimaVM "inner-vm") incusStack)
                    ]
            , testCase "an anonymous lift describes the ordinary supported crossing" $ do
                seen <- newIORef []
                let capture command = do
                        modifyIORef' seen (<> [command])
                        pure (Right (CapturedRun ExitSuccess "" ""))
                liftLeafWithStdinWith capture incusContainer (SelfSub self authSubcommand) ""
                    >>= (@?= Right (ExitSuccess, "", ""))
                liftSubcommandWithAuthWith capture Nothing self incusContainer authSubcommand
                    >>= (@?= Right (ExitSuccess, "", ""))
                commands <- readIORef seen
                case commands of
                    [ordinary, anonymous] -> do
                        anonymous @?= ordinary
                        commandArguments anonymous
                            @?= ["exec", "incus-vm", "--", "docker", "run", "--rm", "demo:local", "project", "up"]
                    _ -> assertBool "both lifts describe one command" False
            ]
        , testCase "registry-aware lifting depends from Registry to lower Lift only" $ do
            cwd <- getCurrentDirectory
            root <- findRepoRoot cwd >>= maybe (fail ("could not locate repository root from " ++ cwd)) pure
            let sourceRoot = root </> "core" </> "hostbootstrap-core" </> "src" </> "HostBootstrap"
            liftSource <- readFile' (sourceRoot </> "Lift.hs")
            networkSource <- readFile' (sourceRoot </> "Network.hs")
            registrySource <- readFile' (sourceRoot </> "Registry.hs")
            assertBool
                "Lift must not import the higher Registry module"
                (not (importsModule "HostBootstrap.Registry" liftSource))
            assertBool
                "Registry must build on the lower Lift module"
                (importsModule "HostBootstrap.Lift" registrySource)
            assertBool
                "the registry-aware helper must not be implemented in Lift"
                (not (hasStr "liftSubcommandWithAuth" liftSource))
            assertBool
                "the registry-aware helper must be implemented in Registry"
                (hasStr "liftSubcommandWithAuth" registrySource)
            mapM_
                ( \name -> do
                    SourceGuard.countHaskellIdentifier name ("value = " <> name) @?= 1
                    SourceGuard.countHaskellIdentifier name registrySource @?= 0
                )
                ["containerRunArgs", "execVMArgs", "shellVMArgs", "wslExecArgs"]
            assertBool
                "registry crossings consume the shared fold"
                (SourceGuard.countHaskellIdentifier "foldLeaf" registrySource >= 2)
            let interpreterWords = words (map (\character -> if isAlphaNum character || character == '-' then character else ' ') registrySource)
            mapM_
                (\token -> assertBool ("registry contains interpreter text: " <> token) (token `notElem` interpreterWords))
                ["bash", "sh", "-lc", "mktemp", "trap"]
            assertBool
                "Network must project local endpoints from the cluster backend authority"
                ( importsModule "HostBootstrap.Cluster.Backend" networkSource
                    && hasStr "resolvedExposureHostPort" networkSource
                    && hasStr "resolvedExposureRuntimeIdentity" networkSource
                )
            assertBool
                "Network must expose no raw local endpoint or host-port constructor"
                ( not (hasStr "loopbackExposure ::" networkSource)
                    && not (hasStr "hostLocalEndpoint ::" networkSource)
                    && not (hasStr "vmLocalEndpoint ::" networkSource)
                    && not (hasStr "30500" networkSource)
                )
            assertBool
                "reachLeaf remains an additive helper in generic Lift"
                (hasStr "reachLeaf :: String -> LiftLeaf" liftSource)
        ]
  where
    self = mkSelfRef (LocalSelfPath "/hostbootstrap-registry-spec") (InVMSelfPath "/usr/local/bin/hostbootstrap-registry-spec")
    incusStack = inVM (IncusVM "incus-vm" "image") emptyVMStack
    incusContainer = inContainer authContainer incusStack

importsModule :: String -> String -> Bool
importsModule imported = any imports . lines
  where
    imports line =
        case words line of
            "import" : terms -> imported `elem` terms
            _ -> False
