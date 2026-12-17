{-# LANGUAGE OverloadedStrings #-}

{- | The isolated executor for one reviewed source mutation.

The executor binds a source edit, a baseline build, a scoped test and a failing assertion to one
run-owned candidate (@documents/engineering/gate_evidence.md@). A candidate stages a closed list of
files from the working tree into a workspace this run owns, builds and runs the selected case on the
unedited bytes, applies the one-line edit, rebuilds, runs the same case and hashes the test
executable before, between and after. Every child runs through "HostBootstrap.Harness.Supervised":
bounded in time and output, one grouped process at a time, with a closed environment. The
workspace is released and the path observed again; "HostBootstrap.Harness.Mutation" reads those
observations into the outcome. A test program prints its summary and its failure detail on standard
output, which is the only stream read for them, so a line on standard error cannot hide a summary.

The stages are exported because 'runMutation' is built from them and a control can interpose
between them while no child is running.
-}
module HostBootstrap.Harness.Mutation.Run (
    ExecutorEnv (..),
    Candidate (..),
    OpenCandidate,
    openCandidate,
    exerciseCandidate,
    closeCandidate,
    runMutation,
) where

import Control.Exception.Safe (onException, tryIO)
import Control.Monad (filterM, unless)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (..), runExceptT, throwE, withExceptT)
import Data.Bifunctor (bimap, first)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Digest (DigestError, measurePathSetDigest, sha256Hex)
import HostBootstrap.Harness.Mutation
import HostBootstrap.Harness.Supervised
import HostBootstrap.HostTool (AbsExe, absExePath, mkAbsExe)
import HostBootstrap.Protected (ProtectedStore)
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.Environment (getEnvironment)
import System.FilePath (takeDirectory, (</>))

-- | What the caller chooses: the project tool, the store that owns workspaces and every limit.
data ExecutorEnv = ExecutorEnv
    { executorCabal :: AbsExe
    , executorStore :: ProtectedStore
    , executorScratch :: FilePath
    , executorBuild :: StepBounds
    , executorRun :: StepBounds
    , executorMaxFiles :: Int
    , executorMaxBytes :: Int
    }

-- | A closed list of files, each a checkout-relative source and the workspace-relative place it is staged.
data Candidate = Candidate
    { candidateRoot :: FilePath
    , candidateFiles :: [(FilePath, FilePath)]
    }

-- | A staged candidate that holds its workspace; the constructor is private.
data OpenCandidate = OpenCandidate
    { heldSpec :: MutationSpec
    , heldCandidate :: Candidate
    , heldWorkspace :: OwnedWorkspace
    , heldEdit :: (FilePath, ByteString)
    , heldDigest :: Text
    }

{- | Stage the candidate: read the live working-tree bytes, apply the edit in memory, check the
limits, measure the source digest and copy the unedited bytes into a fresh owned workspace.
-}
openCandidate :: ExecutorEnv -> Candidate -> MutationSpec -> IO (Either NotRunReason OpenCandidate)
openCandidate env candidate spec = runExceptT $ do
    let files = candidateFiles candidate
        source = Text.unpack (mutationSource spec)
        refuse = maybe (throwE StageRefused) pure
    destination <- refuse (lookup source files)
    unless (length files <= executorMaxFiles env) (throwE StageRefused)
    before <- withExceptT (const StageRefused) (ExceptT (measureSources candidate))
    contents <- ExceptT (first (const StageRefused) <$> tryIO (traverse (ByteString.readFile . (candidateRoot candidate </>) . fst) files))
    unless (sum (map ByteString.length contents) <= executorMaxBytes env) (throwE StageRefused)
    live <- refuse (lookup source (zip (map fst files) contents))
    text <- either (const (throwE (EditRefused SourceNotUtf8))) pure (TextEncoding.decodeUtf8' live)
    edited <- either (throwE . EditRefused) pure (applyLineEdit spec text)
    name <- lift freshHexId
    owned <- withExceptT (const WorkspaceRefused) (ExceptT (openWorkspace (executorStore env) (executorScratch env) name))
    placed <- lift (tryIO (mapM_ (place (workspaceRoot owned)) (zip (map snd files) contents)))
    either (const (lift (closeWorkspace (executorStore env) owned) >> throwE StageRefused)) pure placed
    pure (OpenCandidate spec candidate owned (destination, TextEncoding.encodeUtf8 edited) before)

{- | Build and run the selected case on the unedited bytes, apply the edit, rebuild, run the same
case again and observe the executable's identity and the checkout. A step that stops the exercise
short is a value, not an exception.
-}
exerciseCandidate :: ExecutorEnv -> OpenCandidate -> IO Exercise
exerciseCandidate env held = do
    environment <- allowedEnvironment <$> getEnvironment
    let root = workspaceRoot (heldWorkspace held)
        target = Text.unpack (mutationTarget (heldSpec held))
        selection = ["--pattern", "$0 == \"" <> Text.unpack (mutationCase (heldSpec held)) <> "\""]
        cabal = runStep (executorBuild env) root environment (executorCabal env)
        suite executable = runStep (executorRun env) root environment executable selection
    fmap (either id id) . runExceptT $ do
        (baseline, baselineHash) <- withExceptT (\(phase, end) -> BaselineStopped phase end NoSummary) (builtArtifact cabal target)
        healthy <- lift (suite baseline)
        unless (passedOnce healthy) (throwE (BaselineStopped RunBaseline (stepEnd healthy) (readSummary (stepStandardOutput healthy))))
        written <- lift (tryIO (place root (heldEdit held)))
        either (throwE . VariantStopped . launchFailure) pure written
        (variant, variantHash) <- withExceptT (VariantStopped . snd) (builtArtifact cabal target)
        ran <- lift (suite variant)
        final <- lift (digestOf variant)
        after <- lift (measureSources (heldCandidate held))
        let artifact = Artifact baselineHash variantHash (either (const Text.empty) id final)
        pure (VariantRan (Observed artifact (after == Right (heldDigest held)) (stepEnd ran) (stepStandardOutput ran)))

-- | Release the workspace and observe the path.
closeCandidate :: ExecutorEnv -> OpenCandidate -> IO CleanupObservation
closeCandidate env = closeWorkspace (executorStore env) . heldWorkspace

-- | Stage, exercise and classify one mutation; the workspace is released on every path out.
runMutation :: ExecutorEnv -> [Review] -> Candidate -> MutationSpec -> IO MutationOutcome
runMutation env reviews candidate spec =
    openCandidate env candidate spec >>= either (pure . NotRun) classified
  where
    classified held = do
        exercise <- exerciseCandidate env held `onException` closeCandidate env held
        classifyMutation reviews spec exercise <$> closeCandidate env held

-- | Build a target and name its test executable with the digest of its bytes.
builtArtifact :: ([String] -> IO StepResult) -> String -> ExceptT (Phase, StepEnd) IO (AbsExe, Text)
builtArtifact cabal target = do
    _ <- ExceptT (succeeded BuildBaseline <$> cabal ["build", "--offline", target])
    listed <- ExceptT (succeeded LocateBaseline <$> cabal ["list-bin", "--offline", target])
    located <- lift (lastExecutable (stepOutput listed))
    executable <- maybe (throwE (LocateBaseline, LaunchFailed "the project named no test executable")) pure located
    digest <- withExceptT ((,) LocateBaseline) (ExceptT (digestOf executable))
    pure (executable, digest)

succeeded :: Phase -> StepResult -> Either (Phase, StepEnd) StepResult
succeeded phase result = if stepEnd result == Exited 0 then Right result else Left (phase, stepEnd result)

passedOnce :: StepResult -> Bool
passedOnce result = stepEnd result == Exited 0 && readSummary (stepStandardOutput result) == AllPassed 1

-- | The last line of a command's output that names an existing file by an absolute path.
lastExecutable :: Text -> IO (Maybe AbsExe)
lastExecutable output = listToMaybe <$> filterM (doesFileExist . absExePath) candidates
  where
    candidates = [executable | line <- reverse (Text.lines output), Right executable <- [mkAbsExe (Text.unpack (Text.strip line))]]

digestOf :: AbsExe -> IO (Either StepEnd Text)
digestOf executable = bimap launchFailure sha256Hex <$> tryIO (ByteString.readFile (absExePath executable))

launchFailure :: IOError -> StepEnd
launchFailure = LaunchFailed . Text.pack . show

-- | The digest of the live working-tree bytes of every staged source.
measureSources :: Candidate -> IO (Either DigestError Text)
measureSources candidate = measurePathSetDigest (candidateRoot candidate) (map fst (candidateFiles candidate))

place :: FilePath -> (FilePath, ByteString) -> IO ()
place root (destination, bytes) = do
    createDirectoryIfMissing True (takeDirectory (root </> destination))
    ByteString.writeFile (root </> destination) bytes
