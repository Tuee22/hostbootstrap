{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

-- | The project mode's single-owner refusal, shared with its isolated mutation proof.
module ModeAcquisitionSpec (heldModeRefusesContender) where

import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.IORef (modifyIORef', newIORef, readIORef)
import qualified Data.Text as Text
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    ProjectVerb (ProjectUp),
    authorityErrorMessage,
    brokerEpochWord,
    installedProjectName,
    normalizeExecutableIdentity,
    withInstalledProjectIdentity,
 )
import HostBootstrap.Lifecycle.Mode (
    HarnessPreconditions,
    ModeError (ModeHeldByAnother),
    VerifiedIncompleteRunLease,
    harnessPreconditions,
    productionRootModeLease,
    projectModeLeaseEpoch,
    recoverAbandonedHarnessRuns,
    withHarnessRoot,
    withProductionRoot,
 )
import HostBootstrap.Protected (
    ProtectedStore,
    listProtectedRecords,
    mkRecordName,
    openProtectedStore,
    protectedStoreRoot,
    recordKeyText,
    recordTupleSeparator,
    withProtectedEntry,
 )
import System.Environment (getExecutablePath)
import System.FilePath ((<.>), (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | A project the elected Production owner already holds refuses a Harness contender,
and the owner's durable mode record keeps its bytes.

Only the owner enters its continuation, the contender never reaches the Harness planner,
and no snapshot is written for the contender's run. The designated assertion compares
the mode record file the store left on disk with the literal bytes the owner published,
so the observation does not pass through the store's decoder or through the
acquisition's own verdict.
-}
heldModeRefusesContender :: TestTree
heldModeRefusesContender =
    testCase "a mismatched mode cannot reach the harness planner or snapshot write" $
        withStore $ \store ->
            withInstalledProject $ \project -> do
                encodedProject <- either (assertFailure . show) pure (mkRecordName (installedProjectName project))
                let modeFile = protectedStoreRoot store </> "records" </> Text.unpack ("mode." <> encodedProject) <.> "rec"
                entered <- newIORef ([] :: [String])
                owned <-
                    withProductionRoot store project ProjectUp $ \root -> do
                        modifyIORef' entered ("production" :)
                        pure (Right (brokerEpochWord (projectModeLeaseEpoch (productionRootModeLease root))))
                epoch <- either (assertFailure . show) pure owned
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                proof <- either (assertFailure . show) pure swept
                outcome <-
                    withHarnessRoot store project ProjectUp (satisfiedPreconditions project) proof $ \_ -> do
                        modifyIORef' entered ("harness" :)
                        pure (Right ())
                let ownerRecord = "hbps1 1\nproduction\t" <> ByteStringChar8.pack (show epoch)
                ByteString.readFile modeFile >>= (@?= ownerRecord)
                readIORef entered >>= (@?= ["production"])
                case outcome of
                    Left (ModeHeldByAnother held requested) -> do
                        held @?= "production"
                        assertBool
                            "the requested mode is the harness run"
                            ("harness:" `Text.isPrefixOf` requested)
                    other ->
                        assertFailure ("expected a mode conflict, got " <> show other)
                listed <- withProtectedEntry store listProtectedRecords
                keys <- either (assertFailure . show) pure listed
                let snapshotPrefix = "snapshot." <> installedProjectName project <> recordTupleSeparator
                filter (Text.isPrefixOf snapshotPrefix) (map recordKeyText keys) @?= []

withStore :: (ProtectedStore -> IO ()) -> IO ()
withStore use =
    withSystemTempDirectory "hostbootstrap-authority" $ \directory -> do
        opened <- openProtectedStore (directory </> "authority")
        case opened of
            Left failure -> assertFailure (show failure)
            Right store -> use store

{- | Admit the actual test executable identity without allowing its generative
@projectId@ to escape the continuation.
-}
withInstalledProject ::
    (forall projectId. InstalledProjectIdentity projectId -> IO result) ->
    IO result
withInstalledProject use = do
    name <- normalizeExecutableIdentity <$> getExecutablePath
    admitted <- withInstalledProjectIdentity name use
    either (assertFailure . Text.unpack . authorityErrorMessage) pure admitted

satisfiedPreconditions :: InstalledProjectIdentity projectId -> HarnessPreconditions
satisfiedPreconditions project =
    harnessPreconditions project "/nonexistent-hostbootstrap-dir" (pure False)

{- | A fold callback that resolves nothing, so the sweep must refuse rather than
report a vacuous success.
-}
neverResolves :: VerifiedIncompleteRunLease projectId -> IO (Either ModeError ())
neverResolves _ = pure (Right ())
