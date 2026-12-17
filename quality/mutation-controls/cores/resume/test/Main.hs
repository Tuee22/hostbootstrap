{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import HostBootstrap.Harness.Evidence
import HostBootstrap.Harness.Mutation (CleanupObservation (..), StepEnd (..), Summary (..))
import HostBootstrap.Harness.Resume
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | One designated case for each standing mutant of the selection. The executor stages the
production modules beside this oracle and runs exactly one case per edited line.
-}
main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [ testGroup
                "ResumeOracle"
                [ testCase "a repair selects only the cases observed to fail" $ do
                    (expected, [one, two, three, _, _]) <- reviewed
                    let view = sweepOf identity expected [(attemptOf identity expected "a1" ((one, Passes) :| [(two, Passes), (three, Fails)]), Dead)]
                    selectNext view @?= RepairFailed (three :| [])
                , testCase "no confirmation is chosen while a case is outstanding" $ do
                    (expected, [one, two, three, four, five]) <- reviewed
                    let view = sweepOf identity expected [(attemptOf identity expected "a1" ((one, Passes) :| [(two, Passes), (three, Passes), (four, Passes)]), Dead)]
                    selectNext view @?= ResumeUnrun (five :| [])
                , testCase "receipts of another lane are set aside and never combined" $ do
                    (expected, [one, two, three, four, five]) <- reviewed
                    let abroad = identity{idLane = TastyLane "other"}
                        view = sweepOf identity expected [(attemptOf abroad expected "a1" ((one, Passes) :| [(two, Passes), (three, Passes), (four, Passes), (five, Passes)]), Dead)]
                    selectNext view @?= ResumeUnrun (one :| [two, three, four, five])
                ]
            ]

-- | The five reviewed cases, none of which needs another.
reviewed :: IO (Expected, [CaseKey])
reviewed = do
    names <- traverse key ["one", "two", "three", "four", "five"]
    expected <- either (assertFailure . show) pure (mkExpected [(name, []) | name <- names])
    pure (expected, names)
  where
    key :: Text -> IO CaseKey
    key name = either (assertFailure . show) pure (mkCaseKey ("hostbootstrap-core.Suite." <> name))

-- | What was measured when the journals were written and when they are read.
identity :: Identity
identity = Identity (TastyLane "core") (Host "os" "arch" "store") "build" "source" "oracle" [("ghc", "ghc-digest")]

-- | What one attempt did with a case it claimed.
data Did = Passes | Fails

-- | The journal of a closed attempt that planned these cases, claimed each at generation 1 and ran it.
attemptOf :: Identity -> Expected -> Text -> NonEmpty (CaseKey, Did) -> AttemptView
attemptOf recorded expected name steps =
    AttemptView
        { viewKey = AttemptKey "s1" name
        , viewOpened = Just (recorded, expected, Selected (NonEmpty.map fst steps))
        , viewCollected = Just (expectedCases expected)
        , viewClaimed = [(planned, 1) | (planned, _) <- listed]
        , viewFinished = [(planned, ran did) | (planned, did) <- listed]
        , viewDeclined = []
        , viewWholeRan = Nothing
        , viewClosed = Just (Released, "build")
        }
  where
    listed = NonEmpty.toList steps
    ran Passes = Ran (Exited 0) (AllPassed 1)
    ran Fails = Ran (Exited 1) (SomeFailed 1 1)

-- | The sweep of these attempts, each with the liveness of its owner, read under the identity measured now.
sweepOf :: Identity -> Expected -> [(AttemptView, Liveness)] -> SweepView
sweepOf fresh expected attempts = foldSweep fresh expected [(viewKey view, liveness, Right view) | (view, liveness) <- attempts]
