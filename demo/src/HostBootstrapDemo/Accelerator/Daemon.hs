{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | Accelerator daemon runtime seams.

The daemon loop owns reconnect, timeout, shutdown, and worker supervision. The
concrete WebSocket client is expressed through 'DaemonTransport' so the protocol
path stays unit-testable without opening a socket.
-}
module HostBootstrapDemo.Accelerator.Daemon (
    DaemonClientConfig (..),
    DaemonConnection (..),
    DaemonEvent (..),
    DaemonFrame (..),
    DaemonTransport (..),
    WebSocketEndpoint,
    WorkerSession (..),
    WorkerSupervisor (..),
    acceleratorBackendForSubstrate,
    buildWorkerArtifact,
    buildWorkerWithHostConfig,
    classifyDaemonFrame,
    defaultDaemonClientConfig,
    endpointHost,
    endpointPath,
    endpointPort,
    parseWebSocketEndpoint,
    persistentWorkerSupervisor,
    runDaemonClientLoop,
    runWorkerRequest,
    acquireAcceleratorWorker,
    runAcceleratorIngress,
    startWorkerSession,
    updateDaemonReadiness,
    webSocketDaemonTransport,
    webSocketDaemonTransportBounded,
    webSocketDaemonTransportWithShutdown,
    webSocketEndpointFromEnv,
    workerSupervisor,
)
where

import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, newMVar, takeMVar, tryPutMVar, withMVar)
import Control.Exception (IOException, SomeAsyncException, SomeException, finally, fromException, mask, onException, throwIO, try, tryJust)
import Control.Monad (unless, void, when)
import qualified Data.ByteString as BS
import Data.Char (isDigit)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.List (stripPrefix)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import HostBootstrap.Ensure (runEnsure, runTool)
import qualified HostBootstrap.Ensure.AppleMetal as AppleMetal
import qualified HostBootstrap.Ensure.CudaWin as CudaWin
import HostBootstrap.HostConfig (HostConfig (..), buildHostConfig, resolveMaybe)
import HostBootstrap.HostTool (HostTool (Clangxx, MsvcCl, Nvcc, Swiftc, Xcrun), absExePath)
import HostBootstrap.Network (Port, mkPort, portNumber)
import HostBootstrap.Substrate (Substrate, SubstrateName (..), substrateName)
import HostBootstrapDemo.Accelerator (
    AcceleratorBackend (..),
    WorkerSpec,
    backendName,
    cppBuildArgs,
    cudaBuildArgs,
    swiftMetalBuildArgs,
    workerArtifactHash,
    workerBackend,
    workerExecutablePath,
    workerSourcePath,
    workerSourceText,
    workerSpec,
 )
import HostBootstrapDemo.Accelerator.Protocol (
    AcceleratorMessage (..),
    AcceleratorResponse (..),
    decodeAcceleratorMessage,
    encodeAcceleratorMessage,
 )
import HostBootstrapDemo.Config (AcceleratorServiceConfig (requestTimeoutSeconds), timeoutSecondsNat)
import HostBootstrapDemo.Web.Api (
    AcceleratorAddFailure (AcceleratorAddFailure),
    AcceleratorAddRequest (AcceleratorAddRequest),
    AcceleratorAddResult (AcceleratorAddResult),
 )
import qualified Network.WebSockets as WS
import System.Directory (createDirectoryIfMissing, doesFileExist, removeFile, renameFile)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..), die)
import System.FilePath (takeDirectory, takeExtension, (<.>), (</>))
import System.IO (BufferMode (LineBuffering), Handle, hClose, hFlush, hGetLine, hPutStrLn, hSetBuffering, openTempFile)
import System.Process (
    ProcessHandle,
    StdStream (CreatePipe, Inherit),
    createProcess,
    proc,
    std_err,
    std_in,
    std_out,
    terminateProcess,
    waitForProcess,
 )
import System.Timeout (timeout)
import Text.Read (readMaybe)

data DaemonClientConfig = DaemonClientConfig
    { reconnectDelayMicros :: Int
    , requestTimeoutMicros :: Int
    }
    deriving (Eq, Show)

defaultDaemonClientConfig :: DaemonClientConfig
defaultDaemonClientConfig =
    DaemonClientConfig
        { reconnectDelayMicros = 1000000
        , requestTimeoutMicros = 30000000
        }

{- | What one received frame turned out to be. A clean close and a frame the
daemon cannot act on are different faults, so they are different outcomes.
-}
data DaemonFrame
    = FrameRequest AcceleratorAddRequest
    | FrameClosed
    | FrameMalformed Text
    deriving (Eq, Show)

data DaemonConnection = DaemonConnection
    { receiveRequest :: IO DaemonFrame
    , sendResponse :: AcceleratorResponse -> IO ()
    , closeConnection :: IO ()
    }

data DaemonTransport = DaemonTransport
    { connectDaemon :: IO (Either Text DaemonConnection)
    , shouldShutdown :: IO Bool
    , onDaemonEvent :: DaemonEvent -> IO ()
    }

data DaemonEvent
    = DaemonConnected
    | DaemonConnectFailed Text
    | DaemonDisconnected
    | DaemonProtocolError Text
    | DaemonRequestHandled Text
    | DaemonRequestTimedOut Text
    | DaemonRequestFailed Text Text
    | DaemonStopping
    deriving (Eq, Show)

{- | Maintain the optional Kubernetes readiness marker from connection events.
The worker artifact is built before the loop starts, and only a live WebSocket
connection creates the marker. Disconnect, protocol error, retry failure, and
shutdown clear it.
-}
updateDaemonReadiness :: Maybe FilePath -> DaemonEvent -> IO ()
updateDaemonReadiness Nothing _ = pure ()
updateDaemonReadiness (Just path) event =
    case event of
        DaemonConnected -> do
            createDirectoryIfMissing True (takeDirectory path)
            writeFile path "ready\n"
        DaemonConnectFailed _ -> removeReadinessMarker path
        DaemonDisconnected -> removeReadinessMarker path
        DaemonProtocolError _ -> removeReadinessMarker path
        DaemonStopping -> removeReadinessMarker path
        _ -> pure ()

removeReadinessMarker :: FilePath -> IO ()
removeReadinessMarker path = do
    present <- doesFileExist path
    when present (removeFile path)

data ReceiveOutcome
    = ReceiveCompleted DaemonFrame
    | ReceiveFailed SomeException
    | ReceiveShutdown

data WorkerSupervisor = WorkerSupervisor
    { supervisedBackend :: Text
    , supervisedArtifactHash :: Text
    , workerAdd :: AcceleratorAddRequest -> IO (Either Text Float)
    , stopWorkerSupervisor :: IO ()
    }

data WorkerSession = WorkerSession
    { sessionAdd :: AcceleratorAddRequest -> IO (Either Text Float)
    , stopWorkerSession :: IO ()
    }

workerSupervisor :: WorkerSpec -> (AcceleratorAddRequest -> IO (Either Text Float)) -> WorkerSupervisor
workerSupervisor spec action =
    WorkerSupervisor
        { supervisedBackend = backendName (workerBackend spec)
        , supervisedArtifactHash = workerArtifactHash spec
        , workerAdd = action
        , stopWorkerSupervisor = pure ()
        }

{- | Serialize requests through one long-lived worker process. A failed session is
closed and the same request is retried once in a freshly started session. The
supervisor owns the cached session and must be stopped when the daemon exits.
-}
persistentWorkerSupervisor :: WorkerSpec -> IO (Either Text WorkerSession) -> IO WorkerSupervisor
persistentWorkerSupervisor spec startSession = do
    sessionLock <- newMVar ()
    sessionRef <- newIORef Nothing
    let closeCurrentSession = do
            session <- readIORef sessionRef
            writeIORef sessionRef Nothing
            closeSessionQuiet session
        stop = withMVar sessionLock (const closeCurrentSession)
        add request = withMVar sessionLock $ \_ ->
            handleRequest request
                `onException` closeCurrentSession
        handleRequest request = do
            firstResult <- runSessionAttempt startSession sessionRef request
            case firstResult of
                Right value -> pure (Right value)
                Left firstError -> do
                    closeCurrentSession
                    retryResult <- runSessionAttempt startSession sessionRef request
                    case retryResult of
                        Right value -> pure (Right value)
                        Left retryError -> do
                            closeCurrentSession
                            pure (Left (restartFailureMessage retryError firstError))
    pure
        WorkerSupervisor
            { supervisedBackend = backendName (workerBackend spec)
            , supervisedArtifactHash = workerArtifactHash spec
            , workerAdd = add
            , stopWorkerSupervisor = stop
            }

-- | The failure reported when the retry in a freshly started session fails as well, with both causes.
restartFailureMessage :: Text -> Text -> Text
restartFailureMessage retryError firstError =
    "accelerator worker failed after one restart: "
        <> retryError
        <> " (initial failure: "
        <> firstError
        <> ")"

runSessionAttempt :: IO (Either Text WorkerSession) -> IORef (Maybe WorkerSession) -> AcceleratorAddRequest -> IO (Either Text Float)
runSessionAttempt startSession sessionRef request = do
    existing <- readIORef sessionRef
    sessionResult <-
        case existing of
            Just session -> pure (Right session)
            Nothing ->
                mask $ \restore -> do
                    started <- restore (try startSession)
                    cacheStartedSession sessionRef started
    case sessionResult of
        Left err -> pure (Left err)
        Right session -> do
            result <- try (sessionAdd session request)
            pure
                ( case (result :: Either IOException (Either Text Float)) of
                    Left err -> Left (T.pack (show err))
                    Right value -> value
                )

{- | The result of starting a session. A session that started is remembered, so the next
request reuses it; a start that threw or refused leaves nothing cached.
-}
cacheStartedSession ::
    IORef (Maybe WorkerSession) ->
    Either IOException (Either Text WorkerSession) ->
    IO (Either Text WorkerSession)
cacheStartedSession sessionRef started =
    case started of
        Left err -> pure (Left (T.pack (show err)))
        Right (Left err) -> pure (Left err)
        Right (Right session) -> do
            writeIORef sessionRef (Just session)
            pure (Right session)

closeSessionQuiet :: Maybe WorkerSession -> IO ()
closeSessionQuiet Nothing = pure ()
closeSessionQuiet (Just session) =
    void (trySynchronous (stopWorkerSession session))

{- | A validated @ws://@ endpoint. The constructor is private, so 'parseWebSocketEndpoint'
is the only producer and the port is always an admitted 'Port'.
-}
data WebSocketEndpoint = WebSocketEndpoint
    { endpointHost :: String
    , endpointPort :: Port
    , endpointPath :: String
    }
    deriving (Eq, Show)

parseWebSocketEndpoint :: String -> Either Text WebSocketEndpoint
parseWebSocketEndpoint raw = do
    withoutScheme <-
        maybe
            (Left "accelerator daemon endpoint must use ws://")
            Right
            (stripPrefix "ws://" raw)
    let (hostPort, pathPart) = break (== '/') withoutScheme
        path = if null pathPart then "/" else pathPart
        (hostPart, portPart0) = break (== ':') hostPort
    if null hostPart
        then Left "accelerator daemon endpoint host is empty"
        else do
            port <-
                case portPart0 of
                    "" -> parseEndpointPort "80"
                    ':' : portText -> parseEndpointPort portText
                    _ -> Left "accelerator daemon endpoint is malformed"
            Right (WebSocketEndpoint hostPart port path)

{- | Decimal digits only (no sign, no @0x@ prefix, no second colon), read as an
unbounded integer so an over-long digit string cannot wrap into range, then admitted
through 'mkPort' so the one definition of a port's range stays in the core.
-}
parseEndpointPort :: String -> Either Text Port
parseEndpointPort portText
    | null portText || not (all isDigit portText) = invalid
    | number > 65535 = invalid
    | otherwise = maybe invalid Right (mkPort (fromInteger number))
  where
    invalid = Left ("accelerator daemon endpoint port is invalid: " <> T.pack portText)
    number = read portText :: Integer

webSocketEndpointFromEnv :: IO WebSocketEndpoint
webSocketEndpointFromEnv = do
    raw <- lookupEnv "HOSTBOOTSTRAP_ACCELERATOR_WS_URL"
    case parseWebSocketEndpoint (fromMaybe defaultEndpoint raw) of
        Left err -> die (T.unpack err)
        Right endpoint -> pure endpoint
  where
    defaultEndpoint = "ws://127.0.0.1:30081/api/accelerator/daemon"

acceleratorBackendForSubstrate :: Substrate -> Either Text AcceleratorBackend
acceleratorBackendForSubstrate sub =
    case substrateName sub of
        AppleSilicon -> Right AppleMetalBackend
        LinuxCpu -> Right LinuxCpuBackend
        LinuxGpu -> Right LinuxGpuBackend
        WindowsGpu -> Right WindowsGpuBackend
        WindowsCpu -> Left "the accelerator demo has no windows-cpu worker lane"

buildWorkerWithHostConfig :: HostConfig -> FilePath -> AcceleratorBackend -> IO WorkerSpec
buildWorkerWithHostConfig cfg0 root backend = do
    cfg <- ensureBackend cfg0 backend
    buildWorkerArtifact cfg root backend

{- | Generate the worker source and build it, WITHOUT running the substrate
build-stack ensure. 'buildWorkerWithHostConfig' runs 'ensureBackend' first (the
host-daemon startup path); this is the pure-build seam a caller uses when the
toolchain is already known present (the guarded worker smoke test), so it never
triggers a @winget@/Homebrew install. Idempotent: an already-built artifact is
reused.
-}
buildWorkerArtifact :: HostConfig -> FilePath -> AcceleratorBackend -> IO WorkerSpec
buildWorkerArtifact cfg root backend = do
    let spec = workerSpec root backend
    createDirectoryIfMissing True (takeDirectory (workerSourcePath spec))
    TIO.writeFile (workerSourcePath spec) (workerSourceText spec)
    existing <- firstExisting (workerBinaryCandidates spec)
    maybe (buildWorkerAtomically cfg spec) (const (pure ())) existing
    pure spec

buildWorkerAtomically :: HostConfig -> WorkerSpec -> IO ()
buildWorkerAtomically cfg spec = do
    let finalBase = workerExecutablePath spec
    (temporaryBase, temporaryHandle) <- openTempFile (takeDirectory finalBase) "accelerator-worker-building"
    hClose temporaryHandle
    removeFile temporaryBase
    let temporaryCandidates = [temporaryBase, temporaryBase <.> "exe"]
        cleanupTemporary = mapM_ removeWhenPresent temporaryCandidates
    buildWorker cfg spec temporaryBase `onException` cleanupTemporary
    built <- firstExisting temporaryCandidates
    case built of
        Nothing -> cleanupTemporary >> die "accelerator worker build succeeded without producing an executable"
        Just temporaryExecutable -> do
            let finalExecutable =
                    if takeExtension temporaryExecutable == ".exe"
                        then finalBase <.> "exe"
                        else finalBase
            alreadyBuilt <- doesFileExist finalExecutable
            if alreadyBuilt
                then cleanupTemporary
                else renameFile temporaryExecutable finalExecutable `onException` cleanupTemporary
  where
    removeWhenPresent path = do
        present <- doesFileExist path
        when present (removeFile path)

{- | The on-disk executable a build may have produced. The pure 'workerSpec' names
the LOGICAL build target @accelerator-worker@ (no extension), but the host linker
appends the platform extension — on Windows @nvcc -o accelerator-worker@ actually
writes @accelerator-worker.exe@. So the daemon must probe both forms both for the
build-cache check and for running the worker; the platform extension is the
daemon's OWN host's (where the worker is built and run), not baked into the pure
spec (which the unit suite asserts is extension-free and platform-independent).
-}
workerBinaryCandidates :: WorkerSpec -> [FilePath]
workerBinaryCandidates spec =
    [workerExecutablePath spec, workerExecutablePath spec <.> "exe"]

firstExisting :: [FilePath] -> IO (Maybe FilePath)
firstExisting [] = pure Nothing
firstExisting (p : ps) = do
    here <- doesFileExist p
    if here then pure (Just p) else firstExisting ps

ensureBackend :: HostConfig -> AcceleratorBackend -> IO HostConfig
ensureBackend cfg backend =
    case backend of
        AppleMetalBackend -> runEnsure AppleMetal.reconciler >> buildHostConfig (hcSubstrate cfg)
        WindowsGpuBackend -> runEnsure CudaWin.reconciler >> buildHostConfig (hcSubstrate cfg)
        LinuxCpuBackend -> pure cfg
        LinuxGpuBackend -> pure cfg

buildWorker :: HostConfig -> WorkerSpec -> FilePath -> IO ()
buildWorker cfg spec outputPath =
    case workerBackend spec of
        AppleMetalBackend -> do
            sdk <- macosSdkPathOrDie cfg
            runBuild cfg Swiftc (swiftMetalBuildArgs sdk (workerSourcePath spec) outputPath)
        LinuxCpuBackend ->
            runBuild cfg Clangxx (cppBuildArgs (workerSourcePath spec) outputPath)
        LinuxGpuBackend ->
            runBuild cfg Nvcc (cudaBuildArgs (workerSourcePath spec) outputPath)
        WindowsGpuBackend -> buildWindowsGpuWorker cfg spec outputPath

-- | The Windows CUDA build: @nvcc@ is pointed at the MSVC host compiler that @ensure-cudawin@ resolved.
buildWindowsGpuWorker :: HostConfig -> WorkerSpec -> FilePath -> IO ()
buildWindowsGpuWorker cfg spec outputPath =
    case resolveMaybe cfg MsvcCl of
        Nothing -> die "accelerator worker: cl.exe not resolved after ensure-cudawin"
        Just clExe ->
            runBuild
                cfg
                Nvcc
                ( "-ccbin"
                    : takeDirectory (absExePath clExe)
                    : cudaBuildArgs (workerSourcePath spec) outputPath
                )

macosSdkPathOrDie :: HostConfig -> IO FilePath
macosSdkPathOrDie cfg = do
    result <- runTool cfg Xcrun ["--sdk", "macosx", "--show-sdk-path"]
    case result of
        Right (_, out, _) | sdk : _ <- lines out, not (null sdk) -> pure sdk
        Right (_, _, err) -> die ("accelerator worker: xcrun did not return a macOS SDK path: " ++ err)
        Left err -> die ("accelerator worker: " ++ err)

runBuild :: HostConfig -> HostTool -> [String] -> IO ()
runBuild cfg tool args = do
    result <- runTool cfg tool args
    case result of
        Right (code, out, err) ->
            case code of
                ExitSuccess -> unless (null out) (putStr out)
                ExitFailure n -> die ("accelerator worker build failed (exit " ++ show n ++ ")\n" ++ out ++ err)
        Left err -> die ("accelerator worker build could not run: " ++ err)

{- | Start one persistent newline-delimited worker session. Requests are written
and responses are read synchronously; 'persistentWorkerSupervisor' supplies the
serialization and restart policy around this process-level session.
-}
startWorkerSession :: WorkerSpec -> IO (Either Text WorkerSession)
startWorkerSession spec = do
    mExe <- firstExisting (workerBinaryCandidates spec)
    case mExe of
        Nothing ->
            pure (Left ("accelerator worker executable not found near " <> T.pack (workerExecutablePath spec)))
        Just exe ->
            mask $ \restore -> do
                started <-
                    restore
                        ( try
                            ( createProcess
                                (proc exe [])
                                    { std_in = CreatePipe
                                    , std_out = CreatePipe
                                    , std_err = Inherit
                                    }
                            )
                        )
                adoptSpawnedWorker restore started

{- | The @restore@ that 'mask' hands its body, at one result type: it runs an action in the
masking state outside the mask.
-}
type Restore a = IO a -> IO a

{- | What to do with a freshly spawned worker. A spawn that threw is reported, a process whose stdin
and stdout were not both piped is stopped, and otherwise its pipes are prepared as a session. This
runs inside the mask of 'startWorkerSession', with the @restore@ that mask supplied.
-}
adoptSpawnedWorker ::
    Restore (Either IOException ()) ->
    Either IOException (Maybe Handle, Maybe Handle, Maybe Handle, ProcessHandle) ->
    IO (Either Text WorkerSession)
adoptSpawnedWorker restore started =
    case started of
        Left err -> pure (Left (T.pack (show err)))
        Right (Just inputHandle, Just outputHandle, _, processHandle) ->
            prepareWorkerSession restore inputHandle outputHandle processHandle
        Right (_, _, _, processHandle) -> do
            terminateQuiet processHandle
            pure (Left "accelerator worker process did not expose stdin and stdout pipes")

{- | Put both worker pipes in line-buffered mode and wrap them as a session. The setup is
interruptible through @restore@, and the process is stopped if it fails or is interrupted.
-}
prepareWorkerSession ::
    Restore (Either IOException ()) ->
    Handle ->
    Handle ->
    ProcessHandle ->
    IO (Either Text WorkerSession)
prepareWorkerSession restore inputHandle outputHandle processHandle = do
    let cleanup = stopProcessSession inputHandle outputHandle processHandle
    prepared <-
        restore
            ( try $ do
                hSetBuffering inputHandle LineBuffering
                hSetBuffering outputHandle LineBuffering
            )
            `onException` cleanup
    case prepared of
        Left err -> cleanup >> pure (Left (T.pack (show err)))
        Right () ->
            pure
                ( Right
                    WorkerSession
                        { sessionAdd = runSessionRequest inputHandle outputHandle
                        , stopWorkerSession = cleanup
                        }
                )

runSessionRequest :: Handle -> Handle -> AcceleratorAddRequest -> IO (Either Text Float)
runSessionRequest inputHandle outputHandle (AcceleratorAddRequest _ leftVal rightVal) = do
    result <-
        try $ do
            hPutStrLn inputHandle (show leftVal ++ " " ++ show rightVal)
            hFlush inputHandle
            hGetLine outputHandle
    pure $
        case (result :: Either IOException String) of
            Left err -> Left (T.pack (show err))
            Right output ->
                maybe
                    (Left ("accelerator worker returned non-numeric output: " <> T.pack output))
                    Right
                    (readMaybe output)

stopProcessSession :: Handle -> Handle -> ProcessHandle -> IO ()
stopProcessSession inputHandle outputHandle processHandle = do
    void (trySynchronous (hClose inputHandle))
    graceful <- timeout 1000000 (waitForProcess processHandle)
    case graceful of
        Just _ -> pure ()
        Nothing -> terminateQuiet processHandle
    void (trySynchronous (hClose outputHandle))

terminateQuiet :: ProcessHandle -> IO ()
terminateQuiet processHandle = do
    void (trySynchronous (terminateProcess processHandle))
    void (timeout 5000000 (trySynchronous (waitForProcess processHandle)))

runWorkerRequest :: WorkerSupervisor -> AcceleratorAddRequest -> IO AcceleratorResponse
runWorkerRequest supervisor request@(AcceleratorAddRequest rid _ _) = do
    workerResult <- try (workerAdd supervisor request) :: IO (Either IOException (Either Text Float))
    pure $
        case workerResult of
            Right (Right value) ->
                AcceleratorSucceeded
                    ( AcceleratorAddResult
                        rid
                        value
                        (supervisedBackend supervisor)
                        (supervisedArtifactHash supervisor)
                    )
            Right (Left message) ->
                workerFailure supervisor rid message
            Left err ->
                workerFailure supervisor rid (T.pack (show err))

runDaemonClientLoop :: DaemonClientConfig -> WorkerSupervisor -> DaemonTransport -> IO ()
runDaemonClientLoop clientConfig supervisor transport =
    loop `finally` stopWorkerSupervisor supervisor
  where
    loop = do
        stopping <- shouldShutdown transport
        if stopping
            then onDaemonEvent transport DaemonStopping
            else do
                connected <- connectDaemon transport
                case connected of
                    Left err -> do
                        onDaemonEvent transport (DaemonConnectFailed err)
                        threadDelay (reconnectDelayMicros clientConfig)
                        loop
                    Right connection -> do
                        onDaemonEvent transport DaemonConnected
                        shouldReconnect <- serveConnection connection
                        if shouldReconnect
                            then do
                                threadDelay (reconnectDelayMicros clientConfig)
                                loop
                            else onDaemonEvent transport DaemonStopping

    serveConnection connection = do
        let loopConnection = do
                outcome <- trySynchronous (serveConnectionOnce connection)
                case outcome of
                    Right Nothing -> loopConnection
                    Right (Just shouldReconnect) -> pure shouldReconnect
                    Left _ -> do
                        closeQuiet connection
                        onDaemonEvent transport DaemonDisconnected
                        pure True
        loopConnection

    serveConnectionOnce connection = do
        stopping <- shouldShutdown transport
        if stopping
            then do
                closeQuiet connection
                pure (Just False)
            else do
                received <- receiveDaemonRequest transport connection
                case received of
                    ReceiveShutdown -> do
                        closeQuiet connection
                        pure (Just False)
                    ReceiveFailed err -> throwIO err
                    ReceiveCompleted FrameClosed -> do
                        closeQuiet connection
                        onDaemonEvent transport DaemonDisconnected
                        pure (Just True)
                    ReceiveCompleted (FrameMalformed reason) -> do
                        closeQuiet connection
                        onDaemonEvent transport (DaemonProtocolError reason)
                        pure (Just True)
                    ReceiveCompleted (FrameRequest request@(AcceleratorAddRequest rid _ _)) -> do
                        response <- timeout (requestTimeoutMicros clientConfig) (runWorkerRequest supervisor request)
                        case response of
                            Nothing -> do
                                let failure = workerFailure supervisor rid "accelerator worker timeout"
                                sendResponse connection failure
                                onDaemonEvent transport (DaemonRequestTimedOut rid)
                            Just failure@(AcceleratorFailed (AcceleratorAddFailure _ message _ _)) -> do
                                sendResponse connection failure
                                onDaemonEvent transport (DaemonRequestFailed rid message)
                            Just success -> do
                                sendResponse connection success
                                onDaemonEvent transport (DaemonRequestHandled rid)
                        pure Nothing

    closeQuiet connection =
        void (trySynchronous (closeConnection connection))

receiveDaemonRequest :: DaemonTransport -> DaemonConnection -> IO ReceiveOutcome
receiveDaemonRequest transport connection = do
    resultVar <- newEmptyMVar
    receiverThread <- forkIO $ do
        result <- trySynchronous (receiveRequest connection)
        void . tryPutMVar resultVar $
            case (result :: Either SomeException DaemonFrame) of
                Left err -> ReceiveFailed err
                Right received -> ReceiveCompleted received
    shutdownThread <- forkIO (watchForShutdown resultVar)
    takeMVar resultVar
        `finally` do
            signalStop receiverThread
            signalStop shutdownThread
  where
    -- 'killThread' is 'throwTo', which blocks until the exception is *delivered*.
    -- The receiver is parked in a socket read that is not interruptible on every
    -- platform, so waiting for delivery here deadlocks the shutdown path: the
    -- caller's next action on 'ReceiveShutdown' is to close the connection, and
    -- that close is exactly what ends the read. Signal asynchronously so the
    -- close can happen; the exception still lands once the read returns, so no
    -- thread outlives the connection.
    signalStop = void . forkIO . killThread

    watchForShutdown resultVar = do
        result <- trySynchronous (shouldShutdown transport)
        case (result :: Either SomeException Bool) of
            Left err -> void (tryPutMVar resultVar (ReceiveFailed err))
            Right True -> void (tryPutMVar resultVar ReceiveShutdown)
            Right False -> do
                threadDelay 100000
                watchForShutdown resultVar

workerFailure :: WorkerSupervisor -> Text -> Text -> AcceleratorResponse
workerFailure supervisor rid message =
    AcceleratorFailed
        ( AcceleratorAddFailure
            rid
            message
            (supervisedBackend supervisor)
            (supervisedArtifactHash supervisor)
        )

webSocketDaemonTransport :: WebSocketEndpoint -> DaemonTransport
webSocketDaemonTransport endpoint =
    webSocketDaemonTransportWithShutdown endpoint (pure False)

-- | The bound on one connect-and-handshake attempt when the caller names none.
defaultConnectDeadlineMicros :: Int
defaultConnectDeadlineMicros = 10000000

webSocketDaemonTransportWithShutdown :: WebSocketEndpoint -> IO Bool -> DaemonTransport
webSocketDaemonTransportWithShutdown =
    webSocketDaemonTransportBounded defaultConnectDeadlineMicros

{- | A WebSocket transport whose every connect attempt is bounded by a deadline and
abandoned as soon as the shutdown check turns true, so a peer that accepts the TCP
connection and never completes the handshake cannot hold the daemon past shutdown.
-}
webSocketDaemonTransportBounded :: Int -> WebSocketEndpoint -> IO Bool -> DaemonTransport
webSocketDaemonTransportBounded deadlineMicros endpoint shutdownCheck =
    DaemonTransport
        { connectDaemon = connectWebSocket deadlineMicros shutdownCheck endpoint
        , shouldShutdown = shutdownCheck
        , onDaemonEvent = print
        }

connectWebSocket :: Int -> IO Bool -> WebSocketEndpoint -> IO (Either Text DaemonConnection)
connectWebSocket deadlineMicros shutdownCheck endpoint = do
    resultVar <- newEmptyMVar
    doneVar <- newEmptyMVar
    clientThread <- forkIO (runClientSession resultVar doneVar)
    watcherThread <- forkIO (watchConnect resultVar 0)
    result <-
        takeMVar resultVar
            `onException` (stopThread watcherThread >> stopThread clientThread)
    stopThread watcherThread
    -- A refused attempt leaves nothing to keep, so its client thread goes too; an
    -- established connection's thread owns the session and ends through 'doneVar'.
    either (const (stopThread clientThread)) (const (pure ())) result
    pure result
  where
    slice = 50000

    -- Asynchronous, like the receive path: the client may be parked in a socket
    -- read that is not interruptible on every platform, and the loop must not wait
    -- for the exception to land before it can act on shutdown.
    stopThread = void . forkIO . killThread

    -- The client thread: connect, publish the open connection through 'resultVar', and
    -- keep the session alive until the connection is closed through 'doneVar'.
    runClientSession resultVar doneVar = do
        outcome <-
            trySynchronous $
                WS.runClient (endpointHost endpoint) (portNumber (endpointPort endpoint)) (endpointPath endpoint) $ \conn -> do
                    let connection =
                            DaemonConnection
                                { receiveRequest = receiveWebSocketRequest conn
                                , sendResponse = sendWebSocketResponse conn
                                , closeConnection =
                                    void (trySynchronous (WS.sendClose conn ("daemon stopping" :: Text)))
                                        `finally` void (tryPutMVar doneVar ())
                                }
                    void (tryPutMVar resultVar (Right connection))
                    takeMVar doneVar
        case outcome of
            Right _ -> pure ()
            Left (err :: SomeException) ->
                void (tryPutMVar resultVar (Left (T.pack (show err))))

    deadlineMessage =
        "accelerator daemon connect did not complete within " <> T.pack (show deadlineMicros) <> " microseconds"

    watchConnect resultVar elapsed
        | elapsed >= deadlineMicros = void (tryPutMVar resultVar (Left deadlineMessage))
        | otherwise = do
            stopping <- trySynchronous shutdownCheck
            case stopping of
                Left err -> void (tryPutMVar resultVar (Left (T.pack (show err))))
                Right True -> void (tryPutMVar resultVar (Left "accelerator daemon connect abandoned for shutdown"))
                Right False -> do
                    threadDelay slice
                    watchConnect resultVar (elapsed + slice)

trySynchronous :: IO a -> IO (Either SomeException a)
trySynchronous = tryJust $ \err ->
    case fromException err :: Maybe SomeAsyncException of
        Just _ -> Nothing
        Nothing -> Just err

receiveWebSocketRequest :: WS.Connection -> IO DaemonFrame
receiveWebSocketRequest conn = classifyDaemonFrame <$> WS.receiveData conn

{- | Read one wire frame as a request, or as the specific reason it is not one: bytes
that do not decode, or a well-formed message of a type only the daemon sends. Neither
is a disconnect, and the peer that sent it is still connected.
-}
classifyDaemonFrame :: BS.ByteString -> DaemonFrame
classifyDaemonFrame raw =
    case decodeAcceleratorMessage raw of
        Right (AcceleratorRequest request) -> FrameRequest request
        Right (AcceleratorResult _) -> FrameMalformed "unexpected accelerator message type: result"
        Right (AcceleratorFailure _) -> FrameMalformed "unexpected accelerator message type: failure"
        Left reason -> FrameMalformed reason

sendWebSocketResponse :: WS.Connection -> AcceleratorResponse -> IO ()
sendWebSocketResponse conn response =
    WS.sendBinaryData conn (encodeAcceleratorMessage (responseMessage response))

responseMessage :: AcceleratorResponse -> AcceleratorMessage
responseMessage (AcceleratorSucceeded result) = AcceleratorResult result
responseMessage (AcceleratorFailed failure) = AcceleratorFailure failure

{- | Build or reuse the substrate-specific worker under the role's source root and supervise it.

The substrate is the role's own field, as its deploy step stated it: nothing here detects the
host or reads the process environment. The result is the worker the role's @work@ operation
asks and the ingress session answers requests with.
-}
acquireAcceleratorWorker :: Substrate -> FilePath -> IO (Either Text WorkerSupervisor)
acquireAcceleratorWorker sub sourceRoot =
    case acceleratorBackendForSubstrate sub of
        Left refusal -> pure (Left refusal)
        Right backend -> do
            hostCfg <- buildHostConfig sub
            spec <- buildWorkerWithHostConfig hostCfg (sourceRoot </> ".build" </> "accelerator") backend
            Right <$> persistentWorkerSupervisor spec (startWorkerSession spec)

{- | Connect to the web service's accelerator ingress over CBOR WebSocket and answer its
requests with the supervised worker until the shutdown file appears.

The readiness file, shutdown file, and endpoint are the role's own fields, handed in by the
caller; the readiness marker is removed before the session and after it, so a stale marker
never advertises a connection this session did not make.
-}
runAcceleratorIngress :: AcceleratorServiceConfig -> Maybe FilePath -> Maybe FilePath -> WebSocketEndpoint -> WorkerSupervisor -> IO ()
runAcceleratorIngress acceleratorConfig readinessFile shutdownFile endpoint supervisor = do
    maybe (pure ()) removeReadinessMarker readinessFile
    session `finally` maybe (pure ()) removeReadinessMarker readinessFile
  where
    session = do
        let timeoutSeconds = timeoutSecondsNat (requestTimeoutSeconds acceleratorConfig)
            shutdownCheck = maybe (pure False) doesFileExist shutdownFile
        putStrLn connectingMessage
        let clientConfig =
                defaultDaemonClientConfig
                    { requestTimeoutMicros = fromIntegral timeoutSeconds * 1000000
                    }
            baseTransport = webSocketDaemonTransportWithShutdown endpoint shutdownCheck
            readinessTransport =
                baseTransport
                    { onDaemonEvent = \event -> do
                        updateDaemonReadiness readinessFile event
                        onDaemonEvent baseTransport event
                    }
        runDaemonClientLoop clientConfig supervisor readinessTransport

    connectingMessage =
        concat
            [ "accelerator daemon: connecting to ws://"
            , endpointHost endpoint
            , ":"
            , show (portNumber (endpointPort endpoint))
            , endpointPath endpoint
            , " as "
            , T.unpack (supervisedBackend supervisor)
            , " artifact "
            , T.unpack (supervisedArtifactHash supervisor)
            ]
