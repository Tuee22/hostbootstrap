{-# LANGUAGE OverloadedStrings #-}

{- | The recoverable redo coordinator for Session-owned lifecycle transitions.

The protected store publishes one file atomically, not a set of files. This
module turns a closed lifecycle transition into one logical transaction:

1. publish an @Applying@ descriptor containing exact target expectations and
   desired values;
2. redo each target deterministically, stamping it with the transaction id;
3. publish @Idle@ at the successor coordinator version.

Every authority-producing Session API recovers @Applying@ before it reads
state. A process death can therefore expose a partial physical materialization,
but never a partial logical transition to a cooperating lifecycle caller.

The target builders and runner are package-internal. 'TxnKind' is closed and
records the reserved Mode terminal-close extension points; recovery never
executes an untyped caller-supplied write list.

Nothing here knows that a test exists. What a process death leaves behind is a
/value/ — an @Applying@ coordinator record naming a descriptor, plus however
many of that descriptor's targets were already stamped — so a fixture reaches
any interruption point by writing that value through the store's own
compare-and-swap and then re-entering the ordinary entry point. The coordinator
needs no crash point for that, and would be weaker evidence if it had one: a
branch that exists for a test is a path production never takes, so a gate that
drives it agrees with a shape nothing else produces.
-}
module HostBootstrap.Lifecycle.Transaction (
    TransactionPermit,
    transactionPermitVersion,
    TransactionRecord (..),
    readTransactionRecord,
    TxnKind (..),
    TransactionTarget,
    projectTransactionTarget,
    sessionTransactionTarget,
    operationTransactionTarget,
    productionIntentTransactionTarget,
    productionLeaseTransactionTarget,
    productionMigrationRevisionTransactionTarget,
    productionModeTransactionTarget,
    harnessInvocationClosingTarget,
    recoverProductionTransactions,
    ensureTransactionCoordinator,
    runLifecycleTransaction,
    CoordinatorState (..),
    TransactionDescriptor (..),
    coordinatorKey,
    encodeCoordinator,
    decodeCoordinator,
    stampTarget,
    TransactionError (..),
    transactionErrorMessage,
) where

import qualified Crypto.Hash as Hash
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.Char (isHexDigit)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64, Word8)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    RecordKey,
    RecordVersion,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    mkRecordName,
    readProtectedRecord,
    recordKeyText,
    recordNameIdentity,
    recordTupleSeparator,
    recordVersionWord,
 )
import Numeric (readHex, showHex)

-- Coordinator permits -------------------------------------------------------------

-- | The exact committed Idle coordinator version authorizing the next transition.
newtype TransactionPermit = TransactionPermit RecordVersion
    deriving (Eq)

instance Show TransactionPermit where
    show (TransactionPermit version) =
        "TransactionPermit " <> show (recordVersionWord version)

transactionPermitVersion :: TransactionPermit -> Word64
transactionPermitVersion (TransactionPermit version) = recordVersionWord version

-- Stamped target records -----------------------------------------------------------

data TransactionRecord = TransactionRecord
    { transactionRecordVersion :: RecordVersion
    , transactionRecordStamp :: Maybe Word64
    , transactionRecordPayload :: ByteString
    }
    deriving (Eq, Show)

targetMagic :: ByteString
targetMagic = "hbtx-target-v1"

stampTarget :: Word64 -> ByteString -> ByteString
stampTarget sequenceNumber payload =
    ByteString.concat
        [ targetMagic
        , "\t"
        , ByteStringChar8.pack (show sequenceNumber)
        , "\n"
        , payload
        ]

decodeStampedTarget :: ByteString -> Either TransactionError (Maybe Word64, ByteString)
decodeStampedTarget raw =
    case ByteStringChar8.break (== '\n') raw of
        (header, rest)
            | header == targetMagic ->
                Left (TransactionMalformed "a stamped target has no transaction id")
            | (targetMagic <> "\t") `ByteString.isPrefixOf` header ->
                case TextEncoding.decodeUtf8' (ByteString.drop (ByteString.length targetMagic + 1) header) of
                    Left _ -> invalidId
                    Right number -> case readWord number of
                        Just value
                            | value > 0 ->
                                let payload = ByteString.drop 1 rest
                                 in if stampTarget value payload == raw
                                        then Right (Just value, payload)
                                        else Left (TransactionMalformed "a stamped target is not canonical")
                        _ -> invalidId
            | otherwise -> Right (Nothing, raw)
  where
    invalidId = Left (TransactionMalformed "a stamped target has an invalid transaction id")

readTransactionRecord ::
    ProtectedSession session ->
    RecordKey ->
    IO (Either TransactionError (Maybe TransactionRecord))
readTransactionRecord session key = do
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (TransactionStoreFailure failure)
        Right Nothing -> Right Nothing
        Right (Just record) -> do
            (stamp, payload) <- decodeStampedTarget (protectedRecordBytes record)
            Right
                ( Just
                    TransactionRecord
                        { transactionRecordVersion = protectedRecordVersion record
                        , transactionRecordStamp = stamp
                        , transactionRecordPayload = payload
                        }
                )

-- Closed transaction vocabulary ---------------------------------------------------

data TxnKind
    = TxnOpenProject
    | TxnOpenSession
    | TxnRegisterIntent
    | TxnPrepareOperation
    | TxnAcknowledgeOutcome
    | {- | Abandoned-run recovery rebinding one existing stable session record
      to the fresh broker generation. It is deliberately its own kind rather
      than a second use of 'TxnCloseSession': a rebind leaves the session
      __Open__, so a journal reader can tell a recovered-and-still-open
      session from a closed one, and only the recovery interpreter emits it.
      -}
      TxnRebindSession
    | TxnCloseSession
    | TxnBeginProjectClose
    | TxnBeginHarnessClose
    | TxnRecordProjectClosed
    | -- Reserved for the Mode integration tranche.
      TxnCloseProductionInvocation
    | -- Reserved for the Mode integration tranche.
      TxnFinalizeHarnessClose
    | -- Reserved for the Mode integration tranche.
      TxnFinalizeProductionProject
    | TxnFinalizeProductionPreEffect
    | TxnCommitProductionMigration
    | TxnReopenProductionProject
    | TxnReopenHarnessProject
    deriving (Eq, Show)

data TargetRole
    = ProjectTarget
    | SessionTarget
    | OperationTarget
    | ProductionIntentTarget
    | ProductionLeaseTarget
    | ProductionMigrationRevisionTarget
    | ProductionModeTarget
    | HarnessInvocationClosingTarget
    deriving (Eq, Show)

data TargetExpectation
    = TargetAbsent
    | TargetVersion Word64
    | TargetExact Word64 ByteString
    deriving (Eq, Show)

data TransactionTarget = TransactionTarget
    { targetRole :: TargetRole
    , targetKey :: RecordKey
    , targetExpectation :: TargetExpectation
    , targetDesiredPayload :: ByteString
    }
    deriving (Eq, Show)

projectTransactionTarget :: RecordKey -> Maybe TransactionRecord -> ByteString -> TransactionTarget
projectTransactionTarget = transactionTarget ProjectTarget

sessionTransactionTarget :: RecordKey -> Maybe TransactionRecord -> ByteString -> TransactionTarget
sessionTransactionTarget = transactionTarget SessionTarget

operationTransactionTarget :: RecordKey -> Maybe TransactionRecord -> ByteString -> TransactionTarget
operationTransactionTarget = transactionTarget OperationTarget

transactionTarget ::
    TargetRole ->
    RecordKey ->
    Maybe TransactionRecord ->
    ByteString ->
    TransactionTarget
transactionTarget role key observed payload =
    TransactionTarget
        { targetRole = role
        , targetKey = key
        , targetExpectation = maybe TargetAbsent (TargetVersion . recordVersionWord . transactionRecordVersion) observed
        , targetDesiredPayload = payload
        }

-- Production records retain their canonical Mode wire format. Redo compares both
-- the original version/bytes and the exact successor, including its version.
-- Mode deletion is last; a cooperating reader recovers the coordinator first.
productionIntentTransactionTarget :: RecordKey -> ProtectedRecord -> ByteString -> TransactionTarget
productionIntentTransactionTarget = productionTransactionTarget ProductionIntentTarget

productionLeaseTransactionTarget :: RecordKey -> ProtectedRecord -> ByteString -> TransactionTarget
productionLeaseTransactionTarget = productionTransactionTarget ProductionLeaseTarget

productionMigrationRevisionTransactionTarget :: RecordKey -> ProtectedRecord -> ByteString -> TransactionTarget
productionMigrationRevisionTransactionTarget = productionTransactionTarget ProductionMigrationRevisionTarget

productionModeTransactionTarget :: RecordKey -> ProtectedRecord -> TransactionTarget
productionModeTransactionTarget key record = productionTransactionTarget ProductionModeTarget key record ByteString.empty

productionTransactionTarget :: TargetRole -> RecordKey -> ProtectedRecord -> ByteString -> TransactionTarget
productionTransactionTarget role key record =
    TransactionTarget
        role
        key
        (TargetExact (recordVersionWord (protectedRecordVersion record)) (protectedRecordBytes record))

-- | Close the raw Harness invocation row together with its project journal.
harnessInvocationClosingTarget :: RecordKey -> Maybe ProtectedRecord -> Word64 -> TransactionTarget
harnessInvocationClosingTarget key current epoch =
    TransactionTarget
        HarnessInvocationClosingTarget
        key
        (maybe TargetAbsent (\record -> TargetExact (recordVersionWord (protectedRecordVersion record)) (protectedRecordBytes record)) current)
        (encodeLine ["closing", showWord epoch])

{- | Recover committed mode transitions before Mode reads or produces authority.
Other lifecycle transactions are recovered by their exact Session entry.
-}
recoverProductionTransactions :: ProtectedSession session -> IO (Either TransactionError ())
recoverProductionTransactions session = do
    listed <- listProtectedRecords session
    case listed of
        Left failure -> pure (Left (TransactionStoreFailure failure))
        Right keys -> go (filter (("transaction." `Text.isPrefixOf`) . recordKeyText) keys)
  where
    go [] = pure (Right ())
    go (key : rest) = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (TransactionStoreFailure failure))
            Right Nothing -> pure (Left (TransactionMalformed "a listed coordinator disappeared"))
            Right (Just record) -> case decodeCoordinator (protectedRecordBytes record) of
                Left failure -> pure (Left failure)
                Right (CoordinatorApplying descriptor)
                    | descriptorKind descriptor `elem` [TxnBeginHarnessClose, TxnFinalizeProductionProject, TxnFinalizeProductionPreEffect, TxnCommitProductionMigration] ->
                        case coordinatorKey (descriptorPlan descriptor) of
                            Right expected | key == expected -> do
                                recovered <- recoverApplying session key record descriptor
                                either (pure . Left) (const (go rest)) recovered
                            _ -> pure (Left (TransactionMalformed "a Mode descriptor names another coordinator"))
                Right _ -> go rest

-- Coordinator record --------------------------------------------------------------

data CoordinatorState
    = CoordinatorIdle Word64
    | CoordinatorApplying TransactionDescriptor
    deriving (Eq, Show)

data TransactionDescriptor = TransactionDescriptor
    { descriptorSequence :: Word64
    , descriptorPlan :: Text
    , descriptorKind :: TxnKind
    , descriptorTargets :: [TransactionTarget]
    }
    deriving (Eq, Show)

{- | The coordinator's record for one plan. The plan digest is namespaced
(@\<specDigest\>:\<planBytesDigest\>@), so it reaches the store's key alphabet
through the one injective encoding rather than a local sanitizer.
-}
coordinatorKey :: Text -> Either TransactionError RecordKey
coordinatorKey plan =
    either (Left . TransactionStoreFailure) Right $ do
        digest <- mkRecordName plan
        mkRecordKey ("transaction." <> digest)

ensureTransactionCoordinator ::
    ProtectedSession session ->
    Text ->
    IO (Either TransactionError TransactionPermit)
ensureTransactionCoordinator session plan =
    case coordinatorKey plan of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (TransactionStoreFailure failure))
                Right Nothing -> do
                    created <-
                        compareAndSwapProtectedRecord
                            session
                            key
                            ExpectAbsent
                            (encodeCoordinator (CoordinatorIdle 0))
                    pure (either (Left . TransactionStoreFailure) (Right . TransactionPermit) created)
                Right (Just record) ->
                    case decodeCoordinator (protectedRecordBytes record) of
                        Left failure -> pure (Left failure)
                        Right (CoordinatorIdle _) ->
                            pure (Right (TransactionPermit (protectedRecordVersion record)))
                        Right (CoordinatorApplying descriptor)
                            | descriptorPlan descriptor /= plan ->
                                pure (Left (TransactionMalformed "a descriptor names another coordinator"))
                            | otherwise ->
                                recoverApplying session key record descriptor

runLifecycleTransaction ::
    ProtectedSession session ->
    Text ->
    TransactionPermit ->
    TxnKind ->
    [TransactionTarget] ->
    IO (Either TransactionError TransactionPermit)
runLifecycleTransaction session plan presented kind targets = do
    current <- ensureTransactionCoordinator session plan
    case current of
        Left failure -> pure (Left failure)
        Right live
            | transactionPermitVersion live /= transactionPermitVersion presented ->
                pure (Left (TransactionStalePermit (transactionPermitVersion presented)))
            | otherwise -> begin live
  where
    begin (TransactionPermit liveVersion) =
        case (coordinatorKey plan, validateTargets plan kind targets) of
            (Left failure, _) -> pure (Left failure)
            (_, Left failure) -> pure (Left failure)
            (Right key, Right ()) -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (TransactionStoreFailure failure))
                    Right Nothing -> pure (Left (TransactionMalformed "the transaction coordinator disappeared"))
                    Right (Just record)
                        | protectedRecordVersion record /= liveVersion ->
                            pure (Left (TransactionStalePermit (recordVersionWord liveVersion)))
                        | otherwise ->
                            case decodeCoordinator (protectedRecordBytes record) of
                                Left failure -> pure (Left failure)
                                Right (CoordinatorApplying _) ->
                                    pure (Left (TransactionMalformed "the coordinator remained Applying after recovery"))
                                Right (CoordinatorIdle priorSequence)
                                    | priorSequence == maxBound ->
                                        pure (Left (TransactionMalformed "the transaction sequence overflowed"))
                                    | otherwise -> do
                                        let descriptor =
                                                TransactionDescriptor
                                                    { descriptorSequence = priorSequence + 1
                                                    , descriptorPlan = plan
                                                    , descriptorKind = kind
                                                    , descriptorTargets = targets
                                                    }
                                        applying <-
                                            compareAndSwapProtectedRecord
                                                session
                                                key
                                                (ExpectVersion liveVersion)
                                                (encodeCoordinator (CoordinatorApplying descriptor))
                                        case applying of
                                            Left failure -> pure (Left (TransactionStoreFailure failure))
                                            Right applyingVersion -> do
                                                materialized <- applyTargets session descriptor
                                                case materialized of
                                                    Left failure -> pure (Left failure)
                                                    Right () -> do
                                                        committed <-
                                                            compareAndSwapProtectedRecord
                                                                session
                                                                key
                                                                (ExpectVersion applyingVersion)
                                                                ( encodeCoordinator
                                                                    (CoordinatorIdle (descriptorSequence descriptor))
                                                                )
                                                        pure
                                                            ( either
                                                                (Left . TransactionStoreFailure)
                                                                (Right . TransactionPermit)
                                                                committed
                                                            )

recoverApplying ::
    ProtectedSession session ->
    RecordKey ->
    ProtectedRecord ->
    TransactionDescriptor ->
    IO (Either TransactionError TransactionPermit)
recoverApplying session key coordinator descriptor =
    case validateTargets (descriptorPlan descriptor) (descriptorKind descriptor) (descriptorTargets descriptor) of
        Left failure -> pure (Left failure)
        Right () -> do
            materialized <- applyTargets session descriptor
            case materialized of
                Left failure -> pure (Left failure)
                Right () -> do
                    committed <-
                        compareAndSwapProtectedRecord
                            session
                            key
                            (ExpectVersion (protectedRecordVersion coordinator))
                            (encodeCoordinator (CoordinatorIdle (descriptorSequence descriptor)))
                    pure
                        ( either
                            (Left . TransactionStoreFailure)
                            (Right . TransactionPermit)
                            committed
                        )

applyTargets ::
    ProtectedSession session ->
    TransactionDescriptor ->
    IO (Either TransactionError ())
applyTargets session descriptor = go (descriptorTargets descriptor)
  where
    -- In descriptor order, and stopping at the first failure: a redo that
    -- skipped ahead would leave a gap the next recovery could not tell from a
    -- target the descriptor never named.
    go [] = pure (Right ())
    go (target : rest) = do
        applied <- applyTarget session (descriptorSequence descriptor) target
        case applied of
            Left failure -> pure (Left failure)
            Right () -> go rest

applyTarget ::
    ProtectedSession session ->
    Word64 ->
    TransactionTarget ->
    IO (Either TransactionError ())
applyTarget session sequenceNumber target | isRawTarget (targetRole target) = applyRawTarget session sequenceNumber target
applyTarget session sequenceNumber target = do
    observed <- readTransactionRecord session (targetKey target)
    case observed of
        Left failure -> pure (Left failure)
        Right current
            | targetAlreadyApplied sequenceNumber target current -> pure (Right ())
            | targetExpectationMatches (targetExpectation target) current -> do
                written <-
                    compareAndSwapProtectedRecord
                        session
                        (targetKey target)
                        (expectationFor current)
                        (stampTarget sequenceNumber (targetDesiredPayload target))
                pure (either (Left . TransactionStoreFailure) (const (Right ())) written)
            | otherwise ->
                pure
                    ( Left
                        ( TransactionTargetConflict
                            (recordKeyText (targetKey target))
                            sequenceNumber
                        )
                    )

isProductionTarget :: TargetRole -> Bool
isProductionTarget role =
    role `elem` [ProductionIntentTarget, ProductionLeaseTarget, ProductionMigrationRevisionTarget, ProductionModeTarget]

isRawTarget :: TargetRole -> Bool
isRawTarget role = role == HarnessInvocationClosingTarget || isProductionTarget role

applyRawTarget :: ProtectedSession session -> Word64 -> TransactionTarget -> IO (Either TransactionError ())
applyRawTarget session sequenceNumber target = do
    observed <- readProtectedRecord session (targetKey target)
    case observed of
        Left failure -> pure (Left (TransactionStoreFailure failure))
        Right current -> case targetExpectation target of
            TargetAbsent
                | targetRole target == HarnessInvocationClosingTarget && alreadyApplied 0 current -> pure (Right ())
                | targetRole target == HarnessInvocationClosingTarget && current == Nothing -> write ExpectAbsent
            TargetExact version original
                | alreadyApplied version current -> pure (Right ())
                | Just record <- current
                , recordVersionWord (protectedRecordVersion record) == version
                , protectedRecordBytes record == original -> do
                    if targetRole target == ProductionModeTarget
                        then do
                            deleted <- compareAndDeleteProtectedRecord session (targetKey target) (ExpectVersion (protectedRecordVersion record))
                            pure (either (Left . TransactionStoreFailure) Right deleted)
                        else write (ExpectVersion (protectedRecordVersion record))
            _ -> pure (Left (TransactionTargetConflict (recordKeyText (targetKey target)) sequenceNumber))
  where
    write expectation = do
        written <- compareAndSwapProtectedRecord session (targetKey target) expectation (targetDesiredPayload target)
        pure (either (Left . TransactionStoreFailure) (const (Right ())) written)

    alreadyApplied _ Nothing = targetRole target == ProductionModeTarget
    alreadyApplied version (Just record) =
        targetRole target /= ProductionModeTarget
            && version < maxBound
            && recordVersionWord (protectedRecordVersion record) == version + 1
            && protectedRecordBytes record == targetDesiredPayload target

targetAlreadyApplied :: Word64 -> TransactionTarget -> Maybe TransactionRecord -> Bool
targetAlreadyApplied sequenceNumber target current =
    case current of
        Just record ->
            transactionRecordStamp record == Just sequenceNumber
                && transactionRecordPayload record == targetDesiredPayload target
        Nothing -> False

targetExpectationMatches :: TargetExpectation -> Maybe TransactionRecord -> Bool
targetExpectationMatches TargetAbsent Nothing = True
targetExpectationMatches (TargetVersion expected) (Just record) =
    recordVersionWord (transactionRecordVersion record) == expected
targetExpectationMatches _ _ = False

expectationFor :: Maybe TransactionRecord -> Expectation
expectationFor Nothing = ExpectAbsent
expectationFor (Just record) = ExpectVersion (transactionRecordVersion record)

validateTargets :: Text -> TxnKind -> [TransactionTarget] -> Either TransactionError ()
validateTargets plan kind targets
    | not (all (targetMatchesPlan plan) targets) =
        Left (TransactionInvalidTargets kind "a target key is outside the transaction plan")
    | map targetRole targets /= expectedRoles kind =
        Left (TransactionInvalidTargets kind "the target roles do not match the closed transaction kind")
    | kind == TxnBeginHarnessClose && not (validHarnessClosingTargets targets) =
        Left (TransactionInvalidTargets kind "Harness closing targets do not record one exact epoch")
    | kind == TxnCommitProductionMigration && not (validMigrationTargets plan targets) =
        Left (TransactionInvalidTargets kind "migration targets do not retain one exact Production lease and revision")
    | kind /= TxnCommitProductionMigration && not (validProductionTargets targets) =
        Left (TransactionInvalidTargets kind "Production targets do not name one exact project generation")
    | otherwise = Right ()

validHarnessClosingTargets :: [TransactionTarget] -> Bool
validHarnessClosingTargets [journal, invocation]
    | Just suffix <- Text.stripPrefix "invocation." (recordKeyText (targetKey invocation))
    , (project, encodedRun) <- Text.breakOn recordTupleSeparator suffix
    , Just run <- Text.stripPrefix recordTupleSeparator encodedRun
    , not (Text.null run) && run /= "production"
    , canonicalName project && canonicalName run
    , TargetVersion journalVersion <- targetExpectation journal
    , journalVersion > 0 && journalVersion < maxBound
    , Right ["closing", epoch] <- decodeLine (targetDesiredPayload journal)
    , Just generation <- readWord epoch
    , generation > 0
    , showWord generation == epoch
    , targetDesiredPayload invocation == targetDesiredPayload journal =
        case targetExpectation invocation of
            TargetAbsent -> True
            TargetExact version original -> version > 0 && version < maxBound && original == encodeLine ["open"]
            _ -> False
  where
    canonicalName name = mkRecordName (recordNameIdentity name) == Right name
validHarnessClosingTargets _ = False

validProductionTargets :: [TransactionTarget] -> Bool
validProductionTargets targets =
    case filter (isProductionTarget . targetRole) targets of
        [] -> True
        raw -> case [recordKeyText (targetKey target) | target <- raw, targetRole target == ProductionModeTarget] of
            [mode]
                | Just project <- Text.stripPrefix "mode." mode
                , Right canonical <- mkRecordName (recordNameIdentity project)
                , canonical == project ->
                    all (valid project) raw
            _ -> False
  where
    valid project target =
        let key = recordKeyText (targetKey target)
            expectedKey = case targetRole target of
                ProductionIntentTarget -> "reverse-root." <> project <> ".production"
                ProductionLeaseTarget -> "lease." <> project <> recordTupleSeparator <> "production"
                ProductionModeTarget -> "mode." <> project
                _ -> ""
            payloadValid = ByteString.null (targetDesiredPayload target) == (targetRole target == ProductionModeTarget)
         in key == expectedKey && payloadValid && case targetExpectation target of
                TargetExact version bytes -> version > 0 && version < maxBound && not (ByteString.null bytes)
                _ -> False

validMigrationTargets :: Text -> [TransactionTarget] -> Bool
validMigrationTargets plan [lease, revision]
    | Just leaseSuffix <- Text.stripPrefix "lease." (recordKeyText (targetKey lease))
    , Just project <- Text.stripSuffix (recordTupleSeparator <> "production") leaseSuffix
    , Right canonical <- mkRecordName (recordNameIdentity project)
    , canonical == project
    , recordKeyText (targetKey revision) == "migration." <> project <> recordTupleSeparator <> "production"
    , TargetExact leaseVersion oldLease <- targetExpectation lease
    , TargetExact revisionVersion oldRevision <- targetExpectation revision
    , all (\version -> version > 0 && version < maxBound) [leaseVersion, revisionVersion]
    , Right ("frozen" : fields@[epoch, key, setDigest, oldSpec, oldPlan, newSpec, newPlan]) <- decodeLine oldLease
    , Just generation <- readWord epoch
    , generation > 0
    , oldPlan == plan
    , newPlan /= oldPlan
    , all (not . Text.null) [oldSpec, newSpec, newPlan]
    , Text.length setDigest == 64
    , Text.all isHexDigit setDigest
    , key == "production." <> oldPlan <> "." <> newPlan =
        oldRevision == encodeLine ["incomplete", key]
            && targetDesiredPayload lease == encodeLine ("migrated" : fields)
            && targetDesiredPayload revision == encodeLine ["completed", key]
validMigrationTargets _ _ = False

expectedRoles :: TxnKind -> [TargetRole]
expectedRoles kind = case kind of
    TxnOpenProject -> [ProjectTarget]
    TxnOpenSession -> [SessionTarget]
    TxnRegisterIntent -> [OperationTarget, SessionTarget]
    TxnPrepareOperation -> [OperationTarget]
    TxnAcknowledgeOutcome -> [OperationTarget]
    TxnRebindSession -> [SessionTarget]
    TxnCloseSession -> [SessionTarget]
    TxnBeginProjectClose -> [ProjectTarget]
    TxnBeginHarnessClose -> [ProjectTarget, HarnessInvocationClosingTarget]
    TxnRecordProjectClosed -> [ProjectTarget]
    TxnCloseProductionInvocation -> []
    TxnFinalizeHarnessClose -> []
    TxnFinalizeProductionProject -> [ProjectTarget, ProductionIntentTarget, ProductionLeaseTarget, ProductionModeTarget]
    TxnFinalizeProductionPreEffect -> [ProjectTarget, ProductionLeaseTarget, ProductionModeTarget]
    TxnCommitProductionMigration -> [ProductionLeaseTarget, ProductionMigrationRevisionTarget]
    TxnReopenProductionProject -> [ProjectTarget]
    TxnReopenHarnessProject -> [ProjectTarget]

{- | Whether a target names a record of this plan.

The comparison is against the plan digest's **record name**, not the digest
itself: a plan digest is namespaced, so the keys the store actually holds carry
its encoded form, and comparing the raw digest here would reject every real
plan's own targets.
-}
targetMatchesPlan :: Text -> TransactionTarget -> Bool
targetMatchesPlan plan target =
    case mkRecordName plan of
        Left _ -> False
        Right digest ->
            let key = recordKeyText (targetKey target)
             in case targetRole target of
                    role | isRawTarget role -> True
                    ProjectTarget -> key == "project." <> digest
                    SessionTarget -> ("session." <> digest <> recordTupleSeparator) `Text.isPrefixOf` key
                    OperationTarget ->
                        ("op." <> Text.pack (show (Hash.hash (TextEncoding.encodeUtf8 plan) :: Hash.Digest Hash.SHA256)) <> ".")
                            `Text.isPrefixOf` key
                    _ -> False

-- Encoding -----------------------------------------------------------------------

encodeCoordinator :: CoordinatorState -> ByteString
encodeCoordinator state = case state of
    CoordinatorIdle sequenceNumber ->
        encodeLine ["transaction-v1", "idle", showWord sequenceNumber]
    CoordinatorApplying descriptor ->
        ByteString.intercalate
            "\n"
            ( encodeLine
                [ "transaction-v1"
                , "applying"
                , showWord (descriptorSequence descriptor)
                , kindText (descriptorKind descriptor)
                , descriptorPlan descriptor
                , showWord (fromIntegral (length (descriptorTargets descriptor)))
                ]
                : map encodeTarget (descriptorTargets descriptor)
            )

{- | Decode canonical coordinator data without minting a permit or applying
targets. The decoded plan text is not an authenticated runtime identity.
-}
decodeCoordinator :: ByteString -> Either TransactionError CoordinatorState
decodeCoordinator raw = do
    fields <- traverse decodeLine (ByteStringChar8.lines raw)
    decoded <- decodeCoordinatorFields fields
    if encodeCoordinator decoded == raw
        then Right decoded
        else Left (TransactionMalformed "the coordinator record is not canonical")

decodeCoordinatorFields :: [[Text]] -> Either TransactionError CoordinatorState
decodeCoordinatorFields fields =
    case fields of
        [["transaction-v1", "idle", sequenceText]] ->
            maybe
                (Left (TransactionMalformed "the Idle sequence is invalid"))
                (Right . CoordinatorIdle)
                (readWord sequenceText)
        ( ["transaction-v1", "applying", sequenceText, rawKind, plan, countText]
                : targetLines
            ) -> do
                sequenceNumber <-
                    maybe
                        (Left (TransactionMalformed "the Applying sequence is invalid"))
                        Right
                        (readWord sequenceText)
                kind <-
                    maybe
                        (Left (TransactionMalformed "the transaction kind is unknown"))
                        Right
                        (parseKind rawKind)
                count <-
                    maybe
                        (Left (TransactionMalformed "the target count is invalid"))
                        Right
                        (readWord countText)
                targets <- traverse decodeTarget targetLines
                if fromIntegral (length targets) /= count
                    then Left (TransactionMalformed "the target count does not match the descriptor")
                    else
                        Right
                            ( CoordinatorApplying
                                TransactionDescriptor
                                    { descriptorSequence = sequenceNumber
                                    , descriptorPlan = plan
                                    , descriptorKind = kind
                                    , descriptorTargets = targets
                                    }
                            )
        _ -> Left (TransactionMalformed "the coordinator record shape is invalid")

encodeTarget :: TransactionTarget -> ByteString
encodeTarget target =
    encodeLine
        [ "target"
        , roleText (targetRole target)
        , recordKeyText (targetKey target)
        , expectationText (targetExpectation target)
        , encodeHex (targetDesiredPayload target)
        ]

decodeTarget :: [Text] -> Either TransactionError TransactionTarget
decodeTarget ["target", rawRole, rawKey, rawExpectation, rawPayload] = do
    role <- maybe (Left (TransactionMalformed "a target role is invalid")) Right (parseRole rawRole)
    key <- either (Left . TransactionStoreFailure) Right (mkRecordKey rawKey)
    expectation <- parseExpectation rawExpectation
    payload <- decodeHex rawPayload
    Right
        TransactionTarget
            { targetRole = role
            , targetKey = key
            , targetExpectation = expectation
            , targetDesiredPayload = payload
            }
decodeTarget _ = Left (TransactionMalformed "a target descriptor is malformed")

encodeLine :: [Text] -> ByteString
encodeLine = TextEncoding.encodeUtf8 . Text.intercalate "\t"

decodeLine :: ByteString -> Either TransactionError [Text]
decodeLine raw = case TextEncoding.decodeUtf8' raw of
    Left _ -> Left (TransactionMalformed "transaction text is not UTF-8")
    Right decoded -> Right (Text.splitOn "\t" decoded)

kindText :: TxnKind -> Text
kindText kind = case kind of
    TxnOpenProject -> "open-project"
    TxnOpenSession -> "open-session"
    TxnRegisterIntent -> "register-intent"
    TxnPrepareOperation -> "prepare-operation"
    TxnAcknowledgeOutcome -> "acknowledge-outcome"
    TxnRebindSession -> "rebind-session"
    TxnCloseSession -> "close-session"
    TxnBeginProjectClose -> "begin-project-close"
    TxnBeginHarnessClose -> "begin-harness-close"
    TxnRecordProjectClosed -> "record-project-closed"
    TxnCloseProductionInvocation -> "close-production-invocation"
    TxnFinalizeHarnessClose -> "finalize-harness-close"
    TxnFinalizeProductionProject -> "finalize-production-project"
    TxnFinalizeProductionPreEffect -> "finalize-production-pre-effect"
    TxnCommitProductionMigration -> "commit-production-migration"
    TxnReopenProductionProject -> "reopen-production-project"
    TxnReopenHarnessProject -> "reopen-harness-project"

parseKind :: Text -> Maybe TxnKind
parseKind raw = case raw of
    "open-project" -> Just TxnOpenProject
    "open-session" -> Just TxnOpenSession
    "register-intent" -> Just TxnRegisterIntent
    "prepare-operation" -> Just TxnPrepareOperation
    "acknowledge-outcome" -> Just TxnAcknowledgeOutcome
    "rebind-session" -> Just TxnRebindSession
    "close-session" -> Just TxnCloseSession
    "begin-project-close" -> Just TxnBeginProjectClose
    "begin-harness-close" -> Just TxnBeginHarnessClose
    "record-project-closed" -> Just TxnRecordProjectClosed
    "close-production-invocation" -> Just TxnCloseProductionInvocation
    "finalize-harness-close" -> Just TxnFinalizeHarnessClose
    "finalize-production-project" -> Just TxnFinalizeProductionProject
    "finalize-production-pre-effect" -> Just TxnFinalizeProductionPreEffect
    "commit-production-migration" -> Just TxnCommitProductionMigration
    "reopen-production-project" -> Just TxnReopenProductionProject
    "reopen-harness-project" -> Just TxnReopenHarnessProject
    _ -> Nothing

roleText :: TargetRole -> Text
roleText role = case role of
    ProjectTarget -> "project"
    SessionTarget -> "session"
    OperationTarget -> "operation"
    ProductionIntentTarget -> "production-intent"
    ProductionLeaseTarget -> "production-lease"
    ProductionMigrationRevisionTarget -> "production-migration-revision"
    ProductionModeTarget -> "production-mode"
    HarnessInvocationClosingTarget -> "harness-invocation-closing"

parseRole :: Text -> Maybe TargetRole
parseRole raw = case raw of
    "project" -> Just ProjectTarget
    "session" -> Just SessionTarget
    "operation" -> Just OperationTarget
    "production-intent" -> Just ProductionIntentTarget
    "production-lease" -> Just ProductionLeaseTarget
    "production-migration-revision" -> Just ProductionMigrationRevisionTarget
    "production-mode" -> Just ProductionModeTarget
    "harness-invocation-closing" -> Just HarnessInvocationClosingTarget
    _ -> Nothing

expectationText :: TargetExpectation -> Text
expectationText expectation = case expectation of
    TargetAbsent -> "absent"
    TargetVersion version -> "version:" <> showWord version
    TargetExact version bytes -> "exact:" <> showWord version <> ":" <> encodeHex bytes

parseExpectation :: Text -> Either TransactionError TargetExpectation
parseExpectation "absent" = Right TargetAbsent
parseExpectation raw | Just exact <- Text.stripPrefix "exact:" raw =
    case Text.splitOn ":" exact of
        [versionText, bytesText]
            | Just version <- readWord versionText
            , version > 0
            , version < maxBound ->
                TargetExact version <$> decodeHex bytesText
        _ -> Left (TransactionMalformed "an exact target expectation is invalid")
parseExpectation raw =
    case Text.stripPrefix "version:" raw >>= readWord of
        Just version | version > 0 -> Right (TargetVersion version)
        _ -> Left (TransactionMalformed "a target expectation is invalid")

showWord :: Word64 -> Text
showWord = Text.pack . show

readWord :: Text -> Maybe Word64
readWord raw
    | Text.null raw || Text.length raw > 20 = Nothing
    | not (Text.all asciiDigit raw) = Nothing
    | raw /= "0" && "0" `Text.isPrefixOf` raw = Nothing
    | otherwise = case (reads (Text.unpack raw) :: [(Integer, String)]) of
        [(value, "")]
            | value >= 0
            , value <= toInteger (maxBound :: Word64)
            , let word = fromInteger value
            , showWord word == raw ->
                Just word
        _ -> Nothing
  where
    asciiDigit character = character >= '0' && character <= '9'

encodeHex :: ByteString -> Text
encodeHex = Text.pack . concatMap byteHex . ByteString.unpack
  where
    byteHex byte = case showHex byte "" of
        [digit] -> ['0', digit]
        digits -> digits

decodeHex :: Text -> Either TransactionError ByteString
decodeHex raw
    | odd (Text.length raw) || not (Text.all isHexDigit raw) =
        Left (TransactionMalformed "a target payload is not valid hexadecimal")
    | otherwise = ByteString.pack <$> traverse decodePair (pairs (Text.unpack raw))
  where
    pairs [] = []
    pairs (first : second : rest) = [first, second] : pairs rest
    pairs _ = []
    decodePair pair = case readHex pair of
        [(value, "")] -> Right (fromIntegral (value :: Int) :: Word8)
        _ -> Left (TransactionMalformed "a target payload contains an invalid byte")

-- Failures -----------------------------------------------------------------------

data TransactionError
    = TransactionStoreFailure ProtectedError
    | TransactionMalformed Text
    | TransactionStalePermit Word64
    | TransactionInvalidTargets TxnKind Text
    | TransactionTargetConflict Text Word64
    deriving (Eq, Show)

transactionErrorMessage :: TransactionError -> Text
transactionErrorMessage failure = case failure of
    TransactionStoreFailure storeFailure -> Text.pack (show storeFailure)
    TransactionMalformed reason -> "transaction: " <> reason
    TransactionStalePermit version ->
        "transaction: coordinator permit " <> showWord version <> " is stale"
    TransactionInvalidTargets kind reason ->
        "transaction: invalid " <> kindText kind <> " descriptor: " <> reason
    TransactionTargetConflict key sequenceNumber ->
        "transaction: target "
            <> key
            <> " conflicts while redoing transaction "
            <> showWord sequenceNumber
