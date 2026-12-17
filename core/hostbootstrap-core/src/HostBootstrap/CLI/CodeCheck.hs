{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE LambdaCase #-}

{- | The mandatory common code check and the additive project extension.

A project does not own its source gate. It declares which release of the common
quality policy it was written against and the source roots that release must
find ('CommonQualitySelection'); finalization admits that declaration or
refuses it ('admitCommonQuality'). A project may then /add/ checks of its own
('CheckExtension'), and 'combineChecks' is the one place that turns the common
result and the extension result into a single 'CheckVerdict'. The extension
runs only after the common result passed, and no extension result can turn a
failing common result into a pass.

The common result at this stage is the one structural rule the quality
doctrine states: a required root that disappears fails the check
('observeCommonQuality'). It is not formatter or linter orchestration. The real
common action replaces that one function behind the same shape.

The actions projects supply today are plain @IO ()@. 'projectActionExtension'
is the single adapter that turns one into an extension.
-}
module HostBootstrap.CLI.CodeCheck (
    CommonQualitySelection (..),
    CommonQualityError (..),
    AdmittedCommonQuality,
    currentCommonQualityRelease,
    admitCommonQuality,
    CheckExtension,
    projectActionExtension,
    CheckRoute (..),
    ToCheckRoute (..),
    checkVerdictAt,
    runCheckRoute,
    ExtensionFailure (..),
    ExtensionResult (..),
    runCheckExtension,
    CommonFinding (..),
    CommonResult (..),
    observeCommonQuality,
    CheckVerdict (..),
    combineChecks,
    checkVerdictExitCode,
    renderCheckVerdict,
    enforceCheckVerdict,
)
where

import Control.Exception.Safe (SomeException, displayException, fromException, tryAny)
import Control.Monad (filterM)
import Data.Foldable (traverse_)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import HostBootstrap.Quality.Policy (policyVersion, safeProjectPath)
import System.Directory (doesDirectoryExist)
import System.Exit (ExitCode (..), exitWith)
import System.FilePath ((</>))
import System.IO (hPutStrLn, stderr)

{- | What a project declares: the common quality release it targets and the
source roots, relative to its project root, that release must find.
-}
data CommonQualitySelection = CommonQualitySelection
    { commonQualityRelease :: String
    , commonQualitySourceRoots :: [FilePath]
    }
    deriving (Eq, Show)

-- | Why a selection was refused. Each refusal names what was wrong.
data CommonQualityError
    = -- | the release is not the one this library implements
      UnknownPolicyRelease String
    | -- | no required source root was declared
      NoRequiredSourceRoots
    | -- | the root is empty, absolute, or leaves the project
      UnsafeRequiredSourceRoot FilePath
    | -- | these roots were declared more than once
      DuplicateRequiredSourceRoots [FilePath]
    deriving (Eq, Show)

{- | A selection finalization admitted. Only 'admitCommonQuality' builds one, so
holding one means at least one safe, distinct source root and a known release.
-}
newtype AdmittedCommonQuality = AdmittedCommonQuality (NonEmpty FilePath)
    deriving (Eq, Show)

-- | The one release of the common quality policy this library implements.
currentCommonQualityRelease :: String
currentCommonQualityRelease = policyVersion

-- | Admit a project's declared selection or say what is wrong with it.
admitCommonQuality ::
    CommonQualitySelection ->
    Either CommonQualityError AdmittedCommonQuality
admitCommonQuality selection = do
    requireKnownRelease (commonQualityRelease selection)
    roots <- requireSomeRoots (commonQualitySourceRoots selection)
    traverse_ requireSafeRoot roots
    requireDistinctRoots roots
    pure (AdmittedCommonQuality roots)

requireKnownRelease :: String -> Either CommonQualityError ()
requireKnownRelease release
    | release == currentCommonQualityRelease = Right ()
    | otherwise = Left (UnknownPolicyRelease release)

requireSomeRoots :: [FilePath] -> Either CommonQualityError (NonEmpty FilePath)
requireSomeRoots = maybe (Left NoRequiredSourceRoots) Right . NonEmpty.nonEmpty

requireSafeRoot :: FilePath -> Either CommonQualityError ()
requireSafeRoot root
    | safeProjectPath root = Right ()
    | otherwise = Left (UnsafeRequiredSourceRoot root)

requireDistinctRoots :: NonEmpty FilePath -> Either CommonQualityError ()
requireDistinctRoots roots
    | null repeated = Right ()
    | otherwise = Left (DuplicateRequiredSourceRoots repeated)
  where
    repeated = [root | root :| _ : _ <- NonEmpty.group (NonEmpty.sort roots)]

{- | A project's own checks, added after the common ones. It cannot replace or
reduce them: the only thing a verdict reads from it is whether it failed.
-}
newtype CheckExtension = CheckExtension (IO ())

{- | The one adapter from the @IO ()@ action a project supplies today. Returning
normally passes; ending the process with a failing status, or throwing, fails.
-}
projectActionExtension :: IO () -> CheckExtension
projectActionExtension = CheckExtension

{- | What the @check-code@ command dispatches: a project route that carries its admitted common selection and its extension, or the bare binary's own message.

The bare binary selects no project, so its route carries no 'AdmittedCommonQuality'.
-}
data CheckRoute
    = ProjectChecks AdmittedCommonQuality CheckExtension
    | NoSelectedProject (IO ())

-- | What a command entry hands the command layer as its route; the bare binary supplies its message as a plain action.
class ToCheckRoute source where
    toCheckRoute :: source -> CheckRoute

instance ToCheckRoute CheckRoute where
    toCheckRoute = id

instance ToCheckRoute (IO ()) where
    toCheckRoute = NoSelectedProject

-- | The verdict at one project root: the common check first, the extension only after it passed. The one site that composes the two.
checkVerdictAt :: AdmittedCommonQuality -> CheckExtension -> FilePath -> IO CheckVerdict
checkVerdictAt quality extension root =
    combineChecks (observeCommonQuality quality root) (runCheckExtension extension)

-- | Run a route at a project root: a failing verdict ends the process with its status, and the bare route runs only its message.
runCheckRoute :: CheckRoute -> FilePath -> IO ()
runCheckRoute (ProjectChecks quality extension) root =
    checkVerdictAt quality extension root >>= enforceCheckVerdict
runCheckRoute (NoSelectedProject message) _ = message

-- | How an extension failed.
data ExtensionFailure
    = -- | it ended the process with this failing status
      ExtensionExited Int
    | -- | it threw, rendered with 'displayException'
      ExtensionRaised String
    deriving (Eq, Show)

-- | What the extension reported.
data ExtensionResult
    = ExtensionPassed
    | ExtensionFailed ExtensionFailure
    deriving (Eq, Show)

{- | Run an extension and classify the outcome. Exiting is observed rather
than obeyed, so an extension cannot end the process on its own terms.
Asynchronous exceptions (interruption, timeouts) still propagate.
-}
runCheckExtension :: CheckExtension -> IO ExtensionResult
runCheckExtension (CheckExtension action) = classifyExtension <$> tryAny action

classifyExtension :: Either SomeException () -> ExtensionResult
classifyExtension = \case
    Right () -> ExtensionPassed
    Left failure -> case fromException failure of
        Just ExitSuccess -> ExtensionPassed
        Just (ExitFailure status) -> ExtensionFailed (ExtensionExited status)
        Nothing -> ExtensionFailed (ExtensionRaised (displayException failure))

-- | One thing the common check found wrong.
data CommonFinding
    = -- | a required source root is not a directory under the project root
      RequiredSourceRootMissing FilePath
    deriving (Eq, Show)

-- | What the mandatory common check reported.
data CommonResult
    = CommonPassed
    | CommonViolated (NonEmpty CommonFinding)
    deriving (Eq, Show)

{- | The common check: every required source root of the admitted selection
must still be a directory beneath the declared project root.
-}
observeCommonQuality :: AdmittedCommonQuality -> FilePath -> IO CommonResult
observeCommonQuality (AdmittedCommonQuality roots) projectRoot = do
    missing <- filterM (fmap not . doesDirectoryExist . (projectRoot </>)) (NonEmpty.toList roots)
    pure (commonResultOf (map RequiredSourceRootMissing missing))

commonResultOf :: [CommonFinding] -> CommonResult
commonResultOf = maybe CommonPassed CommonViolated . NonEmpty.nonEmpty

-- | The single verdict a code check ends in.
data CheckVerdict
    = CheckPassed
    | -- | the common check failed; the extension was not consulted
      CheckFailedCommon (NonEmpty CommonFinding)
    | -- | the common check passed and the extension failed
      CheckFailedExtension ExtensionFailure
    deriving (Eq, Show)

{- | The one place a verdict is decided. The common result is obtained first
and a violated one is final: the extension is not run, so it can neither mask
the finding nor end the process before it is reported. Only after a pass is the
extension obtained, and then it can only add a failure.
-}
combineChecks :: (Monad m) => m CommonResult -> m ExtensionResult -> m CheckVerdict
combineChecks common extension = do
    commonResult <- common
    case commonResult of
        CommonViolated findings -> pure (CheckFailedCommon findings)
        CommonPassed -> extensionVerdict <$> extension

extensionVerdict :: ExtensionResult -> CheckVerdict
extensionVerdict = \case
    ExtensionPassed -> CheckPassed
    ExtensionFailed failure -> CheckFailedExtension failure

{- | The process status of a verdict. A failed check ends with 2 (common) or 3
(extension), so it cannot be mistaken for the status 1 of an uncaught exception.
-}
checkVerdictExitCode :: CheckVerdict -> ExitCode
checkVerdictExitCode = \case
    CheckPassed -> ExitSuccess
    CheckFailedCommon _ -> ExitFailure 2
    CheckFailedExtension _ -> ExitFailure 3

-- | The lines that explain a failing verdict; none for a pass.
renderCheckVerdict :: CheckVerdict -> [String]
renderCheckVerdict = \case
    CheckPassed -> []
    CheckFailedCommon findings -> map renderCommonFinding (NonEmpty.toList findings)
    CheckFailedExtension failure -> [renderExtensionFailure failure]

renderCommonFinding :: CommonFinding -> String
renderCommonFinding (RequiredSourceRootMissing root) =
    "check-code: the common quality check found no directory for the required source root " <> show root

renderExtensionFailure :: ExtensionFailure -> String
renderExtensionFailure = \case
    ExtensionExited status -> "check-code: the project extension exited with status " <> show status
    ExtensionRaised message -> "check-code: the project extension raised " <> message

{- | Return only when the verdict passed. A failing verdict is rendered once on
standard error and ends the process with its status.
-}
enforceCheckVerdict :: CheckVerdict -> IO ()
enforceCheckVerdict verdict = case checkVerdictExitCode verdict of
    ExitSuccess -> pure ()
    failure -> do
        traverse_ (hPutStrLn stderr) (renderCheckVerdict verdict)
        exitWith failure
