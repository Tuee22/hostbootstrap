-- | The step algebra's refusal of repeated node identities, shared with its isolated mutation proof.
module ProjectNodeIdentitySpec (duplicateIdentitiesRefused) where

import qualified Data.List.NonEmpty as NonEmpty
import HostBootstrap.Step (
    ReversePolicy (ProjectManagedReverse),
    StepFrame (StepFrame),
    StepIdentity (ProjectStepIdentity),
    StepObservation (StepChanged),
    StepPlanError (DuplicateStepIdentities),
    mkStepPlan,
    projectStep,
    projectStepId,
    stepIdentity,
    stepPlanSteps,
 )
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | Two nodes that carry one project identity never enter a validated plan.

The refusal is read twice. The nodes a validated plan would hand an interpreter are listed
first, independently of the plan's own verdict: a refused plan hands over none, whereas a
plan that admitted the pair presents the repeated identity once per node whatever else it
reports. The verdict, which must name the repeated identity once, is checked second.
-}
duplicateIdentitiesRefused :: TestTree
duplicateIdentitiesRefused =
    testCase "duplicate typed identities are rejected" $ do
        duplicateId <- either assertFailure pure (projectStepId "duplicate")
        let node label =
                projectStep
                    duplicateId
                    ProjectManagedReverse
                    label
                    (StepFrame "host-orchestrator-0" "metal")
                    (const (pure StepChanged))
            outcome = mkStepPlan [node "first", node "second"]
        either (const []) (map stepIdentity . NonEmpty.toList . stepPlanSteps) outcome @?= []
        case outcome of
            Left (DuplicateStepIdentities identities) ->
                identities @?= [ProjectStepIdentity duplicateId]
            other -> assertFailure ("expected duplicate identity rejection, got " ++ either show (const "validated") other)
