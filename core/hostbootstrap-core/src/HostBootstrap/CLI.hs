{-# LANGUAGE GADTs #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}

{- | The fixed @optparse-applicative@ command tree and the generic entrypoints
project binaries use to extend it.

The command surface is **fixed and closed** (development_plan_standards § P):
every project binary — and the bare @hostbootstrap@ binary — surfaces the same
tree: @project@, @test@, @service@, @context@, and @check-code@.

Before that parser, 'runCLI' recognizes seven private entries in this order:

* Installed-identity provisioning creates or validates the executable's
  @.handoff.key@, @.handoff.pub@, @.build.key@, @.activation.key@ and
  @.activation.pub@ sidecars, then returns success.
* The exposure relay validates its target arguments and serves their listeners.
* The registry operation reads a Docker Hub credential from standard input and
  supplies the Docker child with its scoped configuration.
* The working-directory wrapper consumes a directory, executable and argv,
  then changes directory and executes it; native Windows refuses this entry.
* The shipped-command entry consumes its stdin command protocol and runs the
  requested tool under its owner; native Windows refuses this entry.
* The forward lifecycle child loads the installed verification key and enters
  its authenticated handoff exchange.
* The frame child requires protocol standard input/output and answers one
  transaction; ordinary operator input is refused with a failing diagnostic.

None of those entries belongs to the command tree or appears in @--help@.
@hostbootstrap-core@ is a **library of composable tools**,
including the @ensure@ reconciler primitives a project runs as @ensure-*@ chain
steps, not a CLI topology, so a project never adds a command. A project extends
the core only through the checked builder streams finalized into 'ProjectSpec':
ordered steps, schema artifacts, its test suite, a typed service registry, its
required common quality selection and additive @check-code@ extension, and the
project-owned restricted config assembler plus its distinct test-config
initializer.

A project binary calls 'runHostBootstrapCLI' with an already finalized opaque
'ProjectSpec'. Finalization checks a non-empty test suite; unique test cases,
artifacts, assembly inputs, and services; at least one step fragment; exactly
one forward-child projector; and an admitted common quality selection (a known
policy release and safe, distinct required source roots). Concrete projection
under a canonical root and validated config calls 'mkStepPlan' to validate a
non-empty step list, step identities, frames, descent, and reverse rules. The
finalized spec extends the core command tree ('HostBootstrap.Command.coreCommands').
The bare @hostbootstrap@ binary (built like any project binary, not baked into the
base image) uses the separate 'runBareHostBootstrapCLI'. See
@documents/architecture/hostbootstrap_core_library.md@.
-}
module HostBootstrap.CLI (
    ProjectSpec,
    ProjectSpecBuilder,
    ProjectSpecError (..),
    projectSpec,
    addArtifacts,
    addAssemblyInputs,
    addSteps,
    addServices,
    addForwardChildPlan,
    ParentFrameId (..),
    ChildFrameId (..),
    finalizeProjectSpec,
    projectServiceVariantNames,
    projectArtifactNames,
    projectStepPlan,
    CommonQualitySelection (..),
    CommonQualityError (..),
    currentCommonQualityRelease,
    CheckExtension,
    projectActionExtension,
    ExtensionFailure (..),
    ExtensionResult (..),
    runCheckExtension,
    CommonFinding (..),
    CommonResult (..),
    CheckVerdict (..),
    combineChecks,
    checkVerdictExitCode,
    renderCheckVerdict,
    projectCheckVerdict,
    runProjectChecks,
    runHostBootstrapCLI,
    runBareHostBootstrapCLI,
    interpretFrameTransaction,
    interpretProjectFrameTransaction,
)
where

import Control.Applicative ((<|>))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.List (group, sort)
import Data.Text (Text)
import qualified Data.Text as T
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    authorityErrorMessage,
    withInstalledProjectIdentity,
 )
import HostBootstrap.CLI.Bare (
    BareConfig,
    bareAssemble,
    bareClusterLiveSuite,
    bareInit,
    bareStepPlan,
    bareTestCodec,
    bareTestInit,
 )
import HostBootstrap.CLI.CodeCheck (
    AdmittedCommonQuality,
    CheckExtension,
    CheckRoute (..),
    CheckVerdict (..),
    CommonFinding (..),
    CommonQualityError (..),
    CommonQualitySelection (..),
    CommonResult (..),
    ExtensionFailure (..),
    ExtensionResult (..),
    ToCheckRoute (..),
    admitCommonQuality,
    checkVerdictAt,
    checkVerdictExitCode,
    combineChecks,
    currentCommonQualityRelease,
    projectActionExtension,
    renderCheckVerdict,
    runCheckExtension,
    runCheckRoute,
 )
import HostBootstrap.CLI.CommandLine (configureUtf8Output, runCommandLine)
import HostBootstrap.Cluster.Exposure.Internal (runExposureRelayEntry)
import HostBootstrap.Cluster.Shipped (interpretShippedClusterExposure, interpretShippedClusterObject)
import HostBootstrap.Command (coreCommands)
import HostBootstrap.Command.Child (interpretShippedRecoveryObservation, lifecycleChildArguments, runForwardLifecycleChild)
import HostBootstrap.Config.Class (
    AssemblyRequest (..),
    ConfigAssembly,
    ConfigInput,
    InitArgs (..),
    ProjectCfg (..),
    TestCfg (..),
    configInputPath,
    runConfigAssembly,
 )
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Dhall.Gen (
    CodecWitness,
    ConfigArtifact,
    artifactName,
    coreArtifacts,
 )
import HostBootstrap.Effect.Run (runWorkingDirectoryEntry, workingDirectoryEntryArguments)
import HostBootstrap.Ensure.Colima.Backend.Runner (runShippedCommandEntry, shippedCommandEntryArguments)
import HostBootstrap.Handoff.Transaction (classifyFrameChild, frameInterpreter, runFrameChildEntry)
import HostBootstrap.Harness (
    TestSuite,
    caseIdText,
    testSuiteCaseCount,
    testSuiteCaseIds,
 )
import HostBootstrap.Identity.Install (provisionInstalledIdentity)
import HostBootstrap.Lifecycle.FrameRole (ChildFrameId (..), ParentFrameId (..))
import HostBootstrap.Lift.Context (LiftContext)
import HostBootstrap.Ownership.Shipped (interpretShippedOwnership)
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    withFinalizedProjectSpec,
 )
import HostBootstrap.ProjectPlan.Construct.Internal (refuseForwardChildPlan)
import HostBootstrap.ProjectRoot (CanonicalProjectRoot)
import HostBootstrap.Registry (
    registryHandoffArgument,
    runRegistryDockerEntry,
    withForwardedRegistryAuth,
    withRegistryHandoffAuth,
 )
import HostBootstrap.Service (
    ServiceRegistry,
    ServiceRegistryError,
    emptyServiceRegistry,
    mergeServiceRegistries,
    serviceVariantNames,
 )
import HostBootstrap.Step (
    Step,
    StepPlan,
    StepPlanError (..),
    mkStepPlan,
 )
import System.Directory (getCurrentDirectory)
import System.Environment (getArgs, getExecutablePath)
import System.Exit (die)

{- | A derived project's required extension points, generic over the project's
config type @cfg@ and the project's test-config type @tcfg@. There are no
per-project commands: the surface is fixed (§ P). A project supplies its runtime
test suite, its common quality selection and additive code-check extension,
schema artifact delta, lift chain (whose steps carry their own descent and their
own reverse effect, § W), service-handler registry, one scope-aware restricted
project-config assembler, and its test-config initializer. The bare core binary
uses 'runBareHostBootstrapCLI' instead.
-}
data ProjectSpec cfg tcfg = ProjectSpec
    { psTestSuite :: TestSuite
    , psCommonQuality :: AdmittedCommonQuality
    -- ^ the admitted selection: the mandatory check a project cannot replace
    , psCheckExtension :: CheckExtension
    -- ^ the project's own checks, added after the common ones
    , psArtifacts :: [ConfigArtifact]
    , psTestCodec :: CodecWitness tcfg
    , psAssemblyInputs :: [ConfigInput]
    , psServices :: ServiceRegistry cfg
    , psStepPlan ::
        forall scope rootId.
        CanonicalProjectRoot scope rootId ->
        cfg scope ->
        Either StepPlanError StepPlan
    {- ^ The one validated plan. It is built under the admitted
    'CanonicalProjectRoot' (§ X), so every step — its forward action and the
    descent it declares — derives its project-relative paths from that one
    authority rather than from @cwd@ or a serialized path.
    -}
    , psForwardChildPlan ::
        forall scope.
        cfg scope ->
        ParentFrameId ->
        ChildFrameId ->
        LiftContext ->
        Either String (FilePath, cfg scope, StepPlan)
    , psTestInit :: InitArgs -> tcfg
    {- ^ Interpret the parsed @init@ flags into the project's test config
    (@test init@) — needs no pre-existing project config.
    -}
    , psAssemble ::
        forall projectId scope.
        AssemblyRequest projectId tcfg (TestVariant tcfg) scope ->
        ConfigAssembly scope (cfg scope)
    {- ^ The sole default-bearing project-config assembler. Its closed request
    separates Production init from one exact generative Harness run; its
    restricted effect permits only declared config reads.
    -}
    }

newtype StepFragment cfg = StepFragment
    { runStepFragment ::
        forall scope rootId.
        CanonicalProjectRoot scope rootId ->
        cfg scope ->
        [Step]
    }

{- | Opaque unfinished project specification. It cannot be dispatched. Step and
service contributions are additive, and each step carries its own descent and
reverse effect, so there is no lifecycle slot beside the plan.
-}
data ProjectSpecBuilder cfg tcfg = ProjectSpecBuilder
    { pbTestSuite :: TestSuite
    , pbCommonQuality :: CommonQualitySelection
    , pbCheckExtension :: CheckExtension
    , pbArtifacts :: [ConfigArtifact]
    , pbTestCodec :: CodecWitness tcfg
    , pbAssemblyInputs :: [ConfigInput]
    , pbStepFragments :: [StepFragment cfg]
    , pbServiceRegistries :: [ServiceRegistry cfg]
    , pbForwardChildPlan ::
        forall scope.
        cfg scope ->
        ParentFrameId ->
        ChildFrameId ->
        LiftContext ->
        Either String (FilePath, cfg scope, StepPlan)
    , pbForwardChildPlanCount :: Int
    , pbTestInit :: InitArgs -> tcfg
    , pbAssemble ::
        forall projectId scope.
        AssemblyRequest projectId tcfg (TestVariant tcfg) scope ->
        ConfigAssembly scope (cfg scope)
    }

data ProjectSpecError
    = EmptyProjectTestSuite
    | DuplicateProjectCaseIds [T.Text]
    | CoreArtifactShadowing [String]
    | DuplicateProjectArtifacts [String]
    | DuplicateAssemblyInputs [FilePath]
    | MissingStepPlan
    | MissingForwardChildPlan
    | DuplicateForwardChildPlan
    | InvalidServiceRegistry ServiceRegistryError
    | InvalidCommonQuality CommonQualityError
    deriving (Eq, Show)

{- | Start an unfinished project spec from the streams that are intrinsically
single values. It still needs steps before finalization.

The common quality selection is a required argument, so no spec exists without
one, and the check extension only adds to what that selection requires. A
project's existing @IO ()@ check action enters through 'projectActionExtension'.
-}
projectSpec ::
    TestSuite ->
    CommonQualitySelection ->
    CheckExtension ->
    [ConfigArtifact] ->
    CodecWitness tcfg ->
    (InitArgs -> tcfg) ->
    ( forall projectId scope.
      AssemblyRequest projectId tcfg (TestVariant tcfg) scope ->
      ConfigAssembly scope (cfg scope)
    ) ->
    ProjectSpecBuilder cfg tcfg
projectSpec suite quality extension arts testCodec testInit assemble =
    ProjectSpecBuilder
        { pbTestSuite = suite
        , pbCommonQuality = quality
        , pbCheckExtension = extension
        , pbArtifacts = arts
        , pbTestCodec = testCodec
        , pbAssemblyInputs = []
        , pbStepFragments = []
        , pbServiceRegistries = []
        , pbForwardChildPlan = refuseForwardChildPlan
        , pbForwardChildPlanCount = 0
        , pbTestInit = testInit
        , pbAssemble = assemble
        }

-- | Add schema/artifact contributions without replacing prior layers.
addArtifacts ::
    [ConfigArtifact] ->
    ProjectSpecBuilder cfg tcfg ->
    ProjectSpecBuilder cfg tcfg
addArtifacts artifacts builder =
    builder{pbArtifacts = pbArtifacts builder ++ artifacts}

{- | Declare the complete read-only input allowlist available to
'psAssemble'. Repeated calls append in declaration order.
-}
addAssemblyInputs ::
    [ConfigInput] ->
    ProjectSpecBuilder cfg tcfg ->
    ProjectSpecBuilder cfg tcfg
addAssemblyInputs inputs builder =
    builder{pbAssemblyInputs = pbAssemblyInputs builder ++ inputs}

{- | Add one ordered step fragment. Repeated calls append rather than replace.
The combined list is validated into an opaque non-empty 'StepPlan' for each
decoded Production config before an interpreter can consume it.

The fragment receives the admitted 'CanonicalProjectRoot' so a step can derive
its project-relative paths — and the descent it declares with
'HostBootstrap.Step.descendsVia' — from that one authority (§ X).
-}
addSteps ::
    ( forall scope rootId.
      CanonicalProjectRoot scope rootId ->
      cfg scope ->
      [Step]
    ) ->
    ProjectSpecBuilder cfg tcfg ->
    ProjectSpecBuilder cfg tcfg
addSteps fragment builder =
    builder{pbStepFragments = pbStepFragments builder ++ [StepFragment fragment]}

{- | Add a checked typed service registry. Repeated calls compose in declaration
order; duplicate identities are rejected by finalization.
-}
addServices ::
    ServiceRegistry cfg ->
    ProjectSpecBuilder cfg tcfg ->
    ProjectSpecBuilder cfg tcfg
addServices registry builder =
    builder{pbServiceRegistries = pbServiceRegistries builder ++ [registry]}

{- | Install the one project-specific forward-child projector.

The builder retains a refusing function even before installation, avoiding an
impredicative optional field.  The separate count saturates at two so duplicate
installation remains a closed validation state rather than unbounded input.
-}
addForwardChildPlan ::
    ( forall scope.
      cfg scope ->
      ParentFrameId ->
      ChildFrameId ->
      LiftContext ->
      Either String (FilePath, cfg scope, StepPlan)
    ) ->
    ProjectSpecBuilder cfg tcfg ->
    ProjectSpecBuilder cfg tcfg
addForwardChildPlan projector builder =
    builder
        { pbForwardChildPlan = projector
        , pbForwardChildPlanCount = case pbForwardChildPlanCount builder of
            0 -> 1
            _ -> 2
        }

finalizeProjectSpec ::
    ProjectSpecBuilder cfg tcfg ->
    Either ProjectSpecError (ProjectSpec cfg tcfg)
finalizeProjectSpec builder = do
    validateBase
    quality <- first InvalidCommonQuality (admitCommonQuality (pbCommonQuality builder))
    services <- foldServices
    pure
        ProjectSpec
            { psTestSuite = pbTestSuite builder
            , psCommonQuality = quality
            , psCheckExtension = pbCheckExtension builder
            , psArtifacts = pbArtifacts builder
            , psTestCodec = pbTestCodec builder
            , psAssemblyInputs = pbAssemblyInputs builder
            , psServices = services
            , psStepPlan = \root cfg ->
                mkStepPlan
                    (concatMap (\fragment -> runStepFragment fragment root cfg) (pbStepFragments builder))
            , psForwardChildPlan = pbForwardChildPlan builder
            , psTestInit = pbTestInit builder
            , psAssemble = pbAssemble builder
            }
  where
    validateBase
        | testSuiteCaseCount (pbTestSuite builder) == 0 = Left EmptyProjectTestSuite
        | not (null duplicateCases) =
            Left (DuplicateProjectCaseIds (map caseIdText duplicateCases))
        | not (null shadowedArtifacts) = Left (CoreArtifactShadowing shadowedArtifacts)
        | not (null duplicateArtifacts) = Left (DuplicateProjectArtifacts duplicateArtifacts)
        | not (null duplicateInputs) = Left (DuplicateAssemblyInputs duplicateInputs)
        | null (pbStepFragments builder) = Left MissingStepPlan
        | pbForwardChildPlanCount builder == 0 = Left MissingForwardChildPlan
        | pbForwardChildPlanCount builder /= 1 = Left DuplicateForwardChildPlan
        | otherwise = Right ()
    caseIds = testSuiteCaseIds (pbTestSuite builder)
    duplicateCases = duplicates caseIds
    artifactNames = map (T.unpack . artifactName) (pbArtifacts builder)
    coreArtifactNames = map (T.unpack . artifactName) coreArtifacts
    shadowedArtifacts = filter (`elem` coreArtifactNames) artifactNames
    duplicateArtifacts = duplicates artifactNames
    duplicateInputs = duplicates (map configInputPath (pbAssemblyInputs builder))
    foldServices =
        foldl merge (Right emptyServiceRegistry) (pbServiceRegistries builder)
    merge accumulated next =
        accumulated >>= \current ->
            either (Left . InvalidServiceRegistry) Right (mergeServiceRegistries current next)

projectServiceVariantNames :: ProjectSpec cfg tcfg -> [String]
projectServiceVariantNames = serviceVariantNames . psServices

projectArtifactNames :: ProjectSpec cfg tcfg -> [T.Text]
projectArtifactNames = map artifactName . psArtifacts

{- | Project one scope-indexed config through the finalized plan builder.

Production and each generative Harness run instantiate the same builder at
different config scopes. Observation cannot bypass validation: the result is
still an opaque 'StepPlan'.
-}
projectStepPlan ::
    ProjectSpec cfg tcfg ->
    CanonicalProjectRoot scope rootId ->
    cfg scope ->
    Either StepPlanError StepPlan
projectStepPlan = psStepPlan

{- | The route the @check-code@ command takes for a finalized spec: the admitted common selection and the project's additive extension.

The command interprets it after admission, at the project root it admitted.
-}
psCheckCode :: ProjectSpec cfg tcfg -> CheckRoute
psCheckCode spec = ProjectChecks (psCommonQuality spec) (psCheckExtension spec)

{- | The one verdict for a finalized spec at a declared project root: the
mandatory common check first, then the project's extension only if that passed.
-}
projectCheckVerdict :: ProjectSpec cfg tcfg -> FilePath -> IO CheckVerdict
projectCheckVerdict spec = checkVerdictAt (psCommonQuality spec) (psCheckExtension spec)

{- | Run both checks and return only if the verdict passed. Otherwise the
verdict is rendered on standard error and the process ends with its status, so a
caller cannot continue to a success of its own.
-}
runProjectChecks :: ProjectSpec cfg tcfg -> FilePath -> IO ()
runProjectChecks = runCheckRoute . psCheckCode

{- | Run the host-bootstrap CLI for @progName@, extending the core command tree
with a validated project spec.
-}
runHostBootstrapCLI ::
    forall cfg tcfg.
    (ProjectCfg cfg, TestCfg tcfg) =>
    String ->
    ProjectSpec cfg tcfg ->
    IO ()
runHostBootstrapCLI progName spec = do
    configureUtf8Output
    admitted <- withInstalledProjectIdentity (T.pack progName) runInstalled
    either (die . T.unpack . authorityErrorMessage) pure admitted
  where
    runInstalled :: forall projectId. InstalledProjectIdentity projectId -> IO ()
    runInstalled project =
        withProductionProjectCodec @cfg @projectId $ \baseCodec ->
            withFinalizedProjectSpec
                baseCodec
                (psServices spec)
                (psStepPlan spec)
                (psForwardChildPlan spec)
                (runFinalized project)
    runFinalized :: InstalledProjectIdentity projectId -> FinalizedProjectSpec (Production projectId) specDigest cfg -> IO ()
    runFinalized project finalizedSpec =
        runCLI
            project
            finalizedSpec
            (psTestCodec spec)
            progName
            (psArtifacts spec)
            (psTestSuite spec)
            (psCheckCode spec)
            (psAssemblyInputs spec)
            (psAssemble spec)
            initBuilder
            (psTestInit spec)
    initBuilder :: InitArgs -> IO (cfg (Production projectId))
    initBuilder args = do
        assembled <- runConfigAssembly (psAssemblyInputs spec) (psAssemble spec (ProductionAssembly args))
        either die pure assembled

{- | Run the bare core binary. Its one compiled @cluster-live@ case is a normal
harness variant: the exact Harness plan owns cluster creation and reverse, while
the case body creates and removes two named exposure-relay containers before
read-only Kubernetes observation, and the post-reverse assertion proves both
labelled-container absence and durable-root preservation.
-}
runBareHostBootstrapCLI :: String -> IO ()
runBareHostBootstrapCLI progName = do
    invocationRoot <- getCurrentDirectory
    configureUtf8Output
    admitted <- withInstalledProjectIdentity (T.pack progName) (runInstalled invocationRoot)
    either (die . T.unpack . authorityErrorMessage) pure admitted
  where
    runInstalled :: forall projectId. FilePath -> InstalledProjectIdentity projectId -> IO ()
    runInstalled invocationRoot project =
        withProductionProjectCodec @BareConfig @projectId $ \baseCodec ->
            withFinalizedProjectSpec
                baseCodec
                emptyServiceRegistry
                (bareStepPlan progName)
                refuseForwardChildPlan
                (runFinalized invocationRoot project)
    runFinalized :: FilePath -> InstalledProjectIdentity projectId -> FinalizedProjectSpec (Production projectId) specDigest BareConfig -> IO ()
    runFinalized invocationRoot project finalizedSpec =
        runCLI
            project
            finalizedSpec
            bareTestCodec
            progName
            []
            (bareClusterLiveSuite progName)
            (putStrLn "check-code: bare core binary has no project checks")
            []
            (bareAssemble progName invocationRoot)
            (either die pure . bareInit progName invocationRoot)
            bareTestInit

-- | Exact private entry used only by the thin builder after stable installation.
installedIdentityEntryArguments :: [String]
installedIdentityEntryArguments = ["--hostbootstrap-install-identity"]

installIdentityForInvokedExecutable :: IO ()
installIdentityForInvokedExecutable = do
    executable <- getExecutablePath
    provisionInstalledIdentity executable >>= either die pure

runCLI ::
    forall projectId cfg tcfg specDigest route.
    (ProjectCfg cfg, TestCfg tcfg, ToCheckRoute route) =>
    InstalledProjectIdentity projectId ->
    FinalizedProjectSpec (Production projectId) specDigest cfg ->
    CodecWitness tcfg ->
    String ->
    [ConfigArtifact] ->
    TestSuite ->
    route ->
    [ConfigInput] ->
    ( forall scope.
      AssemblyRequest projectId tcfg (TestVariant tcfg) scope ->
      ConfigAssembly scope (cfg scope)
    ) ->
    (InitArgs -> IO (cfg (Production projectId))) ->
    (InitArgs -> tcfg) ->
    IO ()
runCLI project finalizedSpec testCodec progName projectArtifacts testSuite checkCode assemblyInputs assemble initBuilder testInit = do
    argv <- getArgs
    if argv == installedIdentityEntryArguments
        then installIdentityForInvokedExecutable
        else case runExposureRelayEntry argv <|> runRegistryDockerEntry argv of
            Just relay -> relay
            Nothing ->
                if take 1 argv == workingDirectoryEntryArguments
                    then runWorkingDirectoryEntry (drop 1 argv)
                    else
                        if argv == shippedCommandEntryArguments
                            then runShippedCommandEntry
                            else
                                if argv == lifecycleChildArguments
                                    then withForwardedRegistryAuth (runForwardLifecycleChild Nothing project finalizedSpec)
                                    else
                                        if argv == lifecycleChildArguments <> [registryHandoffArgument]
                                            then withRegistryHandoffAuth $ \credential ->
                                                runForwardLifecycleChild (Just credential) project finalizedSpec
                                            else case classifyFrameChild argv of
                                                Just entry -> runFrameChildEntry (frameInterpreter (interpretProjectFrameTransaction finalizedSpec)) entry
                                                Nothing -> runCommandLine progName allCommands
  where
    allCommands =
        coreCommands
            project
            finalizedSpec
            testCodec
            progName
            projectArtifacts
            testSuite
            (toCheckRoute checkCode)
            assemblyInputs
            assemble
            initBuilder
            testInit

{- | Dispatch one frame transaction through the production owner interpreters.

Child entries share this route. Cluster exposure recognizes its own request
first; the ownership interpreter answers the remaining bytes.
-}

{- | The project binary's frame interpreter. The shipped recovery observation runs
this project's own read-only observers; every other act is the closed core set.
-}
interpretProjectFrameTransaction ::
    (ProjectCfg cfg) => FinalizedProjectSpec scope specDigest cfg -> ByteString -> IO (Either Text ByteString)
interpretProjectFrameTransaction finalized raw =
    interpretShippedRecoveryObservation finalized raw >>= maybe (interpretFrameTransaction raw) pure

interpretFrameTransaction :: ByteString -> IO (Either Text ByteString)
interpretFrameTransaction raw = do
    clusterExposure <- interpretShippedClusterExposure raw
    case clusterExposure of
        Just outcome -> pure outcome
        Nothing -> do
            clusterObject <- interpretShippedClusterObject raw
            maybe (interpretShippedOwnership raw) pure clusterObject

duplicates :: (Ord a) => [a] -> [a]
duplicates names = [name | name : _ : _ <- group (sort names)]
