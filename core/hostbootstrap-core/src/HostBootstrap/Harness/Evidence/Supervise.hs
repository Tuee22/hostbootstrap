{-# LANGUAGE OverloadedStrings #-}

{- | The supervisor that observes one attempt and writes its journal.

A supervisor identifies the program, its tools, its sources and its oracle before anything runs,
lists the cases the program names, claims each planned case in the shared store, runs it as one
bounded step in a workspace this attempt owns, and records the process's own exit status and
summary line. Finally it releases the workspace, observes that the path is gone and hashes the
program again. The child is handed no store path, key or handle: its environment is closed and its
working directory is the owned workspace. Whatever it prints can change only the summary line that
'HostBootstrap.Harness.Evidence.resultOf' reads together with the exit status, and a case that
printed success and exited non-zero is a failed case.

An attempt either runs chosen cases one at a time or, as a whole attempt, runs the program once with
exactly its own argument prefix, so the run is unfiltered; the prefix may therefore not select cases.

The journal ends only when the attempt ends normally. An attempt whose process dies leaves a
complete prefix of records, no closing record and a workspace that its ownership record can still
release. 'reclaimDeadAttempts' releases that workspace through the ownership record and closes the
journal as the reclaimer's own observation, which is never an admission, and 'loadSweepView' reads
every attempt of a sweep, the live ones and the dead ones, into the standing of each case.
-}
module HostBootstrap.Harness.Evidence.Supervise (
    Dispatch (..),
    SuperviseFault (..),
    measureIdentity,
    superviseAttempt,
    reclaimDeadAttempts,
    loadSweepView,
) where

import Control.Exception (onException)
import Control.Exception.Safe (tryIO)
import Control.Monad (foldM_, unless)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (..), except, runExceptT, throwE, withExceptT)
import qualified Data.ByteString as ByteString
import Data.IORef (atomicModifyIORef', newIORef)
import Data.List (isPrefixOf)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (isNothing)
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Digest (DigestError (..), measurePathSetDigest, sha256Hex)
import HostBootstrap.Harness.Evidence
import HostBootstrap.Harness.Evidence.Store
import HostBootstrap.Harness.Mutation (CleanupObservation (..), StepEnd (..), readSummary)
import HostBootstrap.Harness.Resume (SweepView, foldSweep)
import HostBootstrap.Harness.Supervised
import HostBootstrap.HostTool (AbsExe, absExePath)
import HostBootstrap.Protected (ProtectedError (..))
import System.Environment (getEnvironment)
import System.Info (arch, os)

{- | One program to supervise: the lane it answers for, the argument prefix that selects its test
component, the scratch location that holds the attempt's workspace, the measured source and oracle
paths (a root and the paths under it), the tools to identify, and the bounds of a listing and of one
run: a case, or the whole inventory for a whole attempt.
-}
data Dispatch = Dispatch
    { dispatchLane :: Lane
    , dispatchProgram :: AbsExe
    , dispatchPrefix :: [String]
    , dispatchScratch :: FilePath
    , dispatchSource :: (FilePath, [FilePath])
    , dispatchOracle :: (FilePath, [FilePath])
    , dispatchTools :: [(Text, AbsExe)]
    , dispatchListBounds :: StepBounds
    , dispatchRunBounds :: StepBounds
    , dispatchStopAfterFailure :: Bool
    }

-- | Why an attempt did not complete. Every case is a value and none carries free text.
data SuperviseFault
    = SuperviseStore StoreFault
    | SuperviseWorkspace WorkspaceFault
    | SuperviseMeasure DigestError
    | SuperviseAttemptHeld
    | SuperviseListFailed StepEnd
    | SuperviseNameRefused KeyFault
    | SupervisePlannedNotCollected (NonEmpty CaseKey)
    | SuperviseSelectorInWhole
    deriving (Eq, Show)

{- | Measure everything an attempt is bound to, now: the host, the digest of the program and of each
tool, and the digests of the source and oracle paths.
-}
measureIdentity :: EvidenceStore -> Dispatch -> IO (Either SuperviseFault Identity)
measureIdentity store dispatch = runExceptT $ do
    build <- ExceptT (fileDigest (dispatchProgram dispatch))
    tools <- traverse (\(name, tool) -> (,) name <$> ExceptT (fileDigest tool)) (dispatchTools dispatch)
    source <- measured (dispatchSource dispatch)
    oracle <- measured (dispatchOracle dispatch)
    pure (Identity (dispatchLane dispatch) (Host (Text.pack os) (Text.pack arch) (evidenceStoreTag store)) build source oracle tools)
  where
    measured (root, paths) = withExceptT SuperviseMeasure (ExceptT (measurePathSetDigest root paths))

fileDigest :: AbsExe -> IO (Either SuperviseFault Text)
fileDigest program = either (Left . SuperviseMeasure . DigestPathUnavailable . Text.pack . show) (Right . sha256Hex) <$> tryIO (ByteString.readFile (absExePath program))

{- | Run one attempt of a sweep and return its key. The attempt takes its liveness before anything
else and opens its journal, and it releases the workspace it opened on every path out. It closes its
journal on every path that returns once the workspace is open; an exception, or a workspace that
cannot be opened, leaves the journal unclosed for 'reclaimDeadAttempts' to close.
-}
superviseAttempt :: EvidenceStore -> Dispatch -> Text -> Expected -> Scope -> IO (Either SuperviseFault AttemptKey)
superviseAttempt store dispatch sweep expected scope
    | scope == Whole && any selectsCases (dispatchPrefix dispatch) = pure (Left SuperviseSelectorInWhole)
    | otherwise = do
        attempt <- freshHexId
        let key = AttemptKey sweep attempt
        held <- holdAttempt store attempt (supervised store dispatch key expected scope)
        pure (either (Left . SuperviseStore) (maybe (Left SuperviseAttemptHeld) (fmap (const key))) held)

-- | Whether a program argument chooses cases, which the run of a whole inventory must not.
selectsCases :: String -> Bool
selectsCases argument = any (`isPrefixOf` argument) ["--pattern", "-p"]

supervised :: EvidenceStore -> Dispatch -> AttemptKey -> Expected -> Scope -> IO (Either SuperviseFault ())
supervised store dispatch key expected scope = runExceptT $ do
    ordinals <- lift (newIORef (0 :: Int))
    let emit event = do
            ordinal <- lift (atomicModifyIORef' ordinals (\next -> (next + 1, next)))
            withExceptT SuperviseStore (ExceptT (publishEntry store (Entry key ordinal event)))
    identity <- ExceptT (measureIdentity store dispatch)
    emit (Opened identity expected scope)
    workspace <- withExceptT SuperviseWorkspace (ExceptT (openWorkspace (evidenceProtectedStore store) (dispatchScratch dispatch) (attemptId key)))
    ran <- lift (runExceptT (runCases store dispatch key expected scope workspace emit) `onException` closeWorkspace (evidenceProtectedStore store) workspace)
    observation <- lift (closeWorkspace (evidenceProtectedStore store) workspace)
    digest <- lift (either (const "") id <$> fileDigest (dispatchProgram dispatch))
    closed <- lift (runExceptT (emit (Closed observation digest)))
    except (ran *> closed)

-- | List the program's cases, then claim and run each planned case in order, or run the program once for a whole attempt.
runCases :: EvidenceStore -> Dispatch -> AttemptKey -> Expected -> Scope -> OwnedWorkspace -> (Event -> ExceptT SuperviseFault IO ()) -> ExceptT SuperviseFault IO ()
runCases store dispatch key expected scope workspace emit = do
    environment <- lift (allowedEnvironment <$> getEnvironment)
    let step bounds = lift . runStep bounds (workspaceRoot workspace) environment (dispatchProgram dispatch) . (dispatchPrefix dispatch <>)
    listed <- step (dispatchListBounds dispatch) ["--list-tests"]
    unless (stepEnd listed == Exited 0) (throwE (SuperviseListFailed (stepEnd listed)))
    names <- either (throwE . SuperviseNameRefused) pure (traverse (mkCaseKey . Text.dropWhileEnd (== '\r')) (Text.lines (stepStandardOutput listed)))
    emit (Collected names)
    mapM_ (throwE . SupervisePlannedNotCollected) (NonEmpty.nonEmpty (filter (`notElem` names) planned))
    case scope of
        Selected chosen -> foldM_ (runCase step) False (NonEmpty.toList chosen)
        Whole -> step (dispatchRunBounds dispatch) [] >>= emit . WholeRan . ranOf
  where
    planned = case scope of
        Selected chosen -> NonEmpty.toList chosen
        Whole -> expectedCases expected
    ranOf outcome = Ran (stepEnd outcome) (readSummary (stepStandardOutput outcome))
    runCase step failed name
        | failed && dispatchStopAfterFailure dispatch = emit (Declined name AfterFailure) >> pure True
        | otherwise = do
            claimed <- withExceptT SuperviseStore (ExceptT (claimCase store key name))
            case claimed of
                ClaimContended peer -> emit (Declined name (Contended peer)) >> pure failed
                ClaimGranted _ -> do
                    outcome <- step (dispatchRunBounds dispatch) ["--pattern", "$0 == \"" <> Text.unpack (caseKeyText name) <> "\""]
                    let ran = ranOf outcome
                    emit (Finished name ran)
                    pure (failed || resultOf ran == ResultFailed)

{- | Release the workspace of every attempt of a sweep whose owner is gone and whose journal never closed,
through its ownership record (the scratch location is the one that attempt was dispatched with), and close
that journal with no build digest, so a reclaimed attempt is never admitted. Each attempt found is
reported with what was observed of its workspace; the journal is closed only when the workspace was
released, so a release that failed is found and tried again by the next reclaim. An attempt that is
alive or that closed is left alone, and the reclaimer that loses the race to write a journal's close
leaves the attempt to the winner. A dead attempt whose journal cannot be read still has its workspace
released and is reported, but a damaged journal is never written to, so each later reclaim reports it
again; a fault of the store that is not damage to a record is an error.
-}
reclaimDeadAttempts :: EvidenceStore -> Dispatch -> Text -> IO (Either SuperviseFault [(AttemptKey, CleanupObservation)])
reclaimDeadAttempts store dispatch sweep = runExceptT $ do
    keys <- withExceptT SuperviseStore (ExceptT (listAttempts store sweep))
    concat <$> traverse reclaim keys
  where
    reclaim key = do
        liveness <- lift (attemptLiveness store (attemptId key))
        found <- lift (readAttempt store key)
        case found of
            Right view | liveness == Dead && isNothing (viewClosed view) -> settle key (Just (entryCount view))
            Left (StoreUnreadable _) | liveness == Dead -> settle key Nothing
            Left (StoreUnreadable _) -> pure []
            Left fault -> throwE (SuperviseStore fault)
            Right _ -> pure []
    settle key closing = do
        observation <- lift (recoverWorkspace (evidenceProtectedStore store) (dispatchScratch dispatch) (attemptId key))
        case closing of
            Just ordinal | observation == Released -> do
                published <- lift (publishEntry store (Entry key ordinal (Closed observation "")))
                case published of
                    Left (StoreProtected ProtectedVersionMismatch{}) -> pure []
                    other -> withExceptT SuperviseStore (except other) >> pure [(key, observation)]
            _ -> pure [(key, observation)]
    entryCount view = sum [present (viewOpened view), present (viewCollected view), present (viewWholeRan view), length (viewFinished view), length (viewDeclined view)]
    present = maybe 0 (const 1)

{- | Read every attempt of a sweep, each with its owner's liveness taken before its journal is read, into
the standing of each case of the reviewed inventory under the identity measured now. A journal that
cannot be read is excluded and never a pass.
-}
loadSweepView :: EvidenceStore -> Dispatch -> Text -> Expected -> IO (Either SuperviseFault SweepView)
loadSweepView store dispatch sweep expected = runExceptT $ do
    fresh <- ExceptT (measureIdentity store dispatch)
    keys <- withExceptT SuperviseStore (ExceptT (listAttempts store sweep))
    foldSweep fresh expected <$> traverse observe keys
  where
    observe key = do
        liveness <- lift (attemptLiveness store (attemptId key))
        found <- lift (readAttempt store key)
        case found of
            Left (StoreUnreadable unreadable) -> pure (key, liveness, Left unreadable)
            Left fault -> throwE (SuperviseStore fault)
            Right view -> pure (key, liveness, Right view)
