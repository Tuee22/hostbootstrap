-- | The prepared-operation journal graph's commit law, shared with its isolated mutation proof.
module JournalCommitGraphSpec (observedSuccessCommitsOnly) where

import HostBootstrap.Reconcile (PersistedJournalPhase (..), legalJournalTransition)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase, (@?=))

{- | A prepared operation commits only after it observed success.

Every observation that shows the resource absent, foreign, unexpected or still in
its original state is a changed observation relative to what the operation
required, and none of them may be admitted into a commit phase. The first
assertion states that for the whole graph; its expected value is the literal
empty list, so it does not read a legal edge back through the graph it checks.
The spot checks below it keep the original per-family assertions unchanged.
-}
observedSuccessCommitsOnly :: TestTree
observedSuccessCommitsOnly =
    testCase "journal graphs admit only observed success into commit" $ do
        [ (observation, commit)
          | observation <- unsuccessfulObservations
          , commit <- commitPhases
          , legalJournalTransition observation commit
          ]
            @?= []
        legalJournalTransition ObservedManaged Committed @?= True
        legalJournalTransition ReservationAbsent Committed @?= False
        legalJournalTransition AdoptionObservedManaged AdoptionCommitted @?= True
        legalJournalTransition AdoptionObservedForeign AdoptionCommitted @?= False
        legalJournalTransition RepairObservedTarget RepairCommitted @?= True
        legalJournalTransition RepairObservedOriginal RepairCommitted @?= False
        legalJournalTransition PhaseObservedTo PhaseCommitted @?= True
        legalJournalTransition PhaseObservedFrom PhaseCommitted @?= False

-- | Every journal phase recording an observation other than the required success.
unsuccessfulObservations :: [PersistedJournalPhase]
unsuccessfulObservations =
    [ ReservationAbsent
    , EffectAbsent
    , ObservedForeign
    , TeardownObservedForeign
    , AdoptionObservedAbsent
    , AdoptionObservedForeign
    , AdoptionRefused
    , AdoptionTeardownObservedForeign
    , RepairObservedOriginal
    , RepairObservedAbsent
    , RepairObservedUnexpected
    , RepairObservedForeign
    , PhaseObservedFrom
    , PhaseObservedAbsent
    , PhaseObservedUnexpected
    , PhaseObservedForeign
    ]

-- | The four commit phases, one per operation family.
commitPhases :: [PersistedJournalPhase]
commitPhases = [Committed, AdoptionCommitted, RepairCommitted, PhaseCommitted]
