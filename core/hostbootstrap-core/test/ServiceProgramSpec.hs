{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeFamilies #-}

{- | The closed, effect-indexed service program (§ AA).

A handler returns a 'ServiceProgram' rather than @IO ()@, so what it may do is
decided by its declared row and the signed ceiling rather than by discipline.
These cover the value-level half. The type-level half — that an undeclared effect
does not compile at all — is @CompileFailSpec@'s @UndeclaredServiceEffect.hs@,
and it cannot be written here: a program demanding an effect outside its row is
rejected by the compiler, so there is no such value for a runtime case to hold.
-}
module ServiceProgramSpec (tests) where

import Control.Concurrent (threadDelay)
import Control.Exception (AsyncException (ThreadKilled), SomeException, throwIO, try)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.ProjectRoot (ProjectRootError (..))
import HostBootstrap.Protected (Expectation (..), ProtectedStore, RecordKey, compareAndSwapProtectedRecord, mkRecordKey, protectedRecordBytes, readProtectedRecord, withProtectedEntry)
import HostBootstrap.RoleLifecycle
import HostBootstrap.Service.Handle.Internal (mintServiceDurableRoot, readyServiceHandles)
import HostBootstrap.Service.Program
import RoleLifecycleSpec (mutatingEffects, storeDraft, withRole)
import System.Directory (createDirectoryIfMissing, doesFileExist, getModificationTime)
import System.FilePath ((</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests = testGroup "ServiceProgramSpec" programTests

programTests :: [TestTree]
programTests =
    [ testCase "an authorized program reaches the backend, once per effect" $
        withRole mutatingEffects storeDraft $ \store _ placement _ -> do
            served <- newIORef []
            authorization <-
                expectAuthorized
                    (authorizeServiceEffects placement (WithEffect NetworkListenName NoEffects))
            let handles = readyServiceHandles ["public", "ingress"]
            public <- expectHandle handles "public"
            ingress <- expectHandle handles "ingress"
            outcome <-
                interpretServiceProgramWithReady
                    (journalFor store "case")
                    authorization
                    handles
                    unusedRoot
                    (recordingBackend served)
                    (serve [(public, "public-app"), (ingress, "ingress-app")])
            outcome @?= Right ()
            -- the backend sees the acquired names, in the handler's order
            readIORef served >>= (@?= [[("public", "public-app"), ("ingress", "ingress-app")]])
    , testCase "a handler receives Ready handles only inside the closed program" $
        withRole mutatingEffects storeDraft $ \store _ placement _ -> do
            served <- newIORef []
            authorization <-
                expectAuthorized
                    (authorizeServiceEffects placement (WithEffect NetworkListenName NoEffects))
            let handles = readyServiceHandles ["public"]
                program = withReadyServiceHandles $ \ready ->
                    case lookupAcquiredResource ready "public" of
                        Nothing -> pure ()
                        Just public -> serve [(public, "public-app")]
            outcome <-
                interpretServiceProgramWithReady
                    (journalFor store "case")
                    authorization
                    handles
                    unusedRoot
                    (recordingBackend served)
                    program
            outcome @?= Right ()
            readIORef served >>= (@?= [[("public", "public-app")]])
    , testCase "lookup misses a name outside the Ready set" $ do
        let handles = readyServiceHandles ["public"] :: ReadyServiceHandles ()
        readyServiceHandleNames handles @?= ["public"]
        fmap acquiredResourceName (lookupAcquiredResource handles "public") @?= Just "public"
        fmap acquiredResourceName (lookupAcquiredResource handles "private") @?= Nothing
    , testCase "call reaches the backend with the acquired name and returns its reply" $
        withRole connectEffects storeDraft $ \store _ placement _ -> do
            names <- newIORef []
            authorization <-
                expectAuthorized
                    (authorizeServiceEffects placement (WithEffect NetworkConnectName NoEffects))
            let handles = readyServiceHandles ["peer"]
            peer <- expectHandle handles "peer"
            outcome <- interpretServiceProgramWithReady (journalFor store "case") authorization handles unusedRoot (echoBackend names) (call peer "ping")
            outcome @?= Right "reply:ping"
            readIORef names >>= (@?= ["call:peer"])
    , testCase "work reaches the backend with the acquired name and returns its reply" $
        withRole connectEffects storeDraft $ \store _ placement _ -> do
            names <- newIORef []
            authorization <-
                expectAuthorized
                    (authorizeServiceEffects placement (WithEffect ProcessSpawnName NoEffects))
            let handles = readyServiceHandles ["worker"]
            worker <- expectHandle handles "worker"
            outcome <- interpretServiceProgramWithReady (journalFor store "case") authorization handles unusedRoot (echoBackend names) (work worker "job")
            outcome @?= Right "reply:job"
            readIORef names >>= (@?= ["work:worker"])
    , testCase "a failing call and a failing work are typed failures naming their family" $
        withRole connectEffects storeDraft $ \store _ placement _ -> do
            callAuth <- expectAuthorized (authorizeServiceEffects placement (WithEffect NetworkConnectName NoEffects))
            workAuth <- expectAuthorized (authorizeServiceEffects placement (WithEffect ProcessSpawnName NoEffects))
            let handles = readyServiceHandles ["peer"]
            peer <- expectHandle handles "peer"
            called <- interpretServiceProgramWithReady (journalFor store "callAuth") callAuth handles unusedRoot failingBackend (call peer "ping")
            called @?= Left (ServiceEffectFailed (EffectFailure "network-connect" "connect refused"))
            worked <- interpretServiceProgramWithReady (journalFor store "workAuth") workAuth handles unusedRoot failingBackend (work peer "job")
            worked @?= Left (ServiceEffectFailed (EffectFailure "process" "spawn refused"))
    , testCase "a backend failure is a typed program failure naming its family" $
        withRole mutatingEffects storeDraft $ \store _ placement _ -> do
            authorization <-
                expectAuthorized
                    (authorizeServiceEffects placement (WithEffect NetworkListenName NoEffects))
            let handles = readyServiceHandles ["public"]
            public <- expectHandle handles "public"
            outcome <-
                interpretServiceProgramWithReady
                    (journalFor store "case")
                    authorization
                    handles
                    unusedRoot
                    failingBackend
                    (serve [(public, "public-app")])
            outcome @?= Left (ServiceEffectFailed (EffectFailure "network-listen" "bind refused"))
    , testCase "durable read and write are core-executed under the service's engine-minted root" $
        withSystemTempDirectory "hostbootstrap-service-durable" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                authorization <-
                    expectAuthorized
                        (authorizeServiceEffects placement (WithEffect DurableStoreName NoEffects))
                let root = mintServiceDurableRoot directory "web"
                    marker = withServiceDurableRoot $ \durable ->
                        either (error . show) pure (serviceDurablePath durable ["marker"])
                path <- either (assertFailure . show) pure (serviceDurablePath root ["marker"])
                runDurable store "durable-1" authorization root (marker >>= readDurable) >>= (@?= Right Nothing)
                runDurable store "durable-2" authorization root (marker >>= \p -> writeDurable p "durable-v1" >> readDurable p) >>= (@?= Right (Just "durable-v1"))
                -- it landed under <durable root>/web/<segments>, the backend was never consulted,
                -- and no temporary remains beside it
                let expectedPath = directory </> "web" </> "marker"
                durablePathValue path @?= expectedPath
                readFile' expectedPath >>= (@?= "durable-v1")
                doesFileExist (expectedPath <> ".tmp") >>= (@?= False)
    , testCase "a stale temporary does not change what readDurable returns and is replaced by the next write" $
        withSystemTempDirectory "hostbootstrap-service-durable" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                authorization <-
                    expectAuthorized
                        (authorizeServiceEffects placement (WithEffect DurableStoreName NoEffects))
                let root = mintServiceDurableRoot directory "web"
                path <- either (assertFailure . show) pure (serviceDurablePath root ["marker"])
                runDurable store "durable-3" authorization root (writeDurable path "durable-v1") >>= (@?= Right ())
                writeFile (durablePathValue path <> ".tmp") "torn"
                runDurable store "durable-4" authorization root (readDurable path) >>= (@?= Right (Just "durable-v1"))
                runDurable store "durable-5" authorization root (writeDurable path "durable-v2" >> readDurable path) >>= (@?= Right (Just "durable-v2"))
                doesFileExist (durablePathValue path <> ".tmp") >>= (@?= False)
    , testCase "a durable write killed after its prepare is completed once by the next run" $
        withSystemTempDirectory "hostbootstrap-service-journal" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                authorization <- expectAuthorized (authorizeServiceEffects placement (WithEffect DurableStoreName NoEffects))
                let root = mintServiceDurableRoot directory "web"
                path <- either (assertFailure . show) pure (serviceDurablePath root ["marker"])
                seedJournal store "killed-before" 0 "unknown" (Text.pack (durablePathValue path)) (sha256Hex "durable-v1")
                journalPhase store "killed-before" 0 >>= (@?= Just "unknown")
                runDurable store "killed-before" authorization root (writeDurable path "durable-v1") >>= (@?= Right ())
                readFile' (durablePathValue path) >>= (@?= "durable-v1")
                journalPhase store "killed-before" 0 >>= (@?= Just "done")
    , testCase "a durable write killed after the write is resolved by reprobe without a second write" $
        withSystemTempDirectory "hostbootstrap-service-journal" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                authorization <- expectAuthorized (authorizeServiceEffects placement (WithEffect DurableStoreName NoEffects))
                let root = mintServiceDurableRoot directory "web"
                path <- either (assertFailure . show) pure (serviceDurablePath root ["marker"])
                createDirectoryIfMissing True (directory </> "web")
                writeFile (durablePathValue path) "durable-v1"
                old <- getModificationTime (durablePathValue path)
                -- a second write would land on a later modification time
                threadDelay 1100000
                seedJournal store "killed-after" 0 "unknown" (Text.pack (durablePathValue path)) (sha256Hex "durable-v1")
                runDurable store "killed-after" authorization root (writeDurable path "durable-v1") >>= (@?= Right ())
                getModificationTime (durablePathValue path) >>= (@?= old)
                journalPhase store "killed-after" 0 >>= (@?= Just "done")
    , testCase "a call whose arguments differ from the digest sealed under its key refuses" $
        withSystemTempDirectory "hostbootstrap-service-journal" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                authorization <- expectAuthorized (authorizeServiceEffects placement (WithEffect DurableStoreName NoEffects))
                let root = mintServiceDurableRoot directory "web"
                path <- either (assertFailure . show) pure (serviceDurablePath root ["marker"])
                seedJournal store "differs" 0 "unknown" (Text.pack (durablePathValue path)) (sha256Hex "something else")
                outcome <- runDurable store "differs" authorization root (writeDurable path "durable-v1")
                case outcome of
                    Left (ServiceEffectFailed (EffectFailure family detail)) -> do
                        family @?= "durable-store"
                        assertBool ("the refusal names the digest: " <> Text.unpack detail) ("differ from the digest sealed" `Text.isInfixOf` detail)
                    other -> assertFailure ("expected a sealed-digest refusal, got " <> show other)
                doesFileExist (durablePathValue path) >>= (@?= False)
    , testCase "a call killed in flight is retried under the same key and its record moves to done" $
        withRole connectEffects storeDraft $ \store _ placement _ -> do
            attempts <- newIORef (0 :: Int)
            authorization <- expectAuthorized (authorizeServiceEffects placement (WithEffect NetworkConnectName NoEffects))
            let handles = readyServiceHandles ["peer"]
            peer <- expectHandle handles "peer"
            let killedOnce :: ServiceBackend TestPayloads
                killedOnce =
                    ServiceBackend
                        { backendServe = \_ -> pure (Right ())
                        , backendCallDigest = \_ _ -> Nothing
                        , backendWorkDigest = \_ _ -> Nothing
                        , backendCall = \_ request -> do
                            attempt <- atomicModifyIORef' attempts (\n -> (n + 1, n))
                            if attempt == 0 then throwIO ThreadKilled else pure (Right ("reply:" <> request))
                        , backendWork = \_ request -> pure (Right request)
                        }
                run = interpretServiceProgramWithReady (journalFor store "retried") authorization handles unusedRoot killedOnce (call peer "ping")
            first <- try run
            case first of
                Left (_ :: SomeException) -> pure ()
                Right other -> assertFailure ("the killed call returned " <> show other)
            journalPhase store "retried" 0 >>= (@?= Just "unknown")
            run >>= (@?= Right "reply:ping")
            readIORef attempts >>= (@?= 2)
            journalPhase store "retried" 0 >>= (@?= Just "done")
    , testCase "a predecessor's unknown journal is settled by reprobe, and an unknown call refuses by name" $
        withSystemTempDirectory "hostbootstrap-service-journal" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                let root = mintServiceDurableRoot directory "web"
                landed <- either (assertFailure . show) pure (serviceDurablePath root ["landed"])
                missing <- either (assertFailure . show) pure (serviceDurablePath root ["missing"])
                createDirectoryIfMissing True (directory </> "web")
                writeFile (durablePathValue landed) "durable-v1"
                seedJournal store "predecessor" 0 "unknown" (Text.pack (durablePathValue landed)) (sha256Hex "durable-v1")
                seedJournal store "predecessor" 1 "unknown" (Text.pack (durablePathValue missing)) (sha256Hex "durable-v1")
                settleServiceCallJournal store "predecessor" >>= (@?= Right ())
                journalPhase store "predecessor" 0 >>= (@?= Just "done")
                journalPhase store "predecessor" 1 >>= (@?= Just "failed")
                doesFileExist (durablePathValue missing) >>= (@?= False)
                seedJournal store "predecessor-call" 0 "unknown" "peer" "-"
                refused <- settleServiceCallJournal store "predecessor-call"
                case refused of
                    Left detail -> assertBool ("the refusal names the call, saw " <> show detail) ("peer" `Text.isInfixOf` detail)
                    Right () -> assertFailure "an unknown call has no reprobe and must refuse"
                journalPhase store "predecessor-call" 0 >>= (@?= Just "unknown")
                _ <- pure placement
                pure ()
    , testCase "a call whose request differs under the same key refuses, and a matching request is resumed" $
        withRole connectEffects storeDraft $ \store _ placement _ -> do
            attempts <- newIORef (0 :: Int)
            authorization <- expectAuthorized (authorizeServiceEffects placement (WithEffect NetworkConnectName NoEffects))
            let handles = readyServiceHandles ["peer"]
            peer <- expectHandle handles "peer"
            let digesting :: ServiceBackend TestPayloads
                digesting =
                    ServiceBackend
                        { backendServe = \_ -> pure (Right ())
                        , backendCallDigest = \_ request -> Just (sha256Hex (TextEncoding.encodeUtf8 request))
                        , backendWorkDigest = \_ _ -> Nothing
                        , backendCall = \_ request -> modifyIORef' attempts (+ 1) >> pure (Right ("reply:" <> request))
                        , backendWork = \_ request -> pure (Right request)
                        }
                run request = interpretServiceProgramWithReady (journalFor store "digested") authorization handles unusedRoot digesting (call peer request)
            seedJournal store "digested" 0 "unknown" "peer" (sha256Hex "ping")
            run "other" >>= \refused -> case refused of
                Left (ServiceEffectFailed (EffectFailure _ detail)) ->
                    assertBool ("the refusal names the digest, saw " <> show detail) ("differ" `Text.isInfixOf` detail)
                other -> assertFailure ("expected a digest refusal, got " <> show other)
            readIORef attempts >>= (@?= 0)
            run "ping" >>= (@?= Right "reply:ping")
            readIORef attempts >>= (@?= 1)
            journalPhase store "digested" 0 >>= (@?= Just "done")
    , testCase "a call whose fence generation was superseded is refused before the backend runs" $
        withRole connectEffects storeDraft $ \store _ placement _ -> do
            attempts <- newIORef (0 :: Int)
            generation <- newIORef (Just 1 :: Maybe Integer)
            authorization <- expectAuthorized (authorizeServiceEffects placement (WithEffect NetworkConnectName NoEffects))
            let handles = readyServiceHandles ["peer"]
            peer <- expectHandle handles "peer"
            let counting :: ServiceBackend TestPayloads
                counting =
                    ServiceBackend
                        { backendServe = \_ -> pure (Right ())
                        , backendCallDigest = \_ _ -> Nothing
                        , backendWorkDigest = \_ _ -> Nothing
                        , backendCall = \_ request -> modifyIORef' attempts (+ 1) >> pure (Right ("reply:" <> request))
                        , backendWork = \_ request -> pure (Right request)
                        }
                journal = serviceCallJournalFenced store "fenced" (Right <$> readIORef generation) (Just 1)
                run = interpretServiceProgramWithReady journal authorization handles unusedRoot counting (call peer "ping")
            run >>= (@?= Right "reply:ping")
            -- A later instance advances the generation; the stale run's next call publishes nothing.
            writeIORef generation (Just 2)
            stale <- run
            case stale of
                Left (ServiceEffectFailed (EffectFailure _ detail)) ->
                    assertBool ("the refusal names the supersession, saw " <> show detail) ("superseded" `Text.isInfixOf` detail)
                other -> assertFailure ("expected a superseded-fence refusal, got " <> show other)
            readIORef attempts >>= (@?= 1)
            journalPhase store "fenced" 1 >>= (@?= Nothing)
    , testCase "a durable path whose parent is a regular file is a typed durable-store failure" $
        withSystemTempDirectory "hostbootstrap-service-durable" $ \directory ->
            withRole mutatingEffects storeDraft $ \store _ placement _ -> do
                authorization <-
                    expectAuthorized
                        (authorizeServiceEffects placement (WithEffect DurableStoreName NoEffects))
                let root = mintServiceDurableRoot directory "web"
                createDirectoryIfMissing True (directory </> "web")
                writeFile (directory </> "web" </> "blocker") "a file"
                path <- either (assertFailure . show) pure (serviceDurablePath root ["blocker", "marker"])
                outcome <- interpretServiceProgramWithReady (journalFor store "case") authorization (readyServiceHandles []) root refusingBackend (writeDurable path "x")
                case outcome of
                    Left (ServiceEffectFailed (EffectFailure "durable-store" _)) -> pure ()
                    other -> assertFailure ("expected a durable-store failure, got " ++ show other)
    , testCase "a backend that throws is that family's typed failure" $
        withRole mutatingEffects storeDraft $ \store _ placement _ -> do
            authorization <-
                expectAuthorized
                    (authorizeServiceEffects placement (WithEffect NetworkListenName NoEffects))
            let handles = readyServiceHandles ["public"]
            public <- expectHandle handles "public"
            outcome <- interpretServiceProgramWithReady (journalFor store "case") authorization handles unusedRoot throwingBackend (serve [(public, "app")])
            case outcome of
                Left (ServiceEffectFailed (EffectFailure "network-listen" detail)) ->
                    assertBool ("carries the exception, saw " ++ show detail) ("listener exploded" `Text.isInfixOf` detail)
                other -> assertFailure ("expected a network-listen failure, got " ++ show other)
    , testCase "a handler cannot name a durable path outside its own root" $ do
        let root = mintServiceDurableRoot "/durable" "web" :: ServiceDurableRoot ()
        mapM_
            ( \segment ->
                case serviceDurablePath root [segment] of
                    Left (ProjectRootSegmentUnsafe unsafe) -> unsafe @?= Text.unpack segment
                    other -> assertFailure ("expected ProjectRootSegmentUnsafe for " ++ show segment ++ ", saw " ++ either show (const "a path") other)
            )
            ["..", "a/b", "/etc/passwd", ".", "a\\b", "C:"]
    ]

connectEffects :: [Text]
connectEffects = [roleEffectName NetworkConnect, roleEffectName ProcessSpawn]

-- | The demo-shaped payload family for these cases: plain text on every channel.
data TestPayloads

instance ServicePayloads TestPayloads where
    type ListenApp TestPayloads = Text
    type CallRequest TestPayloads = Text
    type CallReply TestPayloads = Text
    type WorkRequest TestPayloads = Text
    type WorkReply TestPayloads = Text

recordingBackend :: IORef [[(Text, Text)]] -> ServiceBackend TestPayloads
recordingBackend served =
    ServiceBackend
        { backendServe = \pairs -> modifyIORef' served (++ [pairs]) >> pure (Right ())
        , backendCallDigest = \_ _ -> Nothing
        , backendWorkDigest = \_ _ -> Nothing
        , backendCall = \_ request -> pure (Right request)
        , backendWork = \_ request -> pure (Right request)
        }

-- | Records which family and handle name reached the backend, and echoes the request.
echoBackend :: IORef [Text] -> ServiceBackend TestPayloads
echoBackend names =
    ServiceBackend
        { backendServe = \_ -> pure (Right ())
        , backendCallDigest = \_ _ -> Nothing
        , backendWorkDigest = \_ _ -> Nothing
        , backendCall = \name request -> modifyIORef' names (++ ["call:" <> name]) >> pure (Right ("reply:" <> request))
        , backendWork = \name request -> modifyIORef' names (++ ["work:" <> name]) >> pure (Right ("reply:" <> request))
        }

failingBackend :: ServiceBackend TestPayloads
failingBackend =
    ServiceBackend
        { backendServe = \_ -> pure (Left "bind refused")
        , backendCallDigest = \_ _ -> Nothing
        , backendWorkDigest = \_ _ -> Nothing
        , backendCall = \_ _ -> pure (Left "connect refused")
        , backendWork = \_ _ -> pure (Left "spawn refused")
        }

{- | Every member refuses, so a case that reaches the backend when it should not
fails loudly. The durable-store cases use it deliberately: core executes that
family itself, so the backend must stay untouched.
-}
refusingBackend :: ServiceBackend TestPayloads
refusingBackend = failingBackend

runDurable ::
    ProtectedStore ->
    Text ->
    EffectAuthorization scope specDigest planId frame revision instanceId service effects ->
    ServiceDurableRoot service ->
    ServiceProgram TestPayloads service effects a ->
    IO (Either ServiceProgramError a)
runDurable store scope authorization root = interpretServiceProgramWithReady (journalFor store scope) authorization (readyServiceHandles []) root refusingBackend

-- | Seed the journal record a killed run left under the call's key.
seedJournal :: ProtectedStore -> Text -> Int -> Text -> Text -> Text -> IO ()
seedJournal store scope ordinal phase target digest = do
    outcome <-
        withProtectedEntry store $ \session ->
            compareAndSwapProtectedRecord
                session
                (journalKeyFor scope ordinal)
                ExpectAbsent
                (TextEncoding.encodeUtf8 (Text.intercalate "\t" [phase, target, digest]))
    either (assertFailure . show) (const (pure ())) outcome

-- | The phase of the journal record under a call's key, if any.
journalPhase :: ProtectedStore -> Text -> Int -> IO (Maybe Text)
journalPhase store scope ordinal = do
    outcome <- withProtectedEntry store $ \session -> readProtectedRecord session (journalKeyFor scope ordinal)
    case outcome of
        Left failure -> assertFailure (show failure)
        Right Nothing -> pure Nothing
        Right (Just record) -> pure (Just (Text.takeWhile (/= '\t') (TextEncoding.decodeUtf8Lenient (protectedRecordBytes record))))

journalKeyFor :: Text -> Int -> RecordKey
journalKeyFor scope ordinal =
    either (error . show) id (mkRecordKey ("servicecall." <> sha256Hex (TextEncoding.encodeUtf8 scope) <> "." <> Text.pack (show ordinal)))

-- | The per-call journal a case runs under; each distinct scope keeps its own call keys.
journalFor :: ProtectedStore -> Text -> ServiceCallJournal
journalFor = serviceCallJournal

-- | A root for cases that never touch the durable family.
unusedRoot :: ServiceDurableRoot service
unusedRoot = mintServiceDurableRoot "/nonexistent-durable-root" "web"

-- | A backend whose members throw rather than return a refusal.
throwingBackend :: ServiceBackend TestPayloads
throwingBackend =
    ServiceBackend
        { backendServe = \_ -> ioError (userError "listener exploded")
        , backendCallDigest = \_ _ -> Nothing
        , backendWorkDigest = \_ _ -> Nothing
        , backendCall = \_ _ -> ioError (userError "peer exploded")
        , backendWork = \_ _ -> ioError (userError "worker exploded")
        }

expectAuthorized ::
    Either RoleLifecycleError (EffectAuthorization scope specDigest planId frame revision instanceId service effects) ->
    IO (EffectAuthorization scope specDigest planId frame revision instanceId service effects)
expectAuthorized = either (assertFailure . roleLifecycleErrorMessage) pure

expectHandle :: ReadyServiceHandles service -> Text -> IO (AcquiredResource service)
expectHandle handles name =
    maybe (assertFailure ("the fixture did not acquire " ++ Text.unpack name)) pure $
        lookupAcquiredResource handles name
