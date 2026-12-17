{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | The project journal's refusal of a retained older permit, shared with its isolated
mutation proof.

Every journal transition spends the coordinator revision its permit names. A permit that
names an earlier revision must be refused whatever the session set looks like, and the
durable coordinator must keep the revision the winning transition left.
-}
module JournalRevisionAdmissionSpec (EpochProvider, retainedOlderPermitRefused) where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Data.Word (Word64)
import HostBootstrap.Authority (BrokerEpoch)
import HostBootstrap.Lifecycle.Session (
    SessionError (SessionStaleProjectPermit, SessionStoreFailure),
    closeOperationSession,
    manifestSessionId,
    manifestSessionIsOpen,
    manifestSessions,
    openOperationSession,
    openProjectJournal,
    projectPermitVersion,
    sessionErrorMessage,
    sessionIdText,
    verifySessionManifest,
 )
import HostBootstrap.Protected (
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    listProtectedRecords,
    openProtectedStore,
    protectedStoreRoot,
    readProtectedRecord,
    recordKeyText,
    recordVersionWord,
    withProtectedEntry,
 )
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | How a caller mints the broker epoch an opened session is bound to, inside one entry
of the journal's store.
-}
type EpochProvider =
    forall session result.
    ProtectedSession session ->
    (forall brokerGeneration. BrokerEpoch brokerGeneration -> IO (Either SessionError result)) ->
    IO (Either SessionError result)

{- | A permit that an earlier transition already spent cannot open a second session, and
the refusal leaves the journal where the winning transition left it.

The journal's third committed transition closes the first session, so the older-open
refusal cannot mask the revision check. The expected coordinator is the literal record
encoding, written here independently of the store's own decoder and of the permit
accessors the session layer compares: the coordinator is created at revision 1 and each
transition then writes an Applying row and an Idle row, so revision 7 is the Idle row of
the third transition. The designated assertion compares the file the store left on disk
after the refusal with exactly those bytes.
-}
retainedOlderPermitRefused :: EpochProvider -> TestTree
retainedOlderPermitRefused withEpoch =
    testCase "a retained older permit cannot advance the journal a second time" $
        withStore $ \store -> do
            (old, live) <-
                expect
                    =<< inEntry
                        store
                        ( \s -> do
                            permit <- expect =<< openProjectJournal s plan
                            withEpoch s $ \epoch -> do
                                (sess, afterOpen) <- expect =<< openOperationSession s epoch plan "session-a" permit
                                afterClose <- expect =<< closeOperationSession s sess afterOpen
                                pure (Right (permit, afterClose))
                        )
            sessions <- expect =<< inEntry store observeSessions
            sessions @?= [("session-a", False)]
            before <- protectedImage store
            ByteString.readFile (coordinatorFile store) >>= (@?= liveCoordinator)
            again <- inEntry store $ \s -> withEpoch s $ \epoch ->
                (() <$) <$> openOperationSession s epoch plan "session-b" old
            ByteString.readFile (coordinatorFile store) >>= (@?= liveCoordinator)
            again @?= Left (SessionStaleProjectPermit (projectPermitVersion old))
            protectedImage store >>= (@?= before)
            -- With no older Open session, the actual successor still admits work.
            runEntry store $ \s -> withEpoch s $ \epoch ->
                (() <$) <$> openOperationSession s epoch plan "session-b" live

plan :: Text
plan = "plan-digest-1"

-- | The coordinator row of the plan, which carries the journal's revision.
coordinatorFile :: ProtectedStore -> FilePath
coordinatorFile store = protectedStoreRoot store </> "records" </> "transaction.plan-digest-1.rec"

-- | Revision 7 holding the third transition's sequence number, as the store frames it.
liveCoordinator :: ByteString
liveCoordinator = "hbps1 7\ntransaction-v1\tidle\t3"

observeSessions :: ProtectedSession session -> IO (Either SessionError [(Text, Bool)])
observeSessions session =
    fmap
        (fmap (\manifest -> [(sessionIdText (manifestSessionId member), manifestSessionIsOpen member) | member <- manifestSessions manifest]))
        (verifySessionManifest session plan)

type ProtectedImage = Map.Map Text (Word64, ByteString)

protectedImage :: ProtectedStore -> IO ProtectedImage
protectedImage store = expect =<< withProtectedEntry store (fmap Right . imageInEntry)
  where
    imageInEntry session = do
        keys <- expect =<< listProtectedRecords session
        records <- expect . sequence =<< traverse (readProtectedRecord session) keys
        pure . Map.fromList $
            [ (recordKeyText key, (recordVersionWord (protectedRecordVersion record), protectedRecordBytes record))
            | (key, Just record) <- zip keys records
            ]

withStore :: (ProtectedStore -> IO ()) -> IO ()
withStore use =
    withSystemTempDirectory "hostbootstrap-session" $ \directory -> do
        opened <- openProtectedStore (directory </> "authority")
        case opened of
            Left failure -> assertFailure (show failure)
            Right store -> use store

{- | Run one action inside the store's exclusive entry. Each call is a separate entry, so a
test that reopens between two of them is modelling two separate invocations.
-}
inEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either SessionError result)) ->
    IO (Either SessionError result)
inEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure (either (Left . SessionStoreFailure) id outcome)

-- | Run one action inside the entry and fail the case on a refusal.
runEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either SessionError ())) ->
    IO ()
runEntry store action =
    inEntry store action >>= either (assertFailure . sessionErrorMessage) pure

expect :: (Show err) => Either err value -> IO value
expect (Right value) = pure value
expect (Left failure) = assertFailure ("expected success, got " <> show failure)
