{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

-- | The reverse traversal's child-first order, shared with its isolated mutation proof.
module ReverseTraversalOrderSpec (
    WithPlan,
    parentCleanupWaitsForChild,
) where

import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Authority (ProjectVerb (ProjectDestroy))
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Lift.Context (localContext)
import HostBootstrap.ProjectPlan (ProjectPlan)
import HostBootstrap.ProjectPlan.Frame (CurrentFrame)
import HostBootstrap.Step (
    ActivationFrame (ActivationFrame),
    ChartArtifactDigest (ChartArtifactDigest),
    ChartNamespace (ChartNamespace),
    ChartRelease (ChartRelease),
    ChartValuesDigest (ChartValuesDigest),
    ImageIdentity (ImageIdentity),
    ProjectStepId,
    ReversePolicy (PreserveOnReverse),
    ServiceRole (ServiceRole),
    Step,
    StepAction,
    StepFrame (StepFrame),
    StepObservation (StepChanged),
    StepPlan,
    WorkloadDigest (WorkloadDigest),
    WorkloadKey (WorkloadKey),
    buildPbStep,
    contextInitStep,
    copySourceStep,
    declaresChartWorkloadResource,
    deployChartStep,
    deployKindStep,
    deployVMStep,
    descendsVia,
    mkChartWorkloadDeclaration,
    mkStepPlan,
    projectStep,
    projectStepId,
 )
import HostBootstrap.Teardown (
    CompletedTeardownForest,
    DescentWork,
    TeardownAction (DeleteFrame, ReleaseResource),
    TeardownAuthorizationPoint,
    TeardownForest,
    TeardownOutcome (TeardownFailed, TeardownForeignRetained, TeardownRefused, TeardownReleased),
    TeardownPlan,
    attemptLocalWork,
    attemptPreDescentStep,
    descentWorkChildFrame,
    descentWorkParentFrame,
    eliminateTeardownProgress,
    eliminateTeardownWork,
    failDescentWork,
    localWorkAction,
    localWorkKey,
    nextTeardownWork,
    openTeardownForest,
    preDescentStepFrame,
    preDescentStepKey,
    settleDescentWork,
    teardownErrorMessage,
    teardownPlan,
    verifySubtreeSettled,
    withDescentWorkSubtree,
    withTeardownAuthorization,
 )
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | Admits the exact plan a step plan projects to, with the frame it opens from.

The core suite supplies its protected-store-backed admission; the isolated fixture
supplies the narrowest admission the production plan kernel allows. The case only
reads the reverse projection of what it is handed, so either admits the same plan.
-}
type WithPlan cfg =
    forall result.
    StepPlan ->
    ( forall projectId specDigest planId configId frame.
      ProjectPlan (Production projectId) specDigest planId configId cfg ->
      CurrentFrame (Production projectId) planId frame ->
      IO result
    ) ->
    IO result

{- | A provider's cleanup waits for the subtree it owns, and so does every sibling cleanup
beside it.

The destroy forest of the worked demo shape owns a VM provider whose frame also holds
the source share and the project build, above the VM's context and the container's
cluster and chart. Every offer is released in the order the forest makes it, and the
order is read from the offers themselves: each one is decoded to its public key, frame
or edge and action as it is released, then the whole sequence is compared with a literal
child-first list written here. The comparison never consults the forest's own outstanding
or settlement reports, so a forest that offered the provider's deletion, the share or
the build before the child subtree settled cannot satisfy it.
-}
parentCleanupWaitsForChild :: WithPlan cfg -> TestTree
parentCleanupWaitsForChild withPlan =
    testCase "worked demo destroy waits for its child before all parent cleanup" $
        withPlan workedDemoReversePlan $ \plan current -> do
            forest <- openOrFail (teardownPlan plan current ProjectDestroy)
            firstWork forest @?= Just (OfferedPreDescent "core:deploy-vm" "host-orchestrator-0")
            drainOrder forest
                @?= [ OfferedPreDescent "core:deploy-vm" "host-orchestrator-0"
                    , OfferedDescent "host-orchestrator-0" "vm-orchestrator-1"
                    , OfferedLocal "core:copy-source" ReleaseResource
                    , OfferedLocal "core:build-pb" ReleaseResource
                    , OfferedLocal "core:deploy-vm" DeleteFrame
                    ]

-- ---------------------------------------------------------------------------
-- Driving the forest

data OfferedWork
    = OfferedPreDescent Text Text
    | OfferedLocal Text TeardownAction
    | OfferedDescent Text Text
    deriving (Eq, Show)

offeredWork :: TeardownAuthorizationPoint scope planId frame verb -> OfferedWork
offeredWork point =
    withTeardownAuthorization
        point
        (\pre -> OfferedPreDescent (preDescentStepKey pre) (preDescentStepFrame pre))
        ( \_ work ->
            eliminateTeardownWork
                work
                (\local -> OfferedLocal (localWorkKey local) (localWorkAction local))
                ( \descent ->
                    OfferedDescent
                        (descentWorkParentFrame descent)
                        (descentWorkChildFrame descent)
                )
        )

advancePoint ::
    TeardownAuthorizationPoint scope planId frame verb ->
    TeardownOutcome ->
    TeardownForest scope planId frame verb
advancePoint point outcome =
    withTeardownAuthorization
        point
        (`attemptPreDescentStep` outcome)
        ( \_ work ->
            eliminateTeardownWork
                work
                (`attemptLocalWork` outcome)
                (\descent -> advanceDescent descent outcome)
        )

advanceDescent ::
    DescentWork scope planId frame childFrame verb ->
    TeardownOutcome ->
    TeardownForest scope planId frame verb
advanceDescent descent outcome = case outcome of
    TeardownReleased ->
        withDescentWorkSubtree descent $ \childProjection ->
            case openTeardownForest childProjection of
                Left failure -> failDescentWork descent (Text.pack (teardownErrorMessage failure))
                Right childForest ->
                    case completedAfterReleased childForest of
                        Left detail -> failDescentWork descent detail
                        Right childCompleted ->
                            case verifySubtreeSettled childProjection childCompleted of
                                Left failure ->
                                    failDescentWork descent (Text.pack (teardownErrorMessage failure))
                                Right childSettled ->
                                    either
                                        (failDescentWork descent . Text.pack . teardownErrorMessage)
                                        id
                                        (settleDescentWork descent childSettled)
    TeardownFailed detail -> failDescentWork descent (Text.pack detail)
    TeardownForeignRetained detail ->
        failDescentWork descent ("raw foreign descent cannot settle a subtree: " <> Text.pack detail)
    TeardownRefused detail ->
        failDescentWork descent ("raw refused descent cannot settle a subtree: " <> Text.pack detail)

completedAfterReleased ::
    TeardownForest scope planId frame verb ->
    Either Text (CompletedTeardownForest scope planId frame verb)
completedAfterReleased = go (0 :: Int)
  where
    go depth forest
        | depth > 64 = Left "released subtree traversal exceeded its finite bound"
        | otherwise =
            eliminateTeardownProgress
                (nextTeardownWork forest)
                Right
                (\point -> go (depth + 1) (advancePoint point TeardownReleased))

firstWork :: TeardownForest scope planId frame verb -> Maybe OfferedWork
firstWork forest =
    eliminateTeardownProgress
        (nextTeardownWork forest)
        (const Nothing)
        (Just . offeredWork)

-- | Release every offered step, recording the order they were offered in.
drainOrder :: TeardownForest scope planId frame verb -> [OfferedWork]
drainOrder = go (0 :: Int)
  where
    go depth forest
        | depth > 32 = []
        | otherwise =
            eliminateTeardownProgress
                (nextTeardownWork forest)
                (const [])
                ( \point ->
                    offeredWork point
                        : go (depth + 1) (advancePoint point TeardownReleased)
                )

openOrFail ::
    TeardownPlan scope planId frame verb ->
    IO (TeardownForest scope planId frame verb)
openOrFail projection =
    either (assertFailure . teardownErrorMessage) pure (openTeardownForest projection)

-- ---------------------------------------------------------------------------
-- The plan

-- The worked demo has multiple host-local bootstrap nodes before the provider
-- and declares its two frame boundaries on later nodes. Its reverse forest is
-- the regression shape for preserving the flat projection's child-first order.
workedDemoReversePlan :: StepPlan
workedDemoReversePlan =
    mkPlan
        [ projectStep (demoStep "ensure-vm-provider") PreserveOnReverse "ensure" metalFrame noop
        , deployVMStep "launch" metalFrame noop
        , buildPbStep "build" metalFrame noop
        , descendsVia localContext (copySourceStep "share" metalFrame noop)
        , descendsVia localContext (contextInitStep "context" vmFrame noop)
        , deployKindStep "cluster" containerFrame noop
        , declaredChart "chart" containerFrame noop
        ]

-- | A chart step carrying the workload declaration admission requires.
declaredChart :: String -> StepFrame -> StepAction -> Step
declaredChart label frame action =
    declaresChartWorkloadResource
        ( either
            (error . Text.unpack)
            id
            ( mkChartWorkloadDeclaration
                (ChartArtifactDigest "sha256:chart")
                (ChartRelease "demo")
                (ChartNamespace "demo-system")
                (ChartValuesDigest "sha256:values")
                (ImageIdentity "registry.example/demo@sha256:image")
                (WorkloadKey "workload/demo")
                (WorkloadDigest "sha256:workload")
                (ActivationFrame "service")
                (ServiceRole "api")
                ["namespace:demo-system", "deployment:demo"]
            )
        )
        (deployChartStep label frame action)

mkPlan :: [Step] -> StepPlan
mkPlan = either (error . show) id . mkStepPlan

demoStep :: String -> ProjectStepId
demoStep = either (error . show) id . projectStepId

noop :: p -> IO StepObservation
noop _ = pure StepChanged

metalFrame :: StepFrame
metalFrame = StepFrame "host-orchestrator-0" "Host"

vmFrame :: StepFrame
vmFrame = StepFrame "vm-orchestrator-1" "VM"

containerFrame :: StepFrame
containerFrame = StepFrame "vm-project-container-2" "Container"
