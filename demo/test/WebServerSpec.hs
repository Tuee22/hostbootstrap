{-# LANGUAGE OverloadedStrings #-}

module WebServerSpec (tests) where

import Control.Concurrent (MVar, ThreadId, forkFinally, forkIO, getNumCapabilities, killThread, newEmptyMVar, putMVar, rtsSupportsBoundThreads, takeMVar, threadDelay)
import Control.Exception (SomeException, bracket, finally, fromException, onException, try)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LBS
import qualified Data.ByteString.Lazy.Char8 as LBS8
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isInfixOf)
import qualified Data.Text as T
import HostBootstrap.Network (Port, mkPort)
import HostBootstrapDemo.Accelerator (AcceleratorBackend (LinuxCpuBackend), workerSpec)
import HostBootstrapDemo.Accelerator.Daemon (DaemonClientConfig (DaemonClientConfig), DaemonEvent (DaemonConnected, DaemonDisconnected), DaemonTransport (onDaemonEvent), parseWebSocketEndpoint, runDaemonClientLoop, webSocketDaemonTransportWithShutdown, workerSupervisor)
import HostBootstrapDemo.Accelerator.Protocol (AcceleratorMessage (..), decodeAcceleratorMessage, encodeAcceleratorMessage)
import HostBootstrapDemo.Web.Api (AcceleratorAddFailure (AcceleratorAddFailure), AcceleratorAddResult (AcceleratorAddResult), addRequestId, mkAcceleratorAddRequest)
import HostBootstrapDemo.Web.Server (AcceleratorHub, acceleratorDaemonConnected, acceleratorDispatch, acceleratorIngressApp, appAtDurableRoot, appAtMarkerPath, bindListenerSocket, newAcceleratorHub, parseAcceleratorAddRequest, runLinkedListeners, serveWebWithConfig)
import Network.HTTP.Types (Method, methodGet, methodPost, methodPut, status200, status404, status405, status503)
import Network.Socket (SockAddr (SockAddrInet), Socket, close, getSocketName)
import qualified Network.Socket as NS
import Network.Socket.ByteString (recv, sendAll)
import Network.Wai (Application, Response, defaultRequest, pathInfo, queryString, requestMethod, responseStatus, responseToStream)
import Network.Wai.Handler.Warp (openFreePort, testWithApplication)
import Network.Wai.Internal (ResponseReceived (ResponseReceived))
import qualified Network.WebSockets as WS
import System.Directory (createDirectory, doesDirectoryExist, getTemporaryDirectory, listDirectory, removeFile, removePathForcibly)
import System.FilePath ((</>))
import System.IO (hClose, openTempFile)
import System.IO.Error (isAlreadyInUseError)
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "WebServerSpec"
        [ testCase "the accelerator add request refuses what its contract names and decodes the id as UTF-8" $ do
            let parse query = parseAcceleratorAddRequest defaultRequest{queryString = query}
                refused query = either (const True) (const False) (parse query)
            assertBool "left missing" (refused [("right", Just "1")])
            assertBool "left non-numeric" (refused [("left", Just "abc"), ("right", Just "1")])
            assertBool "left NaN" (refused [("left", Just "NaN"), ("right", Just "1")])
            assertBool "left overflowing" (refused [("left", Just "1e39"), ("right", Just "1")])
            assertBool "right infinite" (refused [("left", Just "1"), ("right", Just "Infinity")])
            assertBool "invalid UTF-8 id" (refused [("requestId", Just "\xff"), ("left", Just "1"), ("right", Just "2")])
            parse [("requestId", Just "\xc3\xa9"), ("left", Just "1"), ("right", Just "2.5")] @?= Right (mkAcceleratorAddRequest "\233" 1 2.5)
            parse [("left", Just "1"), ("right", Just "2")] @?= Right (mkAcceleratorAddRequest "web-ui" 1 2)
        , testCase "accelerator dispatch has no in-process fallback" $ do
            hub <- newAcceleratorHub
            response <- acceleratorDispatch hub (mkAcceleratorAddRequest "no-daemon" 1.5 2.25)
            responseStatus response @?= status503
        , testCase "durable marker POST writes on disk and GET reads it" $
            withTemporaryDirectory $ \root -> do
                hub <- newAcceleratorHub
                let durableApp = appAtDurableRoot root "test" hub
                    expected = "hostbootstrap-destroy-up-v1" :: BS.ByteString
                posted <- requestDurableMarker durableApp methodPost
                responseStatus posted @?= status200
                BS.readFile (root </> "marker") >>= (@?= expected)
                fetched <- requestDurableMarker durableApp methodGet
                responseStatus fetched @?= status200
                responseBody fetched >>= (@?= LBS.fromStrict expected)
        , testCase "the marker route reads and writes only the one marker file it is given" $
            withTemporaryDirectory $ \root -> do
                hub <- newAcceleratorHub
                let markerFile = root </> "granted-marker"
                    durableApp = appAtMarkerPath markerFile "test" hub
                posted <- requestDurableMarker durableApp methodPost
                responseStatus posted @?= status200
                BS.readFile markerFile >>= (@?= "hostbootstrap-destroy-up-v1")
                listDirectory root >>= (@?= ["granted-marker"])
                -- A directory the engine never created is the engine's refusal to surface, not a directory this module makes.
                absent <- try (requestDurableMarker (appAtMarkerPath (root </> "absent" </> "marker") "test" hub) methodPost) :: IO (Either SomeException Response)
                assertBool "the marker route created a directory of its own" (either (const True) (const False) absent)
                doesDirectoryExist (root </> "absent") >>= assertBool "the marker route created a directory of its own" . not
        , testCase "the web server owns no durable location and creates no directory" $ do
            serverSource <- readFile "src/HostBootstrapDemo/Web/Server.hs"
            assertBool "the web server names the in-node durable literal" (not ("/var/lib/hostbootstrap-demo-data" `isInfixOf` serverSource))
            assertBool "the web server creates or checks a directory" (not (any (`isInfixOf` serverSource) ["createDirectoryIfMissing", "doesDirectoryExist"]))
        , testCase "durable marker returns 404 before write and rejects unsupported methods" $
            withTemporaryDirectory $ \root -> do
                hub <- newAcceleratorHub
                let durableApp = appAtDurableRoot root "test" hub
                missing <- requestDurableMarker durableApp methodGet
                responseStatus missing @?= status404
                rejected <- requestDurableMarker durableApp methodPut
                responseStatus rejected @?= status405
        , testCase "dedicated ingress carries a real WebSocket request" $ do
            hub <- newAcceleratorHub
            testWithApplication (pure (acceleratorIngressApp hub)) $ \port -> do
                ready <- newEmptyMVar
                (daemonThread, daemonOutcome) <- spawnDaemon (fakeDaemon ready port)
                ( do
                        takeWithin "fake daemon connection" ready
                        connected <- waitUntil 100 (acceleratorDaemonConnected hub)
                        assertBool "server registered the socket peer" connected
                        response <- acceleratorDispatch hub (mkAcceleratorAddRequest "socket" 1.5 2.25)
                        assertDaemonCompleted daemonOutcome
                        responseStatus response @?= status200
                    )
                    `finally` killThread daemonThread
        , testCase "busy request does not disconnect the healthy in-flight peer" $ do
            hub <- newAcceleratorHub
            testWithApplication (pure (acceleratorIngressApp hub)) $ \port -> do
                ready <- newEmptyMVar
                received <- newEmptyMVar
                release <- newEmptyMVar
                firstResult <- newEmptyMVar
                (daemonThread, daemonOutcome) <- spawnDaemon (blockingDaemon ready received release port)
                ( do
                        takeWithin "blocking daemon connection" ready
                        connected <- waitUntil 100 (acceleratorDaemonConnected hub)
                        assertBool "server registered the socket peer" connected
                        _ <- forkIO (acceleratorDispatch hub (mkAcceleratorAddRequest "first" 1 2) >>= putMVar firstResult)
                        takeWithin "first request delivery" received
                        busyOutcome <- timeout 5000000 (acceleratorDispatch hub (mkAcceleratorAddRequest "busy" 10 20))
                        busy <- maybe (assertFailure "busy request queued on the peer lock") pure busyOutcome
                        responseStatus busy @?= status503
                        putMVar release ()
                        first <- takeWithin "first request response" firstResult
                        assertDaemonCompleted daemonOutcome
                        responseStatus first @?= status200
                    )
                    `finally` killThread daemonThread
        , testCase "public HTTP listener rejects daemon WebSocket registration" $ do
            hub <- newAcceleratorHub
            testWithApplication (pure (app "test" hub)) $ \port -> do
                outcome <- try (WS.runClient "127.0.0.1" port "/api/accelerator/daemon" (const (pure ()))) :: IO (Either SomeException ())
                case outcome of
                    Right () -> assertFailure "the public application upgraded a daemon connection"
                    Left failure -> case fromException failure of
                        Just (WS.RequestRejected _ rejection) -> WS.responseCode rejection @?= 404
                        Just (WS.MalformedResponse rejection _) -> WS.responseCode rejection @?= 404
                        _ -> assertFailure ("the public listener did not answer the handshake with a rejection: " ++ show failure)
                registered <- acceleratorDaemonConnected hub
                assertBool "a refused public handshake registered a daemon" (not registered)
        , testCase "every mis-correlated, undecodable, echoed, failed, or vanished daemon reply is a 503" $ do
            let replies =
                    [ ("a result for another request id", "request-id mismatch: expected req-1, got someone-else", \_ conn -> WS.sendBinaryData conn (encodeAcceleratorMessage (AcceleratorResult (AcceleratorAddResult "someone-else" 1 "b" "h"))))
                    , ("garbage bytes", "accelerator daemon unavailable: ", \_ conn -> WS.sendBinaryData conn ("\255\255 not a frame" :: BS.ByteString))
                    , ("an echoed request", "daemon returned a request message", \request conn -> WS.sendBinaryData conn (encodeAcceleratorMessage (AcceleratorRequest request)))
                    , ("a daemon failure", "boom", \request conn -> WS.sendBinaryData conn (encodeAcceleratorMessage (AcceleratorFailure (AcceleratorAddFailure (addRequestId request) "boom" "b" "h"))))
                    , ("a close before replying", "accelerator daemon unavailable: ", \_ conn -> WS.sendClose conn ("bye" :: BS.ByteString))
                    ]
            mapM_
                ( \(label, expectedReason, reply) -> do
                    hub <- newAcceleratorHub
                    testWithApplication (pure (acceleratorIngressApp hub)) $ \port -> do
                        ready <- newEmptyMVar
                        (daemonThread, _) <-
                            spawnDaemon $
                                WS.runClient "127.0.0.1" port "/api/accelerator/daemon" $ \conn -> do
                                    putMVar ready ()
                                    raw <- WS.receiveData conn :: IO BS.ByteString
                                    case decodeAcceleratorMessage raw of
                                        Right (AcceleratorRequest request) -> reply request conn
                                        _ -> pure ()
                        ( do
                                takeWithin "scripted daemon connection" ready
                                connected <- waitUntil 100 (acceleratorDaemonConnected hub)
                                assertBool "server registered the socket peer" connected
                                outcome <- timeout 20000000 (acceleratorDispatch hub (mkAcceleratorAddRequest "req-1" 1 2))
                                response <- maybe (assertFailure (label ++ ": the dispatch did not answer")) pure outcome
                                assertBool (label ++ " was not a 503") (responseStatus response == status503)
                                body <- responseBody response
                                assertBool (label ++ " carried the wrong reason: " ++ show body) (expectedReason `isInfixOf` map (toEnum . fromEnum) (LBS8.unpack body))
                            )
                            `finally` killThread daemonThread
                )
                replies
        , testCase "a second daemon replaces the first, whose close does not clear the hub" $ do
            hub <- newAcceleratorHub
            testWithApplication (pure (acceleratorIngressApp hub)) $ \port -> do
                firstReady <- newEmptyMVar
                firstClosed <- newEmptyMVar
                (firstThread, _) <-
                    spawnDaemon $
                        WS.runClient "127.0.0.1" port "/api/accelerator/daemon" $ \conn -> do
                            putMVar firstReady ()
                            -- Blocks until the hub closes this socket on replacement.
                            _ <- try (WS.receiveData conn :: IO BS.ByteString) :: IO (Either SomeException BS.ByteString)
                            putMVar firstClosed ()
                secondReady <- newEmptyMVar
                ( do
                        takeWithin "first daemon connection" firstReady
                        registered <- waitUntil 100 (acceleratorDaemonConnected hub)
                        assertBool "the first daemon was not registered" registered
                        (secondThread, secondOutcome) <- spawnDaemon (fakeDaemon secondReady port)
                        ( do
                                takeWithin "second daemon connection" secondReady
                                takeWithin "the first daemon's socket closing" firstClosed
                                stillConnected <- waitUntil 100 (acceleratorDaemonConnected hub)
                                assertBool "the first daemon's close cleared the replacing peer" stillConnected
                                response <- acceleratorDispatch hub (mkAcceleratorAddRequest "second" 1.5 2.25)
                                assertDaemonCompleted secondOutcome
                                responseStatus response @?= status200
                            )
                            `finally` killThread secondThread
                    )
                    `finally` killThread firstThread
        , testCase "the daemon ingress rejects a browser Origin and any other path, registering no peer" $ do
            hub <- newAcceleratorHub
            testWithApplication (pure (acceleratorIngressApp hub)) $ \port -> do
                let rejected label path headers = do
                        outcome <- try (WS.runClientWith "127.0.0.1" port path WS.defaultConnectionOptions headers (const (pure ()))) :: IO (Either SomeException ())
                        case outcome of
                            Right () -> assertFailure (label ++ " was upgraded")
                            Left failure -> case fromException failure of
                                Just (WS.RequestRejected _ _) -> pure ()
                                Just (WS.MalformedResponse _ _) -> pure ()
                                _ -> assertFailure (label ++ " was not answered with a handshake rejection: " ++ show failure)
                        registered <- acceleratorDaemonConnected hub
                        assertBool (label ++ " registered a daemon") (not registered)
                rejected "a browser Origin" "/api/accelerator/daemon" [("Origin", "http://evil.test")]
                rejected "a foreign path" "/other" []
        , testCase "real WebSocket transport stays idle past worker timeout and shuts down cleanly" $ do
            hub <- newAcceleratorHub
            testWithApplication (pure (acceleratorIngressApp hub)) $ \port -> do
                shutdown <- newIORef False
                events <- newIORef []
                done <- newEmptyMVar
                endpoint <-
                    either (assertFailure . T.unpack) pure $
                        parseWebSocketEndpoint ("ws://127.0.0.1:" ++ show port ++ "/api/accelerator/daemon")
                let spec = workerSpec "/tmp/accelerator" LinuxCpuBackend
                    supervisor = workerSupervisor spec (const (pure (Right 0)))
                    base = webSocketDaemonTransportWithShutdown endpoint (readIORef shutdown)
                    transport = base{onDaemonEvent = \event -> modifyIORef' events (event :) >> onDaemonEvent base event}
                clientThread <-
                    forkFinally
                        -- The reconnect delay is longer than the idle window, so a connection dropped
                        -- and re-made inside the window could not be hidden by a fast reconnect.
                        (runDaemonClientLoop (DaemonClientConfig 500000 10000) supervisor transport)
                        (putMVar done)
                ( do
                        connected <- waitUntil 2000 (acceleratorDaemonConnected hub)
                        assertBool "concrete daemon client connected" connected
                        threadDelay 100000
                        stillConnected <- acceleratorDaemonConnected hub
                        assertBool "idle connection outlived its worker timeout" stillConnected
                        idleEvents <- readIORef events
                        length [() | DaemonConnected <- idleEvents] @?= 1
                        length [() | DaemonDisconnected <- idleEvents] @?= 0
                        writeIORef shutdown True
                        stopped <- takeWithin "concrete daemon shutdown" done
                        case stopped of
                            Left err -> assertFailure ("concrete daemon loop failed: " ++ show err)
                            Right () -> pure ()
                        disconnected <- waitUntil 2000 (not <$> acceleratorDaemonConnected hub)
                        assertBool "server cleared the gracefully closed daemon peer" disconnected
                    )
                    `finally` killThread clientThread
        , testCase "the public application serves on the socket it is handed and binds no port of its own" $ do
            hub <- newAcceleratorHub
            (port, sock) <- openFreePort
            served <- newEmptyMVar
            thread <- forkFinally (serveWebWithConfig "marker" "test" hub sock) (putMVar served)
            ( do
                    reply <- httpGetOnce port "/"
                    assertBool ("the handed socket answered 200 for /, saw " ++ show (BS.take 40 reply)) ("200 OK" `BS.isInfixOf` BS.take 20 reply)
                    -- The socket is the application's only listener: the port stayed the one handed over.
                    name <- getSocketName sock
                    assertBool "the served socket is still the handed socket" (case name of SockAddrInet bound _ -> fromIntegral bound == port; _ -> False)
                )
                `finally` (killThread thread >> close sock)
        , testCase "a listener socket binds the given port and refuses one that is occupied" $ do
            (port, held) <- openWildcardHeldPort
            occupied <- try (bindListenerSocket (rolePort id port)) :: IO (Either SomeException Socket)
            case occupied of
                Left failure -> assertBool ("the bind refused for a reason other than the port being in use: " ++ show failure) (maybe False isAlreadyInUseError (fromException failure))
                Right extra -> close extra >> assertFailure "a second listener bound an occupied port"
            close held
            reopened <- bindListenerSocket (rolePort id port)
            bound <- getSocketName reopened
            close reopened
            assertBool "the rebound listener holds the requested port" (case bound of SockAddrInet number _ -> fromIntegral number == port; _ -> False)
        , testCase "a failed listener terminates the linked service and stops the others" $ do
            stopped <- newEmptyMVar
            outcome <-
                timeout
                    5000000
                    ( try
                        ( runLinkedListeners
                            [ threadDelay 200000 >> ioError (userError "private listener failed")
                            , threadDelay 60000000 `finally` putMVar stopped ()
                            ]
                        ) ::
                        IO (Either SomeException ())
                    )
            case outcome of
                Nothing -> assertFailure "linked listeners did not fail after one listener failed"
                Just (Right ()) -> assertFailure "linked listeners returned success after one listener failed"
                Just (Left failure) -> assertBool ("unexpected failure: " ++ show failure) ("private listener failed" `isInfixOf` show failure)
            takeWithin "the surviving listener to be stopped" stopped
        , testCase "the suite runs on the threaded runtime with parallel capabilities available" $ do
            assertBool "warp's timer manager requires the threaded runtime" rtsSupportsBoundThreads
            capabilities <- getNumCapabilities
            assertBool "the runtime reports no capability" (capabilities >= 1)
        ]

requestDurableMarker :: Application -> Method -> IO Response
requestDurableMarker application method = do
    response <- newEmptyMVar
    _ <-
        application
            defaultRequest
                { requestMethod = method
                , pathInfo = ["api", "durable", "marker"]
                }
            (\result -> putMVar response result >> pure ResponseReceived)
    takeMVar response

responseBody :: Response -> IO LBS.ByteString
responseBody response = do
    let (_, _, withBody) = responseToStream response
    withBody $ \streamBody -> do
        chunks <- newIORef mempty
        streamBody (\chunk -> modifyIORef' chunks (<> chunk)) (pure ())
        Builder.toLazyByteString <$> readIORef chunks

-- | The public application for tests that never reach the marker route.
app :: T.Text -> AcceleratorHub -> Application
app = appAtDurableRoot "unused-durable-root"

withTemporaryDirectory :: (FilePath -> IO a) -> IO a
withTemporaryDirectory = bracket create removePathForcibly
  where
    create = do
        tmp <- getTemporaryDirectory
        (path, handle) <- openTempFile tmp "hostbootstrap-durable-marker"
        hClose handle
        removeFile path
        createDirectory path
        pure path

{- | Run a fake daemon so that a protocol defect in it surfaces as its own failure.
| A listener port the OS just handed out, admitted as a role type through the one range definition.
-}
rolePort :: (Port -> listener) -> Int -> listener
rolePort wrap number = maybe (error ("not a TCP port: " ++ show number)) wrap (mkPort number)

spawnDaemon :: IO () -> IO (ThreadId, MVar (Either SomeException ()))
spawnDaemon body = do
    outcome <- newEmptyMVar
    thread <- forkFinally body (putMVar outcome)
    pure (thread, outcome)

assertDaemonCompleted :: MVar (Either SomeException ()) -> IO ()
assertDaemonCompleted outcome =
    takeWithin "fake daemon completion" outcome >>= either (\failure -> assertFailure ("fake daemon failed: " ++ show failure)) pure

fakeDaemon :: MVar () -> Int -> IO ()
fakeDaemon ready port =
    WS.runClient "127.0.0.1" port "/api/accelerator/daemon" $ \conn -> do
        putMVar ready ()
        raw <- WS.receiveData conn :: IO BS.ByteString
        case decodeAcceleratorMessage raw of
            Right (AcceleratorRequest request) ->
                WS.sendBinaryData
                    conn
                    ( encodeAcceleratorMessage
                        (AcceleratorResult (AcceleratorAddResult (addRequestId request) 3.75 "socket-test" "test-hash"))
                    )
            Right other -> assertFailure ("expected request message, got " ++ show other)
            Left err -> assertFailure ("failed to decode request: " ++ show err)

blockingDaemon :: MVar () -> MVar () -> MVar () -> Int -> IO ()
blockingDaemon ready received release port =
    WS.runClient "127.0.0.1" port "/api/accelerator/daemon" $ \conn -> do
        putMVar ready ()
        raw <- WS.receiveData conn :: IO BS.ByteString
        putMVar received ()
        takeMVar release
        case decodeAcceleratorMessage raw of
            Right (AcceleratorRequest request) ->
                WS.sendBinaryData
                    conn
                    (encodeAcceleratorMessage (AcceleratorResult (AcceleratorAddResult (addRequestId request) 3 "socket-test" "test-hash")))
            Right other -> assertFailure ("expected request message, got " ++ show other)
            Left err -> assertFailure ("failed to decode request: " ++ show err)

waitUntil :: Int -> IO Bool -> IO Bool
waitUntil 0 _ = pure False
waitUntil attempts probe = do
    ready <- probe
    if ready
        then pure True
        else threadDelay 1000 >> waitUntil (attempts - 1) probe

takeWithin :: String -> MVar a -> IO a
takeWithin label value = do
    outcome <- timeout 5000000 (takeMVar value)
    case outcome of
        Just found -> pure found
        Nothing -> assertFailure (label ++ " timed out") >> takeMVar value

-- | One HTTP/1.0 GET over a fresh connection, returning the bytes the server answered with.
httpGetOnce :: Int -> BS.ByteString -> IO BS.ByteString
httpGetOnce port path =
    bracket (NS.socket NS.AF_INET NS.Stream NS.defaultProtocol) close $ \client -> do
        NS.connect client (SockAddrInet (fromIntegral port) (NS.tupleToHostAddress (127, 0, 0, 1)))
        sendAll client ("GET " <> path <> " HTTP/1.0\r\n\r\n")
        recv client 4096

{- | Hold a listening port on every IPv4 interface, the way the role engine binds it.

Warp's 'openFreePort' holds a specific address, and BSD sockets (macOS) let a wildcard bind with
@SO_REUSEADDR@ share a port with a specific-address holder, so an occupant of the production bind
must itself hold the wildcard address for both hosts to refuse the second bind.
-}
openWildcardHeldPort :: IO (Int, Socket)
openWildcardHeldPort = do
    sock <- NS.socket NS.AF_INET NS.Stream NS.defaultProtocol
    ( do
            NS.setSocketOption sock NS.ReuseAddr 1
            NS.bind sock (SockAddrInet 0 0)
            NS.listen sock 16
            name <- getSocketName sock
            case name of
                SockAddrInet number _ -> pure (fromIntegral number, sock)
                other -> fail ("unexpected socket name " <> show other)
        )
        `onException` close sock
