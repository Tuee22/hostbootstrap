{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

{- | The closed outcome of one reviewed source mutation and the pure decisions that reach it.

@documents/engineering/gate_evidence.md@ credits a kill only when the variant builds, the intended
case runs and the designated assertion detects the fault, and it names every other result a
mutation run can end in. This module is that vocabulary and the one total function that reads an
isolated run's observations into it. "HostBootstrap.Harness.Mutation.Run" produces the
observations. Nothing here touches a file, a process or a clock, so every decision is checked on
values and the module stages into a standalone oracle project on its own.

A mutation is reviewed data: one source line, its replacement, the case that must notice, and the
fragments of that case's output that prove the intended assertion fired. 'applyLineEdit' refuses an
edit that is not exactly one different line, so a definition that has drifted from its source is a
refusal and never a silent no-op.
-}
module HostBootstrap.Harness.Mutation (
    -- * What a step and its cleanup observed
    StepEnd (..),
    CleanupObservation (..),
    Summary (..),
    readSummary,

    -- * The reviewed edit
    MutationSpec (..),
    parseMutationSpec,
    EditRefusal (..),
    applyLineEdit,
    Review (..),

    -- * The exercise and its classification
    Phase (..),
    Artifact (..),
    Observed (..),
    Exercise (..),
    Fault (..),
    NotRunReason (..),
    MutationOutcome (..),
    classifyMutation,
) where

import Data.Aeson (FromJSON (..), ToJSON, decodeStrict', withObject, (.:))
import Data.ByteString (ByteString)
import Data.Char (isControl, isDigit)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import Text.Read (readMaybe)

-- | How one bounded step ended.
data StepEnd = Exited Int | WallOverrun | OutputOverrun | LaunchFailed Text
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | What an independent look at the owned workspace found once release had run.
data CleanupObservation = Released | ReleaseConflict Text | StillPresent | ReleaseFailed Text
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | What the last line of a test run reported.
data Summary = AllPassed Int | SomeFailed Int Int | NoSummary
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

{- | Read the last non-blank line of a test run: @All N tests passed@ or
@M out of N tests failed@, each optionally followed by a duration.
-}
readSummary :: Text -> Summary
readSummary output = case Text.words (snd (Text.breakOnEnd "\n" (Text.stripEnd output))) of
    "All" : count : "tests" : "passed" : _ -> maybe NoSummary AllPassed (number count)
    failed : "out" : "of" : count : "tests" : "failed" : _ -> fromMaybe NoSummary (SomeFailed <$> number failed <*> number count)
    _ -> NoSummary
  where
    number :: Text -> Maybe Int
    number digits
        | Text.length digits <= 9 && Text.all isDigit digits = readMaybe (Text.unpack digits)
        | otherwise = Nothing

{- | One reviewed single-line edit and the evidence that its kill is the intended one.
The file's @owner@ names the invariant the edited line protects.
-}
data MutationSpec = MutationSpec
    { mutationId :: Text
    , mutationOwner :: Text
    , mutationSource :: Text
    , mutationOriginal :: Text
    , mutationReplacement :: Text
    , mutationTarget :: Text
    , mutationCase :: Text
    , mutationRefusal :: Text
    , mutationObserved :: Text
    }
    deriving (Eq, Show)

instance FromJSON MutationSpec where
    parseJSON = withObject "mutation" $ \fields ->
        MutationSpec
            <$> fields .: "id"
            <*> fields .: "owner"
            <*> fields .: "source"
            <*> fields .: "original_line"
            <*> fields .: "replacement_line"
            <*> fields .: "target"
            <*> fields .: "case"
            <*> fields .: "expected_refusal"
            <*> fields .: "observed_mutation"

-- | A malformed definition, including a missing key, is 'Nothing'.
parseMutationSpec :: ByteString -> Maybe MutationSpec
parseMutationSpec = decodeStrict'

-- | Why an edit was refused before anything was built.
data EditRefusal = PreimageAbsent | PreimageRepeated Int | ReplacementMultiline | ReplacementUnchanged | SourceNotUtf8 | SelectorUnsafe
    deriving (Eq, Show)

{- | Replace the one line equal to the definition's original with its replacement,
keeping every other byte. The case selector is part of the edit because it is later
quoted into a command line.
-}
applyLineEdit :: MutationSpec -> Text -> Either EditRefusal Text
applyLineEdit spec source
    | unsafeSelector (mutationCase spec) = Left SelectorUnsafe
    | Text.any (== '\n') replacement = Left ReplacementMultiline
    | replacement == original = Left ReplacementUnchanged
    | otherwise = case length (filter (== original) sourceLines) of
        1 -> Right (Text.intercalate "\n" (map swap sourceLines))
        0 -> Left PreimageAbsent
        count -> Left (PreimageRepeated count)
  where
    original = mutationOriginal spec
    replacement = mutationReplacement spec
    sourceLines = Text.splitOn "\n" source
    swap line = if line == original then replacement else line

unsafeSelector :: Text -> Bool
unsafeSelector selector = Text.null selector || Text.any (\character -> character `elem` ['"', '\\'] || isControl character) selector

-- | A reviewer's record that one mutation, with exactly these lines, is equivalent. An input, never inferred.
data Review = Review
    { reviewMutation :: Text
    , reviewOriginal :: Text
    , reviewReplacement :: Text
    }
    deriving (Eq, Show)

-- | The steps of one isolated exercise, in the order they run.
data Phase = BuildBaseline | LocateBaseline | RunBaseline | BuildVariant | RunVariant
    deriving (Eq, Show)

-- | SHA-256 of the test executable after the first build, after the rebuild and after the run.
data Artifact = Artifact
    { baselineDigest :: Text
    , variantDigest :: Text
    , finalDigest :: Text
    }
    deriving (Eq, Show)

-- | Everything a variant's run left behind.
data Observed = Observed
    { observedArtifact :: Artifact
    , observedCheckoutHeld :: Bool
    , observedEnd :: StepEnd
    , observedOutput :: Text
    }
    deriving (Eq, Show)

-- | How far an exercise got.
data Exercise = BaselineStopped Phase StepEnd Summary | VariantStopped StepEnd | VariantRan Observed
    deriving (Eq, Show)

-- | Why an exercise cannot be read as evidence either way.
data Fault
    = BaselineUnhealthy Phase
    | VariantNotRebuilt
    | ArtifactDrifted
    | CheckoutChanged
    | StepFailed Phase
    | RunInconclusive
    | UnexpectedExit Int
    | ReviewContradicted
    deriving (Eq, Show)

-- | Why nothing was built.
data NotRunReason = EditRefused EditRefusal | StageRefused | WorkspaceRefused
    deriving (Eq, Show)

-- | The distinct terminal result of one mutation.
data MutationOutcome
    = Killed
    | Survived
    | ReviewedEquivalent
    | CompileInvalid
    | WrongAssertion
    | TimedOut Phase
    | InfrastructureError Fault
    | CleanupFailed CleanupObservation
    | NotRun NotRunReason
    deriving (Eq, Show)

{- | Read one exercise and the observed cleanup into the outcome. Total, and the first
matching rule wins: a workspace that was not released dominates even a kill, and a kill
needs a healthy baseline, a rebuilt executable that is unchanged through the run, a
held checkout, one selected case that failed and both evidence fragments.
-}
classifyMutation :: [Review] -> MutationSpec -> Exercise -> CleanupObservation -> MutationOutcome
classifyMutation reviews spec exercise cleanup
    | cleanup /= Released = CleanupFailed cleanup
    | otherwise = case exercise of
        BaselineStopped phase _ _ -> InfrastructureError (BaselineUnhealthy phase)
        VariantStopped end -> classifyBuild end
        VariantRan observed -> classifyRun reviews spec observed

-- | A rebuild that stopped: a wall overrun or a failed build is the variant's, anything else is not.
classifyBuild :: StepEnd -> MutationOutcome
classifyBuild end = case end of
    WallOverrun -> TimedOut BuildVariant
    Exited code | code /= 0 -> CompileInvalid
    _ -> InfrastructureError (StepFailed BuildVariant)

classifyRun :: [Review] -> MutationSpec -> Observed -> MutationOutcome
classifyRun reviews spec observed
    | not (observedCheckoutHeld observed) = InfrastructureError CheckoutChanged
    | variantDigest artifact == baselineDigest artifact = InfrastructureError VariantNotRebuilt
    | finalDigest artifact /= variantDigest artifact = InfrastructureError ArtifactDrifted
    | otherwise = case observedEnd observed of
        WallOverrun -> TimedOut RunVariant
        OutputOverrun -> TimedOut RunVariant
        LaunchFailed _ -> InfrastructureError (StepFailed RunVariant)
        Exited code -> classifyExit reviews spec code (observedOutput observed)
  where
    artifact = observedArtifact observed

-- | A run that finished: the exit status and the one-test summary decide, then the fragments.
classifyExit :: [Review] -> MutationSpec -> Int -> Text -> MutationOutcome
classifyExit reviews spec code output = case (code, readSummary output) of
    (0, AllPassed 1) -> if reviewed reviews spec then ReviewedEquivalent else Survived
    (0, _) -> InfrastructureError RunInconclusive
    (1, SomeFailed 1 1) -> classifyFailure reviews spec output
    _ -> InfrastructureError (UnexpectedExit code)

-- | The one selected case failed: a kill only when its output carries both fragments of the intended assertion.
classifyFailure :: [Review] -> MutationSpec -> Text -> MutationOutcome
classifyFailure reviews spec output
    | not (all present [mutationRefusal spec, mutationObserved spec]) = WrongAssertion
    | reviewed reviews spec = InfrastructureError ReviewContradicted
    | otherwise = Killed
  where
    present fragment = not (Text.null fragment) && fragment `Text.isInfixOf` output

reviewed :: [Review] -> MutationSpec -> Bool
reviewed reviews spec = any (== Review (mutationId spec) (mutationOriginal spec) (mutationReplacement spec)) reviews
