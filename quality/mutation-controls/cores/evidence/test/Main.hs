{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import HostBootstrap.Harness.Evidence
import HostBootstrap.Harness.Mutation (CleanupObservation (..), StepEnd (..), Summary (..))
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | One designated case for each standing mutant of the admission decision. The executor stages the
production modules beside this oracle and runs exactly one case per edited line.
-}
main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [ testGroup
                "EvidenceOracle"
                [ testCase "an omitted planned case refuses admission" $ do
                    (expected, one, two) <- reviewed
                    let view = complete expected one two
                    refusals (admitAttempt expected identity view{viewFinished = take 1 (viewFinished view)})
                        @?= [OmittedCases [two]]
                , testCase "a printed success with a failing exit is a failed case" $
                    resultOf (Ran (Exited 1) (AllPassed 1)) @?= ResultFailed
                , testCase "evidence recorded for another lane is refused" $ do
                    (expected, one, two) <- reviewed
                    refusals (admitAttempt expected identity{idLane = TastyLane "other"} (complete expected one two))
                        @?= [IdentityMismatch FieldLane]
                ]
            ]

refusals :: Either (NonEmpty AdmissionRefusal) AdmittedAttempt -> [AdmissionRefusal]
refusals = either NonEmpty.toList (const [])

key :: Text -> IO CaseKey
key = either (assertFailure . show) pure . mkCaseKey

-- | The reviewed inventory of two cases, the second of which needs the first.
reviewed :: IO (Expected, CaseKey, CaseKey)
reviewed = do
    one <- key "hostbootstrap-core.Suite.one"
    two <- key "hostbootstrap-core.Suite.two"
    expected <- either (assertFailure . show) pure (mkExpected [(one, []), (two, [one])])
    pure (expected, one, two)

-- | What was measured when the journal was written and when it is read.
identity :: Identity
identity = Identity (TastyLane "core") (Host "os" "arch" "store") "build" "source" "oracle" [("ghc", "ghc-digest")]

-- | A journal of one attempt that planned and ran both cases and closed with its workspace released.
complete :: Expected -> CaseKey -> CaseKey -> AttemptView
complete expected one two =
    AttemptView
        { viewKey = AttemptKey "s1" "a1"
        , viewOpened = Just (identity, expected, Selected (one :| [two]))
        , viewCollected = Just [one, two]
        , viewClaimed = [(one, 1), (two, 1)]
        , viewFinished = [(one, passed), (two, passed)]
        , viewDeclined = []
        , viewWholeRan = Nothing
        , viewClosed = Just (Released, "build")
        }
  where
    passed = Ran (Exited 0) (AllPassed 1)
