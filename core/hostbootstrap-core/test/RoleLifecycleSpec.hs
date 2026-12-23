{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}

{- | The phase-indexed role lifecycle (the composition-and-network-algebra phase).

Every case drives the real engine: real Ed25519 activation grants from a real
root invocation, a real protected store on a real filesystem, and a real kernel
lock for the exclusive branch. Nothing here mints a cursor, a receipt, or an
activation by hand, because none of those has a public constructor.
-}
module RoleLifecycleSpec (tests, withRole, mutatingEffects, storeDraft, runRoleReceiptKillProbe) where

import Control.Concurrent (forkIO, myThreadId, newEmptyMVar, putMVar, takeMVar, threadDelay, throwTo)
import Control.Exception (AsyncException (ThreadKilled, UserInterrupt), SomeException, evaluate, throwIO, try)
import Control.Monad (forM_, forever, join)
import qualified Data.ByteString as ByteString
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (nub, sortOn)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Dhall
import Expect (expectRight)
import qualified Fixture
import HostBootstrap.Activation
import qualified HostBootstrap.Authority as Authority
import HostBootstrap.Config.Class (projectCodecSpecDigest, withProductionProjectCodec)
import HostBootstrap.Config.Fields (ValidatedServiceRequest, inspectLocalContext, renderValidatedServiceRequest)
import HostBootstrap.Config.Vocab (Production)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.Lifecycle.Mode (productionRootAuthority, withProductionRoot)
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    finalizedProjectCodec,
    finalizedProjectServices,
    withFinalizedProjectSpec,
 )
import HostBootstrap.Protected (
    Expectation (ExpectVersion),
    ProtectedError (ProtectedMalformedRecord),
    ProtectedRecord,
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    protectedRecordBytes,
    protectedRecordVersion,
    protectedStoreRoot,
    readProtectedRecord,
    withProtectedEntry,
    withRunLiveness,
 )
import HostBootstrap.RoleLifecycle
import HostBootstrap.Service (
    ServiceResourceBackend (..),
    serviceId,
    serviceIdText,
    serviceProgramDefinition,
    singletonServiceRegistry,
    withDecodedServiceProgram,
    withSelectedServiceProgram,
 )
import HostBootstrap.Service.Program (ServiceBackend (..), ServicePayloads (..))
import HostBootstrap.Step (mkStepPlan)
import System.Directory (createDirectory, doesPathExist, renameFile)
import System.Environment (getExecutablePath)
import System.FilePath ((</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import System.Process (spawnProcess, terminateProcess, waitForProcess)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import TestConfigSchema (withRecoverySpecReindexKernel)
import TestFinalizedSpec (refuseForwardChildPlan, reindexFinalizedProjectSpecKernel)

tests :: TestTree
tests =
    testGroup
        "RoleLifecycleSpec"
        [ testGroup "the project draft" draftTests
        , testGroup "draft verification" verificationTests
        , testGroup "one-use lifecycle admission" admissionTests
        , testGroup "the phase machine" engineTests
        , testGroup "the declared effect row" effectRowTests
        ]

-- ---------------------------------------------------------------------------
-- The draft

draftTests :: [TestTree]
draftTests =
    [ testCase "the historical phase labels are still ordered Load..Exit" $
        rolePhases @?= [Load, Prereq, Acquire, Ready, Serve, Drain, Exit]
    , testCase "an empty draft is refused" $
        case rolePlanDraft [] of
            Left (RoleDraftInvalid _) -> pure ()
            other -> assertFailure ("expected a refusal, got " ++ show other)
    , testCase "duplicate resource names are refused" $
        case rolePlanDraft [request "listener" False, request "listener" False] of
            Left (RoleDraftInvalid _) -> pure ()
            other -> assertFailure ("expected a refusal, got " ++ show other)
    , testCase "a resource name must be one plain line"
        $ forM_
            [ ("", "a role resource name must not be empty")
            , ("a\0b", "a role resource name must be one plain line: a\0b")
            , ("db\rrole exit", "a role resource name must be one plain line: db\rrole exit")
            , ("a\x2028" <> "b", "a role resource name must be one plain line: a\x2028" <> "b")
            , ("two\nlines", "a role resource name must be one plain line: two\nlines")
            ]
        $ \(name, message) -> case mkRoleResourceRequest name False of
            Left (RoleDraftInvalid actual) -> actual @?= message
            other -> assertFailure ("expected a refusal, got " ++ show other)
    , testCase "the draft digest is length-prefixed, so a split cannot collide" $
        assertBool
            "two different splits of the same characters differ"
            ( rolePlanDraftDigest (draftOf [request "xsharedy" False])
                /= rolePlanDraftDigest (draftOf [request "x" False, request "y" False])
            )
    , testCase "the exclusive flag is part of the digest" $
        assertBool
            "shared and exclusive drafts differ"
            ( rolePlanDraftDigest (draftOf [request "store" False])
                /= rolePlanDraftDigest (draftOf [request "store" True])
            )
    , testCase "only durable-store and process are exclusive effects" $
        map roleEffectExclusive [NetworkListen, NetworkConnect, DurableStore, ProcessSpawn]
            @?= [False, False, True, True]
    , testCase "the effect vocabulary round-trips" $
        map (parseRoleEffect . roleEffectName) [minBound .. maxBound]
            @?= map Just [NetworkListen, NetworkConnect, DurableStore, ProcessSpawn]
    ]

-- ---------------------------------------------------------------------------
-- Verification (no durable mutation)

verificationTests :: [TestTree]
verificationTests =
    [ testCase "a draft that renders to the signed digest verifies" $
        withActivationFor servingEffects listenerDraft $ \_ activation ->
            case verifyRolePlanDraft activation listenerDraft (const ()) of
                Right () -> pure ()
                Left failure -> assertFailure (roleLifecycleErrorMessage failure)
    , testCase "a different draft is refused against the signed digest" $
        withActivationFor servingEffects listenerDraft $ \_ activation ->
            case verifyRolePlanDraft activation (draftOf [request "other" False]) (const ()) of
                Left (RoleDraftDigestMismatch _ _) -> pure ()
                other -> assertFailure ("expected a digest mismatch, got " ++ describe other)
    , testCase "an unparseable signed effect is refused rather than assumed harmless" $
        withActivationFor ["teleport"] listenerDraft $ \_ activation ->
            case verifyRolePlanDraft activation listenerDraft (const ()) of
                Left (RoleEffectUnsupported "teleport") -> pure ()
                other -> assertFailure ("expected an unsupported effect, got " ++ describe other)
    , testCase "an exclusive resource under a no-exclusive ceiling is refused" $
        withActivationFor servingEffects storeDraft $ \_ activation ->
            case verifyRolePlanDraft activation storeDraft (const ()) of
                Left (RoleDraftInvalid _) -> pure ()
                other -> assertFailure ("expected a refusal, got " ++ describe other)
    , testCase "the same exclusive resource verifies under a mutating ceiling" $
        withActivationFor mutatingEffects storeDraft $ \_ activation ->
            case verifyRolePlanDraft activation storeDraft (const ()) of
                Right () -> pure ()
                Left failure -> assertFailure (roleLifecycleErrorMessage failure)
    ]

-- ---------------------------------------------------------------------------
-- Admission

admissionTests :: [TestTree]
admissionTests =
    [ testCase "a lost reservation acknowledgement rehydrates the exact reservation" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                first <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                firstKey <- case first of
                    RoleAdmissionReserved admission -> pure (reservedRoleAdmissionKey admission)
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
                second <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case second of
                    RoleAdmissionReserved secondAdmission -> do
                        reservedRoleAdmissionKey secondAdmission @?= firstKey
                        opened <- entry store $ \session ->
                            consumeFixtureRolePlan session activation verified secondAdmission (\_ _ _ _ -> pure ())
                        opened @?= Right ()
                    other -> assertFailure ("expected a rehydrated reservation, got " ++ describeAdmission other)
    , testCase "instance identities that the former sanitizer collided reserve distinct rows" $ withBaseMeasurement $ \baseMeasurement -> do
        slashInstance <- either (assertFailure . activationErrorMessage) pure (hostServiceInstance "nonce/a")
        joinedInstance <- either (assertFailure . activationErrorMessage) pure (hostServiceInstance "noncea")
        let manifestInput =
                baseManifestInput
                    { manifestInputPermittedEffects = servingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest listenerDraft
                    }
            slashIdentity =
                baseMeasurement{measuredInstance = slashInstance}
            joinedIdentity =
                baseMeasurement{measuredInstance = joinedInstance}
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest manifestInput)
        withBroker manifest $ \broker store key -> do
            grant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker manifest
            slashKey <-
                reserveAdmissionKey store key manifest grant slashIdentity listenerDraft
            joinedKey <-
                reserveAdmissionKey store key manifest grant joinedIdentity listenerDraft
            assertBool
                "the slash is framed into the measured coordinate rather than discarded"
                (slashKey /= joinedKey)
    , testCase "an arbitrarily long valid measured identity still reserves with a bounded key" $ withBaseMeasurement $ \baseMeasurement -> do
        longInstance <- either (assertFailure . activationErrorMessage) pure (hostServiceInstance (Text.replicate 10000 "n"))
        let manifestInput =
                baseManifestInput
                    { manifestInputPermittedEffects = servingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest listenerDraft
                    }
            longIdentity =
                baseMeasurement
                    { measuredInstance = longInstance
                    }
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest manifestInput)
        withBroker manifest $ \broker store key -> do
            grant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker manifest
            admissionKey <-
                reserveAdmissionKey store key manifest grant longIdentity listenerDraft
            Text.length admissionKey @?= Text.length "role-admission." + 64
            assertBool
                "the admission key remains below the protected store's 200-character limit"
                (Text.length admissionKey <= 200)
    , testCase "a cross-store activation is refused before the target store mutates" $ withBaseMeasurement $ \baseMeasurement -> do
        let manifestInput =
                baseManifestInput
                    { manifestInputPermittedEffects = servingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest listenerDraft
                    }
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest manifestInput)
        withBroker manifest $ \broker origin key -> do
            signed <- signActivationManifest broker manifest
            grant <- either (assertFailure . activationErrorMessage) pure signed
            withIndependentStore $ \other -> do
                refused <-
                    verifyRuntimeRoleActivation
                        key
                        origin
                        (selectedActivationManifest manifest)
                        (receivedActivationManifest manifest)
                        grant
                        baseMeasurement
                        ( \activation ->
                            withVerifiedDraft activation listenerDraft $ \verified -> do
                                (_, admissionKey, _) <- entry origin $ \session ->
                                    reserveFixtureAdmission session activation verified
                                outcome <-
                                    entry other $ \session ->
                                        withRoleLifecycleAdmission session activation verified
                                case outcome of
                                    RoleAdmissionRefused detail ->
                                        assertBool
                                            "the deterministic refusal names the protected-store mismatch"
                                            ("protected store" `Text.isInfixOf` detail)
                                    otherOutcome ->
                                        assertFailure
                                            ( "expected a cross-store refusal, got "
                                                ++ describeAdmission otherOutcome
                                            )
                                pure admissionKey
                        )
                admissionKey <- either (assertFailure . activationErrorMessage) pure refused
                entry other (\session -> readProtectedRecord session admissionKey) >>= (@?= Right Nothing)

                -- If the hostile attempt touched this record, the correctly
                -- verified activation will report recovery instead of reserving.
                admitted <-
                    verifyRuntimeRoleActivation
                        key
                        other
                        (selectedActivationManifest manifest)
                        (receivedActivationManifest manifest)
                        grant
                        baseMeasurement
                        ( \activation ->
                            withVerifiedDraft activation listenerDraft $ \verified -> do
                                outcome <-
                                    entry other $ \session ->
                                        withRoleLifecycleAdmission session activation verified
                                case outcome of
                                    RoleAdmissionReserved _ -> pure ()
                                    otherOutcome ->
                                        assertFailure
                                            ( "the refused attempt mutated the target store: "
                                                ++ describeAdmission otherOutcome
                                            )
                        )
                either (assertFailure . activationErrorMessage) pure admitted
    , testCase "an origin-A reservation cannot consume a same-shaped store-B row" $ withBaseDecodedInputs $ \baseInput baseMeasurement -> do
        let manifestInput =
                baseInput
                    { manifestInputPermittedEffects = servingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest listenerDraft
                    }
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest manifestInput)
        withBroker manifest $ \broker origin key -> do
            signed <- signActivationManifest broker manifest
            grant <- either (assertFailure . activationErrorMessage) pure signed
            withIndependentStore $ \other -> do
                -- Reserve the same semantic admission in B first.  Both fresh
                -- records have version 1, so without the origin guard A's
                -- reservation would be able to consume B's row.
                prepared <-
                    verifyRuntimeRoleActivation
                        key
                        other
                        (selectedActivationManifest manifest)
                        (receivedActivationManifest manifest)
                        grant
                        baseMeasurement
                        ( \activation ->
                            withVerifiedDraft activation listenerDraft $ \verified -> do
                                outcome <-
                                    entry other $ \session ->
                                        withRoleLifecycleAdmission session activation verified
                                case outcome of
                                    RoleAdmissionReserved _ -> pure ()
                                    otherOutcome ->
                                        assertFailure
                                            ( "could not prepare store B: "
                                                ++ describeAdmission otherOutcome
                                            )
                        )
                either (assertFailure . activationErrorMessage) pure prepared

                hostile <-
                    verifyRuntimeRoleActivation
                        key
                        origin
                        (selectedActivationManifest manifest)
                        (receivedActivationManifest manifest)
                        grant
                        baseMeasurement
                        ( \activation ->
                            withVerifiedDraft activation listenerDraft $ \verified -> do
                                reserved <-
                                    entry origin $ \session ->
                                        withRoleLifecycleAdmission session activation verified
                                case reserved of
                                    RoleAdmissionReserved admission -> do
                                        attempted <-
                                            entry other $ \session ->
                                                consumeFixtureRolePlan
                                                    session
                                                    activation
                                                    verified
                                                    admission
                                                    (\_ _ _ _ -> pure ())
                                        case attempted of
                                            Left (RoleAdmissionStoreOriginMismatch detail) ->
                                                assertBool
                                                    "the refusal names the protected-store mismatch"
                                                    ("protected store" `Text.isInfixOf` detail)
                                            otherOutcome ->
                                                assertFailure
                                                    ( "expected an origin refusal, got "
                                                        ++ describePlan otherOutcome
                                                    )
                                    otherOutcome ->
                                        assertFailure
                                            ( "could not reserve in store A: "
                                                ++ describeAdmission otherOutcome
                                            )
                        )
                either (assertFailure . activationErrorMessage) pure hostile

                intact <-
                    verifyRuntimeRoleActivation
                        key
                        other
                        (selectedActivationManifest manifest)
                        (receivedActivationManifest manifest)
                        grant
                        baseMeasurement
                        ( \activation ->
                            withVerifiedDraft activation listenerDraft $ \verified -> do
                                outcome <-
                                    entry other $ \session ->
                                        withRoleLifecycleAdmission session activation verified
                                case outcome of
                                    RoleAdmissionReserved _ -> pure ()
                                    otherOutcome ->
                                        assertFailure
                                            ( "store B's row changed unexpectedly: "
                                                ++ describeAdmission otherOutcome
                                            )
                        )
                either (assertFailure . activationErrorMessage) pure intact
    , testCase "the reservation is consumed exactly once" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        firstUse <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $
                                    \plan binding placement _cursor ->
                                        pure
                                            ( rolePlanRevision plan
                                            , rolePlanFrame plan
                                            , rolePlanDigestBindingPlanDigest binding
                                            , placementLeaseRequirement placement
                                            )
                        firstUse @?= Right ("rev-1", "daemon-3", "plan-1", NoExclusiveEffects)
                        secondUse <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $
                                    \_ _ _ _ -> pure ()
                        case secondUse of
                            Left (RoleAdmissionAlreadyConsumed _) -> pure ()
                            other ->
                                assertFailure
                                    ("expected the second use to be refused, got " ++ describePlan other)
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "a lost open acknowledgement resumes the consumed plan without a new admission" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        opened <- entry store $ \session ->
                            consumeFixtureRolePlan session activation verified admission $ \_ _ _ _ -> pure ()
                        opened @?= Right ()
                        retried <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                        case retried of
                            RoleAdmissionOpenUnknown _ -> pure ()
                            other -> assertFailure ("expected an open-unknown outcome, got " ++ describeAdmission other)
                        resumed <- entry store $ \session ->
                            reopenFixtureRolePlan session activation verified $ \plan binding _ _ ->
                                pure (rolePlanInstance plan, rolePlanDigestBindingRolePlanDigest binding)
                        resumed @?= Right ("pod:pod-uid-1/0", rolePlanDraftDigest listenerDraft)
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "a malformed reservation row remains a store failure, not already consumed" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        let recordPath =
                                protectedStoreRoot store
                                    </> "records"
                                    </> (Text.unpack (reservedRoleAdmissionKey admission) <> ".rec")
                        ByteString.writeFile recordPath "not-a-protected-record"
                        attempted <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $
                                    \_ _ _ _ -> pure ()
                        case attempted of
                            Left (RoleAdmissionStoreFailure ProtectedMalformedRecord{}) -> pure ()
                            other ->
                                assertFailure
                                    ( "expected a malformed-record store failure, got "
                                        ++ describePlan other
                                    )
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "the binding reports the draft's role-plan digest and the manifest's plan digest" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        outcome <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $
                                    \_ binding _ _ ->
                                        pure
                                            ( rolePlanDigestBindingRolePlanDigest binding
                                            , rolePlanDigestBindingPlanDigest binding
                                            )
                        outcome @?= Right (rolePlanDraftDigest listenerDraft, "plan-1")
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "a mutating ceiling yields the generation-lease requirement" $
        withActivationFor mutatingEffects storeDraft $ \store activation ->
            withVerifiedDraft activation storeDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        outcome <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $
                                    \_ _ placement _ ->
                                        pure
                                            ( placementLeaseRequirement placement
                                            , placementPermittedEffects placement
                                            , placementService placement
                                            )
                        outcome
                            @?= Right (RequiresGenerationLease, [DurableStore, NetworkListen], "accelerator")
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "checked instances retain independent framed admission-key goldens" instanceKeyVectorCase
    , testGroup "decoded activation request guards" requestAdmissionTests
    , testGroup "foreign admission rows" foreignAdmissionTests
    ]

reserveFixtureAdmission ::
    ProtectedSession session ->
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
    IO (ReservedRoleAdmission scope planDigest frame revision instanceId, RecordKey, ProtectedRecord)
reserveFixtureAdmission session activation verified = do
    outcome <- withRoleLifecycleAdmission session activation verified
    case outcome of
        RoleAdmissionReserved admission -> do
            key <- expectRight (mkRecordKey (reservedRoleAdmissionKey admission))
            observed <- expectRight =<< readProtectedRecord session key
            reservation <- maybe (assertFailure "the reservation did not publish its record") pure observed
            pure (admission, key, reservation)
        other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)

requestAdmissionTests :: [TestTree]
requestAdmissionTests =
    [testGroup "consume" (map (guardCase False) mismatches), testGroup "reopen" (map (guardCase True) mismatches)]
  where
    mismatches =
        [
            ( "configuration digest"
            , "the decoded role wire does not have the activation's config digest"
            , Context.Daemon
            , \input -> input{manifestInputConfigDigest = "another-config"}
            )
        ,
            ( "specification digest"
            , "the decoded role wire does not have the activation's specification digest"
            , Context.Daemon
            , \input -> input{manifestInputSpecDigest = "another-specification"}
            )
        ,
            ( "selected service"
            , "the decoded role definition is not the service selected by the activation"
            , Context.Daemon
            , \input -> input{manifestInputService = "another-service"}
            )
        ,
            ( "frame"
            , "the decoded role wire does not name the activation's frame"
            , Context.Daemon
            , \input -> input{manifestInputFrame = "another-frame"}
            )
        , ("service-leaf context", "the decoded role wire is not a service-leaf context", Context.HostOrchestrator, id)
        ]

    guardCase reopen (label, detail, kind, alterManifest) =
        testCase ("refuses a mismatched " <> label <> " without changing admission") $
            withFixtureRoleWire "accelerator" "daemon-3" kind $ \spec wire ->
                withBaseMeasurement $ \measurement -> do
                    let specDigest = projectCodecSpecDigest (finalizedProjectCodec spec)
                        input =
                            alterManifest
                                ( baseManifestInput
                                    { manifestInputSpecDigest = specDigest
                                    , manifestInputConfigDigest = sha256Hex wire
                                    }
                                )
                        measured = measurement{measuredConfigDigest = manifestInputConfigDigest input}
                    withSignedFixtureActivation input measured servingEffects listenerDraft $ \store activation ->
                        withVerifiedDraft activation listenerDraft $ \verified -> do
                            -- Keep the decoded specification text independent of the signed manifest.
                            -- The test chooses the shared phantom so it can exercise the value check.
                            reindexed <-
                                expectRight
                                    =<< expectRight
                                        (withRecoverySpecReindexKernel specDigest specDigest (\token -> reindexFinalizedProjectSpecKernel token spec))
                            decodeFixtureRoleRequest
                                "accelerator"
                                wire
                                ( \selected requestInput ->
                                    entry store $ \session -> do
                                        (admission, key, reserved) <- reserveFixtureAdmission session activation verified
                                        let expectedRow =
                                                TextEncoding.encodeUtf8
                                                    ((if reopen then "consumed " else "reserved ") <> rolePlanDraftDigest listenerDraft)
                                        if reopen
                                            then do
                                                _ <- expectRight =<< compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion reserved)) expectedRow
                                                pure ()
                                            else pure ()
                                        before <- expectRight =<< readProtectedRecord session key
                                        fmap protectedRecordBytes before @?= Just expectedRow
                                        let unexpected _ _ _ _ = assertFailure "a mismatched request opened a role plan"
                                        result <-
                                            if reopen
                                                then resumeRuntimeRolePlanOpenForRequest session activation verified selected requestInput unexpected
                                                else withRuntimeRolePlanForRequest session activation verified admission selected requestInput unexpected
                                        case result of
                                            Left (RoleActivationRequestMismatch observed) -> observed @?= detail
                                            other -> assertFailure ("expected a request mismatch, got " <> describePlan other)
                                        readProtectedRecord session key >>= (@?= Right before)
                                )
                                reindexed

foreignAdmissionTests :: [TestTree]
foreignAdmissionTests =
    [ testCase ("a foreign " <> Text.unpack state <> " digest requires recovery without mutation") $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified ->
                entry store $ \session -> do
                    (admission, key, original) <- reserveFixtureAdmission session activation verified
                    let persisted = state <> " foreign-digest"
                    _ <- expectRight =<< compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion original)) (TextEncoding.encodeUtf8 persisted)
                    before <- expectRight =<< readProtectedRecord session key
                    outcome <- withRoleLifecycleAdmission session activation verified
                    case outcome of
                        RoleAdmissionRecoveryRequired actualKey actualValue ->
                            (actualKey, actualValue) @?= (reservedRoleAdmissionKey admission, persisted)
                        other -> assertFailure ("expected the foreign row to require recovery, got " <> describeAdmission other)
                    readProtectedRecord session key >>= (@?= Right before)
    | state <- ["reserved", "consumed"]
    ]
        <> [ testCase "a directory at the admission address produces an unknown admission" $
                withActivationFor servingEffects listenerDraft $ \store activation ->
                    withVerifiedDraft activation listenerDraft $ \verified -> do
                        (admission, _, _) <- entry store $ \session -> reserveFixtureAdmission session activation verified
                        let path = protectedStoreRoot store </> "records" </> (Text.unpack (reservedRoleAdmissionKey admission) <> ".rec")
                        renameFile path (path <> ".previous")
                        createDirectory path
                        outcome <- entry store $ \session -> withRoleLifecycleAdmission session activation verified
                        case outcome of
                            RoleAdmissionUnknown _ -> pure ()
                            other -> assertFailure ("expected an unreadable admission, got " <> describeAdmission other)
           ]

{- | The declared effect row and its authorization against the signed ceiling
(§ AA).

The row a handler is indexed by is the one its /definition/ declares; the signed
ceiling is what decides whether that choice is admissible. Declaring less than
the ceiling permits is the point of the split, so the interesting cases are the
narrower row (admitted) and the wider one (refused by name).
-}
effectRowTests :: [TestTree]
effectRowTests =
    [ testCase "a declared row reads back exactly the effects its type names" $ do
        declaredEffectList NoEffects @?= []
        declaredEffectList (WithEffect NetworkListenName NoEffects) @?= [NetworkListen]
        declaredEffectList
            (WithEffect DurableStoreName (WithEffect NetworkListenName NoEffects))
            @?= [DurableStore, NetworkListen]
    , testCase "a row within the signed ceiling is authorized at its own row" $
        withRole mutatingEffects storeDraft $ \_ _ placement _ -> do
            -- the ceiling is [DurableStore, NetworkListen]
            placementPermittedEffects placement @?= [DurableStore, NetworkListen]
            case authorizeServiceEffects placement (WithEffect NetworkListenName NoEffects) of
                Right authorization -> do
                    -- the authorization carries the DECLARED row, not the ceiling
                    authorizedEffects authorization @?= [NetworkListen]
                    -- the run's lease is the ceiling's, not the narrower row's
                    placementLeaseRequirement placement @?= RequiresGenerationLease
                Left failure ->
                    assertFailure ("a narrower row was refused: " ++ roleLifecycleErrorMessage failure)
    , testCase "the exact ceiling is authorized, and keeps its lease requirement" $
        withRole mutatingEffects storeDraft $ \_ _ placement _ ->
            case authorizeServiceEffects
                placement
                (WithEffect DurableStoreName (WithEffect NetworkListenName NoEffects)) of
                Right authorization -> do
                    authorizedEffects authorization @?= [DurableStore, NetworkListen]
                    placementLeaseRequirement placement @?= RequiresGenerationLease
                Left failure ->
                    assertFailure ("the exact ceiling was refused: " ++ roleLifecycleErrorMessage failure)
    , testCase "a row outside the ceiling is refused, naming the service and the effect" $
        withRole mutatingEffects storeDraft $ \_ _ placement _ ->
            case authorizeServiceEffects
                placement
                (WithEffect ProcessSpawnName (WithEffect NetworkListenName NoEffects)) of
                Left (RoleEffectNotPermitted service effect) -> do
                    service @?= "accelerator"
                    effect @?= "process"
                other ->
                    assertFailure
                        ("expected a not-permitted refusal, got " ++ describeAuthorization other)
    , testCase "an empty row is admitted under any ceiling and needs no lease" $
        withRole mutatingEffects storeDraft $ \_ _ placement _ ->
            case authorizeServiceEffects placement NoEffects of
                Right authorization -> do
                    authorizedEffects authorization @?= []
                Left failure ->
                    assertFailure ("an empty row was refused: " ++ roleLifecycleErrorMessage failure)
    ]

describeAuthorization ::
    Either RoleLifecycleError (EffectAuthorization scope specDigest planId frame revision instanceId service effects) ->
    String
describeAuthorization (Left failure) = roleLifecycleErrorMessage failure
describeAuthorization (Right authorization) = "authorized " ++ show (authorizedEffects authorization)

-- ---------------------------------------------------------------------------
-- The phase machine

engineTests :: [TestTree]
engineTests =
    [ testCase "a role plan refuses another store before liveness or engine callbacks" $
        withRole mutatingEffects storeDraft $ \_ plan placement cursor ->
            withIndependentStore $ \other -> do
                trace <- newIORef []
                report <- runRoleLifecycle other plan placement (placementLeaseRequirement placement) cursor (tracingEngine trace)
                exitTurnedAtPhase report @?= Prereq
                exitReason report @?= Just "the role plan belongs to a different protected store"
                exitOwnedResources report @?= []
                exitUnknownResources report @?= []
                exitDrainFailures report @?= []
                readIORef trace >>= (@?= [])
                doesPathExist (protectedStoreRoot other </> "liveness") >>= (@?= False)
    , testCase "a prerequisite refusal turns at Prereq and acquires nothing" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){enginePrereq = pure (PrereqRefused "no GPU present")}
            exitTurnedAtPhase report @?= Prereq
            exitReason report @?= Just "no GPU present"
            exitOwnedResources report @?= []
            exitDrainFailures report @?= []
            readIORef trace >>= (@?= [])
    , testCase "a throwing prerequisite is still a refusal, not an escape" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){enginePrereq = ioError (userError "probe blew up")}
            exitTurnedAtPhase report @?= Prereq
            assertBool
                "the cause is carried"
                (maybe False (Text.isInfixOf "probe blew up") (exitReason report))
            readIORef trace >>= (@?= [])
    , testCase "the clean path acquires, probes, serves, then drains in order" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <- runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor (tracingEngine trace)
            assertBool
                ("expected a clean exit: " ++ renderRoleExitReport report)
                (roleExitReportOk report)
            exitTurnedAtPhase report @?= Serve
            exitOwnedResources report @?= ["listener", "worker"]
            steps <- readIORef trace
            steps
                @?= [ "prereq"
                    , "acquire:listener"
                    , "acquire:worker"
                    , "probe:listener"
                    , "probe:worker"
                    , "serve:listener,worker"
                    , "release:listener"
                    , "release:worker"
                    ]
    , testCase "a failed acquisition drains only what was already acquired" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineAcquire = \required -> do
                            record trace ("acquire:" <> roleResourceName required)
                            pure
                                ( if roleResourceName required == "worker"
                                    then AcquireFailed "no slot"
                                    else Acquired
                                )
                        }
            exitTurnedAtPhase report @?= Acquire
            exitOwnedResources report @?= ["listener"]
            exitUnknownResources report @?= []
            assertBool
                "the cause names the resource"
                (maybe False (Text.isInfixOf "worker") (exitReason report))
            steps <- readIORef trace
            steps @?= ["prereq", "acquire:listener", "acquire:worker", "release:listener"]
    , testCase "an unknown acquisition is retained for drain rather than dropped" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineAcquire = \required -> do
                            record trace ("acquire:" <> roleResourceName required)
                            pure
                                ( if roleResourceName required == "worker"
                                    then AcquireUnknown "the call did not answer"
                                    else Acquired
                                )
                        }
            exitTurnedAtPhase report @?= Acquire
            exitOwnedResources report @?= ["listener"]
            exitUnknownResources report @?= []
            assertBool "an unknown outcome is not a clean exit" (not (roleExitReportOk report))
            steps <- readIORef trace
            steps
                @?= [ "prereq"
                    , "acquire:listener"
                    , "acquire:worker"
                    , "release:listener"
                    , "release:worker"
                    ]
    , testCase "an asynchronous exception during acquisition is typed and still reaches Drain" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineAcquire = \required -> do
                            record trace ("acquire:" <> roleResourceName required)
                            if roleResourceName required == "worker" then throwIO ThreadKilled else pure Acquired
                        }
            exitTurnedAtPhase report @?= Acquire
            exitUnknownResources report @?= []
            steps <- readIORef trace
            assertBool "Drain released every possibly acquired resource" (["release:listener", "release:worker"] `isSuffixOfList` steps)
    , testCase "a delayed callback exception is forced inside the guarded transition" $
        withRole servingEffects listenerDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){engineAcquire = \_ -> pure (error "delayed acquisition failure")}
            exitTurnedAtPhase report @?= Acquire
            exitUnknownResources report @?= []
            readIORef trace >>= (@?= ["prereq", "release:listener"])
    , testCase "a readiness failure cannot reach Serve and drains everything acquired" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineProbe = \required -> do
                            record trace ("probe:" <> roleResourceName required)
                            pure
                                ( if roleResourceName required == "worker"
                                    then ProbeNotReady "still starting"
                                    else ProbeReadyNow
                                )
                        }
            exitTurnedAtPhase report @?= Ready
            exitOwnedResources report @?= ["listener", "worker"]
            steps <- readIORef trace
            assertBool "serve never ran" (not (any (Text.isPrefixOf "serve") steps))
            assertBool
                "both were released"
                (["release:listener", "release:worker"] `isSuffixOfList` steps)
    , testCase "a serve exception becomes a typed failure and drain still runs" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){engineServe = \_ -> ioError (userError "handler died")}
            exitTurnedAtPhase report @?= Serve
            assertBool
                "the cause is carried"
                (maybe False (Text.isInfixOf "handler died") (exitReason report))
            steps <- readIORef trace
            assertBool
                "both were released"
                (["release:listener", "release:worker"] `isSuffixOfList` steps)
    , testCase "a catchable shutdown drains once and is not a serve failure" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){engineServe = \_ -> pure (ServeShutdown "SIGTERM")}
            exitReason report @?= Just "shutdown: SIGTERM"
            assertBool "an orderly shutdown is a clean exit" (roleExitReportOk report)
            steps <- readIORef trace
            length [step | step <- steps, step == "release:listener"] @?= 1
    , testCase "a lifecycle that reaches Exit cleanly leaves no durable receipt" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <- runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor (tracingEngine trace)
            roleExitReportOk report @?= True
            receipts <- receiptsOf store plan placement
            receipts @?= []
    , testCase "a release that fails leaves exactly that resource's receipt, with the failure text" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineRelease = \required ->
                            pure (if roleResourceName required == "worker" then ReleaseFailed "stuck: worker" else Released)
                        }
            length (exitDrainFailures report) @?= 1
            receipts <- receiptsOf store plan placement
            map (\r -> (receiptRecordResource r, receiptRecordState r, receiptRecordFailure r)) receipts
                @?= [("worker", "owned", "stuck: worker")]
    , testCase "an acquisition that fails withdraws its receipt and keeps the earlier ones until they drain" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineAcquire = \required ->
                            pure (if roleResourceName required == "worker" then AcquireFailed "no worker" else Acquired)
                        }
            exitTurnedAtPhase report @?= Acquire
            receipts <- receiptsOf store plan placement
            receipts @?= []
    , testCase "a hard-killed lifecycle leaves one owned receipt per acquisition, readable without its process" $
        withSystemTempDirectory "hostbootstrap-role-receipt-kill" $ \directory -> do
            executable <- getExecutablePath
            let readyPath = directory </> "ready"
            child <- spawnProcess executable ["--hostbootstrap-role-receipt-kill-probe", readyPath]
            let waitReady :: Int -> IO ()
                waitReady attempts = do
                    present <- doesPathExist readyPath
                    if present
                        then pure ()
                        else
                            if attempts <= 0
                                then terminateProcess child >> assertFailure "the child never reached its readiness probe"
                                else threadDelay 100000 >> waitReady (attempts - 1)
            waitReady 600
            storeRoot <- readFile' readyPath
            terminateProcess child
            _ <- waitForProcess child
            opened <- openProtectedStore storeRoot
            store <- either (assertFailure . show) pure opened
            receipts <- roleReceiptSet store (rolePlanDraftDigest twoResourceDraft) "daemon-3" "accelerator"
            records <- either (assertFailure . show) pure receipts
            map (\r -> (receiptRecordResource r, receiptRecordState r, receiptRecordInstance r, receiptRecordFailure r)) (sortOn receiptRecordResource records)
                @?= [ ("listener", "owned", "pod:pod-uid-1/0", "")
                    , ("worker", "owned", "pod:pod-uid-1/0", "")
                    ]
    , testCase "drain attempts every release and aggregates the failures" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineRelease = \required -> do
                            record trace ("release:" <> roleResourceName required)
                            pure (ReleaseFailed ("stuck: " <> roleResourceName required))
                        }
            length (exitDrainFailures report) @?= 2
            assertBool "a drain failure makes the exit unclean" (not (roleExitReportOk report))
            steps <- readIORef trace
            assertBool
                "the second release ran despite the first failing"
                ("release:worker" `elem` steps)
    , testCase "an asynchronous exception during Serve is an orderly shutdown" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            entered <- newEmptyMVar
            gate <- newEmptyMVar
            _ <- forkIO (takeMVar entered >>= \thread -> throwTo thread UserInterrupt)
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineServe = \_ -> do
                            myThreadId >>= putMVar entered
                            () <- takeMVar gate
                            pure ServeCompleted
                        }
            exitTurnedAtPhase report @?= Serve
            assertBool
                ("the reason begins with shutdown: " ++ show (exitReason report))
                (maybe False (Text.isPrefixOf "shutdown: ") (exitReason report))
            assertBool (renderRoleExitReport report) (roleExitReportOk report)
            steps <- readIORef trace
            assertBool "both were released" (["release:listener", "release:worker"] `isSuffixOfList` steps)
    , testCase "a lazy failure detail is caught and drain still runs" $
        withRole servingEffects listenerDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){engineAcquire = \_ -> pure (AcquireFailed (error "late detail"))}
            outcome <- try (evaluate (Text.length (Text.pack (renderRoleExitReport report)) + fromEnum (roleExitReportOk report)))
            case outcome of
                Left (failure :: SomeException) -> assertFailure ("the report escaped with " ++ show failure)
                Right _ -> pure ()
            exitTurnedAtPhase report @?= Acquire
            steps <- readIORef trace
            assertBool "drain ran" ("prereq" `elem` steps)
    , testCase "a throwing readiness probe releases every acquired resource" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace){engineProbe = \_ -> ioError (userError "probe blew up")}
            exitTurnedAtPhase report @?= Ready
            assertBool "the report is not ok" (not (roleExitReportOk report))
            steps <- readIORef trace
            assertBool "both were released" (["release:listener", "release:worker"] `isSuffixOfList` steps)
    , testCase "an unknown acquisition whose release fails stays unknown" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineAcquire = \required ->
                            pure (if roleResourceName required == "worker" then AcquireUnknown "no answer" else Acquired)
                        , engineRelease = \required ->
                            pure
                                ( if roleResourceName required == "worker"
                                    then ReleaseFailed "still there"
                                    else Released
                                )
                        }
            exitUnknownResources report @?= ["worker"]
            assertBool
                "a drain failure names worker"
                (any (Text.isPrefixOf "worker") (exitDrainFailures report))
            roleExitReportOk report @?= False
    , testCase "an asynchronous exception delivered while acquire blocks names the unknown acquisition" $
        withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            entered <- newEmptyMVar
            gate <- newEmptyMVar
            _ <- forkIO (takeMVar entered >>= \thread -> throwTo thread ThreadKilled)
            report <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine trace)
                        { engineAcquire = \required ->
                            if roleResourceName required == "worker"
                                then myThreadId >>= putMVar entered >> takeMVar gate >>= \() -> pure Acquired
                                else pure Acquired
                        }
            exitTurnedAtPhase report @?= Acquire
            assertBool
                ("the reason names worker: " ++ show (exitReason report))
                (maybe False (Text.isInfixOf "worker") (exitReason report))
            steps <- readIORef trace
            assertBool "drain ran" ("release:listener" `elem` steps)
    , testCase "a completed run opens the admission, so a second admission is refused" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        opened <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $
                                    \plan _ placement cursor -> pure (plan `seq` runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor)
                        run <- either (assertFailure . roleLifecycleErrorMessage) pure opened
                        trace <- newIORef []
                        report <- run (tracingEngine trace)
                        assertBool (renderRoleExitReport report) (roleExitReportOk report)
                        second <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                        case second of
                            RoleAdmissionRefused detail ->
                                assertBool "the refusal names the opened admission" ("already opened" `Text.isInfixOf` detail)
                            other -> assertFailure ("expected a refusal, got " ++ describeAdmission other)
                        stored <-
                            entry store $ \session -> do
                                key <- either (assertFailure . show) pure (mkRecordKey (reservedRoleAdmissionKey admission))
                                readProtectedRecord session key
                        fmap (TextEncoding.decodeUtf8Lenient . protectedRecordBytes) (either (const Nothing) id stored)
                            @?= Just ("opened " <> rolePlanDraftDigest listenerDraft)
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "two reopeners of one Consumed row: exactly one runs" $
        withActivationFor servingEffects listenerDraft $ \store activation ->
            withVerifiedDraft activation listenerDraft $ \verified -> do
                reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
                case reserved of
                    RoleAdmissionReserved admission -> do
                        -- The consume's cursor is discarded unused, as after a lost acknowledgement.
                        discarded <-
                            entry store $ \session ->
                                consumeFixtureRolePlan session activation verified admission $ \_ _ _ _ -> pure ()
                        either (assertFailure . roleLifecycleErrorMessage) pure discarded
                        let reopen =
                                entry store $ \session ->
                                    reopenFixtureRolePlan session activation verified $
                                        \plan _ placement cursor -> pure (runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor)
                        first <- reopen >>= either (assertFailure . roleLifecycleErrorMessage) pure
                        second <- reopen >>= either (assertFailure . roleLifecycleErrorMessage) pure
                        firstTrace <- newIORef []
                        firstReport <- first (tracingEngine firstTrace)
                        assertBool (renderRoleExitReport firstReport) (roleExitReportOk firstReport)
                        secondTrace <- newIORef []
                        secondReport <- second (tracingEngine secondTrace)
                        exitTurnedAtPhase secondReport @?= Prereq
                        exitReason secondReport @?= Just "the lifecycle admission was already opened"
                        readIORef secondTrace >>= (@?= [])
                    other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)
    , testCase "the one-use cursor refuses a second run before it acquires anything" $
        withRole mutatingEffects storeDraft $ \store plan placement cursor -> do
            placementLeaseRequirement placement @?= RequiresGenerationLease
            outer <- newIORef []
            inner <- newIORef []
            peer <- newIORef Nothing
            _ <-
                runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                    (tracingEngine outer)
                        { engineServe = \_ -> do
                            -- A second instance of the same role, started while
                            -- this one is live and holding the lease.
                            report <- runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor (tracingEngine inner)
                            writeIORef peer (Just report)
                            pure ServeCompleted
                        }
            observed <- readIORef peer
            case observed of
                Nothing -> assertFailure "the peer never ran"
                Just report -> do
                    exitTurnedAtPhase report @?= Prereq
                    exitOwnedResources report @?= []
                    assertBool
                        "the refusal states its cause"
                        (maybe False (Text.isInfixOf "cursor was already consumed") (exitReason report))
            readIORef inner >>= (@?= [])
    , testCase "an exclusive run advances the durable fence generation before Prereq" $
        withRole mutatingEffects storeDraft $ \store plan placement cursor -> do
            let service = placementService placement
                frame = rolePlanFrame plan
            roleFenceGeneration store service frame >>= (@?= Right Nothing)
            seen <- newIORef []
            trace <- newIORef []
            report <-
                runRoleLifecycle store plan placement RequiresGenerationLease cursor $
                    (tracingEngine trace)
                        { enginePrereq = do
                            generation <- roleFenceGeneration store service frame
                            modifyIORef' seen (generation :)
                            pure PrereqSatisfied
                        }
            assertBool (renderRoleExitReport report) (roleExitReportOk report)
            readIORef seen >>= (@?= [Right (Just 1)])
            roleFenceGeneration store service frame >>= (@?= Right (Just 1))
    , testCase "a non-exclusive run neither advances nor creates the fence" $
        withRole mutatingEffects storeDraft $ \store plan placement cursor -> do
            trace <- newIORef []
            report <- runRoleLifecycle store plan placement NoExclusiveEffects cursor (tracingEngine trace)
            assertBool (renderRoleExitReport report) (roleExitReportOk report)
            roleFenceGeneration store (placementService placement) (rolePlanFrame plan) >>= (@?= Right Nothing)
    , testCase "a distinct live exclusive instance is refused before acquisition" $ withBaseDecodedInputs $ \baseInput baseMeasurement -> do
        -- Each lifecycle opens its own store entry, so both run after the admission entry closes.
        pending <- newIORef (pure ())
        peerInstance <- either (assertFailure . activationErrorMessage) pure (kubernetesInstance "pod-uid-2" 0)
        let manifestInput =
                baseInput
                    { manifestInputPermittedEffects = mutatingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest storeDraft
                    }
            peerMeasurement = baseMeasurement{measuredInstance = peerInstance}
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest manifestInput)
        withBroker manifest $ \broker store key -> do
            grant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker manifest
            outerVerified <- verifyRuntimeRoleActivation key store (selectedActivationManifest manifest) (receivedActivationManifest manifest) grant baseMeasurement $ \outerActivation ->
                withVerifiedDraft outerActivation storeDraft $ \outerDraft -> do
                    peerVerified <- verifyRuntimeRoleActivation key store (selectedActivationManifest manifest) (receivedActivationManifest manifest) grant peerMeasurement $ \peerActivation ->
                        withVerifiedDraft peerActivation storeDraft $ \peerDraft ->
                            entry store $ \session -> do
                                outerReserved <- withRoleLifecycleAdmission session outerActivation outerDraft
                                peerReserved <- withRoleLifecycleAdmission session peerActivation peerDraft
                                case (outerReserved, peerReserved) of
                                    (RoleAdmissionReserved outerAdmission, RoleAdmissionReserved peerAdmission) ->
                                        do
                                            outerOpened <- consumeFixtureRolePlan session outerActivation outerDraft outerAdmission $ \outerPlan _ outerPlacement outerCursor -> do
                                                peerOpened <- consumeFixtureRolePlan session peerActivation peerDraft peerAdmission $ \peerPlan _ peerPlacement peerCursor -> writeIORef pending $ do
                                                    peer <- newIORef Nothing
                                                    outerTrace <- newIORef []
                                                    outerReport <-
                                                        runRoleLifecycle store outerPlan outerPlacement (placementLeaseRequirement outerPlacement) outerCursor $
                                                            (tracingEngine outerTrace)
                                                                { engineServe = \_ -> do
                                                                    peerTrace <- newIORef []
                                                                    report <- runRoleLifecycle store peerPlan peerPlacement (placementLeaseRequirement peerPlacement) peerCursor (tracingEngine peerTrace)
                                                                    writeIORef peer (Just (report, peerTrace))
                                                                    pure ServeCompleted
                                                                }
                                                    observed <- readIORef peer
                                                    case observed of
                                                        Nothing -> assertFailure ("the distinct peer never ran: " <> renderRoleExitReport outerReport)
                                                        Just (report, peerTrace) -> do
                                                            exitTurnedAtPhase report @?= Prereq
                                                            assertBool "the live lease refusal is explicit" (maybe False (Text.isInfixOf "exclusive generation lease") (exitReason report))
                                                            readIORef peerTrace >>= (@?= [])
                                                either (assertFailure . roleLifecycleErrorMessage) pure peerOpened
                                            either (assertFailure . roleLifecycleErrorMessage) pure outerOpened
                                    other -> assertFailure ("could not reserve both instances: " <> show (describeAdmission (fst other), describeAdmission (snd other)))
                    either (assertFailure . activationErrorMessage) pure peerVerified
            either (assertFailure . activationErrorMessage) pure outerVerified
            join (readIORef pending)
    , testCase "a peer whose requirement is NoExclusiveEffects takes no lease and runs beside the live holder" $ withBaseDecodedInputs $ \baseInput baseMeasurement -> do
        -- Each lifecycle opens its own store entry, so both run after the admission entry closes.
        pending <- newIORef (pure ())
        peerInstance <- either (assertFailure . activationErrorMessage) pure (kubernetesInstance "pod-uid-2" 0)
        let manifestInput =
                baseInput
                    { manifestInputPermittedEffects = mutatingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest storeDraft
                    }
            peerMeasurement = baseMeasurement{measuredInstance = peerInstance}
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest manifestInput)
        withBroker manifest $ \broker store key -> do
            grant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker manifest
            outerVerified <- verifyRuntimeRoleActivation key store (selectedActivationManifest manifest) (receivedActivationManifest manifest) grant baseMeasurement $ \outerActivation ->
                withVerifiedDraft outerActivation storeDraft $ \outerDraft -> do
                    peerVerified <- verifyRuntimeRoleActivation key store (selectedActivationManifest manifest) (receivedActivationManifest manifest) grant peerMeasurement $ \peerActivation ->
                        withVerifiedDraft peerActivation storeDraft $ \peerDraft ->
                            entry store $ \session -> do
                                outerReserved <- withRoleLifecycleAdmission session outerActivation outerDraft
                                peerReserved <- withRoleLifecycleAdmission session peerActivation peerDraft
                                case (outerReserved, peerReserved) of
                                    (RoleAdmissionReserved outerAdmission, RoleAdmissionReserved peerAdmission) ->
                                        do
                                            outerOpened <- consumeFixtureRolePlan session outerActivation outerDraft outerAdmission $ \outerPlan _ outerPlacement outerCursor -> do
                                                peerOpened <- consumeFixtureRolePlan session peerActivation peerDraft peerAdmission $ \peerPlan _ peerPlacement peerCursor -> writeIORef pending $ do
                                                    peer <- newIORef Nothing
                                                    outerTrace <- newIORef []
                                                    outerReport <-
                                                        runRoleLifecycle store outerPlan outerPlacement (placementLeaseRequirement outerPlacement) outerCursor $
                                                            (tracingEngine outerTrace)
                                                                { engineServe = \_ -> do
                                                                    peerTrace <- newIORef []
                                                                    report <- runRoleLifecycle store peerPlan peerPlacement NoExclusiveEffects peerCursor (tracingEngine peerTrace)
                                                                    writeIORef peer (Just (report, peerTrace))
                                                                    pure ServeCompleted
                                                                }
                                                    observed <- readIORef peer
                                                    case observed of
                                                        Nothing -> assertFailure ("the distinct peer never ran: " <> renderRoleExitReport outerReport)
                                                        Just (report, peerTrace) -> do
                                                            assertBool (renderRoleExitReport report) (roleExitReportOk report)
                                                            readIORef peerTrace >>= \steps -> assertBool "the peer acquired without the lease" ("acquire:store" `elem` steps)
                                                either (assertFailure . roleLifecycleErrorMessage) pure peerOpened
                                            either (assertFailure . roleLifecycleErrorMessage) pure outerOpened
                                    other -> assertFailure ("could not reserve both instances: " <> show (describeAdmission (fst other), describeAdmission (snd other)))
                    either (assertFailure . activationErrorMessage) pure peerVerified
            either (assertFailure . activationErrorMessage) pure outerVerified
            join (readIORef pending)
    , testCase "case variants hold independent exclusive role leases" $
        roleLeasePairCase ("Build", "frame") ("build", "frame")
    , testCase "literal underscores and escaped capitals hold independent role leases" $
        roleLeasePairCase ("a_b", "frame") ("aB", "frame")
    , testCase "service and frame tuple boundaries cannot collide" $
        roleLeasePairCase ("a.b", "c") ("a", "b.c")
    , testCase "long service names and frames still take a fixed-length lease" $
        mapM_
            roleLeaseTakenCase
            [ (Text.replicate 300 "s", "frame")
            , ("service", "frame/child")
            , ("service", Text.replicate 110 "B")
            ]
    , testCase "legacy service punctuation produces distinct bounded kernel lease keys" $
        withIndependentStore $ \store -> do
            names <- traverse (expectRight . flip roleLivenessName "frame") ["a/b", "a:b"]
            length (nub names) @?= 2
            forM_ names $ \name -> do
                Text.length name @?= (Text.length "role-lease." + 64)
                withRunLiveness store name (pure ()) >>= (@?= Right (Just ()))
    ]

{- | Both plans are genuinely signed and admitted in one store. The second
lifecycle runs while the first holds its kernel lease, so an aliased name
fails at the real exclusion rather than passing through sequential releases.
-}
roleLeasePairCase :: (Text, Text) -> (Text, Text) -> IO ()
roleLeasePairCase (firstService, firstFrame) (secondService, secondFrame) = withBaseMeasurement $ \baseMeasurement -> do
    pending <- newIORef (pure ())
    peerInstance <- either (assertFailure . activationErrorMessage) pure (kubernetesInstance "pod-uid-2" 0)
    let manifestInput service frame =
            baseManifestInput
                { manifestInputService = service
                , manifestInputFrame = frame
                , manifestInputPermittedEffects = mutatingEffects
                , manifestInputRolePlanDigest = rolePlanDraftDigest storeDraft
                }
        peerMeasurement = baseMeasurement{measuredInstance = peerInstance}
    (first, firstMeasurement) <- buildFixtureManifest (manifestInput firstService firstFrame) baseMeasurement
    (second, secondMeasurement) <- buildFixtureManifest (manifestInput secondService secondFrame) peerMeasurement
    withBrokerManifests (nub [first, second]) $ \broker store key -> do
        firstGrant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker first
        secondGrant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker second
        outerVerified <- verifyRuntimeRoleActivation key store (selectedActivationManifest first) (receivedActivationManifest first) firstGrant firstMeasurement $ \outerActivation ->
            withVerifiedDraft outerActivation storeDraft $ \outerDraft -> do
                peerVerified <- verifyRuntimeRoleActivation key store (selectedActivationManifest second) (receivedActivationManifest second) secondGrant secondMeasurement $ \peerActivation ->
                    withVerifiedDraft peerActivation storeDraft $ \peerDraft ->
                        entry store $ \session -> do
                            outerReserved <- withRoleLifecycleAdmission session outerActivation outerDraft
                            peerReserved <- withRoleLifecycleAdmission session peerActivation peerDraft
                            case (outerReserved, peerReserved) of
                                (RoleAdmissionReserved outerAdmission, RoleAdmissionReserved peerAdmission) -> do
                                    outerOpened <- consumeFixtureRolePlan session outerActivation outerDraft outerAdmission $ \outerPlan _ outerPlacement outerCursor -> do
                                        peerOpened <- consumeFixtureRolePlan session peerActivation peerDraft peerAdmission $ \peerPlan _ peerPlacement peerCursor -> writeIORef pending $ do
                                            peer <- newIORef Nothing
                                            outerTrace <- newIORef []
                                            outerReport <-
                                                runRoleLifecycle store outerPlan outerPlacement (placementLeaseRequirement outerPlacement) outerCursor $
                                                    (tracingEngine outerTrace)
                                                        { engineServe = \_ -> do
                                                            peerTrace <- newIORef []
                                                            report <- runRoleLifecycle store peerPlan peerPlacement (placementLeaseRequirement peerPlacement) peerCursor (tracingEngine peerTrace)
                                                            steps <- readIORef peerTrace
                                                            writeIORef peer (Just (report, steps))
                                                            pure ServeCompleted
                                                        }
                                            assertBool (renderRoleExitReport outerReport) (roleExitReportOk outerReport)
                                            observed <- readIORef peer
                                            case observed of
                                                Nothing -> assertFailure "the independent peer never ran"
                                                Just (report, steps) -> do
                                                    assertBool (renderRoleExitReport report) (roleExitReportOk report)
                                                    assertBool "the peer acquired and served while the first lease was held" ("acquire:store" `elem` steps && "serve:store" `elem` steps)
                                        either (assertFailure . roleLifecycleErrorMessage) pure peerOpened
                                    either (assertFailure . roleLifecycleErrorMessage) pure outerOpened
                                other -> assertFailure ("could not reserve both identities: " <> show (describeAdmission (fst other), describeAdmission (snd other)))
                either (assertFailure . activationErrorMessage) pure peerVerified
        either (assertFailure . activationErrorMessage) pure outerVerified
        join (readIORef pending)

roleLeaseTakenCase :: (Text, Text) -> IO ()
roleLeaseTakenCase (service, frame) =
    withRoleFrom baseManifestInput{manifestInputService = service, manifestInputFrame = frame} mutatingEffects storeDraft $ \store plan placement cursor -> do
        trace <- newIORef []
        report <- runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor (tracingEngine trace)
        assertBool (renderRoleExitReport report) (roleExitReportOk report)
        steps <- readIORef trace
        assertBool "the lease was taken, so the role acquired" ("acquire:store" `elem` steps)

-- | The durable receipts of the plan's digest, frame, and service.
receiptsOf ::
    ProtectedStore ->
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
    IO [RoleReceiptRecord]
receiptsOf store plan placement = do
    receipts <- roleReceiptSet store (rolePlanDraftDigest twoResourceDraft) (rolePlanFrame plan) (placementService placement)
    either (assertFailure . show) pure receipts

{- | The child of the hard-kill case: it acquires both resources, announces its store root at the readiness probe,
and blocks there until its parent terminates it, so Drain never runs.
-}
runRoleReceiptKillProbe :: FilePath -> IO ()
runRoleReceiptKillProbe readyPath =
    withRole servingEffects twoResourceDraft $ \store plan placement cursor -> do
        trace <- newIORef []
        _ <-
            runRoleLifecycle store plan placement (placementLeaseRequirement placement) cursor $
                (tracingEngine trace)
                    { engineProbe = \_ -> do
                        writeFile (readyPath <> ".tmp") (protectedStoreRoot store)
                        renameFile (readyPath <> ".tmp") readyPath
                        forever (threadDelay 1000000)
                    }
        pure ()

-- ---------------------------------------------------------------------------
-- Engine fixtures

tracingEngine :: IORef [Text] -> RoleEngine
tracingEngine trace =
    RoleEngine
        { enginePrereq = record trace "prereq" >> pure PrereqSatisfied
        , engineAcquire = \required -> do
            record trace ("acquire:" <> roleResourceName required)
            pure Acquired
        , engineProbe = \required -> do
            record trace ("probe:" <> roleResourceName required)
            pure ProbeReadyNow
        , engineServe = \ready -> do
            record trace ("serve:" <> Text.intercalate "," (readyRoleHandleNames ready))
            pure ServeCompleted
        , engineRelease = \required -> do
            record trace ("release:" <> roleResourceName required)
            pure Released
        }

record :: IORef [Text] -> Text -> IO ()
record trace value = modifyIORef' trace (++ [value])

-- ---------------------------------------------------------------------------
-- Drafts

request :: Text -> Bool -> RoleResourceRequest
request name exclusive =
    either (error . roleLifecycleErrorMessage) id (mkRoleResourceRequest name exclusive)

draftOf :: [RoleResourceRequest] -> RolePlanDraft
draftOf = either (error . roleLifecycleErrorMessage) id . rolePlanDraft

listenerDraft :: RolePlanDraft
listenerDraft = draftOf [request "listener" False]

storeDraft :: RolePlanDraft
storeDraft = draftOf [request "store" True]

twoResourceDraft :: RolePlanDraft
twoResourceDraft = draftOf [request "listener" False, request "worker" False]

servingEffects :: [Text]
servingEffects = [roleEffectName NetworkListen, roleEffectName NetworkConnect]

mutatingEffects :: [Text]
mutatingEffects = [roleEffectName DurableStore, roleEffectName NetworkListen]

-- ---------------------------------------------------------------------------
-- Activation fixtures

data FixtureRolePayloads

instance ServicePayloads FixtureRolePayloads where
    type ListenApp FixtureRolePayloads = ()
    type CallRequest FixtureRolePayloads = ()
    type CallReply FixtureRolePayloads = ()
    type WorkRequest FixtureRolePayloads = ()
    type WorkReply FixtureRolePayloads = ()

type FixtureRoleSpec specDigest =
    FinalizedProjectSpec (Production Fixture.FixtureProject) specDigest Fixture.ProjectConfig

-- Render the same narrowed role wire the service launcher gives to the runtime decoder.
withFixtureRoleWire ::
    Text ->
    Text ->
    Context.ContextKind ->
    (forall specDigest. FixtureRoleSpec specDigest -> ByteString.ByteString -> IO result) ->
    IO result
withFixtureRoleWire service frame kind use = do
    identity <- either assertFailure pure (serviceId (Text.unpack service))
    let definition =
            serviceProgramDefinition
                identity
                (const (Right (Just ())))
                NoEffects
                ServiceResourceBackend
                    { serviceRolePlanDraft = listenerDraft
                    , servicePrerequisite = pure PrereqSatisfied
                    , serviceAcquireResource = const (pure Acquired)
                    , serviceProbeResource = const (pure ProbeReadyNow)
                    , serviceReleaseResource = const (pure Released)
                    }
                (ServiceBackend (const (pure (Right ()))) (\_ _ -> Nothing) (\_ _ -> Nothing) (\_ _ -> pure (Right ())) (\_ _ -> pure (Right ())) :: ServiceBackend FixtureRolePayloads)
                (const (pure ()))
        config = Fixture.defaultProjectConfig "role-fixture" "." kind
        context = (Fixture.context config){Context.currentFrame = frame}
    withProductionProjectCodec @Fixture.ProjectConfig @Fixture.FixtureProject $ \baseCodec ->
        withFinalizedProjectSpec baseCodec (singletonServiceRegistry definition) (\_ _ -> mkStepPlan []) refuseForwardChildPlan $ \spec -> do
            wire <-
                either assertFailure pure $
                    withSelectedServiceProgram
                        "fixture projection"
                        (inspectLocalContext context)
                        config
                        (finalizedProjectServices spec)
                        (\_ codec selected _ _ -> renderValidatedServiceRequest codec selected)
            use spec (TextEncoding.encodeUtf8 wire)

withFixtureActivationInputs ::
    ActivationManifestInput ->
    RuntimeMeasurement ->
    (ActivationManifestInput -> RuntimeMeasurement -> IO result) ->
    IO result
withFixtureActivationInputs input measurement use =
    withFixtureRoleWire (manifestInputService input) (manifestInputFrame input) Context.Daemon $ \spec wire ->
        let digest = sha256Hex wire
         in use
                input
                    { manifestInputSpecDigest = projectCodecSpecDigest (finalizedProjectCodec spec)
                    , manifestInputConfigDigest = digest
                    }
                measurement{measuredConfigDigest = digest}

withFixtureRoleRequest ::
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    (forall configId secretDigest fields service. Text -> ValidatedServiceRequest specDigest configId secretDigest fields service -> IO result) ->
    IO result
withFixtureRoleRequest activation use =
    withFixtureRoleWire (activationService activation) (activationFrame activation) Context.Daemon $ \spec wire -> do
        reindexed <-
            expectRight $
                withRecoverySpecReindexKernel
                    (activationSpecDigest activation)
                    (projectCodecSpecDigest (finalizedProjectCodec spec))
                    (\token -> reindexFinalizedProjectSpecKernel token spec)
        decodeFixtureRoleRequest (activationService activation) wire use =<< expectRight reindexed

decodeFixtureRoleRequest ::
    Text ->
    ByteString.ByteString ->
    (forall configId secretDigest fields service. Text -> ValidatedServiceRequest specDigest configId secretDigest fields service -> IO result) ->
    FixtureRoleSpec specDigest ->
    IO result
decodeFixtureRoleRequest service wire use spec = do
    decoded <-
        withDecodedServiceProgram service (sha256Hex wire) Dhall.defaultInputSettings wire (finalizedProjectServices spec) $
            \identity _ requestInput _ _ _ _ -> use (Text.pack (serviceIdText identity)) requestInput
    either assertFailure id decoded

consumeFixtureRolePlan ::
    ProtectedSession session ->
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
    ReservedRoleAdmission scope planDigest frame revision instanceId ->
    ( forall planId configId secretDigest service permittedEffects.
      RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
      RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId ->
      VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
      RoleCursor scope planId frame instanceId PrereqPhase ->
      IO result
    ) ->
    IO (Either RoleLifecycleError result)
consumeFixtureRolePlan session activation verified admission use =
    withFixtureRoleRequest activation $ \selected requestInput ->
        withRuntimeRolePlanForRequest session activation verified admission selected requestInput use

reopenFixtureRolePlan ::
    ProtectedSession session ->
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
    ( forall planId configId secretDigest service permittedEffects.
      RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
      RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId ->
      VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
      RoleCursor scope planId frame instanceId PrereqPhase ->
      IO result
    ) ->
    IO (Either RoleLifecycleError result)
reopenFixtureRolePlan session activation verified use =
    withFixtureRoleRequest activation $ \selected requestInput ->
        resumeRuntimeRolePlanOpenForRequest session activation verified selected requestInput use

buildFixtureManifest :: ActivationManifestInput -> RuntimeMeasurement -> IO (ActivationManifest, RuntimeMeasurement)
buildFixtureManifest input measurement =
    withFixtureActivationInputs input measurement $ \converted measured -> do
        manifest <- either (assertFailure . activationErrorMessage) pure (activationManifest converted)
        pure (manifest, measured)

withBaseDecodedInputs :: (ActivationManifestInput -> RuntimeMeasurement -> IO result) -> IO result
withBaseDecodedInputs use =
    withBaseMeasurement $ \measurement -> withFixtureActivationInputs baseManifestInput measurement use

{- | A genuinely signed activation whose manifest names the given effect ceiling
and the given draft's digest, verified against the installed public key.
-}
withActivationFor ::
    [Text] ->
    RolePlanDraft ->
    ( forall scope planDigest specDigest binaryDigest frame revision instanceId.
      ProtectedStore ->
      VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
      IO result
    ) ->
    IO result
withActivationFor = withActivationFrom baseManifestInput

withActivationFrom ::
    ActivationManifestInput ->
    [Text] ->
    RolePlanDraft ->
    ( forall scope planDigest specDigest binaryDigest frame revision instanceId.
      ProtectedStore ->
      VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
      IO result
    ) ->
    IO result
withActivationFrom base effects draft use =
    withBaseMeasurement $ \measurement ->
        withFixtureActivationInputs base measurement $ \input baseMeasurement ->
            withSignedFixtureActivation input baseMeasurement effects draft use

withSignedFixtureActivation ::
    ActivationManifestInput ->
    RuntimeMeasurement ->
    [Text] ->
    RolePlanDraft ->
    ( forall scope planDigest specDigest binaryDigest frame revision instanceId.
      ProtectedStore ->
      VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
      IO result
    ) ->
    IO result
withSignedFixtureActivation input baseMeasurement effects draft use = do
    manifest <-
        either (assertFailure . activationErrorMessage) pure $
            activationManifest
                input
                    { manifestInputPermittedEffects = effects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest draft
                    }
    withBroker manifest $ \broker store key -> do
        signed <- signActivationManifest broker manifest
        case signed of
            Left failure -> assertFailure (activationErrorMessage failure)
            Right grant -> do
                verified <-
                    verifyRuntimeRoleActivation
                        key
                        store
                        (selectedActivationManifest manifest)
                        (receivedActivationManifest manifest)
                        grant
                        baseMeasurement
                        (use store)
                either (assertFailure . activationErrorMessage) pure verified

withVerifiedDraft ::
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    RolePlanDraft ->
    ( forall rolePlanDigest.
      VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
      IO result
    ) ->
    IO result
withVerifiedDraft activation draft use =
    case verifyRolePlanDraft activation draft use of
        Left failure -> assertFailure (roleLifecycleErrorMessage failure)
        Right action -> action

{- | Verify one measured instance and return the key only after its admission
has been durably reserved.  Returning plain text keeps all generative
activation and draft indices inside their verification continuations.
-}
reserveAdmissionKey ::
    ProtectedStore ->
    ActivationVerificationKey ->
    ActivationManifest ->
    ActivationGrant ->
    RuntimeMeasurement ->
    RolePlanDraft ->
    IO Text
reserveAdmissionKey store key manifest grant measurement draft = do
    verified <-
        verifyRuntimeRoleActivation
            key
            store
            (selectedActivationManifest manifest)
            (receivedActivationManifest manifest)
            grant
            measurement
            ( \activation ->
                withVerifiedDraft activation draft $ \verifiedDraft -> do
                    outcome <-
                        entry store $ \session ->
                            withRoleLifecycleAdmission session activation verifiedDraft
                    case outcome of
                        RoleAdmissionReserved admission ->
                            pure (reservedRoleAdmissionKey admission)
                        other ->
                            assertFailure
                                ("expected a reservation, got " ++ describeAdmission other)
            )
    either (assertFailure . activationErrorMessage) pure verified

{- | Everything a role needs to reach its first cursor: a store, a signed
activation, a verified draft, a reserved-then-consumed admission, and the plan.
-}
withRole ::
    [Text] ->
    RolePlanDraft ->
    ( forall scope specDigest planId configId secretDigest frame revision instanceId service permittedEffects.
      ProtectedStore ->
      RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
      VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
      RoleCursor scope planId frame instanceId PrereqPhase ->
      IO ()
    ) ->
    IO ()
withRole = withRoleFrom baseManifestInput

withRoleFrom ::
    ActivationManifestInput ->
    [Text] ->
    RolePlanDraft ->
    ( forall scope specDigest planId configId secretDigest frame revision instanceId service permittedEffects.
      ProtectedStore ->
      RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
      VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
      RoleCursor scope planId frame instanceId PrereqPhase ->
      IO ()
    ) ->
    IO ()
withRoleFrom manifest effects draft use =
    withActivationFrom manifest effects draft $ \store activation ->
        withVerifiedDraft activation draft $ \verified -> do
            reserved <- entry store (\session -> withRoleLifecycleAdmission session activation verified)
            case reserved of
                RoleAdmissionReserved admission -> do
                    -- The lifecycle opens its own store entry, so it runs after this one closes.
                    opened <-
                        entry store $ \session ->
                            consumeFixtureRolePlan session activation verified admission $
                                \plan _binding placement cursor -> pure (use store plan placement cursor)
                    run <- either (assertFailure . roleLifecycleErrorMessage) pure opened
                    run
                other -> assertFailure ("expected a reservation, got " ++ describeAdmission other)

-- | Run one protected transaction, failing the test on a store error.
entry :: ProtectedStore -> (forall session. ProtectedSession session -> IO result) -> IO result
entry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    either (assertFailure . show) pure outcome

baseSecretBundle :: ByteString.ByteString
baseSecretBundle = "role=accelerator\ncredential=fixture-secret\n"

baseManifestInput :: ActivationManifestInput
baseManifestInput =
    ActivationManifestInput
        { manifestInputScope = "Production"
        , manifestInputPlanDigest = "plan-1"
        , manifestInputSpecDigest = "spec-1"
        , manifestInputBinaryDigest = "binary-1"
        , manifestInputFrame = "daemon-3"
        , manifestInputRevision = "rev-1"
        , manifestInputConfigDigest = "config-1"
        , manifestInputSecretDigest = activationSecretDigestFromBytes baseSecretBundle
        , manifestInputService = "accelerator"
        , manifestInputRolePlanDigest = "roleplan-1"
        , manifestInputPermittedEffects = []
        , manifestInputSecretChannel = "/var/run/secrets/hostbootstrap/bundle"
        }

withBaseMeasurement :: (RuntimeMeasurement -> IO result) -> IO result
withBaseMeasurement use = do
    instance' <- either (assertFailure . activationErrorMessage) pure (kubernetesInstance "pod-uid-1" 0)
    use
        RuntimeMeasurement
            { measuredBinaryDigest = "binary-1"
            , measuredConfigDigest = "config-1"
            , measuredSecretDigest = activationSecretDigestFromBytes baseSecretBundle
            , measuredInstance = instance'
            }

-- | A real root invocation, a real activation broker, and its installed key.
withBroker ::
    ActivationManifest ->
    ( forall scope brokerGeneration verb.
      ActivationBroker scope brokerGeneration verb ->
      ProtectedStore ->
      ActivationVerificationKey ->
      IO result
    ) ->
    IO result
withBroker manifest = withBrokerManifests [manifest]

withBrokerManifests ::
    [ActivationManifest] ->
    ( forall scope brokerGeneration verb.
      ActivationBroker scope brokerGeneration verb ->
      ProtectedStore ->
      ActivationVerificationKey ->
      IO result
    ) ->
    IO result
withBrokerManifests manifests use = case activationSigningPolicy manifests of
    Left failure -> assertFailure (activationErrorMessage failure)
    Right policy ->
        withSystemTempDirectory "hostbootstrap-role-broker" $ \directory -> do
            opened <- openProtectedStore (directory </> "authority")
            case opened of
                Left failure -> assertFailure (show failure)
                Right store -> do
                    signing <-
                        case activationSigningKeyFromBytes (ByteString.replicate 32 73) of
                            Left failure -> assertFailure (activationErrorMessage failure)
                            Right key -> pure key
                    let provisioned = activationSigningVerificationKey signing
                    verification <-
                        case activationVerificationKeyFromBytes
                            (activationVerificationKeyBytes provisioned) of
                            Left failure -> assertFailure (activationErrorMessage failure)
                            Right key -> pure key
                    outcome <-
                        withFixtureProject $ \project ->
                            withProductionRoot store project Authority.ProjectUp $ \root ->
                                Right
                                    <$> withActivationBroker
                                        signing
                                        (productionRootAuthority root)
                                        policy
                                        (\broker -> use broker store verification)
                    either (assertFailure . show) pure outcome

withFixtureProject ::
    (forall projectId. Authority.InstalledProjectIdentity projectId -> IO result) ->
    IO result
withFixtureProject = Fixture.withFixtureInstalledProject

withIndependentStore :: (ProtectedStore -> IO result) -> IO result
withIndependentStore use =
    withSystemTempDirectory "hostbootstrap-role-other-store" $ \directory -> do
        opened <- openProtectedStore (directory </> "authority")
        either (assertFailure . show) use opened

-- ---------------------------------------------------------------------------
-- Small helpers

describe :: (Show failure) => Either failure () -> String
describe = either show (const "an accepted draft")

describeAdmission :: RoleAdmissionOutcome scope planDigest frame revision instanceId -> String
describeAdmission outcome = case outcome of
    RoleAdmissionReserved admission -> "reserved " ++ show (reservedRoleAdmissionKey admission)
    RoleAdmissionOpenUnknown key -> "open unknown " ++ show key
    RoleAdmissionRecoveryRequired key persisted -> "recovery owed " ++ show (key, persisted)
    RoleAdmissionRefused detail -> "refused " ++ show detail
    RoleAdmissionUnknown detail -> "unknown " ++ show detail

describePlan :: Either RoleLifecycleError () -> String
describePlan = either roleLifecycleErrorMessage (const "a second opened plan")

isSuffixOfList :: (Eq a) => [a] -> [a] -> Bool
isSuffixOfList needle haystack = needle == drop (length haystack - length needle) haystack

instanceKeyVectorCase :: IO ()
instanceKeyVectorCase = withBaseMeasurement $ \baseMeasurement -> do
    manifest <-
        either (assertFailure . activationErrorMessage) pure $
            activationManifest
                baseManifestInput
                    { manifestInputPermittedEffects = servingEffects
                    , manifestInputRolePlanDigest = rolePlanDraftDigest listenerDraft
                    }
    withBroker manifest $ \broker store key -> do
        grant <- either (assertFailure . activationErrorMessage) pure =<< signActivationManifest broker manifest
        forM_
            [ (kubernetesInstance "pod-uid-1" 0, "role-admission.862e0bc69587e14626a1db388ee5cffe088aff01d1f92c7106b28cab5d0180e0")
            , (kubernetesInstance "pod-uid-1" 1, "role-admission.53e500061c28405c4af23a8df2a84cd078202840969962eb8922a2bbc4b8b58f")
            , (kubernetesInstance "pod-uid-1" maxBound, "role-admission.0fd889cc79099500ab88db64379aac07db17fa8ddd5f25939c5bd47e5a76e3e2")
            , (hostServiceInstance "nonce/a", "role-admission.f3840c3c6261df4d313e9114e932025daa516277cc13641615ff74f239922788")
            , (hostServiceInstance "noncea", "role-admission.ad9e0b94308c584a66243f32af96b10bad860bf24667fed63239e5d6f0611b4c")
            ]
            $ \(produced, expectedKey) -> do
                instance' <- either (assertFailure . activationErrorMessage) pure produced
                let measurement = baseMeasurement{measuredInstance = instance'}
                observed <- reserveAdmissionKey store key manifest grant measurement listenerDraft
                observed @?= expectedKey
