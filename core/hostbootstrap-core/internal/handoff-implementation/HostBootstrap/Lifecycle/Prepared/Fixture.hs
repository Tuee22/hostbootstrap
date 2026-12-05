{- | Publish gates for store-backed fixtures with caller-selected coordinates.
The fixture uses a protected write to obtain the journal version. Production
gate creation belongs to the checked journal and the routed frame executor.
-}
module HostBootstrap.Lifecycle.Prepared.Fixture (recordDurableUnknown, recordDurableEffectUnknown) where

import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)
import HostBootstrap.Lifecycle.Prepared (encodeFields)
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateAttempt (GateAttempt),
    GateCallDigest (GateCallDigest),
    GateFence (GateFence),
    GateJournalVersion (GateJournalVersion),
    GateOperationKey (GateOperationKey),
    GatePlanDigest (GatePlanDigest),
    GateSession (GateSession),
    GateUnknownPhase (GateUnknownPhase),
    PreparedGate,
    bindPreparedGateEffect,
    managedPhaseCoordinates,
    mintPreparedGate,
 )
import HostBootstrap.Protected (
    Expectation,
    ProtectedError,
    ProtectedSession,
    RecordKey,
    compareAndSwapProtectedRecord,
    recordVersionWord,
 )

{- | Publish caller-supplied phase, session, fence and attempt fields, then mint
a gate with the journal version returned by that protected compare-and-swap.

Callers provide the operation record key and all coordinates apart from the
journal version. The write runs inside an exclusive protected entry.
-}
recordDurableUnknown ::
    ProtectedSession session ->
    -- | the operation's record
    RecordKey ->
    -- | the version this write must land against
    Expectation ->
    -- | the unknown phase to publish before the backend call
    Text ->
    -- | the plan digest this operation belongs to
    Text ->
    -- | the operation key
    Text ->
    -- | the recording operation session
    Text ->
    -- | the authoritative fence epoch
    Word64 ->
    -- | this attempt
    Word64 ->
    IO (Either ProtectedError PreparedGate)
recordDurableUnknown session key expectation phase =
    recordFixtureUnknown session key expectation phase [] id

-- | Publish a fixture effect with its call digest and any managed phase coordinates.
recordDurableEffectUnknown ::
    ProtectedSession session ->
    RecordKey ->
    Expectation ->
    Text ->
    Text ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either ProtectedError PreparedGate)
recordDurableEffectUnknown session key expectation phase digest =
    recordFixtureUnknown session key expectation storedPhase effectFields (bindPreparedGateEffect coordinate (GateCallDigest digest))
  where
    coordinate = GateUnknownPhase phase
    (storedPhase, effectFields) = case managedPhaseCoordinates coordinate of
        Right (Just (source, target)) -> (Text.pack "PhaseEffectOutcomeUnknown", [digest, source, target])
        _ -> (phase, [digest])

recordFixtureUnknown ::
    ProtectedSession session ->
    RecordKey ->
    Expectation ->
    Text ->
    [Text] ->
    (PreparedGate -> PreparedGate) ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either ProtectedError PreparedGate)
recordFixtureUnknown session key expectation phase effectFields bind plan operation sessionId fence attempt = do
    written <-
        compareAndSwapProtectedRecord
            session
            key
            expectation
            ( encodeFields
                ( [ phase
                  , sessionId
                  , Text.pack (show fence)
                  , Text.pack (show attempt)
                  ]
                    ++ effectFields
                )
            )
    pure $ case written of
        Left failure -> Left failure
        Right journalVersion ->
            Right
                ( bind $
                    mintPreparedGate
                        (GatePlanDigest plan)
                        (GateOperationKey operation)
                        (GateSession sessionId)
                        (GateFence fence)
                        (GateAttempt attempt)
                        (GateJournalVersion (recordVersionWord journalVersion))
                )
