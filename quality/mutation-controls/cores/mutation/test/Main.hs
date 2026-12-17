{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import HostBootstrap.Harness.Mutation
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (testCase, (@?=))

{- | One designated case for each standing mutant of the classifier. The executor stages the
production module beside this oracle and runs exactly one case per edited line.
-}
main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [ testGroup
                "MutationOracle"
                [ testCase "a failing run without the intended fragments is a wrong assertion" $
                    classify (VariantRan killing{observedOutput = "expected: 1\n\n1 out of 1 tests failed (0.00s)\n"}) Released
                        @?= WrongAssertion
                , testCase "a variant executable identical to the baseline is not a kill" $
                    classify (VariantRan killing{observedArtifact = Artifact "same" "same" "same"}) Released
                        @?= InfrastructureError VariantNotRebuilt
                , testCase "an unreleased workspace dominates a kill" $
                    classify (VariantRan killing) StillPresent
                        @?= CleanupFailed StillPresent
                ]
            ]

classify :: Exercise -> CleanupObservation -> MutationOutcome
classify = classifyMutation [] oracleSpec

oracleSpec :: MutationSpec
oracleSpec =
    MutationSpec
        { mutationId = "oracle"
        , mutationOwner = "the classifier"
        , mutationSource = "Subject.hs"
        , mutationOriginal = "before"
        , mutationReplacement = "after"
        , mutationTarget = "test:suite"
        , mutationCase = "hostbootstrap-core.Suite.case"
        , mutationRefusal = "expected: 1"
        , mutationObserved = "but got: 2"
        }

-- | A rebuilt executable, a held checkout and one failing case that carries both fragments.
killing :: Observed
killing =
    Observed
        { observedArtifact = Artifact "baseline" "variant" "variant"
        , observedCheckoutHeld = True
        , observedEnd = Exited 1
        , observedOutput = "expected: 1\n but got: 2\n\n1 out of 1 tests failed (0.00s)\n"
        }
