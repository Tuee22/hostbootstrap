{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | The one reviewed wrapper every supervised child of the test harness runs through.

A step is a child process with a wall bound, an output ceiling, a closed environment and a working
directory somebody chose. It runs as the leader of its own process group through
'HostBootstrap.Effect.runBoundedGrouped', so an overrun tears down the group and a caller sees a
distinct end, never a hang and never a truncated transcript.

A workspace is a directory this run created under a parent and may remove. It is owned through the
same four-clause protocol as the run's data root ("HostBootstrap.Harness.DataRoot"): the origin
record is published before the directory exists, release removes only the exact object that was
created, and a replaced directory is a conflict that is left intact. The protected entry is taken for
the acquire and again for the release and is never held across a child.
-}
module HostBootstrap.Harness.Supervised (
    StepBounds (..),
    StepResult (..),
    runStep,
    allowedEnvironment,
    OwnedWorkspace,
    WorkspaceFault (..),
    openWorkspace,
    workspaceRoot,
    closeWorkspace,
    recoverWorkspace,
    freshHexId,
) where

import Crypto.Random (getRandomBytes)
import qualified Data.ByteString as ByteString
import Data.Char (intToDigit, toUpper)
import Data.List (isPrefixOf)
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Effect (BoundedRun (..), CapturedRun (..), RunBounds (..), RunNamespace (..), runBoundedGrouped)
import HostBootstrap.Harness.DataRoot (DataRootError (..), DataRootOwnership, acquireDataRoot, dataRootErrorMessage, dataRootOwnershipPath, recoverDataRoot, releaseDataRoot)
import HostBootstrap.Harness.Mutation (CleanupObservation (..), StepEnd (..))
import HostBootstrap.HostTool (AbsExe, absExePath)
import HostBootstrap.Ownership.Row (ownershipRowForHost)
import HostBootstrap.Protected (ProtectedSession, ProtectedStore, RecordKey, mkRecordKey, withProtectedEntry)
import System.Directory (doesPathExist)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))

-- | The wall-clock and per-stream output limits of one step.
data StepBounds = StepBounds
    { stepWallMicros :: Int
    , stepOutputBytes :: Int
    }
    deriving (Eq, Show)

{- | How a step ended and what it printed: all of it, standard output then standard error, and standard
output alone, which is where a test program prints its summary and which a line on standard error
therefore cannot hide.
-}
data StepResult = StepResult
    { stepEnd :: StepEnd
    , stepOutput :: Text
    , stepStandardOutput :: Text
    }
    deriving (Eq, Show)

{- | Run one child in a directory with exactly the given environment, within the bounds.
An overrun ends the child's whole group: terminated, then killed after two seconds of grace.
-}
runStep :: StepBounds -> FilePath -> [(String, String)] -> AbsExe -> [String] -> IO StepResult
runStep bounds directory environment executable arguments = do
    ran <- runBoundedGrouped limits (RunNamespace directory environment) (absExePath executable) arguments
    pure $ case ran of
        BoundedCompleted captured ->
            StepResult (Exited (exitNumber (capturedExit captured))) (Text.pack (capturedStdout captured <> capturedStderr captured)) (Text.pack (capturedStdout captured))
        BoundedTimedOut -> StepResult WallOverrun Text.empty Text.empty
        BoundedOutputLimit -> StepResult OutputOverrun Text.empty Text.empty
        BoundedFailed reason -> StepResult (LaunchFailed (Text.pack reason)) Text.empty Text.empty
  where
    limits = RunBounds (stepWallMicros bounds) (stepOutputBytes bounds) 2000000
    exitNumber ExitSuccess = 0
    exitNumber (ExitFailure code) = code

{- | The names a build child may inherit, compared upper-cased so a Windows spelling
matches: the search path, the home and temporary directories and the tool configuration
roots. Every other name, a compiler package-environment selector included, is dropped.
-}
allowedEnvironment :: [(String, String)] -> [(String, String)]
allowedEnvironment = filter (allowed . map toUpper . fst)
  where
    allowed name = name `elem` names || any (`isPrefixOf` name) ["XDG_", "GHCUP_"]
    names = ["PATH", "HOME", "USERPROFILE", "TMPDIR", "TEMP", "TMP", "CABAL_DIR", "APPDATA", "LOCALAPPDATA", "SYSTEMROOT", "LANG", "LC_ALL"]

-- | A directory this run created and may remove, with the record key that owns it; the constructor is private.
data OwnedWorkspace = OwnedWorkspace DataRootOwnership RecordKey

newtype WorkspaceFault = WorkspaceFailed DataRootError
    deriving (Eq, Show)

-- | Create @parent/ws-NAME@ under an origin record and bind its identity.
openWorkspace :: ProtectedStore -> FilePath -> Text -> IO (Either WorkspaceFault OwnedWorkspace)
openWorkspace store parent name = case workspaceRecord name of
    Left failure -> pure (Left (WorkspaceFailed failure))
    Right key -> do
        acquired <- inEntry store (\session -> acquireDataRoot ownershipRowForHost session key (workspacePath parent name))
        pure (either (Left . WorkspaceFailed) (\owned -> Right (OwnedWorkspace owned key)) acquired)

workspaceRoot :: OwnedWorkspace -> FilePath
workspaceRoot (OwnedWorkspace owned _) = dataRootOwnershipPath owned

{- | Remove exactly the directory this run created, then look at the path again: the
observation is the answer, not the release's own report.
-}
closeWorkspace :: ProtectedStore -> OwnedWorkspace -> IO CleanupObservation
closeWorkspace store workspace@(OwnedWorkspace owned key) =
    inEntry store (\session -> releaseDataRoot ownershipRowForHost session key owned) >>= observeAbsence (workspaceRoot workspace)

-- | Settle the record of a workspace whose owner is gone, then observe its path.
recoverWorkspace :: ProtectedStore -> FilePath -> Text -> IO CleanupObservation
recoverWorkspace store parent name = case workspaceRecord name of
    Left failure -> pure (ReleaseFailed (dataRootErrorMessage failure))
    Right key ->
        inEntry store (\session -> recoverDataRoot ownershipRowForHost session key path)
            >>= observeAbsence path
  where
    path = workspacePath parent name

-- | 128 random bits as 32 lowercase hexadecimal digits.
freshHexId :: IO Text
freshHexId = Text.pack . concatMap hexByte . ByteString.unpack <$> getRandomBytes 16
  where
    hexByte byte = [intToDigit (fromIntegral (byte `div` 16)), intToDigit (fromIntegral (byte `mod` 16))]

workspacePath :: FilePath -> Text -> FilePath
workspacePath parent name = parent </> ("ws-" <> Text.unpack name)

workspaceRecord :: Text -> Either DataRootError RecordKey
workspaceRecord name = either (Left . DataRootStoreFailure) Right (mkRecordKey ("workspace." <> name))

observeAbsence :: FilePath -> Either DataRootError a -> IO CleanupObservation
observeAbsence path outcome = do
    present <- doesPathExist path
    pure $ case outcome of
        Right _ -> if present then StillPresent else Released
        Left failure@(DataRootConflict{}) -> ReleaseConflict (dataRootErrorMessage failure)
        Left failure -> ReleaseFailed (dataRootErrorMessage failure)

{- | Run one ownership decision inside the store's exclusive entry, flattening the store's
own refusal into the data-root failure vocabulary.
-}
inEntry :: ProtectedStore -> (forall session. ProtectedSession session -> IO (Either DataRootError result)) -> IO (Either DataRootError result)
inEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure $ case outcome of
        Left failure -> Left (DataRootStoreFailure failure)
        Right inner -> inner
