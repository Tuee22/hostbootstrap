{-# LANGUAGE OverloadedStrings #-}

module AcceleratorRuntimeSpec (tests) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (finally)
import Control.Monad (forM_, forever, join, void)
import qualified Data.ByteString as BS
import Data.ByteString.Builder (toLazyByteString, word64BE)
import qualified Data.ByteString.Lazy as LBS
import Data.Either (isLeft)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (isJust)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import GHC.Float (castDoubleToWord64)
import HostBootstrap.HostConfig (buildHostConfig, resolveMaybe)
import HostBootstrap.HostTool (HostTool (Clangxx, MsvcCl, Nvcc, Swiftc, Xcrun))
import HostBootstrap.Network (portNumber)
import HostBootstrap.Substrate (Arch (..), Substrate (..), SubstrateName (..), detect)
import HostBootstrapDemo.Accelerator (AcceleratorBackend (..), WorkerSpec, workerArtifactHash, workerExecutablePath, workerSpec)
import HostBootstrapDemo.Accelerator.Daemon (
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
    classifyDaemonFrame,
    endpointHost,
    endpointPath,
    endpointPort,
    parseWebSocketEndpoint,
    persistentWorkerSupervisor,
    runDaemonClientLoop,
    runWorkerRequest,
    startWorkerSession,
    updateDaemonReadiness,
    webSocketDaemonTransportBounded,
    workerSupervisor,
 )
import HostBootstrapDemo.Accelerator.Protocol (
    AcceleratorMessage (..),
    AcceleratorResponse (..),
    correlateResponse,
    decodeAcceleratorMessage,
    encodeAcceleratorMessage,
 )
import HostBootstrapDemo.Web.Api (
    AcceleratorAddFailure (..),
    AcceleratorAddRequest (..),
    AcceleratorAddResult (..),
 )
import Network.Wai (Application)
import Network.Wai.Handler.Warp (testWithApplication)
import System.Directory (createDirectoryIfMissing, doesFileExist, getPermissions, getTemporaryDirectory, removeFile, removePathForcibly, setOwnerExecutable, setPermissions)
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose, openTempFile)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "AcceleratorRuntimeSpec"
        [ testGroup "CBOR protocol" protocolCases
        , testGroup "request correlation" correlationCases
        , testGroup "endpoint parsing" endpointCases
        , testGroup "backend selection" backendCases
        , testGroup "worker supervision" workerCases
        , testGroup "worker seams" workerSeamCases
        , testGroup "daemon client loop" loopCases
        , testGroup "real worker build" realWorkerCases
        ]

protocolCases :: [TestTree]
protocolCases =
    [ testCase "request messages round-trip through CBOR" requestRoundTrips
    , testCase "decoding a CBOR double that Float32 cannot hold rounds it to the nearest Float" doubleRoundsToFloat
    , testCase "result messages round-trip through CBOR" resultRoundTrips
    , testCase "failure messages round-trip through CBOR" failureRoundTrips
    , testGroup
        "malformed messages are refused with the exact cause"
        [ testCase label (decodeAcceleratorMessage wire @?= expected)
        | (label, wire, expected) <- malformedWires
        ]
    , testCase "a text value holding invalid UTF-8 is refused" invalidUtf8IsRefused
    , testGroup
        "text lengths cross the one- and two-byte length encodings"
        [ testCase (show size ++ "-byte request id round-trips") (lengthRoundTrips size)
        | size <- [23, 24, 255, 256, 65536]
        ]
    , testCase "invalid CBOR payload is rejected" $
        assertBool "invalid payload should fail to decode" (isLeft (decodeAcceleratorMessage "\255"))
    ]
  where
    requestRoundTrips = do
        let msg = AcceleratorRequest (AcceleratorAddRequest "req-1" 1.25 2.75)
        decodeAcceleratorMessage (encodeAcceleratorMessage msg) @?= Right msg
    doubleRoundsToFloat = do
        -- Hand-built wire bytes: the encoding of a request whose left operand is 1.0, with that
        -- double's eight bytes replaced by the double 16777217.0 (2^24 + 1, not a Float32).
        let encodedDouble value = BS.cons 0xfb (LBS.toStrict (toLazyByteString (word64BE (castDoubleToWord64 value))))
            template = encodeAcceleratorMessage (AcceleratorRequest (AcceleratorAddRequest "req-f32" 1 2))
            (before, found) = BS.breakSubstring (encodedDouble 1) template
            wire = before <> encodedDouble 16777217 <> BS.drop (BS.length (encodedDouble 1)) found
        assertBool "the template carries the encoded double 1.0" (not (BS.null found))
        decodeAcceleratorMessage wire
            @?= Right (AcceleratorRequest (AcceleratorAddRequest "req-f32" 16777216 2))
    resultRoundTrips = do
        let msg = AcceleratorResult (AcceleratorAddResult "req-2" 4.0 "linux-cpu" "abc123")
        decodeAcceleratorMessage (encodeAcceleratorMessage msg) @?= Right msg
    failureRoundTrips = do
        let msg = AcceleratorFailure (AcceleratorAddFailure "req-3" "worker failed" "linux-cpu" "abc123")
        decodeAcceleratorMessage (encodeAcceleratorMessage msg) @?= Right msg
    invalidUtf8IsRefused =
        case decodeAcceleratorMessage (cborMap [(cborText "type", BS.pack [0x62, 0xC3, 0x28])]) of
            Left failure -> assertBool ("unexpected refusal: " ++ T.unpack failure) ("invalid UTF-8 text" `T.isInfixOf` failure)
            Right message -> assertFailure ("invalid UTF-8 decoded to " ++ show message)
    lengthRoundTrips size = do
        let message = AcceleratorRequest (AcceleratorAddRequest (T.replicate size "r") 1 2)
        decodeAcceleratorMessage (encodeAcceleratorMessage message) @?= Right message

correlationCases :: [TestTree]
correlationCases =
    [ testCase "matching response id is accepted" $ do
        let response = AcceleratorSucceeded (AcceleratorAddResult "req-1" 3.0 "linux-cpu" "hash")
        correlateResponse "req-1" response @?= Right response
    , testCase "a matching-id failure response is accepted" $ do
        let response = AcceleratorFailed (AcceleratorAddFailure "req-1" "boom" "linux-cpu" "hash")
        correlateResponse "req-1" response @?= Right response
    , testCase "mismatched response id is rejected with the ids named" $ do
        let response = AcceleratorSucceeded (AcceleratorAddResult "req-2" 3.0 "linux-cpu" "hash")
        correlateResponse "req-1" response
            @?= Left "accelerator response request-id mismatch: expected req-1, got req-2"
    ]

endpointCases :: [TestTree]
endpointCases = acceptedEndpoints ++ refusedEndpoints
  where
    acceptedEndpoints =
        [ testCase "ws endpoint parser accepts explicit host port and path" $
            fmap endpointParts (parseWebSocketEndpoint "ws://127.0.0.1:30081/api/accelerator/daemon")
                @?= Right ("127.0.0.1", 30081, "/api/accelerator/daemon")
        , testCase "ws endpoint parser defaults the port" $
            fmap endpointParts (parseWebSocketEndpoint "ws://hostbootstrap-demo-web/api/accelerator/daemon")
                @?= Right ("hostbootstrap-demo-web", 80, "/api/accelerator/daemon")
        , testCase "ws endpoint parser defaults the path" $
            fmap endpointParts (parseWebSocketEndpoint "ws://h:65535")
                @?= Right ("h", 65535, "/")
        ]
    refusedEndpoints =
        [ testCase "ws endpoint parser rejects non-ws schemes" $
            parseWebSocketEndpoint "https://example.test/daemon"
                @?= Left "accelerator daemon endpoint must use ws://"
        , testGroup
            "a malformed endpoint is refused with the exact cause"
            [ testCase raw (fmap endpointParts (parseWebSocketEndpoint raw) @?= Left reason)
            | (raw, reason) <-
                [ ("ws://:30081/x", "accelerator daemon endpoint host is empty")
                , ("ws://h:abc/x", invalidPort "abc")
                , ("ws://h:1:2/x", invalidPort "1:2")
                , ("ws://h:0/x", invalidPort "0")
                , ("ws://h:-1/x", invalidPort "-1")
                , ("ws://h:70000/x", invalidPort "70000")
                , ("ws://h:0x7531/x", invalidPort "0x7531")
                , ("ws://h:/x", invalidPort "")
                , ("ws://h:99999999999999999999/x", invalidPort "99999999999999999999")
                ]
            ]
        ]
    invalidPort text = "accelerator daemon endpoint port is invalid: " <> text

endpointParts :: WebSocketEndpoint -> (String, Int, String)
endpointParts endpoint = (endpointHost endpoint, portNumber (endpointPort endpoint), endpointPath endpoint)

backendCases :: [TestTree]
backendCases =
    [ testCase "substrates select the expected accelerator backend" $ do
        acceleratorBackendForSubstrate (Substrate AppleSilicon Arm64) @?= Right AppleMetalBackend
        acceleratorBackendForSubstrate (Substrate LinuxCpu Amd64) @?= Right LinuxCpuBackend
        acceleratorBackendForSubstrate (Substrate LinuxGpu Amd64) @?= Right LinuxGpuBackend
        acceleratorBackendForSubstrate (Substrate WindowsGpu Amd64) @?= Right WindowsGpuBackend
        assertBool "windows-cpu is not an accelerator lane" (isLeft (acceleratorBackendForSubstrate (Substrate WindowsCpu Amd64)))
    ]

workerCases :: [TestTree]
workerCases =
    [ testCase "worker supervisor wraps successful worker output with metadata" supervisorWrapsOutput
    , testCase "worker supervisor turns worker failure into daemon failure" supervisorTurnsFailureIntoDaemonFailure
    , testCase "persistent supervisor serves two requests through one session and closes it" persistentServesTwoRequests
    , testCase "persistent supervisor restarts a crashed session once" persistentRestartsCrashedSession
    , testCase "persistent supervisor clears a timed-out session before the next request" persistentClearsTimedOutSession
    , testCase "supervisor passes the worker's value through unchanged" supervisorPassesValueThrough
    , testCase "a session whose add always fails is restarted once, then reported with both causes" alwaysFailingSessionReportsBothCauses
    , testCase "a session that cannot start is reported with the start error and nothing to stop" unstartableSessionReportsStartError
    , testCase "a session start that throws IOException is reported with the exception text" throwingStartReportsExceptionText
    ]
  where
    supervisorWrapsOutput = do
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            supervisor = addSupervisor spec
            req = AcceleratorAddRequest "req-1" 1.5 2.25
        response <- runWorkerRequest supervisor req
        response @?= AcceleratorSucceeded (AcceleratorAddResult "req-1" 3.75 "linux-cpu" (workerArtifactHash spec))
    supervisorTurnsFailureIntoDaemonFailure = do
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            supervisor =
                workerSupervisor spec $
                    \_ -> pure (Left "worker rejected input")
        response <- runWorkerRequest supervisor (AcceleratorAddRequest "req-2" 0 0)
        response @?= AcceleratorFailed (AcceleratorAddFailure "req-2" "worker rejected input" "linux-cpu" (workerArtifactHash spec))
    persistentServesTwoRequests = do
        startsRef <- newIORef (0 :: Int)
        requestsRef <- newIORef []
        stopsRef <- newIORef (0 :: Int)
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            startSession = do
                modifyIORef' startsRef (+ 1)
                pure $
                    Right
                        WorkerSession
                            { sessionAdd = \request@(AcceleratorAddRequest _ leftVal rightVal) -> do
                                modifyIORef' requestsRef (++ [request])
                                pure (Right (leftVal + rightVal))
                            , stopWorkerSession = modifyIORef' stopsRef (+ 1)
                            }
            firstRequest = AcceleratorAddRequest "req-persistent-1" 1.5 2.25
            secondRequest = AcceleratorAddRequest "req-persistent-2" 10 5
        supervisor <- persistentWorkerSupervisor spec startSession
        firstResponse <- runWorkerRequest supervisor firstRequest
        secondResponse <- runWorkerRequest supervisor secondRequest
        firstResponse
            @?= AcceleratorSucceeded
                (AcceleratorAddResult "req-persistent-1" 3.75 "linux-cpu" (workerArtifactHash spec))
        secondResponse
            @?= AcceleratorSucceeded
                (AcceleratorAddResult "req-persistent-2" 15 "linux-cpu" (workerArtifactHash spec))
        readIORef startsRef >>= (@?= 1)
        readIORef requestsRef >>= (@?= [firstRequest, secondRequest])
        stopWorkerSupervisor supervisor
        readIORef stopsRef >>= (@?= 1)
    persistentRestartsCrashedSession = do
        startsRef <- newIORef (0 :: Int)
        stopsRef <- newIORef (0 :: Int)
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            startSession = do
                startNumber <- readIORef startsRef
                writeIORef startsRef (startNumber + 1)
                pure $
                    Right
                        WorkerSession
                            { sessionAdd = \(AcceleratorAddRequest _ leftVal rightVal) ->
                                if startNumber == 0
                                    then pure (Left "worker pipe closed")
                                    else pure (Right (leftVal + rightVal))
                            , stopWorkerSession = modifyIORef' stopsRef (+ 1)
                            }
        supervisor <- persistentWorkerSupervisor spec startSession
        response <- runWorkerRequest supervisor (AcceleratorAddRequest "req-restart" 4 6)
        response
            @?= AcceleratorSucceeded
                (AcceleratorAddResult "req-restart" 10 "linux-cpu" (workerArtifactHash spec))
        readIORef startsRef >>= (@?= 2)
        readIORef stopsRef >>= (@?= 1)
        stopWorkerSupervisor supervisor
        readIORef stopsRef >>= (@?= 2)
    persistentClearsTimedOutSession = do
        startsRef <- newIORef (0 :: Int)
        stopsRef <- newIORef (0 :: Int)
        blockedRequest <- newEmptyMVar
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            startSession = do
                startNumber <- readIORef startsRef
                writeIORef startsRef (startNumber + 1)
                pure $
                    Right
                        WorkerSession
                            { sessionAdd = \(AcceleratorAddRequest _ leftVal rightVal) ->
                                if startNumber == 0
                                    then takeMVar blockedRequest
                                    else pure (Right (leftVal + rightVal))
                            , stopWorkerSession = modifyIORef' stopsRef (+ 1)
                            }
            request = AcceleratorAddRequest "req-timeout" 3 7
        supervisor <- persistentWorkerSupervisor spec startSession
        timedOut <- timeout 100000 (workerAdd supervisor request)
        timedOut @?= Nothing
        readIORef stopsRef >>= (@?= 1)
        response <- runWorkerRequest supervisor request
        response
            @?= AcceleratorSucceeded
                (AcceleratorAddResult "req-timeout" 10 "linux-cpu" (workerArtifactHash spec))
        readIORef startsRef >>= (@?= 2)
        stopWorkerSupervisor supervisor
        readIORef stopsRef >>= (@?= 2)
    supervisorPassesValueThrough = do
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
        response <- runWorkerRequest (addSupervisor spec) (AcceleratorAddRequest "req-f32" 16777216 1)
        response
            @?= AcceleratorSucceeded
                (AcceleratorAddResult "req-f32" 16777216 "linux-cpu" (workerArtifactHash spec))
    alwaysFailingSessionReportsBothCauses = do
        startsRef <- newIORef (0 :: Int)
        stopsRef <- newIORef (0 :: Int)
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            startSession = do
                modifyIORef' startsRef (+ 1)
                pure (Right (WorkerSession (\_ -> pure (Left "worker pipe closed")) (modifyIORef' stopsRef (+ 1))))
        supervisor <- persistentWorkerSupervisor spec startSession
        response <- runWorkerRequest supervisor (AcceleratorAddRequest "req-doomed" 1 2)
        response
            @?= AcceleratorFailed
                ( AcceleratorAddFailure
                    "req-doomed"
                    "accelerator worker failed after one restart: worker pipe closed (initial failure: worker pipe closed)"
                    "linux-cpu"
                    (workerArtifactHash spec)
                )
        readIORef startsRef >>= (@?= 2)
        readIORef stopsRef >>= (@?= 2)
        stopWorkerSupervisor supervisor
        readIORef stopsRef >>= (@?= 2)
    unstartableSessionReportsStartError = do
        stopsRef <- newIORef (0 :: Int)
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            startSession = pure (Left "no worker executable")
        supervisor <- persistentWorkerSupervisor spec startSession
        response <- runWorkerRequest supervisor (AcceleratorAddRequest "req-nostart" 1 2)
        response
            @?= AcceleratorFailed
                ( AcceleratorAddFailure
                    "req-nostart"
                    "accelerator worker failed after one restart: no worker executable (initial failure: no worker executable)"
                    "linux-cpu"
                    (workerArtifactHash spec)
                )
        stopWorkerSupervisor supervisor
        readIORef stopsRef >>= (@?= 0)
    throwingStartReportsExceptionText = do
        startsRef <- newIORef (0 :: Int)
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            startSession = do
                modifyIORef' startsRef (+ 1)
                ioError (userError "spawn failed")
        supervisor <- persistentWorkerSupervisor spec startSession
        response <- runWorkerRequest supervisor (AcceleratorAddRequest "req-spawn" 1 2)
        case response of
            AcceleratorFailed (AcceleratorAddFailure _ message _ _) -> do
                assertBool ("the failure names the restart: " ++ T.unpack message) ("accelerator worker failed after one restart:" `T.isPrefixOf` message)
                assertBool ("the failure carries the start error: " ++ T.unpack message) ("user error (spawn failed)" `T.isInfixOf` message)
            AcceleratorSucceeded succeeded -> assertFailure ("a failed start succeeded: " ++ show succeeded)
        readIORef startsRef >>= (@?= 2)

workerSeamCases :: [TestTree]
workerSeamCases =
    [ testCase "startWorkerSession refuses a spec whose executable is missing" $
        withSystemTempDirectory "hostbootstrap-accelerator-empty" refusesMissingExecutable
    , testCase "startWorkerSession surfaces a worker's non-numeric output" $
        if os == "mingw32"
            then reportUnsupported "a shell-script worker needs a POSIX host"
            else withSystemTempDirectory "hostbootstrap-accelerator-script" surfacesNonNumericOutput
    ]
  where
    refusesMissingExecutable root = do
        let spec = workerSpec root LinuxCpuBackend
        started <- startWorkerSession spec
        case started of
            Left refusal ->
                refusal @?= ("accelerator worker executable not found near " <> T.pack (workerExecutablePath spec))
            Right session -> stopWorkerSession session >> assertFailure "a session started without an executable"
    surfacesNonNumericOutput root = do
        let spec = workerSpec root LinuxCpuBackend
            executable = workerExecutablePath spec
        createDirectoryIfMissing True (takeDirectory executable)
        writeFile executable "#!/bin/sh\nwhile read line; do echo not-a-number; done\n"
        permissions <- getPermissions executable
        setPermissions executable (setOwnerExecutable True permissions)
        started <- startWorkerSession spec
        session <- either (assertFailure . T.unpack) pure started
        outcome <- sessionAdd session (AcceleratorAddRequest "req-script" 1 2) `finally` stopWorkerSession session
        outcome @?= Left "accelerator worker returned non-numeric output: not-a-number"

loopCases :: [TestTree]
loopCases =
    [ markerCase "connection events maintain the daemon readiness marker" connectionEventsMaintainMarker
    , testGroup "the readiness marker is removed by every event that ends a usable connection" markerRemovalCases
    , markerCase "updateDaemonReadiness without a marker path is a no-op for every event" absentMarkerPathIsNoOp
    , testCase "client loop receives a request, runs the worker, sends a correlated response, and stops" loopServesRequest
    , testCase "injected shutdown interrupts a blocked receive and closes the connection" shutdownInterruptsBlockedReceive
    , testCase "idle connection outlives the worker request timeout without reconnecting" idleConnectionOutlivesTimeout
    , testCase "client loop reconnects after a connection exception" loopReconnectsAfterException
    , testCase "a failed connect is reported and the loop reconnects" failedConnectIsReported
    , testCase "a connection that ends before shutdown is closed, reported, and replaced" earlyEndIsReplaced
    , testCase "a worker slower than the request deadline times out with a failure response" slowWorkerTimesOut
    , testCase "a worker that reports failure yields a failure response and a failed-request event" failingWorkerIsReported
    , testCase "a malformed frame is a protocol error, not a disconnect, and the loop reconnects" malformedFrameIsProtocolError
    , testGroup "a wire frame is classified as a request or as the reason it is not one" wireFrameCases
    , testCase "a stop that blocks past the request deadline times the request out without an unbounded retry" blockedStopTimesOut
    , silentPeerCase "a connect deadline abandons a handshake the peer never answers" connectDeadlineAbandonsHandshake
    , silentPeerCase "a connect that never completes ends with DaemonStopping once shutdown turns true" shutdownEndsStalledConnect
    ]
  where
    -- A case whose check receives a readiness-marker path inside a fresh directory that is removed afterwards.
    markerCase title check = testCase title (withMarkerPath check)
    -- A case whose check receives the port of a server that reads the upgrade request and never answers it.
    silentPeerCase title check = testCase title (testWithApplication (pure stalledApplication) check)
    isMalformed (FrameMalformed _) = True
    isMalformed _ = False
    isConnectFailed (DaemonConnectFailed reason) = "shutdown" `T.isInfixOf` reason
    isConnectFailed _ = False
    lastIs expected events = not (null events) && last events == expected
    connectionEventsMaintainMarker readyPath = do
        updateDaemonReadiness (Just readyPath) DaemonConnected
        doesFileExist readyPath >>= (@?= True)
        updateDaemonReadiness (Just readyPath) (DaemonRequestHandled "request")
        doesFileExist readyPath >>= (@?= True)
        updateDaemonReadiness (Just readyPath) DaemonDisconnected
        doesFileExist readyPath >>= (@?= False)
    markerRemovalCases =
        [ markerCase label (markerRemovedBy event)
        | (label, event) <-
            [ ("after a failed connect", DaemonConnectFailed "x")
            , ("after stopping", DaemonStopping)
            , ("after a protocol error", DaemonProtocolError "bad frame")
            ]
        ]
    markerRemovedBy event readyPath = do
        updateDaemonReadiness (Just readyPath) DaemonConnected
        doesFileExist readyPath >>= (@?= True)
        updateDaemonReadiness (Just readyPath) event
        doesFileExist readyPath >>= (@?= False)
    absentMarkerPathIsNoOp readyPath = do
        updateDaemonReadiness (Just readyPath) DaemonConnected
        forM_
            [ DaemonConnected
            , DaemonConnectFailed "x"
            , DaemonDisconnected
            , DaemonProtocolError "bad frame"
            , DaemonRequestHandled "r"
            , DaemonRequestTimedOut "r"
            , DaemonRequestFailed "r" "m"
            , DaemonStopping
            ]
            (updateDaemonReadiness Nothing)
        doesFileExist readyPath >>= (@?= True)
    loopServesRequest = do
        sentRef <- newIORef []
        eventsRef <- newIORef []
        receivedRef <- newIORef False
        shutdownRef <- newIORef False
        let req = AcceleratorAddRequest "req-loop" 10 5
            spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            supervisor = addSupervisor spec
            recordEvent event = modifyIORef' eventsRef (++ [event])
            connection =
                DaemonConnection
                    { receiveRequest = do
                        alreadyReceived <- readIORef receivedRef
                        if alreadyReceived
                            then pure FrameClosed
                            else do
                                writeIORef receivedRef True
                                pure (FrameRequest req)
                    , sendResponse = \response -> do
                        modifyIORef' sentRef (++ [response])
                        writeIORef shutdownRef True
                    , closeConnection = pure ()
                    }
            transport =
                DaemonTransport
                    { connectDaemon = pure (Right connection)
                    , shouldShutdown = readIORef shutdownRef
                    , onDaemonEvent = recordEvent
                    }
        runLoopWithin (DaemonClientConfig 0 1000000) supervisor transport
        sent <- readIORef sentRef
        sent @?= [AcceleratorSucceeded (AcceleratorAddResult "req-loop" 15 "linux-cpu" (workerArtifactHash spec))]
        events <- readIORef eventsRef
        events @?= [DaemonConnected, DaemonRequestHandled "req-loop", DaemonStopping]
    shutdownInterruptsBlockedReceive = do
        receiveStarted <- newEmptyMVar
        blockedReceive <- newEmptyMVar
        shutdownRef <- newIORef False
        closedRef <- newIORef False
        eventsRef <- newIORef []
        let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            connection =
                DaemonConnection
                    { receiveRequest = do
                        putMVar receiveStarted ()
                        takeMVar blockedReceive
                    , sendResponse = \_ -> pure ()
                    , closeConnection = writeIORef closedRef True
                    }
            transport =
                DaemonTransport
                    { connectDaemon = pure (Right connection)
                    , shouldShutdown = readIORef shutdownRef
                    , onDaemonEvent = \event -> modifyIORef' eventsRef (++ [event])
                    }
        void . forkIO $ do
            takeMVar receiveStarted
            writeIORef shutdownRef True
        runLoopWithin (DaemonClientConfig 0 10000000) (addSupervisor spec) transport
        readIORef closedRef >>= (@?= True)
        readIORef eventsRef >>= (@?= [DaemonConnected, DaemonStopping])
    idleConnectionOutlivesTimeout = do
        shutdownRef <- newIORef False
        eventsRef <- newIORef []
        receivedRef <- newIORef False
        let req = AcceleratorAddRequest "req-after-idle" 4 5
            spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            connection =
                DaemonConnection
                    { receiveRequest = do
                        received <- readIORef receivedRef
                        if received
                            then pure FrameClosed
                            else do
                                threadDelay 100000
                                writeIORef receivedRef True
                                pure (FrameRequest req)
                    , sendResponse = \_ -> writeIORef shutdownRef True
                    , closeConnection = pure ()
                    }
            transport =
                DaemonTransport
                    { connectDaemon = pure (Right connection)
                    , shouldShutdown = readIORef shutdownRef
                    , onDaemonEvent = \event -> modifyIORef' eventsRef (++ [event])
                    }
        runLoopWithin (DaemonClientConfig 0 10000) (addSupervisor spec) transport
        readIORef eventsRef >>= (@?= [DaemonConnected, DaemonRequestHandled "req-after-idle", DaemonStopping])
    loopReconnectsAfterException = do
        attemptsRef <- newIORef (0 :: Int)
        sentRef <- newIORef []
        eventsRef <- newIORef []
        shutdownRef <- newIORef False
        let req = AcceleratorAddRequest "req-reconnect" 2 8
            spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
            supervisor = addSupervisor spec
            recordEvent event = modifyIORef' eventsRef (++ [event])
            brokenConnection =
                DaemonConnection
                    { receiveRequest = ioError (userError "socket closed")
                    , sendResponse = \_ -> pure ()
                    , closeConnection = pure ()
                    }
            healthyConnection =
                DaemonConnection
                    { receiveRequest = pure (FrameRequest req)
                    , sendResponse = \response -> do
                        modifyIORef' sentRef (++ [response])
                        writeIORef shutdownRef True
                    , closeConnection = pure ()
                    }
            transport =
                DaemonTransport
                    { connectDaemon = do
                        attempts <- readIORef attemptsRef
                        writeIORef attemptsRef (attempts + 1)
                        pure (Right (if attempts == 0 then brokenConnection else healthyConnection))
                    , shouldShutdown = readIORef shutdownRef
                    , onDaemonEvent = recordEvent
                    }
        runLoopWithin (DaemonClientConfig 0 1000000) supervisor transport
        sent <- readIORef sentRef
        sent @?= [AcceleratorSucceeded (AcceleratorAddResult "req-reconnect" 10 "linux-cpu" (workerArtifactHash spec))]
        events <- readIORef eventsRef
        events @?= [DaemonConnected, DaemonDisconnected, DaemonConnected, DaemonRequestHandled "req-reconnect", DaemonStopping]
    failedConnectIsReported = do
        rig <- newLoopRig
        healthy <- scriptedConnection rig [FrameRequest loopRequest]
        transport <- scriptedTransport rig [pure (Left "connection refused"), pure (Right healthy)]
        runLoopWithin (DaemonClientConfig 0 1000000) (addSupervisor loopSpec) transport
        rigEvents rig >>= (@?= [DaemonConnectFailed "connection refused", DaemonConnected, DaemonRequestHandled "req-branch", DaemonStopping])
        rigSent rig >>= (@?= [loopSuccess 15])
    earlyEndIsReplaced = do
        rig <- newLoopRig
        closedEarly <- scriptedConnection rig []
        healthy <- scriptedConnection rig [FrameRequest loopRequest]
        transport <- scriptedTransport rig [pure (Right closedEarly), pure (Right healthy)]
        runLoopWithin (DaemonClientConfig 0 1000000) (addSupervisor loopSpec) transport
        rigEvents rig
            >>= (@?= [DaemonConnected, DaemonDisconnected, DaemonConnected, DaemonRequestHandled "req-branch", DaemonStopping])
        -- One close for the early end, one for the shutdown of the healthy connection.
        rigCloses rig >>= (@?= 2)
    slowWorkerTimesOut = do
        rig <- newLoopRig
        healthy <- scriptedConnection rig [FrameRequest loopRequest]
        transport <- scriptedTransport rig [pure (Right healthy)]
        let slow = workerSupervisor loopSpec (\_ -> threadDelay 5000000 >> pure (Right 0))
        runLoopWithin (DaemonClientConfig 0 50000) slow transport
        rigEvents rig >>= (@?= [DaemonConnected, DaemonRequestTimedOut "req-branch", DaemonStopping])
        rigSent rig >>= (@?= [loopFailure "accelerator worker timeout"])
    failingWorkerIsReported = do
        rig <- newLoopRig
        healthy <- scriptedConnection rig [FrameRequest loopRequest]
        transport <- scriptedTransport rig [pure (Right healthy)]
        let failing = workerSupervisor loopSpec (\_ -> pure (Left "worker rejected input"))
        runLoopWithin (DaemonClientConfig 0 1000000) failing transport
        rigEvents rig >>= (@?= [DaemonConnected, DaemonRequestFailed "req-branch" "worker rejected input", DaemonStopping])
        rigSent rig >>= (@?= [loopFailure "worker rejected input"])
    malformedFrameIsProtocolError = do
        rig <- newLoopRig
        garbled <- scriptedConnection rig [FrameMalformed "unexpected end of accelerator CBOR message"]
        healthy <- scriptedConnection rig [FrameRequest loopRequest]
        transport <- scriptedTransport rig [pure (Right garbled), pure (Right healthy)]
        runLoopWithin (DaemonClientConfig 0 1000000) (addSupervisor loopSpec) transport
        rigEvents rig
            >>= (@?= [DaemonConnected, DaemonProtocolError "unexpected end of accelerator CBOR message", DaemonConnected, DaemonRequestHandled "req-branch", DaemonStopping])
        rigCloses rig >>= (@?= 2)
    wireFrameCases =
        [ testCase "an encoded request is a request" $
            classifyDaemonFrame (encodeAcceleratorMessage (AcceleratorRequest loopRequest)) @?= FrameRequest loopRequest
        , testCase "garbage bytes carry the decoder's refusal" $
            classifyDaemonFrame "\255"
                @?= either FrameMalformed (const FrameClosed) (decodeAcceleratorMessage "\255")
        , testCase "garbage bytes are malformed, not closed" $
            assertBool "garbage must not classify as a request or a close" (isMalformed (classifyDaemonFrame "\255"))
        , testCase "a result message is not a request" resultMessageIsNotARequest
        , testCase "a failure message is not a request" failureMessageIsNotARequest
        ]
    resultMessageIsNotARequest =
        classifyDaemonFrame (encodeAcceleratorMessage (AcceleratorResult (AcceleratorAddResult "r" 1 "linux-cpu" "h")))
            @?= FrameMalformed "unexpected accelerator message type: result"
    failureMessageIsNotARequest =
        classifyDaemonFrame (encodeAcceleratorMessage (AcceleratorFailure (AcceleratorAddFailure "r" "m" "linux-cpu" "h")))
            @?= FrameMalformed "unexpected accelerator message type: failure"
    blockedStopTimesOut = do
        rig <- newLoopRig
        startsRef <- newIORef (0 :: Int)
        stopsRef <- newIORef (0 :: Int)
        blockedStop <- newEmptyMVar
        let startSession = do
                modifyIORef' startsRef (+ 1)
                pure $
                    Right
                        WorkerSession
                            { sessionAdd = \_ -> pure (Left "worker pipe closed")
                            , stopWorkerSession = modifyIORef' stopsRef (+ 1) >> takeMVar blockedStop
                            }
        supervisor <- persistentWorkerSupervisor loopSpec startSession
        healthy <- scriptedConnection rig [FrameRequest loopRequest]
        transport <- scriptedTransport rig [pure (Right healthy)]
        runLoopWithin (DaemonClientConfig 0 1000000) supervisor transport
        rigEvents rig >>= (@?= [DaemonConnected, DaemonRequestTimedOut "req-branch", DaemonStopping])
        rigSent rig >>= (@?= [loopFailure "accelerator worker timeout"])
        -- The deadline interrupted the first stop; swallowing it would have started a second session.
        readIORef startsRef >>= (@?= 1)
        readIORef stopsRef >>= (@?= 1)
    connectDeadlineAbandonsHandshake port = do
        endpoint <- endpointOnPort port
        let transport = webSocketDaemonTransportBounded 200000 endpoint (pure False)
        outcome <- timeout 5000000 (connectDaemon transport)
        case outcome of
            Nothing -> assertFailure "the bounded connect did not return"
            Just (Right _) -> assertFailure "a connect to a silent peer succeeded"
            Just (Left reason) ->
                assertBool ("unexpected refusal: " ++ T.unpack reason) ("did not complete within" `T.isInfixOf` reason)
    shutdownEndsStalledConnect port = do
        endpoint <- endpointOnPort port
        rig <- newLoopRig
        let base = webSocketDaemonTransportBounded 600000000 endpoint (readIORef (rigShutdown rig))
            transport = base{onDaemonEvent = \event -> modifyIORef' (rigEventsRef rig) (++ [event])}
        void . forkIO $ threadDelay 300000 >> writeIORef (rigShutdown rig) True
        runLoopWithin (DaemonClientConfig 1000 1000000) (addSupervisor loopSpec) transport
        events <- rigEvents rig
        assertBool "a connection was reported for a peer that never answered" (DaemonConnected `notElem` events)
        assertBool ("the loop did not end with DaemonStopping: " ++ show events) (lastIs DaemonStopping events)
        assertBool ("the abandoned connect was not reported: " ++ show events) (any isConnectFailed events)

-- | A server that reads the upgrade request and never answers it.
stalledApplication :: Application
stalledApplication _ _ = forever (threadDelay 1000000)

endpointOnPort :: Int -> IO WebSocketEndpoint
endpointOnPort port =
    either (assertFailure . T.unpack) pure $
        parseWebSocketEndpoint ("ws://127.0.0.1:" ++ show port ++ "/api/accelerator/daemon")

loopSpec :: WorkerSpec
loopSpec = workerSpec "/tmp/accelerator" LinuxCpuBackend

loopRequest :: AcceleratorAddRequest
loopRequest = AcceleratorAddRequest "req-branch" 10 5

loopSuccess :: Float -> AcceleratorResponse
loopSuccess value = AcceleratorSucceeded (AcceleratorAddResult "req-branch" value "linux-cpu" (workerArtifactHash loopSpec))

loopFailure :: T.Text -> AcceleratorResponse
loopFailure message = AcceleratorFailed (AcceleratorAddFailure "req-branch" message "linux-cpu" (workerArtifactHash loopSpec))

-- | What one loop case observes: the sent responses, the emitted events, the closes, and the shutdown flag.
data LoopRig = LoopRig
    { rigSentRef :: IORef [AcceleratorResponse]
    , rigEventsRef :: IORef [DaemonEvent]
    , rigClosesRef :: IORef Int
    , rigShutdown :: IORef Bool
    }

newLoopRig :: IO LoopRig
newLoopRig = LoopRig <$> newIORef [] <*> newIORef [] <*> newIORef 0 <*> newIORef False

rigSent :: LoopRig -> IO [AcceleratorResponse]
rigSent = readIORef . rigSentRef

rigEvents :: LoopRig -> IO [DaemonEvent]
rigEvents = readIORef . rigEventsRef

rigCloses :: LoopRig -> IO Int
rigCloses = readIORef . rigClosesRef

{- | A connection that yields the given frames in order and then a clean close. Any
response it is sent raises the rig's shutdown flag, which ends the loop.
-}
scriptedConnection :: LoopRig -> [DaemonFrame] -> IO DaemonConnection
scriptedConnection rig frames = do
    remaining <- newIORef frames
    pure
        DaemonConnection
            { receiveRequest =
                atomicModifyIORef' remaining $ \queued ->
                    case queued of
                        [] -> ([], FrameClosed)
                        frame : rest -> (rest, frame)
            , sendResponse = \response -> do
                modifyIORef' (rigSentRef rig) (++ [response])
                writeIORef (rigShutdown rig) True
            , closeConnection = modifyIORef' (rigClosesRef rig) (+ 1)
            }

-- | A transport whose successive connect attempts are the given actions; once spent, every attempt fails.
scriptedTransport :: LoopRig -> [IO (Either T.Text DaemonConnection)] -> IO DaemonTransport
scriptedTransport rig attempts = do
    remaining <- newIORef attempts
    pure
        DaemonTransport
            { connectDaemon =
                join . atomicModifyIORef' remaining $ \queued ->
                    case queued of
                        [] -> ([], pure (Left "no scripted connect attempt left"))
                        attempt : rest -> (rest, attempt)
            , shouldShutdown = readIORef (rigShutdown rig)
            , onDaemonEvent = \event -> modifyIORef' (rigEventsRef rig) (++ [event])
            }

-- | A readiness-marker path inside a fresh directory that is removed afterwards.
withMarkerPath :: (FilePath -> IO a) -> IO a
withMarkerPath action =
    withSystemTempDirectory "hostbootstrap-accelerator-ready" $ \dir -> action (dir </> "ready")

addSupervisor :: WorkerSpec -> WorkerSupervisor
addSupervisor spec =
    workerSupervisor spec $
        \(AcceleratorAddRequest _ leftVal rightVal) -> pure (Right (leftVal + rightVal))

{- | The real per-lane worker gate (accelerator_daemon.md § Tests): on a host whose
detected substrate has an accelerator lane AND whose build toolchain resolves,
generate the worker source, build it with the REAL compiler (@nvcc@ / @clang++@ /
@swiftc@), run the subprocess, and assert it computes @1.5 + 2.25 = 3.75@ with a
real artifact hash. When the toolchain is absent (a host with no compiler for the
lane) the case is a no-op skip — the install/ensure side is the ensure-reconcilers phase's gate, this
is the build-and-run side. It builds WITHOUT ensure ('buildWorkerArtifact'), so it
never triggers an install. On this host's detected substrate it exercises the real
lane: e.g. on Windows GPU it builds the CUDA worker with @nvcc -ccbin \<msvc\>@ and
runs it on the GPU; on a Linux CPU host it builds the C++ worker with @clang++@.
Because @detect@ only classifies @linux-gpu@ / @windows-gpu@ when @nvidia-smi@
answers, a GPU lane implies a usable device, so the run is sound.
-}
realWorkerCases :: [TestTree]
realWorkerCases =
    [ testCase "detected-substrate worker builds and computes 1.5 + 2.25 = 3.75 (guarded on toolchain)" smokeDetectedSubstrate
    ]
  where
    smokeDetectedSubstrate = do
        detected <- detect
        case detected of
            Left failure -> assertFailure ("substrate detection failed: " ++ show failure)
            Right sub -> smokeSubstrate sub
    smokeSubstrate sub =
        case acceleratorBackendForSubstrate sub of
            Left refusal -> reportUnsupported ("no accelerator lane on this substrate: " ++ show refusal)
            Right lane -> do
                cfg <- buildHostConfig sub
                if not (all (\t -> isJust (resolveMaybe cfg t)) (neededTools lane))
                    then reportUnsupported ("the " ++ describeToolchain lane ++ " is not installed on this host")
                    else smokeLane cfg lane
    -- The lane and the compilers its worker build needs, as the unsupported-host message names them.
    describeToolchain lane = show lane ++ " lane's toolchain " ++ show (neededTools lane)
    -- The toolchain resolves: build the worker for real, send it two requests, and always stop it and remove the build root.
    smokeLane cfg lane = do
        -- A fresh root each run, so the atomic build executes every time.
        tmp <- getTemporaryDirectory
        (root, rootHandle) <- openTempFile tmp "hostbootstrap-accelerator-smoke"
        hClose rootHandle
        removeFile root
        spec <- buildWorkerArtifact cfg root lane
        started <- startWorkerSession spec
        session <- either (assertFailure . T.unpack) pure started
        (first, second) <-
            ( do
                first <- sessionAdd session (AcceleratorAddRequest "smoke-1" 1.5 2.25)
                second <- sessionAdd session (AcceleratorAddRequest "smoke-2" 16777216 1)
                pure (first, second)
            )
                `finally` (stopWorkerSession session >> removePathForcibly root)
        first @?= Right 3.75
        -- Every backend implements Float32 semantics;
        -- 2^24 + 1 rounds back to 2^24.
        second @?= Right 16777216
        assertBool
            "worker artifact hash is 16 lowercase hex chars"
            (isStableHash (workerArtifactHash spec))

{- | The compiler(s) each lane's worker build resolves; the smoke runs only when all
of them are present on the host (so it is a skip on a toolchain-less host).
-}

{- | A named, visible outcome for a lane the host cannot build, never a silent pass: the
case states which lane and toolchain were unsupported. It does not fail, because a host
without the lane's compiler (this suite also runs on hosts with none) is an unmet
prerequisite, not a regression; the host a lane is accepted on carries its compiler, and
there the case builds and runs the worker.
-}
reportUnsupported :: String -> IO ()
reportUnsupported reason = putStrLn ("Unsupported: " ++ reason)

-- | Every client-loop case runs under a bound so a regression fails instead of hanging the suite.
runLoopWithin :: DaemonClientConfig -> WorkerSupervisor -> DaemonTransport -> IO ()
runLoopWithin clientConfig supervisor transport = do
    outcome <- timeout 10000000 (runDaemonClientLoop clientConfig supervisor transport)
    maybe (assertFailure "the daemon client loop did not return within 10 seconds") pure outcome

neededTools :: AcceleratorBackend -> [HostTool]
neededTools AppleMetalBackend = [Swiftc, Xcrun]
neededTools LinuxCpuBackend = [Clangxx]
neededTools LinuxGpuBackend = [Nvcc]
neededTools WindowsGpuBackend = [Nvcc, MsvcCl]

isStableHash :: T.Text -> Bool
isStableHash h = T.length h == 16 && T.all (`elem` ("0123456789abcdef" :: String)) h

-- | A CBOR text string of fewer than 24 bytes.
cborText :: T.Text -> BS.ByteString
cborText value = BS.cons (0x60 + fromIntegral (BS.length utf8)) utf8
  where
    utf8 = TextEncoding.encodeUtf8 value

-- | A CBOR double.
cborDouble :: Double -> BS.ByteString
cborDouble value = BS.cons 0xfb (LBS.toStrict (toLazyByteString (word64BE (castDoubleToWord64 value))))

-- | A definite-length CBOR map of fewer than 24 entries.
cborMap :: [(BS.ByteString, BS.ByteString)] -> BS.ByteString
cborMap entries = BS.concat (header : concatMap (\(key, value) -> [key, value]) entries)
  where
    header = BS.singleton (0xa0 + fromIntegral (length entries))

-- | Hand-built wires, each refused for one named reason.
malformedWires :: [(String, BS.ByteString, Either T.Text AcceleratorMessage)]
malformedWires = messageWires ++ fieldTypeWires ++ structureWires
  where
    validRequest = AcceleratorRequest (AcceleratorAddRequest "req-1" 1.25 2.75)
    -- Wires refused for what the message as a whole carries: extra bytes, an unknown type, a missing field.
    messageWires =
        [
            ( "an encoded request plus one extra byte"
            , encodeAcceleratorMessage validRequest <> BS.singleton 0
            , Left "trailing bytes after accelerator CBOR message"
            )
        ,
            ( "an unknown message type"
            , cborMap [(cborText "type", cborText "bogus")]
            , Left "unknown accelerator message type: bogus"
            )
        ,
            ( "a request without requestId"
            , cborMap [(cborText "type", cborText "request")]
            , Left "missing accelerator CBOR field: requestId"
            )
        ]
    -- Wires refused because a field holds the wrong CBOR type.
    fieldTypeWires =
        [
            ( "a requestId encoded as a double"
            , cborMap [(cborText "type", cborText "request"), (cborText "requestId", cborDouble 1)]
            , Left "accelerator CBOR field is not text: requestId"
            )
        ,
            ( "a left operand encoded as text"
            , cborMap [(cborText "type", cborText "request"), (cborText "requestId", cborText "r"), (cborText "left", cborText "x")]
            , Left "accelerator CBOR field is not a double: left"
            )
        ]
    -- Wires refused for their CBOR structure: an indefinite length, truncation, an unsupported value, a repeated field.
    structureWires =
        [
            ( "a map header with additional information 31"
            , BS.pack [0xbf]
            , Left "indefinite CBOR lengths are not supported"
            )
        ,
            ( "a truncated message"
            , BS.init (encodeAcceleratorMessage validRequest)
            , Left "unexpected end of accelerator CBOR message"
            )
        ,
            ( "a value of an unsupported major type"
            , cborMap [(cborText "type", BS.singleton 0x01)]
            , Left "unsupported accelerator CBOR value byte 0x01"
            )
        ,
            ( "a map with two requestId entries"
            , duplicateRequestIdWire
            , Left "duplicate accelerator CBOR field: requestId"
            )
        ]
    duplicateRequestIdWire =
        cborMap
            [ (cborText "type", cborText "request")
            , (cborText "requestId", cborText "a")
            , (cborText "requestId", cborText "b")
            ]
