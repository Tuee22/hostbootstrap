{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

module ProjectPlanSpec (surrogateDirectorySupported, tests) where

import ConditionalCase (conditionalCase)
import Control.Exception (IOException, try)
import Control.Monad (forM, forM_)
import qualified Crypto.Hash as Hash
import qualified Data.Aeson as Aeson
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as ByteStringChar8
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (isLower, isSpace, ord)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (delete, isInfixOf, isPrefixOf, sort)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import Data.Maybe (isJust, isNothing)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import Expect (expectRight)
import qualified FakeProvider
import qualified Fixture
import GHC.Exts (Any)
import GHC.IO.Exception (IOErrorType (InvalidArgument))
import HostBootstrap.Authority (
    AuthorityError (AuthorityMalformedBinding),
    InstalledProjectIdentity,
    ProjectVerb (ProjectUp),
    RootInvocationAuthority,
    VerbUp,
    brokerEpochWord,
    installedProjectName,
    rootAuthorityEpoch,
    rootScopeAuthority,
 )
import HostBootstrap.CLI (ChildFrameId (ChildFrameId), ParentFrameId (ParentFrameId))
import qualified HostBootstrap.CLI.Bare as Bare
import HostBootstrap.CLI.Bare.Runtime (parseLoopbackMapping, successfulLine)
import HostBootstrap.Cluster.Lifecycle (ClusterProfile, clusterKubeconfigPath, mkTestCaseProfile, resolvePlan)
import HostBootstrap.Config.Class (
    ProjectCfg (withProductionProjectCodec),
    ProjectCodec,
    projectCodecLabel,
    projectCodecSchemaText,
    projectCodecSpecDigest,
    renderProjectCodecValue,
 )
import HostBootstrap.Config.Schema (
    ValidatedConfig,
    renderScopedProjectConfigBytes,
    validatedConfigDigest,
    validatedConfigSpecDigest,
    validatedConfigValue,
    withAuthenticatedConfigWire,
    withValidatedConfig,
    withVerifiedConfigHandoff,
 )
import HostBootstrap.Config.Vocab (Production)
import qualified HostBootstrap.Config.Vocab as V
import qualified HostBootstrap.Context as Context
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.Handoff (
    HandoffBindingInput (..),
    HandoffPayloadKind (NarrowedProjectConfig),
    childConfigDigest,
    frameWire,
    freshChallenge,
    grantHandoff,
    handoffInstalledProject,
    handoffOfferWire,
    handoffPlanRevision,
    handoffScope,
    harnessHandoffScope,
    mkHandoffOffer,
    productionHandoffScope,
    projectSigningKeyFromBytes,
    registerHandoffEdge,
    relayBinding,
    rootBrokerVerificationKey,
    verifiedConfigPayload,
    verifyHandoff,
    withRootBroker,
 )
import qualified HostBootstrap.Handoff.Rooted as RootedCodec
import HostBootstrap.Harness (runWithOwnedRun)
import HostBootstrap.Harness.Ownership (DataParent (..), SiblingDirectory (..), protectedProjectRunOwnership, withOwnedHarnessRoot)
import HostBootstrap.HostConfig (HostConfig (..))
import HostBootstrap.HostTool (HostTool (Docker, Incus, Lima, Wsl), mkAbsExe)
import HostBootstrap.Lifecycle.Mode (
    LifecycleProfile,
    ModeError (ModeAuthorityFailure, ModeEvidenceMismatch, ModeMalformedCanonicalSnapshot, ModeSnapshotMismatch),
    RecoveredProductionLifecycleProfile,
    UnboundRunLease,
    VerifiedPlanSnapshot,
    harnessActiveMode,
    harnessRootAuthority,
    harnessRootHarnessAuthority,
    harnessRootModeLease,
    harnessRootRunId,
    harnessRootUnboundLease,
    persistCanonicalPlanSnapshot,
    planSnapshotCanonicalBytes,
    planSnapshotConfigDigest,
    planSnapshotPlanDigest,
    planSnapshotRevision,
    planSnapshotSpecDigest,
    productionActiveMode,
    productionRootAuthority,
    productionRootModeLease,
    productionRootUnboundLease,
    recoveredProductionProfileCanonicalBytes,
    recoveredProductionProfileConfigDigest,
    recoveredProductionProfileEpoch,
    recoveredProductionProfilePlanDigest,
    recoveredProductionProfileProjectName,
    recoveredProductionProfileSpecDigest,
    recoveredProductionProfileStoreIdentity,
    recoveredProjectUpCandidateDiffers,
    unboundRunLeaseRunText,
    verifyPlanSnapshot,
    withHarnessLifecycleProfile,
    withProductionLifecycleProfile,
    withProductionRoot,
    withRecoveredProductionLifecycleProfile,
 )
import HostBootstrap.Lift (ConfigDelivery (..), ContainerLift (..), ContainerPlacement (ProviderGuestContainer), InVMSelfPath (InVMSelfPath), currentSelfRef, emptyVMStack, inContainer, localContext)
import qualified HostBootstrap.Lift.Context as ProbeLift
import HostBootstrap.Ownership.Row (ownershipRowForHost)
import HostBootstrap.Ownership.Shipped (ShippedAct (ShipObserveSymbolicLink, ShipTakeSymbolicLink), ShippedOutcome (ShippedRefused, ShippedSymbolicLinkCreated), runShippedOwnership)
import HostBootstrap.ProjectPlan (
    PlanDraft,
    PlanError (..),
    PlannedResourceKind (
        ClusterResourceKind,
        DockerResourceKind,
        DurableShareResourceKind,
        ObjectStoreResourceKind,
        ProviderResourceKind,
        RegistryResourceKind
    ),
    ProjectPlan,
    StablePlanSnapshot,
    chartWorkloadActivationFrame,
    chartWorkloadResourceFrame,
    chartWorkloadResourceKey,
    chartWorkloadReverseIdentity,
    forward,
    operationKeyText,
    planDraftsFromValidatedBuilder,
    plannedEdgeDependencyKey,
    plannedEdgeTargetKey,
    plannedResourceFrame,
    plannedResourceKey,
    plannedStepDependencyOperations,
    plannedStepFrameId,
    plannedStepIdentity,
    plannedStepLabel,
    plannedStepOperationKey,
    plannedStepProjectedOperationKeys,
    projectPlanProfileName,
    projectPlanProjectName,
    renderSnapshot,
    stablePlanSnapshotBytes,
    stablePlanSnapshotConfigDigest,
    stablePlanSnapshotDigest,
    stablePlanSnapshotFormatVersion,
    stablePlanSnapshotRoot,
    stablePlanSnapshotSpecDigest,
    topology,
    topologyContainsFrame,
    topologyDescentEdges,
    topologyDescentFrom,
    topologyFrameLabel,
    topologyFrameOrder,
    topologyParentEdges,
    topologyParentFrame,
    withChartWorkloadResource,
    withPlannedEdge,
    withPlannedResourceOfKind,
    withPlannedStepGuestAliasProjection,
    withPlannedStepResourceOfKind,
    withProviderGuestAliasProjection,
 )
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    childPlanAuthorityBinding,
    finalizedProjectCodec,
    finalizedProjectServices,
    projectPlanDrafts,
    withChildProjectPlan,
    withFinalizedProjectSpec,
    withHarnessFinalizedProjectSpec,
    withProjectPlan,
    withRecoveredProductionProjectPlan,
    withRecoveredProductionProjectPlanInputs,
 )
import HostBootstrap.ProjectPlan.Snapshot (
    BoundPlanSnapshot,
    PlanDigestBinding,
    SnapshotError (SnapshotVerificationError),
    boundPlanSnapshotBytes,
    withBoundPlanSnapshot,
    withFreshBoundPlanSnapshot,
    withPersistedPlanSnapshot,
    withPlanDigestBinding,
 )
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
    withCanonicalProjectRoot,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord,
    ProtectedStore,
    RecordKey,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    mkRecordName,
    openProtectedStore,
    protectedRecordBytes,
    protectedRecordVersion,
    readProtectedRecord,
    recordKeyText,
    recordTupleSeparator,
    recordVersionWord,
    withProtectedEntry,
 )
import qualified HostBootstrap.Reconcile as Reconcile (
    ReconcileError (Conflict, Failure, Unsupported),
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotDigest,
    canonicalPlanSnapshotFormatVersion,
    canonicalPlanSnapshotRoot,
    canonicalPlanSnapshotSpecDigest,
    resourceRecordKey,
 )
import qualified HostBootstrap.Recovery.Provider as RecoveryProvider
import HostBootstrap.RoleLifecycle (
    DeclaredEffects (NoEffects),
    RoleAcquireOutcome (Acquired),
    RolePrereqOutcome (PrereqSatisfied),
    RoleProbeOutcome (ProbeReadyNow),
    RoleReleaseOutcome (Released),
    mkRoleResourceRequest,
    rolePlanDraft,
 )
import HostBootstrap.Service (
    ServiceRegistry,
    ServiceResourceBackend (..),
    emptyServiceRegistry,
    finalizedServiceVariantNames,
    serviceId,
    serviceProgramDefinition,
    serviceRoleSchemaFamilies,
    singletonServiceRegistry,
 )
import HostBootstrap.Service.Program (ServiceBackend (..))
import HostBootstrap.Step (
    ActivationFrame (..),
    AliasProbeDescription (..),
    ChartArtifactDigest (..),
    ChartNamespace (..),
    ChartRelease (..),
    ChartValuesDigest (..),
    ClusterObjectProbeDescription (..),
    CoreStepId (ContextInitId, DeployKindId, EnsureToolId),
    DelayedEffectGuarantee (NoDelayedEffect),
    ImageIdentity (..),
    ProviderProbeDescription (..),
    RecoveryObservation (RecoveryEffectAbsent),
    ReversePolicy (PreserveOnReverse, ProjectManagedReverse),
    ServiceRole (..),
    ShareProbeDescription (..),
    Step,
    StepFrame (StepFrame),
    StepIdentity (CoreStepIdentity),
    StepObservation (StepChanged, StepUnchanged),
    StepPlan,
    StepPlanError (..),
    TeardownOutcome (TeardownReleased),
    WorkloadDigest (..),
    WorkloadKey (..),
    buildImageStep,
    chartDeclarationActivationFrame,
    chartDeclarationArtifact,
    chartDeclarationEffects,
    chartDeclarationImage,
    chartDeclarationNamespace,
    chartDeclarationRelease,
    chartDeclarationServiceRole,
    chartDeclarationValuesDigest,
    chartDeclarationWorkloadDigest,
    chartDeclarationWorkloadKey,
    contextInitStep,
    copySourceStep,
    declaresAliasProbe,
    declaresChartWorkloadResource,
    declaresClusterObjectProbe,
    declaresEffectPreflight,
    declaresEmptyChildFrame,
    declaresProviderProbe,
    declaresProviderResource,
    declaresServiceActivation,
    declaresShareProbe,
    deployChartStep,
    deployKindStep,
    deployVMStep,
    descendsVia,
    ensureStep,
    mkRecoveryObserver,
    mkStepPlan,
    observesRecoveryWith,
    postHandoffStep,
    projectStep,
    projectStepId,
    projectsOperation,
    providerResourceAtCurrentFrame,
    providerResourceAtImmediateChild,
    recoveryObserverIdentity,
    recoveryObserverRevision,
    reversedBy,
    stepPlanSteps,
    stepProviderProbeDescriptions,
    withNativeProviderReverse,
    withoutOwnResourceRecord,
 )
import HostBootstrap.Substrate (Arch (Amd64, Arm64), Substrate (Substrate), SubstrateName (AppleSilicon, LinuxCpu, WindowsCpu))
import HostBootstrap.Substrate.Provider (HostPathShare (HostPathShare), ProviderKind (ProviderLima), VMHandles (VMHandles), selectProviderKind)
import qualified HostBootstrap.Substrate.Provider.Alias as ProviderAlias
import qualified HostBootstrap.Substrate.Provider.Backend as ProviderBackend
import HostBootstrap.Substrate.Provider.Command (ProviderSizing (ProviderSizing))
import qualified HostBootstrap.Substrate.Provider.GuestVm as GuestVm
import qualified HostBootstrap.Substrate.Provider.Ownership as ProviderOwnership
import qualified HostBootstrap.Substrate.Provider.Reconcile as ProviderReconcile
import SourceGuard (
    fieldModules,
    mainLibraryStanza,
    significantHaskellLineCount,
 )
import qualified SourceGuard
import System.Directory (createDirectory, createFileLink, doesDirectoryExist, doesPathExist, makeAbsolute, removeFile, renameDirectory, renameFile)
import System.Environment (getExecutablePath)
import System.Exit (ExitCode (ExitFailure, ExitSuccess))
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.IO (readFile')
import System.IO.Error (ioeGetErrorType)
import System.IO.Temp (withSystemTempDirectory)
import System.IO.Unsafe (unsafePerformIO)
import System.Info (os)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (
    assertBool,
    assertFailure,
    testCase,
    (@?=),
 )
import qualified TestDependency
import TestFinalizedSpec (refuseForwardChildPlan)
import qualified TestLifecyclePlan
import qualified TestPreparedGate as PreparedCodec
import qualified TestRootedSession
import Unsafe.Coerce (unsafeCoerce)

fixtureHarnessProfile :: String -> ClusterProfile
fixtureHarnessProfile = either (error . show) id . mkTestCaseProfile . Text.pack

tests :: TestTree
tests =
    testGroup
        "indexed project-plan foundation"
        [ testCase "prepared gate codecs round-trip and reject malformed fields" $ do
            let frame bytes = encodedWord64 (fromIntegral (ByteString.length bytes)) <> bytes
                fields = ["hostbootstrap/prepared-node-gate", encodedWord64 2, "plan", "catalog", "frame", "session", "operation", encodedWord64 3, encodedWord64 4, encodedWord64 5]
                pack = ByteString.concat . map frame
                unfenced = pack fields
                replaceAt index value xs = take index xs ++ [value] ++ drop (index + 1) xs
                refuse candidate detail = PreparedCodec.readFencedPreparedGatePackageKernel candidate @?= Left ("prepared node gate package: " <> detail)
                list values = pack (["hostbootstrap/prepared-node-gates", encodedWord64 1, encodedWord64 (fromIntegral (length values))] ++ values)
            let routed =
                    PreparedCodec.mintRoutedPreparedGate
                        (PreparedCodec.GatePlanDigest "plan")
                        (PreparedCodec.GateOperationKey "operation")
                        (PreparedCodec.GateSession "session")
                        (PreparedCodec.GateSupersessionGeneration 3)
                        (PreparedCodec.GateFence 9)
                        (PreparedCodec.GateAttempt 4)
                        (PreparedCodec.GateJournalVersion 5)
            PreparedCodec.preparedGateFence routed @?= 9
            PreparedCodec.preparedGateSupersessionGeneration routed @?= Just 3
            PreparedCodec.preparedGateEffect routed @?= Nothing
            let effect =
                    PreparedCodec.bindPreparedGateEffect
                        (PreparedCodec.GateUnknownPhase "ReservationOutcomeUnknown")
                        (PreparedCodec.GateCallDigest "call-digest")
                        routed
            PreparedCodec.preparedGateEffect effect
                @?= Just
                    (PreparedCodec.GateUnknownPhase "ReservationOutcomeUnknown", PreparedCodec.GateCallDigest "call-digest")
            let fenced =
                    PreparedCodec.renderFencedPreparedGatePackageKernel
                        (PreparedCodec.GatePlanDigest "plan")
                        (PreparedCodec.GateCatalogIdentity "catalog")
                        (PreparedCodec.GateFrame "frame")
                        (PreparedCodec.GateSession "session")
                        (PreparedCodec.GateOperationKey "operation")
                        (PreparedCodec.GateSupersessionGeneration 3)
                        (PreparedCodec.GateFence 9)
                        (PreparedCodec.GateAttempt 4)
                        (PreparedCodec.GateJournalVersion 5)
                fencedFields = ["hostbootstrap/prepared-node-gate", encodedWord64 3, "plan", "catalog", "frame", "session", "operation", encodedWord64 3, encodedWord64 9, encodedWord64 4, encodedWord64 5]
                rejectFence bytes = case PreparedCodec.readFencedPreparedGatePackageKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure "invalid fenced package was accepted"
            fenced @?= pack fencedFields
            PreparedCodec.readFencedPreparedGatePackageKernel fenced @?= Right ("plan", "catalog", "frame", "session", "operation", 3, 9, 4, 5)
            let phase = PreparedCodec.GateUnknownPhase "ReservationOutcomeUnknown"
                digest = PreparedCodec.GateCallDigest "call-digest"
                effectFields = replaceAt 1 (encodedWord64 4) fencedFields ++ ["ReservationOutcomeUnknown", "call-digest"]
                rejectEffect bytes = case PreparedCodec.readEffectPreparedGatePackageKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure "invalid effect package was accepted"
            effectPackage <- expectRight (PreparedCodec.renderEffectPreparedGatePackageKernel fenced phase digest)
            effectPackage @?= pack effectFields
            PreparedCodec.readEffectPreparedGatePackageKernel effectPackage @?= Right (fenced, phase, digest)
            rejectEffect (pack (replaceAt 1 (encodedWord64 3) effectFields))
            rejectEffect (pack (replaceAt 11 "" effectFields))
            rejectEffect (pack (replaceAt 12 "" effectFields))
            rejectEffect (pack (replaceAt 12 (ByteString.singleton 255) effectFields))
            rejectEffect (pack (replaceAt 12 (ByteString.replicate 4097 97) effectFields))
            rejectEffect (pack (init effectFields))
            rejectEffect (effectPackage <> "tail")
            rejectEffect (pack (replaceAt 8 (encodedWord64 0) effectFields))
            transition <- expectRight (PreparedCodec.managedPhaseUnknown "a/λ" "running")
            PreparedCodec.managedPhaseCoordinates transition @?= Right (Just ("a/λ", "running"))
            managedPackage <- expectRight (PreparedCodec.renderEffectPreparedGatePackageKernel fenced transition digest)
            let managedBytes = TextEncoding.encodeUtf8 "PhaseEffectOutcomeUnknown/3/a/λrunning"
            managedPackage @?= pack (replaceAt 11 managedBytes effectFields)
            PreparedCodec.readEffectPreparedGatePackageKernel managedPackage @?= Right (fenced, transition, digest)
            rejectEffect (pack (replaceAt 11 (TextEncoding.encodeUtf8 "PhaseEffectOutcomeUnknown/03/a/λrunning") effectFields))
            let managedProposal = [(PreparedCodec.GateOperationKey "operation", transition, digest)]
            managedProposalBytes <- expectRight (PreparedCodec.renderEffectProposalsKernel managedProposal)
            managedProposalBytes @?= pack ["hostbootstrap/effect-proposals", encodedWord64 1, encodedWord64 1, "operation", managedBytes, "call-digest"]
            PreparedCodec.readEffectProposalsKernel managedProposalBytes @?= Right managedProposal
            let proposals =
                    [ (PreparedCodec.GateOperationKey "operation", phase, digest)
                    , (PreparedCodec.GateOperationKey "projection", PreparedCodec.GateUnknownPhase "EffectOutcomeUnknown", PreparedCodec.GateCallDigest "second-digest")
                    ]
                proposalFields = ["hostbootstrap/effect-proposals", encodedWord64 1, encodedWord64 2, "operation", "ReservationOutcomeUnknown", "call-digest", "projection", "EffectOutcomeUnknown", "second-digest"]
                rejectProposal bytes = case PreparedCodec.readEffectProposalsKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure "invalid effect proposal was accepted"
            proposalBytes <- expectRight (PreparedCodec.renderEffectProposalsKernel proposals)
            proposalBytes @?= pack proposalFields
            PreparedCodec.readEffectProposalsKernel proposalBytes @?= Right proposals
            rejectProposal (pack (replaceAt 1 (encodedWord64 2) proposalFields))
            rejectProposal (pack (replaceAt 2 (encodedWord64 0) proposalFields))
            rejectProposal (pack (replaceAt 2 (encodedWord64 257) proposalFields))
            rejectProposal (pack (replaceAt 6 "operation" proposalFields))
            rejectProposal (pack (replaceAt 8 "" proposalFields))
            rejectProposal (pack (replaceAt 8 (ByteString.singleton 255) proposalFields))
            rejectProposal (pack (replaceAt 8 "bad\tdigest" proposalFields))
            rejectProposal (pack (replaceAt 8 (ByteString.replicate 4097 97) proposalFields))
            rejectProposal (pack (init proposalFields))
            rejectProposal (proposalBytes <> "tail")
            rejectFence (pack (take 8 fencedFields ++ drop 9 fencedFields))
            rejectFence (pack (replaceAt 8 (ByteString.replicate 7 0) fencedFields))
            rejectFence (pack (replaceAt 8 (encodedWord64 0) fencedFields))
            rejectFence (pack (replaceAt 7 (encodedWord64 0) fencedFields))
            rejectFence (pack (replaceAt 9 (encodedWord64 0) fencedFields))
            rejectFence (pack (replaceAt 10 (encodedWord64 0) fencedFields))
            rejectFence (fenced <> "tail")
            absent <- expectRight (RootedCodec.renderReversePreparedGateEnvelopeKernel fenced Nothing)
            present <- expectRight (RootedCodec.renderReversePreparedGateEnvelopeKernel fenced (Just "prior-resource"))
            RootedCodec.readReversePreparedGateEnvelopeKernel absent @?= Right (fenced, Nothing)
            RootedCodec.readReversePreparedGateEnvelopeKernel present @?= Right (fenced, Just "prior-resource")
            let rejectEnvelope bytes = case RootedCodec.readReversePreparedGateEnvelopeKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure "invalid reverse gate envelope was accepted"
            rejectEnvelope (present <> "tail")
            rejectEnvelope (ByteString.take (ByteString.length present - 1) present)
            rejectEnvelope (pack ["wrong", fenced, frame "absent"])
            rejectEnvelope (pack ["hostbootstrap/reverse-prepared-gate/v1", unfenced, frame "absent"])
            rejectEnvelope (pack ["hostbootstrap/reverse-prepared-gate/v1", fenced, frame "unknown"])
            rejectEnvelope (pack ["hostbootstrap/reverse-prepared-gate/v1", fenced, frame "present" <> frame ""])
            rejectEnvelope (ByteString.replicate (6 * 1024 * 1024 + 1) 0)
            assertBool "an unfenced gate cannot be wrapped" (case RootedCodec.renderReversePreparedGateEnvelopeKernel unfenced Nothing of Left _ -> True; Right _ -> False)
            -- The recovery ask wraps one exact fenced gate; the answer is a closed, canonical record.
            observeEnvelope <- expectRight (RootedCodec.renderRecoveryObserveEnvelopeKernel fenced)
            RootedCodec.readRecoveryObserveEnvelopeKernel observeEnvelope @?= Right fenced
            let rejectObserve label bytes = case RootedCodec.readRecoveryObserveEnvelopeKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure ("an invalid recovery observe envelope was accepted: " <> label)
            rejectObserve "trailing" (observeEnvelope <> "tail")
            rejectObserve "truncated" (ByteString.take (ByteString.length observeEnvelope - 1) observeEnvelope)
            rejectObserve "foreign domain" (pack ["hostbootstrap/reverse-prepared-gate/v1", fenced])
            rejectObserve "unfenced gate" (pack ["hostbootstrap/recovery-observe/v1", unfenced])
            rejectObserve "extra field" (pack ["hostbootstrap/recovery-observe/v1", fenced, "extra"])
            assertBool "an unfenced gate cannot be asked to observe" (case RootedCodec.renderRecoveryObserveEnvelopeKernel unfenced of Left _ -> True; Right _ -> False)
            let observation result = RootedCodec.RootedRecoveryObservation "operation" 3 4 "vm-inspector" 2 result
                results = [RootedCodec.RootedRecoveryAbsent, RootedCodec.RootedRecoveryPresent "vm-1", RootedCodec.RootedRecoveryForeign "stranger", RootedCodec.RootedRecoveryInconclusive "may still land"]
            forM_ results $ \result -> do
                wire <- expectRight (RootedCodec.renderRootedRecoveryObservationKernel (observation result))
                RootedCodec.readRootedRecoveryObservationKernel wire @?= Right (observation result)
            absentWire <- expectRight (RootedCodec.renderRootedRecoveryObservationKernel (observation RootedCodec.RootedRecoveryAbsent))
            let recoveryFields tag detail = ["hostbootstrap/rooted-recovery-observation/v1", "operation", encodedWord64 3, encodedWord64 4, "vm-inspector", encodedWord64 2, tag, detail]
                rejectRecord label bytes = case RootedCodec.readRootedRecoveryObservationKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure ("an invalid recovery observation was accepted: " <> label)
            pack (recoveryFields "absent" "") @?= absentWire
            rejectRecord "trailing" (absentWire <> "tail")
            rejectRecord "foreign domain" (pack (replaceAt 0 "hostbootstrap/rooted-reverse-observation/v1" (recoveryFields "absent" "")))
            rejectRecord "missing field" (pack (take 7 (recoveryFields "absent" "")))
            rejectRecord "zero record version" (pack (replaceAt 2 (encodedWord64 0) (recoveryFields "absent" "")))
            rejectRecord "noncanonical attempt width" (pack (replaceAt 3 (ByteString.replicate 7 0) (recoveryFields "absent" "")))
            rejectRecord "detail on absence" (pack (recoveryFields "absent" "detail"))
            rejectRecord "empty presence identity" (pack (recoveryFields "present" ""))
            rejectRecord "unknown result" (pack (recoveryFields "maybe" "x"))
            rejectRecord "non-UTF-8 observer" (pack (replaceAt 4 (ByteString.singleton 255) (recoveryFields "absent" "")))
            assertBool
                "a zero revision cannot be rendered"
                (case RootedCodec.renderRootedRecoveryObservationKernel (RootedCodec.RootedRecoveryObservation "operation" 3 4 "vm-inspector" 0 RootedCodec.RootedRecoveryAbsent) of Left _ -> True; Right _ -> False)
            let admit = RootedCodec.admitRootedRecoveryObservationKernel
            admit "operation" 3 4 "vm-inspector" 2 (observation (RootedCodec.RootedRecoveryPresent "vm-1")) @?= Right (RootedCodec.RootedRecoveryPresent "vm-1")
            admit "other-operation" 3 4 "vm-inspector" 2 (observation RootedCodec.RootedRecoveryAbsent) @?= Left "the recovery observation names another operation"
            admit "operation" 9 4 "vm-inspector" 2 (observation RootedCodec.RootedRecoveryAbsent) @?= Left "the recovery observation answers another record version or attempt"
            admit "operation" 3 9 "vm-inspector" 2 (observation RootedCodec.RootedRecoveryAbsent) @?= Left "the recovery observation answers another record version or attempt"
            admit "operation" 3 4 "other-inspector" 2 (observation RootedCodec.RootedRecoveryAbsent) @?= Left "the recovery observation came from another observer or revision"
            admit "operation" 3 4 "vm-inspector" 3 (observation RootedCodec.RootedRecoveryAbsent) @?= Left "the recovery observation came from another observer or revision"
            -- The shipped act names exact plan coordinates and carries the frame's canonical config.
            let actRequest = RootedCodec.RecoveryObservationRequest "production" 7 "demo" "store" "digest" "vm-project-container-2" "project:container" 3 4 "vm-inspector" 2 "config bytes"
            act <- expectRight (RootedCodec.renderRecoveryObservationRequestKernel actRequest)
            RootedCodec.readRecoveryObservationRequestKernel act @?= Right actRequest
            RootedCodec.isRecoveryObservationRequestKernel act @?= True
            RootedCodec.isRecoveryObservationRequestKernel observeEnvelope @?= False
            RootedCodec.isRecoveryObservationRequestKernel "hostbootstrap/ownership/request/v1" @?= False
            let rejectAct label bytes = case RootedCodec.readRecoveryObservationRequestKernel bytes of
                    Left _ -> pure ()
                    Right _ -> assertFailure ("an invalid recovery observation act was accepted: " <> label)
            rejectAct "trailing" (act <> "tail")
            rejectAct "truncated" (ByteString.take (ByteString.length act - 1) act)
            rejectAct "foreign domain" (pack ["hostbootstrap/rooted-recovery-observation/v1", "production"])
            assertBool
                "an empty child config cannot be shipped"
                (case RootedCodec.renderRecoveryObservationRequestKernel (RootedCodec.RecoveryObservationRequest "production" 7 "demo" "store" "digest" "frame" "operation" 3 4 "vm-inspector" 2 "") of Left _ -> True; Right _ -> False)
            assertBool
                "a zero profile epoch cannot be shipped"
                (case RootedCodec.renderRecoveryObservationRequestKernel (RootedCodec.RecoveryObservationRequest "production" 0 "demo" "store" "digest" "frame" "operation" 3 4 "vm-inspector" 2 "config") of Left _ -> True; Right _ -> False)
            PreparedCodec.readPreparedGatePackagesKernel (PreparedCodec.renderPreparedGatePackagesKernel [fenced, fenced]) @?= Right [fenced, fenced]
            refuse (pack (replaceAt 0 "wrong" fencedFields)) "has the wrong gate package domain"
            refuse (pack (replaceAt 1 (encodedWord64 1) fencedFields)) "has the wrong gate package version"
            refuse (fenced <> "x") "has trailing gate package bytes"
            refuse (pack (replaceAt 7 (ByteString.replicate 7 0) fencedFields)) "has a noncanonical supersession generation width"
            refuse (pack (replaceAt 6 "" fencedFields)) "has an empty operation key"
            refuse (pack (replaceAt 6 (ByteString.singleton 255) fencedFields)) "has a operation key that is not valid UTF-8"
            PreparedCodec.readPreparedGatePackagesKernel (pack ["hostbootstrap/prepared-node-gates", encodedWord64 1, encodedWord64 2, fenced])
                @?= Left "prepared node gate package: does not carry the number of gate packages it declares"
            PreparedCodec.readPreparedGatePackagesKernel (list (replicate 257 "x"))
                @?= Left "prepared node gate package: carries more gate packages than one node may project"
            refuse (pack (replaceAt 6 (ByteString.replicate 4097 65) fencedFields)) "declares an oversized gate frame"
        , testCase "bare plan refuses absent Harness run and pins kubectl to its plan" $
            withSystemTempDirectory "hostbootstrap-bare-values" $ \directory -> do
                cfg <- expectRight (Bare.bareInit "bare" directory (Fixture.initArgsFor Context.HostOrchestrator) :: Either String (Bare.BareConfig ()))
                rooted <- withCanonicalProjectRoot directory directory $ \root ->
                    pure (Bare.bareStepPlan "bare" root cfg)
                case rooted of
                    Right (Left EmptyStepPlan) -> pure ()
                    _ -> assertFailure "bare plan accepted a config without a Harness run"
                forM_ ["", "x/../../..", Text.replicate 49 "a", "\x4e00"] $ \badRun -> do
                    rejected <- withCanonicalProjectRoot directory directory $ \root ->
                        pure (Bare.bareStepPlan "bare" root (Bare.bareWithRunForTesting badRun cfg))
                    case rejected of
                        Right (Left EmptyStepPlan) -> pure ()
                        _ -> assertFailure "bare plan accepted an invalid Harness run key"
                accepted <- withCanonicalProjectRoot directory directory $ \root ->
                    pure (canonicalProjectRootPath root, Bare.bareStepPlan "bare" root (Bare.bareWithRunForTesting "run-42" cfg))
                case accepted of
                    Right (rootPath, Right graph) -> do
                        let firstStep = NonEmpty.head (stepPlanSteps graph)
                        case stepProviderProbeDescriptions firstStep of
                            [DirectProviderProbe observed image] -> do
                                observed @?= rootPath
                                assertBool "the declared node image is not empty" (not (Text.null image))
                            _ -> assertFailure "the bare provider has no exact Direct description"
                    _ -> assertFailure "bare plan refused a valid Harness run key"
                changed <- withCanonicalProjectRoot directory directory $ \root ->
                    pure (Bare.bareStepPlan "bare" root (Bare.bareWithNodeImageForTesting "changed-image" (Bare.bareWithRunForTesting "run-42" cfg)))
                case changed of
                    Right (Right graph) -> case stepProviderProbeDescriptions (NonEmpty.head (stepPlanSteps graph)) of
                        [DirectProviderProbe _ image] -> image @?= "changed-image"
                        _ -> assertFailure "the changed bare provider has no Direct description"
                    _ -> assertFailure "the bare plan refused a changed provider image"
                case refuseForwardChildPlan cfg (ParentFrameId "parent") (ChildFrameId "child") localContext of
                    Left failure -> failure @?= "forward-child projection is unavailable"
                    Right _ -> assertFailure "the bare projector accepted a child"
                let plan = resolvePlan "bare" directory (fixtureHarnessProfile "run-test")
                    expected = ["--kubeconfig", clusterKubeconfigPath plan]
                Bare.bareKubectlArguments plan ["version", "-o", "json"] @?= expected <> ["version", "-o", "json"]
                Bare.bareKubectlArguments plan ["get", "nodes", "-o", "name"] @?= expected <> ["get", "nodes", "-o", "name"]
        , testCase "bare command output and loopback mapping use strict values" $ do
            successfulLine "probe" (Right (ExitSuccess, "", "")) @?= Right ""
            successfulLine "probe" (Right (ExitSuccess, "one\n", "")) @?= Right "one"
            forM_
                [ Right (ExitSuccess, "one\ntwo\n", "")
                , Right (ExitSuccess, "one", "")
                , Right (ExitSuccess, "one\n", "warning")
                , Right (ExitFailure 2, "one\n", "failure")
                ]
                $ \answer ->
                    case successfulLine "probe" answer of
                        Left _ -> pure ()
                        Right value -> assertFailure ("unexpected successful output: " <> value)
            parseLoopbackMapping "127.0.0.1:43123" @?= Right "43123"
            forM_ ["0.0.0.0:43123", "[::1]:43123", "127.0.0.1:", "127.0.0.1:4x"] $ \binding ->
                case parseLoopbackMapping binding of
                    Left _ -> pure ()
                    Right value -> assertFailure ("unexpected accepted binding: " <> value)
        , testCase "Production and exact Harness runs jointly finalize one static project definition" $
            Fixture.withFixtureInstalledProject $ \(project :: InstalledProjectIdentity projectId) ->
                withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \baseCodec ->
                    withFinalizedProjectSpec
                        baseCodec
                        fixtureServiceRegistry
                        (\_ _ -> Right jointFinalizationPlan)
                        Fixture.refusingForwardChildPlan
                        ( \productionSpec ->
                            withSystemTempDirectory "hostbootstrap-finalized-project-spec" $ \directory -> do
                                store <- expectRight =<< openProtectedStore (directory </> "production-store")
                                production <-
                                    withProductionRoot store project ProjectUp $ \productionRoot -> do
                                        opened <-
                                            withProductionLifecycleProfile
                                                (rootScopeAuthority (productionRootAuthority productionRoot))
                                                (productionActiveMode (productionRootModeLease productionRoot))
                                                (productionRootUnboundLease productionRoot)
                                                ( \profile ->
                                                    exerciseFinalizedSpec
                                                        profile
                                                        productionSpec
                                                        directory
                                                        ( Fixture.defaultProjectConfig
                                                            (installedProjectName project)
                                                            (Text.pack directory)
                                                            Context.HostOrchestrator
                                                        )
                                                )
                                        action <- expectRight opened
                                        Right <$> action
                                (productionDigest, productionSteps) <- expectRight production
                                rootedHarness <-
                                    withCanonicalProjectRoot directory directory $ \ownershipRoot ->
                                        runWithOwnedRun
                                            ( protectedProjectRunOwnership
                                                project
                                                ownershipRoot
                                                (SiblingDirectory directory)
                                                (DataParent (directory </> ".test_data"))
                                            )
                                            ( \owned ->
                                                withOwnedHarnessRoot owned $ \_store _project harnessRoot _closeControl -> do
                                                    let authority = harnessRootHarnessAuthority harnessRoot
                                                    opened <-
                                                        withHarnessLifecycleProfile
                                                            (rootScopeAuthority (harnessRootAuthority harnessRoot))
                                                            authority
                                                            (harnessRootRunId harnessRoot)
                                                            (harnessActiveMode (harnessRootModeLease harnessRoot))
                                                            (harnessRootUnboundLease harnessRoot)
                                                            ( \profile ->
                                                                withHarnessFinalizedProjectSpec
                                                                    (V.harnessConfigAuthority authority)
                                                                    productionSpec
                                                                    ( \harnessSpec ->
                                                                        exerciseFinalizedSpec
                                                                            profile
                                                                            harnessSpec
                                                                            directory
                                                                            ( Fixture.defaultProjectConfig
                                                                                (installedProjectName project)
                                                                                (Text.pack directory)
                                                                                Context.TestHarness
                                                                            )
                                                                    )
                                                            )
                                                    action <- expectRight opened
                                                    action
                                            )
                                harness <- expectRight rootedHarness
                                (harnessDigest, harnessSteps) <- case harness of
                                    Left reason -> assertFailure reason
                                    Right (summary, Nothing) -> pure summary
                                    Right (_, Just failure) -> assertFailure ("Harness finalization cleanup failed: " <> show failure)
                                let expectedSteps =
                                        [ (CoreStepIdentity ContextInitId, "first root step")
                                        , (CoreStepIdentity (EnsureToolId "ghc"), "second tool step")
                                        ]
                                productionSteps @?= expectedSteps
                                harnessSteps @?= expectedSteps
                                productionSteps @?= harnessSteps
                                assertBool
                                    "Production and Harness codec families receive distinct final specification digests"
                                    (productionDigest /= harnessDigest)
                        )
        , testCase "the draft builder receives the exact root and validated value" $
            withFoundation $ \_codec profile root config -> do
                let expectedRoot = canonicalProjectRootPath root
                    expectedConfig = validatedConfigValue config
                    build seenRoot seenConfig
                        | canonicalProjectRootPath seenRoot /= expectedRoot = Left EmptyStepPlan
                        | seenConfig /= expectedConfig = Left EmptyStepPlan
                        | otherwise = Right singletonPlan
                drafts <- expectRight (planDraftsFromValidatedBuilder root config build)
                expectPlanAccepted (withProjectPlan profile root config drafts (const ()))
        , testCase "effect preflight is bound to the admitted node" $
            withFoundation $ \_codec profile root config -> do
                calls <- newIORef (0 :: Int)
                let host = HostConfig (Substrate LinuxCpu Amd64) Map.empty
                    action _ = modifyIORef' calls (+ 1) >> pure StepChanged
                    base = contextInitStep "context" (StepFrame "host" "Host") action
                    describe (HostConfig (Substrate LinuxCpu Amd64) _) keys =
                        Right [(key, "EffectOutcomeUnknown", "exact-digest") | key <- NonEmpty.toList keys]
                    describe _ _ = Left "runtime backend evidence is unavailable"
                    plain = expectStepPlan [base]
                    valid = expectStepPlan [declaresEffectPreflight describe base]
                    foreignPlan = expectStepPlan [declaresEffectPreflight (\_ _ -> Right [("other", "EffectOutcomeUnknown", "exact-digest")]) base]
                    malformed = expectStepPlan [declaresEffectPreflight (\_ _ -> Right [("core:context-init", "EffectOutcomeUnknown", "")]) base]
                plainSnapshot <- snapshotFor profile root config plain
                validSnapshot <- snapshotFor profile root config valid
                stablePlanSnapshotBytes plainSnapshot @?= stablePlanSnapshotBytes validSnapshot
                withAdmittedProjectPlan profile root config plain $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [node] -> case TestLifecyclePlan.preflightPlannedStepKernel node host of
                            Left failure -> failure @?= "planned effect preflight: declaration is missing"
                            Right _ -> assertFailure "a missing preflight was admitted"
                        _ -> assertFailure "expected one planned node"
                withAdmittedProjectPlan profile root config foreignPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [node] -> case TestLifecyclePlan.preflightPlannedStepKernel node host of
                            Left failure -> failure @?= "planned effect preflight: operations differ from the admitted node"
                            Right _ -> assertFailure "a foreign operation was admitted"
                        _ -> assertFailure "expected one planned node"
                withAdmittedProjectPlan profile root config malformed $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [node] -> case TestLifecyclePlan.preflightPlannedStepKernel node host of
                            Left _ -> pure ()
                            Right _ -> assertFailure "a malformed effect was admitted"
                        _ -> assertFailure "expected one planned node"
                withAdmittedProjectPlan profile root config valid $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [node] -> do
                            let otherHost = HostConfig (Substrate LinuxCpu Arm64) Map.empty
                            case TestLifecyclePlan.preflightPlannedStepKernel node otherHost of
                                Left failure -> failure @?= "runtime backend evidence is unavailable"
                                Right _ -> assertFailure "preflight accepted unavailable runtime evidence"
                            proposal <- expectRight (TestLifecyclePlan.preflightPlannedStepKernel node host)
                            TestLifecyclePlan.withPlannedEffectProposalKernel proposal $ \operation frame wire -> do
                                (operation, frame) @?= ("core:context-init", "host")
                                PreparedCodec.readEffectProposalsKernel wire
                                    @?= Right
                                        [(PreparedCodec.GateOperationKey "core:context-init", PreparedCodec.GateUnknownPhase "EffectOutcomeUnknown", PreparedCodec.GateCallDigest "exact-digest")]
                        _ -> assertFailure "expected one planned node"
                readIORef calls >>= (@?= 0)
        , testCase "fresh admission accepts the same authoritative graph deterministically" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config singletonPlan
                first <-
                    expectRight $
                        withProjectPlan profile root config drafts (stablePlanSnapshotBytes . renderSnapshot)
                second <-
                    expectRight $
                        withProjectPlan profile root config drafts (stablePlanSnapshotBytes . renderSnapshot)
                first @?= second
        , testCase "an authenticated config edge jointly admits the exact child plan and authority" $
            withSnapshotPlan singletonPlan $
                \store project rootAuthority _unbound spec root parentConfig _parentDrafts parentPlan -> do
                    let codec = finalizedProjectCodec spec
                        payload =
                            renderScopedProjectConfigBytes
                                codec
                                (validatedConfigValue parentConfig)
                        planDigest = stablePlanSnapshotDigest (renderSnapshot parentPlan)
                        input =
                            HandoffBindingInput
                                { requestedSpecDigest = validatedConfigSpecDigest parentConfig
                                , requestedPayloadKind = NarrowedProjectConfig
                                , requestedPlanRevision = planDigest
                                , requestedParentLineage = []
                                , requestedParentFrame = "parent-frame"
                                , requestedChildFrame = "host"
                                , requestedChildConfigDigest = childConfigDigest payload
                                , requestedPhase = "execute"
                                }
                    signingKey <-
                        expectRight
                            (projectSigningKeyFromBytes (ByteString.replicate 32 201))
                    brokered <-
                        withRootBroker
                            (productionHandoffScope project)
                            store
                            signingKey
                            rootAuthority
                            ( \broker -> do
                                (relay, token) <- expectRight =<< registerHandoffEdge broker input
                                offer <- expectRight (mkHandoffOffer relay payload token)
                                challenge <- freshChallenge
                                grant <- expectRight =<< grantHandoff broker offer challenge
                                handoff <-
                                    expectRight
                                        ( verifyHandoff
                                            (rootBrokerVerificationKey broker)
                                            (handoffOfferWire offer)
                                            (relayBinding relay)
                                            challenge
                                            grant
                                        )
                                authenticated <- expectRight (verifiedConfigPayload handoff)
                                configAdmission <-
                                    withAuthenticatedConfigWire codec authenticated $ \wire childConfig -> do
                                        childDrafts <- expectRight (projectPlanDrafts spec root childConfig)
                                        refined <-
                                            expectRight
                                                ( withVerifiedConfigHandoff
                                                    ProjectUp
                                                    handoff
                                                    wire
                                                    childConfig
                                                    ( \configHandoff ->
                                                        withChildProjectPlan
                                                            ProjectUp
                                                            "host"
                                                            configHandoff
                                                            wire
                                                            childConfig
                                                            childDrafts
                                                            ( \authority childPlan _digestBinding ->
                                                                ( childPlanAuthorityBinding authority
                                                                , stablePlanSnapshotDigest (renderSnapshot childPlan)
                                                                , projectPlanProjectName childPlan
                                                                , projectPlanProfileName childPlan
                                                                )
                                                            )
                                                    )
                                                )
                                        expectRight refined
                                observed <- expectRight configAdmission
                                handoffScope (relayBinding relay) @?= "Production"
                                pure
                                    ( observed
                                    , (relayBinding relay, planDigest, installedProjectName project, "production")
                                    )
                            )
                    (observed, expected) <- expectRight brokered
                    observed @?= expected
        , testCase "child admission refuses a running frame other than the signed child frame" $
            withSnapshotPlan singletonPlan $
                \store project rootAuthority _unbound spec root parentConfig _parentDrafts parentPlan -> do
                    let codec = finalizedProjectCodec spec
                        payload =
                            renderScopedProjectConfigBytes
                                codec
                                (validatedConfigValue parentConfig)
                        planDigest = stablePlanSnapshotDigest (renderSnapshot parentPlan)
                        input =
                            HandoffBindingInput
                                { requestedSpecDigest = validatedConfigSpecDigest parentConfig
                                , requestedPayloadKind = NarrowedProjectConfig
                                , requestedPlanRevision = planDigest
                                , requestedParentLineage = []
                                , requestedParentFrame = "parent-frame"
                                , requestedChildFrame = "host"
                                , requestedChildConfigDigest = childConfigDigest payload
                                , requestedPhase = "execute"
                                }
                    signingKey <-
                        expectRight
                            (projectSigningKeyFromBytes (ByteString.replicate 32 201))
                    brokered <-
                        withRootBroker
                            (productionHandoffScope project)
                            store
                            signingKey
                            rootAuthority
                            ( \broker -> do
                                (relay, token) <- expectRight =<< registerHandoffEdge broker input
                                offer <- expectRight (mkHandoffOffer relay payload token)
                                challenge <- freshChallenge
                                grant <- expectRight =<< grantHandoff broker offer challenge
                                handoff <-
                                    expectRight
                                        ( verifyHandoff
                                            (rootBrokerVerificationKey broker)
                                            (handoffOfferWire offer)
                                            (relayBinding relay)
                                            challenge
                                            grant
                                        )
                                authenticated <- expectRight (verifiedConfigPayload handoff)
                                configAdmission <-
                                    withAuthenticatedConfigWire codec authenticated $ \wire childConfig -> do
                                        childDrafts <- expectRight (projectPlanDrafts spec root childConfig)
                                        refined <-
                                            expectRight
                                                ( withVerifiedConfigHandoff
                                                    ProjectUp
                                                    handoff
                                                    wire
                                                    childConfig
                                                    ( \configHandoff ->
                                                        withChildProjectPlan
                                                            ProjectUp
                                                            "other-frame"
                                                            configHandoff
                                                            wire
                                                            childConfig
                                                            childDrafts
                                                            ( \authority childPlan _digestBinding ->
                                                                ( childPlanAuthorityBinding authority
                                                                , stablePlanSnapshotDigest (renderSnapshot childPlan)
                                                                , projectPlanProjectName childPlan
                                                                , projectPlanProfileName childPlan
                                                                )
                                                            )
                                                    )
                                                )
                                        pure refined
                                observed <- expectRight configAdmission
                                handoffScope (relayBinding relay) @?= "Production"
                                pure
                                    ( observed
                                    , (relayBinding relay, planDigest, installedProjectName project, "production" :: Text.Text)
                                    )
                            )
                    (observed, _expected) <- expectRight brokered
                    observed @?= Left (AuthorityMalformedBinding "child plan admission: running frame other-frame differs from authenticated child frame host")
        , testCase "child admission refuses a signed revision other than the stable child plan digest" $
            withSnapshotPlan singletonPlan $
                \store project rootAuthority _unbound spec root parentConfig _parentDrafts parentPlan -> do
                    let codec = finalizedProjectCodec spec
                        payload = renderScopedProjectConfigBytes codec (validatedConfigValue parentConfig)
                        parentPlanDigest = stablePlanSnapshotDigest (renderSnapshot parentPlan)
                        input =
                            HandoffBindingInput
                                { requestedSpecDigest = validatedConfigSpecDigest parentConfig
                                , requestedPayloadKind = NarrowedProjectConfig
                                , requestedPlanRevision = parentPlanDigest
                                , requestedParentLineage = []
                                , requestedParentFrame = "parent-frame"
                                , requestedChildFrame = "host"
                                , requestedChildConfigDigest = childConfigDigest payload
                                , requestedPhase = "execute"
                                }
                    signingKey <-
                        expectRight
                            (projectSigningKeyFromBytes (ByteString.replicate 32 202))
                    brokered <- withRootBroker (productionHandoffScope project) store signingKey rootAuthority $ \broker -> do
                        let admitRevision revision = do
                                callbacks <- newIORef (0 :: Int)
                                (relay, token) <-
                                    expectRight
                                        =<< registerHandoffEdge
                                            broker
                                            input{requestedPlanRevision = revision}
                                offer <- expectRight (mkHandoffOffer relay payload token)
                                challenge <- freshChallenge
                                grant <- expectRight =<< grantHandoff broker offer challenge
                                handoff <-
                                    expectRight
                                        ( verifyHandoff
                                            (rootBrokerVerificationKey broker)
                                            (handoffOfferWire offer)
                                            (relayBinding relay)
                                            challenge
                                            grant
                                        )
                                authenticated <- expectRight (verifiedConfigPayload handoff)
                                configAdmission <- withAuthenticatedConfigWire codec authenticated $ \wire childConfig -> do
                                    childDrafts <- expectRight (projectPlanDrafts spec root childConfig)
                                    refined <-
                                        expectRight
                                            ( withVerifiedConfigHandoff ProjectUp handoff wire childConfig $ \configHandoff ->
                                                withChildProjectPlan ProjectUp "host" configHandoff wire childConfig childDrafts $
                                                    \authority childPlan _digestBinding -> do
                                                        modifyIORef' callbacks (+ 1)
                                                        pure
                                                            ( childPlanAuthorityBinding authority
                                                            , stablePlanSnapshotDigest (renderSnapshot childPlan)
                                                            , projectPlanProjectName childPlan
                                                            , projectPlanProfileName childPlan
                                                            )
                                            )
                                    -- Execute every returned observer, including an unexpected Right.
                                    case refined of
                                        Left failure -> pure (Left failure)
                                        Right action -> Right <$> action
                                outcome <- expectRight configAdmission
                                count <- readIORef callbacks
                                pure (outcome, count, relayBinding relay)
                        (matching, matchingCalls, matchingBinding) <- admitRevision parentPlanDigest
                        observed@(_, actualChildDigest, _, _) <- expectRight matching
                        observed @?= (matchingBinding, parentPlanDigest, installedProjectName project, "production")
                        matchingCalls @?= 1
                        (refused, refusedCalls, refusedBinding) <- admitRevision "signed-but-not-the-child-plan"
                        let signedRevision = handoffPlanRevision refusedBinding
                            expected =
                                AuthorityMalformedBinding
                                    ( "child plan admission failed: "
                                        <> Text.pack
                                            (show (PlanHandoffEvidenceMismatch "stable plan digest" signedRevision actualChildDigest))
                                    )
                        assertBool
                            "the actual signed revision differs from the matching admitted child digest"
                            (signedRevision /= actualChildDigest)
                        refused @?= Left expected
                        refusedCalls @?= 0
                    _ <- expectRight brokered
                    pure ()
        , testCase "an owned Harness config edge admits the exact run profile and child authority" $
            Fixture.withFixtureInstalledProject $ \(project :: InstalledProjectIdentity projectId) ->
                withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \baseCodec ->
                    withFinalizedProjectSpec
                        baseCodec
                        fixtureServiceRegistry
                        (\_ _ -> Right singletonPlan)
                        Fixture.refusingForwardChildPlan
                        $ \productionSpec ->
                            withSystemTempDirectory "hostbootstrap-harness-child-plan" $ \directory -> do
                                rooted <- withCanonicalProjectRoot directory directory $ \ownershipRoot ->
                                    runWithOwnedRun
                                        (protectedProjectRunOwnership project ownershipRoot (SiblingDirectory directory) (DataParent (directory </> ".test_data")))
                                        $ \owned -> withOwnedHarnessRoot owned $ \store ownedProject harnessRoot _closeControl -> do
                                            let harnessAuthority = harnessRootHarnessAuthority harnessRoot
                                                actualRun = V.harnessRunName harnessAuthority
                                                expectedProject = installedProjectName ownedProject
                                            opened <- withHarnessLifecycleProfile
                                                (rootScopeAuthority (harnessRootAuthority harnessRoot))
                                                harnessAuthority
                                                (harnessRootRunId harnessRoot)
                                                (harnessActiveMode (harnessRootModeLease harnessRoot))
                                                (harnessRootUnboundLease harnessRoot)
                                                $ \profile ->
                                                    withHarnessFinalizedProjectSpec
                                                        (V.harnessConfigAuthority harnessAuthority)
                                                        productionSpec
                                                        $ \spec -> do
                                                            let codec = finalizedProjectCodec spec
                                                                value =
                                                                    Fixture.defaultProjectConfig
                                                                        expectedProject
                                                                        (Text.pack directory)
                                                                        Context.TestHarness
                                                            rootedPlan <- withCanonicalProjectRoot
                                                                (directory </> "fixture.dhall")
                                                                directory
                                                                $ \root -> do
                                                                    validated <- withValidatedConfig codec value $ \_parentWire parentConfig -> do
                                                                        validatedConfigSpecDigest parentConfig @?= projectCodecSpecDigest codec
                                                                        drafts <- expectRight (projectPlanDrafts spec root parentConfig)
                                                                        action <-
                                                                            expectRight
                                                                                ( withProjectPlan profile root parentConfig drafts $ \parentPlan -> do
                                                                                    let planDigest = stablePlanSnapshotDigest (renderSnapshot parentPlan)
                                                                                        payload = renderScopedProjectConfigBytes codec value
                                                                                        input =
                                                                                            HandoffBindingInput
                                                                                                { requestedSpecDigest = validatedConfigSpecDigest parentConfig
                                                                                                , requestedPayloadKind = NarrowedProjectConfig
                                                                                                , requestedPlanRevision = planDigest
                                                                                                , requestedParentLineage = []
                                                                                                , requestedParentFrame = "parent-frame"
                                                                                                , requestedChildFrame = "host"
                                                                                                , requestedChildConfigDigest = childConfigDigest payload
                                                                                                , requestedPhase = "execute"
                                                                                                }
                                                                                    signingKey <-
                                                                                        expectRight
                                                                                            (projectSigningKeyFromBytes (ByteString.replicate 32 203))
                                                                                    brokered <- withRootBroker
                                                                                        (harnessHandoffScope ownedProject harnessAuthority)
                                                                                        store
                                                                                        signingKey
                                                                                        (harnessRootAuthority harnessRoot)
                                                                                        $ \broker -> do
                                                                                            (relay, token) <- expectRight =<< registerHandoffEdge broker input
                                                                                            offer <- expectRight (mkHandoffOffer relay payload token)
                                                                                            challenge <- freshChallenge
                                                                                            grant <- expectRight =<< grantHandoff broker offer challenge
                                                                                            handoff <-
                                                                                                expectRight
                                                                                                    ( verifyHandoff
                                                                                                        (rootBrokerVerificationKey broker)
                                                                                                        (handoffOfferWire offer)
                                                                                                        (relayBinding relay)
                                                                                                        challenge
                                                                                                        grant
                                                                                                    )
                                                                                            authenticated <- expectRight (verifiedConfigPayload handoff)
                                                                                            configAdmission <- withAuthenticatedConfigWire codec authenticated $ \wire childConfig -> do
                                                                                                childDrafts <- expectRight (projectPlanDrafts spec root childConfig)
                                                                                                refined <-
                                                                                                    expectRight
                                                                                                        ( withVerifiedConfigHandoff ProjectUp handoff wire childConfig $ \configHandoff ->
                                                                                                            withChildProjectPlan ProjectUp "host" configHandoff wire childConfig childDrafts $
                                                                                                                \authority childPlan _digestBinding ->
                                                                                                                    ( childPlanAuthorityBinding authority
                                                                                                                    , stablePlanSnapshotDigest (renderSnapshot childPlan)
                                                                                                                    , projectPlanProjectName childPlan
                                                                                                                    , projectPlanProfileName childPlan
                                                                                                                    )
                                                                                                        )
                                                                                                expectRight refined
                                                                                            observed <- expectRight configAdmission
                                                                                            handoffScope (relayBinding relay) @?= "Harness " <> actualRun
                                                                                            handoffInstalledProject (relayBinding relay) @?= expectedProject
                                                                                            pure (observed, (relayBinding relay, planDigest, expectedProject, "harness:" <> actualRun))
                                                                                    (observed@(_, childDigest, childProject, childProfile), expected) <- expectRight brokered
                                                                                    observed @?= expected
                                                                                    pure (childProject, childProfile, actualRun, childDigest, planDigest)
                                                                                )
                                                                        action
                                                                    expectRight validated
                                                            expectRight rootedPlan
                                            action <- expectRight opened
                                            action
                                ownership <- expectRight rooted
                                case ownership of
                                    Left reason -> assertFailure ("Harness acquisition failed: " <> reason)
                                    Right ((childProject, childProfile, actualRun, childDigest, expectedDigest), Nothing) -> do
                                        childProject @?= installedProjectName project
                                        childProfile @?= "harness:" <> actualRun
                                        childDigest @?= expectedDigest
                                        assertBool "the real owned run name is nonempty" (not (Text.null actualRun))
                                    Right (_, Just failure) ->
                                        assertFailure
                                            ("Harness child-plan cleanup failed: " <> show failure)
        , testCase "admission rejects drafts stamped by another canonical root" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config singletonPlan
                withSystemTempDirectory "hostbootstrap-project-plan-other-root" $ \otherRootPath -> do
                    rooted <-
                        withCanonicalProjectRoot
                            (otherRootPath </> "fixture.dhall")
                            otherRootPath
                            ( \otherRoot ->
                                pure
                                    ( canonicalProjectRootPath otherRoot
                                    , withProjectPlan
                                        profile
                                        otherRoot
                                        config
                                        drafts
                                        (const ())
                                    )
                            )
                    (expectedRoot, outcome) <- either (fail . show) pure rooted
                    case outcome of
                        Left (PlanDraftRootMismatch expected observed) -> do
                            expected @?= expectedRoot
                            observed @?= canonicalProjectRootPath root
                        other -> assertFailure ("expected a root mismatch, got " <> show other)
        , testCase "admission rejects drafts from another validated config identity" $
            withFoundation $ \codec profile root config -> do
                drafts <- draftsFor root config singletonPlan
                let replacement =
                        Fixture.defaultProjectConfig
                            "different-project"
                            "/different-root"
                            Context.HostOrchestrator
                validated <-
                    withValidatedConfig codec replacement $ \_wire otherConfig ->
                        pure
                            ( validatedConfigDigest otherConfig
                            , withProjectPlan profile root otherConfig drafts (const ())
                            )
                (admittedConfigDigest, outcome) <- either fail pure validated
                outcome
                    @?= Left
                        ( PlanDraftConfigurationMismatch
                            admittedConfigDigest
                            (validatedConfigDigest config)
                        )
        , testCase "admission revalidates duplicate node and resource identities" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config singletonPlan
                let outcome = withProjectPlan profile root config (drafts <> drafts) (const ())
                outcome
                    @?= Left
                        ( InvalidProjectPlan
                            (DuplicateStepIdentities [CoreStepIdentity ContextInitId])
                        )
        , testCase "admission rejects a frame whose parent has no descent" $
            withFoundation $ \_codec profile root config -> do
                hostDrafts <- draftsFor root config singletonPlan
                guestDrafts <- draftsFor root config guestOnlyPlan
                withProjectPlan profile root config (hostDrafts <> guestDrafts) (const ())
                    @?= Left (InvalidProjectPlan (MissingFrameDescent "host"))
        , testCase "admission rejects conflicting declarations for one frame identity" $
            withFoundation $ \_codec profile root config -> do
                hostDrafts <- draftsFor root config singletonPlan
                relabelledDrafts <- draftsFor root config relabelledHostPlan
                withProjectPlan profile root config (hostDrafts <> relabelledDrafts) (const ())
                    @?= Left
                        ( InvalidProjectPlan
                            (ConflictingFrameLabels "host" ["Host", "Relabelled host"])
                        )
        , testCase "admission rejects normal work placed after a handoff suffix" $
            withFoundation $ \_codec profile root config -> do
                handoffDrafts <- draftsFor root config hostWithPostHandoffPlan
                guestDrafts <- draftsFor root config guestOnlyPlan
                withProjectPlan profile root config (handoffDrafts <> guestDrafts) (const ())
                    @?= Left (InvalidProjectPlan (PostHandoffBeforeDescentComplete 3))
        , testCase "forward is non-empty and preserves exact admitted dependency order" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config topologyFixturePlan $ \plan -> do
                    let projected = forward plan
                        nodes = NonEmpty.toList projected
                    NonEmpty.length projected @?= 2
                    map (Text.pack . operationKeyText . plannedStepOperationKey) nodes
                        @?= ["core:context-init", "core:ensure-ghc"]
                    map plannedStepFrameId nodes @?= ["host", "guest"]
                    map
                        ( map
                            (\(operation, frame) -> (Text.pack (operationKeyText operation), frame))
                            . plannedStepDependencyOperations
                        )
                        nodes
                        @?= [[], [("core:context-init", "host")]]
        , testCase "the closed resource relation projects all six admitted families" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, dockerNode, objectStoreNode, registryNode, clusterNode] -> do
                            sequence
                                [ withPlannedResourceOfKind
                                    plan
                                    ProviderResourceKind
                                    (plannedStepOperationKey providerNode)
                                    plannedResourceKey
                                , withPlannedResourceOfKind
                                    plan
                                    DurableShareResourceKind
                                    (plannedStepOperationKey shareNode)
                                    plannedResourceKey
                                , withPlannedResourceOfKind
                                    plan
                                    DockerResourceKind
                                    (plannedStepOperationKey dockerNode)
                                    plannedResourceKey
                                , withPlannedResourceOfKind
                                    plan
                                    ObjectStoreResourceKind
                                    (plannedStepOperationKey objectStoreNode)
                                    plannedResourceKey
                                , withPlannedResourceOfKind
                                    plan
                                    RegistryResourceKind
                                    (plannedStepOperationKey registryNode)
                                    plannedResourceKey
                                , withPlannedResourceOfKind
                                    plan
                                    ClusterResourceKind
                                    (plannedStepOperationKey clusterNode)
                                    plannedResourceKey
                                ]
                                @?= Right
                                    [ "core:deploy-vm"
                                    , "core:copy-source"
                                    , "core:ensure-docker"
                                    , "project:deploy-object-store"
                                    , "project:deploy-registry"
                                    , "core:deploy-kind"
                                    ]
                            withPlannedResourceOfKind plan ObjectStoreResourceKind (plannedStepOperationKey providerNode) (const ())
                                @?= Left (PlanResourceKindMismatch "core:deploy-vm" "object store")
                        other -> assertFailure ("expected six resource nodes, got " <> show (length other))
        , testCase "root resource prerequisites retain only the admitted ordered resource prefix" $
            withFoundation $ \_codec profile root config -> do
                let project plan node =
                        fmap
                            (map (\(key, frame) -> (Text.pack (operationKeyText key), frame)))
                            (TestLifecyclePlan.plannedResourceDependencyFramesKernel plan node)
                withAdmittedProjectPlan profile root config topologyFixturePlan $ \plan ->
                    map (project plan) (NonEmpty.toList (forward plan)) @?= [Right [], Right []]
                withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_provider, share, _docker, _objectStore, _registry, cluster] -> do
                            project plan share @?= Right [("core:deploy-vm", "host")]
                            project plan cluster
                                @?= Right
                                    [ ("core:deploy-vm", "host")
                                    , ("core:copy-source", "host")
                                    , ("core:ensure-docker", "host")
                                    , ("project:deploy-object-store", "host")
                                    , ("project:deploy-registry", "host")
                                    ]
                        other -> assertFailure ("expected six resource nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config topologyFixturePlan $ \plan ->
                    withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \foreignPlan -> do
                        let foreignNode = NonEmpty.head (forward foreignPlan)
                            expectedDigest = stablePlanSnapshotDigest (renderSnapshot plan)
                            foreignDigest = stablePlanSnapshotDigest (renderSnapshot foreignPlan)
                        assertBool "the independently admitted plans differ" (expectedDigest /= foreignDigest)
                        TestLifecyclePlan.plannedResourceDependencyFramesKernel plan (unsafeCoerce foreignNode)
                            @?= Left (PlanResourceBindingMismatch "resource prerequisite plan" expectedDigest foreignDigest)
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    withAdmittedProjectPlan profile root config unprojectedResourcePlan $ \foreignPlan -> do
                        let node = NonEmpty.last (forward plan)
                            foreignNode = NonEmpty.last (forward foreignPlan)
                            expectedDigest = stablePlanSnapshotDigest (renderSnapshot plan)
                            foreignDigest = stablePlanSnapshotDigest (renderSnapshot foreignPlan)
                        plannedStepOperationKey node @?= plannedStepOperationKey foreignNode
                        plannedStepDependencyOperations node @?= plannedStepDependencyOperations foreignNode
                        assertBool "the declared synthetic operation changes the admitted plan" (expectedDigest /= foreignDigest)
                        TestLifecyclePlan.plannedResourceDependencyFramesKernel plan (unsafeCoerce foreignNode)
                            @?= Left (PlanResourceBindingMismatch "resource prerequisite plan" expectedDigest foreignDigest)
        , testCase "root probe identity does not attest an opaque step callback" $
            withFoundation $ \_codec profile root config -> do
                let frame = StepFrame "host" "Host"
                    planFor outcome = expectStepPlan [deployVMStep "provider" frame (const (pure outcome))]
                    probe plan = do
                        let node = NonEmpty.head (forward plan)
                        (identity, _) <- TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan node "core:deploy-vm"
                        pure (TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity)
                withAdmittedProjectPlan profile root config (planFor StepChanged) $ \first ->
                    withAdmittedProjectPlan profile root config (planFor StepUnchanged) $ \second -> do
                        stablePlanSnapshotDigest (renderSnapshot first) @?= stablePlanSnapshotDigest (renderSnapshot second)
                        probe first @?= probe second
        , testCase "provider probe descriptions are bound to the admitted plan" $
            withFoundation $ \_codec profile root config -> do
                let frame = StepFrame "host" "Host"
                    planFor image = expectStepPlan [declaresProviderProbe (DirectProviderProbe (canonicalProjectRootPath root) image) (deployVMStep "provider" frame (const (pure StepChanged)))]
                withAdmittedProjectPlan profile root config (planFor "image-a") $ \first ->
                    withAdmittedProjectPlan profile root config (planFor "image-b") $ \second -> do
                        let firstDigest = stablePlanSnapshotDigest (renderSnapshot first)
                            secondDigest = stablePlanSnapshotDigest (renderSnapshot second)
                            snapshot = renderSnapshot first
                        assertBool "provider target changes the snapshot digest" (firstDigest /= secondDigest)
                        admitted <- expectRight (TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest snapshot) firstDigest (Just (stablePlanSnapshotConfigDigest snapshot)) (Just (stablePlanSnapshotBytes snapshot)))
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanResourceMembersKernel admitted)
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanRecoveryFramesKernel admitted)
                        (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel first (NonEmpty.head (forward first)) "core:deploy-vm")
                        (foreignIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel second (NonEmpty.head (forward second)) "core:deploy-vm")
                        TestLifecyclePlan.withRootProviderProbeDescriptionKernel first identity id @?= Right (DirectProviderProbe (canonicalProjectRootPath root) "image-a")
                        TestLifecyclePlan.withRootProviderProbeDescriptionKernel first foreignIdentity id @?= Left (PlanResourceBindingMismatch "provider root probe plan" firstDigest secondDigest)
                let wrongRoot = canonicalProjectRootPath root </> "other"
                    mismatched = expectStepPlan [declaresProviderProbe (DirectProviderProbe wrongRoot "image") (deployVMStep "provider" frame (const (pure StepChanged)))]
                drafts <- draftsFor root config mismatched
                case withProjectPlan profile root config drafts (const ()) of
                    Left (PlanResourceBindingMismatch "direct provider probe root" _ _) -> pure ()
                    other -> assertFailure ("expected a direct provider root mismatch, got " <> show other)
        , testCase "a provider placed in its immediate child is probed at its owning step's frame" $
            withFoundation $ \_codec profile root config -> do
                let description = DirectProviderProbe (canonicalProjectRootPath root) "image"
                    plan =
                        expectStepPlan
                            [ descendsVia localContext $
                                declaresProviderResource providerResourceAtImmediateChild $
                                    declaresProviderProbe description $
                                        deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))
                            , ensureStep "guest" "guest" (StepFrame "guest" "Guest") (const (pure StepChanged))
                            ]
                withAdmittedProjectPlan profile root config plan $ \admitted -> do
                    let provider = NonEmpty.head (forward admitted)
                    withPlannedResourceOfKind admitted ProviderResourceKind (plannedStepOperationKey provider) plannedResourceFrame
                        @?= Right "guest"
                    (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel admitted provider "core:deploy-vm")
                    let (_, frame, _, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                    frame @?= "host"
                    TestLifecyclePlan.withRootProviderProbeDescriptionKernel admitted identity id @?= Right description
        , testCase "provider probe declarations reject malformed and duplicate descriptions" $ do
            let frame = StepFrame "host" "Host"
                provider = deployVMStep "provider" frame (const (pure StepChanged))
                invalidDescriptions =
                    [ DirectProviderProbe "relative" "image"
                    , DirectProviderProbe "/root" ""
                    , IncusProviderProbe "instance" "image" "guard" "/state" 0 "2GiB" "4GiB"
                    , LimaProviderProbe "instance" 2 "2GiB" "4GiB" "/host" "relative"
                    ]
                duplicate = declaresProviderProbe (DirectProviderProbe "/root" "image") (declaresProviderProbe (DirectProviderProbe "/root" "image") provider)
                unrelated = declaresProviderProbe (DirectProviderProbe "/root" "image") (contextInitStep "context" frame (const (pure StepChanged)))
            forM_ invalidDescriptions $ \description ->
                case mkStepPlan [declaresProviderProbe description provider] of
                    Left (InvalidProviderProbeDescription _) -> pure ()
                    _ -> assertFailure "malformed provider description was accepted"
            case mkStepPlan [duplicate] of
                Left (DuplicateProviderProbeDescription _ 2) -> pure ()
                _ -> assertFailure "duplicate provider descriptions were accepted"
            case mkStepPlan [unrelated] of
                Left (ProviderProbeWithoutResource _) -> pure ()
                _ -> assertFailure "provider description on an unrelated step was accepted"
        , testCase "share probe descriptions bind the exact admitted share" $
            withFoundation $ \_codec profile root config -> do
                let frame = StepFrame "host" "Host"
                    share target = declaresShareProbe (ShareProbeDescription (canonicalProjectRootPath root) target) (copySourceStep "share" frame (const (pure StepChanged)))
                    planFor target = expectStepPlan [deployVMStep "provider" frame (const (pure StepChanged)), share target]
                withAdmittedProjectPlan profile root config (planFor "/guest-a") $ \first ->
                    withAdmittedProjectPlan profile root config (planFor "/guest-b") $ \second -> do
                        let snapshot = renderSnapshot first
                            firstDigest = stablePlanSnapshotDigest snapshot
                            secondDigest = stablePlanSnapshotDigest (renderSnapshot second)
                        assertBool "the share target changes the plan digest" (firstDigest /= secondDigest)
                        admitted <- expectRight (TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest snapshot) firstDigest (Just (stablePlanSnapshotConfigDigest snapshot)) (Just (stablePlanSnapshotBytes snapshot)))
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanResourceMembersKernel admitted)
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanRecoveryFramesKernel admitted)
                        (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel first (NonEmpty.last (forward first)) "core:copy-source")
                        (foreignIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel second (NonEmpty.last (forward second)) "core:copy-source")
                        TestLifecyclePlan.withRootShareProbeDescriptionKernel first identity id @?= Right (ShareProbeDescription (canonicalProjectRootPath root) "/guest-a")
                        TestLifecyclePlan.withRootShareProbeDescriptionKernel first foreignIdentity id @?= Left (PlanResourceBindingMismatch "share root probe plan" firstDigest secondDigest)
                        providerIdentity <- expectRight (TestLifecyclePlan.rootShareProviderProbeIdentityKernel first identity)
                        let (_, _, providerKey, providerFamily) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel providerIdentity
                        (providerKey, providerFamily) @?= ("core:deploy-vm", "provider")
                        case TestLifecyclePlan.rootShareProviderProbeIdentityKernel first foreignIdentity of
                            Left _ -> pure ()
                            Right _ -> assertFailure "a foreign share selected a provider"
                        withSystemTempDirectory "root-share-generation" $ \directory -> do
                            let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "7", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            store <- expectRight =<< openProtectedStore (directory </> "store")
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                            retained <- expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            current <- expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedShareGenerationInEntryKernel protected identity retained)
                            current @?= Right 7
                            foreignResult <- expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedShareGenerationInEntryKernel protected foreignIdentity retained)
                            foreignResult @?= Left "rooted probe prerequisite: resource identity differs"
                case mkStepPlan [share "relative"] of
                    Left (InvalidShareProbeDescription _) -> pure ()
                    _ -> assertFailure "relative guest share was accepted"
                case mkStepPlan [declaresShareProbe (ShareProbeDescription (canonicalProjectRootPath root) "/guest") (share "/guest")] of
                    Left (DuplicateShareProbeDescription _ 2) -> pure ()
                    _ -> assertFailure "duplicate share probes were accepted"
                case mkStepPlan [declaresShareProbe (ShareProbeDescription (canonicalProjectRootPath root) "/guest") (deployVMStep "provider" frame (const (pure StepChanged)))] of
                    Left (ShareProbeWithoutResource _) -> pure ()
                    _ -> assertFailure "share probe on a provider was accepted"
        , testCase "alias probe descriptions bind the exact admitted alias" $
            withFoundation $ \_codec profile root config -> do
                let frame = StepFrame "host" "Host"
                    aliasKey = "core:deploy-vm/core:copy-source/guest-alias"
                    shared target =
                        declaresShareProbe
                            (ShareProbeDescription (canonicalProjectRootPath root) target)
                            (projectsOperation (Text.unpack aliasKey) (copySourceStep "share" frame (const (pure StepChanged))))
                    aliased alias target = declaresAliasProbe (AliasProbeDescription alias target) (shared "/guest")
                    provider = deployVMStep "provider" frame (const (pure StepChanged))
                withAdmittedProjectPlan profile root config (expectStepPlan [provider, aliased "/alias-a" "/guest"]) $ \first ->
                    withAdmittedProjectPlan profile root config (expectStepPlan [provider, aliased "/alias-b" "/guest"]) $ \second -> do
                        let snapshot = renderSnapshot first
                            firstDigest = stablePlanSnapshotDigest snapshot
                        assertBool "the alias path changes the plan digest" (firstDigest /= stablePlanSnapshotDigest (renderSnapshot second))
                        admitted <- expectRight (TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest snapshot) firstDigest (Just (stablePlanSnapshotConfigDigest snapshot)) (Just (stablePlanSnapshotBytes snapshot)))
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanResourceMembersKernel admitted)
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanRecoveryFramesKernel admitted)
                        let node = NonEmpty.last (forward first)
                        (aliasIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel first node aliasKey)
                        (shareIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel first node "core:copy-source")
                        (foreignIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel second (NonEmpty.last (forward second)) aliasKey)
                        TestLifecyclePlan.withRootAliasProbeDescriptionKernel first aliasIdentity id @?= Right (AliasProbeDescription "/alias-a" "/guest")
                        TestLifecyclePlan.plannedRootAliasProbeIdentitiesKernel first @?= Right [aliasIdentity]
                        TestLifecyclePlan.withRootAliasProbeDescriptionKernel first shareIdentity id @?= Left (PlanResourceKindMismatch "core:copy-source" "durable alias")
                        case TestLifecyclePlan.withRootAliasProbeDescriptionKernel first foreignIdentity id of
                            Left _ -> pure ()
                            Right _ -> assertFailure "a foreign alias identity recovered a description"
                withAdmittedProjectPlan profile root config (expectStepPlan [provider, shared "/guest"]) $ \unaliased ->
                    TestLifecyclePlan.plannedRootAliasProbeIdentitiesKernel unaliased @?= Right []
                case mkStepPlan [provider, declaresAliasProbe (AliasProbeDescription "/alias" "/guest") (copySourceStep "share" frame (const (pure StepChanged)))] of
                    Left (AliasProbeWithoutShare _) -> pure ()
                    _ -> assertFailure "an alias without its share was accepted"
                case mkStepPlan [provider, aliased "/alias" "/other-guest"] of
                    Left (InvalidAliasProbeDescription _) -> pure ()
                    _ -> assertFailure "an alias linking elsewhere than its share was accepted"
                case mkStepPlan [provider, aliased "relative" "/guest"] of
                    Left (InvalidAliasProbeDescription _) -> pure ()
                    _ -> assertFailure "a relative alias path was accepted"
                case mkStepPlan [provider, declaresAliasProbe (AliasProbeDescription "/alias" "/guest") (aliased "/alias" "/guest")] of
                    Left (DuplicateAliasProbeDescription _ 2) -> pure ()
                    _ -> assertFailure "duplicate alias probes were accepted"
        , conditionalCase
            ["ProjectPlanSpec", "rooted guest alias observation"]
            FakeProvider.localGuestAliasSupported
            "rooted guest alias observation reports the bound link and refuses missing, replaced and removed aliases"
            rootedAliasObservationRow
            rootedAliasObservationRefusal
        , testCase "rooted guest alias observation refuses a Direct provider without a guest frame" $
            withSystemTempDirectory "root-alias-direct" $ \directory -> do
                let source = directory </> "source"
                    frame = StepFrame "host" "Host"
                    aliasKey = "core:deploy-vm/core:copy-source/guest-alias"
                createDirectory source
                self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
                withFoundationAt source $ \_codec profile root config -> do
                    let sourcePath = canonicalProjectRootPath root
                        provider = declaresProviderProbe (DirectProviderProbe sourcePath "image") (deployVMStep "provider" frame (const (pure StepChanged)))
                        share =
                            declaresAliasProbe (AliasProbeDescription "/alias" "/guest") $
                                declaresShareProbe (ShareProbeDescription sourcePath "/guest") $
                                    projectsOperation (Text.unpack aliasKey) (copySourceStep "share" frame (const (pure StepChanged)))
                    withAdmittedProjectPlan profile root config (expectStepPlan [provider, share]) $ \plan -> do
                        (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) aliasKey)
                        shareIdentity <- expectRight (TestLifecyclePlan.rootAliasShareProbeIdentityKernel plan identity)
                        store <- expectRight =<< openProtectedStore (directory </> "root-store")
                        rows <- forM [identity, shareIdentity] (writeRootAliasRecord store)
                        _ <- pure self
                        case ProviderBackend.rootedAliasTarget store plan identity rows of
                            Left (Reconcile.Unsupported _) -> pure ()
                            other -> assertFailure ("expected the Direct alias refusal, got " <> either show (const "a target") other)
        , testCase "rooted Docker observation reads its own frame's daemon and refuses stale, foreign, unready and child-frame daemons" $
            withSystemTempDirectory "root-docker-observation" $ \directory -> do
                let source = directory </> "source"
                    frame = StepFrame "host" "Host"
                    answer report status = FakeProvider.newDockerFixture directory (Just ["info", "--format", "{{.ID}}"]) report status
                    refused label outcome = case outcome of
                        Left _ -> pure ()
                        Right _ -> assertFailure label
                createDirectory source
                executable <- getExecutablePath
                docker <- expectRight (mkAbsExe executable)
                _ <- answer "daemon-a\n" 0
                let host = HostConfig (Substrate LinuxCpu Amd64) (Map.singleton Docker docker)
                FakeProvider.withFakeProviderClient directory $
                    withFoundationAt source $ \_codec profile root config -> do
                        withAdmittedProjectPlan profile root config (expectStepPlan [ensureStep "docker" "ensure docker" frame (const (pure StepChanged))]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:ensure-docker")
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            refused "a missing Docker record was observed" =<< ProviderBackend.observeRootedDocker host store plan identity []
                            foreignStore <- expectRight =<< openProtectedStore (directory </> "foreign-store")
                            let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                foreignBytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 (Text.replicate 64 "0"), TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <- expectRight =<< withProtectedEntry foreignStore (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent foreignBytes)
                            foreignRows <- expectRight =<< withProtectedEntry foreignStore (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            case foreignRows of
                                Left _ -> pure ()
                                Right row -> refused "a foreign Docker record was observed" =<< ProviderBackend.observeRootedDocker host foreignStore plan identity [row]
                            row <- writeRootAliasRecord store identity
                            observed <- expectRight =<< ProviderBackend.observeRootedDocker host store plan identity [row]
                            ProviderBackend.recheckRootedDocker host store plan observed >>= (@?= Right ())
                            _ <- answer "daemon-b\n" 0
                            refused "a replaced Docker daemon passed the root recheck" =<< ProviderBackend.recheckRootedDocker host store plan observed
                            _ <- answer "" 1
                            refused "an unanswering Docker daemon was observed" =<< ProviderBackend.observeRootedDocker host store plan identity [row]
                            _ <- answer "daemon-a\nsecond\n" 0
                            refused "a multi-line Docker identity was observed" =<< ProviderBackend.observeRootedDocker host store plan identity [row]
                        let childPlan =
                                expectStepPlan
                                    [ descendsVia localContext (deployVMStep "provider" frame (const (pure StepChanged)))
                                    , ensureStep "docker" "ensure docker" (StepFrame "provider" "Provider") (const (pure StepChanged))
                                    ]
                        withAdmittedProjectPlan profile root config childPlan $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) "core:ensure-docker")
                            store <- expectRight =<< openProtectedStore (directory </> "child-store")
                            row <- writeRootAliasRecord store identity
                            outcome <- ProviderBackend.observeRootedDocker host store plan identity [row]
                            case outcome of
                                Left (Reconcile.Unsupported _) -> pure ()
                                other -> assertFailure ("expected the child-frame Docker refusal, got " <> either show (const "an observation") other)
        , testCase "cluster object probe descriptions bind the exact admitted object store" $
            withFoundation $ \_codec profile root config -> do
                let frame = StepFrame "host" "Host"
                    store name =
                        declaresClusterObjectProbe
                            (ClusterObjectProbeDescription "/workspace/demo/.data/cluster/kind/state" "demo" "default" "deployment" name)
                            (projectStep (either error id (projectStepId "deploy-object-store")) PreserveOnReverse "object store" frame (const (pure StepChanged)))
                withAdmittedProjectPlan profile root config (expectStepPlan [store "object-store"]) $ \first ->
                    withAdmittedProjectPlan profile root config (expectStepPlan [store "object-store-b"]) $ \second -> do
                        let snapshot = renderSnapshot first
                            firstDigest = stablePlanSnapshotDigest snapshot
                        assertBool "the object name changes the plan digest" (firstDigest /= stablePlanSnapshotDigest (renderSnapshot second))
                        admitted <- expectRight (TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest snapshot) firstDigest (Just (stablePlanSnapshotConfigDigest snapshot)) (Just (stablePlanSnapshotBytes snapshot)))
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanResourceMembersKernel admitted)
                        _ <- expectRight (TestLifecyclePlan.canonicalPlanRecoveryFramesKernel admitted)
                        -- A recovered teardown holds only these snapshot bytes.
                        TestLifecyclePlan.canonicalPlanRecoveryClusterObjectKernel admitted "host" "project:deploy-object-store"
                            @?= Right (ClusterObjectProbeDescription "/workspace/demo/.data/cluster/kind/state" "demo" "default" "deployment" "object-store")
                        TestLifecyclePlan.canonicalPlanRecoveryClusterObjectKernel admitted "other" "project:deploy-object-store"
                            @?= Left "the recovered operation has no retained cluster object"
                        TestLifecyclePlan.canonicalPlanRecoveryClusterObjectKernel admitted "host" "project:deploy-registry"
                            @?= Left "the recovered operation has no retained cluster object"
                        (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel first (NonEmpty.head (forward first)) "project:deploy-object-store")
                        TestLifecyclePlan.withRootClusterObjectProbeDescriptionKernel first identity id
                            @?= Right (ClusterObjectProbeDescription "/workspace/demo/.data/cluster/kind/state" "demo" "default" "deployment" "object-store")
                        (foreignIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel second (NonEmpty.head (forward second)) "project:deploy-object-store")
                        case TestLifecyclePlan.withRootClusterObjectProbeDescriptionKernel first foreignIdentity id of
                            Left _ -> pure ()
                            Right _ -> assertFailure "a foreign object-store identity recovered a description"
                case mkStepPlan [declaresClusterObjectProbe (ClusterObjectProbeDescription "/state" "demo" "default" "deployment" "x") (deployVMStep "provider" frame (const (pure StepChanged)))] of
                    Left (ClusterObjectProbeWithoutResource _) -> pure ()
                    _ -> assertFailure "a cluster object on a provider was accepted"
                forM_
                    [ ClusterObjectProbeDescription "relative" "demo" "default" "deployment" "x"
                    , ClusterObjectProbeDescription "/state" "Demo" "default" "deployment" "x"
                    , ClusterObjectProbeDescription "/state" "demo" "default" "daemonset" "x"
                    , ClusterObjectProbeDescription "/state" "demo" "default" "deployment" "-x"
                    ]
                    $ \description ->
                        case mkStepPlan [declaresClusterObjectProbe description (projectStep (either error id (projectStepId "deploy-object-store")) PreserveOnReverse "object store" frame (const (pure StepChanged)))] of
                            Left (InvalidClusterObjectProbeDescription _) -> pure ()
                            _ -> assertFailure ("an invalid cluster object was accepted: " <> show description)
                case mkStepPlan [declaresClusterObjectProbe (ClusterObjectProbeDescription "/state" "demo" "default" "deployment" "y") (store "object-store")] of
                    Left (DuplicateClusterObjectProbeDescription _ 2) -> pure ()
                    _ -> assertFailure "duplicate cluster objects were accepted"
        , testCase "rooted cluster, object-store and registry observation reads the declared object and refuses missing, foreign, stale and unready identities" $
            withSystemTempDirectory "root-object-store" $ \directory -> do
                let source = directory </> "source"
                    frame = StepFrame "host" "Host"
                    describe = ClusterObjectProbeDescription "/var/tmp/hostbootstrap-demo-data/cluster/kind/state" "demo" "default" "deployment"
                    declared = describe "object-store"
                    store' name =
                        declaresClusterObjectProbe
                            (describe name)
                            (projectStep (either error id (projectStepId "deploy-object-store")) PreserveOnReverse "object store" frame (const (pure StepChanged)))
                    refused label outcome = case outcome of
                        Left _ -> pure ()
                        Right _ -> assertFailure label
                createDirectory source
                answer <- newIORef (Right ("uid-1", "7") :: Either Text.Text (Text.Text, Text.Text))
                received <- newIORef []
                let native description = do
                        modifyIORef' received (++ [description])
                        readIORef answer
                withFoundationAt source $ \_codec profile root config ->
                    withAdmittedProjectPlan profile root config (expectStepPlan [store' "object-store"]) $ \plan ->
                        withAdmittedProjectPlan profile root config (expectStepPlan [store' "object-store-b"]) $ \foreignPlan ->
                            withAdmittedProjectPlan profile root config (expectStepPlan [ensureStep "docker" "ensure docker" frame (const (pure StepChanged))]) $ \dockerPlan -> do
                                (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "project:deploy-object-store")
                                (foreignIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel foreignPlan (NonEmpty.head (forward foreignPlan)) "project:deploy-object-store")
                                (dockerIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel dockerPlan (NonEmpty.head (forward dockerPlan)) "core:ensure-docker")
                                store <- expectRight =<< openProtectedStore (directory </> "root-store")
                                refused "a missing object-store record was observed" =<< TestRootedSession.observeRootedClusterObjectKernel store plan identity native
                                readIORef received >>= (@?= [])
                                _ <- writeRootAliasRecord store identity
                                observed <- expectRight =<< TestRootedSession.observeRootedClusterObjectKernel store plan identity native
                                TestRootedSession.rootedClusterObjectNativeKernel observed @?= ("uid-1", "7")
                                readIORef received >>= (@?= [declared])
                                refused "a foreign plan's object store was observed" =<< TestRootedSession.observeRootedClusterObjectKernel store plan foreignIdentity native
                                _ <- writeRootAliasRecord store dockerIdentity
                                refused "a Docker identity was observed as an object store" =<< TestRootedSession.observeRootedClusterObjectKernel store dockerPlan dockerIdentity native
                                TestRootedSession.recheckRootedClusterObjectKernel store plan observed native >>= (@?= Right ())
                                writeIORef answer (Right ("uid-1", "8"))
                                refused "a changed conditional version passed the root recheck" =<< TestRootedSession.recheckRootedClusterObjectKernel store plan observed native
                                writeIORef answer (Right ("uid-2", "7"))
                                refused "a replaced object passed the root recheck" =<< TestRootedSession.recheckRootedClusterObjectKernel store plan observed native
                                writeIORef answer (Left "Error from server (NotFound)")
                                refused "an absent object was observed" =<< TestRootedSession.observeRootedClusterObjectKernel store plan identity native
                                writeIORef answer (Right ("uid-1", "7"))
                                let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                                key <- expectRight (mkRecordKey keyText)
                                let replace = do
                                        _ <- withProtectedEntry store $ \protected -> do
                                            current <- readProtectedRecord protected key
                                            case current of
                                                Right (Just record) -> compareAndSwapProtectedRecord protected key (ExpectVersion (protectedRecordVersion record)) (protectedRecordBytes record)
                                                _ -> assertFailure "the bound object-store record is absent"
                                        readIORef answer
                                refused "a record replaced during the native query was observed" =<< TestRootedSession.observeRootedClusterObjectKernel store plan identity (const replace)
                                refused "the stale observation passed the root recheck" =<< TestRootedSession.recheckRootedClusterObjectKernel store plan observed native
                                let registry =
                                        declaresClusterObjectProbe
                                            (describe "registry")
                                            (projectStep (either error id (projectStepId "deploy-registry")) PreserveOnReverse "registry" frame (const (pure StepChanged)))
                                withAdmittedProjectPlan profile root config (expectStepPlan [registry]) $ \registryPlan -> do
                                    (registryIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel registryPlan (NonEmpty.head (forward registryPlan)) "project:deploy-registry")
                                    registryStore <- expectRight =<< openProtectedStore (directory </> "registry-store")
                                    refused "a missing registry record was observed" =<< TestRootedSession.observeRootedClusterObjectKernel registryStore registryPlan registryIdentity native
                                    _ <- writeRootAliasRecord registryStore registryIdentity
                                    writeIORef received []
                                    registryObserved <- expectRight =<< TestRootedSession.observeRootedClusterObjectKernel registryStore registryPlan registryIdentity native
                                    readIORef received >>= (@?= [describe "registry"])
                                    refused "the object store's identity was observed in the registry's plan" =<< TestRootedSession.observeRootedClusterObjectKernel registryStore registryPlan identity native
                                    writeIORef answer (Right ("uid-1", "9"))
                                    refused "a changed registry version passed the root recheck" =<< TestRootedSession.recheckRootedClusterObjectKernel registryStore registryPlan registryObserved native
                                let clusterIdentityObject = ClusterObjectProbeDescription "/var/tmp/hostbootstrap-demo-data/cluster/kind/state" "demo" "kube-system" "namespace" "kube-system"
                                    cluster = declaresClusterObjectProbe clusterIdentityObject (deployKindStep "cluster" frame (const (pure StepChanged)))
                                withAdmittedProjectPlan profile root config (expectStepPlan [cluster]) $ \clusterPlan -> do
                                    (clusterIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel clusterPlan (NonEmpty.head (forward clusterPlan)) "core:deploy-kind")
                                    clusterStore <- expectRight =<< openProtectedStore (directory </> "cluster-store")
                                    refused "a missing cluster record was observed" =<< TestRootedSession.observeRootedClusterObjectKernel clusterStore clusterPlan clusterIdentity native
                                    _ <- writeRootAliasRecord clusterStore clusterIdentity
                                    writeIORef received []
                                    writeIORef answer (Right ("cluster-uid", "4"))
                                    clusterObserved <- expectRight =<< TestRootedSession.observeRootedClusterObjectKernel clusterStore clusterPlan clusterIdentity native
                                    readIORef received >>= (@?= [clusterIdentityObject])
                                    TestRootedSession.recheckRootedClusterObjectKernel clusterStore clusterPlan clusterObserved native >>= (@?= Right ())
                                    writeIORef answer (Right ("replacement-uid", "4"))
                                    refused "a replaced cluster passed the root recheck" =<< TestRootedSession.recheckRootedClusterObjectKernel clusterStore clusterPlan clusterObserved native
                                    writeIORef answer (Left "the cluster kubeconfig is absent")
                                    refused "an unready cluster was observed" =<< TestRootedSession.observeRootedClusterObjectKernel clusterStore clusterPlan clusterIdentity native
                                forM_
                                    [ (ClusterObjectProbeDescription "/state" "demo" "kube-system" "deployment" "kube-system", deployKindStep "cluster" frame (const (pure StepChanged)))
                                    , (ClusterObjectProbeDescription "/state" "demo" "default" "namespace" "kube-system", deployKindStep "cluster" frame (const (pure StepChanged)))
                                    , (ClusterObjectProbeDescription "/state" "demo" "kube-system" "namespace" "kube-system", store' "object-store")
                                    ]
                                    $ \(description, step) ->
                                        case mkStepPlan [declaresClusterObjectProbe description step] of
                                            Left (InvalidClusterObjectProbeDescription _) -> pure ()
                                            Left (DuplicateClusterObjectProbeDescription _ _) -> pure ()
                                            _ -> assertFailure ("a mismatched cluster object kind was accepted: " <> show description)
        , testCase "rooted chart-workload observation reads the chart's own declared workload and refuses unbound ones" $
            withSystemTempDirectory "root-chart-workload" $ \directory -> do
                let workload = ClusterObjectProbeDescription "/var/tmp/hostbootstrap-demo-data/cluster/kind/state" "demo" "demo-system" "deployment" "demo"
                    withChartObject description = case NonEmpty.toList (stepPlanSteps (chartWorkloadPlan "sha256:workload")) of
                        [cluster, chart] -> [cluster, declaresClusterObjectProbe description chart]
                        _ -> error "chart workload fixture shape changed"
                    refused label outcome = case outcome of
                        Left _ -> pure ()
                        Right _ -> assertFailure label
                answer <- newIORef (Right ("web-uid", "11") :: Either Text.Text (Text.Text, Text.Text))
                received <- newIORef []
                let native description = do
                        modifyIORef' received (++ [description])
                        readIORef answer
                withFoundation $ \_codec profile root config ->
                    withAdmittedProjectPlan profile root config (expectStepPlan (withChartObject workload)) $ \plan -> do
                        (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) "core:deploy-chart")
                        TestLifecyclePlan.rootProbeIdentityFamilyKernel identity @?= TestLifecyclePlan.RootChartWorkloadProbe
                        store <- expectRight =<< openProtectedStore (directory </> "root-store")
                        refused "a missing chart record was observed" =<< TestRootedSession.observeRootedClusterObjectKernel store plan identity native
                        _ <- writeRootAliasRecord store identity
                        observed <- expectRight =<< TestRootedSession.observeRootedClusterObjectKernel store plan identity native
                        readIORef received >>= (@?= [workload])
                        TestRootedSession.recheckRootedClusterObjectKernel store plan observed native >>= (@?= Right ())
                        writeIORef answer (Right ("web-uid", "12"))
                        refused "a changed chart workload version passed the root recheck" =<< TestRootedSession.recheckRootedClusterObjectKernel store plan observed native
                        (clusterIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:deploy-kind")
                        refused "an undeclared cluster identity recovered a description" =<< TestRootedSession.observeRootedClusterObjectKernel store plan clusterIdentity native
                forM_
                    [ ClusterObjectProbeDescription "/state" "demo" "default" "deployment" "demo"
                    , ClusterObjectProbeDescription "/state" "demo" "demo-system" "deployment" "other"
                    , ClusterObjectProbeDescription "/state" "demo" "demo-system" "statefulset" "demo"
                    ]
                    $ \description ->
                        case mkStepPlan (withChartObject description) of
                            Left (InvalidClusterObjectProbeDescription _) -> pure ()
                            _ -> assertFailure ("a workload outside the chart's effects was accepted: " <> show description)
                case mkStepPlan [declaresClusterObjectProbe workload (deployChartStep "workload" (StepFrame "cluster" "Cluster") (const (pure StepChanged)))] of
                    Left (InvalidClusterObjectProbeDescription _) -> pure ()
                    _ -> assertFailure "a chart object without an admitted chart was accepted"
        , testCase "rooted Incus share observation reenters existing state and detects replacement" $
            withSystemTempDirectory "root-incus-share-observation" $ \directory -> do
                let source = directory </> "source"
                    state = directory </> "provider-state"
                    name = "hb-root-share"
                    image = "images:ubuntu/24.04"
                    guardPrefix = "hb-"
                    target = "/guest"
                    frame = StepFrame "host" "Host"
                    sized value = Text.pack (show (Text.length value)) <> ":" <> value
                    semantic = Text.concat (map sized ["hostbootstrap/provider-backend/incus/v1", name, image, Text.pack state, "2", "2GiB", "12GiB"])
                    describe = IncusProviderProbe name image guardPrefix state 2 "2GiB" "12GiB"
                createDirectory source
                executable <- getExecutablePath
                incus <- expectRight (mkAbsExe executable)
                let host = HostConfig (Substrate LinuxCpu Amd64) (Map.singleton Incus incus)
                _ <- FakeProvider.newProviderFixture directory "backend" FakeProvider.ProviderAnswers
                FakeProvider.withFakeProviderClient directory $
                    withFoundationAt source $ \_codec profile root config -> do
                        let sourcePath = canonicalProjectRootPath root
                            provider = declaresProviderProbe describe (deployVMStep "provider" frame (const (pure StepChanged)))
                            share = declaresShareProbe (ShareProbeDescription sourcePath target) (copySourceStep "share" frame (const (pure StepChanged)))
                        withAdmittedProjectPlan profile root config (expectStepPlan [provider, share]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) "core:copy-source")
                            parent <- expectRight (TestLifecyclePlan.rootShareProviderProbeIdentityKernel plan identity)
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            rows <- forM [parent, identity] $ \item -> do
                                let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel item
                                    bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                                keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                                key <- expectRight (mkRecordKey keyText)
                                _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                                expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            missing <- ProviderBackend.observeRootedShare host store plan identity rows
                            case missing of
                                Left (Reconcile.Failure _) -> pure ()
                                _ -> assertFailure "a missing Incus authority was not refused as existing-only"
                            doesDirectoryExist state >>= (@?= False)
                            FakeProvider.recordedProviderCommands directory >>= (@?= [])
                            let (digest, _, shareKey, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                (_, _, providerKey, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel parent
                                owner = Text.concat (map sized ["hostbootstrap/provider-origin/v2", digest, providerKey, "1", semantic])
                                owned = ProviderOwnership.OwnedProviderInstance (Text.unpack name) (Text.unpack image) (Text.unpack guardPrefix) (ProviderSizing 2 "2GiB" "12GiB") owner
                            native <- expectRight =<< openProtectedStore state
                            nativeKey <- expectRight (ProviderOwnership.ownedInstanceRecordKey owned)
                            _ <- expectRight =<< expectRight =<< withProtectedEntry native (\protected -> Right <$> ProviderOwnership.provisionOwnedInstance host protected nativeKey owned)
                            spec <- expectRight (ProviderBackend.mkIncusBackendSpec (Text.unpack name) (Text.unpack image) (Text.unpack guardPrefix) host state 2 "2GiB" "12GiB")
                            shareSpec <- expectRight (ProviderReconcile.mkProviderShareSpec sourcePath target)
                            callDigest <- expectRight =<< ProviderBackend.discoverStrongProviderBackend host spec (\backend -> pure (ProviderReconcile.providerShareCallDigest (ProviderBackend.providerBackendBinding backend) shareSpec))
                            let binding = Text.concat (map sized ["hostbootstrap/provider-share/v1", digest, providerKey, "1", shareKey, "1", shareKey, callDigest])
                                device = "hb-share-" <> take 12 (Text.unpack (sha256Hex (TextEncoding.encodeUtf8 binding)))
                                ownedShare = ProviderOwnership.OwnedProviderShare owned device sourcePath target binding
                            nativeShareKey <- expectRight (ProviderOwnership.ownedShareRecordKey ownedShare)
                            _ <- expectRight =<< expectRight =<< withProtectedEntry native (\protected -> Right <$> ProviderOwnership.attachOwnedShare host protected nativeShareKey ownedShare)
                            mutations <- FakeProvider.recordedProviderMutations directory
                            observed <- expectRight =<< ProviderBackend.observeRootedShare host store plan identity rows
                            ProviderBackend.recheckRootedShare host store plan observed >>= (@?= Right ())
                            FakeProvider.recordedProviderMutations directory >>= (@?= mutations)
                            let mountId = FakeProvider.providerToolStatePath directory </> "root-share-mount-id"
                            writeFile mountId "43\n"
                            changedMount <- ProviderBackend.recheckRootedShare host store plan observed
                            case changedMount of
                                Left _ -> pure ()
                                Right _ -> assertFailure "a replaced Incus guest mount passed the root recheck"
                            writeFile mountId "42\n"
                            FakeProvider.alterInstance directory (Text.unpack name) (\instanceState -> instanceState{FakeProvider.instanceDevices = []})
                            replaced <- ProviderBackend.recheckRootedShare host store plan observed
                            case replaced of
                                Left _ -> pure ()
                                Right _ -> assertFailure "a replaced Incus share passed the root recheck"
                            FakeProvider.recordedProviderMutations directory >>= (@?= mutations)
        , testCase "rooted Direct share observation detects replacement and missing records" $
            withSystemTempDirectory "root-share-observation" $ \directory -> do
                let source = directory </> "source"
                    moved = directory </> "moved"
                createDirectory source
                executable <- getExecutablePath
                docker <- expectRight (mkAbsExe executable)
                _ <- FakeProvider.newDockerFixture directory Nothing "{}" 0
                let host = HostConfig (Substrate LinuxCpu Arm64) (Map.singleton Docker docker)
                FakeProvider.withFakeProviderClient directory $
                    withFoundationAt source $ \_codec profile root config -> do
                        let frame = StepFrame "host" "Host"
                            sourcePath = canonicalProjectRootPath root
                            provider = declaresProviderProbe (DirectProviderProbe sourcePath "image-a") (deployVMStep "provider" frame (const (pure StepChanged)))
                            share = declaresShareProbe (ShareProbeDescription sourcePath "/guest") (copySourceStep "share" frame (const (pure StepChanged)))
                        withAdmittedProjectPlan profile root config (expectStepPlan [provider, share]) $ \plan -> do
                            let node = NonEmpty.last (forward plan)
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan node "core:copy-source")
                            parent <- expectRight (TestLifecyclePlan.rootShareProviderProbeIdentityKernel plan identity)
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            rows <- forM [parent, identity] $ \item -> do
                                let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel item
                                    bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                                keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                                key <- expectRight (mkRecordKey keyText)
                                _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                                expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            missing <- ProviderBackend.observeRootedShare host store plan identity (take 1 rows)
                            case missing of
                                Left _ -> pure ()
                                Right _ -> assertFailure "a missing share record admitted observation"
                            observed <- expectRight =<< ProviderBackend.observeRootedShare host store plan identity rows
                            ProviderBackend.recheckRootedShare host store plan observed >>= (@?= Right ())
                            renameDirectory source moved
                            createDirectory source
                            replaced <- ProviderBackend.recheckRootedShare host store plan observed
                            case replaced of
                                Left _ -> pure ()
                                Right _ -> assertFailure "a replaced share root passed recheck"
        , testCase "planned root share observation selects its own records and refuses missing, foreign, stale and unready shares" $
            withSystemTempDirectory "root-planned-share" $ \directory -> do
                let source = directory </> "source"
                    moved = directory </> "moved"
                createDirectory source
                executable <- getExecutablePath
                docker <- expectRight (mkAbsExe executable)
                _ <- FakeProvider.newDockerFixture directory Nothing "{}" 0
                let host = HostConfig (Substrate LinuxCpu Arm64) (Map.singleton Docker docker)
                    frame = StepFrame "host" "Host"
                    record digest frameId operation generation =
                        ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, generation, TextEncoding.encodeUtf8 operation, generation, "active", "fixture", "owned"])
                    write store identity foreignDigest = do
                        let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                        keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                        key <- expectRight (mkRecordKey keyText)
                        _ <-
                            expectRight
                                =<< withProtectedEntry
                                    store
                                    ( \protected ->
                                        compareAndSwapProtectedRecord protected key ExpectAbsent (record (maybe digest id foreignDigest) frameId operation "1")
                                    )
                        pure ()
                    refused label outcome = case outcome of
                        Left _ -> pure ()
                        Right _ -> assertFailure label
                FakeProvider.withFakeProviderClient directory $
                    withFoundationAt source $ \_codec profile root config -> do
                        let sourcePath = canonicalProjectRootPath root
                            provider = declaresProviderProbe (DirectProviderProbe sourcePath "image-a") (deployVMStep "provider" frame (const (pure StepChanged)))
                            synthetic =
                                declaresProviderProbe (DirectProviderProbe sourcePath "image-a") $
                                    declaresProviderResource providerResourceAtCurrentFrame $
                                        projectStep (either error id (projectStepId "synthetic-provider")) PreserveOnReverse "provider" frame (const (pure StepChanged))
                            share = declaresShareProbe (ShareProbeDescription sourcePath "/guest") (copySourceStep "share" frame (const (pure StepChanged)))
                        withAdmittedProjectPlan profile root config (expectStepPlan [provider]) $ \plan -> do
                            store <- expectRight =<< openProtectedStore (directory </> "no-share-store")
                            observed <- ProviderBackend.observePlannedRootShare host store plan
                            either (assertFailure . show) (\found -> assertBool "a plan without a share observed one" (isNothing found)) observed
                        withAdmittedProjectPlan profile root config (expectStepPlan [provider, share]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) "core:copy-source")
                            parent <- expectRight (TestLifecyclePlan.rootShareProviderProbeIdentityKernel plan identity)
                            foreignStore <- expectRight =<< openProtectedStore (directory </> "foreign-store")
                            write foreignStore parent Nothing
                            write foreignStore identity (Just (Text.replicate 64 "0"))
                            refused "a foreign share record was observed" =<< ProviderBackend.observePlannedRootShare host foreignStore plan
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            write store parent Nothing
                            refused "a missing share record was observed" =<< ProviderBackend.observePlannedRootShare host store plan
                            write store identity Nothing
                            observed <- expectRight =<< ProviderBackend.observePlannedRootShare host store plan
                            selected <- maybe (assertFailure "the planned share was not observed") pure observed
                            ProviderBackend.recheckRootedShare host store plan selected >>= (@?= Right ())
                            let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <-
                                expectRight
                                    =<< withProtectedEntry
                                        store
                                        ( \protected -> do
                                            found <- readProtectedRecord protected key
                                            case found of
                                                Right (Just current) -> compareAndSwapProtectedRecord protected key (ExpectVersion (protectedRecordVersion current)) (record digest frameId operation "2")
                                                _ -> assertFailure "the share record vanished"
                                        )
                            refused "a stale share observation passed recheck" =<< ProviderBackend.recheckRootedShare host store plan selected
                            renameDirectory source moved
                            refused "an unready share root was observed" =<< ProviderBackend.observePlannedRootShare host store plan
                            renameDirectory moved source
                        withAdmittedProjectPlan profile root config (expectStepPlan [synthetic, share]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) "core:copy-source")
                            parent <- expectRight (TestLifecyclePlan.rootShareProviderProbeIdentityKernel plan identity)
                            store <- expectRight =<< openProtectedStore (directory </> "synthetic-store")
                            write store parent Nothing
                            write store identity Nothing
                            observed <- expectRight =<< ProviderBackend.observePlannedRootShare host store plan
                            assertBool "the synthetic provider's planned share was not observed" (isJust observed)
        , testCase "rooted Direct provider observation detects refusal and native replacement" $
            withSystemTempDirectory "root-provider-observation" $ \directory -> do
                let source = directory </> "source"
                    moved = directory </> "moved"
                createDirectory source
                executable <- getExecutablePath
                docker <- expectRight (mkAbsExe executable)
                recorded <- FakeProvider.newDockerFixture directory Nothing "{}" 0
                let host = HostConfig (Substrate LinuxCpu Arm64) (Map.singleton Docker docker)
                FakeProvider.withFakeProviderClient directory $
                    withFoundationAt source $ \_codec profile root config -> do
                        let frame = StepFrame "host" "Host"
                            planFor image = expectStepPlan [declaresProviderProbe (DirectProviderProbe (canonicalProjectRootPath root) image) (deployVMStep "provider" frame (const (pure StepChanged)))]
                        withAdmittedProjectPlan profile root config (planFor "image-a") $ \plan ->
                            withAdmittedProjectPlan profile root config (planFor "image-b") $ \other -> do
                                store <- expectRight =<< openProtectedStore (directory </> "root-store")
                                (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:deploy-vm")
                                let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                    bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                                keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                                key <- expectRight (mkRecordKey keyText)
                                _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                                retained <- expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                                before <- readFile' recorded
                                mismatch <- ProviderBackend.observeRootedProvider host store other identity retained
                                case mismatch of
                                    Left _ -> pure ()
                                    Right _ -> assertFailure "a foreign plan admitted the provider observation"
                                readFile' recorded >>= (@?= before)
                                observed <- expectRight =<< ProviderBackend.observeRootedProvider host store plan identity retained
                                ProviderBackend.recheckRootedProvider host store plan observed >>= (@?= Right ())
                                writeFile (directory </> "docker-answer") (show (Nothing :: Maybe [String], "unavailable" :: String, 1 :: Int))
                                unavailable <- ProviderBackend.recheckRootedProvider host store plan observed
                                case unavailable of
                                    Left _ -> pure ()
                                    Right _ -> assertFailure "an unavailable provider passed the native recheck"
                                writeFile (directory </> "docker-answer") (show (Nothing :: Maybe [String], "{}" :: String, 0 :: Int))
                                renameDirectory source moved
                                createDirectory source
                                replaced <- ProviderBackend.recheckRootedProvider host store plan observed
                                case replaced of
                                    Left (Reconcile.Conflict _) -> pure ()
                                    _ -> assertFailure "a replaced native root passed the identity recheck"
                                _ <-
                                    expectRight
                                        =<< withProtectedEntry
                                            store
                                            ( \protected -> do
                                                found <- readProtectedRecord protected key
                                                case found of
                                                    Right (Just current) -> compareAndSwapProtectedRecord protected key (ExpectVersion (protectedRecordVersion current)) bytes
                                                    Left failure -> pure (Left failure)
                                                    Right Nothing -> fail "the provider record disappeared"
                                            )
                                beforeStale <- readFile' recorded
                                stale <- ProviderBackend.recheckRootedProvider host store plan observed
                                case stale of
                                    Left _ -> pure ()
                                    Right _ -> assertFailure "a stale root record admitted the provider recheck"
                                readFile' recorded >>= (@?= beforeStale)
        , testCase "rooted Incus provider observation refuses stopped and replaced instances without mutation" $
            withSystemTempDirectory "root-incus-observation" $ \directory -> do
                let state = directory </> "state"
                    name = "hb-root-probe"
                    image = "images:ubuntu/24.04"
                    guardPrefix = "hb-"
                    frame = StepFrame "host" "Host"
                    describe = IncusProviderProbe name image guardPrefix state 2 "2GiB" "12GiB"
                    sized value = Text.pack (show (Text.length value)) <> ":" <> value
                    semantic = Text.concat (map sized ["hostbootstrap/provider-backend/incus/v1", name, image, Text.pack state, "2", "2GiB", "12GiB"])
                createDirectory state
                executable <- getExecutablePath
                incus <- expectRight (mkAbsExe executable)
                let host = HostConfig (Substrate LinuxCpu Amd64) (Map.singleton Incus incus)
                _ <- FakeProvider.newProviderFixture directory "backend" FakeProvider.ProviderAnswers
                FakeProvider.withFakeProviderClient directory $
                    withFoundation $ \_codec profile root config ->
                        withAdmittedProjectPlan profile root config (expectStepPlan [declaresProviderProbe describe (deployVMStep "provider" frame (const (pure StepChanged)))]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:deploy-vm")
                            let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                owner = Text.concat (map sized ["hostbootstrap/provider-origin/v2", digest, operation, "1", semantic])
                                owned = ProviderOwnership.OwnedProviderInstance (Text.unpack name) (Text.unpack image) (Text.unpack guardPrefix) (ProviderSizing 2 "2GiB" "12GiB") owner
                                bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            nativeStore <- expectRight =<< openProtectedStore state
                            nativeKey <- expectRight (ProviderOwnership.ownedInstanceRecordKey owned)
                            _ <- expectRight =<< expectRight =<< withProtectedEntry nativeStore (\protected -> Right <$> ProviderOwnership.provisionOwnedInstance host protected nativeKey owned)
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                            retained <- expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            observed <- expectRight =<< ProviderBackend.observeRootedProvider host store plan identity retained
                            ProviderBackend.recheckRootedProvider host store plan observed >>= (@?= Right ())
                            mutations <- FakeProvider.recordedProviderMutations directory
                            FakeProvider.alterInstance directory (Text.unpack name) (\instanceState -> instanceState{FakeProvider.instanceRunState = "STOPPED"})
                            stopped <- ProviderBackend.recheckRootedProvider host store plan observed
                            case stopped of
                                Left _ -> pure ()
                                Right _ -> assertFailure "a stopped Incus provider passed the root recheck"
                            FakeProvider.recordedProviderMutations directory >>= (@?= mutations)
                            FakeProvider.alterInstance directory (Text.unpack name) (\instanceState -> instanceState{FakeProvider.instanceRunState = "RUNNING", FakeProvider.instanceIdentity = FakeProvider.replacementIdentity})
                            replaced <- ProviderBackend.recheckRootedProvider host store plan observed
                            case replaced of
                                Left _ -> pure ()
                                Right _ -> assertFailure "a replaced Incus provider passed the root recheck"
                            FakeProvider.recordedProviderMutations directory >>= (@?= mutations)
        , testCase "a recovered Incus deletion checks the exact native origin and is idempotent" $
            withSystemTempDirectory "recovered-incus-delete" $ \directory -> do
                let state = directory </> "state"
                    name = "hb-recovery"
                    image = "images:ubuntu/24.04"
                    prefix = "hb-"
                    frame = StepFrame "host" "Host"
                    operation = "core:deploy-vm"
                    description = IncusProviderProbe name image prefix state 2 "2GiB" "12GiB"
                    step = declaresProviderProbe description (deployVMStep "provider" frame (const (pure StepChanged)))
                    sized value = Text.pack (show (Text.length value)) <> ":" <> value
                    semantic = Text.concat (map sized ["hostbootstrap/provider-backend/incus/v1", name, image, Text.pack state, "2", "2GiB", "12GiB"])
                executable <- getExecutablePath
                incus <- expectRight (mkAbsExe executable)
                let host = HostConfig (Substrate LinuxCpu Amd64) (Map.singleton Incus incus)
                _ <- FakeProvider.newProviderFixture directory "backend" FakeProvider.ProviderAnswers
                FakeProvider.withFakeProviderClient directory $
                    withFoundation $ \_codec profile root config ->
                        withAdmittedProjectPlan profile root config (expectStepPlan [step]) $ \plan -> do
                            let snapshot = Fixture.canonicalSnapshotFromProjectPlan plan
                                digest = stablePlanSnapshotDigest (renderSnapshot plan)
                                owner = Text.concat (map sized ["hostbootstrap/provider-origin/v2", digest, operation, "1", semantic])
                                owned = ProviderOwnership.OwnedProviderInstance (Text.unpack name) (Text.unpack image) (Text.unpack prefix) (ProviderSizing 2 "2GiB" "12GiB") owner
                                gate =
                                    PreparedCodec.mintRoutedPreparedGate
                                        (PreparedCodec.GatePlanDigest digest)
                                        (PreparedCodec.GateOperationKey operation)
                                        (PreparedCodec.GateSession "recovered-incus-session")
                                        (PreparedCodec.GateSupersessionGeneration 4)
                                        (PreparedCodec.GateFence 1)
                                        (PreparedCodec.GateAttempt 1)
                                        (PreparedCodec.GateJournalVersion 1)
                                bundle generation =
                                    ByteString.concat
                                        ( map
                                            frameWire
                                            [ "hostbootstrap/resource-record-bundle"
                                            , "1"
                                            , TextEncoding.encodeUtf8 digest
                                            , "host"
                                            , TextEncoding.encodeUtf8 operation
                                            , generation
                                            , TextEncoding.encodeUtf8 operation
                                            , "1"
                                            , "running"
                                            , "fixture"
                                            , "owned"
                                            ]
                                        )
                                remove = RecoveryProvider.runRecoveredProviderDelete host snapshot "host" gate
                            nativeStore <- expectRight =<< openProtectedStore state
                            nativeKey <- expectRight (ProviderOwnership.ownedInstanceRecordKey owned)
                            _ <- expectRight =<< expectRight =<< withProtectedEntry nativeStore (\session -> Right <$> ProviderOwnership.provisionOwnedInstance host session nativeKey owned)
                            before <- expectRight =<< withProtectedEntry nativeStore (\session -> readProtectedRecord session nativeKey)
                            forbidden <- remove (bundle "2")
                            assertBool "a foreign generation was accepted" (either (const True) (const False) forbidden)
                            (expectRight =<< withProtectedEntry nativeStore (\session -> readProtectedRecord session nativeKey)) >>= (@?= before)
                            FakeProvider.recordedProviderMutations directory >>= (@?= ["launch"])
                            remove (bundle "1") >>= (@?= Right ())
                            remove (bundle "1") >>= (@?= Right ())
                            (expectRight =<< withProtectedEntry nativeStore (\session -> readProtectedRecord session nativeKey)) >>= (@?= Nothing)
                            FakeProvider.recordedProviderMutations directory >>= (@?= ["launch", "stop", "delete"])
        , testCase "rooted Lima provider observation refuses stopped and replaced guests without mutation" $
            withSystemTempDirectory "root-lima-observation" $ \directory -> do
                let name = "hostbootstrap-provider-test"
                    hostShare = directory </> "share"
                    guestShare = "/srv/hostbootstrap/data"
                    frame = StepFrame "host" "Host"
                    describe = LimaProviderProbe name 2 "4GiB" "40GiB" hostShare guestShare
                    sized value = Text.pack (show (Text.length value)) <> ":" <> value
                    envelope = Context.ResourceEnvelope 2 "4GiB" "40GiB"
                    semantic = Text.concat (map sized ["hostbootstrap/provider-backend/guest-vm/v1", "ProviderLima", name, Text.pack (show envelope), Text.pack hostShare, Text.pack guestShare])
                    vm = Text.unpack name
                    handles = VMHandles (ProbeLift.IncusVM vm "unused") (ProbeLift.LimaVM vm) (ProbeLift.Wsl2VM vm) "hostbootstrap"
                    provider = selectProviderKind ProviderLima handles
                    share = HostPathShare hostShare guestShare Nothing
                createDirectory hostShare
                executable <- getExecutablePath
                lima <- expectRight (mkAbsExe executable)
                let host = HostConfig (Substrate AppleSilicon Arm64) (Map.singleton Lima lima)
                _ <- FakeProvider.newProviderFixture directory "lima" FakeProvider.ProviderAnswers
                FakeProvider.withFakeProviderClient directory $
                    withFoundation $ \_codec profile root config ->
                        withAdmittedProjectPlan profile root config (expectStepPlan [declaresProviderProbe describe (deployVMStep "provider" frame (const (pure StepChanged)))]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:deploy-vm")
                            let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                owner = Text.concat (map sized ["hostbootstrap/provider-origin/v2", digest, operation, "1", semantic])
                                owned = GuestVm.OwnedGuestVm provider (ProviderSizing 2 "4GiB" "40GiB") share owner
                                bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            provisioned <- GuestVm.provisionOwnedGuestVm host owned
                            if os == "mingw32"
                                then case provisioned of
                                    Left _ -> pure ()
                                    Right _ -> assertFailure "the unsupported native guest identity row succeeded"
                                else do
                                    _ <- expectRight provisioned
                                    _ <- expectRight =<< GuestVm.readyOwnedGuestVm host owned
                                    store <- expectRight =<< openProtectedStore (directory </> "root-store")
                                    keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                                    key <- expectRight (mkRecordKey keyText)
                                    _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                                    retained <- expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                                    observed <- expectRight =<< ProviderBackend.observeRootedProvider host store plan identity retained
                                    ProviderBackend.recheckRootedProvider host store plan observed >>= (@?= Right ())
                                    mutations <- FakeProvider.recordedProviderMutations directory
                                    FakeProvider.alterInstance directory vm (\instanceState -> instanceState{FakeProvider.instanceRunState = "Stopped"})
                                    stopped <- ProviderBackend.recheckRootedProvider host store plan observed
                                    case stopped of
                                        Left _ -> pure ()
                                        Right _ -> assertFailure "a stopped Lima guest passed the root recheck"
                                    FakeProvider.recordedProviderMutations directory >>= (@?= mutations)
                                    FakeProvider.alterInstance directory vm (\instanceState -> instanceState{FakeProvider.instanceRunState = "Running"})
                                    FakeProvider.replaceLimaDirectory directory vm
                                    replaced <- ProviderBackend.recheckRootedProvider host store plan observed
                                    case replaced of
                                        Left _ -> pure ()
                                        Right _ -> assertFailure "a replaced Lima guest passed the root recheck"
                                    FakeProvider.recordedProviderMutations directory >>= (@?= mutations)
        , testCase "rooted WSL2 provider observation refuses an unowned guest without mutation" $
            withSystemTempDirectory "root-wsl-observation" $ \directory -> do
                let hostShare = directory </> "share"
                    frame = StepFrame "host" "Host"
                    describe = Wsl2ProviderProbe "hostbootstrap-provider-test" 2 "4GiB" "40GiB" hostShare "/mnt/host/share"
                createDirectory hostShare
                executable <- getExecutablePath
                wsl <- expectRight (mkAbsExe executable)
                let host = HostConfig (Substrate WindowsCpu Amd64) (Map.singleton Wsl wsl)
                FakeProvider.newGuestVmFixture directory []
                FakeProvider.withFakeProviderClient directory $
                    withFoundation $ \_codec profile root config ->
                        withAdmittedProjectPlan profile root config (expectStepPlan [declaresProviderProbe describe (deployVMStep "provider" frame (const (pure StepChanged)))]) $ \plan -> do
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:deploy-vm")
                            let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                            retained <- expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            observed <- ProviderBackend.observeRootedProvider host store plan identity retained
                            case observed of
                                Left _ -> pure ()
                                Right _ -> assertFailure "an unowned WSL2 guest passed the root observation"
                            FakeProvider.recordedProviderMutations directory >>= (@?= [])
        , testCase "rooted synthetic provider observes its own declared Direct target" $
            withSystemTempDirectory "root-synthetic-provider" $ \directory -> do
                let source = directory </> "source"
                    frame = StepFrame "host" "Host"
                createDirectory source
                executable <- getExecutablePath
                docker <- expectRight (mkAbsExe executable)
                _ <- FakeProvider.newDockerFixture directory Nothing "{}" 0
                let host = HostConfig (Substrate LinuxCpu Arm64) (Map.singleton Docker docker)
                FakeProvider.withFakeProviderClient directory $
                    withFoundationAt source $ \_codec profile root config -> do
                        let step =
                                declaresProviderProbe (DirectProviderProbe (canonicalProjectRootPath root) "image") $
                                    declaresProviderResource providerResourceAtCurrentFrame $
                                        projectStep (either error id (projectStepId "synthetic-provider")) PreserveOnReverse "provider" frame (const (pure StepChanged))
                        withAdmittedProjectPlan profile root config (expectStepPlan [step]) $ \plan -> do
                            let node = NonEmpty.head (forward plan)
                                operation = Text.pack (operationKeyText (plannedStepOperationKey node))
                            (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan node operation)
                            let (digest, frameId, _, family) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            family @?= "provider"
                            store <- expectRight =<< openProtectedStore (directory </> "root-store")
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                            retained <- expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
                            observed <- expectRight =<< ProviderBackend.observeRootedProvider host store plan identity retained
                            ProviderBackend.recheckRootedProvider host store plan observed >>= (@?= Right ())
        , testCase "root probe identities bind exact plan coordinates and resource families" $
            withFoundation $ \_codec profile root config -> do
                let project plan node key = do
                        (target, dependencies) <- TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan node key
                        pure (TestLifecyclePlan.rootProbeIdentityCoordinatesKernel target, map TestLifecyclePlan.rootProbeIdentityCoordinatesKernel dependencies)
                    family plan node key = do
                        (target, _) <- TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan node key
                        pure (TestLifecyclePlan.rootProbeIdentityFamilyKernel target)
                withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \plan -> do
                    let nodes = NonEmpty.toList (forward plan)
                        keys = map (Text.pack . operationKeyText . plannedStepOperationKey) nodes
                    sequence (zipWith (family plan) nodes keys)
                        @?= Right
                            [ TestLifecyclePlan.RootProviderProbe
                            , TestLifecyclePlan.RootDurableShareProbe
                            , TestLifecyclePlan.RootDockerProbe
                            , TestLifecyclePlan.RootObjectStoreProbe
                            , TestLifecyclePlan.RootRegistryProbe
                            , TestLifecyclePlan.RootClusterProbe
                            ]
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_provider, share, _cluster] -> do
                            let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                                alias = "core:deploy-vm/core:copy-source/guest-alias"
                            project plan share alias
                                @?= Right
                                    ((digest, "provider", alias, "durable alias"), [(digest, "provider", "core:copy-source", "durable share")])
                            family plan share alias @?= Right TestLifecyclePlan.RootDurableAliasProbe
                            project plan share "core:copy-source"
                                @?= Right
                                    ((digest, "provider", "core:copy-source", "durable share"), [(digest, "host", "core:deploy-vm", "provider")])
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config (chartWorkloadPlan "sha256:workload-a") $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_cluster, chart] -> do
                            let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                            project plan chart "core:deploy-chart"
                                @?= Right
                                    ((digest, "cluster", "core:deploy-chart", "chart workload"), [(digest, "cluster", "core:deploy-kind", "cluster")])
                            family plan chart "core:deploy-chart" @?= Right TestLifecyclePlan.RootChartWorkloadProbe
                        other -> assertFailure ("expected cluster and chart nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    withAdmittedProjectPlan profile root config unprojectedResourcePlan $ \foreignPlan ->
                        case NonEmpty.toList (forward foreignPlan) of
                            [_provider, foreignShare, _cluster] -> do
                                let expectedDigest = stablePlanSnapshotDigest (renderSnapshot plan)
                                    foreignDigest = stablePlanSnapshotDigest (renderSnapshot foreignPlan)
                                project plan (unsafeCoerce foreignShare) "core:copy-source"
                                    @?= Left (PlanResourceBindingMismatch "resource prerequisite plan" expectedDigest foreignDigest)
                            other -> assertFailure ("expected three foreign nodes, got " <> show (length other))
        , testCase "root prerequisites are selected from the complete admitted prefix" $
            withFoundation $ \_codec profile root config ->
                withSystemTempDirectory "root-prerequisite-selection" $ \directory -> do
                    store <- expectRight =<< openProtectedStore (directory </> "store")
                    withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \plan -> do
                        let node = NonEmpty.last (forward plan)
                        (_, identities) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan node "core:deploy-kind")
                        observations <- forM identities $ \identity -> do
                            let (digest, frame, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
                                bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frame, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
                            keyText <- expectRight (Reconcile.resourceRecordKey digest frame operation)
                            key <- expectRight (mkRecordKey keyText)
                            _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
                            expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frame digest operation)
                        (target, selected) <- expectRight (TestRootedSession.selectPlannedRootPrerequisitesKernel store plan node "core:deploy-kind" (reverse observations))
                        let (_, _, targetKey, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel target
                        targetKey @?= "core:deploy-kind"
                        map (TestLifecyclePlan.rootProbeIdentityCoordinatesKernel . fst) selected
                            @?= map TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identities
                        case TestRootedSession.selectPlannedRootPrerequisitesKernel store plan node "core:deploy-kind" (drop 1 observations) of
                            Left failure -> failure @?= "rooted resource observation: required resource was not observed"
                            Right _ -> assertFailure "an incomplete prerequisite set was selected"
                        case observations of
                            first : _ -> case TestRootedSession.selectPlannedRootPrerequisitesKernel store plan node "core:deploy-kind" (first : observations) of
                                Left failure -> failure @?= "rooted resource observation: duplicate retained resource"
                                Right _ -> assertFailure "duplicate prerequisite evidence was selected"
                            [] -> assertFailure "the fixture has no prerequisites"
        , testCase "root chart probe inputs come from the exact admitted declaration" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config (chartWorkloadPlan "sha256:workload-a") $ \plan ->
                    withAdmittedProjectPlan profile root config (chartWorkloadPlan "sha256:workload-b") $ \other -> do
                        let chartNode = NonEmpty.last (forward plan)
                            otherNode = NonEmpty.last (forward other)
                            details chart = TestLifecyclePlan.withChartWorkloadResourceDetailsKernel chart $
                                \_ release namespace _ _ _ workloadDigest _ _ _ digest cluster ->
                                    (release, namespace, workloadDigest, digest, cluster)
                        (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan chartNode "core:deploy-chart")
                        (foreignIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel other otherNode "core:deploy-chart")
                        TestLifecyclePlan.withRootChartProbeResourceKernel plan identity details
                            @?= Right ("demo", "demo-system", "sha256:workload-a", stablePlanSnapshotDigest (renderSnapshot plan), "core:deploy-kind")
                        TestLifecyclePlan.withRootChartProbeResourceKernel plan foreignIdentity details
                            @?= Left (PlanResourceBindingMismatch "chart root probe plan" (stablePlanSnapshotDigest (renderSnapshot plan)) (stablePlanSnapshotDigest (renderSnapshot other)))
                        (clusterIdentity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.head (forward plan)) "core:deploy-kind")
                        TestLifecyclePlan.withRootChartProbeResourceKernel plan clusterIdentity details
                            @?= Left (PlanResourceKindMismatch "core:deploy-kind" "chart workload")
        , testCase "root resource coordinates select ordinary and chart targets from the admitted plan" $
            withFoundation $ \_codec profile root config -> do
                let project plan node =
                        TestLifecyclePlan.plannedResourceCoordinatesKernel
                            plan
                            node
                            (Text.pack (operationKeyText (plannedStepOperationKey node)))
                withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [provider, share, _docker, _objectStore, _registry, cluster] -> do
                            project plan provider @?= Right (("core:deploy-vm", "host"), [])
                            project plan share @?= Right (("core:copy-source", "host"), [("core:deploy-vm", "host")])
                            project plan cluster
                                @?= Right
                                    ( ("core:deploy-kind", "host")
                                    , [("core:deploy-vm", "host"), ("core:copy-source", "host"), ("core:ensure-docker", "host"), ("project:deploy-object-store", "host"), ("project:deploy-registry", "host")]
                                    )
                        other -> assertFailure ("expected six resource nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config topologyFixturePlan $ \plan -> do
                    let node = NonEmpty.head (forward plan)
                        key = Text.pack (operationKeyText (plannedStepOperationKey node))
                    project plan node @?= Left (PlanResourceKindMismatch key "managed resource")
                withAdmittedProjectPlan profile root config (chartWorkloadPlan "sha256:workload-a") $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_cluster, chart] ->
                            project plan chart @?= Right (("core:deploy-chart", "cluster"), [("core:deploy-kind", "cluster")])
                        other -> assertFailure ("expected cluster and chart nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_provider, share, _cluster] ->
                            TestLifecyclePlan.plannedResourceCoordinatesKernel plan share "core:deploy-vm/core:copy-source/guest-alias"
                                @?= Right (("core:deploy-vm/core:copy-source/guest-alias", "provider"), [("core:copy-source", "provider")])
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
        , testCase "root guest alias coordinates require the exact admitted provider and share" $
            withFoundation $ \_codec profile root config -> do
                let alias = "core:deploy-vm/core:copy-source/guest-alias"
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_provider, share, cluster] -> do
                            TestLifecyclePlan.plannedGuestAliasCoordinatesKernel plan share alias
                                @?= Right ((alias, "provider"), [("core:copy-source", "provider")])
                            TestLifecyclePlan.plannedGuestAliasCoordinatesKernel plan cluster alias
                                @?= Left (PlanResourceKindMismatch "core:deploy-kind" "durable share")
                            TestLifecyclePlan.plannedGuestAliasCoordinatesKernel plan share "core:other/core:copy-source/guest-alias"
                                @?= Left (PlanProjectedOperationMissing "core:other/core:copy-source/guest-alias")
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config unprojectedResourcePlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_provider, share, _cluster] ->
                            TestLifecyclePlan.plannedGuestAliasCoordinatesKernel plan share alias
                                @?= Left (PlanProjectedOperationMissing alias)
                        other -> assertFailure ("expected three unprojected nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    withAdmittedProjectPlan profile root config unprojectedResourcePlan $ \foreignPlan -> do
                        let foreignShare = NonEmpty.toList (forward foreignPlan) !! 1
                            expectedDigest = stablePlanSnapshotDigest (renderSnapshot plan)
                            foreignDigest = stablePlanSnapshotDigest (renderSnapshot foreignPlan)
                        TestLifecyclePlan.plannedGuestAliasCoordinatesKernel plan (unsafeCoerce foreignShare) alias
                            @?= Left (PlanResourceBindingMismatch "resource prerequisite plan" expectedDigest foreignDigest)
        , testCase "root resource coordinates refuse absent and duplicate declarations and foreign nodes" $
            withFoundation $ \_codec profile root config -> do
                let frame = StepFrame "cluster" "Cluster"
                    missingChart =
                        expectStepPlan
                            [ deployKindStep "cluster" frame (const (pure StepChanged))
                            , deployChartStep "chart" frame (const (pure StepChanged))
                            ]
                    duplicateProvider =
                        declaresProviderResource providerResourceAtCurrentFrame $
                            declaresProviderResource providerResourceAtCurrentFrame $
                                deployVMStep "provider" frame (const (pure StepChanged))
                    ambiguousDependency =
                        expectStepPlan
                            [ declaresProviderResource providerResourceAtCurrentFrame $
                                copySourceStep "share and provider" frame (const (pure StepChanged))
                            , deployKindStep "cluster" frame (const (pure StepChanged))
                            ]
                missingDrafts <- draftsFor root config missingChart
                withProjectPlan profile root config missingDrafts (const ())
                    @?= Left (PlanResourceBindingMismatch "chart workload declaration count" "one" "0")
                case mkStepPlan [duplicateProvider] of
                    Left (DuplicateProviderResourceDeclaration _ 2) -> pure ()
                    Left other -> assertFailure ("unexpected duplicate declaration refusal: " <> show other)
                    Right _ -> assertFailure "duplicate provider declarations were admitted"
                withAdmittedProjectPlan profile root config ambiguousDependency $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_share, cluster] ->
                            TestLifecyclePlan.plannedResourceCoordinatesKernel plan cluster "core:deploy-kind"
                                @?= Left (PlanResourceBindingMismatch "resource declaration" "one resource kind" "duplicate")
                        other -> assertFailure ("expected share and cluster nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config closedResourceFamilyPlan $ \plan ->
                    withAdmittedProjectPlan profile root config resourceProjectionPlan $ \foreignPlan -> do
                        let foreignNode = NonEmpty.head (forward foreignPlan)
                            expectedDigest = stablePlanSnapshotDigest (renderSnapshot plan)
                            foreignDigest = stablePlanSnapshotDigest (renderSnapshot foreignPlan)
                        TestLifecyclePlan.plannedResourceCoordinatesKernel plan (unsafeCoerce foreignNode) "core:deploy-vm"
                            @?= Left (PlanResourceBindingMismatch "resource prerequisite plan" expectedDigest foreignDigest)
        , testCase "provider declarations derive current and immediate-child frames from their authoring operations" $
            withFoundation $ \_codec profile root config -> do
                let direct =
                        either (error . show) id $
                            mkStepPlan
                                [ descendsVia localContext $
                                    declaresProviderResource providerResourceAtCurrentFrame $
                                        projectStep (either error id (projectStepId "direct-provider")) ProjectManagedReverse "reserve direct provider" (StepFrame "host" "Host") (const (pure StepChanged))
                                , ensureStep "guest" "guest" (StepFrame "guest" "Guest") (const (pure StepChanged))
                                ]
                    vm =
                        either (error . show) id $
                            mkStepPlan
                                [ descendsVia localContext $
                                    declaresProviderResource providerResourceAtImmediateChild $
                                        deployVMStep "reserve VM provider" (StepFrame "host" "Host") (const (pure StepChanged))
                                , ensureStep "guest" "guest" (StepFrame "guest" "Guest") (const (pure StepChanged))
                                ]
                withAdmittedProjectPlan profile root config direct $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        node : guest : _ -> do
                            withPlannedResourceOfKind plan ProviderResourceKind (plannedStepOperationKey node) plannedResourceFrame
                                @?= Right "host"
                            fmap
                                (map (\(key, frame) -> (Text.pack (operationKeyText key), frame)))
                                (TestLifecyclePlan.plannedResourceDependencyFramesKernel plan guest)
                                @?= Right [("project:direct-provider", "host")]
                        _ -> assertFailure "the direct provider plan did not contain its two frames"
                withAdmittedProjectPlan profile root config vm $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        node : guest : _ -> do
                            withPlannedResourceOfKind plan ProviderResourceKind (plannedStepOperationKey node) plannedResourceFrame
                                @?= Right "guest"
                            TestLifecyclePlan.plannedResourceCoordinatesKernel plan node "core:deploy-vm"
                                @?= Right (("core:deploy-vm", "guest"), [])
                            fmap
                                (map (\(key, frame) -> (Text.pack (operationKeyText key), frame)))
                                (TestLifecyclePlan.plannedResourceDependencyFramesKernel plan guest)
                                @?= Right [("core:deploy-vm", "guest")]
                        _ -> assertFailure "the VM provider plan did not contain its two frames"
        , testCase "a provider declared at its immediate child places one resource on the graph, edge, and alias routes" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config childProviderProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, _clusterNode] -> do
                            let providerKey = plannedStepOperationKey providerNode
                                shareKey = plannedStepOperationKey shareNode
                                providerFrame =
                                    joinPlan $
                                        withPlannedResourceOfKind plan ProviderResourceKind providerKey $ \provider ->
                                            joinPlan $
                                                withPlannedResourceOfKind plan DurableShareResourceKind shareKey $ \share ->
                                                    Right (plannedResourceKey provider, plannedResourceFrame provider, plannedResourceKey share)
                                edge =
                                    joinPlan $
                                        withPlannedResourceOfKind plan ProviderResourceKind providerKey $ \provider ->
                                            joinPlan $
                                                withPlannedResourceOfKind plan DurableShareResourceKind shareKey $ \share ->
                                                    withPlannedEdge plan share provider (\e -> (plannedEdgeTargetKey e, plannedEdgeDependencyKey e))
                                alias =
                                    joinPlan $
                                        withPlannedResourceOfKind plan ProviderResourceKind providerKey $ \provider ->
                                            joinPlan $
                                                withPlannedResourceOfKind plan DurableShareResourceKind shareKey $ \share ->
                                                    withProviderGuestAliasProjection plan provider share (\a _ -> plannedResourceKey a)
                            providerFrame @?= Right ("core:deploy-vm", "guest", "core:copy-source")
                            edge @?= Right ("core:copy-source", "core:deploy-vm")
                            alias @?= Right "core:deploy-vm/core:copy-source/guest-alias"
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
        , testCase "the node route and the plan route place a declared provider at the same key and frame" $
            withFoundation $ \_codec profile root config -> do
                withAdmittedProjectPlan profile root config childProviderProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, clusterNode] -> do
                            let providerKey = plannedStepOperationKey providerNode
                                planRoute = withPlannedResourceOfKind plan ProviderResourceKind providerKey (\provider -> (plannedResourceKey provider, plannedResourceFrame provider))
                                nodeRoute node = withPlannedStepResourceOfKind node ProviderResourceKind providerKey (\provider -> (plannedResourceKey provider, plannedResourceFrame provider))
                            planRoute @?= Right ("core:deploy-vm", "guest")
                            nodeRoute shareNode @?= planRoute
                            nodeRoute clusterNode @?= planRoute
                            -- the descriptor members the execution route consumes agree with both
                            fmap (filter (\(key, _, _) -> key == "core:deploy-vm")) (TestLifecyclePlan.plannedResourceMembersKernel plan clusterNode)
                                @?= Right [("core:deploy-vm", "guest", True)]
                            -- a key that is not the provider's is refused on the provider kind
                            withPlannedStepResourceOfKind clusterNode ProviderResourceKind (plannedStepOperationKey shareNode) (const ())
                                @?= Left (PlanResourceKindMismatch "core:copy-source" "provider")
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
                withAdmittedProjectPlan profile root config directDeclaredProviderPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, guestNode] -> do
                            let providerKey = plannedStepOperationKey providerNode
                                planRoute = withPlannedResourceOfKind plan ProviderResourceKind providerKey (\provider -> (plannedResourceKey provider, plannedResourceFrame provider))
                                nodeRoute = withPlannedStepResourceOfKind guestNode ProviderResourceKind providerKey (\provider -> (plannedResourceKey provider, plannedResourceFrame provider))
                            planRoute @?= Right ("project:direct-provider", "host")
                            nodeRoute @?= planRoute
                        other -> assertFailure ("expected provider and guest nodes, got " <> show (length other))
        , testCase "chart workload resources project their exact admitted identity and bind stable bytes" $
            withFoundation $ \_codec profile root config -> do
                withAdmittedProjectPlan profile root config (chartWorkloadPlan "sha256:workload-a") $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [_clusterNode, chartNode] ->
                            expectRight
                                ( withChartWorkloadResource plan (plannedStepOperationKey chartNode) $ \resource ->
                                    ( chartWorkloadResourceKey resource
                                    , chartWorkloadResourceFrame resource
                                    , chartWorkloadActivationFrame resource
                                    , chartWorkloadReverseIdentity resource
                                    )
                                )
                                >>= ( @?=
                                        ( "core:deploy-chart"
                                        , "cluster"
                                        , "service"
                                        , ("demo", "demo-system", "workload/demo")
                                        )
                                    )
                        other -> assertFailure ("expected cluster and chart nodes, got " <> show (length other))
                first <- snapshotFor profile root config (chartWorkloadPlan "sha256:workload-a")
                second <- snapshotFor profile root config (chartWorkloadPlan "sha256:workload-b")
                assertBool "the workload declaration digest must affect canonical bytes" (stablePlanSnapshotBytes first /= stablePlanSnapshotBytes second)
                firstFrame <- snapshotFor profile root config (chartWorkloadPlanAt "service-a" "sha256:workload-a")
                secondFrame <- snapshotFor profile root config (chartWorkloadPlanAt "service-b" "sha256:workload-a")
                assertBool "the activation frame must affect canonical bytes" (stablePlanSnapshotBytes firstFrame /= stablePlanSnapshotBytes secondFrame)
        , testCase "the chart workload declaration's canonical bytes are the golden framing of its role fields" $
            withFoundation $ \_codec profile root config -> do
                snapshot <- snapshotFor profile root config (chartWorkloadPlan "sha256:workload-a")
                let word :: Word64 -> ByteString.ByteString
                    word = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE
                    text value =
                        let bytes = TextEncoding.encodeUtf8 value
                         in word (fromIntegral (ByteString.length bytes)) <> bytes
                    golden =
                        mconcat
                            [ text "chart-workloads"
                            , word 1
                            , text "chart-workload"
                            , word 10
                            , text "artifact-digest"
                            , text "sha256:chart"
                            , text "release"
                            , text "demo"
                            , text "namespace"
                            , text "demo-system"
                            , text "values-digest"
                            , text "sha256:values"
                            , text "image-identity"
                            , text "registry.example/demo@sha256:image"
                            , text "workload-key"
                            , text "workload/demo"
                            , text "workload-digest"
                            , text "sha256:workload-a"
                            , text "activation-frame"
                            , text "service"
                            , text "service-role"
                            , text "api"
                            , text "effects"
                            , word 2
                            , text "namespace:demo-system"
                            , text "deployment:demo"
                            ]
                assertBool "the chart declaration's canonical framing moved" (golden `ByteString.isInfixOf` stablePlanSnapshotBytes snapshot)
        , testCase "chart workload declarations require one exact same-frame cluster parent" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config chartWorkloadWithoutClusterPlan
                withProjectPlan profile root config drafts (const ())
                    @?= Left
                        (PlanResourceBindingMismatch "chart cluster parent" "one same-frame cluster dependency" "none")
        , testCase "a chart step with no workload declaration is refused at admission" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config undeclaredChartPlan
                withProjectPlan profile root config drafts (const ())
                    @?= Left
                        (PlanResourceBindingMismatch "chart workload declaration count" "one" "0")
        , testCase "a chart whose only cluster dependency is in another frame is refused as having no same-frame cluster parent" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config chartWorkloadCrossFrameClusterPlan
                withProjectPlan profile root config drafts (const ())
                    @?= Left
                        (PlanResourceBindingMismatch "chart cluster parent" "one same-frame cluster dependency" "none")
        , testCase "a second same-frame cluster dependency cannot reach chart admission because the step plan refuses duplicate cluster steps" $
            either
                Just
                (const Nothing)
                ( mkStepPlan
                    [ deployKindStep "first cluster" (StepFrame "cluster" "Cluster") (const (pure StepChanged))
                    , deployKindStep "second cluster" (StepFrame "cluster" "Cluster") (const (pure StepChanged))
                    , declaredChartStepIn (StepFrame "cluster" "Cluster")
                    ]
                )
                @?= Just (DuplicateStepIdentities [CoreStepIdentity DeployKindId])
        , testCase "execution terms carry the chart declaration only on the admitted chart node" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config (chartWorkloadPlan "sha256:workload-a") $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [clusterNode, chartNode] -> do
                            let declarationOf node =
                                    let (_, _, (_, _, _, _, declaration)) = TestLifecyclePlan.projectPlanExecutionTermsKernel plan node
                                     in fmap
                                            ( \(chart, TestDependency.ClusterKey cluster) ->
                                                ( chartArtifactDigestText (chartDeclarationArtifact chart)
                                                , chartReleaseText (chartDeclarationRelease chart)
                                                , chartNamespaceText (chartDeclarationNamespace chart)
                                                , chartValuesDigestText (chartDeclarationValuesDigest chart)
                                                , imageIdentityText (chartDeclarationImage chart)
                                                , workloadKeyText (chartDeclarationWorkloadKey chart)
                                                , workloadDigestText (chartDeclarationWorkloadDigest chart)
                                                , activationFrameText (chartDeclarationActivationFrame chart)
                                                , serviceRoleText (chartDeclarationServiceRole chart)
                                                , chartDeclarationEffects chart
                                                , cluster
                                                )
                                            )
                                            declaration
                            declarationOf clusterNode @?= Nothing
                            declarationOf chartNode
                                @?= Just
                                    ( "sha256:chart"
                                    , "demo"
                                    , "demo-system"
                                    , "sha256:values"
                                    , "registry.example/demo@sha256:image"
                                    , "workload/demo"
                                    , "sha256:workload-a"
                                    , "service"
                                    , "api"
                                    , ["namespace:demo-system", "deployment:demo"]
                                    , "core:deploy-kind"
                                    )
                        other -> assertFailure ("expected cluster and chart nodes, got " <> show (length other))
        , testCase "service activation placements are exact canonical plan declarations" $
            withFoundation $ \_codec profile root config -> do
                first <- snapshotFor profile root config (serviceActivationPlan "daemon-a" "accelerator" ["network-listen", "process-spawn"])
                second <- snapshotFor profile root config (serviceActivationPlan "daemon-b" "accelerator" ["network-listen", "process-spawn"])
                third <- snapshotFor profile root config (serviceActivationPlan "daemon-a" "accelerator" ["network-listen"])
                assertBool "the activation frame must affect canonical bytes" (stablePlanSnapshotBytes first /= stablePlanSnapshotBytes second)
                assertBool "the permitted effects must affect canonical bytes" (stablePlanSnapshotBytes first /= stablePlanSnapshotBytes third)
        , testCase "standalone service activation declarations refuse every malformed shape" $
            withFoundation $ \_codec profile root config -> do
                let refusal plan field expected observed = do
                        drafts <- draftsFor root config plan
                        withProjectPlan profile root config drafts (const ())
                            @?= Left (PlanResourceBindingMismatch field expected observed)
                    effectsRefusal effects =
                        refusal (serviceActivationPlan "daemon-a" "accelerator" effects) "service activation effects" "a non-empty unique set" "empty or duplicate"
                refusal (serviceActivationPlan "" "accelerator" ["process-spawn"]) "service activation frame" "non-empty" "empty"
                refusal (serviceActivationPlan "daemon-a" "" ["process-spawn"]) "service activation role" "non-empty" "empty"
                effectsRefusal []
                effectsRefusal ["a", "a"]
                effectsRefusal [""]
                refusal doubleServiceActivationPlan "service activation declaration count" "at most one per step" "2"
                refusal duplicateStandaloneActivationPlan "service activation frame" "unique" "duplicate"
        , testCase "service activation frames are unique across chart and standalone declarations" $
            withFoundation $ \_codec profile root config -> do
                drafts <- draftsFor root config collidingServiceActivationPlan
                withProjectPlan profile root config drafts (const ())
                    @?= Left
                        (PlanResourceBindingMismatch "service activation frame" "unique" "duplicate")
        , testCase "resource projection refuses wrong kinds, absent keys, and reversed edges" $
            withFoundation $ \_codec profile root config -> do
                providerKey <-
                    withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                        pure (plannedStepOperationKey (NonEmpty.head (forward plan)))
                withAdmittedProjectPlan profile root config singletonPlan $ \plan ->
                    withPlannedResourceOfKind
                        plan
                        ProviderResourceKind
                        providerKey
                        (const ())
                        @?= Left (PlanResourceOperationMissing "core:deploy-vm")
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, _clusterNode] -> do
                            withPlannedResourceOfKind
                                plan
                                ClusterResourceKind
                                (plannedStepOperationKey providerNode)
                                (const ())
                                @?= Left (PlanResourceKindMismatch "core:deploy-vm" "cluster")
                            let reversedEdge =
                                    joinPlan $
                                        withPlannedResourceOfKind
                                            plan
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedResourceOfKind
                                                        plan
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withPlannedEdge plan provider share (const ())
                                                        )
                                            )
                            reversedEdge
                                @?= Left
                                    ( PlanDependencyEdgeMissing
                                        "core:deploy-vm"
                                        "core:copy-source"
                                    )
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
        , testCase "closed resource families and edges project only from the exact plan" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, _clusterNode] -> do
                            let projected =
                                    joinPlan $
                                        withPlannedResourceOfKind
                                            plan
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedResourceOfKind
                                                        plan
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withPlannedEdge plan share provider $ \edge ->
                                                                ( plannedResourceKey provider
                                                                , plannedResourceFrame provider
                                                                , plannedResourceKey share
                                                                , plannedResourceFrame share
                                                                , plannedEdgeTargetKey edge
                                                                , plannedEdgeDependencyKey edge
                                                                )
                                                        )
                                            )
                            projected
                                @?= Right
                                    ( "core:deploy-vm"
                                    , "host"
                                    , "core:copy-source"
                                    , "provider"
                                    , "core:copy-source"
                                    , "core:deploy-vm"
                                    )
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
        , testCase "a PlannedStep reaches only its own resource and dependency prefix" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config resourceProjectionPlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, clusterNode] -> do
                            let localAlias =
                                    joinPlan $
                                        withPlannedStepResourceOfKind
                                            shareNode
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedStepResourceOfKind
                                                        shareNode
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withPlannedStepGuestAliasProjection
                                                                shareNode
                                                                provider
                                                                share
                                                                (\alias edge -> (plannedResourceKey alias, plannedEdgeDependencyKey edge))
                                                        )
                                            )
                                laterResource =
                                    withPlannedStepResourceOfKind
                                        shareNode
                                        ClusterResourceKind
                                        (plannedStepOperationKey clusterNode)
                                        (const ())
                            localAlias
                                @?= Right
                                    ( "core:deploy-vm/core:copy-source/guest-alias"
                                    , "core:copy-source"
                                    )
                            laterResource
                                @?= Left (PlanNodeResourceOutsidePrefix "core:deploy-kind")
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
        , testCase "provider guest alias projection requires the share node declaration" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config unprojectedResourcePlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [providerNode, shareNode, _clusterNode] -> do
                            let projected =
                                    joinPlan $
                                        withPlannedResourceOfKind
                                            plan
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedResourceOfKind
                                                        plan
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withProviderGuestAliasProjection
                                                                plan
                                                                provider
                                                                share
                                                                (\_ _ -> ())
                                                        )
                                            )
                            projected
                                @?= Left
                                    ( PlanProjectedOperationMissing
                                        "core:deploy-vm/core:copy-source/guest-alias"
                                    )
                        other -> assertFailure ("expected three projected nodes, got " <> show (length other))
        , testCase "provider guest alias projection refuses a share that does not depend on the provider" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config shareBeforeProviderResourcePlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [shareNode, providerNode, _clusterNode] -> do
                            let projected =
                                    joinPlan $
                                        withPlannedResourceOfKind
                                            plan
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedResourceOfKind
                                                        plan
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withProviderGuestAliasProjection plan provider share (\_ _ -> ())
                                                        )
                                            )
                            -- The absent dependency must refuse before the
                            -- intentionally absent alias declaration is checked.
                            projected
                                @?= Left (PlanDependencyEdgeMissing "core:copy-source" "core:deploy-vm")
                        other -> assertFailure ("expected share, provider, and cluster nodes, got " <> show (length other))
        , testCase "node guest alias projection checks membership before provider order and declaration" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config shareBeforeProviderResourcePlan $ \plan ->
                    case NonEmpty.toList (forward plan) of
                        [shareNode, providerNode, clusterNode] -> do
                            let reversedPrefix =
                                    joinPlan $
                                        withPlannedStepResourceOfKind
                                            clusterNode
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedStepResourceOfKind
                                                        clusterNode
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withPlannedStepGuestAliasProjection clusterNode provider share (\_ _ -> ())
                                                        )
                                            )
                                outsideSharePrefix =
                                    joinPlan $
                                        withPlannedResourceOfKind
                                            plan
                                            ProviderResourceKind
                                            (plannedStepOperationKey providerNode)
                                            ( \provider ->
                                                joinPlan $
                                                    withPlannedResourceOfKind
                                                        plan
                                                        DurableShareResourceKind
                                                        (plannedStepOperationKey shareNode)
                                                        ( \share ->
                                                            withPlannedStepGuestAliasProjection shareNode provider share (\_ _ -> ())
                                                        )
                                            )
                            reversedPrefix
                                @?= Left (PlanDependencyEdgeMissing "core:copy-source" "core:deploy-vm")
                            -- Plan-level resources reach this opener without an
                            -- earlier node-local resource lookup refusing them.
                            outsideSharePrefix
                                @?= Left (PlanNodeResourceOutsidePrefix "core:deploy-vm")
                        other -> assertFailure ("expected share, provider, and cluster nodes, got " <> show (length other))
        , testCase "topology retains ordered membership and matching parent/descent edges" $
            withFoundation $ \_codec profile root config ->
                withAdmittedProjectPlan profile root config topologyFixturePlan $ \plan -> do
                    let derived = topology plan
                    topologyFrameOrder derived
                        @?= NonEmpty.fromList
                            [("host", "Host"), ("guest", "Guest")]
                    topologyParentEdges derived @?= [("host", "guest")]
                    topologyDescentEdges derived
                        @?= [("host", "guest", localContext)]
                    topologyContainsFrame derived "host" @?= True
                    topologyContainsFrame derived "absent" @?= False
                    topologyFrameLabel derived "guest" @?= Just "Guest"
                    topologyParentFrame derived "host" @?= Nothing
                    topologyParentFrame derived "guest" @?= Just "host"
                    topologyDescentFrom derived "host"
                        @?= Just ("guest", localContext)
                    topologyDescentFrom derived "guest" @?= Nothing
        , testCase "a declared empty terminal child is a digest-bound frame with no node and no descent" $
            withFoundation $ \_codec profile root config -> do
                let host = StepFrame "host" "Host"
                    entering frame = descendsVia localContext (declaresEmptyChildFrame frame (ensureStep "enter" "enter the empty child" host (const (pure StepChanged))))
                withAdmittedProjectPlan profile root config (expectStepPlan [entering (StepFrame "empty" "Empty")]) $ \plan ->
                    withAdmittedProjectPlan profile root config (expectStepPlan [entering (StepFrame "other-empty" "Empty")]) $ \other -> do
                        let derived = topology plan
                        topologyFrameOrder derived @?= NonEmpty.fromList [("host", "Host"), ("empty", "Empty")]
                        topologyDescentFrom derived "host" @?= Just ("empty", localContext)
                        topologyDescentFrom derived "empty" @?= Nothing
                        topologyParentFrame derived "empty" @?= Just "host"
                        [plannedStepFrameId planned | planned <- NonEmpty.toList (forward plan)] @?= ["host"]
                        let snapshot = renderSnapshot plan
                        assertBool
                            "the empty child's identity changes the plan digest"
                            (stablePlanSnapshotDigest snapshot /= stablePlanSnapshotDigest (renderSnapshot other))
                        _ <- expectRight (TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest snapshot) (stablePlanSnapshotDigest snapshot) (Just (stablePlanSnapshotConfigDigest snapshot)) (Just (stablePlanSnapshotBytes snapshot)))
                        pure ()
                let plain = ensureStep "plain" "no descent" host (const (pure StepChanged))
                    guest = StepFrame "guest" "Guest"
                    refusal label expected stepsUnderTest = case mkStepPlan stepsUnderTest of
                        Left failure | expected failure -> pure ()
                        other -> assertFailure (label <> ": " <> either show (const "admitted") other)
                refusal
                    "a declaration without a descent"
                    (\failure -> case failure of MisplacedEmptyChildFrame 1 -> True; _ -> False)
                    [declaresEmptyChildFrame (StepFrame "empty" "Empty") plain]
                refusal
                    "a declaration on an outer frame"
                    (\failure -> case failure of MisplacedEmptyChildFrame 1 -> True; _ -> False)
                    [ descendsVia localContext (declaresEmptyChildFrame (StepFrame "empty" "Empty") (ensureStep "outer" "outer" host (const (pure StepChanged))))
                    , ensureStep "inner" "inner" guest (const (pure StepChanged))
                    ]
                refusal
                    "a second declaration"
                    (\failure -> case failure of MisplacedEmptyChildFrame _ -> True; _ -> False)
                    [entering (StepFrame "empty" "Empty"), declaresEmptyChildFrame (StepFrame "empty-b" "Empty") plain]
                refusal
                    "a reused frame identity"
                    (\failure -> case failure of InvalidEmptyChildFrame "host" -> True; _ -> False)
                    [entering (StepFrame "host" "Host")]
                refusal
                    "an unnamed frame"
                    (\failure -> case failure of InvalidEmptyChildFrame "" -> True; _ -> False)
                    [entering (StepFrame "" "Empty")]
                refusal
                    "an innermost descent without a declared empty child"
                    (\failure -> case failure of DescentFromInnermostFrame "host" -> True; _ -> False)
                    [descendsVia localContext plain]
        , testCase "exactly one private module renders the canonical reverse adapter" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                preparation <- readFile' (packageRoot </> "internal" </> "reverse-descent" </> "HostBootstrap" </> "Teardown" </> "Preparation.hs")
                internal <- readModuleSource packageRoot "HostBootstrap.Teardown.Internal"
                executor <- readFile' (packageRoot </> "internal" </> "reverse-executor" </> "HostBootstrap" </> "Teardown" </> "Executor" </> "Internal.hs")
                -- A rendering frames the domain as text; the failed-Up decoder only compares it.
                let rendering = "Text \"hostbootstrap/reverse-descent-adapter\""
                    count source = length (filter (rendering `isInfixOf`) (lines source))
                (count preparation, count internal, count executor) @?= (1, 0, 0)
                assertBool
                    "the shared adapter fixes the three terminal outcomes"
                    ("[adapterWord 3, adapterText \"released\", adapterText \"foreign-retained\", adapterText \"refused\"]" `isInfixOf` preparation)
                assertBool
                    "the root producer renders through the shared adapter"
                    ("renderReverseAdapterKernel childPlanDigest (projectVerbName verb) parent child expected" `isInfixOf` internal)
                assertBool
                    "the child verifier renders through the shared adapter"
                    ("renderReverseAdapterKernel planDigest (projectVerbName verb) parent child expected" `isInfixOf` executor)
                assertBool
                    "the executor does not import the root reverse-descent substrate"
                    (not ("import HostBootstrap.Teardown.Internal" `isInfixOf` executor))
        , testCase "a recovery observer's identity and revision are bound by the admitted plan" $
            withFoundation $ \_codec profile root config -> do
                let host = StepFrame "host" "Host"
                    observed identity revision = case mkRecoveryObserver identity revision NoDelayedEffect (\_ _ -> pure RecoveryEffectAbsent) of
                        Right observer -> observesRecoveryWith observer (deployVMStep "launch" host (const (pure StepChanged)))
                        Left failure -> error failure
                withAdmittedProjectPlan profile root config (expectStepPlan [observed "vm-inspector" 1]) $ \first ->
                    withAdmittedProjectPlan profile root config (expectStepPlan [observed "vm-inspector" 2]) $ \revised ->
                        withAdmittedProjectPlan profile root config (expectStepPlan [deployVMStep "launch" host (const (pure StepChanged))]) $ \bare -> do
                            let snapshot = renderSnapshot first
                                digest = stablePlanSnapshotDigest
                            assertBool "the observer revision changes the plan digest" (digest snapshot /= digest (renderSnapshot revised))
                            assertBool "declaring an observer changes the plan digest" (digest snapshot /= digest (renderSnapshot bare))
                            let bound plan operation =
                                    fmap
                                        (\(frame, _, observer) -> (frame, recoveryObserverIdentity observer, recoveryObserverRevision observer))
                                        (TestLifecyclePlan.plannedRecoveryObserverKernel plan operation)
                            bound first "core:deploy-vm" @?= Just ("host", "vm-inspector", 1)
                            bound revised "core:deploy-vm" @?= Just ("host", "vm-inspector", 2)
                            bound bare "core:deploy-vm" @?= Nothing
                            bound first "project:launch" @?= Nothing
                            _ <- expectRight (TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest snapshot) (digest snapshot) (Just (stablePlanSnapshotConfigDigest snapshot)) (Just (stablePlanSnapshotBytes snapshot)))
                            pure ()
        , testCase "renderSnapshot is deterministic across fresh local plan identities" $
            withFoundation $ \_codec profile root config -> do
                first <- snapshotFor profile root config topologyFixturePlan
                second <- snapshotFor profile root config topologyFixturePlan
                first @?= second
        , testCase "stable snapshot accessors expose exact admitted identities and derived digest" $
            withFoundation $ \_codec profile root config -> do
                snapshot <- snapshotFor profile root config topologyFixturePlan
                stablePlanSnapshotFormatVersion snapshot @?= 11
                stablePlanSnapshotRoot snapshot
                    @?= canonicalProjectRootPath root
                stablePlanSnapshotSpecDigest snapshot
                    @?= validatedConfigSpecDigest config
                stablePlanSnapshotConfigDigest snapshot
                    @?= validatedConfigDigest config
                stablePlanSnapshotDigest snapshot
                    @?= ( validatedConfigSpecDigest config
                            <> ":"
                            <> sha256Text (stablePlanSnapshotBytes snapshot)
                        )
        , testCase "the shared snapshot representation preserves a genuine canonical writer input" $
            withSnapshotPlan singletonPlan $ \store project _authority unbound _spec root _config _drafts plan -> do
                let stable = renderSnapshot plan
                    canonical = Fixture.canonicalSnapshotFromProjectPlan plan
                    expectedDisplay = "CanonicalPlanSnapshot<v11, " <> Text.unpack (stablePlanSnapshotDigest stable) <> ">"
                Reconcile.canonicalPlanSnapshotFormatVersion @?= 11
                stablePlanSnapshotFormatVersion stable @?= 11
                Reconcile.canonicalPlanSnapshotRoot canonical @?= canonicalProjectRootPath root
                Reconcile.canonicalPlanSnapshotSpecDigest canonical @?= stablePlanSnapshotSpecDigest stable
                Reconcile.canonicalPlanSnapshotConfigDigest canonical @?= stablePlanSnapshotConfigDigest stable
                Reconcile.canonicalPlanSnapshotBytes canonical @?= stablePlanSnapshotBytes stable
                Reconcile.canonicalPlanSnapshotDigest canonical @?= stablePlanSnapshotDigest stable
                show canonical @?= expectedDisplay
                show stable @?= expectedDisplay
                _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                key <- expectRight (fixtureSnapshotKey project (unboundRunLeaseRunText unbound))
                observed <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session key)
                record <- maybe (assertFailure "the shared canonical writer produced no snapshot") pure observed
                recordVersionWord (protectedRecordVersion record) @?= 1
                protectedRecordBytes record
                    @?= deliverySnapshotEnvelope stable (stablePlanSnapshotDigest stable) (stablePlanSnapshotBytes stable)
                before <- readAllProtectedRecords store
                callbacks <- newIORef (0 :: Int)
                verified <- verifyPlanSnapshot unbound $ \snapshot -> do
                    modifyIORef' callbacks (+ 1)
                    pure
                        ( Right
                            ( planSnapshotRevision snapshot
                            , planSnapshotSpecDigest snapshot
                            , planSnapshotPlanDigest snapshot
                            , planSnapshotConfigDigest snapshot
                            , planSnapshotCanonicalBytes snapshot
                            )
                        )
                verified
                    @?= Right
                        ( 1
                        , stablePlanSnapshotSpecDigest stable
                        , stablePlanSnapshotDigest stable
                        , Just (stablePlanSnapshotConfigDigest stable)
                        , Just (stablePlanSnapshotBytes stable)
                        )
                readIORef callbacks >>= (@?= 1)
                readAllProtectedRecords store >>= (@?= before)
        , testCase "coordinated canonical-root and draft substitution changes the stable snapshot" $
            withFoundation $ \_codec profile root config -> do
                original <- snapshotFor profile root config singletonPlan
                withSystemTempDirectory "hostbootstrap-project-plan-other-canonical-root" $ \directory -> do
                    rooted <-
                        withCanonicalProjectRoot
                            (directory </> "fixture.dhall")
                            directory
                            ( \otherRoot -> do
                                substituted <- snapshotFor profile otherRoot config singletonPlan
                                stablePlanSnapshotRoot substituted
                                    @?= canonicalProjectRootPath otherRoot
                                assertBool
                                    "a coordinated root-and-draft substitution retained canonical bytes"
                                    ( stablePlanSnapshotBytes original
                                        /= stablePlanSnapshotBytes substituted
                                    )
                                assertBool
                                    "a coordinated root-and-draft substitution retained the stable digest"
                                    ( stablePlanSnapshotDigest original
                                        /= stablePlanSnapshotDigest substituted
                                    )
                            )
                    either (fail . show) pure rooted
        , testCase "canonical bytes carry the header, version, and explicit collection counts" $
            withFoundation $ \_codec profile root config -> do
                snapshot <- snapshotFor profile root config projectedOperationPlan
                let bytes = stablePlanSnapshotBytes snapshot
                ByteString.take 18 bytes @?= ByteStringChar8.pack "HOSTBOOTSTRAP-PLAN"
                ByteString.take 8 (ByteString.drop 18 bytes)
                    @?= encodedWord64 11
                assertBool
                    "the step collection lacked its explicit count"
                    (framedCount "steps" 1 `ByteString.isInfixOf` bytes)
                assertBool
                    "the projected-operation collection lacked its explicit count"
                    (framedCount "projected-operations" 1 `ByteString.isInfixOf` bytes)
        , testCase "explicit resource membership preserves the reverse adapter and projected members" $
            withFoundation $ \_codec profile root config -> do
                let withoutOwnRecord =
                        expectStepPlan (map withoutOwnResourceRecord (NonEmpty.toList (stepPlanSteps projectedOperationPlan)))
                    admit snapshot =
                        expectRight $
                            TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel
                                (stablePlanSnapshotSpecDigest snapshot)
                                (stablePlanSnapshotDigest snapshot)
                                (Just (stablePlanSnapshotConfigDigest snapshot))
                                (Just (stablePlanSnapshotBytes snapshot))
                ordinary <- snapshotFor profile root config projectedOperationPlan
                declared <- snapshotFor profile root config withoutOwnRecord
                stablePlanSnapshotFormatVersion ordinary @?= 11
                stablePlanSnapshotFormatVersion declared @?= 12
                assertBool "membership is bound by the snapshot digest" (stablePlanSnapshotDigest ordinary /= stablePlanSnapshotDigest declared)
                old <- admit ordinary
                new <- admit declared
                TestLifecyclePlan.canonicalPlanResourceMembersKernel old
                    @?= Right [("host", "core:context-init"), ("host", "core:context-init/relation")]
                TestLifecyclePlan.canonicalPlanResourceMembersKernel new
                    @?= Right [("host", "core:context-init/relation")]
                let reverseFrames = Right [("host", ["core:context-init", "core:context-init/relation"], "project-managed", 1)]
                TestLifecyclePlan.canonicalPlanRecoveryFramesKernel old @?= reverseFrames
                TestLifecyclePlan.canonicalPlanRecoveryFramesKernel new @?= reverseFrames
        , testCase "native provider reverse binds only the provider and its contained operations" assertNativeProviderReverseEncoding
        , testCase "projected stable operation keys are snapshot material" $
            withFoundation $ \_codec profile root config -> do
                ordinary <- snapshotFor profile root config singletonPlan
                projected <- snapshotFor profile root config projectedOperationPlan
                assertBool
                    "a projected operation did not change canonical bytes"
                    ( stablePlanSnapshotBytes ordinary
                        /= stablePlanSnapshotBytes projected
                    )
                assertBool
                    "a projected operation did not change the stable digest"
                    ( stablePlanSnapshotDigest ordinary
                        /= stablePlanSnapshotDigest projected
                    )
                withAdmittedProjectPlan profile root config projectedOperationPlan $ \plan ->
                    map
                        (map (Text.pack . operationKeyText) . plannedStepProjectedOperationKeys)
                        (NonEmpty.toList (forward plan))
                        @?= [["core:context-init/relation"]]
        , testCase "executable callbacks are absent from stable snapshot bytes" $
            withFoundation $ \_codec profile root config -> do
                changed <- snapshotFor profile root config singletonPlan
                unchanged <- snapshotFor profile root config callbackReplacementPlan
                stablePlanSnapshotBytes changed
                    @?= stablePlanSnapshotBytes unchanged
                stablePlanSnapshotDigest changed
                    @?= stablePlanSnapshotDigest unchanged
        , testCase "length framing separates adjacent frame field boundaries" $
            withFoundation $ \_codec profile root config -> do
                forM_
                    [ ("|", ("f|x", "L"), ("f", "x|L"))
                    , ("", ("fx", "L"), ("f", "xL"))
                    ]
                    ( \(separator, (firstId, firstLabel), (secondId, secondLabel)) -> do
                        (firstId <> separator <> firstLabel) @?= (secondId <> separator <> secondLabel)
                        first <- snapshotFor profile root config (framedLabelPlan firstId firstLabel)
                        second <- snapshotFor profile root config (framedLabelPlan secondId secondLabel)
                        let firstBytes = stablePlanSnapshotBytes first
                            secondBytes = stablePlanSnapshotBytes second
                            frameRecord fid label =
                                framedCount "frame" 2
                                    <> framedText "id"
                                    <> framedText (Text.pack fid)
                                    <> framedText "label"
                                    <> framedText (Text.pack label)
                        assertBool "distinct length-framed fields collapsed" (firstBytes /= secondBytes)
                        -- Fixed field tags also distinguish these records.
                        -- Check each value's framing directly, rather than
                        -- claiming inequality alone proves its presence.
                        assertBool
                            "the first frame record lost an explicit BE64 value length"
                            (frameRecord firstId firstLabel `ByteString.isInfixOf` firstBytes)
                        assertBool
                            "the second frame record lost an explicit BE64 value length"
                            (frameRecord secondId secondLabel `ByteString.isInfixOf` secondBytes)
                    )
        , testGroup
            "canonical filesystem root encoding"
            [ conditionalCase
                surrogateDirectoryFamily
                surrogateDirectorySupported
                "canonical filesystem roots preserve surrogate and replacement-character identity"
                assertFilesystemRootEncoding
                assertSurrogateDirectoryRefusal
            ]
        , testCase "fixed admitted input has golden canonical bytes under its exact root" $
            withFoundation $ \codec profile root _config -> do
                let fixedValue =
                        Fixture.defaultProjectConfig
                            "golden-project"
                            "/golden-root"
                            Context.HostOrchestrator
                admitted <-
                    withValidatedConfig codec fixedValue $ \_wire fixedConfig -> do
                        snapshot <- snapshotFor profile root fixedConfig projectedOperationPlan
                        hexBytes (stablePlanSnapshotBytes snapshot)
                            @?= goldenSnapshotBytesHex (canonicalProjectRootPath root)
                either fail pure admitted
        , testCase "verified exact snapshot mints a same-spec local plan-digest binding" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    (stablePlanSnapshotSpecDigest stable)
                    (stablePlanSnapshotDigest stable)
                    (stablePlanSnapshotConfigDigest stable)
                    (stablePlanSnapshotBytes stable)
                bound <-
                    withPlanDigestBinding unbound plan $ \verified _binding ->
                        pure
                            ( planSnapshotSpecDigest verified
                            , planSnapshotPlanDigest verified
                            )
                bound
                    @?= Right
                        ( stablePlanSnapshotSpecDigest stable
                        , stablePlanSnapshotDigest stable
                        )
        , testCase "a locally bound snapshot preserves the verified canonical bytes" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    (stablePlanSnapshotSpecDigest stable)
                    (stablePlanSnapshotDigest stable)
                    (stablePlanSnapshotConfigDigest stable)
                    (stablePlanSnapshotBytes stable)
                produced <-
                    withFreshBoundPlanSnapshot unbound plan $ \verified bound _binding ->
                        pure
                            ( planSnapshotCanonicalBytes verified
                            , boundPlanSnapshotBytes bound
                            )
                produced
                    @?= Right
                        ( Just (stablePlanSnapshotBytes stable)
                        , stablePlanSnapshotBytes stable
                        )
        , testCase "a verified snapshot and its local bound evidence are produced as one indexed triple" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    (stablePlanSnapshotSpecDigest stable)
                    (stablePlanSnapshotDigest stable)
                    (stablePlanSnapshotConfigDigest stable)
                    (stablePlanSnapshotBytes stable)
                produced <-
                    withFreshBoundPlanSnapshot unbound plan pairedSnapshotEvidence
                produced
                    @?= Right
                        ( stablePlanSnapshotSpecDigest stable
                        , stablePlanSnapshotDigest stable
                        , stablePlanSnapshotBytes stable
                        )
        , testCase "binding rejects a verified snapshot with another specification digest" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    "other-specification"
                    (stablePlanSnapshotDigest stable)
                    (stablePlanSnapshotConfigDigest stable)
                    (stablePlanSnapshotBytes stable)
                bound <- withPlanDigestBinding unbound plan (\_ _ -> pure ())
                bound
                    @?= Left
                        ( SnapshotVerificationError
                            ( ModeSnapshotMismatch
                                (stablePlanSnapshotSpecDigest stable)
                                "other-specification"
                            )
                        )
        , testCase "binding rejects a verified snapshot with another configuration digest" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    (stablePlanSnapshotSpecDigest stable)
                    (stablePlanSnapshotDigest stable)
                    "other-configuration"
                    (stablePlanSnapshotBytes stable)
                bound <- withPlanDigestBinding unbound plan (\_ _ -> pure ())
                bound
                    @?= Left
                        ( SnapshotVerificationError
                            ( ModeSnapshotMismatch
                                (stablePlanSnapshotConfigDigest stable)
                                "other-configuration"
                            )
                        )
        , testCase "binding rejects different canonical bytes under matching digest terms" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    (stablePlanSnapshotSpecDigest stable)
                    (stablePlanSnapshotDigest stable)
                    (stablePlanSnapshotConfigDigest stable)
                    (stablePlanSnapshotBytes stable <> ByteString.singleton 0)
                bound <- withPlanDigestBinding unbound plan (\_ _ -> pure ())
                bound
                    @?= Left
                        ( SnapshotVerificationError
                            ( ModeSnapshotMismatch
                                "the indexed plan's exact canonical bytes"
                                "different canonical bytes"
                            )
                        )
        , testCase "binding rejects another stable plan digest under matching canonical bytes" $
            withSnapshotPlan singletonPlan $ \store project _root unbound _spec _canonicalRoot _config _drafts plan -> do
                let stable = renderSnapshot plan
                writeRawPlanSnapshot
                    store
                    project
                    (unboundRunLeaseRunText unbound)
                    (stablePlanSnapshotSpecDigest stable)
                    "other-plan-digest"
                    (stablePlanSnapshotConfigDigest stable)
                    (stablePlanSnapshotBytes stable)
                bound <- withPlanDigestBinding unbound plan (\_ _ -> pure ())
                bound
                    @?= Left
                        ( SnapshotVerificationError
                            ( ModeSnapshotMismatch
                                (stablePlanSnapshotDigest stable)
                                "other-plan-digest"
                            )
                        )
        , testCase "plan admission rejects the same project and epoch from another protected store before writing" $
            withSnapshotPlan singletonPlan $ \_storeA project rootA _unboundA _spec _canonicalRoot _config _drafts plan ->
                withSystemTempDirectory "hostbootstrap-plan-origin-store-b" $ \directory -> do
                    storeB <- openProtectedStore (directory </> "protected") >>= either (fail . show) pure
                    continued <- newIORef (0 :: Int)
                    second <-
                        withProductionRoot storeB project ProjectUp $ \productionRoot -> do
                            let unboundB = productionRootUnboundLease productionRoot
                                epochA = brokerEpochWord (rootAuthorityEpoch rootA)
                                epochB =
                                    brokerEpochWord
                                        (rootAuthorityEpoch (productionRootAuthority productionRoot))
                            epochB @?= epochA
                            outcome <-
                                withPersistedPlanSnapshot
                                    (productionRootAuthority productionRoot)
                                    unboundB
                                    plan
                                    (\_ _ _ _ _ -> modifyIORef' continued (+ 1))
                            pure (Right (outcome, unboundRunLeaseRunText unboundB))
                    (outcome, runName) <- either (fail . show) pure second
                    case outcome of
                        Left
                            ( SnapshotVerificationError
                                    (ModeEvidenceMismatch "plan store" expected observed)
                                ) -> assertBool "store identities differ" (expected /= observed)
                        other -> assertFailure ("expected plan-store refusal, observed " <> show other)
                    key <-
                        either
                            (fail . show)
                            pure
                            (fixtureSnapshotKey project runName)
                    observed <-
                        withProtectedEntry storeB $ \session ->
                            readProtectedRecord session key
                    either (fail . show) pure observed >>= (@?= Nothing)
                    readIORef continued >>= (@?= 0)
        , testGroup "persisted two-coordinate container delivery" deliverySnapshotCases
        , testGroup
            "exact recovered Production project plan"
            recoveredProductionProjectPlanCases
        , sourceBoundaryTests
        ]

surrogateDirectoryFamily :: [String]
surrogateDirectoryFamily = ["indexed project-plan foundation", "canonical filesystem root encoding"]

data SurrogateDirectoryCapability
    = SurrogateDirectoryAvailable
    | SurrogateDirectoryRefused FilePath IOException
    | SurrogateDirectoryProbeFailed IOException

-- The manifest and the case share one real filesystem observation. A failed
-- control or cleanup is retained as a test failure, never a filename refusal.
{-# NOINLINE surrogateDirectoryCapability #-}
surrogateDirectoryCapability :: SurrogateDirectoryCapability
surrogateDirectoryCapability = unsafePerformIO $ do
    observed <- try @IOException $
        withSystemTempDirectory "hostbootstrap-surrogate-directory" $ \directory -> do
            let control = directory </> "ascii-control"
                attemptedPath = directory </> ('r' : ['\xDC80'])
            createDirectory control
            controlExists <- doesDirectoryExist control
            if not controlExists
                then ioError (userError "the ASCII directory control was not created")
                else do
                    attempted <- try @IOException (createDirectory attemptedPath)
                    pure $ case attempted of
                        Right () -> SurrogateDirectoryAvailable
                        Left failure
                            | ioeGetErrorType failure == InvalidArgument ->
                                SurrogateDirectoryRefused attemptedPath failure
                            | otherwise -> SurrogateDirectoryProbeFailed failure
    pure (either SurrogateDirectoryProbeFailed id observed)

surrogateDirectorySupported :: Bool
surrogateDirectorySupported = case surrogateDirectoryCapability of
    SurrogateDirectoryAvailable -> True
    _ -> False

assertSurrogateDirectoryRefusal :: IO ()
assertSurrogateDirectoryRefusal = case surrogateDirectoryCapability of
    SurrogateDirectoryRefused attemptedPath failure -> do
        takeFileName attemptedPath @?= ('r' : ['\xDC80'])
        ioeGetErrorType failure @?= InvalidArgument
        putStrLn
            ( "Unsupported: createDirectory refused a lone-surrogate filename: "
                <> show attemptedPath
                <> " ("
                <> show (ioeGetErrorType failure)
                <> ")"
                <> "; DEVELOPMENT_PLAN/rationale.md#a-root-encoder-is-tested-through-a-real-filesystem-root"
            )
    SurrogateDirectoryProbeFailed failure ->
        assertFailure ("the filesystem capability probe failed: " <> show failure)
    SurrogateDirectoryAvailable ->
        assertFailure "the filesystem accepted the surrogate filename but selected its refusal branch"

assertFilesystemRootEncoding :: IO ()
assertFilesystemRootEncoding =
    withFoundation $ \_codec profile parent config -> do
        let directory = canonicalProjectRootPath parent
            surrogatePath = directory </> ('r' : ['\xDC80'])
            replacementPath = directory </> ('r' : ['\xFFFD'])
        createDirectory surrogatePath
        createDirectory replacementPath
        firstRooted <-
            withCanonicalProjectRoot (directory </> "fixture.dhall") surrogatePath $ \root -> do
                let path = canonicalProjectRootPath root
                assertBool "canonicalization lost the literal surrogate" ('\xDC80' `elem` path)
                snapshot <- snapshotFor profile root config singletonPlan
                pure (path, snapshot)
        secondRooted <-
            withCanonicalProjectRoot (directory </> "fixture.dhall") replacementPath $ \root -> do
                let path = canonicalProjectRootPath root
                assertBool "canonicalization lost the replacement character" ('\xFFFD' `elem` path)
                snapshot <- snapshotFor profile root config singletonPlan
                pure (path, snapshot)
        (firstPath, first) <- expectRight firstRooted
        (secondPath, second) <- expectRight secondRooted
        stablePlanSnapshotRoot first @?= firstPath
        stablePlanSnapshotRoot second @?= secondPath
        stablePlanSnapshotConfigDigest first @?= stablePlanSnapshotConfigDigest second
        assertBool "the distinct filesystem roots collapsed in snapshot bytes" (stablePlanSnapshotBytes first /= stablePlanSnapshotBytes second)
        assertBool "the distinct filesystem roots retained one snapshot digest" (stablePlanSnapshotDigest first /= stablePlanSnapshotDigest second)
        firstPayload <- snapshotRootPayload first
        secondPayload <- snapshotRootPayload second
        let wordsIn payload =
                [ByteString.take 4 (ByteString.drop offset payload) | offset <- [0, 4 .. ByteString.length payload - 4]]
        ByteString.length firstPayload `mod` 4 @?= 0
        ByteString.length secondPayload `mod` 4 @?= 0
        assertBool
            "the production root frame lost big-endian code point 0x0000DC80"
            (ByteString.pack [0, 0, 0xdc, 0x80] `elem` wordsIn firstPayload)
        assertBool
            "the production replacement-root frame lost big-endian code point 0x0000FFFD"
            (ByteString.pack [0, 0, 0xff, 0xfd] `elem` wordsIn secondPayload)

-- Open only the first root frame of bytes emitted by the production encoder.
snapshotRootPayload :: StablePlanSnapshot -> IO ByteString.ByteString
snapshotRootPayload snapshot = do
    let prefix =
            "HOSTBOOTSTRAP-PLAN"
                <> encodedWord64 (stablePlanSnapshotFormatVersion snapshot)
                <> framedText "root"
    framed <-
        maybe
            (assertFailure "the production snapshot has no leading canonical root frame")
            pure
            (ByteString.stripPrefix prefix (stablePlanSnapshotBytes snapshot))
    let (rawLength, afterLength) = ByteString.splitAt 8 framed
        payloadLength = ByteString.foldl' (\count byte -> count * 256 + fromIntegral byte) 0 rawLength :: Word64
    ByteString.length rawLength @?= 8
    assertBool "the production root length exceeds its available bytes" (payloadLength <= fromIntegral (ByteString.length afterLength))
    pure (ByteString.take (fromIntegral payloadLength) afterLength)

deliverySnapshotCases :: [TestTree]
deliverySnapshotCases =
    [ testCase "provider descriptions survive persisted structural recovery" $ do
        native <- makeAbsolute "."
        let frame = StepFrame "host" "Host"
            descriptions =
                [ IncusProviderProbe "instance" "image" "guard" native 2 "2GiB" "4GiB"
                , LimaProviderProbe "instance" 2 "2GiB" "4GiB" native "/guest"
                , Wsl2ProviderProbe "instance" 2 "2GiB" "4GiB" native "/guest"
                ]
        forM_ descriptions $ \description -> do
            let graph = expectStepPlan [declaresProviderProbe description (deployVMStep "provider" frame (const (pure StepChanged)))]
            withSnapshotPlan graph $ \store project root unbound _spec _canonicalRoot _config _drafts plan -> do
                let bytes = stablePlanSnapshotBytes (renderSnapshot plan)
                persisted <- withPersistedPlanSnapshot root unbound plan (\_ _ _ _ _ -> pure ())
                either (fail . show) pure persisted
                recovered <- withBoundPlanSnapshot store project (\_ -> assertFailure "unexpected terminal snapshot") (\_ _ _ verified _ _ _ -> pure (planSnapshotCanonicalBytes verified))
                recovered @?= Right (Just bytes)
    , testCase "a two-field delivery survives public persistence and exact recovery" $
        withSnapshotPlan deliverySnapshotPlan $ \store project root unbound _spec _canonicalRoot _config _drafts plan -> do
            let stable = renderSnapshot plan
                expectedBytes = stablePlanSnapshotBytes stable
            NonEmpty.length (forward plan) @?= 2
            stablePlanSnapshotFormatVersion stable @?= 11
            assertBool
                "the persisted fixture contains its two-field delivery record"
                (framedCount "config-delivery" 2 `ByteString.isInfixOf` expectedBytes)
            persisted <- withPersistedPlanSnapshot root unbound plan (\_ _ _ _ _ -> pure ())
            either (fail . show) pure persisted
            before <- readAllProtectedRecords store
            callbacks <- newIORef (0 :: Int)
            recovered <-
                withBoundPlanSnapshot
                    store
                    project
                    (\_ -> assertFailure "the delivering snapshot entered the terminal callback")
                    ( \exactRoot modeLease boundLease verified bound binding recovery -> do
                        modifyIORef' callbacks (+ 1)
                        pure
                            ( withRecoveredProductionLifecycleProfile
                                exactRoot
                                modeLease
                                boundLease
                                verified
                                bound
                                binding
                                recovery
                                ( \profile ->
                                    ( planSnapshotCanonicalBytes verified
                                    , boundPlanSnapshotBytes bound
                                    , recoveredProductionProfileCanonicalBytes profile
                                    )
                                )
                            )
                    )
            recovered @?= Right (Right (Just expectedBytes, expectedBytes, expectedBytes))
            readIORef callbacks >>= (@?= 1)
            readAllProtectedRecords store >>= (@?= before)
    , refusalCase
        "a rehashed version-10 delivery record with three fields is refused"
        "the canonical config-delivery field count is malformed"
        (replaceCanonicalFragment (framedCount "config-delivery" 2) (framedCount "config-delivery" 3))
    , refusalCase
        "a rehashed snapshot with multiple provider probes is refused"
        "the canonical provider probe count is malformed"
        ( \bytes -> do
            let original = framedCount "provider-probes" 0
                (prefix, remainder) = ByteString.breakSubstring original bytes
            assertBool "the provider probe list is present" (not (ByteString.null remainder))
            pure (prefix <> framedCount "provider-probes" 2 <> ByteString.drop (ByteString.length original) remainder)
        )
    , refusalCase
        "a rehashed snapshot with multiple share probes is refused"
        "the canonical share probe count is malformed"
        ( \bytes -> do
            let original = framedCount "share-probes" 0
                (prefix, remainder) = ByteString.breakSubstring original bytes
            assertBool "the share probe list is present" (not (ByteString.null remainder))
            pure (prefix <> framedCount "share-probes" 2 <> ByteString.drop (ByteString.length original) remainder)
        )
    , refusalCase
        "a rehashed version-9 header cannot admit a current two-field delivery"
        "the canonical plan version is unsupported"
        ( replaceCanonicalFragment
            ("HOSTBOOTSTRAP-PLAN" <> encodedWord64 11)
            ("HOSTBOOTSTRAP-PLAN" <> encodedWord64 9)
        )
    , refusalCase
        "a rehashed legacy version-7 delivery snapshot is refused"
        "the canonical plan version is unsupported"
        ( \bytes -> do
            let currentPrefix = framedCount "config-delivery" 2 <> framedText "write-path" <> framedText "/app/config.dhall"
                legacyPrefix =
                    framedCount "config-delivery" 3
                        <> framedText "write-path"
                        <> framedText "/app/config.dhall"
                        <> framedText "exec-path"
                        <> framedText "/app/project"
            legacy <- replaceCanonicalFragment currentPrefix legacyPrefix bytes
            replaceCanonicalFragment
                ("HOSTBOOTSTRAP-PLAN" <> encodedWord64 11)
                ("HOSTBOOTSTRAP-PLAN" <> encodedWord64 7)
                legacy
        )
    ]
  where
    refusalCase label reason mutate = testCase label $
        withSnapshotPlan deliverySnapshotPlan $ \store project root unbound _spec _canonicalRoot _config _drafts plan -> do
            let stable = renderSnapshot plan
                runName = unboundRunLeaseRunText unbound
                specDigest = stablePlanSnapshotSpecDigest stable
            NonEmpty.length (forward plan) @?= 2
            persisted <- withPersistedPlanSnapshot root unbound plan (\_ _ _ _ _ -> pure ())
            either (fail . show) pure persisted
            changedBytes <- mutate (stablePlanSnapshotBytes stable)
            assertBool "the negative fixture changes canonical bytes" (changedBytes /= stablePlanSnapshotBytes stable)
            let changedDigest = specDigest <> ":" <> sha256Text changedBytes
                epoch = Text.pack (show (brokerEpochWord (rootAuthorityEpoch root)))
            snapshotKey <- either (fail . show) pure (fixtureSnapshotKey project runName)
            leaseKey <- either (fail . show) pure (fixtureLeaseKey project runName)
            replaceSnapshotTestRecord
                store
                leaseKey
                (TextEncoding.encodeUtf8 (Text.intercalate "\t" ["bound", epoch, specDigest, changedDigest]))
            replaceSnapshotTestRecord
                store
                snapshotKey
                (deliverySnapshotEnvelope stable changedDigest changedBytes)
            before <- readAllProtectedRecords store
            callbacks <- newIORef (0 :: Int)
            outcome <-
                withBoundPlanSnapshot
                    store
                    project
                    (\_ -> modifyIORef' callbacks (+ 1))
                    (\_ _ _ _ _ _ _ -> modifyIORef' callbacks (+ 1))
            outcome @?= Left (SnapshotVerificationError (ModeMalformedCanonicalSnapshot (recordKeyText snapshotKey) reason))
            readIORef callbacks >>= (@?= 0)
            readAllProtectedRecords store >>= (@?= before)

-- The fixture persists this actual descent, rather than a singleton recorded
-- plan with a delivery supplied only as a later reconstruction candidate.
deliverySnapshotPlan :: StepPlan
deliverySnapshotPlan =
    expectStepPlan
        [ descendsVia
            (inContainer container emptyVMStack)
            (buildImageStep "image" (StepFrame "host" "Host") (const (pure StepChanged)))
        , contextInitStep "context" (StepFrame "container" "Container") (const (pure StepChanged))
        ]
  where
    container =
        ContainerLift
            { clImage = "fixture:latest"
            , clPlacement = ProviderGuestContainer
            , clMounts = []
            , clExtraArgs = []
            , clRemoveAfter = True
            , clConfigDelivery = Just (ConfigDelivery "/app/config.dhall" "fixture projection")
            }

replaceCanonicalFragment :: ByteString.ByteString -> ByteString.ByteString -> ByteString.ByteString -> IO ByteString.ByteString
replaceCanonicalFragment old new bytes =
    case ByteString.breakSubstring old bytes of
        (_, remainder)
            | ByteString.null remainder ->
                assertFailure "the expected canonical fixture fragment is missing"
        (prefix, remainder) -> do
            let suffix = ByteString.drop (ByteString.length old) remainder
            assertBool "the canonical fixture fragment must be unique" (not (old `ByteString.isInfixOf` suffix))
            pure (prefix <> new <> suffix)

deliverySnapshotEnvelope :: StablePlanSnapshot -> Text.Text -> ByteString.ByteString -> ByteString.ByteString
deliverySnapshotEnvelope stable planDigest canonicalBytes =
    LazyByteString.toStrict
        ( Builder.toLazyByteString
            ( Builder.byteString "HOSTBOOTSTRAP-SNAPSHOT"
                <> Builder.word64BE 1
                <> Builder.word64BE 1
                <> encodeSnapshotText (stablePlanSnapshotSpecDigest stable)
                <> encodeSnapshotText planDigest
                <> Builder.word8 1
                <> encodeSnapshotText (stablePlanSnapshotConfigDigest stable)
                <> encodeSnapshotBytes canonicalBytes
            )
        )

fixtureLeaseKey :: InstalledProjectIdentity projectId -> Text.Text -> Either ProtectedError RecordKey
fixtureLeaseKey project runName = do
    encodedProject <- mkRecordName (installedProjectName project)
    encodedRun <- mkRecordName runName
    mkRecordKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun)

replaceSnapshotTestRecord :: ProtectedStore -> RecordKey -> ByteString.ByteString -> IO ()
replaceSnapshotTestRecord store key bytes = do
    written <-
        withProtectedEntry store $ \session -> do
            observed <- readProtectedRecord session key
            record <- either (fail . show) (maybe (fail "the snapshot fixture record is absent") pure) observed
            compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) bytes
    either (fail . show) (const (pure ())) written

-- This test-only representation mirror forges the otherwise unrepresentable
-- inconsistent carrier.  It must track the seven lazy fields in the hidden
-- finalized-spec owner; the production constructor remains inaccessible.
data ForgedFinalizedSpec = ForgedFinalizedSpec Any Any Any Any Any Any Any

replaceFinalizedRegistry :: FinalizedProjectSpec scope digest cfg -> registry -> FinalizedProjectSpec scope digest cfg
replaceFinalizedRegistry spec registry =
    case unsafeCoerce spec of
        ForgedFinalizedSpec codec _ builder projector staticServices staticBuilder staticProjector ->
            unsafeCoerce (ForgedFinalizedSpec codec (unsafeCoerce registry) builder projector staticServices staticBuilder staticProjector)

recoveredProductionProjectPlanCases :: [TestTree]
recoveredProductionProjectPlanCases =
    [ testCase "exact reconstruction retains one admitted plan identity" $
        withRecoveredProjectPlanFixture $ \_store _project inputs -> do
            let reconstructed = recoverProjectPlan inputs recoveredSnapshot
            case (inputs, reconstructed) of
                ( RecoveredProjectPlanInputs profile root _verified _bound _binding _config _drafts
                    , Right snapshot
                    ) -> do
                        stablePlanSnapshotRoot snapshot
                            @?= canonicalProjectRootPath root
                        stablePlanSnapshotSpecDigest snapshot
                            @?= recoveredProductionProfileSpecDigest profile
                        stablePlanSnapshotConfigDigest snapshot
                            @?= recoveredProductionProfileConfigDigest profile
                        stablePlanSnapshotBytes snapshot
                            @?= recoveredProductionProfileCanonicalBytes profile
                        stablePlanSnapshotDigest snapshot
                            @?= recoveredProductionProfilePlanDigest profile
                (_, other) -> assertFailure ("expected exact recovered plan, observed " <> show other)
    , testCase "an installed membership encoding continues through root and child admission" assertRetainedMembershipEncoding
    , testCase "the recovered inputs yield the exact specification at the recovered index" $
        withRecoveredProjectPlanCandidateFixture
            singletonPlan
            fixtureServiceRegistry
            ( \_store _project profile root verified bound binding candidateSpec candidateConfig -> do
                let candidateCodec = finalizedProjectCodec candidateSpec
                    candidateServices = finalizedProjectServices candidateSpec
                    candidateBytes = do
                        drafts <- projectPlanDrafts candidateSpec root candidateConfig
                        withRecoveredProductionProjectPlan
                            profile
                            root
                            verified
                            bound
                            binding
                            (unsafeCoerce candidateConfig)
                            (unsafeCoerce drafts)
                            (stablePlanSnapshotBytes . renderSnapshot)
                    observed =
                        withRecoveredProductionProjectPlanInputs
                            profile
                            root
                            candidateSpec
                            candidateConfig
                            ( \recoveredSpec recoveredConfig recoveredDrafts ->
                                let recoveredCodec = finalizedProjectCodec recoveredSpec
                                    recoveredServices = finalizedProjectServices recoveredSpec
                                 in ( projectCodecSpecDigest recoveredCodec
                                    , projectCodecLabel recoveredCodec
                                    , projectCodecSchemaText recoveredCodec
                                    , finalizedServiceVariantNames recoveredServices
                                    , serviceRoleSchemaFamilies recoveredServices
                                    , renderProjectCodecValue
                                        recoveredCodec
                                        (validatedConfigValue recoveredConfig)
                                    , withRecoveredProductionProjectPlan
                                        profile
                                        root
                                        verified
                                        bound
                                        binding
                                        recoveredConfig
                                        recoveredDrafts
                                        (stablePlanSnapshotBytes . renderSnapshot)
                                    , validatedConfigSpecDigest recoveredConfig
                                    )
                            )
                case observed of
                    Left failure ->
                        assertFailure ("recovered inputs refused: " <> show failure)
                    Right
                        ( specDigest
                            , label
                            , schema
                            , variants
                            , families
                            , rendered
                            , recoveredBytes
                            , configSpecDigest
                            ) -> do
                            -- the reindexed specification is at the recovered
                            -- profile's index, and its digest is unchanged
                            specDigest @?= recoveredProductionProfileSpecDigest profile
                            specDigest @?= projectCodecSpecDigest candidateCodec
                            configSpecDigest @?= specDigest
                            -- every retained codec and registry term survives
                            label @?= projectCodecLabel candidateCodec
                            schema @?= projectCodecSchemaText candidateCodec
                            variants @?= finalizedServiceVariantNames candidateServices
                            families @?= serviceRoleSchemaFamilies candidateServices
                            rendered
                                @?= renderProjectCodecValue
                                    candidateCodec
                                    (validatedConfigValue candidateConfig)
                            -- the retained plan builder is preserved and still
                            -- produces the same stream at the recovered index
                            candidateSnapshot <- expectRight candidateBytes
                            recoveredSnapshotBytes <- expectRight recoveredBytes
                            recoveredSnapshotBytes @?= candidateSnapshot
            )
    , testCase "an empty-registry recovery succeeds with no variants" $
        withRecoveredProjectPlanCandidateFixtureUsing
            emptyServiceRegistry
            singletonPlan
            emptyServiceRegistry
            ( \_store _project profile root _verified _bound _binding candidateSpec candidateConfig -> do
                let observed =
                        withRecoveredProductionProjectPlanInputs
                            profile
                            root
                            candidateSpec
                            candidateConfig
                            ( \recoveredSpec _recoveredConfig _recoveredDrafts ->
                                ( projectCodecSpecDigest (finalizedProjectCodec recoveredSpec)
                                , finalizedServiceVariantNames
                                    (finalizedProjectServices recoveredSpec)
                                )
                            )
                case observed of
                    Left failure ->
                        assertFailure ("recovered inputs refused: " <> show failure)
                    Right (specDigest, variants) -> do
                        specDigest @?= recoveredProductionProfileSpecDigest profile
                        variants @?= []
            )
    , testCase "a different independently finalized specification is refused before refinement" $
        withRecoveredProjectPlanCandidateFixture
            singletonPlan
            alternateFixtureServiceRegistry
            ( \_store _project profile root _verified _bound _binding candidateSpec candidateConfig -> do
                let expected = recoveredProductionProfileSpecDigest profile
                    observed = projectCodecSpecDigest (finalizedProjectCodec candidateSpec)
                assertBool "the independently finalized specification differs" (expected /= observed)
                assertRecoveryMismatchExact
                    "finalized specification"
                    expected
                    observed
                    ( withRecoveredProductionProjectPlanInputs
                        profile
                        root
                        candidateSpec
                        candidateConfig
                        (\_spec _refined _drafts -> error "recovered-input callback entered")
                    )
            )
    , testCase "a recorded non-empty registry refuses an empty candidate" $
        withRecoveredProjectPlanCandidateFixtureUsing fixtureServiceRegistry singletonPlan emptyServiceRegistry $
            \_store _project profile root _verified _bound _binding candidateSpec candidateConfig -> do
                let expected = recoveredProductionProfileSpecDigest profile
                    observed = projectCodecSpecDigest (finalizedProjectCodec candidateSpec)
                assertBool "empty and non-empty finalized registries differ" (expected /= observed)
                assertRecoveryMismatchExact "finalized specification" expected observed $
                    withRecoveredProductionProjectPlanInputs
                        profile
                        root
                        candidateSpec
                        candidateConfig
                        (\_ _ _ -> error "mismatched registry reached the callback")
    , testCase "a mismatched retained registry carrier is refused during recovery" $
        withRecoveredProjectPlanCandidateFixture singletonPlan fixtureServiceRegistry $
            \_store _project profile root _verified _bound _binding candidateSpec candidateConfig ->
                withProductionProjectCodec $ \baseCodec ->
                    withFinalizedProjectSpec
                        baseCodec
                        emptyServiceRegistry
                        (\_ _ -> Right singletonPlan)
                        Fixture.refusingForwardChildPlan
                        $ \foreignSpec -> do
                            let expected = projectCodecSpecDigest (finalizedProjectCodec candidateSpec)
                                observed = projectCodecSpecDigest (finalizedProjectCodec foreignSpec)
                                forged = replaceFinalizedRegistry candidateSpec (finalizedProjectServices foreignSpec)
                            assertBool "the foreign registry was finalized under a different digest" (expected /= observed)
                            projectCodecSpecDigest (finalizedProjectCodec forged) @?= expected
                            finalizedServiceVariantNames (finalizedProjectServices forged) @?= []
                            assertRecoveryMismatchExact "finalized specification carriers" expected observed $
                                withRecoveredProductionProjectPlanInputs
                                    profile
                                    root
                                    forged
                                    candidateConfig
                                    (\_ _ _ -> error "mismatched carrier reached the callback")
    , testCase "different independently validated config bytes are refused before refinement" $
        withRecoveredProjectPlanCandidateFixture
            singletonPlan
            fixtureServiceRegistry
            ( \_store project profile root _verified _bound _binding candidateSpec _candidateConfig -> do
                let driftedValue =
                        Fixture.defaultProjectConfig
                            (installedProjectName project <> "-drift")
                            (Text.pack (canonicalProjectRootPath root))
                            Context.HostOrchestrator
                validated <-
                    withValidatedConfig
                        (finalizedProjectCodec candidateSpec)
                        driftedValue
                        ( \_wire driftedConfig -> do
                            let expected = recoveredProductionProfileConfigDigest profile
                                observed = validatedConfigDigest driftedConfig
                            assertBool "the independently validated configuration differs" (expected /= observed)
                            assertRecoveryMismatchExact
                                "validated configuration digest"
                                expected
                                observed
                                ( withRecoveredProductionProjectPlanInputs
                                    profile
                                    root
                                    candidateSpec
                                    driftedConfig
                                    (\_spec _refined _drafts -> error "recovered-input callback entered")
                                )
                        )
                either fail pure validated
            )
    , testCase "same-spec candidate builder drift is regenerated then refused by canonical bytes" $
        withRecoveredProjectPlanCandidateFixture
            projectedOperationPlan
            fixtureServiceRegistry
            ( \_store _project profile root verified bound binding candidateSpec candidateConfig ->
                assertRecoveryMismatch
                    "candidate canonical bytes"
                    ( withRecoveredProductionProjectPlanInputs
                        profile
                        root
                        candidateSpec
                        candidateConfig
                        ( \_recoveredSpec recoveredConfig recoveredDrafts ->
                            withRecoveredProductionProjectPlan
                                profile
                                root
                                verified
                                bound
                                binding
                                recoveredConfig
                                recoveredDrafts
                                (const (error "recovered-plan callback entered"))
                        )
                        >>= id
                    )
            )
    , testCase "coordinated canonical-root and draft drift is refused" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            case inputs of
                RecoveredProjectPlanInputs profile _root verified bound binding config _drafts ->
                    withSystemTempDirectory "hostbootstrap-recovered-plan-root-drift" $ \directory -> do
                        rooted <-
                            withCanonicalProjectRoot
                                (directory </> "fixture.dhall")
                                directory
                                ( \otherRoot -> do
                                    otherDrafts <- draftsFor otherRoot config singletonPlan
                                    pure
                                        ( withRecoveredProductionProjectPlan
                                            profile
                                            otherRoot
                                            verified
                                            bound
                                            binding
                                            config
                                            otherDrafts
                                            (const (error "recovered-plan callback entered"))
                                        )
                                )
                        either (fail . show) pure rooted
                            >>= assertRecoveryMismatch "candidate canonical bytes"
    , testCase "configuration drift is refused before candidate admission" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            withRecoveredProjectPlanFixture $ \_foreignStore _foreignProject foreignInputs ->
                case (inputs, foreignInputs) of
                    ( RecoveredProjectPlanInputs profile root verified bound binding _config _drafts
                        , RecoveredProjectPlanInputs _foreignProfile _foreignRoot _foreignVerified _foreignBound _foreignBinding foreignConfig _foreignDrafts
                        ) -> do
                            -- The coercion deliberately models independently decoded opaque
                            -- evidence at a compromised package boundary. Public callers cannot
                            -- erase these nominal indices; the compile-fail suite proves that.
                            let driftedConfig = unsafeCoerce foreignConfig
                            driftedDrafts <- draftsFor root driftedConfig singletonPlan
                            assertRecoveryMismatch
                                "validated configuration digest"
                                ( withRecoveredProductionProjectPlan
                                    profile
                                    root
                                    verified
                                    bound
                                    binding
                                    driftedConfig
                                    driftedDrafts
                                    (const (error "recovered-plan callback entered"))
                                )
    , testCase "draft graph drift is refused by exact canonical bytes" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            case inputs of
                RecoveredProjectPlanInputs profile root verified bound binding config _drafts -> do
                    driftedDrafts <- draftsFor root config projectedOperationPlan
                    assertRecoveryMismatch
                        "candidate canonical bytes"
                        ( withRecoveredProductionProjectPlan
                            profile
                            root
                            verified
                            bound
                            binding
                            config
                            driftedDrafts
                            (const (error "recovered-plan callback entered"))
                        )
    , testCase "verified-snapshot origin drift is refused" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            withRecoveredProjectPlanFixture $ \_foreignStore _foreignProject foreignInputs ->
                case (inputs, foreignInputs) of
                    ( RecoveredProjectPlanInputs profile root _verified bound binding config drafts
                        , RecoveredProjectPlanInputs _foreignProfile _foreignRoot foreignVerified _foreignBound _foreignBinding _foreignConfig _foreignDrafts
                        ) ->
                            assertRecoveryMismatch
                                "verified snapshot store"
                                ( withRecoveredProductionProjectPlan
                                    profile
                                    root
                                    (unsafeCoerce foreignVerified)
                                    bound
                                    binding
                                    config
                                    drafts
                                    (const (error "recovered-plan callback entered"))
                                )
    , testCase "bound-snapshot byte drift is refused" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            withRecoveredProjectPlanFixture $ \_foreignStore _foreignProject foreignInputs ->
                case (inputs, foreignInputs) of
                    ( RecoveredProjectPlanInputs profile root verified _bound binding config drafts
                        , RecoveredProjectPlanInputs _foreignProfile _foreignRoot _foreignVerified foreignBound _foreignBinding _foreignConfig _foreignDrafts
                        ) ->
                            assertRecoveryMismatch
                                "bound snapshot canonical bytes"
                                ( withRecoveredProductionProjectPlan
                                    profile
                                    root
                                    verified
                                    (unsafeCoerce foreignBound)
                                    binding
                                    config
                                    drafts
                                    (const (error "recovered-plan callback entered"))
                                )
    , testCase "plan-digest binding drift is refused" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            withRecoveredProjectPlanFixture $ \_foreignStore _foreignProject foreignInputs ->
                case (inputs, foreignInputs) of
                    ( RecoveredProjectPlanInputs profile root verified bound _binding config drafts
                        , RecoveredProjectPlanInputs _foreignProfile _foreignRoot _foreignVerified _foreignBound foreignBinding _foreignConfig _foreignDrafts
                        ) ->
                            assertRecoveryMismatch
                                "plan digest binding"
                                ( withRecoveredProductionProjectPlan
                                    profile
                                    root
                                    verified
                                    bound
                                    (unsafeCoerce foreignBinding)
                                    config
                                    drafts
                                    (const (error "recovered-plan callback entered"))
                                )
    , testCase "recovered-profile origin drift is refused" $
        withRecoveredProjectPlanFixture $ \_store _project inputs ->
            withRecoveredProjectPlanFixture $ \_foreignStore _foreignProject foreignInputs ->
                case (inputs, foreignInputs) of
                    ( RecoveredProjectPlanInputs _profile root verified bound binding config drafts
                        , RecoveredProjectPlanInputs foreignProfile _foreignRoot _foreignVerified _foreignBound _foreignBinding _foreignConfig _foreignDrafts
                        ) ->
                            assertRecoveryMismatch
                                "verified snapshot store"
                                ( withRecoveredProductionProjectPlan
                                    (unsafeCoerce foreignProfile)
                                    root
                                    verified
                                    bound
                                    binding
                                    config
                                    drafts
                                    (const (error "recovered-plan callback entered"))
                                )
    ]

sourceBoundaryTests :: TestTree
sourceBoundaryTests =
    testGroup
        "public and representation boundaries"
        [ testCase "bare config decoding consumes the scoped Harness codec" $
            SourceGuard.withPackageSourceIn [] $ \root _ -> do
                source <- ByteStringChar8.unpack <$> ByteString.readFile (root </> "src" </> "HostBootstrap" </> "CLI" </> "Bare.hs")
                let tokens = SourceGuard.haskellTokens source
                assertBool "bare config uses the installed codec" ("decodeProjectCodecFile" `elem` tokens)
                assertBool "bare config requests the Harness codec" ("withHarnessProjectCodec" `elem` tokens)
                assertBool "bare config never calls Dhall inputFile" (not (SourceGuard.haskellTokens "Dhall . inputFile" `isInfixOf` tokens))
        , testCase "bare CLI delegates its relay transaction and retains failure reasons" $
            SourceGuard.withPackageSourceIn [] $ \root _ -> do
                source <- ByteStringChar8.unpack <$> ByteString.readFile (root </> "src" </> "HostBootstrap" </> "CLI" </> "Bare.hs")
                let tokens = SourceGuard.haskellTokens source
                assertBool "bare assertions do not call die" ("die" `notElem` tokens)
                assertBool "bare assertions use the tested private relay transaction" ("runtimeExposureAssertionWith" `elem` tokens)
                assertBool "lifecycle failures retain their reason" ("LifecycleFailure" `elem` tokens)
        , testCase "source matching requires code rather than line or nested block comments" $ do
            let declaration = "type role ValidatedContext nominal nominal nominal"
            containsSourceFragment declaration ("-- " <> declaration <> "\n") @?= False
            containsSourceFragment declaration ("{- outer {- " <> declaration <> " -} nested -}\n") @?= False
            containsSourceFragment declaration ("    " <> declaration <> "\n") @?= True
            containsSourceFragment declaration ("-- preceding comment\n    " <> declaration <> "\n") @?= True
        , testCase "comment stripping preserves literals pragmas newlines and token separation" $ do
            let literals = "dash = \"-- literal {- text -}\"\nbrace = '{'\n"
                pragma = "{-# LANGUAGE RankNTypes #-}\n"
                separated = "left{- outer\n{- nested -}\n-}right"
                stripped = SourceGuard.stripHaskellComments separated
            SourceGuard.stripHaskellComments literals @?= literals
            SourceGuard.stripHaskellComments pragma @?= pragma
            SourceGuard.haskellTokens pragma @?= ["{", "-#", "LANGUAGE", "RankNTypes", "#-", "}"]
            SourceGuard.haskellTokens stripped @?= ["left", "right"]
            length (filter (== '\n') stripped) @?= 2
        , testCase "ordered fragments and section bounds cannot be supplied by comments" $ do
            let code = "begin = x\nmiddle = y\nend = z\n"
                lineOnly = "-- begin = x\nmiddle = y\nend = z\n"
                blockOnly = "begin = x\n{- end = z -}\n"
                fragments = ["begin = x", "end = z"]
            sourceFragmentsInOrder fragments code @?= True
            sourceFragmentsInOrder fragments lineOnly @?= False
            sourceFragmentsInOrder fragments blockOnly @?= False
            sourceSection False "begin = x" "end = z" code @?= Just "\nmiddle = y\n"
            sourceSection True "begin = x" "end = z" code @?= Just "begin = x\nmiddle = y\n"
            sourceSection False "begin = x" "end = z" lineOnly @?= Nothing
            sourceSection True "begin = x" "end = z" blockOnly @?= Nothing
        , testCase "production scanning includes every library source root and the cluster backend" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                description <- SourceGuard.readPackageDescription
                let expectedRoots =
                        sort
                            [ "src"
                            , "internal/authority"
                            , "internal/bare-runtime"
                            , "internal/capacity"
                            , "internal/chain-entry"
                            , "internal/cluster-backend"
                            , "internal/cluster-exposure"
                            , "internal/cluster-ownership"
                            , "internal/colima-backend"
                            , "internal/colima-ownership"
                            , "internal/effect"
                            , "internal/effect-command"
                            , "internal/failed-up"
                            , "internal/handoff-completion"
                            , "internal/handoff-implementation"
                            , "internal/harness-close"
                            , "internal/harness-lifecycle"
                            , "internal/lifecycle-representation"
                            , "internal/network-port"
                            , "internal/network-scope"
                            , "internal/ownership"
                            , "internal/plan-resource"
                            , "internal/provider-start"
                            , "internal/readiness"
                            , "internal/reconcile-error"
                            , "internal/reverse-descent"
                            , "internal/reverse-executor"
                            , "internal/reverse-root-intent"
                            , "internal/service-handle"
                            , "internal/wall-observation"
                            ]
                    declaredRoots =
                        sort
                            [ SourceGuard.repoRelativePath packageRoot (packageRoot </> directory)
                            | directory <- SourceGuard.librarySourceDirs description
                            ]
                declaredRoots @?= expectedRoots
                sources <- readProductionSources packageRoot
                let sourcePaths = [SourceGuard.repoRelativePath packageRoot path | (_, path, _) <- sources]
                    scannedRoots = [directory | directory <- expectedRoots, any ((directory <> "/") `isPrefixOf`) sourcePaths]
                scannedRoots @?= expectedRoots
                assertBool
                    "the production scan omitted the main library's cluster backend"
                    ("HostBootstrap.Cluster.Backend.Internal" `elem` [name | (name, _, _) <- sources])
        , testCase "runner callers require a definition body and include qualified or open imports" $ do
            let runner = "runChainFromFrameWithDescentFailure"
                namedImport = "module Example where\nimport HostBootstrap.Chain (" <> runner <> ")\n"
                qualifiedCall = "module Example where\nimport qualified HostBootstrap.Chain as Chain\ncall = Chain." <> runner <> "\n"
                openCall = "module Example where\nimport HostBootstrap.Chain\ncall = " <> runner <> "\n"
                multipleClauses = namedImport <> "call True = ()\ncall False = seq " <> runner <> " ()\n"
            definitionUsesIdentifier runner namedImport >>= (@?= False)
            definitionUsesIdentifier runner (namedImport <> "-- call = " <> runner <> "\n") >>= (@?= False)
            definitionUsesIdentifier runner qualifiedCall >>= (@?= True)
            definitionUsesIdentifier runner openCall >>= (@?= True)
            definitionUsesIdentifier runner multipleClauses >>= (@?= True)
            SourceGuard.haskellDefinitionTokens "call" multipleClauses @?= Left "value definition is ambiguous: call"
        , testCase "Cabal exposes the facade and evidence leaves but hides both construction kernels" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                metadataUntrusted <- exposedOutsideTrustedImplementation cabalSource
                let exposed = metadataPublic
                    privateModules = metadataHidden
                    untrustedExposed = metadataUntrusted
                    requiredPublic =
                        [ "HostBootstrap.ProjectPlan"
                        , "HostBootstrap.ProjectPlan.Construct"
                        , "HostBootstrap.ProjectPlan.Frame"
                        , "HostBootstrap.ProjectPlan.Snapshot"
                        , "HostBootstrap.Authority.ProjectPlan"
                        ]
                assertRequiredMembers "main-library exposed modules" requiredPublic exposed
                assertBool
                    "HostBootstrap.Lifecycle.Plan is absent from the consumer-hidden implementation modules"
                    ("HostBootstrap.Lifecycle.Plan" `elem` privateModules)
                assertBool
                    "HostBootstrap.Lifecycle.Plan is exposed outside its trusted implementation owner"
                    ("HostBootstrap.Lifecycle.Plan" `notElem` untrustedExposed)
                length
                    (filter (== "HostBootstrap.ProjectPlan.Construct.Internal") privateModules)
                    @?= 1
                assertBool
                    "the finalized-spec owner is exposed outside its trusted implementation owner"
                    ("HostBootstrap.ProjectPlan.Construct.Internal" `notElem` untrustedExposed)
                fieldModules
                    "exposed-modules:"
                    "library\n  exposed-modules: HostBootstrap.Lifecycle.Plan\n"
                    @?= ["HostBootstrap.Lifecycle.Plan"]
        , testCase "post-handoff classification has one public owner and the facade delegates" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                sources <- readProductionSources packageRoot
                definitions <-
                    traverse
                        ( \(moduleName, _path, source) -> do
                            names <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                            pure
                                [ (moduleName, count)
                                | let count = length (filter (== "isPostHandoffStep") names)
                                , count > 0
                                ]
                        )
                        [ row
                        | row@(_moduleName, _path, source) <- sources
                        , SourceGuard.countHaskellIdentifier "isPostHandoffStep" source > 0
                        ]
                concat definitions @?= [("HostBootstrap.Step", 1)]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "isPostHandoffStep" publicExports @?= ["HostBootstrap.Step"]
                facade <-
                    maybe (assertFailure "the public plan facade source is absent") pure $
                        lookup "HostBootstrap.ProjectPlan" [(moduleName, source) | (moduleName, _path, source) <- sources]
                SourceGuard.countHaskellIdentifier "PostHandoffId" facade @?= 0
                delegation <-
                    either assertFailure pure $
                        SourceGuard.haskellDefinitionTokens "plannedStepRunsAfterHandoff" facade
                assertBool
                    "the plan facade does not classify its actual retained raw step through the Step owner"
                    (containsTokenSequence ["isPostHandoffStep", ".", "plannedStepStepKernel"] delegation)
        , testCase "planned observations have no public refusal-only producer" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                -- DEVELOPMENT_PLAN/rationale.md#planned-observations-come-from-dispatch
                -- A selected node's observation is produced by its actual dispatch.
                sources <- readProductionSources packageRoot
                let forbidden = "plannedStepRefusalObservation"
                    occurrences =
                        [ (moduleName, count)
                        | (moduleName, _path, source) <- sources
                        , let count = SourceGuard.countHaskellIdentifier forbidden source
                        , count > 0
                        ]
                occurrences @?= []
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting forbidden publicExports @?= []
        , testCase "the plan hashes through the shared digest owner" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                -- DEVELOPMENT_PLAN/rationale.md#plan-digests-share-one-byte-hash
                description <- SourceGuard.readPackageDescription
                planPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Plan"
                facadePath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Digest"
                let qualityRoot = takeDirectory (takeDirectory packageRoot) </> "quality"
                    digestModule = "HostBootstrap.Quality.Digest"
                qualityDescription <- readFile' (qualityRoot </> "hostbootstrap-quality.cabal")
                digestPath <- SourceGuard.libraryModulePath qualityRoot qualityDescription digestModule
                plan <- Text.unpack . TextEncoding.decodeUtf8 <$> ByteString.readFile planPath
                facade <- Text.unpack . TextEncoding.decodeUtf8 <$> ByteString.readFile facadePath
                digest <- Text.unpack . TextEncoding.decodeUtf8 <$> ByteString.readFile digestPath
                SourceGuard.moduleImportTokens "HostBootstrap.Digest" plan @?= Just ["sha256Hex"]
                planDefinitions <- either assertFailure pure (SourceGuard.haskellDefinitionNames plan)
                assertBool "the plan retains a local sha256Hex definition" ("sha256Hex" `notElem` planDefinitions)
                assertBool "the plan imports Crypto.Hash" (not (SourceGuard.importsModule "Crypto.Hash" plan))
                assertBool "the plan imports Data.ByteArray" (not (SourceGuard.importsModule "Data.ByteArray" plan))
                SourceGuard.haskellImports facade @?= [digestModule]
                either assertFailure pure (SourceGuard.haskellDefinitionNames facade) >>= (@?= [])
                facadeExports <- requiredModuleExports "HostBootstrap.Digest" facade
                assertBool "the digest facade exports sha256Hex" ("sha256Hex" `elem` facadeExports)
                digestDefinitions <- either assertFailure pure (SourceGuard.haskellDefinitionNames digest)
                length (filter (== "sha256Hex") digestDefinitions) @?= 1
                digestExports <- requiredModuleExports digestModule digest
                assertBool "the shared digest owner does not export sha256Hex" ("sha256Hex" `elem` digestExports)
        , testCase "object-store vocabulary has one private tag and rollout relation" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                -- DEVELOPMENT_PLAN/rationale.md#object-store-vocabulary-shares-one-tag
                sources <- readProductionSources packageRoot
                let moduleSources = [(name, source) | (name, _path, source) <- sources]
                    requireSource name = maybe (assertFailure ("missing resource vocabulary owner: " <> name)) pure (lookup name moduleSources)
                kernel <- requireSource "HostBootstrap.Lifecycle.Plan"
                resource <- requireSource "HostBootstrap.Plan.Resource"
                readinessKernel <- requireSource "HostBootstrap.Readiness.Kernel"
                readiness <- requireSource "HostBootstrap.Readiness"
                mapM_
                    ( \moduleName -> do
                        source <- requireSource moduleName
                        exports <- requiredModuleExports moduleName source
                        assertBool
                            (moduleName <> " does not export the generic object-store resource")
                            ("ObjectStoreResource" `elem` exports)
                        assertBool
                            (moduleName <> " exposes the private product-named tag")
                            ("MinioResource" `notElem` exports)
                    )
                    ["HostBootstrap.Lifecycle.Plan", "HostBootstrap.ProjectPlan", "HostBootstrap.Reconcile"]
                SourceGuard.countHaskellTokenSequence ["type", "ObjectStoreResource", "="] kernel @?= 0
                SourceGuard.countHaskellTokenSequence ["ObjectStoreResourceKind", "::", "PlannedResourceKind", "ObjectStoreResource"] kernel @?= 1
                resourceImports <-
                    maybe (assertFailure "the plan does not import its shared resource identity") pure $
                        SourceGuard.moduleImportTokens "HostBootstrap.Plan.Resource" kernel
                assertBool "the plan does not import the actual object-store resource tag" ("ObjectStoreResource" `elem` resourceImports)
                privateExports <- requiredModuleExports "HostBootstrap.Plan.Resource" resource
                SourceGuard.countHaskellTokenSequence ["data", "ObjectStoreResource"] resource @?= 1
                assertBool "the private object-store resource tag is absent" ("ObjectStoreResource" `elem` privateExports)
                SourceGuard.countHaskellTokenSequence
                    ["ObjectStoreRolloutProbe", "::", "BackendProbeKey", "ObjectStoreResource", "ObjectStoreRolloutReady"]
                    readinessKernel
                    @?= 1
                readinessResourceImports <-
                    maybe (assertFailure "readiness does not import its shared resource identity") pure $
                        SourceGuard.moduleImportTokens "HostBootstrap.Plan.Resource" readinessKernel
                assertBool "readiness does not import the actual object-store resource tag" ("ObjectStoreResource" `elem` readinessResourceImports)
                readinessExports <- requiredModuleExports "HostBootstrap.Readiness" readiness
                assertBool
                    "the public readiness facade does not reexport its closed probe constructors"
                    (containsTokenSequence ["BackendProbeKey", "(", "..", ")"] readinessExports)
                -- Readiness also has a qualified open import of this kernel;
                -- pin its actual unqualified constructor import independently.
                SourceGuard.countHaskellTokenSequence
                    (SourceGuard.haskellTokens "import HostBootstrap.Readiness.Kernel (BackendProbeKey (..),")
                    readiness
                    @?= 1
                definitions <-
                    traverse
                        ( \(moduleName, _path, source) -> do
                            names <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                            pure (moduleName, names)
                        )
                        sources
                [name | (name, names) <- definitions, "ObjectStoreResource" `elem` names] @?= ["HostBootstrap.Plan.Resource"]
                [name | (name, names) <- definitions, "ObjectStoreRolloutProbe" `elem` names] @?= ["HostBootstrap.Readiness.Kernel"]
                [name | (name, names) <- definitions, "ObjectStoreRolloutReady" `elem` names] @?= ["HostBootstrap.Readiness.Kernel"]
                let legacyTokens = filter ("Minio" `isInfixOf`) . SourceGuard.haskellTokens
                    remaining = [(name, token) | (name, _path, source) <- sources, token <- legacyTokens source]
                legacyTokens "data MinioResource" @?= ["MinioResource"]
                legacyTokens "-- data MinioResource\n" @?= []
                legacyTokens "legacy = \"MinioResource\"" @?= ["\"MinioResource\""]
                remaining @?= []
        , testCase "current-frame entry has one private shared policy owner" $
            -- See DEVELOPMENT_PLAN/rationale.md#current-frame-entry-joins-actual-evidence.
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                description <- SourceGuard.readPackageDescription
                let policyModule = "HostBootstrap.Chain.EntryPolicy"
                    policyUnit = "hostbootstrap-core:chain-entry-internal"
                    requiredStanza name =
                        maybe (assertFailure ("missing Cabal component: " <> name)) pure (SourceGuard.namedStanza name description)
                policy <- requiredStanza "library chain-entry-internal"
                mainLibrary <- requiredStanza "library"
                testComponent <- requiredStanza "test-suite hostbootstrap-core-test"
                SourceGuard.fieldValues "visibility" policy @?= ["private"]
                SourceGuard.fieldValues "hs-source-dirs" policy @?= ["internal/chain-entry"]
                SourceGuard.fieldModules "exposed-modules" policy @?= [policyModule]
                SourceGuard.fieldModules "other-modules" policy @?= []
                sort (SourceGuard.fieldValues "build-depends" policy)
                    @?= sort (words "base >=4.18 && <5 hostbootstrap-core:authority-internal hostbootstrap-core:ownership-internal text")
                mapM_
                    ( \component -> do
                        length (filter (== policyUnit) (SourceGuard.fieldValues "build-depends" component)) @?= 1
                        assertBool
                            "a consumer compiles the policy source again"
                            ("internal/chain-entry" `notElem` SourceGuard.fieldValues "hs-source-dirs" component)
                        mapM_
                            ( \field ->
                                assertBool
                                    ("a consumer owns or exposes another entry policy through " <> field)
                                    (policyModule `notElem` SourceGuard.fieldModules field component)
                            )
                            ["exposed-modules", "other-modules", "reexported-modules"]
                    )
                    [mainLibrary, testComponent]
                assertBool
                    "the test component compiles a copied Main Chain"
                    ("HostBootstrap.Chain" `notElem` SourceGuard.fieldModules "other-modules" testComponent)
                sources <- SourceGuard.readLibrarySources packageRoot description
                case [(path, source) | (name, path, source) <- sources, name == policyModule] of
                    [(path, source)] -> do
                        SourceGuard.repoRelativePath packageRoot path
                            @?= "internal/chain-entry/HostBootstrap/Chain/EntryPolicy.hs"
                        requiredModuleExports policyModule source >>= (@?= ["validateCurrentFrameEntry"])
                        assertBool
                            "the entry policy imports Main or a testing authority producer"
                            (all (`elem` ["Data.List", "Data.List.NonEmpty", "Data.Text", "HostBootstrap.Authority.Kernel", "HostBootstrap.Protected"]) (SourceGuard.haskellImports source))
                    _ -> assertFailure "the entry policy has no unique library source"
                definitions <-
                    traverse
                        ( \(name, _, source) -> do
                            names <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                            pure (name, names)
                        )
                        sources
                [name | (name, names) <- definitions, "validateCurrentFrameEntry" `elem` names] @?= [policyModule]
                [name | (name, _, source) <- sources, SourceGuard.importsModule policyModule source] @?= ["HostBootstrap.Chain"]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "validateCurrentFrameEntry" publicExports @?= []
        , testCase "the snapshot representations have one private shared owner" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                description <- SourceGuard.readPackageDescription
                let coreModule = "HostBootstrap.Lifecycle.Snapshot.Core"
                    coreUnit = "hostbootstrap-core:lifecycle-representation-internal"
                    requiredStanza name =
                        maybe (assertFailure ("missing Cabal component: " <> name)) pure (SourceGuard.namedStanza name description)
                representation <- requiredStanza "library lifecycle-representation-internal"
                mainLibrary <- requiredStanza "library"
                testComponent <- requiredStanza "test-suite hostbootstrap-core-test"
                SourceGuard.fieldValues "visibility" representation @?= ["private"]
                SourceGuard.fieldValues "hs-source-dirs" representation @?= ["internal/lifecycle-representation"]
                SourceGuard.fieldModules "exposed-modules" representation
                    @?= ["HostBootstrap.Lifecycle.Execution.Core", coreModule]
                SourceGuard.fieldModules "other-modules" representation @?= []
                mapM_
                    ( \component ->
                        length (filter (== coreUnit) (SourceGuard.fieldValues "build-depends" component)) @?= 1
                    )
                    [mainLibrary, testComponent]
                mapM_
                    ( \field ->
                        assertBool
                            ("the main library owns or exposes the private snapshot core through " <> field)
                            (coreModule `notElem` SourceGuard.fieldModules field mainLibrary)
                    )
                    ["exposed-modules", "other-modules", "reexported-modules"]
                assertBool
                    "the test component compiles another snapshot core copy"
                    (coreModule `notElem` SourceGuard.fieldModules "other-modules" testComponent)
                sources <- SourceGuard.readLibrarySources packageRoot description
                case [(path, source) | (name, path, source) <- sources, name == coreModule] of
                    [(path, source)] -> do
                        SourceGuard.repoRelativePath packageRoot path
                            @?= "internal/lifecycle-representation/HostBootstrap/Lifecycle/Snapshot/Core.hs"
                        assertBool
                            "the snapshot representation imports only primitive data vocabulary"
                            (all (`elem` ["Data.ByteString", "Data.Text", "Data.Word"]) (SourceGuard.haskellImports source))
                    _ -> assertFailure "the shared snapshot core has no unique library source"
                definitions <-
                    traverse
                        ( \(name, _, source) -> do
                            names <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                            pure (name, names)
                        )
                        sources
                mapM_
                    ( \representationName ->
                        [name | (name, names) <- definitions, representationName `elem` names] @?= [coreModule]
                    )
                    ["CanonicalPlanSnapshot", "StablePlanSnapshot", "canonicalPlanSnapshotFormatVersion"]
                sort [name | (name, _, source) <- sources, SourceGuard.importsModule coreModule source]
                    @?= ["HostBootstrap.Lifecycle.Plan", "HostBootstrap.ProjectPlan"]
        , testCase "the execution state has one private shared owner" $
            -- See DEVELOPMENT_PLAN/rationale.md#interpreter-state-has-one-private-production-representation.
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                description <- SourceGuard.readPackageDescription
                let coreModule = "HostBootstrap.Lifecycle.Execution.Core"
                    coreUnit = "hostbootstrap-core:lifecycle-representation-internal"
                    requiredStanza name =
                        maybe (assertFailure ("missing Cabal component: " <> name)) pure (SourceGuard.namedStanza name description)
                representation <- requiredStanza "library lifecycle-representation-internal"
                components <-
                    traverse
                        requiredStanza
                        ["library", "test-suite hostbootstrap-core-test", "test-suite hostbootstrap-provider-live-linux-cpu"]
                SourceGuard.fieldValues "visibility" representation @?= ["private"]
                SourceGuard.fieldValues "hs-source-dirs" representation @?= ["internal/lifecycle-representation"]
                mapM_
                    ( \component -> do
                        length (filter (== coreUnit) (SourceGuard.fieldValues "build-depends" component)) @?= 1
                        mapM_
                            ( \field ->
                                assertBool
                                    ("a consumer owns or exposes another execution core through " <> field)
                                    (coreModule `notElem` SourceGuard.fieldModules field component)
                            )
                            ["exposed-modules", "other-modules", "reexported-modules"]
                    )
                    components
                sources <- SourceGuard.readLibrarySources packageRoot description
                case [(path, source) | (name, path, source) <- sources, name == coreModule] of
                    [(path, source)] -> do
                        SourceGuard.repoRelativePath packageRoot path
                            @?= "internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs"
                        assertBool
                            "the execution representation imports a second library identity"
                            (all (`elem` ["Data.ByteString", "Data.IORef", "Data.Text", "Data.Word"]) (SourceGuard.haskellImports source))
                        exports <- requiredModuleExports coreModule source
                        mapM_
                            ( \representationName -> do
                                assertBool (representationName <> " is absent") (representationName `elem` exports)
                                assertBool
                                    (representationName <> " exposes its constructor")
                                    (not (containsTokenSequence [representationName, "("] exports))
                            )
                            ["CarriedResource", "ResourceCarrierCore", "StepRuntimeCore"]
                    _ -> assertFailure "the shared execution core has no unique library source"
                definitions <-
                    traverse
                        ( \(name, _, source) -> do
                            names <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                            pure (name, names)
                        )
                        sources
                mapM_
                    ( \representationName ->
                        [name | (name, names) <- definitions, representationName `elem` names] @?= [coreModule]
                    )
                    ["CarriedResource", "ResourceCarrierCore", "newResourceCarrierCore", "StepRuntimeCore", "newStepRuntimeCore"]
                [name | (name, _, source) <- sources, SourceGuard.importsModule coreModule source]
                    @?= ["HostBootstrap.Lifecycle.Execution.Internal"]
        , testCase "exactly the audited production modules import the plan kernel" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                sources <- readProductionSources packageRoot
                let importerSources =
                        [ (moduleName, source)
                        | (moduleName, _path, source) <- sources
                        , SourceGuard.importsModule "HostBootstrap.Lifecycle.Plan" source
                        ]
                    importers =
                        sort
                            (map fst importerSources)
                    allowed =
                        sort
                            [ "HostBootstrap.ProjectPlan"
                            , "HostBootstrap.ProjectPlan.Construct"
                            , "HostBootstrap.ProjectPlan.Frame"
                            , "HostBootstrap.ProjectPlan.Handoff.Internal"
                            , "HostBootstrap.ProjectPlan.Projection.Internal"
                            , "HostBootstrap.ProjectPlan.Snapshot"
                            , "HostBootstrap.Authority.ProjectPlan"
                            , "HostBootstrap.Chain"
                            , "HostBootstrap.Cluster.Backend"
                            , "HostBootstrap.Cluster.Budget"
                            , "HostBootstrap.Cluster.Reconcile"
                            , "HostBootstrap.Cluster.Workload.Binding"
                            , "HostBootstrap.Cluster.Workload"
                            , "HostBootstrap.Command.Child"
                            , "HostBootstrap.Command.Child.Reverse"
                            , "HostBootstrap.Command.LifecycleEntry"
                            , "HostBootstrap.Lifecycle.Context"
                            , "HostBootstrap.Lifecycle.Mode"
                            , "HostBootstrap.Lifecycle.Recovery"
                            , "HostBootstrap.Lifecycle.ResourceRecord"
                            , "HostBootstrap.Lifecycle.Rooted"
                            , "HostBootstrap.Lifecycle.Rooted.Node"
                            , "HostBootstrap.Lifecycle.RootedPlan"
                            , "HostBootstrap.Lifecycle.RootedPlan.Internal"
                            , "HostBootstrap.Lifecycle.Session"
                            , "HostBootstrap.Reconcile"
                            , "HostBootstrap.Recovery.Provider"
                            , "HostBootstrap.Substrate.Provider.Backend"
                            , "HostBootstrap.Teardown.Internal"
                            ]
                importers @?= allowed
                case lookup "HostBootstrap.Cluster.Reconcile" importerSources of
                    Nothing -> assertFailure "the cluster cordon no longer reads its admitted configuration"
                    Just source ->
                        SourceGuard.moduleImportTokens "HostBootstrap.Lifecycle.Plan" source
                            @?= Just ["projectPlanValidatedConfigKernel"]
                case lookup "HostBootstrap.Lifecycle.ResourceRecord" importerSources of
                    Nothing -> assertFailure "the resource-record verifier no longer takes the bound plan witness"
                    Just source ->
                        fmap (filter (/= ",")) (SourceGuard.moduleImportTokens "HostBootstrap.Lifecycle.Plan" source)
                            @?= Just
                                [ "BoundPlanSnapshot"
                                , "CanonicalPlanSnapshot"
                                , "boundPlanSnapshotBytesKernel"
                                , "canonicalPlanRecoveryFramesKernel"
                                , "canonicalPlanResourceMembersKernel"
                                , "canonicalPlanSnapshotBytes"
                                , "canonicalPlanSnapshotDigest"
                                ]
                mapM_
                    ( \(moduleName, source) ->
                        if moduleName == "HostBootstrap.Command.LifecycleEntry"
                            then do
                                assertBool
                                    (moduleName <> " owns its fixed Chain interpreter")
                                    (SourceGuard.importsModule "HostBootstrap.Chain" source)
                                assertBool
                                    (moduleName <> " owns its fixed SelfRef interpreter input")
                                    (SourceGuard.importsModule "HostBootstrap.Lift" source)
                            else
                                if moduleName == "HostBootstrap.Chain"
                                    then
                                        assertContains
                                            "Chain imports only its existing lift argument types"
                                            "import HostBootstrap.Lift ( LiftContext, SelfRef, )"
                                            (normalizeHaskellSource source)
                                    else
                                        assertBool
                                            (moduleName <> " imports the effectful HostBootstrap.Lift module")
                                            (not (SourceGuard.importsModule "HostBootstrap.Lift" source))
                    )
                    importerSources
                runnerUses <-
                    traverse
                        ( \(moduleName, _path, source) -> do
                            called <- definitionUsesIdentifier "runChainFromFrameWithDescentFailure" source
                            pure [moduleName | called]
                        )
                        [ row
                        | row@(moduleName, _path, source) <- sources
                        , moduleName /= "HostBootstrap.Chain"
                        , SourceGuard.countHaskellIdentifier "runChainFromFrameWithDescentFailure" source > 0
                        ]
                let fixedRunnerCallers = sort (concat runnerUses)
                fixedRunnerCallers @?= ["HostBootstrap.Command.LifecycleEntry"]
        , testCase "the plan foundation depends only on the pure lift-context vocabulary" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                let foundationalModules =
                        [ "HostBootstrap.Step"
                        , "HostBootstrap.ProjectPlan"
                        , "HostBootstrap.Lifecycle.Plan"
                        ]
                foundationalSources <-
                    traverse
                        ( \moduleName -> do
                            source <- readModuleSource packageRoot moduleName
                            pure (moduleName, source)
                        )
                        foundationalModules
                mapM_
                    ( \(label, source) -> do
                        assertBool
                            (label <> " does not import HostBootstrap.Lift.Context")
                            (SourceGuard.importsModule "HostBootstrap.Lift.Context" source)
                        assertBool
                            (label <> " imports the effectful HostBootstrap.Lift module")
                            (not (SourceGuard.importsModule "HostBootstrap.Lift" source))
                        mapM_
                            ( \providerModule ->
                                assertBool
                                    (label <> " imports provider realization " <> providerModule)
                                    (not (SourceGuard.importsModule providerModule source))
                            )
                            [ "HostBootstrap.Incus"
                            , "HostBootstrap.Lima"
                            , "HostBootstrap.Wsl2"
                            ]
                    )
                    foundationalSources
                chainSource <- readModuleSource packageRoot "HostBootstrap.Chain"
                assertBool
                    "Chain does not import the effectful HostBootstrap.Lift module"
                    (SourceGuard.importsModule "HostBootstrap.Lift" chainSource)
        , testCase "static and finalized project specifications retain their exact indices" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                cliSource <- readModuleSource packageRoot "HostBootstrap.CLI"
                constructSource <-
                    readModuleSource packageRoot "HostBootstrap.ProjectPlan.Construct"
                internalSource <-
                    readModuleSource packageRoot "HostBootstrap.ProjectPlan.Construct.Internal"
                let cli = normalizeHaskellSource cliSource
                    construct = normalizeHaskellSource constructSource
                    internal = normalizeHaskellSource internalSource
                assertContains
                    "the static ProjectSpec authoring-family header"
                    "data ProjectSpec cfg tcfg = ProjectSpec"
                    cli
                assertContains
                    "the finalized scope/specification header"
                    "data FinalizedProjectSpec scope specDigest cfg = FinalizedProjectSpec"
                    internal
                assertContains
                    "the finalized specification's nominal roles"
                    "type role FinalizedProjectSpec nominal nominal nominal"
                    internal
                assertAbsent
                    "the public construction facade does not own the finalized representation"
                    "data FinalizedProjectSpec"
                    construct
        , testCase "forward-child projection ownership is hidden, fixed-unit, acyclic, and frozen" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                cliPath <- requiredModulePath packageRoot "HostBootstrap.CLI"
                constructPath <- requiredModulePath packageRoot "HostBootstrap.ProjectPlan.Construct"
                internalPath <- requiredModulePath packageRoot "HostBootstrap.ProjectPlan.Construct.Internal"
                cliBytes <- ByteString.readFile cliPath
                constructBytes <- ByteString.readFile constructPath
                internalBytes <- ByteString.readFile internalPath
                let cliSource = Text.unpack (TextEncoding.decodeUtf8 cliBytes)
                    constructSource = Text.unpack (TextEncoding.decodeUtf8 constructBytes)
                    internalSource = Text.unpack (TextEncoding.decodeUtf8 internalBytes)
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                constructExports <-
                    requiredModuleExports
                        "HostBootstrap.ProjectPlan.Construct"
                        constructSource
                internalExports <-
                    requiredModuleExports
                        "HostBootstrap.ProjectPlan.Construct.Internal"
                        internalSource
                publicExports <- readPublicModuleExports packageRoot
                partsSource <-
                    requiredSourceSection
                        "the legacy finalized-spec parts fold"
                        "withFinalizedProjectSpecPartsKernel ::"
                        "finalizedProjectCodecKernel ::"
                        internalSource
                let kernelSource =
                        unlines
                            ( dropWhile
                                (not . isPrefixOf "withFinalizedForwardChildProjectionKernel ::")
                                (lines internalSource)
                            )
                    cli = normalizeHaskellSource cliSource
                    internal = normalizeHaskellSource internalSource
                    kernel = normalizeHaskellSource kernelSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    users identifier =
                        sort
                            [ moduleName
                            | (moduleName, _path, source) <- sources
                            , SourceGuard.countHaskellIdentifier identifier source > 0
                            ]
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    sprintOwners =
                        sort
                            [ moduleName
                            | (moduleName, _path, source) <- sources
                            , any
                                (\identifier -> SourceGuard.countHaskellIdentifier identifier source > 0)
                                [ "addForwardChildPlan"
                                , "withFinalizedProjectSpecKernel"
                                , "withFinalizedForwardChildProjectionKernel"
                                ]
                            ]
                    forbiddenPrefixes =
                        [ "HostBootstrap.CLI"
                        , "HostBootstrap.ProjectPlan"
                        , "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.Chain"
                        , "HostBootstrap.Command"
                        , "HostBootstrap.Handoff"
                        ]
                    forbiddenImports =
                        [ (prefix, imported)
                        | imported <- SourceGuard.haskellImports internalSource
                        , prefix <- forbiddenPrefixes
                        , imported == prefix || (prefix <> ".") `isPrefixOf` imported
                        ]
                    declarationName sourceLine =
                        case words (dropWhile isSpace sourceLine) of
                            "data" : name : _ -> [name]
                            "newtype" : name : _ -> [name]
                            "type" : "role" : _ -> []
                            "type" : name : _ -> [name]
                            _ -> []
                    namedDeclarations =
                        sort
                            ( concatMap
                                declarationName
                                ( lines cliSource
                                    <> lines constructSource
                                    <> lines internalSource
                                )
                            )
                    internalSignificant = significantHaskellLineCount internalSource
                    -- Dated 2026-11-01 attribution before this ownership adoption:
                    -- Construct 631 / Internal 226 plus CLI and the old 394 + 618
                    -- baseline/later 46 + 5 + 10 + 3 + 8 + 4 allowances yielded 216
                    -- source lines and one metadata line, 217 total, below 400.
                    -- That shared-file arithmetic is historical evidence, not
                    -- a live freeze of unrelated child-admission code.
                    cabalAttribution =
                        length
                            ( filter
                                (== "HostBootstrap.ProjectPlan.Construct.Internal")
                                privateModules
                            )
                assertBool
                    "the hidden projector kernel source marker is missing"
                    (not (null kernelSource))
                filter (/= ",") internalExports
                    @?= [ "FinalizedProjectSpec"
                        , "finalizedProjectCodecKernel"
                        , "finalizedProjectServicesKernel"
                        , "withFinalizedProjectSpecKernel"
                        , "withHarnessFinalizedProjectSpecKernel"
                        , "withFinalizedProjectSpecPartsKernel"
                        , "withFinalizedForwardChildProjectionKernel"
                        , "reindexFinalizedProjectSpecKernel"
                        , "refuseForwardChildPlan"
                        ]
                assertBool
                    "the public facade no longer exports FinalizedProjectSpec abstractly"
                    ("FinalizedProjectSpec" `elem` constructExports)
                assertBool
                    "the public facade exports the FinalizedProjectSpec constructor"
                    (not (containsTokenSequence ["FinalizedProjectSpec", "("] constructExports))
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "withFinalizedForwardChildProjectionKernel"
                    , "finalizedForwardChildProjector"
                    ]
                length
                    (filter (== "HostBootstrap.ProjectPlan.Construct.Internal") privateModules)
                    @?= 1
                assertBool
                    "the hidden finalized-spec owner appears in exposed-modules"
                    ("HostBootstrap.ProjectPlan.Construct.Internal" `notElem` exposed)
                importers "HostBootstrap.ProjectPlan.Construct.Internal"
                    @?= [ "HostBootstrap.CLI"
                        , "HostBootstrap.Lifecycle.RootedPlan"
                        , "HostBootstrap.Lifecycle.RootedPlan.Internal"
                        , "HostBootstrap.ProjectPlan.Construct"
                        , "HostBootstrap.ProjectPlan.Projection.Internal"
                        ]
                users "withFinalizedForwardChildProjectionKernel"
                    @?= [ "HostBootstrap.ProjectPlan.Construct.Internal"
                        , "HostBootstrap.ProjectPlan.Projection.Internal"
                        ]
                users "addForwardChildPlan" @?= ["HostBootstrap.CLI"]
                sprintOwners
                    @?= [ "HostBootstrap.CLI"
                        , "HostBootstrap.ProjectPlan.Construct"
                        , "HostBootstrap.ProjectPlan.Construct.Internal"
                        , "HostBootstrap.ProjectPlan.Projection.Internal"
                        ]
                forbiddenImports @?= []
                namedDeclarations
                    @?= sort
                        [ "FinalizedProjectSpec"
                        , "ProjectSpec"
                        , "ProjectSpecBuilder"
                        , "ProjectSpecError"
                        , "StepFragment"
                        ]
                mapM_
                    (\(label, fragment, body) -> assertContains label fragment body)
                    [
                        ( "ProjectSpec retains one scope-polymorphic pure projector"
                        , "psForwardChildPlan :: forall scope. cfg scope -> ParentFrameId -> ChildFrameId -> LiftContext -> Either String (FilePath, cfg scope, StepPlan)"
                        , cli
                        )
                    ,
                        ( "ProjectSpecBuilder retains the same scope-polymorphic pure projector"
                        , "pbForwardChildPlan :: forall scope. cfg scope -> ParentFrameId -> ChildFrameId -> LiftContext -> Either String (FilePath, cfg scope, StepPlan)"
                        , cli
                        )
                    ,
                        ( "the public installer accepts exactly the fixed projector shape"
                        , "addForwardChildPlan :: ( forall scope. cfg scope -> ParentFrameId -> ChildFrameId -> LiftContext -> Either String (FilePath, cfg scope, StepPlan) ) -> ProjectSpecBuilder cfg tcfg -> ProjectSpecBuilder cfg tcfg"
                        , cli
                        )
                    ,
                        ( "the hidden kernel consumes the exact parent config and has a fixed refusal callback"
                        , "withFinalizedForwardChildProjectionKernel :: FinalizedProjectSpec scope specDigest cfg -> ValidatedConfig scope specDigest parentConfigId (cfg scope) -> ParentFrameId -> ChildFrameId -> LiftContext -> ( forall childConfigId. FilePath -> ValidatedConfig scope specDigest childConfigId (cfg scope) -> StepPlan -> IO (Either Text ()) ) -> IO (Either Text ())"
                        , kernel
                        )
                    ]
                assertFragmentsInOrder
                    "real-project construction starts refusing, installs once, and saturates duplicates"
                    [ "pbForwardChildPlan = refuseForwardChildPlan"
                    , "pbForwardChildPlanCount = 0"
                    , "addForwardChildPlan projector builder ="
                    , "pbForwardChildPlan = projector"
                    , "pbForwardChildPlanCount = case pbForwardChildPlanCount builder of"
                    , "0 -> 1"
                    , "_ -> 2"
                    , "psForwardChildPlan = pbForwardChildPlan builder"
                    , "pbForwardChildPlanCount builder == 0 = Left MissingForwardChildPlan"
                    , "pbForwardChildPlanCount builder /= 1 = Left DuplicateForwardChildPlan"
                    ]
                    cli
                SourceGuard.countHaskellTokenSequence
                    (SourceGuard.haskellTokens "(psStepPlan spec) (psForwardChildPlan spec)")
                    cliSource
                    @?= 1
                SourceGuard.countHaskellTokenSequence
                    (SourceGuard.haskellTokens "(bareStepPlan progName) refuseForwardChildPlan")
                    cliSource
                    @?= 1
                assertFragmentsInOrder
                    "the exact retained projector precedes canonical child-config validation and fixed callback flattening"
                    [ "case projector"
                    , "validatedConfigValue parentConfig"
                    , "parentFrame"
                    , "childFrame"
                    , "liftContext of"
                    , "Left failure ->"
                    , "Text.pack failure"
                    , "Right (path, childConfig, plan) ->"
                    , "withValidatedConfig codec childConfig"
                    , "\\_wire exactConfig -> use path exactConfig plan"
                    , "case validated of"
                    , "Left failure ->"
                    , "Text.pack failure"
                    , "Right (Left failure) -> failure `seq` pure (Left failure)"
                    , "Right (Right ()) -> pure (Right ())"
                    ]
                    kernel
                assertFragmentsInOrder
                    "Harness refinalization reuses the exact static projector"
                    [ "baseCodec staticServices staticPlanBuilder staticProjector use ="
                    , "FinalizedProjectSpec finalCodec finalServices staticPlanBuilder staticProjector staticServices staticPlanBuilder staticProjector"
                    , "FinalizedProjectSpec _ _ _ _ staticServices staticPlanBuilder staticProjector"
                    , "withFinalizedProjectSpecKernel baseCodec staticServices staticPlanBuilder staticProjector use"
                    ]
                    internal
                assertContains
                    "the hidden finalizer derives its scope tag from the indexed codec"
                    "withFinalizedProjectSpecKernel :: forall scope specDigest cfg result. (KnownScopeKind scope) => ProjectCodec scope specDigest cfg"
                    internal
                assertContains
                    "the registry receives the type-derived scope tag"
                    "withFinalizedServiceRegistry baseCodec staticServices"
                    internal
                assertContains
                    "the public finalizer requires a known scope index"
                    "withFinalizedProjectSpec :: (KnownScopeKind scope) => ProjectCodec scope initialDigest cfg"
                    (normalizeHaskellSource constructSource)
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier kernelSource @?= 0)
                    [ "ByteString"
                    , "CanonicalProjectRoot"
                    , "PlanDraft"
                    , "ProjectPlan"
                    , "VerifiedConfigWire"
                    , "internalFinalizedProjectPlanBuilder"
                    , "internalStaticProjectPlanBuilder"
                    , "renderScopedProjectConfigBytes"
                    , "topology"
                    ]
                SourceGuard.countHaskellIdentifier "withValidatedConfig" kernelSource @?= 1
                SourceGuard.countHaskellIdentifier "validatedConfigValue" kernelSource @?= 1
                SourceGuard.countHaskellIdentifier "projector" kernelSource @?= 2
                SourceGuard.countHaskellIdentifier "staticProjector" internalSource @?= 7
                SourceGuard.countHaskellIdentifier "addForwardChildPlan" cliSource @?= 3
                SourceGuard.countHaskellIdentifier "pbForwardChildPlanCount" cliSource @?= 6
                SourceGuard.countHaskellIdentifier "refuseForwardChildPlan" cliSource @?= 3
                SourceGuard.countHaskellIdentifier "psForwardChildPlan" cliSource @?= 3
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier partsSource @?= 0)
                    [ "FilePath"
                    , "LiftContext"
                    , "projector"
                    , "withFinalizedForwardChildProjectionKernel"
                    ]
                -- DEVELOPMENT_PLAN/rationale.md#forward-child-freezes-cover-owned-declarations
                forwardingSource <-
                    requiredSourceSectionFrom
                        "the five finalized-spec forwarding declarations"
                        "withFinalizedProjectSpec ::"
                        "projectPlanStepPlan ::"
                        constructSource
                let forwardingNames =
                        [ "withFinalizedProjectSpec"
                        , "withHarnessFinalizedProjectSpec"
                        , "withFinalizedProjectSpecParts"
                        , "finalizedProjectCodec"
                        , "finalizedProjectServices"
                        ]
                declaredForwarders <-
                    either
                        assertFailure
                        pure
                        (SourceGuard.haskellDefinitionNames forwardingSource)
                declaredForwarders @?= sort forwardingNames
                forwardingClauses <- forM forwardingNames $ \name -> do
                    clauses <-
                        either
                            assertFailure
                            pure
                            (SourceGuard.haskellDefinitionClauseTokens name forwardingSource)
                    length clauses @?= 1
                    pure (name, clauses)
                let forwardingBytes =
                        LazyByteString.toStrict
                            (Aeson.encode (SourceGuard.haskellTokens forwardingSource, forwardingClauses))
                sha256Text forwardingBytes
                    @?= "f56f25eaf564ccd124f0fc3da556d83a052906329ba8a153f9132783945fc3b6"
                sha256Text internalBytes
                    @?= "3065b411b7e3ff2ceb9c0073c38ac114b13c427be2cade80bb4339f6ff9625bb"
                internalSignificant @?= 230
                cabalAttribution @?= 1
        , testCase "catalog-forward handoff is exact, inert, hidden, acyclic, and frozen" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                handoffPath <- requiredModulePath packageRoot "HostBootstrap.ProjectPlan.Handoff.Internal"
                handoffBytes <- ByteString.readFile handoffPath
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                let handoffSource = Text.unpack (TextEncoding.decodeUtf8 handoffBytes)
                    handoff = normalizeHaskellSource handoffSource
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                metadataUntrusted <- exposedOutsideTrustedImplementation cabalSource
                handoffExports <-
                    requiredModuleExports
                        "HostBootstrap.ProjectPlan.Handoff.Internal"
                        handoffSource
                publicExports <- readPublicModuleExports packageRoot
                let exposed = metadataPublic
                    untrustedExposed = metadataUntrusted
                    privateModules = metadataHidden
                    users identifier =
                        sort
                            [ moduleName
                            | (moduleName, _path, source) <- sources
                            , SourceGuard.countHaskellIdentifier identifier source > 0
                            ]
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    importedByHandoff = sort (SourceGuard.haskellImports handoffSource)
                filter (/= ",") handoffExports
                    @?= [ "CatalogForwardHandoff"
                        , "withCatalogForwardHandoffKernel"
                        , "withCatalogForwardProcessInputsKernel"
                        ]
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "PlannedForwardHandoff"
                    , "withPlannedForwardHandoffKernel"
                    , "withPlannedForwardProcessInputsKernel"
                    , "CatalogForwardHandoff"
                    , "withCatalogForwardHandoffKernel"
                    , "withCatalogForwardProcessInputsKernel"
                    , "withProjectedProjectPlanKernel"
                    , "canonicalProjectedRootKernel"
                    ]
                length
                    (filter (== "HostBootstrap.ProjectPlan.Handoff.Internal") privateModules)
                    @?= 1
                assertBool
                    "the planned-forward package owner appears in the main exposed modules"
                    ("HostBootstrap.ProjectPlan.Handoff.Internal" `notElem` exposed)
                assertBool
                    "the planned-forward package owner is exposed outside its trusted implementation owner"
                    ("HostBootstrap.ProjectPlan.Handoff.Internal" `notElem` untrustedExposed)
                importers "HostBootstrap.ProjectPlan.Handoff.Internal"
                    @?= [ "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Process.Route"
                        ]
                mapM_
                    (\name -> users name @?= [])
                    [ "PlannedForwardHandoff"
                    , "withPlannedForwardHandoffKernel"
                    , "withPlannedForwardProcessInputsKernel"
                    , "withValidatedNestedLifecycleContext"
                    ]
                users "CatalogForwardHandoff"
                    @?= [ "HostBootstrap.Handoff.Process.Route"
                        , "HostBootstrap.ProjectPlan.Handoff.Internal"
                        ]
                users "withCatalogForwardHandoffKernel"
                    @?= [ "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.ProjectPlan.Handoff.Internal"
                        ]
                users "withCatalogForwardProcessInputsKernel"
                    @?= [ "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Process.Route"
                        , "HostBootstrap.ProjectPlan.Handoff.Internal"
                        ]
                importedByHandoff
                    @?= sort
                        [ "Data.ByteString"
                        , "Data.Text"
                        , "HostBootstrap.Config.Class"
                        , "HostBootstrap.Config.Schema"
                        , "HostBootstrap.Context"
                        , "HostBootstrap.Handoff"
                        , "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.Lifecycle.RootedPlan"
                        , "HostBootstrap.Lift.Context"
                        , "HostBootstrap.ProjectPlan.Frame"
                        , "HostBootstrap.Step"
                        ]
                mapM_
                    ( \dependency ->
                        case [ source
                             | (moduleName, _path, source) <- sources
                             , moduleName == dependency
                             ] of
                            [dependencySource] ->
                                assertBool
                                    (dependency <> " reverses the planned-forward dependency DAG")
                                    ( not
                                        ( SourceGuard.importsModule
                                            "HostBootstrap.ProjectPlan.Handoff.Internal"
                                            dependencySource
                                        )
                                    )
                            observed ->
                                assertFailure
                                    ( "expected one production source for "
                                        <> dependency
                                        <> ", observed "
                                        <> show (length observed)
                                    )
                    )
                    [ "HostBootstrap.Config.Schema"
                    , "HostBootstrap.Context"
                    , "HostBootstrap.Handoff"
                    , "HostBootstrap.Lifecycle.Context.Internal"
                    , "HostBootstrap.Lifecycle.Plan"
                    , "HostBootstrap.Lifecycle.RootedPlan"
                    , "HostBootstrap.Lift.Context"
                    , "HostBootstrap.ProjectPlan.Construct.Internal"
                    , "HostBootstrap.ProjectPlan.Frame"
                    , "HostBootstrap.ProjectPlan.Projection.Internal"
                    , "HostBootstrap.Step"
                    ]
                SourceGuard.countHaskellTokenSequence ["data", "CatalogForwardHandoff"] handoffSource @?= 1
                SourceGuard.countHaskellIdentifier "data" handoffSource @?= 1
                SourceGuard.countHaskellIdentifier "newtype" handoffSource @?= 0
                assertContains
                    "the catalog package has exactly eight nominal phantom authorities"
                    "type role CatalogForwardHandoff nominal nominal nominal nominal nominal nominal nominal nominal"
                    handoff
                assertContains
                    "the catalog package retains no lifecycle context, parent plan, or specification index"
                    "CatalogForwardHandoff :: (ProjectCfg cfg) => CurrentFrame scope parentPlanId parentFrame -> ProjectPlan scope specDigest childPlanId childConfigId cfg -> PlanDigestBinding scope specDigest childPlanDigest childPlanId -> CurrentFrame scope childPlanId childFrame -> Text -> Text -> LiftContext -> LiftContext -> HandoffBindingInput -> ByteString -> Text -> Text -> [OperationKey] -> CatalogForwardHandoff scope rootPlanId brokerGeneration catalogId parentFrame childPlanDigest childConfigId childFrame"
                    handoff
                assertContains
                    "the sole catalog producer takes only the catalog and the requested edge coordinates"
                    "withCatalogForwardHandoffKernel :: RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> Text -> Text -> ( forall parentFrame childPlanDigest childConfigId childFrame. CatalogForwardHandoff scope rootPlanId brokerGeneration catalogId parentFrame childPlanDigest childConfigId childFrame -> IO (Either Text ()) ) -> IO (Either Text ())"
                    handoff
                assertFragmentsInOrder
                    "catalog selection precedes every frame, configuration, digest, and route recheck"
                    [ "case withRootedPlanCatalogEdgeKernel catalog (ParentFrameId requestedParent) (ChildFrameId requestedChild) sealCatalog of"
                    , "Left failure -> pure (Left (catalogFailure failure))"
                    , "Right action -> action"
                    , "sealCatalog parentCurrent childPlan binding childCurrent (RawLiftRoute raw) (StrippedLiftRoute route) payload (ConfigDigest configDigest) (PayloadDigest payloadDigest) keys"
                    , "currentFrameId childCurrent /= requestedChild"
                    , "Context.currentFrame (cfgContext (validatedConfigValue childConfig)) /= requestedChild"
                    , "validatedConfigDigest childConfig /= configDigest"
                    , "configDigest /= payloadDigest"
                    , "childConfigDigest payload /= payloadDigest"
                    , "planDigestBindingDigestKernel binding /= renderedChildPlanDigest"
                    , "not (oneLayer raw) || not (oneLayer route)"
                    , "runCatalogForward"
                    ]
                    handoff
                assertFragmentsInOrder
                    "the binding input is rebuilt only from admitted evidence"
                    [ "childConfig = projectPlanValidatedConfigKernel childPlan"
                    , "renderedChildPlanDigest = stablePlanSnapshotDigestKernel (renderSnapshotKernel childPlan)"
                    , "requestedSpecDigest = validatedConfigSpecDigest childConfig"
                    , "requestedPayloadKind = NarrowedProjectConfig"
                    , "requestedPlanRevision = planDigestBindingDigestKernel binding"
                    , "requestedParentFrame = requestedParent"
                    , "requestedChildFrame = requestedChild"
                    , "requestedChildConfigDigest = configDigest"
                    , "requestedPhase = \"execute\""
                    ]
                    handoff
                assertContains
                    "the catalog Process fold exposes only the stripped route, exact input, and canonical payload"
                    "withCatalogForwardProcessInputsKernel package use = runCatalogForward package expose where expose (CatalogForwardHandoff _ _ _ _ _ _ _ route input payload _ _ _) = use route input payload"
                    handoff
                assertContains
                    "all thirteen retained catalog fields are forced before either callback"
                    "runCatalogForward package@(CatalogForwardHandoff parentCurrent childPlan binding childCurrent parent child raw route input payload configDigest payloadDigest keys) use = parentCurrent `seq` childPlan `seq` binding `seq` childCurrent `seq` parent `seq` child `seq` raw `seq` route `seq` input `seq` payload `seq` configDigest `seq` payloadDigest `seq` keys `seq` use package"
                    handoff
                assertContains
                    "both admitted routes are held to exactly one lift layer"
                    "oneLayer context = case liftLayers context of [_] -> True _ -> False"
                    handoff
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier handoffSource @?= 0)
                    [ "withRootedPlanCatalogKernel"
                    , "withRootedPlanCatalogRootKernel"
                    , "withRootedPlanCatalogEntriesKernel"
                    , "withRootedPlanCatalogEntryKernel"
                    , "rootedPlanCatalogManifestKernel"
                    , "rootedPlanCatalogManifestMatchesKernel"
                    , "rootedPlanCatalogRecordIdentityKernel"
                    , "RootedPlanCatalogRoot"
                    , "RootedPlanCatalogDescent"
                    ]
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier handoffSource @?= 0)
                    [ "HandoffBinding"
                    , "SelfRef"
                    , "CanonicalProjectRoot"
                    , "CreateProcess"
                    , "createProcess"
                    , "runAuthorizedChildCursorKernel"
                    , "registerHandoffEdge"
                    , "grantHandoff"
                    , "verifyHandoff"
                    , "withRootBroker"
                    , "openBinaryFile"
                    , "forkIO"
                    , "withProjectedProjectPlanKernel"
                    , "withFinalizedForwardChildProjectionKernel"
                    , "renderScopedProjectConfigBytes"
                    , "deriveContainerContext"
                    ]
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("planned-forward package imports runtime owner " <> moduleName)
                            (not (SourceGuard.importsModule moduleName handoffSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Lift"
                    , "System.IO"
                    , "System.Process"
                    ]
                sha256Text handoffBytes
                    @?= "034d7c8ed6714bedbdd41b1895c1549de86ffbe0e0fb01f062979d45bf251fc5"
                significantHaskellLineCount handoffSource @?= 201
        , testCase "the shared immediate-target projection is VLC-free, exact, hidden, and acyclic" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                planPath <- requiredModulePath packageRoot "HostBootstrap.Lifecycle.Plan"
                projectionPath <- requiredModulePath packageRoot "HostBootstrap.ProjectPlan.Projection.Internal"
                planBytes <- ByteString.readFile planPath
                projectionBytes <- ByteString.readFile projectionPath
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                let planSource = Text.unpack (TextEncoding.decodeUtf8 planBytes)
                    projectionSource =
                        Text.unpack (TextEncoding.decodeUtf8 projectionBytes)
                    plan = normalizeHaskellSource planSource
                    projection = normalizeHaskellSource projectionSource
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                metadataUntrusted <- exposedOutsideTrustedImplementation cabalSource
                projectionExports <-
                    requiredModuleExports
                        "HostBootstrap.ProjectPlan.Projection.Internal"
                        projectionSource
                publicExports <- readPublicModuleExports packageRoot
                let exposed = metadataPublic
                    untrustedExposed = metadataUntrusted
                    privateModules = metadataHidden
                    users identifier =
                        sort
                            [ moduleName
                            | (moduleName, _path, source) <- sources
                            , SourceGuard.countHaskellIdentifier identifier source > 0
                            ]
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    projectionVocabularyUsers =
                        sort
                            [ moduleName
                            | (moduleName, _path, source) <- sources
                            , any
                                (\identifier -> SourceGuard.countHaskellIdentifier identifier source > 0)
                                [ "PlanProjectedRootInvalid"
                                , "canonicalProjectedRootKernel"
                                , "withProjectedProjectPlanKernel"
                                , "PlannedForwardHandoff"
                                , "withPlannedForwardHandoffKernel"
                                ]
                            ]
                filter (/= ",") projectionExports @?= ["withImmediateTargetAtKernel"]
                modulesExporting "withImmediateTargetKernel" publicExports @?= []
                modulesExporting "withImmediateTargetAtKernel" publicExports @?= []
                length
                    (filter (== "HostBootstrap.ProjectPlan.Projection.Internal") privateModules)
                    @?= 1
                assertBool
                    "the shared projection kernel appears in the main exposed modules"
                    ("HostBootstrap.ProjectPlan.Projection.Internal" `notElem` exposed)
                assertBool
                    "the shared projection kernel is exposed outside its trusted implementation owner"
                    ("HostBootstrap.ProjectPlan.Projection.Internal" `notElem` untrustedExposed)
                importers "HostBootstrap.ProjectPlan.Projection.Internal"
                    @?= [ "HostBootstrap.Command.Child"
                        , "HostBootstrap.Lifecycle.RootedPlan"
                        ]
                users "withImmediateTargetKernel" @?= []
                users "withImmediateTargetAtKernel" @?= ["HostBootstrap.Command.Child", "HostBootstrap.Lifecycle.RootedPlan", "HostBootstrap.ProjectPlan.Projection.Internal"]
                users "withProjectedProjectPlanKernel"
                    @?= [ "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.ProjectPlan.Projection.Internal"
                        ]
                -- The exhaustive classifier consumes the descriptive root error;
                -- projection producers and importers are pinned independently above.
                projectionVocabularyUsers
                    @?= [ "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.ProjectPlan.Projection.Internal"
                        , "HostBootstrap.Reconcile"
                        ]
                sort (SourceGuard.haskellImports projectionSource)
                    @?= sort
                        [ "Data.ByteString"
                        , "Data.List.NonEmpty"
                        , "Data.Text"
                        , "Data.Text"
                        , "Data.Text.Encoding"
                        , "HostBootstrap.Config.Class"
                        , "HostBootstrap.Config.Schema"
                        , "HostBootstrap.Config.Vocab"
                        , "HostBootstrap.Context"
                        , "HostBootstrap.Handoff"
                        , "HostBootstrap.Lifecycle.FrameRole"
                        , "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.Lift.Context"
                        , "HostBootstrap.ProjectPlan.Construct.Internal"
                        , "HostBootstrap.ProjectPlan.Frame"
                        ]
                SourceGuard.countHaskellIdentifier "data" projectionSource @?= 0
                SourceGuard.countHaskellIdentifier "newtype" projectionSource @?= 0
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier projectionSource @?= 0)
                    [ "ValidatedLifecycleContext"
                    , "withValidatedRootLifecycleContext"
                    , "withValidatedNestedLifecycleContext"
                    , "ProtectedStore"
                    , "CanonicalProjectRoot"
                    , "RootInvocationAuthority"
                    , "RootedPlanCatalog"
                    , "CreateProcess"
                    , "createProcess"
                    , "readFile"
                    , "writeFile"
                    ]
                assertContains
                    "the shared kernel takes only VLC-free parent evidence and one admitted context"
                    "withImmediateTargetAtKernel :: (ProjectCfg cfg) => Maybe ChildFrameId -> FinalizedProjectSpec scope specDigest cfg -> ProjectPlan scope specDigest parentPlanId parentConfigId cfg -> CurrentFrame scope parentPlanId parentFrame -> Context.BinaryContext -> ( forall childPlanDigest childPlanId childConfigId childFrame. ProjectPlan scope specDigest childPlanId childConfigId cfg -> PlanDigestBinding scope specDigest childPlanDigest childPlanId -> CurrentFrame scope childPlanId childFrame -> Context.BinaryContext -> Text -> Text -> LiftContext -> LiftContext -> ByteString -> Text -> Text -> HandoffBindingInput -> IO (Either Text ()) ) -> IO (Either Text ())"
                    projection
                assertFragmentsInOrder
                    "frame, admitted-config, topology, and placement joins precede edge selection"
                    [ "parentFrameId /= Context.currentFrame parentContext"
                    , "cfgContext (validatedConfigValue parentConfig) /= parentContext"
                    , "Context.validateTopology parentContext"
                    , "Context.contextPlacement parentContext"
                    , "topologyDescentEdgesKernel (topologyKernel parent)"
                    , "edgeParent == parentFrameId"
                    , "maybe True (== ChildFrameId child) requested"
                    , "[(child, rawRoute)] | [_] <- liftLayers rawRoute ->"
                    , "withFinalizedForwardChildProjectionKernel finalized parentConfig (ParentFrameId parentFrameId) (ChildFrameId child) rawRoute"
                    , "admitProjection placement child rawRoute"
                    ]
                    projection
                assertFragmentsInOrder
                    "the fixed projector yields canonical child config before independent target-plan admission"
                    [ "descriptor childConfig childPlan"
                    , "cfgContext (validatedConfigValue childConfig) /= expected"
                    , "Context.sourceRoot expected /= Text.pack descriptor"
                    , "Context.currentFrame expected /= child"
                    , "renderScopedProjectConfigBytes (finalizedProjectCodecKernel finalized) (validatedConfigValue childConfig)"
                    , "childConfigDigest payload /= validatedConfigDigest childConfig"
                    , "withProjectedProjectPlanKernel parent descriptor childConfig childPlan"
                    , "sealTarget placement expected child rawRoute payload childConfig"
                    ]
                    projection
                assertContains
                    "the projected-plan kernel fixes child plan and digest identities under one continuation"
                    "withProjectedProjectPlanKernel :: ProjectPlan scope specDigest parentPlanId parentConfigId cfg -> FilePath -> ValidatedConfig scope specDigest childConfigId (cfg scope) -> StepPlan -> ( forall childPlanDigest childPlanId. ProjectPlan scope specDigest childPlanId childConfigId cfg -> PlanDigestBinding scope specDigest childPlanDigest childPlanId -> result ) -> Either PlanError result"
                    plan
                assertFragmentsInOrder
                    "projected admission validates POSIX descriptors and inherits every parent profile term"
                    [ "not (canonicalProjectedRootKernel descriptor)"
                    , "Left (PlanProjectedRootInvalid descriptor)"
                    , "admitProjectPlanAtRootKernel (projectPlanProfileNameKernel parent) (projectPlanProfileEpochKernel parent) (projectPlanProfileProjectNameKernel parent) (projectPlanProfileStoreIdentityKernel parent) descriptor config (planDraftsAtRoot descriptor config plan)"
                    , "projectPlanIndexedSnapshotKernel admitted"
                    , "projectPlanDigestKernel admitted"
                    , "use admitted (mintPlanDigestBindingKernel snapshot digest)"
                    , "Posix.isAbsolute descriptor"
                    , "Posix.isValid descriptor"
                    , "'\\\\' `notElem` descriptor"
                    , "all (`notElem` [\".\", \"..\"]) (Posix.splitDirectories descriptor)"
                    , "Posix.normalise descriptor == descriptor"
                    , "descriptor == \"/\" || not (Posix.hasTrailingPathSeparator descriptor)"
                    ]
                    plan
                assertFragmentsInOrder
                    "ancestry comparison selects only the admitted child path"
                    [ "contextIds = map Context.topologyFrameId (Context.topologyFrames childContext)"
                    , "parentFrames = filter ((`elem` contextIds) . fst)"
                    , "targetFrames = filter ((`elem` contextIds) . fst)"
                    , "parentEdges = filter ((`elem` contextIds) . snd)"
                    , "targetEdges = filter ((`elem` contextIds) . snd)"
                    , "parentDescents = filter ((`elem` contextIds) . snd . edgePair)"
                    , "targetDescents = filter ((`elem` contextIds) . snd . edgePair)"
                    ]
                    projection
                assertFragmentsInOrder
                    "ancestry labels, IDs, edges, prior lifts, and selected lift are joined independently"
                    [ "require (parentFrames == targetFrames)"
                    , "map fst parentFrames == contextIds && map fst targetFrames == contextIds"
                    , "parentEdges == contextEdges && targetEdges == contextEdges"
                    , "map edgePair parentDescents == contextEdges && map edgePair targetDescents == contextEdges"
                    , "map descentLift parentAncestors == map descentLift targetAncestors"
                    , "selectedLiftMatches placement parentLift targetLift"
                    ]
                    projection
                mapM_
                    (\fragment -> assertContains "all exact VM derivations remain closed" fragment projection)
                    [ "deriveVMContextWithProvider Context.IncusVMProvider parent root"
                    , "deriveVMContextWithProvider Context.LimaVMProvider parent root"
                    , "deriveVMContextWithProvider Context.Wsl2VMProvider parent root"
                    , "deriveLinuxGpuContainerContext parent root"
                    , "deriveContainerContext parent root"
                    , "require (parent == targetRoute) \"the selected VM or VM-container lift differs\""
                    ]
                assertFragmentsInOrder
                    "direct host-container projection preserves every field and rebases one unambiguous durable source"
                    [ "clPlacement parent == clPlacement targetContainer"
                    , "direct container placement differs"
                    , "clImage parent == clImage targetContainer"
                    , "clExtraArgs parent == clExtraArgs targetContainer"
                    , "clRemoveAfter parent == clRemoveAfter targetContainer"
                    , "clConfigDelivery parent == clConfigDelivery targetContainer"
                    , "length parentMounts == length targetMounts"
                    , "filter (== dockerSocket) parentMounts == [dockerSocket]"
                    , "filter (== dockerSocket) targetMounts == [dockerSocket]"
                    , "case [(old, new) | (old, new) <- zip parentMounts targetMounts, old /= new] of [(old, new)]"
                    , "writable parentMounts == [old] && writable targetMounts == [new]"
                    , "target old == target new"
                    , "target new /= \"/var/run/docker.sock\""
                    , "not (Text.null (source old))"
                    , "source new == target new"
                    , "canonical (source new) && canonical (target new)"
                    , "_ -> refusal \"direct route must rebase exactly one mount source\""
                    , "dockerSocket = Mount \"/var/run/docker.sock\" \"/var/run/docker.sock\" False"
                    , "writable = filter (\\mount -> mount /= dockerSocket && not (readOnly mount))"
                    ]
                    projection
                assertFragmentsInOrder
                    "the canonical payload binds exact execute input before route sanitization"
                    [ "requestedSpecDigest = validatedConfigSpecDigest childConfig"
                    , "requestedPayloadKind = NarrowedProjectConfig"
                    , "requestedPlanRevision = planDigestBindingDigestKernel binding"
                    , "requestedParentFrame = parentFrameId"
                    , "requestedChildFrame = child"
                    , "requestedChildConfigDigest = validatedConfigDigest childConfig"
                    , "requestedPhase = \"execute\""
                    , "containerPayloadMatches route payload | [ViaContainer container] <- liftLayers route ="
                    , "TextEncoding.encodeUtf8 (cdPayload delivery) == payload"
                    , "Nothing -> refusal \"container handoff has no canonical config delivery\""
                    , "| otherwise = Right ()"
                    , "withoutConfigDelivery route | [ViaContainer _] <- liftLayers route = mapTerminalContainer (\\container -> container{clConfigDelivery = Nothing}) route"
                    , "| otherwise = route"
                    ]
                    projection
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("shared projection kernel imports runtime owner " <> moduleName)
                            (not (SourceGuard.importsModule moduleName projectionSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Lift"
                    , "HostBootstrap.Lifecycle.Context.Internal"
                    , "HostBootstrap.ProjectPlan.Handoff.Internal"
                    , "System.IO"
                    , "System.Process"
                    ]
                sha256Text projectionBytes
                    @?= "3d986d564344ac5a3712006e6c42b7b13fd3fbbe25198c4d46b2df4bde85e0af"
                assertBool
                    "the immediate-target projection crossed the 400-line split boundary"
                    (significantHaskellLineCount projectionSource < 400)
        , testCase "post-open response families are closed and preserve their wire labels" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                relayPath <- requiredModulePath packageRoot "HostBootstrap.Handoff.Relay"
                relaySource <- readFile' relayPath
                let relay = normalizeHaskellSource relaySource
                assertContains
                    "the response selector has exactly five constructors"
                    "data PostOpenFamily = Descend | Settled | FrameComplete | ReceiptRecorded | Refused"
                    relay
                mapM_
                    (\fragment -> assertContains "each response family has its original wire label" fragment relay)
                    [ "postOpenFamilyLabel Descend = \"descend\""
                    , "postOpenFamilyLabel Settled = \"settled\""
                    , "postOpenFamilyLabel FrameComplete = \"frame-complete\""
                    , "postOpenFamilyLabel ReceiptRecorded = \"receipt-recorded\""
                    , "postOpenFamilyLabel Refused = \"refused\""
                    ]
                assertContains
                    "the response producer accepts the closed selector"
                    "RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb -> PostOpenFamily -> ByteString"
                    relay
                assertContains
                    "the checked stage retains the wire label"
                    "Rooted.mkLifecycleStage (postOpenFamilyLabel family)"
                    relay
                buildSource <-
                    requiredSourceSectionFrom
                        "the closed response builder"
                        "build path token ordinal nonce digest stage = case family of"
                        "fitRootedRefusal ::"
                        relaySource
                assertBool
                    "the response builder must handle each family without a wildcard"
                    (not (containsTokenSequence ["_", "->"] (SourceGuard.haskellTokens buildSource)))
                mapM_
                    (\fragment -> assertContains "request kinds admit only their paired response families" fragment relay)
                    [ "nextNode nonce = require (case family of Nothing -> True Just Descend -> True Just Refused -> True Just Settled -> False Just FrameComplete -> False Just ReceiptRecorded -> False) nonce"
                    , "settlement nonce = require (case family of Nothing -> False Just Descend -> False Just Settled -> True Just FrameComplete -> False Just ReceiptRecorded -> False Just Refused -> True ) nonce"
                    , "completion nonce = require (case family of Nothing -> False Just Descend -> False Just Settled -> False Just FrameComplete -> True Just ReceiptRecorded -> False Just Refused -> True ) nonce"
                    , "receipt nonce = require (case family of Nothing -> False Just Descend -> False Just Settled -> False Just FrameComplete -> False Just ReceiptRecorded -> True Just Refused -> True ) nonce"
                    ]
                assertBool
                    "the former open-family fallback remains"
                    (not ("the post-open response family is not closed" `isInfixOf` relaySource))
        , testCase "the recursive rooted plan catalog is nominal, hidden, fold-only, and inert" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                catalogPath <- requiredModulePath packageRoot "HostBootstrap.Lifecycle.RootedPlan"
                catalogBytes <- ByteString.readFile catalogPath
                representationPath <- requiredModulePath packageRoot "HostBootstrap.Lifecycle.RootedPlan.Internal"
                representationBytes <- ByteString.readFile representationPath
                frameRolePath <- requiredModulePath packageRoot "HostBootstrap.Lifecycle.FrameRole"
                frameRoleBytes <- ByteString.readFile frameRolePath
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                let catalogSource = Text.unpack (TextEncoding.decodeUtf8 catalogBytes)
                    catalog = normalizeHaskellSource catalogSource
                    representationSource = Text.unpack (TextEncoding.decodeUtf8 representationBytes)
                    representation = normalizeHaskellSource representationSource
                    frameRoleSource = Text.unpack (TextEncoding.decodeUtf8 frameRoleBytes)
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                metadataUntrusted <- exposedOutsideTrustedImplementation cabalSource
                catalogExports <-
                    requiredModuleExports
                        "HostBootstrap.Lifecycle.RootedPlan"
                        catalogSource
                publicExports <- readPublicModuleExports packageRoot
                let exposed = metadataPublic
                    untrustedExposed = metadataUntrusted
                    privateModules = metadataHidden
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    catalogSignificant = significantHaskellLineCount catalogSource
                filter (/= ",") catalogExports
                    @?= [ "RootedPlanCatalog"
                        , "ParentFrameId"
                        , "("
                        , ".."
                        , ")"
                        , "ChildFrameId"
                        , "("
                        , ".."
                        , ")"
                        , "RawLiftRoute"
                        , "("
                        , ".."
                        , ")"
                        , "StrippedLiftRoute"
                        , "("
                        , ".."
                        , ")"
                        , "ConfigDigest"
                        , "("
                        , ".."
                        , ")"
                        , "PayloadDigest"
                        , "("
                        , ".."
                        , ")"
                        , "withRootedPlanCatalogKernel"
                        , "withRootedPlanCatalogForAcquisitionKernel"
                        , "withRootedPlanCatalogRootKernel"
                        , "withRootedPlanCatalogEntriesKernel"
                        , "withRootedPlanCatalogEntriesContinuationKernel"
                        , "withRootedPlanCatalogEdgeKernel"
                        , "rootedPlanCatalogLineageKernel"
                        , "rootedPlanCatalogChildRoutesKernel"
                        , "admittedActivationPlacementsKernel"
                        , "rootedPlanCatalogRecordIdentityKernel"
                        , "rootedPlanCatalogManifestKernel"
                        , "rootedPlanCatalogRecoverySnapshotsKernel"
                        , "RecordedRootedChildSnapshot"
                        , "recordedRootedChildSnapshotKeyKernel"
                        , "recordedRootedChildSnapshotsKernel"
                        , "verifyRecordedRootedChildSnapshotKernel"
                        , "rootedPlanCatalogManifestMatchesKernel"
                        , "recordedRootedPlanCatalogFramesKernel"
                        , "rebaseRecordedRootedPlanCatalogKernel"
                        ]
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "RootedPlanCatalog"
                    , "withRootedPlanCatalogKernel"
                    , "withRootedPlanCatalogForAcquisitionKernel"
                    , "withRootedPlanCatalogRootKernel"
                    , "withRootedPlanCatalogEntriesKernel"
                    , "withRootedPlanCatalogEntriesContinuationKernel"
                    , "withRootedPlanCatalogEdgeKernel"
                    , "rootedPlanCatalogLineageKernel"
                    , "withRootedPlanCatalogFrameKernel"
                    , "rootedPlanCatalogChildRoutesKernel"
                    , "admittedActivationPlacementsKernel"
                    , "rootedPlanCatalogRecordIdentityKernel"
                    , "rootedPlanCatalogManifestKernel"
                    , "rootedPlanCatalogRecoverySnapshotsKernel"
                    , "RecordedRootedChildSnapshot"
                    , "recordedRootedChildSnapshotKeyKernel"
                    , "recordedRootedChildSnapshotsKernel"
                    , "verifyRecordedRootedChildSnapshotKernel"
                    , "rootedPlanCatalogManifestMatchesKernel"
                    , "recordedRootedPlanCatalogFramesKernel"
                    ]
                length
                    (filter (== "HostBootstrap.Lifecycle.RootedPlan") privateModules)
                    @?= 1
                assertBool
                    "the recursive catalog appears in the main exposed modules"
                    ("HostBootstrap.Lifecycle.RootedPlan" `notElem` exposed)
                assertBool
                    "the recursive catalog is exposed outside its trusted implementation owner"
                    ("HostBootstrap.Lifecycle.RootedPlan" `notElem` untrustedExposed)
                importers "HostBootstrap.Lifecycle.RootedPlan"
                    @?= [ "HostBootstrap.Authority.FailedUp.Internal"
                        , "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.TerminalReport"
                        , "HostBootstrap.Lifecycle.Mode"
                        , "HostBootstrap.Lifecycle.Rooted"
                        , "HostBootstrap.Lifecycle.Rooted.Node"
                        , "HostBootstrap.Lifecycle.RootedPlan.Testing"
                        , "HostBootstrap.ProjectPlan.Handoff.Internal"
                        , "HostBootstrap.Teardown.Internal"
                        ]
                sort (SourceGuard.haskellImports catalogSource)
                    @?= sort
                        [ "Data.ByteString"
                        , "Data.List.NonEmpty"
                        , "Data.Text"
                        , "Data.Text"
                        , "HostBootstrap.Authority.Kernel"
                        , "HostBootstrap.Config.Class"
                        , "HostBootstrap.Context"
                        , "HostBootstrap.Lifecycle.Context.Internal"
                        , "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.Lifecycle.RootedPlan.Internal"
                        , "HostBootstrap.Lifecycle.Session"
                        , "HostBootstrap.Lift.Context"
                        , "HostBootstrap.ProjectPlan.Construct.Internal"
                        , "HostBootstrap.ProjectPlan.Frame"
                        , "HostBootstrap.ProjectPlan.Projection.Internal"
                        , "HostBootstrap.Step"
                        ]
                SourceGuard.countHaskellTokenSequence ["data", "RootedPlanCatalog"] representationSource @?= 1
                SourceGuard.countHaskellTokenSequence ["data", "RecordedRootedChildSnapshot"] representationSource @?= 1
                SourceGuard.countHaskellTokenSequence ["data", "RecordedChildCatalogEntry"] representationSource @?= 1
                SourceGuard.countHaskellIdentifier "data" representationSource @?= 3
                -- The shared frame identities and the catalog's four edge values remain distinct roles.
                SourceGuard.countHaskellIdentifier "newtype" frameRoleSource @?= 2
                forM_ ["ParentFrameId", "ChildFrameId"] $ \role ->
                    SourceGuard.countHaskellTokenSequence ["newtype", role] frameRoleSource @?= 1
                SourceGuard.countHaskellIdentifier "newtype" representationSource @?= 4
                forM_ ["RawLiftRoute", "StrippedLiftRoute", "ConfigDigest", "PayloadDigest"] $ \role ->
                    SourceGuard.countHaskellTokenSequence ["newtype", role] representationSource @?= 1
                SourceGuard.countHaskellIdentifier "type" representationSource @?= 1
                assertContains
                    "the catalog has exactly four nominal phantom authorities"
                    "type role RootedPlanCatalog nominal nominal nominal nominal"
                    representation
                assertContains
                    "the sole producer consumes the exact specification, authority, root plan, frame, and lifecycle context"
                    "withRootedPlanCatalogKernel :: (ProjectCfg cfg) => FinalizedProjectSpec scope specDigest cfg -> RootInvocationAuthority scope brokerGeneration verb -> ProjectPlan scope specDigest rootPlanId rootConfigId cfg -> CurrentFrame scope rootPlanId rootFrame -> ValidatedLifecycleContext scope specDigest rootPlanId rootConfigId rootFrame -> ( forall catalogId. RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> IO (Either Text ()) ) -> IO (Either Text ())"
                    catalog
                assertFragmentsInOrder
                    "root residency, frame evidence, and authority identity precede any projection"
                    [ "case withValidatedRootLifecycleContext lifecycle borrow of"
                    , "borrow _ _ retainedCurrent projectFrame validated ="
                    , "admitRoot retainedCurrent (projectFrameId projectFrame) (validatedContextValue validated)"
                    , "rootId /= currentFrameId retainedCurrent || rootId /= projectId"
                    , "rootId /= Context.currentFrame rootContext"
                    , "rootAuthorityProjectName authority /= projectPlanProfileProjectNameKernel rootPlan"
                    , "rootAuthorityStoreIdentity authority /= projectPlanProfileStoreIdentityKernel rootPlan"
                    , "brokerEpochWord (rootAuthorityEpoch authority) /= projectPlanProfileEpochKernel rootPlan"
                    , "root invocation authority names another broker epoch"
                    , "descendRootedPlanCatalogKernel finalized"
                    , "RootedPlanCatalogRoot finalized authority rootPlan rootCurrent lifecycle migrated"
                    , "rootId = currentFrameId rootCurrent"
                    ]
                    catalog
                assertFragmentsInOrder
                    "descent is topology-terminated, depth-bounded, and driven only by the shared kernel"
                    [ "collect catalog children"
                    , "frameName = currentFrameId current"
                    , "ChildFrameId child"
                    , "topologyDescentEdgesKernel (topologyKernel plan)"
                    , "parent == frameName"
                    , "collect accumulated [] = use accumulated"
                    , "collect accumulated (child : remaining)"
                    , "budget <= 0"
                    , "the recursive catalog exceeds the root topology depth"
                    , "withImmediateTargetAtKernel (Just child) finalized plan current context"
                    , "descendRootedPlanCatalogKernel finalized (budget - 1)"
                    , "projectedNodeKeys plan parentFrame childFrame"
                    , "collect advanced remaining"
                    ]
                    catalog
                assertContains
                    "projected node keys come only from the parent plan's own indexed steps"
                    "projectedNodeKeys plan frameName childFrame = concat [ plannedStepProjectedOperationKeysKernel step | step <- NonEmpty.toList (forwardKernel plan) , plannedStepFrameIdKernel step == frameName , oneChild || childFrame `elem` map (Text.pack . fst) (stepPlanDescentTargets graph (plannedStepStepKernel step)) ]"
                    catalog
                assertContains
                    "entries are folded in canonical root-first order"
                    "withRootedPlanCatalogEntriesKernel catalog use = collect catalog [] where collect (RootedPlanCatalogRoot _ _ _ _ _ _) collected = collected"
                    representation
                assertContains
                    "the edge fold discloses the parent level only as its own frame identity"
                    "withRootedPlanCatalogEdgeKernel :: RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> ParentFrameId -> ChildFrameId -> ( forall parentPlanId parentFrame specDigest childPlanDigest childPlanId childConfigId childFrame cfg. (ProjectCfg cfg) => CurrentFrame scope parentPlanId parentFrame -> ProjectPlan scope specDigest childPlanId childConfigId cfg -> PlanDigestBinding scope specDigest childPlanDigest childPlanId -> CurrentFrame scope childPlanId childFrame -> RawLiftRoute -> StrippedLiftRoute -> ByteString -> ConfigDigest -> PayloadDigest -> [OperationKey] -> result ) -> Either Text result"
                    catalog
                assertFragmentsInOrder
                    "missing, duplicate, sibling, and independently projected edges all refuse before the fold"
                    [ "case collect catalog [] of"
                    , "[] -> refusal \"no admitted descent edge names the requested child frame\""
                    , "[selected] -> selected"
                    , "_ -> refusal \"more than one admitted descent edge names the requested child frame\""
                    , "child /= requestedChild = collect ancestors collected"
                    , "parent /= requestedParent = refusal \"the admitted edge names another parent frame\""
                    , "withRootedPlanCatalogFrameKernel ancestors parentName joinParent"
                    , "currentFrameId parentCurrent /= parentName"
                    , "(parentName, childName, rawContext) `notElem` topologyDescentEdgesKernel (topologyKernel parentPlan)"
                    , "projectedNodeKeys parentPlan parentName childName /= keys"
                    , "use parentCurrent plan binding current raw route payload configDigest payloadDigest keys"
                    ]
                    catalog
                assertContains
                    "each catalog level stands on its own retained plan and current frame"
                    "RootedPlanCatalogRoot _ _ plan current _ _ | currentFrameId current == wanted -> use plan current | otherwise -> refusal"
                    catalog
                assertContains
                    "the durable record identity carries only the root plan's own lineage"
                    "let coordinates = projectPlanProfileProjectNameKernel plan <> \"/\" <> projectPlanProfileNameKernel plan <> \"/\" <> Text.pack (show (projectPlanProfileEpochKernel plan)) in case migrated of Nothing -> \"catalog/\" <> coordinates Just digest -> \"catalog-migration/\" <> coordinates <> \"/\" <> digest"
                    catalog
                assertFragmentsInOrder
                    "the manifest is bounded, length-framed, counted, and root-first"
                    [ "entryCount > rootedPlanCatalogEntryCeiling"
                    , "the recursive catalog manifest exceeds its entry ceiling"
                    , "ByteString.length rendered > rootedPlanCatalogManifestCeiling"
                    , "the recursive catalog manifest exceeds its byte ceiling"
                    , "entries = withRootedPlanCatalogEntriesKernel catalog manifestEntry"
                    , "withRootedPlanCatalogRootKernel catalog manifestRoot : manifestWord (fromIntegral entryCount) : entries"
                    , "manifestFrame \"hostbootstrap/rooted-plan-catalog\""
                    , "manifestText (stablePlanSnapshotSpecDigestKernel snapshot)"
                    , "manifestText (stablePlanSnapshotDigestKernel snapshot)"
                    , "manifestText (currentFrameId current)"
                    , "manifestEntry plan binding _current (ParentFrameId parent) (ChildFrameId child) _raw _route _payload (ConfigDigest configDigest) (PayloadDigest payloadDigest) keys"
                    , "manifestText (planDigestBindingDigestKernel binding)"
                    , "manifestWord (fromIntegral (length keys))"
                    ]
                    representation
                assertContains
                    "readback is strict equality over the complete canonical bytes"
                    "Right expected | expected == observed -> Right () | otherwise -> refusal \"the durable recursive catalog manifest differs from the admitted catalog\""
                    representation
                assertContains
                    "every variable-width manifest value is length-framed"
                    "manifestFrame value = manifestWord (fromIntegral (ByteString.length value)) <> value"
                    representation
                assertBool
                    "the manifest renders a raw configuration payload"
                    (not ("manifestFrame payload" `isInfixOf` catalog))
                assertContains
                    "the admitted-edge ceiling is fixed"
                    "rootedPlanCatalogEntryCeiling = 64"
                    representation
                assertContains
                    "the manifest byte ceiling is fixed"
                    "rootedPlanCatalogManifestCeiling = 65536"
                    representation
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier catalogSource @?= 0)
                    [ "withValidatedNestedLifecycleContext"
                    , "ProtectedStore"
                    , "CanonicalProjectRoot"
                    , "PlannedForwardHandoff"
                    , "CreateProcess"
                    , "createProcess"
                    , "readFile"
                    , "writeFile"
                    , "IORef"
                    , "newIORef"
                    , "unsafePerformIO"
                    , "compareAndSwapProtectedRecord"
                    , "withProtectedEntry"
                    , "LifecycleCursor"
                    , "CommandAuthority"
                    , "signHandoff"
                    , "grantHandoff"
                    ]
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("recursive catalog imports runtime owner " <> moduleName)
                            (not (SourceGuard.importsModule moduleName catalogSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Handoff"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Lift"
                    , "HostBootstrap.Protected"
                    , "System.IO"
                    , "System.Process"
                    ]
                importers "HostBootstrap.Lifecycle.RootedPlan.Internal"
                    @?= ["HostBootstrap.Lifecycle.Recovery", "HostBootstrap.Lifecycle.RootedPlan", "HostBootstrap.Lifecycle.RootedPlan.Testing"]
                sha256Text representationBytes
                    @?= "752722cd76ae282ade523e19155fab8ea8eebd2927799e542f59a0004b199aaf"
                sha256Text catalogBytes
                    @?= "53eb23d3827310800d448c1dc503202b8b72a4e6b1061cf3f634c637dbda1e6e"
                assertBool
                    "the recursive catalog owner crossed the hard 400-line split boundary"
                    (catalogSignificant < 400)
        , testCase "the rooted frame session is root-selected, hidden, nominal, and request-inert" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                rootedPath <- requiredModulePath packageRoot "HostBootstrap.Lifecycle.Rooted"
                rootedSource <- readFile' rootedPath
                rootedBytes <- ByteString.readFile rootedPath
                sessionSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Session"
                catalogSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.RootedPlan"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                rootedExports <-
                    requiredModuleExports "HostBootstrap.Lifecycle.Rooted" rootedSource
                openingEntrySource <-
                    requiredSourceSectionFrom
                        "the ordinary root opening entry points"
                        "withRootOpenedFrameSessionKernel ::"
                        "type role RecoveredFrameJournalSelection nominal"
                        rootedSource
                recoveredOpenerSource <-
                    requiredSourceSectionFrom
                        "the recovered direct opening and migration attempt"
                        "type role RecoveredFrameJournalSelection nominal"
                        "withRootOpenedFrameSessionPathKernel ::"
                        rootedSource
                openingPathSource <-
                    requiredSourceSectionFrom
                        "the ordinary root requester-path opening"
                        "withRootOpenedFrameSessionPathKernel ::"
                        "withAttachedRootedFrameSessionKernel ::"
                        rootedSource
                attachSource <-
                    requiredSourceSection
                        "the OpenFrame attachment"
                        "withAttachedRootedFrameSessionKernel ::"
                        "withRootedFrameOpeningKernel ::"
                        rootedSource
                eliminatorSource <-
                    requiredSourceSection
                        "the fixed-unit session eliminator"
                        "withRootedFrameSessionKernel ::"
                        "rootedFrameSessionDomain ::"
                        rootedSource
                publicExports <- readPublicModuleExports packageRoot
                let rooted = normalizeHaskellSource rootedSource
                    openerSource = openingEntrySource <> openingPathSource
                    opener = normalizeHaskellSource openerSource
                    recoveredOpener = normalizeHaskellSource recoveredOpenerSource
                    attach = normalizeHaskellSource attachSource
                    eliminator = normalizeHaskellSource eliminatorSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                filter (/= ",") rootedExports
                    @?= [ "RootedFrameSession"
                        , "RootedOperationJournal"
                        , "newRootedOperationJournalKernel"
                        , "newForwardRootedOperationJournalKernel"
                        , "withRootedOperationJournalKernel"
                        , "prepareRootedOperationJournalKernel"
                        , "prepareRootedEffectJournalKernel"
                        , "prepareRootedEffectJournalForPrerequisitesKernel"
                        , "advanceRootedEffectJournalKernel"
                        , "validateRootedJournalCoordinatesKernel"
                        , "packageRootedJournalGateKernel"
                        , "prepareRootedOperationJournalWithObservationsKernel"
                        , "prepareRootedOperationJournalForPrerequisitesKernel"
                        , "settleRootedOperationJournalKernel"
                        , "settleRootedOperationJournalObservingKernel"
                        , "settleRootedOperationJournalRetainingKernel"
                        , "settleRootedReverseOperationJournalKernel"
                        , "settleRootedReverseResourceJournalKernel"
                        , "releaseHostedResourceRecordsKernel"
                        , "readRootedResourcePredecessorInEntryKernel"
                        , "RootedResourceObservation"
                        , "retainRootedResourceObservationsKernel"
                        , "selectRootedResourceObservationsKernel"
                        , "selectRootedProbeObservationsKernel"
                        , "selectPlannedRootPrerequisitesKernel"
                        , "observeRootedResourceInEntryKernel"
                        , "observeRootedProviderGenerationInEntryKernel"
                        , "observeRootedShareGenerationInEntryKernel"
                        , "validateRootedResourceObservationInEntryKernel"
                        , "validateRootedProbePrerequisiteInEntryKernel"
                        , "rootedProbeRecordReleasedKernel"
                        , "rootedEmptyFrameProofKernel"
                        , "RootedClusterObjectObservation"
                        , "rootedClusterObjectNativeKernel"
                        , "observeRootedClusterObjectKernel"
                        , "recheckRootedClusterObjectKernel"
                        , "withRootedPreparedResourcePredecessorKernel"
                        , "checkRootedSettlementRowKernel"
                        , "rootedSettlementHeaderKernel"
                        , "rootedSettlementSessionTokenKernel"
                        , "readAbandonedRootedReleaseCheckpointKernel"
                        , "readMigrationChildReleaseCheckpointKernel"
                        , "preflightLegacyRootedReleaseCheckpointKernel"
                        , "preflightLegacyRootedRetryCatalogKernel"
                        , "RecoveredResourceExecutor"
                        , "("
                        , ".."
                        , ")"
                        , "RecoveredForestDriveKernel"
                        , "("
                        , "RecoveredForestDriveKernel"
                        , ")"
                        , "RecoveredRunContext"
                        , "("
                        , ".."
                        , ")"
                        , "RecoveredResourceRequest"
                        , "recoveredFrameTargetName"
                        , "recoveredRequestAdapter"
                        , "recoveredRequestRecordKey"
                        , "recoveredRequestRevision"
                        , "recoveredRequestSuccessor"
                        , "recoveredRequestTarget"
                        , "verifyRecoveredForestReleaseKernel"
                        , "recoveredOwnedReleaseTransitionKernel"
                        , "selectRootedSettlementAddressKernel"
                        , "publishRootedSettlementExactKernel"
                        , "closeRootedOperationJournalKernel"
                        , "withRootOpenedFrameSessionKernel"
                        , "withRootOpenedDirectFrameSessionKernel"
                        , "RecoveredFrameJournalSelection"
                        , "withRecoveredFrameJournalSelectionKernel"
                        , "withRecoveredDirectFrameSessionKernel"
                        , "withRecoveredProductionDirectFrameSessionKernel"
                        , "withAttachedRootedFrameSessionKernel"
                        , "withRootedFrameOpeningKernel"
                        , "withRootedFrameSessionKernel"
                        , "withAdvancedRootedFrameSessionKernel"
                        , "withFailedRootedFrameSessionKernel"
                        , "cancelUnattachedRootedFrameSessionKernel"
                        ]
                -- ResourceRecord also publishes the admitted abandoned-release transition.
                sites "persistResourceSettlementKernel"
                    @?= [ ("HostBootstrap.Lifecycle.ResourceRecord", 5)
                        , ("HostBootstrap.Lifecycle.Rooted", 4)
                        ]
                assertBool
                    "the resource writer remains Cabal-private"
                    ("HostBootstrap.Lifecycle.ResourceRecord" `notElem` exposed)
                assertBool
                    "the rooted frame session owner stays Cabal-private"
                    ( "HostBootstrap.Lifecycle.Rooted" `notElem` exposed
                        && length (filter (== "HostBootstrap.Lifecycle.Rooted") privateModules) == 1
                    )
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "RootedFrameSession"
                    , "RootedOperationJournal"
                    , "newRootedOperationJournalKernel"
                    , "newForwardRootedOperationJournalKernel"
                    , "withRootedOperationJournalKernel"
                    , "prepareRootedOperationJournalKernel"
                    , "prepareRootedEffectJournalKernel"
                    , "prepareRootedEffectJournalForPrerequisitesKernel"
                    , "validateRootedJournalCoordinatesKernel"
                    , "packageRootedJournalGateKernel"
                    , "prepareRootedOperationJournalWithObservationsKernel"
                    , "prepareRootedOperationJournalForPrerequisitesKernel"
                    , "settleRootedOperationJournalKernel"
                    , "settleRootedOperationJournalObservingKernel"
                    , "settleRootedOperationJournalRetainingKernel"
                    , "settleRootedReverseOperationJournalKernel"
                    , "settleRootedReverseResourceJournalKernel"
                    , "releaseHostedResourceRecordsKernel"
                    , "readRootedResourcePredecessorInEntryKernel"
                    , "RootedResourceObservation"
                    , "retainRootedResourceObservationsKernel"
                    , "selectRootedResourceObservationsKernel"
                    , "selectRootedProbeObservationsKernel"
                    , "selectPlannedRootPrerequisitesKernel"
                    , "observeRootedResourceInEntryKernel"
                    , "observeRootedProviderGenerationInEntryKernel"
                    , "observeRootedShareGenerationInEntryKernel"
                    , "validateRootedResourceObservationInEntryKernel"
                    , "validateRootedProbePrerequisiteInEntryKernel"
                    , "rootedProbeRecordReleasedKernel"
                    , "rootedEmptyFrameProofKernel"
                    , "RootedClusterObjectObservation"
                    , "rootedClusterObjectNativeKernel"
                    , "observeRootedClusterObjectKernel"
                    , "recheckRootedClusterObjectKernel"
                    , "withRootedPreparedResourcePredecessorKernel"
                    , "checkRootedSettlementRowKernel"
                    , "rootedSettlementHeaderKernel"
                    , "rootedSettlementSessionTokenKernel"
                    , "readAbandonedRootedReleaseCheckpointKernel"
                    , "selectRootedSettlementAddressKernel"
                    , "publishRootedSettlementExactKernel"
                    , "closeRootedOperationJournalKernel"
                    , "OpenedRootedFrameSession"
                    , "AttachedRootedFrameSession"
                    , "withRootOpenedFrameSessionKernel"
                    , "withAttachedRootedFrameSessionKernel"
                    , "withRootedFrameOpeningKernel"
                    , "withRootedFrameSessionKernel"
                    , "cancelUnattachedRootedFrameSessionKernel"
                    ]
                assertContains
                    "the session type carries seven nominal roles"
                    "type role RootedFrameSession nominal nominal nominal nominal nominal nominal nominal"
                    rooted
                assertContains
                    "the retained journal carries the same seven nominal authorities"
                    "type role RootedOperationJournal nominal nominal nominal nominal nominal nominal nominal"
                    rooted
                -- Legacy settlement and failure are private classifications of retained bytes.
                SourceGuard.countHaskellIdentifier "data" rootedSource @?= 8
                SourceGuard.countHaskellIdentifier "newtype" rootedSource @?= 0
                SourceGuard.countHaskellIdentifier "type" rootedSource @?= 3
                assertContains
                    "an attachment retains opening fields, not another session"
                    "AttachedRootedFrameSession :: OpenedFrameFields verb -> ByteString -> Text -> RecordVersion -> ByteString -> RootedFrameSession"
                    rooted
                sha256Text rootedBytes
                    @?= "6ccd759b55291265ecd298d38b5739ac0057372192804925007c85b87aec5b40"
                let rootedImports =
                        [ if name == "qualified" then qualifiedName else name
                        | line <- lines rootedSource
                        , let tokens = words line
                        , "import" : name : rest <- [tokens]
                        , let qualifiedName = case rest of [] -> ""; value : _ -> value
                        ]
                rootedImports
                    @?= [ "Control.Concurrent.MVar"
                        , "Control.Exception"
                        , "Control.Monad"
                        , "Data.ByteString"
                        , "Data.ByteString"
                        , "Data.ByteString.Builder"
                        , "Data.ByteString.Lazy"
                        , "Data.List"
                        , "Data.Maybe"
                        , "Data.Text"
                        , "Data.Text"
                        , "Data.Text.Encoding"
                        , "Data.Word"
                        , "HostBootstrap.Authority"
                        , "HostBootstrap.Authority.Kernel"
                        , "HostBootstrap.Handoff"
                        , "HostBootstrap.Handoff.Rooted"
                        , "HostBootstrap.Handoff.Runtime"
                        , "HostBootstrap.Lifecycle.Plan"
                        , "HostBootstrap.Lifecycle.Prepared.Internal"
                        , "HostBootstrap.Lifecycle.Recovery"
                        , "HostBootstrap.Lifecycle.ResourceRecord"
                        , "HostBootstrap.Lifecycle.RootedPlan"
                        , "HostBootstrap.Lifecycle.Session"
                        , "HostBootstrap.ProjectPlan"
                        , "HostBootstrap.ProjectPlan.Frame"
                        , "HostBootstrap.ProjectScope"
                        , "HostBootstrap.Protected"
                        , "HostBootstrap.Step"
                        ]
                mapM_
                    ( \name ->
                        assertContains
                            (name <> " derives lineage internally")
                            (name <> " :: RecursiveHandoffRuntime scope brokerGeneration verb -> RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> ProtectedStore -> ProjectVerb verb -> Text -> ( forall frame sessionId.")
                            rooted
                    )
                    ["withRootOpenedFrameSessionKernel", "withRootOpenedDirectFrameSessionKernel"]
                assertContains
                    "the versioned session token includes opening mode"
                    "framedWord 2 , framedText (if direct then \"direct\" else \"canonical\")"
                    rooted
                assertContains
                    "the opener uses the same canonical token as abandonment recovery"
                    "sessionTokenFor = rootedFrameSessionToken direct rootPlanDigest catalogIdentity requestedFrame verbName"
                    opener
                assertContains
                    "the root lineage is derived from the catalog"
                    "rootPlanDigest = withRootedPlanCatalogRootKernel catalog (\\_ _ plan _ _ -> stablePlanSnapshotDigest (renderSnapshot plan))"
                    opener
                assertContains
                    "both the frame and session indices are minted by the opening"
                    "( forall frame sessionId. RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb -> IO (Either Text ()) ) -> IO (Either Text ())"
                    opener
                assertFragmentsInOrder
                    "admission gates the whole opening, so nothing durable runs before it returns"
                    [ "case admit atRoot generation runtimeVerb frame of"
                    , "Left failure -> pure (Left failure)"
                    , "Right (path, key, opened) -> do"
                    , "entered <- withProtectedEntry store"
                    , "openOrRestartDirect session generation path key opened"
                    , "present /= opened"
                    ]
                    opener
                assertFragmentsInOrder
                    "legacy attempt preflight gates direct restart inside the protected entry"
                    [ "openOrRestartDirect session generation path key opened = do"
                    , "checked <- preflightLegacyAttempt session generation path key opened"
                    , "case checked of"
                    , "Left failure -> pure (Left failure)"
                    , "Right () -> openChecked session path key opened"
                    , "observed <- openRootedFrameSessionRecordKernel session key opened"
                    ]
                    opener
                assertFragmentsInOrder
                    "only an exact abandoned direct attachment is atomically replaced by this opening"
                    [ "observed <- openRootedFrameSessionRecordKernel session key opened"
                    , "present == opened -> pure (Right exact)"
                    , "direct"
                    , "validateAttachedRootedFrameSessionRow rootPlanDigest catalogIdentity path opened present"
                    , "protectedRecordVersion record == version"
                    , "protectedRecordBytes record == present"
                    , "compareAndDeleteProtectedRecord session key (ExpectVersion version)"
                    , "restarted <- openRootedFrameSessionRecordKernel session key opened"
                    , "restartedBytes == opened -> Right exact"
                    ]
                    opener
                assertFragmentsInOrder
                    "the root arm is admitted and the path and key derived inside that admission"
                    [ "require \"a keyless nested arm cannot open a root frame session\" atRoot"
                    , "require \"the runtime is not path-agnostic\" (isNothing frame)"
                    , "path <- canonicalRequesterPath"
                    , "key <- sessionFailure ((if direct then rootedDirectFrameSessionKeyKernel else rootedFrameSessionKeyKernel) rootPlanDigest catalogIdentity requestedFrame)"
                    ]
                    opener
                assertFragmentsInOrder
                    "the canonical path is the catalog's own descent chain and refuses a missing or forked edge"
                    [ "withRootedPlanCatalogEntriesKernel"
                    , "rootFrame = withRootedPlanCatalogRootKernel catalog"
                    , "frame == rootFrame = Right path"
                    , "the admitted descent chain does not reach the root frame"
                    , "[parent] -> climb (remaining - 1) parent (frame : path)"
                    , "no admitted descent edge names the requested frame"
                    , "more than one admitted descent edge names the requested frame"
                    ]
                    opener
                assertContains
                    "the opened row carries the root-selected coordinates and no predecessor"
                    "framedText \"opened\" , framedText lineage , framedText catalog , framedText frame , framedText verb , framedText token , framedText stage , framedWord initialOrdinal"
                    rooted
                assertBool
                    "the initial ordinal is nonzero and the stage is fixed"
                    ( "initialOrdinal = 1" `isInfixOf` rooted
                        && "initialStage = \"open\"" `isInfixOf` rooted
                    )
                assertContains
                    "only an Up opening of a frame the root's own catalog proves empty is issued settled"
                    "| verbName == \"up\" && either (const False) (const True) (rootedEmptyFrameProofKernel catalog requestedFrame) = \"settled\" | otherwise = initialStage"
                    rooted
                assertFragmentsInOrder
                    "an already attached session refuses, and admission gates the durable advance"
                    [ "AttachedRootedFrameSession{} -> pure (Left (rootedFailure \"the rooted frame session is already attached\"))"
                    , "case admit atRoot frame path rootPlanDigest catalogIdentity openedBytes of"
                    , "Left failure -> pure (Left failure)"
                    , "entered <- withProtectedEntry store"
                    , "attachRootedFrameSessionRecordKernel session key version openedBytes attached"
                    ]
                    attach
                assertFragmentsInOrder
                    "attachment resolves arm, envelope, request form, and predecessor inside that admission"
                    [ "require \"a keyless nested arm cannot attach a root frame session\" atRoot"
                    , "require \"the sealed external envelope is not the session's own path\" (envelope == path)"
                    , "rootedLifecycleRequestFromWireKernel request"
                    , "withRootedLifecycleRequestKernel"
                    , "predecessor = childConfigDigest signedOpened"
                    ]
                    attach
                assertContains
                    "only an OpenFrame attaches; every post-open form refuses"
                    "postOpen = Left (rootedFailure \"only an OpenFrame request attaches a rooted frame session\")"
                    attach
                assertContains
                    "the replay identity frames root lineage, catalog, envelope path, and nonce together"
                    "framedText \"attached\" , frameWire openedBytes , framedText rootPlanDigest , framedText catalogIdentity , framedWord (fromIntegral (length path))"
                    rooted
                assertContains
                    "an opened session discloses no predecessor and an attached one discloses exactly its first"
                    "use False (projectVerbName verb) lineage catalogIdentity frame path token stage ordinal Nothing"
                    eliminator
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier rootedSource @?= 0)
                    [ "rootedRefusedResponseUnsignedKernel"
                    , "rootedPreparedResponseUnsignedKernel"
                    , "rootedFrameCompleteResponseUnsignedKernel"
                    , "rootedReceiptRecordedResponseUnsignedKernel"
                    , "signRootedLifecycleResponseKernel"
                    , "recoverySigningKernel"
                    , "ProjectSigningKey"
                    , "RootBroker"
                    , "compareAndSwapProtectedRecord"
                    , "listProtectedRecords"
                    , "createProcess"
                    , "unsafeCoerce"
                    ]
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("the rooted frame session imports no command or transport owner " <> moduleName)
                            (not (SourceGuard.importsModule moduleName rootedSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Command.LifecycleEntry"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "System.Process"
                    ]
                assertBool
                    "the durable session owner still names no catalog type"
                    ( not (SourceGuard.importsModule "HostBootstrap.Lifecycle.RootedPlan" sessionSource)
                        && not (SourceGuard.importsModule "HostBootstrap.Lifecycle.Rooted" sessionSource)
                        && SourceGuard.countHaskellIdentifier "RootedPlanCatalog" sessionSource == 0
                    )
                assertBool
                    "the catalog owner still names no store, session, or compare-and-swap operation"
                    ( SourceGuard.countHaskellIdentifier "ProtectedStore" catalogSource == 0
                        && SourceGuard.countHaskellIdentifier "ProtectedSession" catalogSource == 0
                        && SourceGuard.countHaskellIdentifier "compareAndSwapProtectedRecord" catalogSource == 0
                    )
                sites "withRootOpenedFrameSessionKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.Lifecycle.Rooted", 4)
                        ]
                sites "withRootOpenedDirectFrameSessionKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 3)
                        , ("HostBootstrap.Lifecycle.Rooted", 3)
                        ]
                sites "withAttachedRootedFrameSessionKernel"
                    @?= [("HostBootstrap.Lifecycle.Rooted", 5)]
                sites "cancelUnattachedRootedFrameSessionKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.Lifecycle.Rooted", 3)
                        ]
                sites "rootedFrameSessionKeyKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Rooted", 3)
                        , ("HostBootstrap.Lifecycle.Session", 3)
                        ]
                importers "HostBootstrap.Lifecycle.Rooted"
                    @?= [ "HostBootstrap.Authority.FailedUp.Internal"
                        , "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Relay"
                        , "HostBootstrap.Handoff.TerminalReport"
                        , "HostBootstrap.Harness.Ownership"
                        , "HostBootstrap.Lifecycle.Mode"
                        , "HostBootstrap.Lifecycle.Rooted.Node"
                        , "HostBootstrap.Lifecycle.Rooted.Receipt"
                        , "HostBootstrap.Substrate.Provider.Backend"
                        ]
                assertBool
                    "the ordinary opening and attachment stay inside their sprint budget"
                    ( significantHaskellLineCount openerSource
                        + significantHaskellLineCount attachSource
                        < 400
                    )
                assertFragmentsInOrder
                    "recovered opening verifies the retained route before selecting its journal attempt"
                    [ "verified <- validateAllocatedBrokerEpochKernel session epoch"
                    , "retained <- readProtectedRecord session catalogKey"
                    , "case recordedFrame frame parentFrame retained of"
                    , "then selectMigrationFrameAttempt session lineage catalog physicalPlan frame expectedVerb"
                    , "observed <- openRootedFrameSessionRecordKernel session key opening"
                    , "RecoveredFrameJournalSelection physicalPlan storeIdentity catalog frame token"
                    ]
                    recoveredOpener
                assertFragmentsInOrder
                    "migration retry verifies the prior attachment and closed journal before advancing"
                    [ "retained <- readMigrationFrameAttemptKernel protected lineage catalog frame verb"
                    , "attachedRootedFrameSessionNonce lineage catalog [frame] bytes (protectedRecordBytes receipt)"
                    , "closed <- verifyAllSessionsClosed protected physical"
                    , "Right _ -> publish attempt (value + 1)"
                    , "advanceMigrationFrameAttemptKernel protected attempt"
                    ]
                    recoveredOpener
                assertBool
                    "the recovered opening and attempt selection stay inside their own budget"
                    (significantHaskellLineCount recoveredOpenerSource < 200)
        , testCase "failed-Up unwind authority is hidden, nominal, exact, and narrower than Destroy" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                authoritySource <-
                    readModuleSource packageRoot "HostBootstrap.Authority.FailedUp.Internal"
                rootedSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted"
                entrySource <-
                    readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                authorityExports <-
                    requiredModuleExports
                        "HostBootstrap.Authority.FailedUp.Internal"
                        authoritySource
                failedSessionSource <-
                    requiredSourceSection
                        "failed rooted session check"
                        "withFailedRootedFrameSessionKernel ::"
                        "withAdvancedRootedFrameSessionKernel ::"
                        rootedSource
                failedEntrySource <-
                    requiredSourceSection
                        "failed-Up entry"
                        "withPreparedFailedUpReverseDescentKernel ::"
                        "runRootProjectUpLifecycleEntry ::"
                        entrySource
                forwardLinkFailure <-
                    requiredSourceSection
                        "forward broker link refusal"
                        "linked <- rootForwardBrokerLink broker scope"
                        "Right link -> do"
                        entrySource
                failedCoordinator <-
                    requiredSourceSection
                        "failed-Up coordinator"
                        "runRootForwardCoordinator ::"
                        "serveForwardFrame ::"
                        entrySource
                let authority = normalizeHaskellSource authoritySource
                    rooted = normalizeHaskellSource rootedSource
                    entry = normalizeHaskellSource entrySource
                filter (/= ",") authorityExports
                    @?= [ "FailedUpUnwindAuthority"
                        , "withFailedUpUnwindAuthorityKernel"
                        , "withRootFailedUpUnwindAuthorityKernel"
                        , "failedUpUnwindCatalogIdentity"
                        , "withFailedUpCleanupOperationsKernel"
                        ]
                assertContains
                    "the authority is the sprint's one four-index nominal type"
                    "data FailedUpUnwindAuthority scope rootPlanId brokerGeneration catalogId = FailedUpUnwindAuthority"
                    authority
                assertContains
                    "all four authority indices are nominal"
                    "type role FailedUpUnwindAuthority nominal nominal nominal nominal"
                    authority
                assertContains
                    "only exact Up root authority enters the producer"
                    "RootInvocationAuthority scope brokerGeneration VerbUp -> RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> RootedFrameSession scope rootPlanId brokerGeneration sessionCatalogId frame sessionId VerbUp"
                    authority
                mapM_
                    (\fragment -> assertContains "failed-Up authority retains every coordinate check" fragment authority)
                    [ "nub reached == reached"
                    , "all (`elem` reached) unresolved"
                    , "sessionCatalog == catalogIdentity"
                    , "rootAuthorityProjectName catalogRoot == project"
                    , "brokerEpochWord (rootAuthorityEpoch catalogRoot) == epoch"
                    , "lineage == stablePlanSnapshotDigest (renderSnapshot plan)"
                    , "frame == currentFrameId current"
                    ]
                assertAbsent "failed-Up authority cannot name Destroy authority" "VerbDestroy" authoritySource
                assertAbsent "failed-Up authority cannot mutate Production mode" "HostBootstrap.Lifecycle.Mode" authoritySource
                assertAbsent "failed-Up authority cannot open the store" "HostBootstrap.Protected" authoritySource
                assertContains
                    "only an attached closed Up session can contribute a failure witness"
                    "projectVerbName verb /= \"up\" -> refused \"the failed session is not an Up session\" | stage `notElem` [\"refused\", \"frame-complete\", \"receipt-recorded\"] -> refused \"the failed session has not reached a terminal failure stage\""
                    rooted
                assertContains
                    "the authority also consumes the exact canonical failed report and admitted binding"
                    "eliminateLifecycleReport report wrong wrong failedReport wrong wrong wrong"
                    authority
                assertContains
                    "the sealed Entry wrapper admits only its root Up constructor"
                    "case entry of RootUpLifecycleEntry root _ _ _ _ _ _ catalog -> withFailedUpUnwindAuthorityKernel root catalog failed report binding reached unresolved use"
                    entry
                assertBool
                    "both failed-Up entry wrappers join the retained catalog"
                    (SourceGuard.countHaskellIdentifier "failedUpUnwindCatalogIdentity" entrySource == 3)
                assertContains
                    "failed-Up descent re-reads the exact Execute reservation"
                    "reauthorizeFailedUp root plan lifecycleContext authority"
                    entry
                assertContains
                    "a failed forward link cancels every unused rooted session"
                    "Left failure -> do cancelled <- cancelUnusedFrameSessions services"
                    (normalizeHaskellSource forwardLinkFailure)
                mapM_
                    (\fragment -> assertContains "failed-Up retains its original failure and reached state" fragment (normalizeHaskellSource failedCoordinator))
                    [ "Left signingFailure -> pure (Left (detail ++ \"; cleanup: \" ++ signingFailure, reached, unresolved))"
                    , "Left brokerFailure -> Left (detail ++ \"; cleanup: \" ++ handoffErrorMessage brokerFailure, reached, unresolved)"
                    , "Right (Left unwindFailure) -> Left (detail ++ \"; cleanup: \" ++ Text.unpack unwindFailure, reached, unresolved)"
                    , "Left cancellationFailure -> pure (Left (Text.pack detail <> \"; cleanup: \" <> cancellationFailure))"
                    , "Left unwindFailure -> Left (Text.pack detail <> \"; cleanup: \" <> unwindFailure)"
                    , "otherwise -> Left (Text.unpack failure, reached, unresolved)"
                    ]
                assertContains
                    "the retained reservation must still have its exact bytes and version"
                    "protectedRecordBytes record == identity , recordVersionWord (protectedRecordVersion record) == 1 -> Right authority"
                    entry
                mainLibrary <- maybe (assertFailure "the main library stanza is absent") pure (mainLibraryStanza cabalSource)
                privateLibrary <- maybe (assertFailure "the failed-Up private component is absent") pure (SourceGuard.namedStanza "library failed-up-internal" cabalSource)
                assertBool
                    "the failed-Up authority module is private to its component"
                    ( fieldModules "exposed-modules" privateLibrary == ["HostBootstrap.Authority.FailedUp.Internal"]
                        && "HostBootstrap.Authority.FailedUp.Internal" `notElem` fieldModules "other-modules" mainLibrary
                        && "HostBootstrap.Authority.FailedUp.Internal" `notElem` fieldModules "exposed-modules" mainLibrary
                        && "HostBootstrap.Authority.FailedUp.Internal" `notElem` fieldModules "reexported-modules" mainLibrary
                    )
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "FailedUpUnwindAuthority" publicExports @?= []
                assertBool
                    "the three sprint-owned additions stay within their coherent budget"
                    ( significantHaskellLineCount authoritySource
                        + significantHaskellLineCount failedSessionSource
                        + significantHaskellLineCount failedEntrySource
                        < 400
                    )
        , testCase "the rooted opening signs the root's own coordinates and records before it releases" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                rootedSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted"
                codecSource <- readModuleSource packageRoot "HostBootstrap.Handoff.Rooted"
                runtimeSource <-
                    readModuleSource packageRoot "HostBootstrap.Handoff.Runtime"
                relaySource <-
                    readModuleSource packageRoot "HostBootstrap.Handoff.Relay"
                sources <- readProductionSources packageRoot
                runtimeExports <-
                    requiredModuleExports "HostBootstrap.Handoff.Runtime" runtimeSource
                openingSource <-
                    requiredSourceSection
                        "the rooted frame opening"
                        "withRootedFrameOpeningKernel ::"
                        "withRootedFrameSessionKernel ::"
                        rootedSource
                rootArmSource <-
                    requiredSourceSection
                        "the root-arm runtime fold"
                        "withRootArmRecursiveHandoffRuntimeKernel ::"
                        "requireIdentity ::"
                        runtimeSource
                callSiteSource <-
                    requiredSourceSection
                        "the rooted opening call site"
                        "withRootedOpenedResponseKernel ::"
                        "openingFailure ::"
                        relaySource
                endpointSource <-
                    requiredSourceSection
                        "the live root endpoint"
                        "rootBrokerLink ::"
                        "relayedBrokerLinkKernel ::"
                        relaySource
                serviceSource <-
                    requiredSourceSection
                        "the rooted lifecycle endpoint shape"
                        "type RootedLifecycleService ="
                        "data BrokerLink scope brokerGeneration = BrokerLink"
                        relaySource
                publicExports <- readPublicModuleExports packageRoot
                let opening = normalizeHaskellSource openingSource
                    rootArm = normalizeHaskellSource rootArmSource
                    callSite = normalizeHaskellSource callSiteSource
                    endpoint = normalizeHaskellSource endpointSource
                    service = normalizeHaskellSource serviceSource
                    sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                filter (/= ",") runtimeExports
                    @?= [ "RecursiveHandoffRuntime"
                        , "rootRecursiveHandoffRuntimeKernel"
                        , "nestedRecursiveHandoffRuntimeKernel"
                        , "withRecursiveHandoffRuntimeKernel"
                        , "withRootArmRecursiveHandoffRuntimeKernel"
                        , "withNestedArmRecursiveHandoffRuntimeKernel"
                        ]
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "withRootArmRecursiveHandoffRuntimeKernel"
                    , "withRootedFrameOpeningKernel"
                    , "withRootedOpenedResponseKernel"
                    , "RootedLifecycleService"
                    ]
                assertContains
                    "the root-arm fold discloses no authenticated frame, because a root has none"
                    "RootRecursiveHandoffRuntime verb project tag store generation keyDigest -> use project tag store generation (projectVerbName verb) keyDigest"
                    rootArm
                assertContains
                    "a keyless nested arm cannot be read as a root runtime at all"
                    "NestedRecursiveHandoffRuntime{} -> pure (Left (failure \"a keyless nested arm has no root recursive handoff runtime\"))"
                    rootArm
                assertFragmentsInOrder
                    "the opening binds the root arm, then the session, then admits before signing"
                    [ "withRootedFrameOpeningKernel runtime session store envelope request sign use = withRootArmRecursiveHandoffRuntimeKernel runtime"
                    , "withRootedFrameSessionKernel session"
                    , "case admit attached generation catalogIdentity path token stage ordinal of"
                    , "Left failure -> pure (Left failure)"
                    , "Right unsigned -> do"
                    , "signed <- sign unsigned"
                    ]
                    opening
                assertFragmentsInOrder
                    "the complete signed response is recorded and read back before the caller may release it"
                    [ "Right signedOpened ->"
                    , "case validateSignedOpening unsigned signedOpened of"
                    , "withAttachedRootedFrameSessionKernel runtime session store envelope request signedOpened"
                    , "(\\opened -> use opened signedOpened)"
                    ]
                    opening
                assertFragmentsInOrder
                    "the envelope grammar is enforced before the envelope is compared to the session's own path"
                    [ "requireEnvelopeGrammar"
                    , "require \"the sealed external envelope is not the session's own path\" (envelope == path)"
                    , "rootedLifecycleRequestFromWireKernel request"
                    ]
                    opening
                assertContains
                    "the sealed ancestry uses the post-open one-to-256 component depth"
                    "require \"the sealed external envelope exceeds the requester path depth\" (length envelope <= maxRootedRequesterComponents)"
                    opening
                assertContains
                    "and the same 4,096-byte encoded component bound"
                    "require \"the sealed external envelope contains an oversized component\" ( all ( (<= maxRootedRequesterComponentBytes) . ByteString.length . TextEncoding.encodeUtf8 ) envelope )"
                    opening
                let limitToken name source = do
                        tokens <- SourceGuard.haskellDefinitionTokens name source
                        case tokens of
                            [actual, "=", value] | actual == name -> Right value
                            _ -> Left ("expected one complete limit token for " <> name)
                    matching rootName codecName rootText codecText = do
                        rootLimit <- limitToken rootName rootText
                        codecLimit <- limitToken codecName codecText
                        pure (rootLimit == codecLimit)
                    pathLimits = matching "maxRootedRequesterComponents" "rootedLifecyclePathLimit"
                    textLimits = matching "maxRootedRequesterComponentBytes" "rootedLifecycleTextLimit"
                pathLimits rootedSource codecSource @?= Right True
                textLimits rootedSource codecSource @?= Right True
                pathLimits "maxRootedRequesterComponents = 2560" "rootedLifecyclePathLimit = 256" @?= Right False
                pathLimits "maxRootedRequesterComponents = 256" "rootedLifecyclePathLimit = 2560" @?= Right False
                textLimits "maxRootedRequesterComponentBytes = 40960" "rootedLifecycleTextLimit = 4096" @?= Right False
                textLimits "maxRootedRequesterComponentBytes = 4096" "rootedLifecycleTextLimit = 40960" @?= Right False
                assertContains
                    "an already attached session cannot answer a second opening"
                    "require \"an attached rooted frame session cannot answer a second opening\" (not attached)"
                    opening
                assertContains
                    "every post-open request form leaves through one fixed refusal"
                    "postOpenOpening = Left (rootedFailure \"only an OpenFrame request opens a rooted frame exchange\")"
                    opening
                assertContains
                    "the response names the request by digest and takes every other field from the session"
                    "rootedOpenedResponseUnsignedKernel checkedDigest path checkedSession checkedStage checkedOrdinal"
                    opening
                assertFragmentsInOrder
                    "the call site binds the root arm and its installed key before the session is read"
                    [ "withRootedOpenedResponseKernel runtime broker session store envelope request use = withRootArmRecursiveHandoffRuntimeKernel runtime"
                    , "if keyDigest /= brokerRouteVerificationKeyDigest (rootBrokerRoute broker)"
                    , "then pure (Left (openingFailure \"the installed runtime key is not the live root broker's\"))"
                    , "else withRootedFrameOpeningKernel runtime session store envelope request sign use"
                    ]
                    callSite
                assertContains
                    "only the fixed signer under the hidden admission produces the response"
                    "sign unsigned = do signed <- signRootedLifecycleResponseKernel recoverySigningKernel broker request unsigned"
                    callSite
                assertContains
                    "the root arm now runs its live endpoint instead of refusing every request"
                    "linkRootedLifecycleRaw = \\path exactRequest -> case rootedRequestPath exactRequest >>= requireRootedRequesterPath True path of Left failure -> pure (Left failure) Right () -> serveRooted path exactRequest"
                    endpoint
                assertContains
                    "the endpoint shape is the link field's own, so a hop reads no more than before"
                    "RequesterPath -> ByteString -> IO (Either RelayError (Either (ByteString, ByteString) ByteString))"
                    service
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier rootedSource @?= 0)
                    [ "HandoffChannel"
                    , "BrokerLink"
                    , "transmit"
                    , "channelSend"
                    ]
                sites "withRootArmRecursiveHandoffRuntimeKernel"
                    @?= [ ("HostBootstrap.Handoff.Relay", 2)
                        , ("HostBootstrap.Handoff.Runtime", 4)
                        , ("HostBootstrap.Lifecycle.Rooted", 2)
                        ]
                sites "withRootedFrameOpeningKernel"
                    @?= [ ("HostBootstrap.Handoff.Relay", 2)
                        , ("HostBootstrap.Lifecycle.Rooted", 4)
                        ]
                sites "withRootedOpenedResponseKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 4)
                        , ("HostBootstrap.Handoff.Relay", 3)
                        ]
                sites "RootedLifecycleService"
                    @?= [("HostBootstrap.Handoff.Relay", 6)]
                assertBool
                    "the rooted-opening runtime stays inside its sprint line budget"
                    ( significantHaskellLineCount runtimeSource
                        + significantHaskellLineCount openingSource
                        + significantHaskellLineCount callSiteSource
                        < 400
                    )
        , testCase "the storeless frame executor holds coordinates, never authority" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                executorSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.FrameExecutor"
                gateSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Prepared.Internal"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                executorExports <-
                    requiredModuleExports "HostBootstrap.Lifecycle.FrameExecutor" executorSource
                openingSource <-
                    requiredSourceSection
                        "the frame executor opening"
                        "withOpenedFrameExecutorKernel ::"
                        "withFrameExecutorRequestKernel ::"
                        executorSource
                freshOpeningSource <-
                    requiredSourceSection
                        "the independently indexed frame executor opening"
                        "withOpenedFrameExecutorKernel ::"
                        "withOpenedFrameExecutorForPlanKernel ::"
                        executorSource
                planOpeningSource <-
                    requiredSourceSection
                        "the carrier-bound frame executor opening"
                        "withOpenedFrameExecutorForPlanKernel ::"
                        "admitOpenedFrame ::"
                        executorSource
                requestSource <-
                    requiredSourceSection
                        "the frame executor request builder"
                        "withFrameExecutorRequestKernel ::"
                        "withAdvancedFrameExecutorKernel ::"
                        executorSource
                advanceSource <-
                    requiredSourceSection
                        "the frame executor advance"
                        "withAdvancedFrameExecutorKernel ::"
                        "withExecutedFrameNodeKernel ::"
                        executorSource
                executionSource <-
                    requiredSourceSection
                        "the frame executor local execution"
                        "withExecutedFrameNodeKernel ::"
                        "verifiedResponse ::"
                        executorSource
                publicExports <- readPublicModuleExports packageRoot
                let executor = normalizeHaskellSource executorSource
                    opening = normalizeHaskellSource openingSource
                    request = normalizeHaskellSource requestSource
                    advance = normalizeHaskellSource advanceSource
                    execution = normalizeHaskellSource executionSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                filter (/= ",") executorExports
                    @?= [ "FrameExecutor"
                        , "FrameRequest"
                        , "("
                        , ".."
                        , ")"
                        , "withOpenedFrameExecutorKernel"
                        , "withOpenedReverseFrameExecutorKernel"
                        , "withOpenedFrameExecutorForPlanKernel"
                        , "withFrameExecutorRequestKernel"
                        , "withAdvancedFrameExecutorKernel"
                        , "withExecutedFrameNodeKernel"
                        , "withVerifiedFramePreparedGateKernel"
                        , "withVerifiedFramePreparedGatesKernel"
                        ]
                assertBool
                    "the frame executor stays Cabal-private"
                    ( "HostBootstrap.Lifecycle.FrameExecutor" `notElem` exposed
                        && length (filter (== "HostBootstrap.Lifecycle.FrameExecutor") privateModules) == 1
                    )
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "FrameExecutor"
                    , "withOpenedFrameExecutorKernel"
                    , "withOpenedReverseFrameExecutorKernel"
                    , "withOpenedFrameExecutorForPlanKernel"
                    , "withFrameExecutorRequestKernel"
                    , "withAdvancedFrameExecutorKernel"
                    , "withExecutedFrameNodeKernel"
                    , "withVerifiedFramePreparedGateKernel"
                    , "withVerifiedFramePreparedGatesKernel"
                    ]
                assertContains
                    "the executor carries seven nominal roles"
                    "type role FrameExecutor nominal nominal nominal nominal nominal nominal nominal"
                    executor
                SourceGuard.countHaskellIdentifier "data" executorSource @?= 3
                assertContains
                    "the opening fixes the execution direction independently of the verb"
                    "data FrameDirection = ForwardFrame | ReverseFrame"
                    executor
                SourceGuard.countHaskellIdentifier "newtype" executorSource @?= 0
                assertContains
                    "five of the seven indices are minted by the opening rather than chosen"
                    "( forall rootPlanId brokerGeneration catalogId frame sessionId. FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb -> IO (Either Text ()) ) -> IO (Either Text ())"
                    opening
                assertFragmentsInOrder
                    "the frame's own nodes are checked, then the Opened response is verified, then the coordinates are taken"
                    [ "require \"a supplied execution node belongs to another frame\" (all ((== frameName) . executionNodeFrame) nodes)"
                    , "require \"the frame plan carries one operation key twice\" (length keys == length (nub keys))"
                    , "verified <- verifiedResponse key request signedOpened"
                    , "(\\_ answerPath answerSession answerStage answerOrdinal _ -> Right (answerPath, answerSession, answerStage, answerOrdinal))"
                    ]
                    opening
                assertContains
                    "no other response family opens an executor"
                    "beforeOpened = Left (executorFailure \"only a verified Opened response opens a frame executor\")"
                    opening
                assertContains
                    "the fresh opening retains the signed Opened digest"
                    "(childConfigDigest signedOpened)"
                    (normalizeHaskellSource freshOpeningSource)
                assertContains
                    "the carrier-bound opening retains the signed Opened digest"
                    "(childConfigDigest signedOpened)"
                    (normalizeHaskellSource planOpeningSource)
                assertContains
                    "the carrier-bound opening introduces its own four remaining indices"
                    "forall brokerGeneration catalogId frame sessionId. FrameExecutor scope planId brokerGeneration catalogId frame sessionId verb"
                    (normalizeHaskellSource planOpeningSource)
                assertFragmentsInOrder
                    "every request echoes the executor's own retained coordinates"
                    [ "FrameExecutor _ _ direction _ _ _ _ _ path session stage ordinal predecessor = executor"
                    , "checkedSession <- mkLifecycleSession session"
                    , "checkedStage <- mkLifecycleStage stage"
                    , "checkedOrdinal <- mkLifecycleOrdinal ordinal"
                    , "checkedPredecessor <- mkPredecessorDigest predecessor"
                    , "rootedNextNodeRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor"
                    , "rootedNextNodeEffectRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor proposal"
                    , "rootedCloseFrameRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor"
                    , "rootedReceiptConfirmRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor"
                    , "rootedDescendResultRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor observation"
                    , "rootedSettleNodeRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor observation"
                    ]
                    request
                assertContains
                    "the request families encode their allowed bodies"
                    "data FrameRequest = FrameNextNode | FrameNextNodeEffect ByteString | FrameCloseFrame | FrameReceiptConfirm | FrameSettleNode ByteString | FrameDescendResult ByteString"
                    executor
                assertBool
                    "no executor path constructs an opening request"
                    (SourceGuard.countHaskellIdentifier "rootedOpenFrameRequestKernel" executorSource == 0)
                assertFragmentsInOrder
                    "advancing verifies first, then copies the root-selected successor"
                    [ "verified <- verifiedResponse key request signedResponse"
                    , "require \"the verified response echoes another requester path\" (responsePath == path)"
                    , "require \"the verified response echoes another session\" (responseSession == session)"
                    , "require \"the verified response does not select a successor ordinal\" (successorOrdinal > ordinal)"
                    , "(childConfigDigest signedResponse)"
                    ]
                    advance
                assertFragmentsInOrder
                    "a verified Prepared retains its catalog across executor advances"
                    [ "Just (node, package, projectedGates) -> do"
                    , "TextEncoding.encodeUtf8 target /= node -> selectProjection node target projectedGates"
                    , "frameOperationPackage direction package"
                    , "(fenced, _) <- framePreparedEffectPackage expected selected"
                    , "readFencedPreparedGatePackageKernel fenced"
                    , "require \"a gate package names another catalog\" (maybe True (== packageCatalog) catalog)"
                    , "pure (Just packageCatalog)"
                    ]
                    advance
                assertContains
                    "an Opened response cannot advance an already opened executor"
                    "afterOpened = Left (executorFailure \"an Opened response cannot advance an opened frame executor\")"
                    advance
                assertFragmentsInOrder
                    "execution admits, then runs, and only a nonempty observation escapes"
                    [ "case admitFrameNodeGate executor key request signedPrepared of"
                    , "Left failure -> pure (Left failure)"
                    , "Right (node, gate, projected, resourcePredecessor, _) -> do"
                    , "observed <- run node gate (map fst projected) carrier resourcePredecessor"
                    , "ByteString.null observation"
                    , "otherwise -> use observation"
                    ]
                    execution
                assertFragmentsInOrder
                    "the four packages are read out of a verified Prepared answer, never supplied beside it"
                    [ "verified <- verifiedResponse key request signedPrepared"
                    , "(\\_ p s _ nextOrdinal _ n d o g _ -> Right (p, s, nextOrdinal, n, d, o, g))"
                    , "require \"the Prepared response echoes another requester path\" (responsePath == path)"
                    , "require \"the Prepared response echoes another session\" (responseSession == session)"
                    , "require \"the Prepared response does not select a successor ordinal\" (successorOrdinal > ordinal)"
                    ]
                    execution
                assertFragmentsInOrder
                    "the current request coordinates and response successor are checked before execution"
                    [ "rootedLifecycleRequestFromWireKernel request"
                    , "require \"the request echoes another stage\" (requestStage == stage)"
                    , "require \"the request echoes another ordinal\" (requestOrdinal == ordinal)"
                    , "require \"the request echoes another predecessor\" (requestPredecessor == predecessor)"
                    , "require \"the Prepared response does not select a successor ordinal\" (successorOrdinal > ordinal)"
                    , "require \"a gate package names another catalog\" (maybe True (== operationCatalog) catalog)"
                    ]
                    execution
                assertContains
                    "no other response family authorizes a local effect"
                    "outsidePrepared = Left (executorFailure \"only a verified Prepared response authorizes a local effect\")"
                    execution
                assertFragmentsInOrder
                    "the authorized node, its dependencies, and its projections are all compared before any gate is minted"
                    [ "find ((== authorized) . TextEncoding.encodeUtf8 . executionNodeOperationKey) nodes"
                    , "require \"the authorized dependencies are not this node's own\" (dependencies == renderPreparedNodeKeysKernel (executionNodeDependencyKeys node))"
                    , "packages <- readPreparedGatePackagesKernel projectedGates"
                    , "require \"the projected gate list is not the canonical one it carries\" (renderPreparedGatePackagesKernel packages == projectedGates)"
                    , "require \"the projected gates are not this node's own projections\" (length packages == length (executionNodeProjectedKeys node))"
                    , "require \"the proposed operations are not this node's own\""
                    , "gate <- decodeGate operation operationPackage"
                    , "projected <- traverse decodeProjection (zip projectionKeys packages)"
                    ]
                    execution
                assertFragmentsInOrder
                    "a signed successor preserves every unrelated retained package"
                    [ "require \"the retained gates are not this node's own\" (map fst retainedPackages == nodeKeys)"
                    , "require \"the requested successor names another retained package\" (commitment == childConfigDigest prior)"
                    , "require \"the Prepared response changed an unrelated gate\""
                    , "gate <- decodeGate operation operationPackage"
                    ]
                    execution
                assertFragmentsInOrder
                    "each gate package must name this plan, frame, and session before it becomes a local gate"
                    [ "(fenced, effect) <- framePreparedEffectPackage expectedEffect package"
                    , "readFencedPreparedGatePackageKernel fenced"
                    , "require \"a gate package names another catalog\" (packageCatalog == expectedCatalog)"
                    , "require \"a gate package names another operation\" (packageOperation == operation)"
                    , "require \"a gate package names another plan\" (packagePlan == planDigest)"
                    , "require \"a gate package names another frame\" (packageFrame == frameName)"
                    , "require \"a gate package names another session\" (packageSession == session)"
                    , "let gate = mintRoutedPreparedGate (GatePlanDigest packagePlan) (GateOperationKey operation) (GateSession packageSession) (GateSupersessionGeneration generation) (GateFence fence) (GateAttempt attempt) (GateJournalVersion journalVersion)"
                    , "Just (phase, digest) -> bindPreparedGateEffect phase digest gate"
                    ]
                    execution
                assertContains
                    "one helper is the only route from signed bytes to a response"
                    "verifiedResponse key request signed = either (Left . executorFailure . Text.pack . handoffErrorMessage) Right (withVerifiedRootedLifecycleResponse key request signed id)"
                    executor
                assertContains
                    "the gate package decode is canonical rather than merely well shaped"
                    "\"is not a canonical gate package\""
                    (normalizeHaskellSource gateSource)
                assertContains
                    "the gate list count is checked rather than trusted"
                    "\"does not carry the number of gate packages it declares\""
                    (normalizeHaskellSource gateSource)
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier executorSource @?= 0)
                    [ "ProtectedStore"
                    , "ProtectedSession"
                    , "RecordKey"
                    , "withProtectedEntry"
                    , "compareAndSwapProtectedRecord"
                    , "RootBroker"
                    , "ProjectSigningKey"
                    , "recoverySigningKernel"
                    , "signRootedLifecycleResponseKernel"
                    , "RootedPlanCatalog"
                    , "RootedFrameSession"
                    , "withRootOpenedFrameSessionKernel"
                    , "createProcess"
                    , "unsafeCoerce"
                    ]
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("the frame executor imports no store or root owner " <> moduleName)
                            (not (SourceGuard.importsModule moduleName executorSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Command.LifecycleEntry"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Lifecycle.Rooted"
                    , "HostBootstrap.Lifecycle.RootedPlan"
                    , "HostBootstrap.Lifecycle.Session"
                    , "HostBootstrap.Protected"
                    , "System.Process"
                    ]
                importers "HostBootstrap.Lifecycle.FrameExecutor"
                    @?= ["HostBootstrap.Command.Child", "HostBootstrap.Command.Child.Reverse"]
                sites "withOpenedFrameExecutorKernel"
                    @?= [("HostBootstrap.Lifecycle.FrameExecutor", 4)]
                sites "withOpenedReverseFrameExecutorKernel"
                    @?= [ ("HostBootstrap.Command.Child.Reverse", 2)
                        , ("HostBootstrap.Command.Child", 2)
                        , ("HostBootstrap.Lifecycle.FrameExecutor", 3)
                        ]
                sites "withOpenedFrameExecutorForPlanKernel"
                    @?= [ ("HostBootstrap.Command.Child", 2)
                        , ("HostBootstrap.Lifecycle.FrameExecutor", 4)
                        ]
                -- Rooted validates the wrapped gate of the reverse and the recovery-observe envelopes.
                sites "readFencedPreparedGatePackageKernel"
                    @?= [ ("HostBootstrap.Handoff.Rooted", 3)
                        , ("HostBootstrap.Lifecycle.FrameExecutor", 4)
                        , ("HostBootstrap.Lifecycle.Prepared.Internal", 5)
                        ]
                sites "renderPreparedNodeKeysKernel"
                    @?= [ ("HostBootstrap.Handoff.Relay", 2)
                        , ("HostBootstrap.Lifecycle.FrameExecutor", 2)
                        , ("HostBootstrap.Lifecycle.Prepared.Internal", 3)
                        ]
                -- Includes signed successor admission over the existing frame checks.
                significantHaskellLineCount executorSource @?= 568
                -- The managed transition codec extends the existing gate owner.
                significantHaskellLineCount gateSource @?= 446
        , testCase "the forward child owns one authenticated storeless conversation" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                childSource <-
                    readModuleSource packageRoot "HostBootstrap.Command.Child"
                routeSource <-
                    readModuleSource packageRoot "HostBootstrap.Handoff.Process.Route"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                childExports <- requiredModuleExports "HostBootstrap.Command.Child" childSource
                -- Module metadata and imports are declarations, not the child interpreter;
                -- the activation signing relay belongs to the worked-demo extension.
                childBeforeActivation <-
                    requiredSourceSectionFrom
                        "child before activation relay"
                        "lifecycleChildArguments :: [String]"
                        "activationRuntime <- newStepRuntime carrier"
                        childSource
                childAfterActivation <-
                    requiredSourceSectionFrom
                        "child after activation relay"
                        "let opened = openWith carrier runtime link nonce"
                        "hostConfig :: IO (Either Text HostConfig)"
                        childSource
                childHostConfig <-
                    requiredSourceSectionFrom
                        "child host configuration"
                        "hostConfig :: IO (Either Text HostConfig)"
                        "childSourceEndMarker"
                        (childSource <> "\nchildSourceEndMarker\n")
                let child = normalizeHaskellSource childSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                filter (/= ",") childExports
                    @?= ["lifecycleChildArguments", "runForwardLifecycleChild", "interpretShippedRecoveryObservation"]
                assertBool
                    "the lifecycle child stays Cabal-private"
                    ( "HostBootstrap.Command.Child" `notElem` exposed
                        && length (filter (== "HostBootstrap.Command.Child") privateModules) == 1
                    )
                importers "HostBootstrap.Command.Child" @?= ["HostBootstrap.CLI"]
                assertContains
                    "the route and receiver share one fixed coordinate-free marker"
                    "subcommand _verb = [\"--hostbootstrap-lifecycle-child\"]"
                    (normalizeHaskellSource routeSource)
                assertContains
                    "the entry itself accepts no descriptive coordinate"
                    "lifecycleChildArguments = [\"--hostbootstrap-lifecycle-child\"]"
                    child
                assertFragmentsInOrder
                    "scope and config are authenticated before the plan and executor exist"
                    [ "withIsolatedReceivedHandoffEdge project key"
                    , "withAuthenticatedConfigWire (finalizedProjectCodec finalized) authenticated"
                    , "withVerifiedConfigHandoff ProjectUp (receivedEdgeHandoff edge) wire config"
                    , "withChildProjectPlan ProjectUp (Context.currentFrame context) handoff wire config drafts"
                    , "carrier <- newResourceCarrier"
                    , "withOpenedFrameExecutorForPlanKernel key (receivedEdgeAuthenticatedRootScope edge) ProjectUp"
                    ]
                    child
                assertFragmentsInOrder
                    "a prepared node executes and settles at its latest verified position"
                    [ "case LifecyclePlan.preflightDeclaredPlannedStepKernel planned host of"
                    , "withVerifiedFramePreparedGatesKernel executor key exactRequest signed Nothing"
                    , "withAdvancedFrameExecutorKernel executor key exactRequest signed"
                    , "continuation <- newMVar (prepared, packages)"
                    , "withExecutedFrameNodeKernel executor key exactRequest signed"
                    , "(latest, _) <- readMVar continuation"
                    , "settleLocal latest operation observation"
                    , "sendExecutorRequest prepared (FrameSettleNode observation)"
                    , "withAdvancedFrameExecutorKernel prepared key settleRequest settled"
                    ]
                    child
                assertFragmentsInOrder
                    "a successor binds the retained signed gate and replaces it after verification"
                    [ "modifyMVarMasked continuation"
                    , "case [package | (gate, package) <- retained, gate == prior] of"
                    , "renderRootedEffectSuccessorBodyKernel (childConfigDigest package) observation proposal"
                    , "sendExecutorRequest prepared (FrameSettleNode body)"
                    , "withVerifiedFramePreparedGatesKernel prepared key request response (Just retained)"
                    , "preparedGateJournalVersion successor > preparedGateJournalVersion prior"
                    , "withAdvancedFrameExecutorKernel prepared key request response"
                    , "Right (next, updated, successor) -> ((next, updated), Right successor)"
                    ]
                    child
                assertFragmentsInOrder
                    "terminal reporting follows close and receipt confirmation"
                    [ "sendExecutorRequest executor FrameCloseFrame"
                    , "sendExecutorRequest completedFrame FrameReceiptConfirm"
                    , "sendReport report"
                    ]
                    child
                assertContains
                    "descent launches only its immediate projected child and reports the closed result"
                    "withImmediateTargetAtKernel (Just (ChildFrameId nextChild)) finalized plan current"
                    child
                assertContains
                    "the nested process uses the keyless link and sanitized immediate route"
                    "withNestedForwardLifecycleProcessRouteKernel runtime route (withLineage projected) ProjectUp"
                    child
                assertContains
                    "the descendant observation is closed"
                    "frameWire \"hostbootstrap/forward-descent-result/v1\" <> frameWire \"succeeded\""
                    child
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier childSource @?= 0)
                    [ "ProtectedStore"
                    , "ProtectedSession"
                    , "RootBroker"
                    , "ProjectSigningKey"
                    , "withRootBroker"
                    , "withProtectedEntry"
                    , "compareAndSwapProtectedRecord"
                    , "createProcess"
                    , "unsafeCoerce"
                    ]
                assertBool
                    "the child owner remains within three coherent sprint splits"
                    ( significantHaskellLineCount childBeforeActivation
                        + significantHaskellLineCount childAfterActivation
                        + significantHaskellLineCount childHostConfig
                        < 1200
                    )
        , testCase "an exhausted forward frame is told to close" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                source <- readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                forwardService <- requiredSourceSection "forward frame request service" "serveForwardFrame store nodeResourceGate _generation" "Right (\"settle\", Just observation)" source
                assertFragmentsInOrder
                    "each child grant first reobserves the root resources its node depends on"
                    [ "((node, dependencies, projections) : _) ->"
                    , "gated <- nodeResourceGate dependencies"
                    , "selected <- rootedNodePrerequisites store childPlan node dependencies retainedNow"
                    , "withAdmittedForwardProposal session path request proposal"
                    , "withJournalPreparedRootedNodeGrantKernel runtime session journal"
                    , "node dependencies projections prerequisites observations Nothing"
                    , "withJournalPreparedRootedEffectNodeGrantKernel runtime session journal"
                    , "node dependencies projections prerequisites observations coordinates"
                    ]
                    forwardService
                assertContains
                    "the exhausted frame's signed refusal"
                    "withRootedPostOpenResponseKernel broker session Refused request \"no node remains; the frame must close\""
                    forwardService
                assertContains
                    "the coordinator retains the pre-attachment session"
                    "openingSessionRef <- newIORef session"
                    source
                assertFragmentsInOrder
                    "opening retries preserve the advanced session"
                    [ "Right (\"open\", _) -> do"
                    , "session <- readIORef openingSessionRef"
                    , "withRootedOpenedResponseKernel runtime broker session store path request"
                    , "case retained of Nothing -> writeIORef sessionRef attached Just _ -> pure ()"
                    , "releaseSigned signed"
                    ]
                    forwardService
                descentService <-
                    requiredSourceSection
                        "forward descent result"
                        "Right (\"descend-result\", Just observation)"
                        "Right (\"close\", _)"
                        source
                assertFragmentsInOrder
                    "only an outstanding descent accepts a descent observation"
                    [ "if stage == \"descend\" then Right () else Left \"the frame has no outstanding descent\""
                    , "case (admitted, drop descended childFrames) of"
                    , "(Right (), nextChild : _)"
                    , "Right (\"hostbootstrap/forward-descent-result/v1\", _)"
                    , "settle session (\"descent/\" <> nextChild) Nothing observation (modifyIORef' descendedRef (+ 1))"
                    ]
                    descentService
        , testCase "the protocol-safe process route sanitizes its launch and orders its opening" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                routeSource <-
                    readModuleSource packageRoot "HostBootstrap.Handoff.Process.Route"
                runtimeSource <-
                    readModuleSource packageRoot "HostBootstrap.Handoff.Runtime"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                routeExports <-
                    requiredModuleExports "HostBootstrap.Handoff.Process.Route" routeSource
                derivationSource <-
                    requiredSourceSection
                        "the process route derivation"
                        "withForwardLifecycleProcessRouteKernel ::"
                        "sanitizedLaunch :: LiftContext -> Text -> Text -> [Text] -> Maybe RegistryAuth -> Either Text AdmittedLaunch"
                        routeSource
                launchSource <-
                    requiredSourceSection
                        "the process route launch grammar"
                        "sanitizedLaunch :: LiftContext"
                        "withLifecycleProcessRouteLaunchKernel ::"
                        routeSource
                openingSource <-
                    requiredSourceSection
                        "the lifecycle child opening"
                        "withLifecycleChildOpeningKernel ::"
                        "verifiedResponse ::"
                        routeSource
                publicExports <- readPublicModuleExports packageRoot
                let route = normalizeHaskellSource routeSource
                    runtime = normalizeHaskellSource runtimeSource
                    derivation = normalizeHaskellSource derivationSource
                    launch = normalizeHaskellSource launchSource
                    opening = normalizeHaskellSource openingSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                filter (/= ",") routeExports
                    @?= ["LifecycleProcessRoute"]
                        <> SourceGuard.haskellTokens "RegistryProcessDelivery (..)"
                        <> [ "withForwardLifecycleProcessRouteKernel"
                           , "withNestedForwardLifecycleProcessRouteKernel"
                           , "withRecoveryLifecycleProcessRouteForKernel"
                           , "withRecoveredFrameLifecycleProcessRouteKernel"
                           , "withRecoveredProductionFrameLifecycleProcessRouteKernel"
                           , "withLifecycleProcessRouteLaunchKernel"
                           , "withLifecycleChildOpeningKernel"
                           ]
                assertBool
                    "the process route stays Cabal-private"
                    ( "HostBootstrap.Handoff.Process.Route" `notElem` exposed
                        && length
                            (filter (== "HostBootstrap.Handoff.Process.Route") privateModules)
                            == 1
                    )
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "LifecycleProcessRoute"
                    , "ChannelInteractivity"
                    , "RegistryProcessDelivery"
                    , "withForwardLifecycleProcessRouteKernel"
                    , "withRecoveryLifecycleProcessRouteForKernel"
                    , "withRecoveredFrameLifecycleProcessRouteKernel"
                    , "withLifecycleProcessRouteLaunchKernel"
                    , "withLifecycleChildOpeningKernel"
                    ]
                assertContains
                    "the sealed route carries seven nominal roles"
                    "type role LifecycleProcessRoute nominal nominal nominal nominal nominal nominal nominal"
                    route
                -- The named route types keep the launch arguments, channel and
                -- credential transport in one admitted result.
                assertContains
                    "the channel a launch asks for is a two-case type rather than a boolean"
                    "data ChannelInteractivity = InteractiveChannel | NoninteractiveChannel"
                    route
                mapM_
                    (\declaration -> assertContains "the route's named results" declaration route)
                    [ "data AdmittedLaunch = AdmittedLaunch HostTool [Text] ChannelInteractivity RegistryProcessDelivery"
                    , "data RegistryProcessDelivery = AnonymousProcess | ProviderRegistryInput RegistryAuth | ContainerRegistryEnvironment RegistryAuth"
                    , "data AdmittedEdge = AdmittedEdge Text Text AdmittedLaunch"
                    , "data AdmittedLayers = AdmittedLayers [LiftLayer] (Maybe ValidatedPath) ChannelInteractivity"
                    , "newtype ValidatedArgument = ValidatedArgument {admittedText :: Text}"
                    , "newtype ValidatedPath = ValidatedPath {admittedPathText :: Text}"
                    ]
                SourceGuard.countHaskellIdentifier "data" routeSource @?= 6
                SourceGuard.countHaskellIdentifier "newtype" routeSource @?= 2
                assertBool
                    "the only Bool left is the predicate `require` takes, never a threaded result"
                    ( SourceGuard.countHaskellIdentifier "Bool" routeSource == 1
                        && "require :: Text -> Bool -> Either Text ()" `isInfixOf` route
                    )
                assertContains
                    "the edge is minted by a derivation rather than named"
                    "( forall parent child. LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb -> IO (Either Text ()) ) -> IO (Either Text ())"
                    derivation
                assertFragmentsInOrder
                    "both routes are derived from a package rather than assembled from arguments"
                    [ "withCatalogForwardProcessInputsKernel package $ \\route input _payload ->"
                    , "case derive verb \"execute\" (withoutConfigDelivery route) input targetBinary credential of"
                    , "Right (AdmittedEdge parent child (AdmittedLaunch tool argv interactivity registry))"
                    , "use (LifecycleProcessRoute verb parent child tool argv interactivity registry)"
                    , "withReverseDescentProcessInputsKernel descent"
                    , "derive verb \"teardown\" (withoutConfigDelivery route) input targetBinary Nothing"
                    ]
                    derivation
                assertFragmentsInOrder
                    "the edge is the binding input's own and its phase is checked before a launch is rendered"
                    [ "require \"the admitted edge joins one frame to itself\" (parent /= child)"
                    , "(requestedPhase input == phase)"
                    , "(phase /= \"execute\" || length (liftLayers route) == 1)"
                    , "launch <- sanitizedLaunch route child targetBinary (subcommand verb) credential"
                    , "pure (AdmittedEdge parent child launch)"
                    , "parent = requestedParentFrame input"
                    , "child = requestedChildFrame input"
                    ]
                    derivation
                assertContains
                    "the child's command is the coordinate-free lifecycle entry marker"
                    "subcommand _verb = [\"--hostbootstrap-lifecycle-child\"]"
                    derivation
                assertFragmentsInOrder
                    "a container is refused its delivery, its extra arguments, and its survival before an argv exists"
                    [ "\"a container layer needs no target binary path\" (Text.null targetBinary)"
                    , "\"the admitted container layer delivers a configuration on standard input\" (isNothing (clConfigDelivery container))"
                    , "\"the admitted container layer carries plan-authored extra arguments\" (null (clExtraArgs container))"
                    , "\"the admitted container layer outlives its own exchange\" (clRemoveAfter container)"
                    ]
                    launch
                assertFragmentsInOrder
                    "the route validates policy and delegates every crossing argv to the sole Lift fold"
                    [ "admitted <- admittedContainer credential child container"
                    , "folded [ViaContainer admitted] \"\" inner InteractiveChannel"
                    , "folded [ViaVM vm{vmName = Text.unpack (admittedText name)}] (admittedPathText binary) providerInner NoninteractiveChannel providerRegistry"
                    , "folded [ViaLimaVM vm{limaName = Text.unpack (admittedText name)}] (admittedPathText binary) providerInner NoninteractiveChannel providerRegistry"
                    , "folded [ViaWsl2VM vm{wsl2Distro = Text.unpack (admittedText name)}] (admittedPathText binary) providerInner NoninteractiveChannel providerRegistry"
                    , "AdmittedLayers admitted binary interactivity <- validateComposedLayers child layers targetBinary"
                    , "folded admitted (maybe \"\" admittedPathText binary) inner interactivity AnonymousProcess"
                    , "HOSTBOOTSTRAP_DIRECT_CONTAINER=linux-gpu"
                    , "HOSTBOOTSTRAP_CURRENT_FRAME=\" <> Text.unpack (admittedText frame)"
                    , "++ placementArgs"
                    , "route <- case liftContextFromLayers layers of"
                    , "Left failure -> Left (routeFailure (\"the sanitized lift context is invalid: \" <> Text.pack failure))"
                    , "Right context -> Right context"
                    , "case foldLeaf route (lifecycleProcessLeaf"
                    , "DispatchTool tool argv -> Right"
                    ]
                    launch
                assertFragmentsInOrder
                    "a composed terminal container receives the same admitted protocol-channel arguments"
                    [ "go [ViaContainer container] = do"
                    , "admitted <- admittedContainer Nothing child container"
                    , "pure (AdmittedLayers [ViaContainer admitted] Nothing InteractiveChannel)"
                    , "admittedContainer credential child container = do"
                    , "\"-i\""
                    , "\"--network=host\""
                    , "HOSTBOOTSTRAP_CURRENT_FRAME="
                    , "if isJust credential then [\"-e\", registryAuthEnvVar] else []"
                    , "[\"-w\", \"/\"]"
                    ]
                    launch
                mapM_
                    (\fragment -> assertBool ("route discards admitted value: " <> fragment) (not (fragment `isInfixOf` launch)))
                    ["_ <- sanitizedPath", "_ <- sanitizedArgument", "_ <- traverse sanitizedMount"]
                assertFragmentsInOrder
                    "container rendering consumes its admitted image and mount paths"
                    [ "image <- sanitizedArgument \"the admitted container image\""
                    , "mounts <- traverse sanitizedMount (clMounts container)"
                    , "clImage = Text.unpack (admittedText image)"
                    , "clMounts = mounts"
                    , "pure (Mount (admittedPathText from) (admittedPathText to) (readOnly mount))"
                    ]
                    launch
                mapM_
                    (\fragment -> assertBool ("route duplicated crossing argv: " <> fragment) (fragment `notElem` SourceGuard.haskellTokens launchSource))
                    ["\"exec\"", "\"shell\""]
                SourceGuard.countHaskellIdentifier "\"exec\"" "([\"exec\", vm]" @?= 1
                assertContains
                    "a route that is not exactly one plan-owned layer renders nothing"
                    "a process route carries exactly one plan-owned lift layer"
                    launch
                SourceGuard.countHaskellIdentifier "rejectedOverrides" routeSource @?= 0
                assertContains
                    "every derived argument is admitted against that grammar"
                    "require (label <> \" reads as an option or a separator\") (not (\"-\" `Text.isPrefixOf` value))"
                    route
                assertFragmentsInOrder
                    "admitted text leaves the grammar as its own type, and a path is admitted text that is also absolute"
                    [ "sanitizedPath :: Text -> Text -> Either Text ValidatedPath"
                    , "admitted <- admittedText <$> sanitizedArgument label value"
                    , "pure (ValidatedPath admitted)"
                    , "sanitizedArgument :: Text -> Text -> Either Text ValidatedArgument"
                    , "pure (ValidatedArgument value)"
                    ]
                    route
                assertFragmentsInOrder
                    "a frame opens for itself: its own nested arm carries an OpenFrame built from the nonce alone, and the answer is verified against those exact bytes"
                    [ "withNestedArmRecursiveHandoffRuntimeKernel runtime $ \\_ _ _ _ _ _ admittedFrame ->"
                    , "answered <- carry request"
                    , "request <- either (Left . routeFailure) Right (rootedOpenFrameRequestKernel nonce)"
                    , "verified <- verifiedResponse key request signedOpened"
                    , "(\\_ _ _ _ _ _ -> Right signedOpened)"
                    ]
                    opening
                assertContains
                    "no other response family opens a child frame"
                    "beforeOpened = Left (routeFailure \"only a verified Opened response opens a lifecycle child frame\")"
                    opening
                assertContains
                    "what leaves is the exact request and the exact signed answer, never a decoded coordinate"
                    "Right signedOpened -> use request signedOpened"
                    opening
                assertBool
                    "the route owns no post-open coordinate, because the frame executor does"
                    ( SourceGuard.countHaskellIdentifier "rootedNextNodeRequestKernel" routeSource == 0
                        && SourceGuard.countHaskellIdentifier "rootedSettleNodeRequestKernel" routeSource == 0
                        && SourceGuard.countHaskellIdentifier "rootedCloseFrameRequestKernel" routeSource == 0
                        && SourceGuard.countHaskellIdentifier "rootedReceiptConfirmRequestKernel" routeSource == 0
                    )
                assertContains
                    "one helper is the only route from signed bytes to a response"
                    "verifiedResponse key request signed = either (Left . routeFailure . Text.pack . handoffErrorMessage) Right (withVerifiedRootedLifecycleResponse key request signed id)"
                    route
                assertContains
                    "the nested-arm fold refuses the root arm rather than describing it"
                    "RootRecursiveHandoffRuntime{} -> pure (Left (failure \"a root arm speaks for no authenticated nested frame\"))"
                    runtime
                assertContains
                    "the nested-arm fold discloses the authenticated frame itself rather than a Maybe"
                    "NestedRecursiveHandoffRuntime verb project tag store generation keyDigest frame -> use project tag store generation (projectVerbName verb) keyDigest frame"
                    runtime
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier routeSource @?= 0)
                    [ "ProtectedStore"
                    , "ProtectedSession"
                    , "RecordKey"
                    , "RootBroker"
                    , "ProjectSigningKey"
                    , "RootedPlanCatalog"
                    , "RootedFrameSession"
                    , "FrameExecutor"
                    , "createProcess"
                    , "spawnProcess"
                    , "ProcessHandle"
                    , "waitForProcess"
                    , "hDuplicate"
                    , "unsafeCoerce"
                    ]
                assertBool
                    "the route derives its crossing through the lower Lift fold"
                    (SourceGuard.importsModule "HostBootstrap.Lift" routeSource)
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("the process route imports no owner or channel " <> moduleName)
                            (not (SourceGuard.importsModule moduleName routeSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Command.LifecycleEntry"
                    , "HostBootstrap.Ensure"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Lifecycle.FrameExecutor"
                    , "HostBootstrap.Lifecycle.Rooted"
                    , "HostBootstrap.Lifecycle.RootedPlan"
                    , "HostBootstrap.Lifecycle.Session"
                    , "HostBootstrap.Protected"
                    , "System.IO"
                    , "System.Process"
                    ]
                importers "HostBootstrap.Handoff.Process.Route"
                    @?= [ "HostBootstrap.Command.Child"
                        , "HostBootstrap.Command.Child.Reverse"
                        , "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Process"
                        ]
                assertBool
                    "the process route and the runtime stay inside their sprint line budgets"
                    ( significantHaskellLineCount routeSource < 420
                        && significantHaskellLineCount runtimeSource < 400
                    )
        , testCase "the prepared node grant follows exact durable unknown rows and mints nothing else" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                gateSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Prepared.Internal"
                rootedSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted.Node"
                sessionOwnerSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted"
                coordinatorSource <- readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                gateExports <-
                    requiredModuleExports "HostBootstrap.Lifecycle.Prepared.Internal" gateSource
                nodeExports <-
                    requiredModuleExports "HostBootstrap.Lifecycle.Rooted.Node" rootedSource
                producerSource <-
                    requiredSourceSection
                        "the durable node-grant producer"
                        "withJournalPreparedRootedNodeGrantKernel ::"
                        "withSettledRootedNodeKernel ::"
                        rootedSource
                settlementSource <-
                    requiredSourceSection
                        "the durable node settlement"
                        "withSettledRootedNodeKernel ::"
                        "require :: Text -> Bool -> Either Text ()"
                        rootedSource
                reverseSettlementSource <-
                    requiredSourceSection
                        "the reverse resource settlement"
                        "settleRootedReverseResourceJournalKernel ::"
                        "checkRootedSettlementRowKernel ::"
                        sessionOwnerSource
                assertFragmentsInOrder
                    "the release checkpoint follows validation and precedes resource and operation writes"
                    [ "validateAllocatedBrokerEpochKernel protected epoch"
                    , "validatePreparedGateForSettlementKernel protected session gate permit"
                    , "verifyRecoveredResourceReleaseKernel"
                    , "checkResourceSettlementKernel"
                    , "verifyCheckpoint lineage catalog frame token ordinal key row"
                    , "publishRootedSettlementRowKernel protected key row"
                    , "persistResourceSettlementKernel"
                    , "acknowledgeOutcome protected session gate"
                    ]
                    (normalizeHaskellSource reverseSettlementSource)
                publicExports <- readPublicModuleExports packageRoot
                let gate = normalizeHaskellSource gateSource
                    producer = normalizeHaskellSource producerSource
                    settlement = normalizeHaskellSource settlementSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                filter (/= ",") gateExports
                    @?= [ "GatePlanDigest"
                        , "("
                        , ".."
                        , ")"
                        , "GateOperationKey"
                        , "("
                        , ".."
                        , ")"
                        , "GateSession"
                        , "("
                        , ".."
                        , ")"
                        , "GateFence"
                        , "("
                        , ".."
                        , ")"
                        , "GateAttempt"
                        , "("
                        , ".."
                        , ")"
                        , "GateJournalVersion"
                        , "("
                        , ".."
                        , ")"
                        , "GateUnknownPhase"
                        , "("
                        , ".."
                        , ")"
                        , "effectBindingPendingPhase"
                        , "isConcreteEffectPhase"
                        , "managedPhaseUnknown"
                        , "managedPhaseCoordinates"
                        , "GateCallDigest"
                        , "("
                        , ".."
                        , ")"
                        , "GateCatalogIdentity"
                        , "("
                        , ".."
                        , ")"
                        , "GateFrame"
                        , "("
                        , ".."
                        , ")"
                        , "GateSupersessionGeneration"
                        , "("
                        , ".."
                        , ")"
                        , "PreparedGate"
                        , "preparedGatePlan"
                        , "preparedGateOperation"
                        , "preparedGateSession"
                        , "preparedGateFence"
                        , "preparedGateSupersessionGeneration"
                        , "preparedGateAttempt"
                        , "preparedGateJournalVersion"
                        , "preparedGateEffect"
                        , "bindPreparedGateEffect"
                        , "bindPreparedGateBrokerKernel"
                        , "mintPreparedGate"
                        , "mintRoutedPreparedGate"
                        , "PreparedNodeGrant"
                        , "renderFencedPreparedGatePackageKernel"
                        , "renderPreparedGatePackagesKernel"
                        , "readFencedPreparedGatePackageKernel"
                        , "renderEffectPreparedGatePackageKernel"
                        , "readEffectPreparedGatePackageKernel"
                        , "renderEffectProposalsKernel"
                        , "readEffectProposalsKernel"
                        , "readPreparedGatePackagesKernel"
                        , "renderPreparedNodeKeysKernel"
                        , "mintPreparedNodeGrantKernel"
                        , "withPreparedNodeGrantKernel"
                        ]
                assertBool
                    "the gate owner stays Cabal-private"
                    ( "HostBootstrap.Lifecycle.Prepared.Internal" `notElem` exposed
                        && length (filter (== "HostBootstrap.Lifecycle.Prepared.Internal") privateModules) == 1
                    )
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "PreparedNodeGrant"
                    , "mintPreparedNodeGrantKernel"
                    , "withPreparedNodeGrantKernel"
                    , "withJournalPreparedRootedNodeGrantKernel"
                    , "withJournalPreparedRootedEffectNodeGrantKernel"
                    , "withJournalPreparedRootedEffectSuccessorGrantKernel"
                    ]
                assertContains
                    "the grant carries eight nominal roles"
                    "type role PreparedNodeGrant nominal nominal nominal nominal nominal nominal nominal nominal"
                    gate
                assertContains
                    "the grant retains node, dependencies, and both gate packages only"
                    "PreparedNodeGrant :: Text -> [Text] -> ByteString -> ByteString -> PreparedNodeGrant scope rootPlanId brokerGeneration catalogId frame sessionId node verb"
                    gate
                assertContains
                    "the gate package frames every coordinate canonically with an explicit version"
                    "framed \"hostbootstrap/prepared-node-gate\" , framedWord 3 , framed plan , framed catalog , framed frame , framed session , framed operation , framedWord generation , framedWord fence , framedWord attempt , framedWord journalVersion"
                    gate
                assertContains
                    "the projected gate list carries an explicit count"
                    "[framed \"hostbootstrap/prepared-node-gates\", framedWord 1, framedWord (fromIntegral (length packages))] ++ map frame' packages"
                    gate
                assertContains
                    "the evidence fold is fixed-unit and exposes no durable state"
                    "withPreparedNodeGrantKernel :: PreparedNodeGrant scope rootPlanId brokerGeneration catalogId frame sessionId node verb -> (Text -> [Text] -> ByteString -> ByteString -> IO (Either Text ())) -> IO (Either Text ())"
                    gate
                assertFragmentsInOrder
                    "the journal checks authority before preparing and packaging the ordered gates"
                    [ "validateRootedJournalCoordinatesKernel journal runtimeStore generation localDigest token"
                    , "prepareRootedOperationJournalForPrerequisitesKernel journal prerequisites observations (node : projections)"
                    , "traverse (packageRootedJournalGateKernel localDigest catalog frame token generation (isJust effects)) gates"
                    , "mintPreparedNodeGrantKernel node dependencies (maybe own id wrapped)"
                    ]
                    producer
                assertFragmentsInOrder
                    "the journal authority check observes the exact live fence and plan"
                    [ "withRootedOperationJournalKernel journal"
                    , "currentFence protected permit"
                    , "operationSessionMatchesPlan localDigest operationSession"
                    ]
                    (normalizeHaskellSource sessionOwnerSource)
                assertFragmentsInOrder
                    "the shared publisher strictly reads back and byte-checks every row it writes"
                    [ "publishRootedSettlementRowKernel protected key expected"
                    , "present /= expected"
                    , "is not this preparation"
                    , "otherwise -> Right ()"
                    ]
                    (normalizeHaskellSource sessionOwnerSource)
                assertContains
                    "the operation key is checked on read"
                    "<*> gateText \"operation key\" operation"
                    gate
                assertFragmentsInOrder
                    "the fence-bearing reader validates and canonically re-renders the operation"
                    [ "requireGate (version == wordBytes 3)"
                    , "<*> gateText \"operation key\" operation"
                    , "(GateOperationKey operationName)"
                    , "== raw"
                    ]
                    gate
                assertContains
                    "projected operations must be unique"
                    "length projections /= length (nub projections)"
                    producer
                assertContains
                    "each prepared gate must name the observed journal fence"
                    "requireGateCoordinate \"the journal gate has no observed fence\" (preparedGateFence gate > 0)"
                    (normalizeHaskellSource sessionOwnerSource)
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier rootedSource @?= 0)
                    [ "rootedDescendResponseUnsignedKernel"
                    , "rootedPreparedResponseUnsignedKernel"
                    , "mintPreparedGate"
                    ]
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier gateSource @?= 0)
                    [ "ProtectedStore"
                    , "ProtectedSession"
                    , "RecordKey"
                    , "compareAndSwapProtectedRecord"
                    , "withProtectedEntry"
                    , "RootedPlanCatalog"
                    ]
                sites "mintPreparedGate"
                    @?= [ ("HostBootstrap.Lifecycle.Prepared.Fixture", 2)
                        , ("HostBootstrap.Lifecycle.Prepared.Internal", 3)
                        , ("HostBootstrap.Lifecycle.Session", 2)
                        ]
                sites "recordDurableUnknown"
                    @?= [("HostBootstrap.Lifecycle.Prepared.Fixture", 3)]
                assertBool
                    "the fixture writer is available only within the private component"
                    ( "HostBootstrap.Lifecycle.Prepared.Fixture" `notElem` exposed
                        && length (filter (== "HostBootstrap.Lifecycle.Prepared.Fixture") privateModules) == 1
                    )
                sites "mintRoutedPreparedGate"
                    @?= [("HostBootstrap.Lifecycle.FrameExecutor", 2), ("HostBootstrap.Lifecycle.Prepared.Internal", 3)]
                sites "mintPreparedNodeGrantKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Prepared.Internal", 3)
                        , ("HostBootstrap.Lifecycle.Rooted.Node", 3)
                        ]
                sites "bindPreparedGateBrokerKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Mode", 3)
                        , ("HostBootstrap.Lifecycle.Prepared.Internal", 3)
                        ]
                sites "publishRootedSettlementRowKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Mode", 2)
                        , ("HostBootstrap.Lifecycle.Rooted", 4)
                        , ("HostBootstrap.Lifecycle.Session", 3)
                        ]
                filter (/= ",") nodeExports
                    @?= [ "RootedCleanupLease"
                        , "acquireRootedCleanupLeaseKernel"
                        , "withRootedCleanupLeaseForPredecessorKernel"
                        , "releaseRootedCleanupLeaseKernel"
                        , "withJournalPreparedRootedNodeGrantKernel"
                        , "withJournalPreparedRootedEffectNodeGrantKernel"
                        , "withJournalPreparedRootedEffectSuccessorGrantKernel"
                        , "withRootedFrameJournalKernel"
                        , "withRecoveredRootedFrameJournalKernel"
                        , "withSettledRootedNodeKernel"
                        ]
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    ["RootedCleanupLease", "acquireRootedCleanupLeaseKernel", "withRootedCleanupLeaseForPredecessorKernel", "releaseRootedCleanupLeaseKernel"]
                assertContains
                    "the cleanup lease retains seven nominal authority indices"
                    "type role RootedCleanupLease nominal nominal nominal nominal nominal nominal nominal"
                    (normalizeHaskellSource rootedSource)
                assertBool
                    "the node owner reaches a session only through its coordinate fold"
                    ( SourceGuard.countHaskellIdentifier "OpenedRootedFrameSession" rootedSource == 0
                        && SourceGuard.countHaskellIdentifier "AttachedRootedFrameSession" rootedSource == 0
                        && SourceGuard.countHaskellIdentifier "rootedFrameSessionKeyKernel" rootedSource == 0
                        && SourceGuard.countHaskellIdentifier "attachRootedFrameSessionRecordKernel" rootedSource == 0
                    )
                assertBool
                    "the session owner no longer names the node grant it split out"
                    ( SourceGuard.countHaskellIdentifier "PreparedNodeGrant" sessionOwnerSource == 0
                        && SourceGuard.countHaskellIdentifier "withPreparedRootedNodeGrantKernel" sessionOwnerSource == 0
                    )
                assertFragmentsInOrder
                    "settlement checks every echoed coordinate against the session before the durable row"
                    [ "require \"an unattached rooted frame session cannot settle a node\" attached"
                    , "require \"the session has no recorded predecessor\" (isJust predecessor)"
                    , "rootedLifecycleRequestFromWireKernel request"
                    , "withCheckedRootedLifecycleRequestKernel"
                    , "require \"the settle request echoes another requester path\" (requestPath == path)"
                    , "require \"the settle request echoes another session\" (requestSession == expectedSession)"
                    , "require \"the settle request echoes another ordinal\" (requestOrdinal == expectedOrdinal)"
                    , "require \"the settle request echoes another predecessor\" (Just requestPredecessor == expectedPrevious)"
                    , "rootedLifecycleResponseFromWireKernel signedSettled"
                    , "withCheckedRootedLifecycleResponseKernel"
                    , "mkRequestDigest (childConfigDigest request)"
                    , "require \"the signed response echoes another request\" (responseDigest == expectedDigest)"
                    , "require \"the signed response echoes another observation\" (responseBody == TextEncoding.encodeUtf8 (childConfigDigest body))"
                    , "require \"the signed response does not select a successor ordinal\" (lifecycleOrdinalWord64 responseOrdinal > ordinal)"
                    ]
                    settlement
                assertContains
                    "only SettleNode and DescendResult settle, and every other request form refuses"
                    "outsideSettlement = Left (nodeFailure \"only a SettleNode or DescendResult request settles a rooted node\")"
                    settlement
                assertContains
                    "only the paired Settled response family settles"
                    "outsideSettlementFamily = Left (nodeFailure \"only a paired Settled response settles a rooted node\")"
                    settlement
                Text.count "TextEncoding.encodeUtf8 (childConfigDigest observation)" (Text.pack (normalizeHaskellSource coordinatorSource)) @?= 4
                assertContains
                    "a signed refusal cannot settle"
                    "a signed Refused response does not settle a rooted node"
                    settlement
                assertFragmentsInOrder
                    "the observation row is published and read back before the response digest is taken"
                    [ "rootedSettlementSessionTokenKernel session"
                    , "rootedSettlementKeyKernel lineage catalogIdentity frame token node ordinal"
                    , "rootedSettlementHeaderKernel lineage catalogIdentity frame name node ordinal <> frameWire observation"
                    , "published <- publishRootedSettlementExactKernel store key settled"
                    , "Right _ -> use (childConfigDigest signedSettled)"
                    ]
                    settlement
                assertContains
                    "the settlement row is keyed by ordinal, so one node settled twice cannot overwrite itself"
                    "rootedSettlementPrefix lineage catalog frame token operation <> framedWord ordinal"
                    (normalizeHaskellSource sessionOwnerSource)
                assertBool
                    "settlement mints no child gate or local execution authority"
                    ( SourceGuard.countHaskellIdentifier "mintPreparedGate" rootedSource == 0
                        && SourceGuard.countHaskellIdentifier "PreparedGate" rootedSource == 0
                    )
                sites "rootedSettlementKeyKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Rooted.Node", 3)
                        , ("HostBootstrap.Lifecycle.Rooted", 4)
                        , ("HostBootstrap.Lifecycle.Session", 3)
                        ]
                significantHaskellLineCount gateSource @?= 446
                -- The node count covers the successor grant and checked coordinates.
                significantHaskellLineCount rootedSource @?= 572
        , testCase "the terminal receipt owner joins session, report, and receipt without a store" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                receiptSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted.Receipt"
                sessionOwnerSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted"
                nodeOwnerSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Rooted.Node"
                coordinatorSource <- readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                sources <- readProductionSources packageRoot
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                receiptExports <-
                    requiredModuleExports "HostBootstrap.Lifecycle.Rooted.Receipt" receiptSource
                reportSource <-
                    requiredSourceSection
                        "the terminal report"
                        "withRootedTerminalReportKernel ::"
                        "withRootedReceiptConfirmationKernel ::"
                        receiptSource
                confirmSource <-
                    requiredSourceSection
                        "the receipt confirmation"
                        "withRootedReceiptConfirmationKernel ::"
                        "withTerminalRootedSession ::"
                        receiptSource
                publicExports <- readPublicModuleExports packageRoot
                let report = normalizeHaskellSource reportSource
                    confirm = normalizeHaskellSource confirmSource
                    callSite = normalizeHaskellSource coordinatorSource
                    exposed = metadataPublic
                    privateModules = metadataHidden
                    importers moduleName =
                        sort
                            [ importer
                            | (importer, _path, source) <- sources
                            , SourceGuard.importsModule moduleName source
                            ]
                    sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                filter (/= ",") receiptExports
                    @?= [ "withRootedTerminalReportKernel"
                        , "withRootedReceiptConfirmationKernel"
                        ]
                assertBool
                    "the terminal receipt owner stays Cabal-private"
                    ( "HostBootstrap.Lifecycle.Rooted.Receipt" `notElem` exposed
                        && length (filter (== "HostBootstrap.Lifecycle.Rooted.Receipt") privateModules) == 1
                    )
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "withRootedTerminalReportKernel"
                    , "withRootedReceiptConfirmationKernel"
                    , "withRootedTerminalReceiptKernel"
                    ]
                SourceGuard.countHaskellIdentifier "data" receiptSource @?= 0
                SourceGuard.countHaskellIdentifier "newtype" receiptSource @?= 0
                assertFragmentsInOrder
                    "the close request is admitted against the session before the report is published"
                    [ "case admit verbName path token ordinal predecessor of"
                    , "Left failure -> pure (Left failure)"
                    , "Right report -> do"
                    , "published <- publish report"
                    , "Right () -> use report (childConfigDigest signedComplete)"
                    ]
                    report
                assertFragmentsInOrder
                    "the close echoes this session's predecessor, and the report names this session's verb"
                    [ "echoed <- terminalRequest True request"
                    , "require \"the close request echoes another predecessor\" (namedPredecessor echoed == predecessor)"
                    , "nonce <- echoedRequest \"close\" path token ordinal echoed"
                    , "answer <- terminalResponse True \"FrameComplete\" signedComplete"
                    , "report <- echoedResponse \"FrameComplete\" path token ordinal nonce answer"
                    , "eliminateLifecycleReport"
                    , "require \"the terminal report names another verb\" (reportVerb == verbName)"
                    ]
                    report
                assertFragmentsInOrder
                    "a receipt names the exact completion digest before the durable advance runs"
                    [ "require \"the completion differs from the session predecessor\" (fmap predecessorDigestText predecessor == Just completion)"
                    , "echoed <- terminalRequest False request"
                    , "require \"the receipt confirmation names another terminal report\" (namedPredecessor echoed == Just confirmed)"
                    , "answer <- terminalResponse False \"ReceiptRecorded\" signedReceipt"
                    , "recorded <- echoedResponse \"ReceiptRecorded\" path token ordinal nonce answer"
                    , "require \"the recorded receipt repeats another terminal report\" (recorded == TextEncoding.encodeUtf8 completion)"
                    ]
                    confirm
                assertFragmentsInOrder
                    "the confirmation admits, then advances, then derives its own digest"
                    [ "case admit path token ordinal predecessor of"
                    , "Left failure -> pure (Left failure)"
                    , "received <- receive"
                    , "Right () -> use (childConfigDigest signedReceipt)"
                    ]
                    confirm
                assertContains
                    "only a CloseFrame or ReceiptConfirm request reaches a terminal transition"
                    "\"only a \" <> (if close then \"CloseFrame\" else \"ReceiptConfirm\") <> \" request reaches this rooted terminal transition\""
                    (normalizeHaskellSource receiptSource)
                assertContains
                    "each answer stays inside its own closed paired family"
                    "\"only a paired \" <> family <> \" or Refused response answers this rooted terminal request\""
                    (normalizeHaskellSource receiptSource)
                assertContains
                    "a signed Refused is read as an outcome rather than minted"
                    "Left (receiptFailure (\"the rooted terminal request was refused: \" <> detail))"
                    (normalizeHaskellSource receiptSource)
                mapM_
                    (\identifier -> SourceGuard.countHaskellIdentifier identifier receiptSource @?= 0)
                    [ "ProtectedStore"
                    , "ProtectedSession"
                    , "RecordKey"
                    , "withProtectedEntry"
                    , "compareAndSwapProtectedRecord"
                    , "publishLifecycleReportKernel"
                    , "receiveLifecycleAcknowledgementKernel"
                    , "renderLifecycleAcknowledgement"
                    , "recoverySigningKernel"
                    , "signRootedLifecycleResponseKernel"
                    , "rootedFrameCompleteResponseUnsignedKernel"
                    , "rootedReceiptRecordedResponseUnsignedKernel"
                    , "rootedRefusedResponseUnsignedKernel"
                    , "ProjectSigningKey"
                    , "RootBroker"
                    , "OpenedRootedFrameSession"
                    , "AttachedRootedFrameSession"
                    , "rootedFrameSessionKeyKernel"
                    , "unsafeCoerce"
                    ]
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("the terminal receipt owner imports no store or transport owner " <> moduleName)
                            (not (SourceGuard.importsModule moduleName receiptSource))
                    )
                    [ "HostBootstrap.Chain"
                    , "HostBootstrap.Command"
                    , "HostBootstrap.Handoff.Protocol"
                    , "HostBootstrap.Handoff.Receiver"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Lifecycle.Session"
                    , "HostBootstrap.Protected"
                    , "System.Process"
                    ]
                assertBool
                    "neither neighbour names the terminal exchange it split out"
                    ( SourceGuard.countHaskellIdentifier "withRootedTerminalReportKernel" sessionOwnerSource == 0
                        && SourceGuard.countHaskellIdentifier "withRootedReceiptConfirmationKernel" sessionOwnerSource == 0
                        && SourceGuard.countHaskellIdentifier "withRootedTerminalReportKernel" nodeOwnerSource == 0
                        && SourceGuard.countHaskellIdentifier "withRootedReceiptConfirmationKernel" nodeOwnerSource == 0
                    )
                assertFragmentsInOrder
                    "forward terminal publication precedes session advancement and canonical acknowledgement"
                    [ "withRootedTerminalReportKernel runtime session request signed"
                    , "closed <- closeJournal"
                    , "Right () -> publishRootedLifecycleReportKernel store body"
                    , "advanceRootedSession sessionRef session request signed"
                    , "withRootedReceiptConfirmationKernel runtime session request completion signedReceipt"
                    , "renderLifecycleAcknowledgement _report"
                    , "persistRootedLifecycleCompletionKernel store _report acknowledgement"
                    , "advanceRootedSession sessionRef session request signedReceipt"
                    ]
                    callSite
                assertFragmentsInOrder
                    "reverse terminal publication and completion precede session advancement"
                    [ "withRootedTerminalReportKernel runtime session request signed"
                    , "closed <- closeRootedOperationJournalKernel journal"
                    , "Right () -> publishRootedLifecycleReportKernel store body"
                    , "writeIORef terminalRef (Just (published, completion, settled))"
                    , "advanceRootedSession sessionRef session request signed"
                    , "withRootedReceiptConfirmationKernel runtime session request completion signed"
                    , "renderLifecycleAcknowledgement report"
                    , "received <- persistRootedLifecycleCompletionKernel store report acknowledgement"
                    , "Right () -> complete settled"
                    , "advanceRootedSession sessionRef session request signed"
                    ]
                    callSite
                sites "withRootedTerminalReportKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 4)
                        , ("HostBootstrap.Lifecycle.Rooted.Receipt", 4)
                        ]
                sites "withRootedReceiptConfirmationKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 4)
                        , ("HostBootstrap.Lifecycle.Rooted.Receipt", 4)
                        ]
                sites "withRootedTerminalReceiptKernel" @?= []
                importers "HostBootstrap.Lifecycle.Rooted.Receipt"
                    @?= ["HostBootstrap.Command.LifecycleEntry"]
                importers "HostBootstrap.Lifecycle.Rooted"
                    @?= [ "HostBootstrap.Authority.FailedUp.Internal"
                        , "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Relay"
                        , "HostBootstrap.Handoff.TerminalReport"
                        , "HostBootstrap.Harness.Ownership"
                        , "HostBootstrap.Lifecycle.Mode"
                        , "HostBootstrap.Lifecycle.Rooted.Node"
                        , "HostBootstrap.Lifecycle.Rooted.Receipt"
                        , "HostBootstrap.Substrate.Provider.Backend"
                        ]
                assertBool
                    "the receipt owner stays inside its sprint line budget"
                    (significantHaskellLineCount receiptSource < 400)
                significantHaskellLineCount nodeOwnerSource @?= 572
        , testCase "reconciliation consumes the admitted plan without another producer" $
            -- See DEVELOPMENT_PLAN/rationale.md#reconciliation-takes-the-admitted-plan.
            SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                description <- SourceGuard.readPackageDescription
                sources <- SourceGuard.readLibrarySources packageRoot description
                let removedFunctions =
                        [ "withLifecyclePlan"
                        , "withLifecyclePlanForConfig"
                        , "lifecyclePlanFromProjectPlan"
                        , "lifecyclePlanDigest"
                        , "lifecyclePlanSnapshot"
                        , "lifecyclePlanSnapshotBytes"
                        , "lifecyclePlanConfigDigest"
                        , "lifecyclePlanFrames"
                        , "lifecyclePlanSteps"
                        , "configFreeDigest"
                        , "compatibilityLifecyclePlanRoot"
                        , "carryManagedResource"
                        , "mintCarriedResource"
                        ]
                forM_ sources $ \(name, _, source) ->
                    forM_ removedFunctions $ \removed ->
                        assertBool (name <> " retains " <> removed) (removed `notElem` SourceGuard.haskellTokens source)
                case [source | (name, _, source) <- sources, name == "HostBootstrap.Reconcile"] of
                    [source] -> do
                        definitions <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                        exports <- requiredModuleExports "HostBootstrap.Reconcile" source
                        assertBool "reconciliation defines an independent plan" ("LifecyclePlan" `notElem` definitions)
                        assertBool "reconciliation exports an independent plan" ("LifecyclePlan" `notElem` exports)
                    _ -> assertFailure "reconciliation has no unique library source"
                case [source | (name, _, source) <- sources, name == "HostBootstrap.Lifecycle.Plan"] of
                    [source] -> do
                        definitions <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                        exports <- requiredModuleExports "HostBootstrap.Lifecycle.Plan" source
                        assertBool "admitted construction lost its actual encoder" ("canonicalPlanSnapshot" `elem` definitions)
                        assertBool "the raw encoder escapes its construction owner" ("canonicalPlanSnapshot" `notElem` exports)
                    _ -> assertFailure "the admitted plan kernel has no unique library source"
        , testCase "the kernel keeps projected nodes abstract" $
            -- See DEVELOPMENT_PLAN/rationale.md#each-projected-node-checks-its-descriptor.
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                kernelSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Plan"
                kernelExports <- requiredModuleExports "HostBootstrap.Lifecycle.Plan" kernelSource
                assertBool "PlannedStep is absent from the kernel export list" ("PlannedStep" `elem` kernelExports)
                assertBool
                    "kernel importers can construct a projected node"
                    (not (containsTokenSequence ["PlannedStep", "("] kernelExports))
                assertBool "the retained-step accessor is absent" ("plannedStepStepKernel" `elem` kernelExports)
                assertBool "the planned effect proposal is absent from the kernel export list" ("PlannedEffectProposal" `elem` kernelExports)
                assertBool "kernel importers can construct an effect proposal" (not (containsTokenSequence ["PlannedEffectProposal", "("] kernelExports))
                assertContains "effect proposals retain nominal plan indices" "type role PlannedEffectProposal nominal nominal" (normalizeHaskellSource kernelSource)
                facadeSource <- readModuleSource packageRoot "HostBootstrap.ProjectPlan"
                facadeExports <- requiredModuleExports "HostBootstrap.ProjectPlan" facadeSource
                assertBool "the raw-step accessor escapes the facade" ("plannedStepStepKernel" `notElem` facadeExports)
        , testCase "the pure facade exposes only the abstract stable snapshot view" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                kernelSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Plan"
                kernelExports <- requiredModuleExports "HostBootstrap.Lifecycle.Plan" kernelSource
                assertBool
                    "IndexedPlanSnapshot is absent from the kernel export list"
                    ("IndexedPlanSnapshot" `elem` kernelExports)
                assertBool
                    "IndexedPlanSnapshot constructors are available to kernel importers"
                    (not (containsTokenSequence ["IndexedPlanSnapshot", "("] kernelExports))
                assertBool
                    "the canonical encoder escapes its admitted-plan construction owner"
                    ("canonicalPlanSnapshot" `notElem` kernelExports)
                facadeSource <- readModuleSource packageRoot "HostBootstrap.ProjectPlan"
                exportTokens <-
                    requiredModuleExports
                        "HostBootstrap.ProjectPlan"
                        facadeSource
                assertBool
                    "StablePlanSnapshot is absent from the ProjectPlan export list"
                    ("StablePlanSnapshot" `elem` exportTokens)
                assertBool
                    "StablePlanSnapshot constructors are public"
                    (not (containsTokenSequence ["StablePlanSnapshot", "("] exportTokens))
                assertBool
                    "CanonicalPlanSnapshot is public through the pure facade"
                    ("CanonicalPlanSnapshot" `notElem` exportTokens)
                assertBool
                    "IndexedPlanSnapshot is public through the pure facade"
                    ("IndexedPlanSnapshot" `notElem` exportTokens)
                assertBool
                    "canonicalPlanSnapshot is public through the pure facade"
                    ("canonicalPlanSnapshot" `notElem` exportTokens)

                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "IndexedPlanSnapshot" publicExports @?= []
                modulesExporting "canonicalPlanSnapshot" publicExports @?= []
                mapM_
                    ( \(moduleName, exports) -> do
                        mapM_
                            ( \representationName ->
                                assertBool
                                    (moduleName <> " exposes constructors of " <> representationName)
                                    (not (containsTokenSequence [representationName, "("] exports))
                            )
                            ["CanonicalPlanSnapshot", "StablePlanSnapshot"]
                        assertBool
                            (moduleName <> " reexports the private snapshot core")
                            (not (containsTokenSequence (SourceGuard.haskellTokens "module HostBootstrap.Lifecycle.Snapshot.Core") exports))
                    )
                    publicExports
                let planKernelReexports =
                        sort
                            [ moduleName
                            | (moduleName, exports) <- publicExports
                            , containsTokenSequence
                                [ "module"
                                , "HostBootstrap"
                                , "."
                                , "Lifecycle"
                                , "."
                                , "Plan"
                                ]
                                exports
                            ]
                planKernelReexports @?= []
                let exposedKernelImporters =
                        [ "HostBootstrap.ProjectPlan"
                        , "HostBootstrap.ProjectPlan.Construct"
                        , "HostBootstrap.ProjectPlan.Frame"
                        , "HostBootstrap.ProjectPlan.Snapshot"
                        , "HostBootstrap.Authority.ProjectPlan"
                        , "HostBootstrap.Lifecycle.Mode"
                        , "HostBootstrap.Lifecycle.Session"
                        , "HostBootstrap.Reconcile"
                        ]
                    moduleReexportingKernelImporters =
                        sort
                            [ moduleName
                            | (moduleName, exports) <- publicExports
                            , moduleName `elem` exposedKernelImporters
                            , "module" `elem` exports
                            ]
                moduleReexportingKernelImporters @?= []

                sources <- readProductionSources packageRoot
                let canonicalSignatureSites =
                        [ (moduleName, count)
                        | (moduleName, _path, source) <- sources
                        , let count =
                                SourceGuard.countHaskellTokenSequence
                                    ["canonicalPlanSnapshot", "::"]
                                    source
                        , count > 0
                        ]
                canonicalSignatureSites
                    @?= [("HostBootstrap.Lifecycle.Plan", 1)]
        , testCase "reverse-root substrate is nominal, canonical, Down/Destroy-only, and sealed" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                modeSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Mode"
                sessionSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Session"
                snapshotSource <-
                    readModuleSource packageRoot "HostBootstrap.ProjectPlan.Snapshot"
                intentModuleSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.ReverseRootIntent"
                schema <-
                    requiredSourceSection
                        "private reverse-root schema"
                        "data ReverseRootIntent projectId sourceBrokerGeneration verb where"
                        "reverseRootIntentMagic ::"
                        intentModuleSource
                codec <-
                    requiredSourceSectionFrom
                        "private reverse-root codec"
                        "reverseRootIntentMagic ::"
                        "collect (remaining - 1) trailing (field : fields)"
                        intentModuleSource
                sourceEliminator <-
                    requiredSourceSection
                        "strict reverse-root source-record eliminator"
                        "withReverseRootSourceRecordsKernel ::"
                        "withLifecycleCursor ::"
                        sessionSource
                -- The recovery finalizer is a later consumer of this shared
                -- module. Freeze the reverse protocol's own references only;
                -- a build without that consumer needs no placeholder section.
                protocolSource <-
                    if "data ProductionClosureAuthorization" `Text.isInfixOf` Text.pack modeSource
                        then do
                            finalizer <- requiredSourceSection "Production closure consumer" "data ProductionClosureAuthorization" "data ProductionInvocationCompleted projectId specDigest planDigest brokerGeneration" modeSource
                            pure (Text.unpack (Text.replace (Text.pack finalizer) "" (Text.pack (SourceGuard.stripHaskellComments modeSource))))
                        else pure modeSource
                let sealedSchema = normalizeHaskellSource schema
                    canonicalCodec = normalizeHaskellSource codec
                    eliminator = normalizeHaskellSource sourceEliminator
                mapM_
                    (\(label, fragment, source) -> assertContains label fragment source)
                    [
                        ( "the reverse-root intent's three nominal indices"
                        , "type role ReverseRootIntent nominal nominal nominal"
                        , sealedSchema
                        )
                    ,
                        ( "the Down Pending constructor"
                        , "ReverseRootDownPending ::"
                        , sealedSchema
                        )
                    ,
                        ( "the Destroy Pending constructor"
                        , "ReverseRootDestroyPending ::"
                        , sealedSchema
                        )
                    ,
                        ( "the Down Committed constructor"
                        , "ReverseRootDownCommitted ::"
                        , sealedSchema
                        )
                    ,
                        ( "the Destroy Committed constructor"
                        , "ReverseRootDestroyCommitted ::"
                        , sealedSchema
                        )
                    ,
                        ( "the Down Terminal constructor"
                        , "ReverseRootDownTerminal ::"
                        , sealedSchema
                        )
                    ,
                        ( "the Destroy Terminal constructor"
                        , "ReverseRootDestroyTerminal ::"
                        , sealedSchema
                        )
                    ,
                        ( "the committed redo suffix"
                        , "-> Word64 -> Word64 -> ByteString -> Word64 -> ByteString -> ReverseRootIntent"
                        , sealedSchema
                        )
                    ,
                        ( "the wire magic"
                        , "reverseRootIntentMagic = \"HOSTBOOTSTRAP-REVERSE-ROOT\""
                        , canonicalCodec
                        )
                    ,
                        ( "the wire version"
                        , "reverseRootIntentVersion = 1"
                        , canonicalCodec
                        )
                    ,
                        ( "the canonical field framing"
                        , "Builder.word64BE (fromIntegral (length fields)) <> foldMap encodeSnapshotBytes fields"
                        , canonicalCodec
                        )
                    ,
                        ( "the complete source and redo field order"
                        , "common state verb ( project , store , run , revision , spec , config , plan , canonical , source , acquisitionKey , acquisitionVersion , acquisitionBytes , cursorKey , cursorVersion , cursorBytes , rootFrame , sessions , modeVersion , modeBytes , leaseVersion , leaseBytes )"
                        , canonicalCodec
                        )
                    ,
                        ( "the explicit Up decoder refusal"
                        , "case expected of ProjectUp -> Nothing ProjectDown -> pure () ProjectDestroy -> pure ()"
                        , canonicalCodec
                        )
                    ,
                        ( "the exact canonical readback check"
                        , "encodeReverseRootIntent intent == raw = Just intent"
                        , canonicalCodec
                        )
                    ,
                        ( "the canonical-plan field bound"
                        , "ByteString.null canonical || ByteString.length canonical > maxCanonicalPlanBytes"
                        , canonicalCodec
                        )
                    ,
                        ( "the whole-row wire bound"
                        , "ByteString.length raw > maxSnapshotRecordBytes = Nothing"
                        , canonicalCodec
                        )
                    ,
                        ( "the field-count wire bound"
                        , "if count > 32 then Nothing else collect count payload []"
                        , canonicalCodec
                        )
                    ,
                        ( "the exact trailing-byte refusal"
                        , "collect 0 trailing fields | ByteString.null trailing = Just (reverse fields) | otherwise = Nothing"
                        , canonicalCodec
                        )
                    ,
                        ( "the exact committed 21-plus-5 shape"
                        , "case splitAt 21 commonValues of (base, [targetRaw, nextModeVersionRaw, nextModeBytes, nextLeaseVersionRaw, nextLeaseBytes])"
                        , canonicalCodec
                        )
                    ,
                        ( "the text field bound"
                        , "ByteString.length bytes > maxSnapshotTextBytes = Nothing"
                        , canonicalCodec
                        )
                    ,
                        ( "the nonempty acquisition source bytes"
                        , "if ByteString.null acquisitionBytes then Nothing else pure ()"
                        , canonicalCodec
                        )
                    ,
                        ( "the nonempty cursor source bytes"
                        , "if ByteString.null cursorBytes then Nothing else pure ()"
                        , canonicalCodec
                        )
                    ,
                        ( "positive source and record versions"
                        , "source <- positive sourceRaw acquisitionKey <- asText acquisitionKeyRaw >>= either (const Nothing) Just . mkRecordKey acquisitionVersion <- positive acquisitionVersionRaw"
                        , canonicalCodec
                        )
                    ,
                        ( "the hidden token's partial-application strictness"
                        , "withReverseRootSourceRecordsKernel admission = admission `seq` consumeReverseRootSourceAdmission admission eliminate"
                        , eliminator
                        )
                    ,
                        ( "the opaque strict source admission consumer"
                        , "{-# OPAQUE consumeReverseRootSourceAdmission #-} consumeReverseRootSourceAdmission admission result = case consumeAcquisitionJournalAdmissionKernel admission of () -> result"
                        , eliminator
                        )
                    ,
                        ( "the exact source verb and phase check"
                        , "projectVerbName verb == projectVerbName ProjectUp , lifecyclePhaseName phase == lifecyclePhaseName Teardown"
                        , eliminator
                        )
                    ]
                assertAbsent "an Up reverse-root constructor" "ReverseRootUp" sealedSchema
                assertAbsent "an Up phantom in the reverse-root schema" "VerbUp" sealedSchema
                SourceGuard.countHaskellIdentifier "compareAndSwapProtectedRecord" codec @?= 0
                SourceGuard.countHaskellIdentifier "compareAndDeleteProtectedRecord" codec @?= 0
                SourceGuard.countHaskellIdentifier "withReverseRootSourceRecordsKernel" modeSource @?= 2
                (\expectedCounts -> [(name, SourceGuard.countHaskellIdentifier name protocolSource) | (name, _) <- expectedCounts] @?= expectedCounts)
                    [ ("ReverseRootDownPending", 3)
                    , ("ReverseRootDestroyPending", 3)
                    , ("ReverseRootDownCommitted", 5)
                    , ("ReverseRootDestroyCommitted", 4)
                    , ("ReverseRootDownTerminal", 10)
                    , ("ReverseRootDestroyTerminal", 4)
                    , ("encodeReverseRootIntent", 8)
                    , ("decodeReverseRootIntent", 16)
                    , ("reverseRootIntentKey", 13)
                    , ("reverseRootIntentKeyForName", 6)
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name modeSource @?= 0)
                    [ "withReauthorizedBoundPlanSnapshotKernel"
                    , "advanceReverseRootIntent"
                    ]
                mapM_
                    (\source -> SourceGuard.countHaskellIdentifier "unsafeCoerce" source @?= 0)
                    [modeSource, sessionSource, snapshotSource]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "ReverseRootIntent" publicExports @?= []
                modulesExporting "AcquisitionJournalAdmission" publicExports @?= []
                sources <- readProductionSources packageRoot
                let intentOwners =
                        [ moduleName
                        | (moduleName, _path, source) <- sources
                        , SourceGuard.countHaskellTokenSequence
                            ["data", "ReverseRootIntent", "projectId", "sourceBrokerGeneration", "verb", "where"]
                            source
                            == 1
                        ]
                    admissionOwners =
                        [ moduleName
                        | (moduleName, _path, source) <- sources
                        , SourceGuard.countHaskellTokenSequence
                            ["data", "AcquisitionJournalAdmission"]
                            source
                            == 1
                        ]
                    eliminatorSites =
                        [ moduleName
                        | (moduleName, _path, source) <- sources
                        , SourceGuard.countHaskellIdentifier
                            "withReverseRootSourceRecordsKernel"
                            source
                            > 0
                        ]
                    freshBrokerSites =
                        [ moduleName
                        | (moduleName, _path, source) <- sources
                        , SourceGuard.countHaskellIdentifier "withFreshBrokerEpochKernel" source > 0
                        ]
                    reverseKeyLiteralSites =
                        [ moduleName
                        | (moduleName, _path, source) <- sources
                        , "reverse-root." `Text.isInfixOf` Text.pack source
                        ]
                intentOwners @?= ["HostBootstrap.Lifecycle.ReverseRootIntent"]
                admissionOwners @?= ["HostBootstrap.Lifecycle.Plan"]
                eliminatorSites
                    @?= [ "HostBootstrap.Lifecycle.Mode"
                        , "HostBootstrap.Lifecycle.Session"
                        ]
                -- The private test seam forwards the existing allocator and
                -- reifier; it introduces no production allocation owner.
                filter (/= "HostBootstrap.Authority.Testing") freshBrokerSites
                    @?= [ "HostBootstrap.Authority.Kernel"
                        , "HostBootstrap.Lifecycle.Mode"
                        ]
                authorityTesting <-
                    maybe
                        (assertFailure "the private authority fixture source is missing")
                        pure
                        (lookup "HostBootstrap.Authority.Testing" [(name, body) | (name, _, body) <- sources])
                fixtureExports <- requiredModuleExports "HostBootstrap.Authority.Testing" authorityTesting
                fixtureImports <-
                    maybe
                        (assertFailure "the authority fixture must explicitly import the kernel")
                        pure
                        (SourceGuard.moduleImportTokens "HostBootstrap.Authority.Kernel" authorityTesting)
                fixtureImports @?= fixtureExports
                filter (== "withFreshBrokerEpochKernel") fixtureExports @?= ["withFreshBrokerEpochKernel"]
                filter (== "withFreshBrokerEpochKernel") fixtureImports @?= ["withFreshBrokerEpochKernel"]
                SourceGuard.countHaskellIdentifier "withFreshBrokerEpochKernel" authorityTesting @?= 2
                filter (== "withReifiedAllocatedBrokerEpochKernel") fixtureExports @?= ["withReifiedAllocatedBrokerEpochKernel"]
                filter (== "withReifiedAllocatedBrokerEpochKernel") fixtureImports @?= ["withReifiedAllocatedBrokerEpochKernel"]
                SourceGuard.countHaskellIdentifier "withReifiedAllocatedBrokerEpochKernel" authorityTesting @?= 2
                -- The whole module is one explicit export list and one matching
                -- import, so it contains no allocation call or forwarding body.
                SourceGuard.haskellTokens authorityTesting
                    @?= SourceGuard.haskellTokens "module HostBootstrap.Authority.Testing ("
                        <> fixtureExports
                        <> SourceGuard.haskellTokens ") where import HostBootstrap.Authority.Kernel ("
                        <> fixtureImports
                        <> [")"]
                -- Mode chooses the intent key. The shared redo coordinator may
                -- validate that key in its closed finalization descriptor.
                filter (/= "HostBootstrap.Lifecycle.Transaction") reverseKeyLiteralSites
                    @?= ["HostBootstrap.Lifecycle.Mode"]
                Text.count "reverse-root." (Text.pack modeSource) @?= 1
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                assertAbsent
                    "a Mode.Testing private-intent seam"
                    "HostBootstrap.Lifecycle.Mode.Testing"
                    cabalSource
                assertAbsent
                    "a Mode.Internal private-intent seam"
                    "HostBootstrap.Lifecycle.Mode.Internal"
                    cabalSource
        , testCase "reverse-root resume/redo is strict, exact, one-sided, and Snapshot-only" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                modeSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Mode"
                transitionSource <-
                    requiredSourceSectionFrom
                        "reverse-root resume/redo transition"
                        "withResumedExistingBoundReverseRootKernel ::"
                        "data HarnessBoundRecovery projectId runId"
                        modeSource
                wrapperSource <-
                    requiredSourceSection
                        "strict reverse-root resume wrapper"
                        "withResumedExistingBoundReverseRootKernel ::"
                        "withExistingBoundReverseRootTransition ::"
                        transitionSource
                engineSource <-
                    requiredSourceSection
                        "private reverse-root transition engine"
                        "withExistingBoundReverseRootTransition ::"
                        "data HarnessBoundRecovery projectId runId"
                        modeSource
                pendingSource <-
                    requiredSourceSection
                        "reverse-root Pending transition"
                        "commitPending common encodeCommitted"
                        "finishCommitted"
                        engineSource
                promotionSource <-
                    requiredSourceSection
                        "terminal Down to Destroy admission"
                        "    promoteDown ::"
                        "    drive ::"
                        engineSource
                committedSource <-
                    requiredSourceSection
                        "reverse-root Committed convergence"
                        "        finishCommitted\n            common\n            target\n            nextModeVersion"
                        "    validateCommon ::"
                        engineSource
                commonSource <-
                    requiredSourceSection
                        "reverse-root common delivery validation"
                        "    validateCommon ::"
                        "    readSuffix ::"
                        engineSource
                receiptSource <-
                    requiredSourceSection
                        "reverse-session receipt verification"
                        "verifyReverseSessionReceipts ::"
                        "recordRootReverseSessionKernel ::"
                        modeSource
                suffixSource <-
                    requiredSourceSection
                        "reverse-root suffix classification and readback"
                        "    readSuffix ::"
                        "    requireText subject expected observed"
                        engineSource
                existingRootSource <-
                    requiredSourceSection
                        "existing root binding verifier"
                        "withExistingVerifiedRoot ::"
                        "traverseEither ::"
                        modeSource
                let wrapper = normalizeHaskellSource wrapperSource
                    engine = normalizeHaskellSource engineSource
                    pending = normalizeHaskellSource pendingSource
                    promotion = normalizeHaskellSource promotionSource
                    committed = normalizeHaskellSource committedSource
                    common = normalizeHaskellSource commonSource
                    receipt = normalizeHaskellSource receiptSource
                    suffix = normalizeHaskellSource suffixSource
                    existingRoot = normalizeHaskellSource existingRootSource
                mapM_
                    (\(label, fragment, source) -> assertContains label fragment source)
                    [
                        ( "the hidden token is the first resume argument"
                        , "ExistingBoundSnapshotAdmission -> ProtectedStore -> InstalledProjectIdentity projectId -> ProjectVerb verb ->"
                        , wrapper
                        )
                    ,
                        ( "the resume partial-application boundary is opaque"
                        , "{-# OPAQUE withResumedExistingBoundReverseRootKernel #-}"
                        , wrapper
                        )
                    ,
                        ( "the hidden token is forced before the remaining lambda"
                        , "withResumedExistingBoundReverseRootKernel admission = case consumeExistingBoundSnapshotAdmissionKernel admission of () -> \\store project verb use ->"
                        , wrapper
                        )
                    ,
                        ( "absence has one fixed generic refusal"
                        , "withExistingBoundReverseRootTransition store project verb (\\_ _ _ -> pure (Left ModeReverseRootInProgress)) use"
                        , wrapper
                        )
                    ,
                        ( "only Down and Destroy enter the shared transition"
                        , "ProjectUp -> pure (Left (ModeWrongRecoveryScope \"reverse root\" \"up\")) ProjectDown -> transition ProjectDestroy -> transition"
                        , engine
                        )
                    ,
                        ( "the requested verb drives exact canonical intent decoding"
                        , "decodeReverseRootIntent verb (protectedRecordBytes retained)"
                        , engine
                        )
                    ,
                        ( "Down recognizes only Destroy as the opposite intent and a settled Destroy as terminal"
                        , "ProjectDown -> case decodeReverseRootIntent ProjectDestroy bytes of Just ReverseRootDestroyTerminal{} -> Just True Just _ -> Just False Nothing -> Nothing"
                        , engine
                        )
                    ,
                        ( "Destroy recognizes only Down as the opposite intent"
                        , "ProjectDestroy -> False <$ decodeReverseRootIntent ProjectDown bytes"
                        , engine
                        )
                    ,
                        ( "an opposite in-flight intent is refused, a settled Destroy is terminal for Down, and anything else is malformed"
                        , "Just True -> pure (Left ModeReverseRootTerminal) Just False -> pure (Left ModeReverseRootInProgress) Nothing -> pure (Left (ModeMalformedRecord (recordKeyText intentKey)))"
                        , engine
                        )
                    ,
                        ( "the Pending intent has its exact verb-specific durable version"
                        , "not (reverseRootPhaseVersion verb 1 pendingVersion)"
                        , pending
                        )
                    ,
                        ( "the mode predecessor refuses version exhaustion"
                        , "oldModeVersion == maxBound"
                        , pending
                        )
                    ,
                        ( "the lease predecessor refuses version exhaustion"
                        , "oldLeaseVersion == maxBound"
                        , pending
                        )
                    ,
                        ( "the broker allocator is the direct protected kernel"
                        , "withFreshBrokerEpochKernel session project"
                        , pending
                        )
                    ,
                        ( "Pending publishes Committed only from its retained version"
                        , "compareAndSwapProtectedRecord session intentKey (ExpectVersion (protectedRecordVersion intentRecord)) bytes"
                        , pending
                        )
                    ,
                        ( "the committed descriptor is strictly read back"
                        , "readback <- exactWordRecord session intentKey (pendingVersion + 1) bytes"
                        , pending
                        )
                    ,
                        ( "Committed refuses a non-successor target before reification"
                        , "target <= source = mismatchIO \"committed broker generation\" \"greater than source\" (showWord target)"
                        , committed
                        )
                    ,
                        ( "only the committed target enters direct reification"
                        , "withReifiedAllocatedBrokerEpochKernel session project target"
                        , committed
                        )
                    ,
                        ( "old mode and old lease write mode first"
                        , "Right (False, False, modeRecord, leaseRecord) -> do modeWritten <- writeSuffix session (modeKey project) modeRecord nextModeVersion nextModeBytes"
                        , committed
                        )
                    ,
                        ( "new mode and old lease write only the lease"
                        , "Right (True, False, _, leaseRecord) -> do leaseWritten <- writeSuffix session"
                        , committed
                        )
                    ,
                        ( "new mode and new lease verify without a suffix write"
                        , "Right (True, True, _, _) -> deliver verified canonical epoch"
                        , committed
                        )
                    ,
                        ( "old mode and new lease are impossible"
                        , "Right (False, True, _, _) -> mismatchIO \"reverse-root suffix\" \"mode before lease\" \"old mode/new lease\""
                        , committed
                        )
                    ,
                        ( "suffix classification accepts only exact old bytes"
                        , "version == oldVersion && bytes == oldBytes = Right False"
                        , suffix
                        )
                    ,
                        ( "suffix classification accepts only exact new bytes"
                        , "version == newVersion && bytes == newBytes = Right True"
                        , suffix
                        )
                    ,
                        ( "every other suffix row conflicts"
                        , "otherwise = mismatch (\"reverse-root \" <> subject) \"exact old or new row\" \"different\""
                        , suffix
                        )
                    ,
                        ( "exact durable readback compares version and bytes"
                        , "recordVersionWord (protectedRecordVersion record) == expectedVersion , protectedRecordBytes record == expectedBytes"
                        , suffix
                        )
                    ,
                        ( "the target root uses the existing binding verifier"
                        , "withExistingVerifiedRootInvocationKernel scope session project operator epoch verb"
                        , existingRoot
                        )
                    ,
                        ( "the target callback gets one locally bound snapshot identity"
                        , "withPersistedBoundPlanSnapshotKernel canonical $ \\bound binding -> use verb root"
                        , committed
                        )
                    ,
                        ( "the target callback receives a recovered Production profile"
                        , "RecoveredProductionLifecycleProfile (ProductionRunIdentity productionRunKey) projectName storeIdentity revision spec plan config canonicalBytes epoch NormalRevision"
                        , committed
                        )
                    ]
                assertAbsent "the fixed absence refusal projects no raw key" "recordKeyText" wrapper
                assertFragmentsInOrder
                    "terminal Down verifies its exact authority before publishing following Destroy"
                    [ "ReverseRootDownTerminal common target modeVersion modeBytes leaseVersion leaseBytes"
                    , "recordVersionWord (protectedRecordVersion retained) == 3"
                    , "verifyAllSessionsClosed session plan"
                    , "validateCommon session location nextCommon"
                    , "exactWordRecord session key modeVersion modeBytes"
                    , "exactWordRecord session (leaseLocationLeaseKey location) leaseVersion leaseBytes"
                    , "requireBytes \"terminal Down mode\" (encodeMode WireProduction target) modeBytes"
                    , "requireBytes \"terminal Down lease\" (encodeLease (LeaseBound target spec plan)) leaseBytes"
                    , "if target > source then Right () else mismatch \"terminal Down epoch\" \"greater than source\" (showWord target)"
                    , "Right () | ProjectDown <- verb -> pure (Left ModeReverseRootTerminal)"
                    , "Right () | ProjectDestroy <- verb"
                    , "ReverseRootDestroyPending nextCommon"
                    , "compareAndSwapProtectedRecord session intentKey (ExpectVersion (protectedRecordVersion retained)) bytes"
                    , "exactWordRecord session intentKey 4 bytes"
                    ]
                    promotion
                SourceGuard.countHaskellIdentifier "compareAndDeleteProtectedRecord" promotionSource @?= 0
                mapM_
                    (\(label, fragment) -> assertContains label fragment engine)
                    [
                        ( "the promotion fallback refuses any other opposite or non-terminal row"
                        , "_ -> case oppositeIntent (protectedRecordBytes retained) of"
                        )
                    ,
                        ( "terminal Destroy admits only version 3 or 6"
                        , "not (reverseRootPhaseVersion ProjectDestroy 3 (recordVersionWord (protectedRecordVersion intentRecord))) = mismatchIO \"terminal Destroy version\" \"3 or 6\""
                        )
                    ,
                        ( "terminal Destroy refuses an exhausted lease version"
                        , "leaseVersion == maxBound = mismatchIO \"terminal lease version\" \"below maxBound\" \"maxBound\""
                        )
                    ,
                        ( "terminal Destroy requires a closed journal, closed lease, and absent mode"
                        , "isNothing held && state == ClosedProject && target > source"
                        )
                    ]
                -- The Committed section opens at finishCommitted's definition, so its
                -- ordering check reads its own guard, not commitAllocated's Pending one.
                SourceGuard.countHaskellIdentifier "commitAllocated" committedSource @?= 0
                assertFragmentsInOrder
                    "Pending validates exact source and predecessors before allocation and commit"
                    [ "validateCommon session location common"
                    , "exactWordRecord session key oldModeVersion oldModeBytes"
                    , "exactWordRecord session (leaseLocationLeaseKey location) oldLeaseVersion oldLeaseBytes"
                    , "withFreshBrokerEpochKernel session project"
                    , "target <= source"
                    , "compareAndSwapProtectedRecord session intentKey"
                    ]
                    pending
                assertFragmentsInOrder
                    "Committed validates before target reification, suffix convergence, and delivery"
                    [ "target <= source"
                    , "validateCommon session location common"
                    , "withReifiedAllocatedBrokerEpochKernel session project target"
                    , "suffix <- readSuffix"
                    , "case suffix of"
                    , "hasOpen && not (modeDone && leaseDone)"
                    ]
                    committed
                assertFragmentsInOrder
                    "old/old convergence writes mode before lease and delivery"
                    [ "Right (False, False, modeRecord, leaseRecord)"
                    , "modeWritten <- writeSuffix"
                    , "leaseWritten <- writeSuffix"
                    , "Right () -> deliver verified canonical epoch"
                    ]
                    committed
                assertFragmentsInOrder
                    "every delivery uses fresh exact source and snapshot evidence"
                    [ "readInvocationDispositionAt session"
                    , "readOpenRevisionKindForKey session"
                    , "exactWordRecord session acquisitionKey acquisitionVersion acquisitionBytes"
                    , "exactWordRecord session cursorKey cursorVersion cursorBytes"
                    , "readVerifiedPlanSnapshotAt session"
                    , "Right InvocationOpen"
                    , "Right NormalRevision"
                    , "admitPersistedCanonicalPlanSnapshotKernel"
                    , "withVerifiedReverseSessionReceipts session projectName storeIdentity plan source sessions allowedTargets"
                    , "verifyAllSessionsClosed session plan"
                    , "requireText \"closed-session plan\" plan"
                    , "useCommon verified canonical False"
                    , "manifestSessionGeneration"
                    , "useCommon verified canonical True"
                    ]
                    common
                assertFragmentsInOrder
                    "session admission verifies the source count and exact continuation receipts"
                    [ "withVerifiedRecoveredSessionGenerationsKernel session project store plan source allowed"
                    , "verifyRootSourceCommitment session project store plan source expectedSource manifest"
                    , "traverse verifyMember (manifestSessions manifest)"
                    , "readProtectedRecord session key"
                    , "recordVersionWord (protectedRecordVersion record) == 1"
                    , "Right receiptOperation == recordName (recordNameIdentity receiptOperation)"
                    , "manifestSessionOperations member"
                    , "protectedRecordBytes record == encodeFields"
                    ]
                    receipt
                assertFragmentsInOrder
                    "intent, mode, and lease readback precede the target closure"
                    [ "intentRead <- exactWordRecord session intentKey (recordVersionWord (protectedRecordVersion retainedIntent))"
                    , "modeRead <- withRecordKey"
                    , "leaseRead <- exactWordRecord"
                    , "case (intentRead, modeRead, leaseRead) of"
                    , "verifyOsPrincipal session"
                    , "verifyRootOutcomeRecovery session plan target"
                    , "settleAndAdmit session epoch plan"
                    , "verifyReverseSessionReceipts session projectName storeIdentity plan source sourceSessions"
                    , "verifyAllSessionsClosed session plan"
                    , "withExistingVerifiedRoot ProductionRootScope"
                    , "withPersistedBoundPlanSnapshotKernel canonical"
                    , "use verb root"
                    ]
                    committed
                assertFragmentsInOrder
                    "the protected entry returns the callback before it is run"
                    [ "prepared <- runProtected store"
                    , "Right deliver -> Right <$> deliver"
                    ]
                    engine
                SourceGuard.countHaskellIdentifier "validateCommon" engineSource @?= 6
                SourceGuard.countHaskellIdentifier "withFreshBrokerEpochKernel" engineSource @?= 1
                SourceGuard.countHaskellIdentifier "withReifiedAllocatedBrokerEpochKernel" engineSource @?= 1
                SourceGuard.countHaskellIdentifier "withExistingVerifiedRoot" engineSource @?= 1
                SourceGuard.countHaskellIdentifier "withExistingBoundReverseRootTransition" modeSource @?= 4
                SourceGuard.countHaskellIdentifier "resumeExistingBoundReverseRootKernel" modeSource @?= 0
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name transitionSource @?= 0)
                    [ "ExpectAbsent"
                    , "withFreshEpoch"
                    , "withRecordedEpoch"
                    , "withReifiedRunId"
                    , "withVerifiedRoot"
                    , "withReverseRootSourceRecordsKernel"
                    , "withRunLiveness"
                    , "ProjectPlan"
                    , "AcquisitionJournal"
                    , "LifecycleCursor"
                    , "InvocationReservation"
                    , "LifecycleEntry"
                    , "unsafeCoerce"
                    , "normalize"
                    , "error"
                    , "undefined"
                    , "fromJust"
                    , "head"
                    , "tail"
                    , "init"
                    , "last"
                    , "data"
                    , "newtype"
                    , "type"
                    ]
                SourceGuard.countHaskellTokenSequence ["!!"] transitionSource @?= 0
                sources <- readProductionSources packageRoot
                let resumeKernelSites =
                        [ (moduleName, count)
                        | (moduleName, _path, source) <- sources
                        , let count =
                                SourceGuard.countHaskellIdentifier
                                    "withResumedExistingBoundReverseRootKernel"
                                    source
                        , count > 0
                        ]
                resumeKernelSites
                    @?= [ ("HostBootstrap.Lifecycle.Mode", 4)
                        , ("HostBootstrap.ProjectPlan.Snapshot", 2)
                        ]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "withResumedExistingBoundReverseRootKernel" publicExports
                    @?= ["HostBootstrap.Lifecycle.Mode"]
                modulesExporting "resumeExistingBoundReverseRootKernel" publicExports @?= []
                modulesExporting "withExistingBoundReverseRootTransition" publicExports @?= []
        , testCase "reverse-root fresh admission is strict, exact, sole, and Snapshot-only" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                modeSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Mode"
                freshSignatureSource <-
                    requiredSourceSection
                        "fresh reverse-root joint signature"
                        "withFreshExistingBoundReverseRootKernel ::"
                        "{-# OPAQUE withFreshExistingBoundReverseRootKernel #-}"
                        modeSource
                freshSource <-
                    requiredSourceSection
                        "fresh reverse-root admission"
                        "withFreshExistingBoundReverseRootKernel ::"
                        "withResumedExistingBoundReverseRootKernel ::"
                        modeSource
                engineSource <-
                    requiredSourceSection
                        "shared reverse-root transition engine"
                        "withExistingBoundReverseRootTransition ::"
                        "data HarnessBoundRecovery projectId runId"
                        modeSource
                liveSourceSection <-
                    requiredSourceSection
                        "fresh reverse-root live source validation"
                        "validateLiveSource profile rootFrameName sourceRecords = do"
                        "                            validateLiveRows\n                                acquisitionCurrent"
                        freshSource
                liveRowsSection <-
                    requiredSourceSection
                        "fresh reverse-root durable row validation"
                        "                            validateLiveRows\n                                acquisitionCurrent"
                        "publishPending profile"
                        freshSource
                pendingSection <-
                    requiredSourceSection
                        "fresh reverse-root Pending publication"
                        "publishPending profile rootFrameName sourceRecords proof modeRecord leaseRecord = do"
                        "exactSourceRecord key version bytes = do"
                        freshSource
                let signature = normalizeHaskellSource freshSignatureSource
                    fresh = normalizeHaskellSource freshSource
                    engine = normalizeHaskellSource engineSource
                    liveSource = normalizeHaskellSource liveSourceSection
                    liveRows = normalizeHaskellSource liveRowsSection
                    pending = normalizeHaskellSource pendingSection
                assertFragmentsInOrder
                    "the fresh wrapper jointly retains the exact source package"
                    [ "ExistingBoundSnapshotAdmission ->"
                    , "ProtectedStore ->"
                    , "InstalledProjectIdentity projectId ->"
                    , "ProjectVerb verb ->"
                    , "RootInvocationAuthority (Production projectId) sourceBrokerGeneration VerbUp ->"
                    , "ProjectModeLease projectId ProductionMode sourceBrokerGeneration ->"
                    , "BoundRunLease (Production projectId) sourceSpecDigest sourcePlanDigest sourceBrokerGeneration ->"
                    , "VerifiedPlanSnapshot (Production projectId) sourceSpecDigest sourcePlanDigest ->"
                    , "BoundPlanSnapshot (Production projectId) sourceSpecDigest sourcePlanDigest sourcePlanId ->"
                    , "PlanDigestBinding (Production projectId) sourceSpecDigest sourcePlanDigest sourcePlanId ->"
                    , "BoundInvocationRecovery (Production projectId) sourceSpecDigest sourcePlanDigest sourcePlanId sourceBrokerGeneration ->"
                    , "ProjectPlan (Production projectId) sourceSpecDigest sourcePlanId configId cfg ->"
                    , "ValidatedLifecycleContext (Production projectId) sourceSpecDigest sourcePlanId configId frame ->"
                    , "AcquisitionJournal (Production projectId) sourcePlanId sourceBrokerGeneration ->"
                    , "LifecycleCursor (Production projectId) sourcePlanId frame sourceBrokerGeneration VerbUp TeardownPhase ->"
                    ]
                    signature
                assertFragmentsInOrder
                    "the fresh wrapper preserves one jointly indexed target callback"
                    [ "LifecycleCursor (Production projectId) sourcePlanId frame sourceBrokerGeneration VerbUp TeardownPhase ->"
                    , "ProjectVerb verb ->"
                    , "RootInvocationAuthority (Production projectId) targetBrokerGeneration verb ->"
                    , "ProjectModeLease projectId ProductionMode targetBrokerGeneration ->"
                    , "BoundRunLease (Production projectId) targetSpecDigest targetPlanDigest targetBrokerGeneration ->"
                    , "VerifiedPlanSnapshot (Production projectId) targetSpecDigest targetPlanDigest ->"
                    , "BoundPlanSnapshot (Production projectId) targetSpecDigest targetPlanDigest targetPlanId ->"
                    , "PlanDigestBinding (Production projectId) targetSpecDigest targetPlanDigest targetPlanId ->"
                    , "RecoveredProductionLifecycleProfile projectId targetSpecDigest targetPlanDigest targetPlanId targetBrokerGeneration ->"
                    , "IO result ) -> IO (Either ModeError result)"
                    ]
                    signature
                mapM_
                    (\(label, fragment, source) -> assertContains label fragment source)
                    [
                        ( "the fresh partial-application boundary is opaque"
                        , "{-# OPAQUE withFreshExistingBoundReverseRootKernel #-}"
                        , fresh
                        )
                    ,
                        ( "the hidden token is forced before the remaining lambda"
                        , "withFreshExistingBoundReverseRootKernel admission = case consumeExistingBoundSnapshotAdmissionKernel admission of () -> \\store project verb sourceRoot sourceMode sourceBound sourceVerified sourceBoundSnapshot sourceBinding sourceRecovery sourcePlan lifecycleContext sourceJournal sourceCursor use ->"
                        , fresh
                        )
                    ,
                        ( "the fresh wrapper supplies the private absent hook"
                        , "withExistingBoundReverseRootTransition store project verb ( \\session location intentKey -> admitFresh session location intentKey encodePending ) use"
                        , fresh
                        )
                    ,
                        ( "the complete seven-value source is validated together"
                        , "validateRecoveredProductionLifecycleProfile sourceRoot sourceMode sourceBound sourceVerified sourceBoundSnapshot sourceBinding sourceRecovery"
                        , fresh
                        )
                    ,
                        ( "only a Normal source revision continues"
                        , "recoveredProductionProfileRevisionKind profile of NormalRevision -> admitRootContext profile"
                        , fresh
                        )
                    ,
                        ( "the supplied lifecycle context is root-refined"
                        , "withValidatedRootLifecycleContext lifecycleContext"
                        , fresh
                        )
                    ,
                        ( "the root frame is taken from the refined context"
                        , "projectFrameId rootFrame"
                        , fresh
                        )
                    ,
                        ( "the refined root frame equals the source cursor frame"
                        , "requireText \"context frame\" rootFrameName (lifecycleCursorFrame sourceCursor)"
                        , fresh
                        )
                    ,
                        ( "the reconstructed plan retains the exact profile epoch"
                        , "requireWord \"plan broker generation\" (brokerEpochWord sourceEpoch) (projectPlanProfileEpochKernel sourcePlan)"
                        , fresh
                        )
                    ,
                        ( "the reconstructed plan retains the exact canonical bytes"
                        , "requireBytes \"plan canonical bytes\" canonicalBytes (canonicalPlanSnapshotBytes planCanonical)"
                        , fresh
                        )
                    ,
                        ( "the bound lease is joined to the supplied journal"
                        , "validateBoundRunLeaseAcquisitionJournal (rootAuthorityVerb sourceRoot) sourceBound sourceJournal"
                        , fresh
                        )
                    ,
                        ( "the Session eliminator supplies only exact source coordinates"
                        , "withReverseRootSourceRecordsKernel acquisitionJournalAdmissionKernel sourceJournal sourceCursor (,,,,,)"
                        , fresh
                        )
                    ,
                        ( "the current cursor is revalidated in the protected entry"
                        , "validateCurrentLifecycleCursor session sourceCursor"
                        , liveSource
                        )
                    ,
                        ( "the exact acquisition record is raw-compared"
                        , "acquisitionCurrent <- exactSourceRecord acquisitionKey acquisitionVersion acquisitionBytes"
                        , liveSource
                        )
                    ,
                        ( "the exact cursor record is raw-compared"
                        , "cursorCurrentRecord <- exactSourceRecord cursorKey cursorVersion cursorBytes"
                        , liveSource
                        )
                    ,
                        ( "the source mode is read in the same entry"
                        , "modeCurrent <- requiredRecord (modeKey project)"
                        , liveSource
                        )
                    ,
                        ( "the source lease is read in the same entry"
                        , "leaseCurrent <- requiredRecord (Right (leaseLocationLeaseKey location))"
                        , liveSource
                        )
                    ,
                        ( "the source snapshot is reread in the same entry"
                        , "snapshotCurrent <- readVerifiedPlanSnapshotAt session"
                        , liveSource
                        )
                    ,
                        ( "the source invocation disposition is reread"
                        , "dispositionCurrent <- readInvocationDispositionAt session"
                        , liveSource
                        )
                    ,
                        ( "the source revision kind is reread"
                        , "revisionCurrent <- readOpenRevisionKindForKey session project productionRunKey"
                        , liveSource
                        )
                    ,
                        ( "the mode predecessor must have a successor version"
                        , "requireBelowMax \"mode record version\" (recordVersionWord (protectedRecordVersion modeRecord))"
                        , liveRows
                        )
                    ,
                        ( "the lease predecessor must have a successor version"
                        , "requireBelowMax \"lease record version\" (recordVersionWord (protectedRecordVersion leaseRecord))"
                        , liveRows
                        )
                    ,
                        ( "only an Open invocation is admitted"
                        , "Right InvocationOpen -> Right ()"
                        , liveRows
                        )
                    ,
                        ( "only a Normal durable revision is admitted"
                        , "Right NormalRevision -> Right ()"
                        , liveRows
                        )
                    ,
                        ( "Pending records the exact closed-session count"
                        , "fromIntegral (allSessionsClosedCount proof)"
                        , pending
                        )
                    ,
                        ( "Pending is the sole absent compare-and-swap"
                        , "compareAndSwapProtectedRecord session intentKey ExpectAbsent pendingBytes"
                        , pending
                        )
                    ,
                        ( "Pending requires its canonical initial version"
                        , "recordVersionWord version /= 1"
                        , pending
                        )
                    ,
                        ( "Pending is strictly read back at version one"
                        , "recordVersionWord (protectedRecordVersion record) == 1 , protectedRecordBytes record == pendingBytes"
                        , pending
                        )
                    ,
                        ( "the shared engine calls the absent hook under its protected entry"
                        , "prepared <- runProtected store $ \\session -> do"
                        , engine
                        )
                    ,
                        ( "only observed absence invokes the supplied hook"
                        , "record <- maybe (admit session location intentKey) (pure . Right) current"
                        , engine
                        )
                    ]
                assertFragmentsInOrder
                    "fresh durable rows are classified before root reauthorization and Pending"
                    [ "acquisitionCurrent <- exactSourceRecord"
                    , "cursorCurrentRecord <- exactSourceRecord"
                    , "modeCurrent <- requiredRecord"
                    , "leaseCurrent <- requiredRecord"
                    , "snapshotCurrent <- readVerifiedPlanSnapshotAt"
                    , "dispositionCurrent <- readInvocationDispositionAt"
                    , "revisionCurrent <- readOpenRevisionKindForKey"
                    , "case validateLiveRows"
                    , "Right (modeRecord, leaseRecord) -> do"
                    , "operator <- verifyOsPrincipal session"
                    , "withExistingVerifiedRoot ProductionRootScope"
                    , "(projectModeLeaseEpoch sourceMode) ProjectUp"
                    , "sourceGenerations <- verifySourceSessionGenerations session"
                    , "recovered <- case sourceGenerations of"
                    , "Right () -> settleAndAdmit session"
                    , "closed <- case recovered of"
                    , "verifyAllSessionsClosed session"
                    , "publishPending profile rootFrameName sourceRecords proof modeRecord leaseRecord"
                    ]
                    liveSource
                assertFragmentsInOrder
                    "Pending is encoded, published, version-checked, and read back before handoff"
                    [ "pendingBytes = encodePending common"
                    , "compareAndSwapProtectedRecord session intentKey ExpectAbsent pendingBytes"
                    , "recordVersionWord version /= 1"
                    , "observed <- readProtectedRecord session intentKey"
                    , "recordVersionWord (protectedRecordVersion record) == 1"
                    , "protectedRecordBytes record == pendingBytes"
                    ]
                    pending
                SourceGuard.countHaskellIdentifier
                    "validateRecoveredProductionLifecycleProfile"
                    freshSource
                    @?= 1
                SourceGuard.countHaskellIdentifier "withExistingBoundReverseRootTransition" freshSource
                    @?= 1
                SourceGuard.countHaskellIdentifier "withExistingBoundReverseRootTransition" modeSource
                    @?= 4
                SourceGuard.countHaskellIdentifier "ExpectAbsent" freshSource @?= 1
                SourceGuard.countHaskellIdentifier "ExpectVersion" freshSource @?= 1
                SourceGuard.countHaskellIdentifier "compareAndDeleteProtectedRecord" freshSource @?= 0
                SourceGuard.countHaskellIdentifier "compareAndSwapProtectedRecord" freshSource @?= 2
                SourceGuard.countHaskellIdentifier "requireBelowMax" freshSource @?= 3
                SourceGuard.countHaskellIdentifier "maxBound" freshSource @?= 1
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name freshSource @?= 0)
                    [ "withFreshBrokerEpochKernel"
                    , "withFreshEpoch"
                    , "withRecordedEpoch"
                    , "withReifiedAllocatedBrokerEpochKernel"
                    , "withReifiedBrokerEpochKernel"
                    , "withVerifiedRoot"
                    , "withRunLiveness"
                    , "InvocationReservation"
                    , "LifecycleEntry"
                    , "unsafeCoerce"
                    , "normalize"
                    , "error"
                    , "undefined"
                    , "fromJust"
                    , "head"
                    , "tail"
                    , "init"
                    , "last"
                    , "data"
                    , "newtype"
                    , "type"
                    ]
                SourceGuard.countHaskellTokenSequence ["!!"] freshSource @?= 0
                sources <- readProductionSources packageRoot
                let freshKernelSites =
                        [ (moduleName, count)
                        | (moduleName, _path, source) <- sources
                        , let count =
                                SourceGuard.countHaskellIdentifier
                                    "withFreshExistingBoundReverseRootKernel"
                                    source
                        , count > 0
                        ]
                freshKernelSites
                    @?= [ ("HostBootstrap.Lifecycle.Mode", 4)
                        , ("HostBootstrap.ProjectPlan.Snapshot", 2)
                        ]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "withFreshExistingBoundReverseRootKernel" publicExports
                    @?= ["HostBootstrap.Lifecycle.Mode"]
        , testCase "reverse-root Snapshot selection is strict, liveness-scoped, and caller-sealed" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                snapshotSource <-
                    readModuleSource packageRoot "HostBootstrap.ProjectPlan.Snapshot"
                facadeSource <-
                    case dropThrough
                        "withReauthorizedBoundPlanSnapshotKernel ::"
                        (SourceGuard.stripHaskellComments snapshotSource) of
                        Nothing ->
                            assertFailure "the reverse-root Snapshot facade section is absent"
                                >> pure ""
                        Just section -> pure ("withReauthorizedBoundPlanSnapshotKernel ::" <> section)
                resumeBranch <-
                    requiredSourceSection
                        "reverse-root Snapshot resume branch"
                        "Left failure | failure == ModeReverseRootInProgress"
                        "Left failure ->"
                        facadeSource
                targetSignature <-
                    requiredSourceSection
                        "reverse-root Snapshot target callback"
                        "( forall targetBrokerGeneration targetSpecDigest targetPlanDigest targetPlanId."
                        "IO (Either SnapshotError result)"
                        facadeSource
                let facade = normalizeHaskellSource facadeSource
                mapM_
                    (\(label, fragment, source) -> assertContains label fragment source)
                    [
                        ( "the hidden token is the first facade argument"
                        , "withReauthorizedBoundPlanSnapshotKernel :: ExistingBoundSnapshotAdmission -> ProtectedStore -> InstalledProjectIdentity projectId -> ProjectVerb verb ->"
                        , facade
                        )
                    ,
                        ( "the operational partial-application boundary is opaque"
                        , "{-# OPAQUE withReauthorizedBoundPlanSnapshotKernel #-}"
                        , facade
                        )
                    ,
                        ( "the hidden token is forced before the remaining lambda"
                        , "withReauthorizedBoundPlanSnapshotKernel admission = case consumeExistingBoundSnapshotAdmissionKernel admission of () -> \\store project verb initialSource use ->"
                        , facade
                        )
                    ,
                        ( "the selector relays the same hidden admission"
                        , "withBoundPlanSnapshotKernel admission store project"
                        , facade
                        )
                    ,
                        ( "the terminal selector discards its close key"
                        , "(\\_closeKey -> pure (Left SnapshotReverseRootTerminal))"
                        , facade
                        )
                    ,
                        ( "only the Open callback invokes source reconstruction"
                        , "( \\root modeLease boundLease verified boundSnapshot binding recovery -> initialSource root modeLease boundLease verified boundSnapshot binding recovery"
                        , facade
                        )
                    ,
                        ( "fresh admission receives only the reconstructed source continuation"
                        , "( \\plan lifecycleContext journal cursor -> do transitioned <- withFreshExistingBoundReverseRootKernel admission store project verb root modeLease boundLease verified boundSnapshot binding recovery plan lifecycleContext journal cursor use pure (fromMode transitioned) )"
                        , facade
                        )
                    ,
                        ( "fromMode maps a terminal reverse root to its typed Snapshot outcome"
                        , "fromMode (Left ModeReverseRootTerminal) = Left SnapshotReverseRootTerminal"
                        , facade
                        )
                    ,
                        ( "InProgress or absent-mode selector failures resume, and a resume that finds no retained intent under an absent mode keeps the absent-mode failure"
                        , "case selected of Left failure | failure == ModeReverseRootInProgress || failure == ModeWrongMode \"production\" \"absent\" -> do resumed <- withResumedExistingBoundReverseRootKernel admission store project verb use pure $ case (failure, fromMode resumed) of (ModeWrongMode \"production\" \"absent\", Left (SnapshotVerificationError ModeReverseRootInProgress)) -> Left (SnapshotVerificationError failure) (_, outcome) -> outcome Left failure -> pure (Left (SnapshotVerificationError failure)) Right outcome -> pure outcome"
                        , facade
                        )
                    ,
                        ( "the sole liveness extent contains the complete selector"
                        , "held <- withRunLiveness store livenessName select"
                        , facade
                        )
                    ,
                        ( "liveness acquisition failure is classified truthfully"
                        , "Left failure -> Left (SnapshotLivenessFailure failure)"
                        , facade
                        )
                    ,
                        ( "live-peer contention is classified truthfully"
                        , "Right Nothing -> Left SnapshotLivenessContended"
                        , facade
                        )
                    ,
                        ( "the callback result is returned before liveness releases"
                        , "Right (Just outcome) -> outcome"
                        , facade
                        )
                    ,
                        ( "Up is refused without selecting the liveness action"
                        , "in case verb of ProjectUp -> pure ( Left ( SnapshotVerificationError (ModeWrongRecoveryScope \"reverse root\" \"up\") ) ) ProjectDown -> underLiveness ProjectDestroy -> underLiveness"
                        , facade
                        )
                    ]
                assertFragmentsInOrder
                    "fresh and resumed target callbacks remain inside the one liveness body"
                    [ "select = do"
                    , "withBoundPlanSnapshotKernel"
                    , "initialSource"
                    , "withFreshExistingBoundReverseRootKernel"
                    , "case selected of"
                    , "failure == ModeReverseRootInProgress || failure == ModeWrongMode \"production\" \"absent\""
                    , "withResumedExistingBoundReverseRootKernel"
                    , "underLiveness = case mkRecordName (installedProjectName project) of"
                    , "Left failure -> pure (Left (SnapshotLivenessFailure failure))"
                    , "Right livenessName -> do"
                    , "withRunLiveness store livenessName select"
                    , "in case verb of"
                    ]
                    facade
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name facadeSource @?= 1)
                    [ "consumeExistingBoundSnapshotAdmissionKernel"
                    , "withBoundPlanSnapshotKernel"
                    , "withFreshExistingBoundReverseRootKernel"
                    , "withResumedExistingBoundReverseRootKernel"
                    , "withRunLiveness"
                    ]
                -- Once as a resume trigger and once in the no-retained-intent mapping.
                SourceGuard.countHaskellIdentifier "ModeReverseRootInProgress" facadeSource @?= 2
                SourceGuard.countHaskellIdentifier "initialSource" facadeSource @?= 2
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name resumeBranch @?= 0)
                    [ "initialSource"
                    , "root"
                    , "modeLease"
                    , "boundLease"
                    , "verified"
                    , "boundSnapshot"
                    , "binding"
                    , "recovery"
                    , "plan"
                    , "lifecycleContext"
                    , "journal"
                    , "cursor"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name targetSignature @?= 0)
                    [ "ProjectPlan"
                    , "ValidatedLifecycleContext"
                    , "AcquisitionJournal"
                    , "LifecycleCursor"
                    , "InvocationReservation"
                    , "LifecycleEntry"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name facadeSource @?= 0)
                    [ "existingBoundSnapshotAdmissionKernel"
                    , "InvocationCloseKey"
                    , "invocationCloseKeyText"
                    , "recordKeyText"
                    , "runProtected"
                    , "withProtectedEntry"
                    , "readProtectedRecord"
                    , "decodeReverseRootIntent"
                    , "withFreshEpoch"
                    , "withRecordedEpoch"
                    , "compareAndSwapProtectedRecord"
                    , "compareAndDeleteProtectedRecord"
                    , "InvocationReservation"
                    , "LifecycleEntry"
                    , "unsafeCoerce"
                    , "error"
                    , "undefined"
                    , "data"
                    , "newtype"
                    , "type"
                    ]
                SourceGuard.countHaskellTokenSequence ["!!"] facadeSource @?= 0
                sources <- readProductionSources packageRoot
                let wrapperSites name =
                        [ (moduleName, count)
                        | (moduleName, _path, source) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name source
                        , count > 0
                        ]
                wrapperSites "withFreshExistingBoundReverseRootKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Mode", 4)
                        , ("HostBootstrap.ProjectPlan.Snapshot", 2)
                        ]
                wrapperSites "withResumedExistingBoundReverseRootKernel"
                    @?= [ ("HostBootstrap.Lifecycle.Mode", 4)
                        , ("HostBootstrap.ProjectPlan.Snapshot", 2)
                        ]
                wrapperSites "withReauthorizedBoundPlanSnapshotKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.ProjectPlan.Snapshot", 4)
                        ]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "withReauthorizedBoundPlanSnapshotKernel" publicExports
                    @?= ["HostBootstrap.ProjectPlan.Snapshot"]
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                assertAbsent
                    "a Snapshot.Testing reverse-root seam"
                    "HostBootstrap.ProjectPlan.Snapshot.Testing"
                    cabalSource
                assertAbsent
                    "a Snapshot.Internal reverse-root seam"
                    "HostBootstrap.ProjectPlan.Snapshot.Internal"
                    cabalSource
        , testCase "reverse-root entry sealing is hidden, target-derived, and phase-ordered" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                entrySource <-
                    readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                sessionSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Session"
                modeSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Mode"
                constructSource <-
                    readModuleSource packageRoot "HostBootstrap.ProjectPlan.Construct"
                reverseEntry <-
                    requiredSourceSection
                        "reverse-root lifecycle-entry producer"
                        "withRootProjectReverseLifecycleEntry ::"
                        "runRootProjectUpLifecycleEntry ::"
                        entrySource
                sourceCallback <-
                    requiredSourceSection
                        "reverse-root source callback"
                        "( \\sourceRoot sourceMode sourceLease sourceVerified sourceBound sourceBinding"
                        "( \\targetVerb targetRoot targetMode targetLease targetVerified targetBound"
                        reverseEntry
                targetCallback <-
                    requiredSourceSection
                        "reverse-root target callback"
                        "( \\targetVerb targetRoot targetMode targetLease targetVerified targetBound"
                        "pure $ case admitted of"
                        reverseEntry
                sealerSection <-
                    requiredSourceSection
                        "reverse-root catalog sealer"
                        "sealReverseRootEntry ::"
                        "withReverseRootCatalog ::"
                        reverseEntry
                targetCursorKernel <-
                    requiredSourceSection
                        "reverse-root target cursor kernel"
                        "withReverseRootTargetLifecycleCursorKernel ::"
                        "withLifecycleCursor ::"
                        sessionSource
                acquisitionGate <-
                    requiredSourceSection
                        "generic acquisition journal gate"
                        "withAcquisitionJournal ::"
                        "validateBoundRunLeaseAcquisitionJournal ::"
                        modeSource
                recoveredPlanGate <-
                    requiredSourceSection
                        "fixed-identity recovered Production plan gate"
                        "withRecoveredProductionProjectPlan ::"
                        "requireText :: Text -> Text -> Text -> Either PlanError ()"
                        constructSource
                constructorSection <-
                    requiredSourceSection
                        "closed lifecycle-entry constructors"
                        "data LifecycleEntry scope planId frame brokerGeneration verb where"
                        "type role LifecycleEntry nominal nominal nominal nominal nominal"
                        entrySource
                let entry = normalizeHaskellSource reverseEntry
                    source = normalizeHaskellSource sourceCallback
                    target = normalizeHaskellSource targetCallback
                    sealer = normalizeHaskellSource sealerSection
                    cursor = normalizeHaskellSource targetCursorKernel
                    acquisition = normalizeHaskellSource acquisitionGate
                    recovered = normalizeHaskellSource recoveredPlanGate
                    constructors = normalizeHaskellSource constructorSection
                mapM_
                    (\(label, fragment, body) -> assertContains label fragment body)
                    [
                        ( "the hidden producer owns the Snapshot admission token"
                        , "withReauthorizedBoundPlanSnapshotKernel existingBoundSnapshotAdmissionKernel store project verb"
                        , entry
                        )
                    ,
                        ( "the producer callback retains only fresh target indices"
                        , "( forall targetBroker targetPlanId targetFrame. LifecycleEntry (Production projectId) targetPlanId targetFrame targetBroker verb -> ( SubtreeSettled (Production projectId) targetPlanId targetFrame verb -> IO (Either String ()) ) -> IO (Either String ()) )"
                        , entry
                        )
                    ,
                        ( "the source callback reconstructs the exact Up lineage and bridges a retained failed Execute"
                        , "withAcquisitionJournalPhase journal $ \\seedPhase -> case seedPhase of Prepare -> do current <- withCurrentLifecycleCursor journal frame ProjectUp ( \\phase cursor -> case phase of Prepare -> sourcePhaseFailure \"prepare\" Execute -> do transitioned <- withTeardownLifecycleCursor cursor (continue sourcePlan lifecycleContext journal) pure (either sourceSessionFailure id transitioned) Teardown -> continue sourcePlan lifecycleContext journal cursor"
                        , source
                        )
                    ,
                        ( "the absent-only source refuses a mutated Execute seed"
                        , "Execute -> sourceSeedFailure \"execute\""
                        , source
                        )
                    ,
                        ( "the absent-only source refuses a mutated Teardown seed"
                        , "Teardown -> sourceSeedFailure \"teardown\""
                        , source
                        )
                    ,
                        ( "source seed refusal maps through the Snapshot error channel"
                        , "sourceSeedFailure = pure . sourceMismatch \"reverse-root source acquisition seed\" \"prepare\""
                        , entry
                        )
                    ,
                        ( "the target callback rebuilds from its recovered profile"
                        , "withRecoveredProductionProjectPlan targetProfile root targetVerified targetBound targetBinding targetConfig targetDrafts"
                        , target
                        )
                    ,
                        ( "the rebuilt target plan is checked at the callback epoch"
                        , "case validateReverseTargetPlanEpoch targetEpoch (projectPlanProfileEpochKernel targetPlan) of Left failure -> pure (Left failure) Right () -> do"
                        , target
                        )
                    ,
                        ( "the target journal is derived from the same target package"
                        , "withAcquisitionJournal targetRoot targetLease targetBound targetBinding targetPlan"
                        , target
                        )
                    ,
                        ( "the target cursor consumes the one hidden journal admission"
                        , "withReverseRootTargetLifecycleCursorKernel acquisitionJournalAdmissionKernel journal frame targetVerb"
                        , target
                        )
                    ,
                        ( "authorization consumes the callback-derived Teardown cursor and verified installed identity"
                        , "ProjectAuthority.authorizeRootProject targetRoot targetVerb targetVerified targetBound targetBinding targetLease targetPlan journal teardownCursor lifecycleContext project"
                        , target
                        )
                    ,
                        ( "the reverse target delegates sealing to the one catalog-admitting sealer"
                        , "Right authority -> sealReverseRootEntry targetSpec targetVerb targetRoot targetPlan targetCurrent lifecycleContext journal teardownCursor authority reauthorize ( \\entry -> withRecoveredReverseEntrySessions hostConfig selfRef store entry $ use entry"
                        , target
                        )
                    ,
                        ( "Down seals only the Down constructor before callback delivery"
                        , "ProjectDown -> withReverseRootCatalog finalized root plan current lifecycleContext $ \\catalog -> use ( RootDownLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog )"
                        , sealer
                        )
                    ,
                        ( "Destroy seals only the Destroy constructor before callback delivery"
                        , "ProjectDestroy -> withReverseRootCatalog finalized root plan current lifecycleContext $ \\catalog -> use ( RootDestroyLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog )"
                        , sealer
                        )
                    ,
                        ( "the target cursor admission is token-first and opaque"
                        , "{-# OPAQUE withReverseRootTargetLifecycleCursorKernel #-} withReverseRootTargetLifecycleCursorKernel admission = case consumeAcquisitionJournalAdmissionKernel admission of () -> \\journal@(AcquisitionJournal store validateLive _ sourceVersion _ seedPhase) frame verb use ->"
                        , cursor
                        )
                    ,
                        ( "Up is a total target refusal"
                        , "ProjectUp -> pure (Left (SessionCursorVerbMismatch \"down or destroy\" \"up\"))"
                        , cursor
                        )
                    ,
                        ( "the immutable target acquisition seed must remain Prepare"
                        , "advance = case seedPhase of Prepare | recordVersionWord sourceVersion == 1 -> case validateLifecycleCursorRequest journal frame verb of"
                        , cursor
                        )
                    ,
                        ( "a target acquisition seed with another record version is refused"
                        , "| otherwise -> refuseAcquisition \"record version\" \"1\" (showWord (recordVersionWord sourceVersion))"
                        , cursor
                        )
                    ,
                        ( "the target cursor checks its exact record version"
                        , "checkedVersion expected cursor = cursor <$ requireCursorBindingWord \"reverse root target cursor version\" expected (lifecycleCursorRecordVersion cursor)"
                        , cursor
                        )
                    ,
                        ( "an Execute acquisition seed is refused"
                        , "Execute -> refuseAcquisition \"seed phase\" \"prepare\" \"execute\""
                        , cursor
                        )
                    ,
                        ( "a Teardown acquisition seed is refused"
                        , "Teardown -> refuseAcquisition \"seed phase\" \"prepare\" \"teardown\""
                        , cursor
                        )
                    ,
                        ( "seed refusal maps to the exact lifecycle error"
                        , "refuseAcquisition field expected observed = pure (Left (SessionAcquisitionBindingMismatch field expected observed))"
                        , cursor
                        )
                    ,
                        ( "retained liveness is revalidated before the current cursor"
                        , "inLifecycleCursorEntry store $ \\session -> do live <- validateLive session case live of Left failure -> pure (Left failure) Right () -> do current <- openCurrentLifecycleCursorInEntry session Nothing journal frame verb"
                        , cursor
                        )
                    ,
                        ( "Prepare version one advances through Execute two before Teardown three"
                        , "Prepare -> case checkedVersion 1 cursor of Left failure -> pure (Left failure) Right prepareCursor -> do executed <- advanceLifecycleCursorInEntry session prepareCursor Execute case executed >>= checkedVersion 2 of Left failure -> pure (Left failure) Right executeCursor -> do teardown <- advanceLifecycleCursorInEntry session executeCursor Teardown pure (teardown >>= checkedVersion 3)"
                        , cursor
                        )
                    ,
                        ( "Execute version two advances only to Teardown three"
                        , "Execute -> case checkedVersion 2 cursor of Left failure -> pure (Left failure) Right executeCursor -> do teardown <- advanceLifecycleCursorInEntry session executeCursor Teardown pure (teardown >>= checkedVersion 3)"
                        , cursor
                        )
                    ,
                        ( "Teardown version three redelivers without another transition"
                        , "Teardown -> pure (checkedVersion 3 cursor)"
                        , cursor
                        )
                    ,
                        ( "the target callback runs only after the protected entry returns"
                        , "either (pure . Left) (fmap Right . use) terminal"
                        , cursor
                        )
                    ,
                        ( "the generic journal keeps root epoch equality"
                        , "requireWord \"root broker epoch\" epochWord (brokerEpochWord (rootAuthorityEpoch root))"
                        , acquisition
                        )
                    ,
                        ( "the generic journal keeps plan epoch equality"
                        , "requireWord \"plan broker epoch\" epochWord (projectPlanProfileEpochKernel plan)"
                        , acquisition
                        )
                    ,
                        ( "the live lease keeps the same target epoch"
                        , "requireWord \"live lease broker epoch\" epochWord liveEpoch"
                        , acquisition
                        )
                    ,
                        ( "the recovered plan verifies bound canonical bytes"
                        , "requireBytes \"bound snapshot canonical bytes\" profileBytes (boundPlanSnapshotBytes bound)"
                        , recovered
                        )
                    ,
                        ( "the recovered plan verifies candidate canonical bytes"
                        , "requireBytes \"candidate canonical bytes\" profileBytes (stablePlanSnapshotBytes snapshot)"
                        , recovered
                        )
                    ,
                        ( "the recovered plan verifies the candidate digest"
                        , "requireText \"candidate plan digest\" profilePlan (stablePlanSnapshotDigest snapshot)"
                        , recovered
                        )
                    ,
                        ( "the Down entry has a Teardown cursor and authority"
                        , "RootDownLifecycleEntry :: RootInvocationAuthority scope brokerGeneration VerbDown -> ProjectVerb VerbDown -> ProjectPlan scope specDigest planId configId cfg -> ValidatedLifecycleContext scope specDigest planId configId frame -> AcquisitionJournal scope planId brokerGeneration -> LifecycleCursor scope planId frame brokerGeneration VerbDown TeardownPhase -> CommandAuthority scope planId frame brokerGeneration VerbDown TeardownPhase -> IO ( Either Authority.AuthorityError (CommandAuthority scope planId frame brokerGeneration VerbDown TeardownPhase) ) -> RootedPlanCatalog scope planId brokerGeneration catalogId -> LifecycleEntry scope planId frame brokerGeneration VerbDown"
                        , constructors
                        )
                    ,
                        ( "the Destroy entry has a Teardown cursor and authority"
                        , "RootDestroyLifecycleEntry :: RootInvocationAuthority scope brokerGeneration VerbDestroy -> ProjectVerb VerbDestroy -> ProjectPlan scope specDigest planId configId cfg -> ValidatedLifecycleContext scope specDigest planId configId frame -> AcquisitionJournal scope planId brokerGeneration -> LifecycleCursor scope planId frame brokerGeneration VerbDestroy TeardownPhase -> CommandAuthority scope planId frame brokerGeneration VerbDestroy TeardownPhase -> IO ( Either Authority.AuthorityError (CommandAuthority scope planId frame brokerGeneration VerbDestroy TeardownPhase) ) -> RootedPlanCatalog scope planId brokerGeneration catalogId -> LifecycleEntry scope planId frame brokerGeneration VerbDestroy"
                        , constructors
                        )
                    ]
                assertFragmentsInOrder
                    "source and target are sibling callbacks of the one Snapshot facade call"
                    [ "withReauthorizedBoundPlanSnapshotKernel"
                    , "( \\sourceRoot sourceMode sourceLease"
                    , "continue sourcePlan lifecycleContext journal cursor"
                    , "( \\targetVerb targetRoot targetMode targetLease"
                    , "withRecoveredProductionProjectPlan targetProfile"
                    , "withReverseRootTargetLifecycleCursorKernel"
                    , "ProjectAuthority.authorizeRootProject"
                    , "RootDownLifecycleEntry"
                    , "RootDestroyLifecycleEntry"
                    ]
                    entry
                SourceGuard.countHaskellIdentifier "withRecoveredReverseEntrySessions" entrySource @?= 3
                assertFragmentsInOrder
                    "target cursor phases are exhaustive and monotone"
                    [ "case seedPhase of"
                    , "Prepare"
                    , "recordVersionWord sourceVersion == 1"
                    , "validateLifecycleCursorRequest journal frame verb"
                    , "inLifecycleCursorEntry store"
                    , "validateLive session"
                    , "openCurrentLifecycleCursorInEntry session Nothing journal frame verb"
                    , "case phase of"
                    , "Prepare -> case checkedVersion 1 cursor"
                    , "advanceLifecycleCursorInEntry session prepareCursor Execute"
                    , "checkedVersion 2"
                    , "advanceLifecycleCursorInEntry session executeCursor Teardown"
                    , "checkedVersion 3"
                    , "Execute -> case checkedVersion 2 cursor"
                    , "advanceLifecycleCursorInEntry session executeCursor Teardown"
                    , "checkedVersion 3"
                    , "Teardown -> pure (checkedVersion 3 cursor)"
                    , "either (pure . Left) (fmap Right . use) terminal"
                    , "Execute -> refuseAcquisition \"seed phase\" \"prepare\" \"execute\""
                    , "Teardown -> refuseAcquisition \"seed phase\" \"prepare\" \"teardown\""
                    ]
                    cursor
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name targetCallback @?= 0)
                    [ "sourceRoot"
                    , "sourceMode"
                    , "sourceLease"
                    , "sourceVerified"
                    , "sourceBound"
                    , "sourceBinding"
                    , "sourceRecovery"
                    , "sourceProfile"
                    , "sourceConfig"
                    , "sourceDrafts"
                    , "sourcePlan"
                    , "continue"
                    , "withCurrentLifecycleCursor"
                    , "withReverseRootSourceRecordsKernel"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name reverseEntry @?= 0)
                    [ "withRunLiveness"
                    , "unsafeCoerce"
                    , "undefined"
                    , "error"
                    , "newtype"
                    , "data"
                    , "type"
                    , "RootReverseLifecycleEntry"
                    , "ReverseLifecycleEntry"
                    ]
                SourceGuard.countHaskellIdentifier "withLifecycleCursor" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "withAcquisitionJournalPhase" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "withCurrentLifecycleCursor" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "withExecuteLifecycleCursor" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "withTeardownLifecycleCursor" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "inLifecycleCursorEntry" targetCursorKernel @?= 1
                SourceGuard.countHaskellIdentifier "openCurrentLifecycleCursorInEntry" targetCursorKernel @?= 1
                SourceGuard.countHaskellIdentifier "advanceLifecycleCursorInEntry" targetCursorKernel @?= 3
                SourceGuard.countHaskellIdentifier "withRunLiveness" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "unsafeCoerce" targetCursorKernel @?= 0
                SourceGuard.countHaskellIdentifier "RootDownLifecycleEntry" targetCallback @?= 0
                SourceGuard.countHaskellIdentifier "RootDestroyLifecycleEntry" targetCallback @?= 0
                SourceGuard.countHaskellIdentifier "sealReverseRootEntry" targetCallback @?= 1
                SourceGuard.countHaskellIdentifier "RootDownLifecycleEntry" sealerSection @?= 1
                SourceGuard.countHaskellIdentifier "RootDestroyLifecycleEntry" sealerSection @?= 1
                SourceGuard.countHaskellIdentifier "withAcquisitionJournalPhase" sourceCallback @?= 1
                SourceGuard.countHaskellIdentifier "RootDownLifecycleEntry" entrySource @?= 8
                SourceGuard.countHaskellIdentifier "RootDestroyLifecycleEntry" entrySource @?= 9
                sources <- readProductionSources packageRoot
                let sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                sites "withReauthorizedBoundPlanSnapshotKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.ProjectPlan.Snapshot", 4)
                        ]
                sites "withRootProjectReverseLifecycleEntry"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 3)
                        , ("HostBootstrap.Command", 2)
                        ]
                sites "withReverseRootTargetLifecycleCursorKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 3)
                        , ("HostBootstrap.Lifecycle.Session", 4)
                        ]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "withRootProjectReverseLifecycleEntry" publicExports @?= []
                modulesExporting "withReverseRootTargetLifecycleCursorKernel" publicExports
                    @?= ["HostBootstrap.Lifecycle.Session"]
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                Text.count "HostBootstrap.Command.LifecycleEntry" (Text.pack cabalSource) @?= 1
                mapM_
                    (\name -> assertAbsent "a reverse-root runtime testing seam" name cabalSource)
                    [ "HostBootstrap.Command.LifecycleEntry.Testing"
                    , "HostBootstrap.Authority.Kernel.Testing"
                    ]
                sessionTesting <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Session.Testing"
                SourceGuard.countHaskellIdentifier
                    "withReverseRootTargetLifecycleCursorKernel"
                    sessionTesting
                    @?= 0
        , testCase "every recovery entry shares the one unknown-phase preflight" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                entrySource <- readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                modeSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Mode"
                -- The root reverse entry and the four Mode recovery entries share
                -- the preflight, including the abandoned child's readmission.
                SourceGuard.countHaskellIdentifier "verifyNoUnknownSessionOperations" entrySource @?= 2
                SourceGuard.countHaskellIdentifier "verifyNoUnknownSessionOperations" modeSource @?= 6
                -- The root asks declared observers. The abandoned sweep joins exact
                -- checkpoints to its recorded child sessions through the same owner.
                SourceGuard.countHaskellIdentifier "findUnresolvedSessionOperations" entrySource @?= 2
                SourceGuard.countHaskellIdentifier "findUnresolvedSessionOperations" modeSource @?= 4
                assertFragmentsInOrder
                    "the abandoned sweep joins a recorded child session before replay"
                    [ "rows <- findUnresolvedSessionOperations session journalPlan"
                    , "readAbandonedRootedReleaseCheckpointKernel session rootPlan catalog journalPlan frame path sid operation generation fence"
                    , "reconciled <- reconcileAbandonedRootedReleaseKernel session epoch row checkpoint"
                    ]
                    modeSource
                forM_ [entrySource, modeSource] $ \source ->
                    SourceGuard.countHaskellIdentifier "classifyRecordedPhase" source @?= 0
                assertFragmentsInOrder
                    "the root observes before the shared preflight, which still refuses"
                    [ "preflightLegacyRootedRetryCatalogKernel protected root catalog"
                    , "ExceptT (pure earlier)"
                    , "observed <- lift (observeUnresolvedRecovery root plan catalog)"
                    , "ExceptT (preflightPlans root observed digests)"
                    , "mapM_ (ExceptT . recoverPlan root) digests"
                    , "describeUnresolvedRefusal digest observed"
                    , "verifyNoUnknownSessionOperations session digest"
                    ]
                    entrySource
        , testCase "the reverse-descent substrate is hidden, nominal, and durably ordered" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                internalSource <-
                    readModuleSource packageRoot "HostBootstrap.Teardown.Internal"
                teardownSource <-
                    readModuleSource packageRoot "HostBootstrap.Teardown"
                entrySource <-
                    readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                familySource <-
                    requiredSourceSectionFrom
                        "the prepared reverse-descent family"
                        "data\n    ReverseDescent"
                        "withReverseDescentLiftContextKernel ::"
                        internalSource
                signatureSource <-
                    requiredSourceSectionFrom
                        "the prepared reverse-descent kernel signature"
                        "withPreparedReverseDescentKernel ::"
                        "withPreparedReverseDescentKernel admission ="
                        internalSource
                admissionSource <-
                    requiredSourceSection
                        "the prepared reverse-descent admission body"
                        "withPreparedReverseDescentKernel admission ="
                        "withBoundReverseDescentKernel ::"
                        internalSource
                internalExports <-
                    maybe
                        (assertFailure "HostBootstrap.Teardown.Internal has no explicit export list")
                        pure
                        ( SourceGuard.moduleExportTokens
                            "HostBootstrap.Teardown.Internal"
                            internalSource
                        )
                let internal = normalizeHaskellSource internalSource
                    family = normalizeHaskellSource familySource
                    signature = normalizeHaskellSource signatureSource
                    admission = normalizeHaskellSource admissionSource
                    teardown = normalizeHaskellSource teardownSource
                    exports = filter (/= ",") internalExports
                exports
                    @?= [ "ReverseDescent"
                        , "withReverseDescentLiftContextKernel"
                        , "withReverseDescentProcessInputsKernel"
                        , "withPreparedReverseForestKernel"
                        , "withPreparedReverseAdmissionsKernel"
                        , "renderPreparedReverseTerminalOriginKernel"
                        , "withPreparedReverseDescentKernel"
                        , "withBoundReverseDescentKernel"
                        , "withRehydratedBoundReverseDescentKernel"
                        , "withRehydratedSettledReverseDescentKernel"
                        , "withVerifiedBoundReverseDescentReportKernel"
                        , "withVerifiedBoundReverseDescentObservationsKernel"
                        , "decideReverseRequestKernel"
                        , "classifyRehydratedBoundRecordKernel"
                        , "rebindAdoptedReverseDescentKernel"
                        , "classifyPrepared"
                        , "parseBoundRecord"
                        , "verifyChildObservations"
                        ]
                mapM_
                    (\(label, fragment, body) -> assertContains label fragment body)
                    [
                        ( "the substrate has one eight-index state family"
                        , "data ReverseDescent state scope planId parentFrame childFrame brokerGeneration verb descentId where"
                        , family
                        )
                    ,
                        ( "Prepared is the unit-state constructor"
                        , "PreparedReverseDescent :: RootInvocationAuthority scope brokerGeneration verb"
                        , family
                        )
                    ,
                        ( "Prepared returns only the unit state"
                        , "ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId"
                        , family
                        )
                    ,
                        ( "Bound nests the exact Prepared identity without changing descent identity"
                        , "BoundReverseDescent :: ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId -> ByteString -> RecordVersion -> ByteString -> ReverseDescent (HandoffOffer scope brokerGeneration) scope planId parentFrame childFrame brokerGeneration verb descentId"
                        , family
                        )
                    ,
                        ( "all eight state-family roles are nominal"
                        , "type role ReverseDescent nominal nominal nominal nominal nominal nominal nominal nominal"
                        , family
                        )
                    ,
                        ( "the constructor retains the original descent work"
                        , "DescentWork scope planId parentFrame childFrame verb"
                        , family
                        )
                    ,
                        ( "the constructor retains the canonical binding input, adapter, and digest"
                        , "HandoffBindingInput -> ByteString -> Text -> [Text]"
                        , family
                        )
                    ,
                        ( "the constructor retains the private ordered completion verifier"
                        , "( [(Text, TeardownOutcome)] -> Either TeardownError (SubtreeSettled scope planId childFrame verb) )"
                        , family
                        )
                    ,
                        ( "the constructor retains the exact durable readback"
                        , "ProtectedStore -> RecordKey -> RecordVersion -> ByteString"
                        , family
                        )
                    ,
                        ( "the hidden token is the first kernel argument"
                        , "withPreparedReverseDescentKernel :: Plan.AcquisitionJournalAdmission -> RootInvocationAuthority"
                        , signature
                        )
                    ,
                        ( "the kernel receives only the typed descent package"
                        , "DescentWork scope planId parentFrame childFrame verb"
                        , signature
                        )
                    ,
                        ( "the result keeps a fresh unselectable descent identity"
                        , "forall descentId. ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId -> IO result"
                        , signature
                        )
                    ,
                        ( "every refusal returns the unchanged work"
                        , "IO (Either (TeardownError, DescentWork scope planId parentFrame childFrame verb) result)"
                        , signature
                        )
                    ,
                        ( "the kernel is opaque and token-first"
                        , "{-# OPAQUE withPreparedReverseDescentKernel #-} withPreparedReverseDescentKernel admission = case Plan.consumeAcquisitionJournalAdmissionKernel admission of () -> prepareEntry"
                        , internal
                        )
                    ,
                        ( "the exact child projection supplies canonical ordered operations"
                        , "withDescentWorkSubtree descent $ \\childProjection -> case openTeardownForest childProjection of Left failure -> pure (Left (failure, descent)) Right childForest -> let expected = teardownForestOutstanding childForest"
                        , admission
                        )
                    ,
                        ( "the adapter is derived internally and joined to the catalog child config"
                        , "case catalogPackage parent child expected of Left detail -> pure (Left (refusal detail, descent)) Right (childPlanDigest, adapter, childConfig, configDigest, package) ->"
                        , admission
                        )
                    ,
                        ( "the complete package comes only from the admitted edge and the frozen constructor"
                        , "catalogPackage parent child expected = do (childPlanDigest, childConfig, configDigest) <- withRootedPlanCatalogEdgeKernel catalog (ParentFrameId parent) (ChildFrameId child) selectChildConfig let adapter = renderReverseAdapterKernel childPlanDigest (projectVerbName verb) parent child expected package <- recoveryChildPackageKernel childConfig adapter pure (childPlanDigest, adapter, childConfig, configDigest, renderRecoveryChildPackageKernel package)"
                        , admission
                        )
                    ,
                        ( "the catalog fold narrows to the canonical child config and its digest"
                        , "selectChildConfig _parentCurrent _plan binding _current _raw _route payload (ConfigDigest configDigest) _payloadDigest _keys = (Plan.planDigestBindingDigestKernel binding, payload, configDigest)"
                        , admission
                        )
                    ,
                        ( "the binding input is derived from sealed terms"
                        , "input = HandoffBindingInput { requestedSpecDigest = specDigest , requestedPayloadKind = RecoveryAdapterWire , requestedPlanRevision = childPlanDigest , requestedParentLineage = [] , requestedParentFrame = parent , requestedChildFrame = child , requestedChildConfigDigest = packageDigest , requestedPhase = \"teardown\" }"
                        , admission
                        )
                    ,
                        ( "the prepared bytes are derived before validation and storage"
                        , "bytes = renderPrepared root journal cursor snapshot invocation input packageDigest configDigest package"
                        , admission
                        )
                    ,
                        ( "the retained command reservation is exactly replayed"
                        , "replayed <- reauthorize case replayed of Left _ -> refused descent \"the exact command reservation is stale\" Right authority | not (sameCommandAuthority store retained authority) -> refused descent \"the replayed command authority differs\""
                        , admission
                        )
                    ,
                        ( "the cursor is revalidated inside the protected entry"
                        , "admitted <- withProtectedEntry store $ \\session -> do currentCursor <- validateCurrentLifecycleCursor session cursor"
                        , admission
                        )
                    ,
                        ( "construction follows the protected-entry result"
                        , "case admitted of Left _ -> refused descent \"the prepared store entry failed\" Right (Left failure) -> pure (Left (failure, descent)) Right (Right version) -> Right <$> use ( PreparedReverseDescent"
                        , admission
                        )
                    ,
                        ( "the admitted catalog values are checked by the private preparation decision"
                        , "validatePreparation PreparationFacts"
                        , admission
                        )
                    ,
                        ( "the expected package is rerendered from the admitted fields"
                        , "preparationRenderedPackage = either (const ByteString.empty) renderRecoveryChildPackageKernel (recoveryChildPackageKernel childConfig adapter)"
                        , admission
                        )
                    ,
                        ( "the durable prepared record frames both digests and the complete package"
                        , "frameWire (renderHandoffBindingInput input) , framedText packageDigest , framedText configDigest , frameWire package"
                        , admission
                        )
                    ,
                        ( "the decision receives exact store and cursor checks"
                        , "preparationCursorMatchesCommand = lifecycleCursorMatchesCommandAuthority retained cursor , preparationCommandMatchesStore = commandAuthorityMatchesStore retained store"
                        , admission
                        )
                    ,
                        ( "the durable key binds invocation and adapter digests"
                        , "\"reverse-descent.\" <> recoveryWireDigest (TextEncoding.encodeUtf8 invocation) <> \".\" <> adapterDigest"
                        , admission
                        )
                    ,
                        ( "an existing durable row is admitted only through the exact state classifier"
                        , "Right (Just record) -> pure (classifyPrepared expected record)"
                        , admission
                        )
                    ,
                        ( "a stored collision refuses"
                        , "conflict = Left (refusal \"a conflicting prepared record exists\")"
                        , admission
                        )
                    ,
                        ( "the stored row uses the private prepared-record decision"
                        , "classifyPreparedRecord expected (recordVersionWord version) bytes bound"
                        , internal
                        )
                    ,
                        ( "absence alone enters the compare-and-swap"
                        , "Right Nothing -> do written <- compareAndSwapProtectedRecord session key ExpectAbsent expected"
                        , admission
                        )
                    ,
                        ( "fresh construction rereads and reclassifies the exact durable state"
                        , "readback <- readProtectedRecord session key pure $ case readback of Right (Just record) -> classifyPrepared expected record"
                        , admission
                        )
                    ,
                        ( "the root producer renders the adapter through the one shared private renderer"
                        , "let adapter = renderReverseAdapterKernel childPlanDigest (projectVerbName verb) parent child expected"
                        , internal
                        )
                    ,
                        ( "the prepared row binds durable root, journal, cursor, plan, adapter, and phase terms"
                        , "framedText \"hostbootstrap/reverse-descent\" , framedWord 1 , framedText \"prepared\" , framedText (acquisitionJournalStableScope journalEvidence) , framedText (rootAuthorityProjectName rootEvidence) , framedText (rootAuthorityStoreIdentity rootEvidence)"
                        , admission
                        )
                    ,
                        ( "the private verifier first compares the exact operation order"
                        , "map fst observations /= teardownForestOutstanding opened -> mismatch opened observations"
                        , internal
                        )
                    ,
                        ( "the private verifier rejects failed observations"
                        , "any failed observations -> Left (TeardownNonTerminalObservations observations)"
                        , internal
                        )
                    ,
                        ( "the private verifier replays nested rows through their exact child projection"
                        , "let childCount = length (teardownForestOutstanding childForest) (childRows, rest) = splitAt childCount remaining childSettled <- verifyChildObservations childProjection childRows successor <- settleDescentWork descent childSettled replay successor rest"
                        , internal
                        )
                    ,
                        ( "the public refusal remains structured"
                        , "TeardownReverseDescentRefused Text"
                        , teardown
                        )
                    ,
                        ( "the public refusal has an exact message mapping"
                        , "TeardownReverseDescentRefused detail -> \"teardown: reverse descent refused: \" <> Text.unpack detail"
                        , teardown
                        )
                    ]
                assertFragmentsInOrder
                    "the admission block reauthorizes, enters the store, admits, then calls back"
                    [ "replayed <- reauthorize"
                    , "sameCommandAuthority store retained authority"
                    , "withProtectedEntry store"
                    , "validateCurrentLifecycleCursor session cursor"
                    , "admit session key bytes"
                    , "case admitted of"
                    , "Right (Right version)"
                    , "use"
                    , "PreparedReverseDescent"
                    ]
                    admission
                assertFragmentsInOrder
                    "the admission helper writes an absent row then reads it back"
                    [ "admit session key expected = do"
                    , "observed <- readProtectedRecord session key"
                    , "compareAndSwapProtectedRecord session key ExpectAbsent expected"
                    , "reread = do"
                    , "readback <- readProtectedRecord session key"
                    , "classifyPrepared expected record"
                    ]
                    admission
                assertFragmentsInOrder
                    "the absent record path is CAS followed by strict state reclassification"
                    [ "observed <- readProtectedRecord session key"
                    , "Right Nothing"
                    , "compareAndSwapProtectedRecord session key ExpectAbsent expected"
                    , "Right version"
                    , "recordVersionWord version /= 1"
                    , "otherwise -> reread"
                    , "readback <- readProtectedRecord session key"
                    , "classifyPrepared expected record"
                    ]
                    admission
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name signatureSource @?= 0)
                    [ "Text"
                    , "ByteString"
                    , "HandoffBindingInput"
                    , "RecordKey"
                    , "RecordVersion"
                    , "TeardownOutcome"
                    , "HandoffChannel"
                    , "HandoffOffer"
                    , "HandoffToken"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name admissionSource @?= 0)
                    [ "settleDescentWork"
                    , "failDescentWork"
                    , "attemptLocalWork"
                    , "attemptPreDescentStep"
                    , "verifySubtreeSettled"
                    , "openHandoffEdge"
                    , "registerHandoffEdge"
                    , "grantHandoff"
                    , "mkHandoffOffer"
                    , "HandoffOffer"
                    , "HandoffToken"
                    ]
                SourceGuard.countHaskellIdentifier "failDescentWork" internalSource @?= 0
                SourceGuard.countHaskellIdentifier "settleDescentWork" internalSource @?= 1
                SourceGuard.countHaskellIdentifier "PreparedReverseDescent" familySource @?= 1
                SourceGuard.countHaskellIdentifier "PreparedReverseDescent" internalSource @?= 13
                SourceGuard.countHaskellTokenSequence ["data", "ReverseDescent"] internalSource @?= 1
                SourceGuard.countHaskellTokenSequence ["type", "ReverseDescent"] internalSource @?= 0
                SourceGuard.countHaskellIdentifier "BoundReverseDescent" internalSource @?= 9
                SourceGuard.countHaskellIdentifier "unsafeCoerce" internalSource @?= 0
                assertBool
                    "the hidden substrate imports only the lower Teardown boundary"
                    (SourceGuard.importsModule "HostBootstrap.Teardown" internalSource)
                mapM_
                    ( \moduleName ->
                        assertBool
                            ("the hidden substrate imports no upward module " <> moduleName)
                            (not (SourceGuard.importsModule moduleName internalSource))
                    )
                    [ "HostBootstrap.Command"
                    , "HostBootstrap.Command.LifecycleEntry"
                    , "HostBootstrap.Chain"
                    , "HostBootstrap.Handoff.Relay"
                    , "HostBootstrap.Handoff.Receiver"
                    ]
                assertBool
                    "the reverse lifecycle-entry producer adopts the prepared substrate"
                    (SourceGuard.importsModule "HostBootstrap.Teardown.Internal" entrySource)
                sources <- readProductionSources packageRoot
                let sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                    importers moduleName =
                        [ sourceModule
                        | (sourceModule, _path, sourceBody) <- sources
                        , SourceGuard.importsModule moduleName sourceBody
                        ]
                sites "withPreparedReverseDescentKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 3)
                        , ("HostBootstrap.Teardown.Internal", 4)
                        ]
                sites "PreparedReverseDescent"
                    @?= [("HostBootstrap.Teardown.Internal", 13)]
                sites "BoundReverseDescent"
                    @?= [("HostBootstrap.Teardown.Internal", 9)]
                sites "withBoundReverseDescentKernel"
                    @?= [ ("HostBootstrap.Handoff.Relay", 2)
                        , ("HostBootstrap.Teardown.Internal", 4)
                        ]
                sites "withRehydratedBoundReverseDescentKernel"
                    @?= [("HostBootstrap.Teardown.Internal", 5)]
                sites "withRehydratedSettledReverseDescentKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.Teardown.Internal", 4)
                        ]
                sites "withVerifiedBoundReverseDescentObservationsKernel"
                    @?= [ ("HostBootstrap.Handoff.Completion", 2)
                        , ("HostBootstrap.Teardown.Internal", 4)
                        ]
                importers "HostBootstrap.Teardown.Internal"
                    @?= [ "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Completion"
                        , "HostBootstrap.Handoff.Process.Route"
                        , "HostBootstrap.Handoff.Process"
                        , "HostBootstrap.Handoff.Relay"
                        ]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "ReverseDescent" publicExports @?= []
                modulesExporting "PreparedReverseDescent" publicExports @?= []
                modulesExporting "BoundReverseDescent" publicExports @?= []
                modulesExporting "withPreparedReverseDescentKernel" publicExports @?= []
                modulesExporting "withReverseDescentLiftContextKernel" publicExports @?= []
                modulesExporting "withBoundReverseDescentKernel" publicExports @?= []
                modulesExporting "withRehydratedBoundReverseDescentKernel" publicExports @?= []
                modulesExporting "withRehydratedSettledReverseDescentKernel" publicExports @?= []
                modulesExporting "withVerifiedBoundReverseDescentReportKernel" publicExports @?= []
                modulesExporting "withVerifiedBoundReverseDescentObservationsKernel" publicExports @?= []
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                let exposedModules = metadataPublic
                    otherModules = metadataHidden
                length (filter (== "HostBootstrap.Teardown.Internal") otherModules) @?= 1
                assertBool
                    "HostBootstrap.Teardown.Internal is not exposed"
                    ("HostBootstrap.Teardown.Internal" `notElem` exposedModules)
                Text.count "HostBootstrap.Teardown.Internal" (Text.pack cabalSource) @?= 2
                mapM_
                    (\name -> assertAbsent "a private preparation runtime seam" name cabalSource)
                    [ "HostBootstrap.Teardown.Testing"
                    , "HostBootstrap.Teardown.Internal.Testing"
                    , "HostBootstrap.Command.LifecycleEntry.Testing"
                    ]
        , testCase "root reverse-descent preparation is exact, sealed, and effect-free" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                entrySource <-
                    readModuleSource packageRoot "HostBootstrap.Command.LifecycleEntry"
                internalSource <-
                    readModuleSource packageRoot "HostBootstrap.Teardown.Internal"
                commandSource <-
                    readModuleSource packageRoot "HostBootstrap.Command"
                constructorSection <-
                    requiredSourceSection
                        "closed lifecycle-entry constructors"
                        "data LifecycleEntry scope planId frame brokerGeneration verb where"
                        "type role LifecycleEntry nominal nominal nominal nominal nominal"
                        entrySource
                targetCallback <-
                    requiredSourceSection
                        "reverse-root target callback"
                        "( \\targetVerb targetRoot targetMode targetLease targetVerified targetBound"
                        "pure $ case admitted of"
                        entrySource
                sealerSection <-
                    requiredSourceSection
                        "reverse-root catalog sealer"
                        "sealReverseRootEntry ::"
                        "withReverseRootCatalog ::"
                        entrySource
                producerSignature <-
                    requiredSourceSectionFrom
                        "root prepared-descent producer signature"
                        "withPreparedRootReverseDescentKernel ::"
                        "withPreparedRootReverseDescentKernel entry descent use ="
                        entrySource
                producerBody <-
                    requiredSourceSection
                        "root prepared-descent producer body"
                        "withPreparedRootReverseDescentKernel entry descent use ="
                        "withPreparedFailedUpReverseDescentKernel ::"
                        entrySource
                refusalSection <-
                    requiredSourceSection
                        "root prepared-descent refusal"
                        "    refused ="
                        "withPreparedFailedUpReverseDescentKernel ::"
                        entrySource
                entryExports <-
                    maybe
                        (assertFailure "HostBootstrap.Command.LifecycleEntry has no explicit export list")
                        pure
                        ( SourceGuard.moduleExportTokens
                            "HostBootstrap.Command.LifecycleEntry"
                            entrySource
                        )
                let constructors = normalizeHaskellSource constructorSection
                    target = normalizeHaskellSource targetCallback
                    sealer = normalizeHaskellSource sealerSection
                    signature = normalizeHaskellSource producerSignature
                    producer = normalizeHaskellSource producerBody
                    refusal = normalizeHaskellSource refusalSection
                    internal = normalizeHaskellSource internalSource
                    exports = filter (/= ",") entryExports
                mapM_
                    (\(label, fragment, body) -> assertContains label fragment body)
                    [
                        ( "the Down constructor privately retains its exact replay action"
                        , "CommandAuthority scope planId frame brokerGeneration VerbDown TeardownPhase -> IO ( Either Authority.AuthorityError (CommandAuthority scope planId frame brokerGeneration VerbDown TeardownPhase) ) -> RootedPlanCatalog scope planId brokerGeneration catalogId -> LifecycleEntry scope planId frame brokerGeneration VerbDown"
                        , constructors
                        )
                    ,
                        ( "the Destroy constructor privately retains its exact replay action"
                        , "CommandAuthority scope planId frame brokerGeneration VerbDestroy TeardownPhase -> IO ( Either Authority.AuthorityError (CommandAuthority scope planId frame brokerGeneration VerbDestroy TeardownPhase) ) -> RootedPlanCatalog scope planId brokerGeneration catalogId -> LifecycleEntry scope planId frame brokerGeneration VerbDestroy"
                        , constructors
                        )
                    ,
                        ( "the private replay action closes over the exact first reservation inputs"
                        , "let reauthorize = ProjectAuthority.authorizeRootProject targetRoot targetVerb targetVerified targetBound targetBinding targetLease targetPlan journal teardownCursor lifecycleContext project reserved <- reauthorize"
                        , target
                        )
                    ,
                        ( "the Down entry retains that same replay action"
                        , "ProjectDown -> withReverseRootCatalog finalized root plan current lifecycleContext $ \\catalog -> use ( RootDownLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog )"
                        , sealer
                        )
                    ,
                        ( "the Destroy entry retains that same replay action"
                        , "ProjectDestroy -> withReverseRootCatalog finalized root plan current lifecycleContext $ \\catalog -> use ( RootDestroyLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog )"
                        , sealer
                        )
                    ,
                        ( "the producer accepts only the sealed entry and exact descent work"
                        , "withPreparedRootReverseDescentKernel :: forall scope planId rootFrame brokerGeneration verb parentFrame childFrame result. LifecycleEntry scope planId rootFrame brokerGeneration verb -> DescentWork scope planId parentFrame childFrame verb"
                        , signature
                        )
                    ,
                        ( "the producer callback receives only a fresh hidden prepared descent"
                        , "forall descentId. ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId -> IO result"
                        , signature
                        )
                    ,
                        ( "every producer refusal returns the exact original work"
                        , "IO (Either (TeardownError, DescentWork scope planId parentFrame childFrame verb) result)"
                        , signature
                        )
                    ,
                        ( "Root Up is an unchanged-work refusal"
                        , "RootUpLifecycleEntry{} -> refused"
                        , producer
                        )
                    ,
                        ( "Root Down relays only its destructured sealed package"
                        , "RootDownLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog -> prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize descent use"
                        , producer
                        )
                    ,
                        ( "Root Destroy relays only its destructured sealed package"
                        , "RootDestroyLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog -> prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize descent use"
                        , producer
                        )
                    ,
                        ( "the fixed bridge supplies the hidden admission token itself"
                        , "withPreparedReverseDescentKernel acquisitionJournalAdmissionKernel root verb plan catalog lifecycleContext journal cursor authority reauthorize work deliver"
                        , producer
                        )
                    ,
                        ( "the refusal contains the unchanged work and no projection"
                        , "pure ( Left ( TeardownReverseDescentRefused \"only a root Down or Destroy entry can prepare descent\" , descent ) )"
                        , refusal
                        )
                    ]
                assertFragmentsInOrder
                    "the replay closure is defined before the first reservation and retained only after success"
                    [ "let reauthorize ="
                    , "ProjectAuthority.authorizeRootProject"
                    , "targetRoot"
                    , "targetVerb"
                    , "targetVerified"
                    , "targetBound"
                    , "targetBinding"
                    , "targetLease"
                    , "targetPlan"
                    , "journal"
                    , "teardownCursor"
                    , "lifecycleContext"
                    , "project"
                    , "reserved <- reauthorize"
                    , "case reserved of"
                    , "Right authority"
                    , "sealReverseRootEntry"
                    , "reauthorize"
                    ]
                    target
                assertFragmentsInOrder
                    "the producer refuses Up before the two exact root branches"
                    [ "case entry of"
                    , "RootUpLifecycleEntry{} -> refused"
                    , "RootDownLifecycleEntry"
                    , "prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize descent use"
                    , "RootDestroyLifecycleEntry"
                    , "prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize descent use"
                    , "withPreparedReverseDescentKernel"
                    , "acquisitionJournalAdmissionKernel"
                    ]
                    producer
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name producerSignature @?= 0)
                    [ "Text"
                    , "ByteString"
                    , "ProtectedStore"
                    , "RootInvocationAuthority"
                    , "ProjectVerb"
                    , "ProjectPlan"
                    , "ValidatedLifecycleContext"
                    , "AcquisitionJournal"
                    , "LifecycleCursor"
                    , "CommandAuthority"
                    , "AuthorityError"
                    , "RecordKey"
                    , "RecordVersion"
                    , "TeardownOutcome"
                    , "SubtreeSettled"
                    , "HandoffBindingInput"
                    , "HandoffChannel"
                    , "HandoffOffer"
                    , "HandoffToken"
                    , "Bool"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name producerBody @?= 0)
                    [ "lifecycleEntryFrameName"
                    , "commandAuthorityInvocation"
                    , "withProtectedEntry"
                    , "readProtectedRecord"
                    , "compareAndSwapProtectedRecord"
                    , "openHandoffEdge"
                    , "registerHandoffEdge"
                    , "grantHandoff"
                    , "mkHandoffOffer"
                    , "HandoffOffer"
                    , "HandoffToken"
                    , "attemptLocalWork"
                    , "attemptPreDescentStep"
                    , "settleDescentWork"
                    , "failDescentWork"
                    , "driveTeardownForest"
                    , "verifySubtreeSettled"
                    , "verifyDestroySettled"
                    , "DestroySettled"
                    , "SubtreeSettled"
                    , "runChainFromFrame"
                    , "unsafeCoerce"
                    , "undefined"
                    , "error"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name refusalSection @?= 0)
                    ["use", "deliver", "withPreparedReverseDescentKernel"]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name producerBody @?= 1)
                    ["withPreparedReverseDescentKernel"]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name producerBody @?= 1)
                    [ "RootUpLifecycleEntry"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name producerBody @?= 1)
                    [ "RootDownLifecycleEntry"
                    , "RootDestroyLifecycleEntry"
                    ]
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name producerSignature @?= 0)
                    ["data", "newtype", "type"]
                SourceGuard.countHaskellIdentifier "authorizeRootProject" targetCallback @?= 1
                SourceGuard.countHaskellIdentifier "ProjectDown" producerBody @?= 0
                SourceGuard.countHaskellIdentifier "ProjectDestroy" producerBody @?= 0
                SourceGuard.countHaskellIdentifier "withPreparedRootReverseDescentKernel" entrySource @?= 4
                SourceGuard.countHaskellIdentifier "withPreparedReverseDescentKernel" entrySource @?= 3
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name entrySource @?= 0)
                    [ "lifecycleEntryReauthorize"
                    , "lifecycleEntryReauthorization"
                    , "lifecycleEntryReplay"
                    ]
                assertBool
                    "the hidden Entry surface exports its fixed producer"
                    ("withPreparedRootReverseDescentKernel" `elem` exports)
                mapM_
                    ( \name ->
                        assertBool
                            ("the hidden Entry surface exposes no constructor " <> name)
                            (name `notElem` exports)
                    )
                    [ "RootUpLifecycleEntry"
                    , "RootDownLifecycleEntry"
                    , "RootDestroyLifecycleEntry"
                    ]
                assertBool
                    "LifecycleEntry imports the lower prepared-descent substrate"
                    (SourceGuard.importsModule "HostBootstrap.Teardown.Internal" entrySource)
                assertBool
                    "the lower substrate does not import its Entry adopter"
                    (not (SourceGuard.importsModule "HostBootstrap.Command.LifecycleEntry" internalSource))
                assertBool
                    "the lower substrate retains its public Teardown dependency"
                    (SourceGuard.importsModule "HostBootstrap.Teardown" internalSource)
                assertBool
                    "the public Command facade does not bypass the hidden Entry producer"
                    (not (SourceGuard.importsModule "HostBootstrap.Teardown.Internal" commandSource))
                SourceGuard.countHaskellIdentifier
                    "withPreparedRootReverseDescentKernel"
                    commandSource
                    @?= 0
                sources <- readProductionSources packageRoot
                let sites name =
                        [ (moduleName, count)
                        | (moduleName, _path, sourceBody) <- sources
                        , let count = SourceGuard.countHaskellIdentifier name sourceBody
                        , count > 0
                        ]
                    importers moduleName =
                        [ sourceModule
                        | (sourceModule, _path, sourceBody) <- sources
                        , SourceGuard.importsModule moduleName sourceBody
                        ]
                sites "withPreparedRootReverseDescentKernel"
                    @?= [("HostBootstrap.Command.LifecycleEntry", 4)]
                sites "withPreparedReverseDescentKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 3)
                        , ("HostBootstrap.Teardown.Internal", 4)
                        ]
                sites "PreparedReverseDescent"
                    @?= [("HostBootstrap.Teardown.Internal", 13)]
                importers "HostBootstrap.Teardown.Internal"
                    @?= [ "HostBootstrap.Command.LifecycleEntry"
                        , "HostBootstrap.Handoff.Completion"
                        , "HostBootstrap.Handoff.Process.Route"
                        , "HostBootstrap.Handoff.Process"
                        , "HostBootstrap.Handoff.Relay"
                        ]
                publicExports <- readPublicModuleExports packageRoot
                modulesExporting "withPreparedRootReverseDescentKernel" publicExports @?= []
                modulesExporting "ReverseDescent" publicExports @?= []
                modulesExporting "PreparedReverseDescent" publicExports @?= []
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                metadataPublic <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
                metadataHidden <- either assertFailure pure (SourceGuard.mainImplementationHiddenModules cabalSource)
                let exposedModules = metadataPublic
                    otherModules = metadataHidden
                length (filter (== "HostBootstrap.Command.LifecycleEntry") otherModules) @?= 1
                length (filter (== "HostBootstrap.Teardown.Internal") otherModules) @?= 1
                mapM_
                    ( \moduleName ->
                        assertBool
                            (moduleName <> " remains hidden")
                            (moduleName `notElem` exposedModules)
                    )
                    ["HostBootstrap.Command.LifecycleEntry", "HostBootstrap.Teardown.Internal"]
                Text.count "HostBootstrap.Command.LifecycleEntry" (Text.pack cabalSource) @?= 1
                Text.count "HostBootstrap.Teardown.Internal" (Text.pack cabalSource) @?= 2
                mapM_
                    (\name -> assertAbsent "a reverse-descent producer runtime seam" name cabalSource)
                    [ "HostBootstrap.Command.LifecycleEntry.Testing"
                    , "HostBootstrap.Teardown.Testing"
                    , "HostBootstrap.Teardown.Internal.Testing"
                    ]
                assertContains
                    "the lower kernel remains token-first and opaque"
                    "{-# OPAQUE withPreparedReverseDescentKernel #-} withPreparedReverseDescentKernel admission = case Plan.consumeAcquisitionJournalAdmissionKernel admission of () -> prepareEntry"
                    internal
                assertBool
                    "the hidden Entry surface exports the prepared reverse frame service"
                    ("withPreparedRootReverseFrameServiceKernel" `elem` exports)
                assertContains
                    "prepared reverse authority keeps its root frame existentially separate from the descent parent"
                    "ValidatedLifecycleContext scope specDigest planId configId rootFrame -> AcquisitionJournal scope planId brokerGeneration -> LifecycleCursor scope planId rootFrame brokerGeneration verb phase -> CommandAuthority scope planId rootFrame brokerGeneration verb phase -> IO (Either AuthorityError (CommandAuthority scope planId rootFrame brokerGeneration verb phase)) -> DescentWork scope planId parentFrame childFrame verb"
                    internal
                mapM_
                    ( \fragment -> do
                        let tokens = SourceGuard.haskellTokens fragment
                        SourceGuard.countHaskellTokenSequence tokens internalSource @?= 0
                        SourceGuard.countHaskellTokenSequence tokens ("        " <> fragment <> "\n") @?= 1
                    )
                    [ "require \"the context current frame differs\" (currentFrameId current == parent)"
                    , "require \"the cursor frame differs\" (lifecycleCursorFrame cursor == parent)"
                    , "require \"the command frame differs\" (commandAuthorityFrame retained == parent)"
                    ]
                assertFragmentsInOrder
                    "the reverse frame service retains exact state, hides pre-descent, and closes through receipt"
                    [ "withPreparedReverseForestKernel prepared (,)"
                    , "sessionRef <- newIORef opened"
                    , "offerRef <- newIORef Nothing"
                    , "complete settled"
                    , "outcome <- runPre pre"
                    , "answerNext respond prepare forestRef descentRef session successor"
                    , "case lookup (localWorkKey local) (teardownForestFailures forest) of"
                    , "Just detail -> refusedResponseWith respond session detail"
                    , "Nothing -> prepare session (localWorkKey local)"
                    , "child <- descend descentWork"
                    , "writeIORef descentRef (Just (observations, successor))"
                    , "renderPreparedReverseTerminalOriginKernel descent"
                    ]
                    (normalizeHaskellSource entrySource)
                mapM_
                    (\name -> SourceGuard.countHaskellIdentifier name entrySource @?= 0)
                    ["undefined", "unsafeCoerce"]
                sites "withPreparedRootReverseFrameServiceKernel"
                    @?= [("HostBootstrap.Command.LifecycleEntry", 5)]
                sites "withPreparedReverseForestKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.Teardown.Internal", 3)
                        ]
                sites "renderPreparedReverseTerminalOriginKernel"
                    @?= [ ("HostBootstrap.Command.LifecycleEntry", 2)
                        , ("HostBootstrap.Teardown.Internal", 3)
                        ]
        , testCase "placement: ordinary lifecycle funnels call the reverse-intent refusal while target acquisition remains available (behaviour: AuthoritySpec)" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                modeSource <- readModuleSource packageRoot "HostBootstrap.Lifecycle.Mode"
                unboundEntry <-
                    requiredSourceSection
                        "ordinary unbound-lease entry"
                        "withUnboundLeaseEntry ::"
                        "type role BoundRunLease nominal nominal nominal nominal"
                        modeSource
                boundAdmission <-
                    requiredSourceSection
                        "ordinary existing-bound admission"
                        "withBoundPlanSnapshotKernel ::"
                        "prepareExistingBoundSnapshotAt ::"
                        modeSource
                freshAllocator <-
                    requiredSourceSection
                        "central fresh broker allocator"
                        "withFreshEpoch ::"
                        "withRecordedEpoch ::"
                        modeSource
                acquisitionAdmission <-
                    requiredSourceSection
                        "ordinary acquisition journal admission"
                        "withAcquisitionJournal ::"
                        "validateBoundRunLeaseAcquisitionJournal ::"
                        modeSource
                profileAdmission <-
                    requiredSourceSection
                        "fresh lifecycle profile admission"
                        "consumeLifecycleProfileSlot ::"
                        "validateLifecycleProfileEvidence ::"
                        modeSource
                refusalBody <-
                    requiredSourceSection
                        "the reverse-intent refusing body and ordinary admission funnel"
                        "refuseReverseRootIntentAt ::"
                        "snapshotKeyForRunKey ::"
                        modeSource
                let refusal = normalizeHaskellSource refusalBody
                assertContains
                    "the refusing body classifies Terminal as clear, a recognized Pending or Committed row as in progress, and anything else as malformed"
                    "Just ReverseRootDownTerminal{} -> Right () Just _ -> Left ModeReverseRootInProgress Nothing -> case decodeReverseRootIntent ProjectDestroy (protectedRecordBytes record) of Just ReverseRootDestroyTerminal{} -> Right () Just _ -> Left ModeReverseRootInProgress Nothing -> Left (ModeMalformedRecord (recordKeyText key))"
                    refusal
                assertContains
                    "the ordinary admission funnel runs the refusal before its action"
                    "withOrdinaryProjectAdmissionForName session project action = do clear <- withModeResult (recoverProductionClosures session) (const (refuseReverseRootIntentForName session project)) case clear of Left failure -> pure (Left failure) Right () -> action"
                    refusal
                let mode = normalizeHaskellSource modeSource
                    unbound = normalizeHaskellSource unboundEntry
                    bound = normalizeHaskellSource boundAdmission
                    fresh = normalizeHaskellSource freshAllocator
                    acquisition = normalizeHaskellSource acquisitionAdmission
                    profile = normalizeHaskellSource profileAdmission
                mapM_
                    (\(label, fragment, source) -> assertContains label fragment source)
                    [
                        ( "unbound snapshot and bind refusal before the supplied action"
                        , "clear <- refuseReverseRootIntentForName session (leaseLocationProjectName location) case clear of Left failure -> pure (Right (Left failure)) Right () -> Right <$> action session"
                        , unbound
                        )
                    ,
                        ( "existing-bound refusal before snapshot preparation"
                        , "clear <- refuseReverseRootIntent session project case clear of Left failure -> pure (Left failure) Right () -> withRecordKey (reverseRootIntentKey project)"
                        , bound
                        )
                    ,
                        ( "retained reverse evidence selects its own kernel while absent mode permits ordinary rearm"
                        , "Right (Just _) -> withModeResult (readRetiredProductionMigration session project location) $ \\retired -> case retired of Just _ -> pure (Left (ModeLeaseNotBindable \"production\" \"unbound\")) Nothing -> do mode <- currentMode session project case mode of Left failure -> pure (Left failure) Right Nothing -> prepareExistingBoundSnapshotAt session location project Right (Just _) -> pure (Left ModeReverseRootInProgress)"
                        , bound
                        )
                    ,
                        ( "fresh allocation refusal before the broker counter"
                        , "clear <- refuseReverseRootIntent session project case clear of Left failure -> pure (Left failure) Right () -> do outcome <- withFreshBrokerEpochKernel"
                        , fresh
                        )
                    ,
                        ( "migration candidate exclusion"
                        , "withProspectiveMigrationPlan session project profile oldBound _codec wire config drafts use = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "migration freeze exclusion"
                        , "withPlanMigration session project profile candidate | stableMigrationKeyText key /= stableMigrationKeyText expectedKey = pure (Left (ModeSnapshotMismatch (stableMigrationKeyText expectedKey) (stableMigrationKeyText key))) | otherwise = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "migration commit exclusion"
                        , "commitMigrationActivation session project frozen epoch = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "migration activation exclusion"
                        , "activateMigratedPlanConfigless session barrier bound epoch rehydrated = withOrdinaryProjectAdmissionForName session (leaseLocationProjectName (boundRunLeaseLocation bound)) $ activateMigratedPlanConfiglessWhileAdmitted Nothing session barrier bound epoch rehydrated"
                        , mode
                        )
                    ,
                        ( "completed-migration recovery exclusion"
                        , "withCompletedMigrationRecovery session project bound use = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "invocation disposition exclusion"
                        , "writeInvocationDispositionForKey session project run disposition = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "migration marker exclusion"
                        , "recordOpenRevisionMigrationForKey session project run kind = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "terminal lease exclusion"
                        , "closeLeaseForKey session project run = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "terminal mode exclusion"
                        , "releaseMode session project expected = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "fresh Harness exclusion before its precondition callback"
                        , "withHarnessRoot store project verb preconditions swept use = do prepared <- runProtected store $ \\session -> do withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "abandoned-Harness source exclusion"
                        , "abandonedHarnessLeases session project = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "abandoned-Harness reopen exclusion"
                        , "reopen run recordedSpec recordedPlan session = withOrdinaryProjectAdmission session project"
                        , mode
                        )
                    ,
                        ( "fresh profile refusal before profile-slot mutation"
                        , "clear <- withModeResult (recoverProductionClosures session) (const (refuseReverseRootIntentForName session projectName)) case clear of"
                        , profile
                        )
                    ,
                        ( "fresh profile mutation follows intent refusal"
                        , "Right () -> do consumed <- consumeProfileRecord session"
                        , profile
                        )
                    ]
                SourceGuard.countHaskellIdentifier "withFreshBrokerEpochKernel" freshAllocator @?= 1
                SourceGuard.countHaskellIdentifier "refuseReverseRootIntent" acquisitionAdmission @?= 0
                assertContains
                    "ordinary acquisition retains its exact live mode/lease validator"
                    "liveResult <- validateLiveBinding session"
                    acquisition
        , testCase "resource and budget admission stays plan-owned and exactly indexed" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                facadeSource <- readModuleSource packageRoot "HostBootstrap.ProjectPlan"
                budgetSource <-
                    readModuleSource packageRoot "HostBootstrap.Cluster.Budget"
                exportTokens <-
                    requiredModuleExports
                        "HostBootstrap.ProjectPlan"
                        facadeSource
                let facade = normalizeHaskellSource facadeSource
                    budget = normalizeHaskellSource budgetSource
                budgetAdmissionSignature <-
                    requiredSourceSection
                        "the retained-configuration budget admission signature"
                        "withValidatedBudget ::"
                        "withValidatedBudget plan consume ="
                        budgetSource
                SourceGuard.countHaskellIdentifier "ResourceEnvelope" budgetAdmissionSignature @?= 0
                SourceGuard.countHaskellIdentifier "BudgetCfg" budgetAdmissionSignature @?= 1
                assertBool
                    "PlannedResource is absent from the ProjectPlan export list"
                    ("PlannedResource" `elem` exportTokens)
                assertBool
                    "PlannedResource constructors are public"
                    (not (containsTokenSequence ["PlannedResource", "("] exportTokens))
                assertRequiredMembers
                    "plan-owned resource projection exports"
                    ["withPlannedResourceOfKind", "withPlannedStepResourceOfKind"]
                    exportTokens
                mapM_
                    (\(label, fragment) -> assertContains label fragment facade)
                    [
                        ( "the exact topology projection"
                        , "topology :: ProjectPlan scope specDigest planId configId cfg -> DerivedTopology scope planId"
                        )
                    ]
                mapM_
                    (\(label, fragment) -> assertContains label fragment budget)
                    [
                        ( "the exact budget admission plan"
                        , "withValidatedBudget :: (BudgetCfg cfg) => ProjectPlan scope specDigest planId configId cfg -> (forall budgetId. ValidatedBudget scope planId budgetId -> result) -> Either BudgetError result"
                        )
                    ,
                        ( "the exact provider resource projection"
                        , "withProviderBudgetCapability :: ProjectPlan scope specDigest planId configId cfg -> PlannedResource scope planId resourceId ProviderResource frame ->"
                        )
                    ,
                        ( "the exact workload resource projection"
                        , "mkWorkload :: PlannedResource scope planId resourceId resource frame ->"
                        )
                    ,
                        ( "the exact workload topology source"
                        , "withPlannedWorkloadSet :: ProjectPlan scope specDigest planId configId cfg -> [Workload scope planId] ->"
                        )
                    ,
                        ( "the exact slice resource projection"
                        , "mkSliceRequest :: PlannedResource scope planId resourceId resource frame ->"
                        )
                    , ("plan-derived topology use", "derivedTopology = topology plan")
                    ]
                assertAbsent
                    "Budget imports or accepts the LifecyclePlan compatibility type"
                    "LifecyclePlan"
                    budgetSource
                SourceGuard.moduleImportTokens "HostBootstrap.Lifecycle.Plan" budgetSource
                    @?= Just ["projectPlanValidatedConfigKernel"]
                budgetAdmission <-
                    either assertFailure pure $
                        SourceGuard.haskellDefinitionTokens "withValidatedBudget" budgetSource
                assertBool
                    "Budget does not project its envelope from the plan's retained validated configuration"
                    ( containsTokenSequence
                        ["budgetResourceEnvelope", "(", "validatedConfigValue", "(", "projectPlanValidatedConfigKernel", "plan", ")", ")"]
                        budgetAdmission
                    )
                publicExports <- readPublicModuleExports packageRoot
                let constructorExporters =
                        sort
                            [ moduleName
                            | (moduleName, exports) <- publicExports
                            , containsTokenSequence ["PlannedResource", "("] exports
                            ]
                constructorExporters @?= []
                mapM_
                    ( \producer ->
                        modulesExporting producer publicExports
                            @?= ["HostBootstrap.ProjectPlan"]
                    )
                    [ "withPlannedResourceOfKind"
                    , "withPlannedEdge"
                    , "withProviderGuestAliasProjection"
                    , "withPlannedStepResourceOfKind"
                    , "withPlannedStepGuestAliasProjection"
                    ]
        , testCase "Production commands admit exactly one fresh or recovered plan identity" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                commandSource <- readModuleSource packageRoot "HostBootstrap.Command"
                let command = commandSource
                freshAdmission <-
                    requiredSourceSection
                        "fresh Production plan admission"
                        "withFreshProductionPlan store root validated ctx verb use = do"
                        "withRecoveredProductionPlan ::"
                        command
                recoveredAdmission <-
                    requiredSourceSection
                        "recovered Production plan admission"
                        "withRecoveredProductionPlan store root candidateWire candidateConfig ctx use ="
                        "startsFreshProductionInvocation ::"
                        command
                upCommand <-
                    requiredSourceSection
                        "project up command"
                        "runUp dryRun ="
                        "runDown ="
                        command
                teardownCommand <-
                    requiredSourceSection
                        "Production teardown command"
                        "runProductionTeardown root validated ctx cfg verb = do"
                        "openAuthorityStore ::"
                        command

                SourceGuard.countHaskellIdentifier "withProjectPlan" freshAdmission @?= 1
                SourceGuard.countHaskellIdentifier "withCurrentFrame" freshAdmission @?= 1
                SourceGuard.countHaskellIdentifier "withRecoveredProductionProjectPlanInputs" recoveredAdmission @?= 1
                SourceGuard.countHaskellIdentifier "withRecoveredProductionProjectPlan" recoveredAdmission @?= 1
                SourceGuard.countHaskellIdentifier "withCurrentFrame" recoveredAdmission @?= 2
                SourceGuard.countHaskellIdentifier "withActivatedRecoveredProductionMigration" recoveredAdmission @?= 1
                SourceGuard.countHaskellIdentifier "withProjectPlan" recoveredAdmission @?= 0
                SourceGuard.countHaskellIdentifier "withRecoveredProductionPlan" upCommand @?= 1
                assertFragmentsInOrder
                    "migration recovery precedes ordinary Up admission"
                    [ "withResumedProductionMigrationUp store project codec wire validated"
                    , "Right Nothing -> do"
                    , "withRecoveredProductionPlan store root wire validated ctx"
                    ]
                    upCommand
                SourceGuard.countHaskellIdentifier "withFreshProductionPlan" upCommand @?= 1
                SourceGuard.countHaskellIdentifier "withRootProjectReverseLifecycleEntry" teardownCommand @?= 1
                SourceGuard.countHaskellIdentifier "runRootProjectReverseLifecycleEntry" teardownCommand @?= 1
                SourceGuard.countHaskellIdentifier "localWorkOperationKey" teardownCommand @?= 1
                SourceGuard.countHaskellIdentifier "verifyProjectChartResourceRecordBundle" teardownCommand @?= 1
                SourceGuard.countHaskellIdentifier "runVerifiedChartWorkloadCleanupCall" teardownCommand @?= 1
                SourceGuard.countHaskellIdentifier "PlanExecutionPackage" teardownCommand @?= 0
                SourceGuard.countHaskellIdentifier "withRecoveredProductionPlan" teardownCommand @?= 0
                SourceGuard.countHaskellIdentifier "withFreshProductionPlan" teardownCommand @?= 0
        , testCase "descriptive context and nominal authorities retain broker continuity" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                frameSource <-
                    readModuleSource packageRoot "HostBootstrap.ProjectPlan.Frame"
                sessionSource <-
                    readModuleSource packageRoot "HostBootstrap.Lifecycle.Session"
                description <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                authorityKernelSource <-
                    SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority.Kernel" >>= readFile'
                projectAuthoritySource <-
                    readModuleSource packageRoot "HostBootstrap.Authority.ProjectPlan"
                let frame = normalizeHaskellSource frameSource
                    session = normalizeHaskellSource sessionSource
                    authorityKernel = normalizeHaskellSource authorityKernelSource
                    projectAuthority = normalizeHaskellSource projectAuthoritySource
                mapM_
                    (\(label, fragment, source) -> assertContains label fragment source)
                    [
                        ( "the exact descriptive context indices"
                        , "newtype ValidatedContext scope planId frame = ValidatedContext Context.BinaryContext"
                        , frame
                        )
                    ,
                        ( "the descriptive context's nominal roles"
                        , "type role ValidatedContext nominal nominal nominal"
                        , frame
                        )
                    ,
                        ( "the acquisition journal indices"
                        , "data AcquisitionJournal scope planId brokerGeneration where"
                        , session
                        )
                    ,
                        ( "the acquisition journal's nominal roles"
                        , "type role AcquisitionJournal nominal nominal nominal"
                        , session
                        )
                    ,
                        ( "the lifecycle cursor indices"
                        , "data LifecycleCursor scope planId frame brokerGeneration verb phase where"
                        , session
                        )
                    ,
                        ( "the lifecycle cursor's nominal roles"
                        , "type role LifecycleCursor nominal nominal nominal nominal nominal nominal"
                        , session
                        )
                    ,
                        ( "the command authority indices"
                        , "data CommandAuthority scope planId frame brokerGeneration verb phase"
                        , authorityKernel
                        )
                    ,
                        ( "the command authority's nominal roles"
                        , "type role CommandAuthority nominal nominal nominal nominal nominal nominal"
                        , authorityKernel
                        )
                    ,
                        ( "the journal broker carried into root admission"
                        , "AcquisitionJournal scope planId brokerGeneration -> LifecycleCursor scope planId frame brokerGeneration verb phase -> ValidatedLifecycleContext"
                        , projectAuthority
                        )
                    ]
                SourceGuard.countHaskellIdentifier "authorizeChildProject" projectAuthoritySource @?= 0
        ]

-- Keep every global exposure edge except the exact production imports that
-- Main needs from its private implementation owner.  Removing one occurrence
-- per verified edge leaves any additional component exposure visible below;
-- the independent component and compiler guards check the exact selected test view.
exposedOutsideTrustedImplementation :: String -> IO [String]
exposedOutsideTrustedImplementation description = do
    implementation <-
        maybe
            (assertFailure "the handoff implementation owner is absent")
            pure
            (SourceGuard.namedStanza owner description)
    SourceGuard.fieldValues "visibility" implementation @?= ["private"]
    owners <- either assertFailure pure (SourceGuard.mainImplementationOwners description)
    publicModules <- either assertFailure pure (SourceGuard.effectiveMainExposedModules description)
    forM_ trustedMainImports $ \moduleName -> do
        lookup moduleName owners @?= Just owner
        length (filter (== moduleName) (fieldModules "exposed-modules" implementation)) @?= 1
        assertBool
            (moduleName <> " escaped through Main's public facade")
            (moduleName `notElem` publicModules)
    completion <-
        maybe
            (assertFailure "the handoff completion owner is absent")
            pure
            (SourceGuard.namedStanza "library handoff-completion-internal" description)
    SourceGuard.fieldValues "visibility" completion @?= ["private"]
    lookup "HostBootstrap.Handoff.Completion" owners @?= Just "library handoff-completion-internal"
    fieldModules "exposed-modules" completion @?= ["HostBootstrap.Handoff.Completion", "HostBootstrap.Handoff.TerminalReport"]
    assertBool
        "handoff completion escaped through Main's public facade"
        ("HostBootstrap.Handoff.Completion" `notElem` publicModules)
    pure
        ( foldl
            (flip delete)
            (fieldModules "exposed-modules" description)
            ("HostBootstrap.Handoff.Completion" : "HostBootstrap.Handoff.TerminalReport" : trustedMainImports)
        )
  where
    owner = "library handoff-implementation-internal"
    trustedMainImports =
        [ "HostBootstrap.Config.Authority.Internal"
        , "HostBootstrap.Config.Install.Native"
        , "HostBootstrap.Config.Schema.Internal"
        , "HostBootstrap.Handoff.Receiver.Internal"
        , "HostBootstrap.Handoff.Recovery"
        , "HostBootstrap.Handoff.Rooted"
        , "HostBootstrap.Handoff.Runtime"
        , "HostBootstrap.Lifecycle.Context.Internal"
        , "HostBootstrap.Lifecycle.Dependency.Internal"
        , "HostBootstrap.Lifecycle.Execution.Internal"
        , "HostBootstrap.Lifecycle.Plan"
        , "HostBootstrap.Lifecycle.Prepared.Internal"
        , "HostBootstrap.Lifecycle.ResourceRecord"
        , "HostBootstrap.Lifecycle.Rooted"
        , "HostBootstrap.Lifecycle.Rooted.Receipt"
        , "HostBootstrap.Lifecycle.RootedPlan"
        , "HostBootstrap.Lifecycle.RootedPlan.Testing"
        , "HostBootstrap.ProjectPlan.Handoff.Internal"
        , "HostBootstrap.ProjectPlan.Construct.Internal"
        , "HostBootstrap.ProjectPlan.Projection.Internal"
        , "HostBootstrap.Teardown.Internal"
        ]

withPackageSourceRoot :: (FilePath -> FilePath -> IO result) -> IO result
withPackageSourceRoot = SourceGuard.withPackageSourceIn ["src"]

readProductionSources :: FilePath -> IO [(String, FilePath, String)]
readProductionSources packageRoot = do
    description <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
    SourceGuard.readLibrarySources packageRoot description

readPublicModuleExports :: FilePath -> IO [(String, [String])]
readPublicModuleExports packageRoot = do
    cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
    exposed <- sort <$> either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
    sources <- readProductionSources packageRoot
    let sourceByModule =
            [ (moduleName, source)
            | (moduleName, _path, source) <- sources
            ]
        missing =
            filter
                (\moduleName -> moduleName `notElem` map fst sourceByModule)
                exposed
    assertBool
        ("main-library exposed module source(s) missing: " <> show missing)
        (null missing)
    traverse
        ( \moduleName -> do
            source <-
                maybe
                    (assertFailure ("source missing for exposed module " <> moduleName) >> pure "")
                    pure
                    (lookup moduleName sourceByModule)
            exports <- requiredModuleExports moduleName source
            pure (moduleName, exports)
        )
        exposed

requiredModulePath :: FilePath -> String -> IO FilePath
requiredModulePath packageRoot moduleName = do
    description <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
    path <- SourceGuard.libraryModulePath packageRoot description moduleName
    expected <-
        maybe (assertFailure ("no reviewed physical home for " <> moduleName)) pure $
            lookup moduleName expectedModuleHomes
    SourceGuard.repoRelativePath packageRoot path @?= expected
    pure path

-- Independent physical expectations move only with their named relocation cohort.
expectedModuleHomes :: [(String, FilePath)]
expectedModuleHomes =
    [ ("HostBootstrap.Authority.FailedUp.Internal", "internal/failed-up/HostBootstrap/Authority/FailedUp/Internal.hs")
    , ("HostBootstrap.Authority.ProjectPlan", "src/HostBootstrap/Authority/ProjectPlan.hs")
    , ("HostBootstrap.CLI", "src/HostBootstrap/CLI.hs")
    , ("HostBootstrap.Chain", "src/HostBootstrap/Chain.hs")
    , ("HostBootstrap.Cluster.Budget", "src/HostBootstrap/Cluster/Budget.hs")
    , ("HostBootstrap.Command", "src/HostBootstrap/Command.hs")
    , ("HostBootstrap.Command.Child", "src/HostBootstrap/Command/Child.hs")
    , ("HostBootstrap.Command.LifecycleEntry", "src/HostBootstrap/Command/LifecycleEntry.hs")
    , ("HostBootstrap.Handoff.Process.Route", "src/HostBootstrap/Handoff/Process/Route.hs")
    , ("HostBootstrap.Handoff.Relay", "internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs")
    , ("HostBootstrap.Handoff.Rooted", "internal/handoff-implementation/HostBootstrap/Handoff/Rooted.hs")
    , ("HostBootstrap.Handoff.Runtime", "internal/handoff-implementation/HostBootstrap/Handoff/Runtime.hs")
    , ("HostBootstrap.Lifecycle.FrameExecutor", "internal/handoff-implementation/HostBootstrap/Lifecycle/FrameExecutor.hs")
    , ("HostBootstrap.Lifecycle.FrameRole", "internal/handoff-implementation/HostBootstrap/Lifecycle/FrameRole.hs")
    , ("HostBootstrap.Lifecycle.Mode", "internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs")
    , ("HostBootstrap.Lifecycle.Plan", "internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs")
    , ("HostBootstrap.Lifecycle.Prepared.Internal", "internal/handoff-implementation/HostBootstrap/Lifecycle/Prepared/Internal.hs")
    , ("HostBootstrap.Lifecycle.ReverseRootIntent", "internal/reverse-root-intent/HostBootstrap/Lifecycle/ReverseRootIntent.hs")
    , ("HostBootstrap.Lifecycle.Rooted", "internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs")
    , ("HostBootstrap.Lifecycle.Rooted.Node", "internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs")
    , ("HostBootstrap.Lifecycle.Rooted.Receipt", "internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Receipt.hs")
    , ("HostBootstrap.Lifecycle.RootedPlan", "internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs")
    , ("HostBootstrap.Lifecycle.RootedPlan.Internal", "internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs")
    , ("HostBootstrap.Lifecycle.Session", "internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs")
    , ("HostBootstrap.Lifecycle.Session.Testing", "src/HostBootstrap/Lifecycle/Session/Testing.hs")
    , ("HostBootstrap.ProjectPlan", "internal/handoff-implementation/HostBootstrap/ProjectPlan.hs")
    , ("HostBootstrap.ProjectPlan.Construct", "src/HostBootstrap/ProjectPlan/Construct.hs")
    , ("HostBootstrap.ProjectPlan.Construct.Internal", "internal/handoff-implementation/HostBootstrap/ProjectPlan/Construct/Internal.hs")
    , ("HostBootstrap.ProjectPlan.Frame", "internal/handoff-implementation/HostBootstrap/ProjectPlan/Frame.hs")
    , ("HostBootstrap.ProjectPlan.Handoff.Internal", "internal/handoff-implementation/HostBootstrap/ProjectPlan/Handoff/Internal.hs")
    , ("HostBootstrap.ProjectPlan.Projection.Internal", "internal/handoff-implementation/HostBootstrap/ProjectPlan/Projection/Internal.hs")
    , ("HostBootstrap.ProjectPlan.Snapshot", "src/HostBootstrap/ProjectPlan/Snapshot.hs")
    , ("HostBootstrap.Step", "internal/handoff-implementation/HostBootstrap/Step.hs")
    , ("HostBootstrap.Teardown", "internal/handoff-implementation/HostBootstrap/Teardown.hs")
    , ("HostBootstrap.Teardown.Internal", "internal/handoff-implementation/HostBootstrap/Teardown/Internal.hs")
    ]

readModuleSource :: FilePath -> String -> IO String
readModuleSource packageRoot moduleName = requiredModulePath packageRoot moduleName >>= readFile'

requiredModuleExports :: String -> String -> IO [String]
requiredModuleExports moduleName source =
    case SourceGuard.moduleExportTokens moduleName source of
        Nothing ->
            assertFailure
                (moduleName <> " has no lexically visible explicit export list")
                >> pure []
        Just exports -> pure exports

modulesExporting :: String -> [(String, [String])] -> [String]
modulesExporting exported =
    sort
        . map fst
        . filter (elem exported . snd)

containsTokenSequence :: (Eq token) => [token] -> [token] -> Bool
containsTokenSequence [] _observed = True
containsTokenSequence _expected [] = False
containsTokenSequence expected observed@(_ : rest) =
    tokenPrefix expected observed || containsTokenSequence expected rest
  where
    tokenPrefix [] _ = True
    tokenPrefix _ [] = False
    tokenPrefix (wanted : wantedRest) (actual : actualRest) =
        wanted == actual && tokenPrefix wantedRest actualRest

definitionUsesIdentifier :: String -> String -> IO Bool
definitionUsesIdentifier wanted source = do
    names <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
    clauses <- traverse definitionClauses [name | name@(first : _) <- names, isLower first || first == '_']
    pure (any (elem wanted) (concat clauses))
  where
    definitionClauses name = case SourceGuard.haskellDefinitionClauseTokens name source of
        Right tokens -> pure tokens
        -- Record selectors and class method signatures are named declarations
        -- without a top-level value body. They cannot call the runner.
        Left missing | missing == "value definition missing: " <> name -> pure []
        Left failure -> assertFailure failure

requiredSourceSection :: String -> String -> String -> String -> IO String
requiredSourceSection = requiredSourceSectionWith False

-- Include a genuine opening declaration when the retained scope owns its
-- signature or data header, as well as the body that follows it.
requiredSourceSectionFrom :: String -> String -> String -> String -> IO String
requiredSourceSectionFrom = requiredSourceSectionWith True

requiredSourceSectionWith :: Bool -> String -> String -> String -> String -> IO String
requiredSourceSectionWith includeOpening label opening closing source =
    case sourceSection includeOpening opening closing source of
        Nothing ->
            assertFailure
                ( label
                    <> " is not bounded by the expected source markers "
                    <> show opening
                    <> " and "
                    <> show closing
                )
                >> pure ""
        Just section -> pure section

sourceSection :: Bool -> String -> String -> String -> Maybe String
sourceSection includeOpening opening closing source
    | null (normalizeHaskellSource opening) || null (normalizeHaskellSource closing) = Nothing
    | otherwise = do
        afterOpening <- dropThrough opening (SourceGuard.stripHaskellComments source)
        section <- takeBefore closing afterOpening
        pure (if includeOpening then opening <> section else section)

dropThrough :: String -> String -> Maybe String
dropThrough needle = go
  where
    go [] = Nothing
    go remaining@(_character : rest)
        | needle `isPrefixOf` remaining = Just (drop (length needle) remaining)
        | otherwise = go rest

takeBefore :: String -> String -> Maybe String
takeBefore needle = go []
  where
    go _ [] = Nothing
    go reversed remaining@(character : rest)
        | needle `isPrefixOf` remaining = Just (reverse reversed)
        | otherwise = go (character : reversed) rest

assertRequiredMembers :: String -> [String] -> [String] -> IO ()
assertRequiredMembers label required observed =
    let missing = filter (`notElem` observed) required
     in assertBool
            (label <> " missing " <> show missing <> "; observed " <> show observed)
            (null missing)

assertContains :: String -> String -> String -> IO ()
assertContains label expected source =
    assertBool
        (label <> " is missing source shape: " <> show expected)
        (containsSourceFragment expected source)

normalizeHaskellSource :: String -> String
normalizeHaskellSource = SourceGuard.normalizeWhitespace . SourceGuard.stripHaskellComments

containsSourceFragment :: String -> String -> Bool
containsSourceFragment expected source =
    normalizeHaskellSource expected `isInfixOf` normalizeHaskellSource source

assertAbsent :: String -> String -> String -> IO ()
assertAbsent label forbidden source =
    assertBool
        (label <> ": " <> show forbidden)
        (not (forbidden `isInfixOf` source))

assertFragmentsInOrder :: String -> [String] -> String -> IO ()
assertFragmentsInOrder label fragments source =
    assertBool
        (label <> " is missing or misorders source shapes: " <> show fragments)
        (sourceFragmentsInOrder fragments source)

sourceFragmentsInOrder :: [String] -> String -> Bool
sourceFragmentsInOrder fragments source = go (normalizeHaskellSource source) (map normalizeHaskellSource fragments)
  where
    go _ [] = True
    go remainingSource (fragment : remaining) =
        case dropThrough fragment remainingSource of
            Nothing -> False
            Just after -> go after remaining

{- | The complete public package required for one recovered-plan reconstruction.

The indices are deliberately retained in one value so the success test can pin
the reconstructed 'ProjectPlan' to the exact @planId@ generated by existing
snapshot admission.
-}
data RecoveredProjectPlanInputs projectId specDigest planDigest planId brokerGeneration rootId configId
    = RecoveredProjectPlanInputs
        ( RecoveredProductionLifecycleProfile
            projectId
            specDigest
            planDigest
            planId
            brokerGeneration
        )
        (CanonicalProjectRoot (Production projectId) rootId)
        (VerifiedPlanSnapshot (Production projectId) specDigest planDigest)
        (BoundPlanSnapshot (Production projectId) specDigest planDigest planId)
        (PlanDigestBinding (Production projectId) specDigest planDigest planId)
        ( ValidatedConfig
            (Production projectId)
            specDigest
            configId
            (Fixture.ProjectConfig (Production projectId))
        )
        ( NonEmpty
            ( PlanDraft
                (Production projectId)
                specDigest
                (Fixture.ProjectConfig (Production projectId))
            )
        )

recoverProjectPlan ::
    RecoveredProjectPlanInputs
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration
        rootId
        configId ->
    ( ProjectPlan
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
      result
    ) ->
    Either PlanError result
recoverProjectPlan
    (RecoveredProjectPlanInputs profile root verified bound binding config drafts) =
        withRecoveredProductionProjectPlan
            profile
            root
            verified
            bound
            binding
            config
            drafts

recoveredSnapshot ::
    ProjectPlan
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
    StablePlanSnapshot
recoveredSnapshot = renderSnapshot

assertRetainedMembershipEncoding :: IO ()
assertRetainedMembershipEncoding =
    withRecoveredProjectPlanCandidateFixture declared fixtureServiceRegistry $ \_store _project profile root verified bound binding candidateSpec candidateConfig -> do
        let project = recoveredProductionProfileProjectName profile
            store = recoveredProductionProfileStoreIdentity profile
            epoch = recoveredProductionProfileEpoch profile
            expected = recoveredProductionProfilePlanDigest profile
            codec = finalizedProjectCodec candidateSpec
        drafts <- expectRight (projectPlanDrafts candidateSpec root candidateConfig)
        recoveredProjectUpCandidateDiffers profile candidateConfig drafts @?= Right False
        freshAdmission <- expectRight $
            TestLifecyclePlan.withProspectiveProjectPlanKernel "production" epoch project store candidateConfig drafts $ \plan _ _ ->
                TestLifecyclePlan.withProjectedProjectPlanKernel plan "/guest" candidateConfig singletonPlan $ \child _ ->
                    (renderSnapshot plan, renderSnapshot child)
        (fresh, freshProjection) <- expectRight freshAdmission
        stablePlanSnapshotFormatVersion fresh @?= 12
        stablePlanSnapshotFormatVersion freshProjection @?= 12
        let receive digest =
                TestLifecyclePlan.withChildProjectPlanKernel "production" epoch project store digest candidateConfig drafts $ \plan _ ->
                    renderSnapshot plan
        oldChild <- expectRight (receive expected)
        stablePlanSnapshotFormatVersion oldChild @?= 11
        stablePlanSnapshotBytes oldChild @?= recoveredProductionProfileCanonicalBytes profile
        receive (stablePlanSnapshotDigest fresh) @?= Right fresh
        continuation <- expectRight $
            withRecoveredProductionProjectPlanInputs profile root candidateSpec candidateConfig $ \_ config exactDrafts ->
                withRecoveredProductionProjectPlan profile root verified bound binding config exactDrafts $ \plan ->
                    TestLifecyclePlan.withProjectedProjectPlanKernel plan "/guest" config declared $ \child _ ->
                        (renderSnapshot plan, renderSnapshot child)
        projectedAdmission <- expectRight continuation
        (retained, projected) <- expectRight projectedAdmission
        stablePlanSnapshotBytes retained @?= recoveredProductionProfileCanonicalBytes profile
        stablePlanSnapshotFormatVersion projected @?= 11
        let changed = (validatedConfigValue candidateConfig){Fixture.dockerfile = "other.Dockerfile"}
        changedResult <- withValidatedConfig codec changed $ \_wire config -> do
            changedDrafts <- expectRight (projectPlanDrafts candidateSpec root config)
            recoveredProjectUpCandidateDiffers profile config changedDrafts @?= Right True
        expectRight changedResult
  where
    declared = expectStepPlan (map withoutOwnResourceRecord (NonEmpty.toList (stepPlanSteps singletonPlan)))

assertNativeProviderReverseEncoding :: IO ()
assertNativeProviderReverseEncoding =
    withFoundation $ \_codec profile root config -> do
        ordinary <- snapshotFor profile root config (expectStepPlan ordered)
        withAdmittedProjectPlan profile root config (expectStepPlan (map withNativeProviderReverse ordered)) $ \plan -> do
            let native = renderSnapshot plan
                snapshot = Fixture.canonicalSnapshotFromProjectPlan plan
                expected = stablePlanSnapshotDigest ordinary
                bytes = stablePlanSnapshotBytes native
                oldVersion = ByteString.take 18 bytes <> encodedWord64 12 <> ByteString.drop 26 bytes
                oldDigest = stablePlanSnapshotSpecDigest native <> ":" <> sha256Text oldVersion
            stablePlanSnapshotFormatVersion native @?= 13
            assertBool "the same work reproduces its installed digest" (TestLifecyclePlan.projectPlanMatchesRecordedDigestKernel expected plan)
            TestLifecyclePlan.canonicalPlanRecoveryFramesKernel snapshot
                @?= Right [("host", ["core:deploy-vm"], "native-provider", 1), ("host", ["core:copy-source", alias], "native-provider", 1)]
            TestLifecyclePlan.canonicalPlanResourceMembersKernel snapshot
                @?= Right [("host", "core:copy-source"), ("host", "core:deploy-vm"), ("host", alias)]
            case TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel (stablePlanSnapshotSpecDigest native) oldDigest (Just (stablePlanSnapshotConfigDigest native)) (Just oldVersion) of
                Left failure -> assertBool "an older format refuses the native adapter" ("reverse adapter" `Text.isInfixOf` failure)
                Right _ -> assertFailure "the native adapter was read under an older encoding"
        case mkStepPlan [withNativeProviderReverse (contextInitStep "config" host changes)] of
            Left (InvalidNativeProviderReverse (CoreStepIdentity ContextInitId)) -> pure ()
            other -> assertFailure ("expected a refusal for native reverse on a config step, got " <> show (either Just (const Nothing) other))
  where
    host = StepFrame "host" "Host"
    alias = "core:deploy-vm/core:copy-source/guest-alias"
    changes = const (pure StepChanged)
    reverseStep = reversedBy (\_ _ -> pure TeardownReleased)
    ordered =
        [ reverseStep (deployVMStep "provider" host changes)
        , reverseStep (projectsOperation (Text.unpack alias) (copySourceStep "share" host changes))
        ]

assertRecoveryMismatch :: Text.Text -> Either PlanError () -> IO ()
assertRecoveryMismatch expectedSubject outcome =
    case outcome of
        Left (PlanRecoveryEvidenceMismatch observedSubject _expected _observed)
            | observedSubject == expectedSubject -> pure ()
        other -> assertFailure ("expected recovered-plan refusal for " <> show expectedSubject <> ", observed " <> show other)

assertRecoveryMismatchExact :: Text.Text -> Text.Text -> Text.Text -> Either PlanError () -> IO ()
assertRecoveryMismatchExact subject expected observed outcome =
    outcome @?= Left (PlanRecoveryEvidenceMismatch subject expected observed)

readAllProtectedRecords :: ProtectedStore -> IO [Maybe (RecordKey, ProtectedRecord)]
readAllProtectedRecords store = do
    observed <-
        withProtectedEntry store $ \session -> do
            listed <- listProtectedRecords session
            case listed of
                Left failure -> pure (Left failure)
                Right keys -> do
                    records <-
                        traverse
                            ( \key ->
                                fmap
                                    (fmap (fmap ((,) key)))
                                    (readProtectedRecord session key)
                            )
                            keys
                    pure (sequence records)
    either (fail . show) pure observed

withRecoveredProjectPlanFixture ::
    ( forall projectId brokerGeneration specDigest planDigest planId rootId configId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      RecoveredProjectPlanInputs
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration
        rootId
        configId ->
      IO result
    ) ->
    IO result
withRecoveredProjectPlanFixture use =
    withRecoveredProjectPlanCandidateFixture
        singletonPlan
        fixtureServiceRegistry
        ( \store project profile root verified bound binding candidateSpec candidateConfig ->
            case withRecoveredProductionProjectPlanInputs
                profile
                root
                candidateSpec
                candidateConfig
                ( \_recoveredSpec recoveredConfig recoveredDrafts ->
                    use
                        store
                        project
                        ( RecoveredProjectPlanInputs
                            profile
                            root
                            verified
                            bound
                            binding
                            recoveredConfig
                            recoveredDrafts
                        )
                ) of
                Left failure -> fail (show failure)
                Right action -> action
        )

withRecoveredProjectPlanCandidateFixture ::
    StepPlan ->
    ServiceRegistry Fixture.ProjectConfig ->
    ( forall
        projectId
        brokerGeneration
        recoveredSpecDigest
        planDigest
        planId
        rootId
        candidateSpecDigest
        candidateConfigId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      RecoveredProductionLifecycleProfile
        projectId
        recoveredSpecDigest
        planDigest
        planId
        brokerGeneration ->
      CanonicalProjectRoot (Production projectId) rootId ->
      VerifiedPlanSnapshot
        (Production projectId)
        recoveredSpecDigest
        planDigest ->
      BoundPlanSnapshot
        (Production projectId)
        recoveredSpecDigest
        planDigest
        planId ->
      PlanDigestBinding
        (Production projectId)
        recoveredSpecDigest
        planDigest
        planId ->
      FinalizedProjectSpec
        (Production projectId)
        candidateSpecDigest
        Fixture.ProjectConfig ->
      ValidatedConfig
        (Production projectId)
        candidateSpecDigest
        candidateConfigId
        (Fixture.ProjectConfig (Production projectId)) ->
      IO result
    ) ->
    IO result
withRecoveredProjectPlanCandidateFixture = withRecoveredProjectPlanCandidateFixtureUsing fixtureServiceRegistry

{- | The default fixture records `fixtureServiceRegistry`; this variant lets a
test choose the recorded registry independently of the candidate registry.
-}
withRecoveredProjectPlanCandidateFixtureUsing ::
    ServiceRegistry Fixture.ProjectConfig ->
    StepPlan ->
    ServiceRegistry Fixture.ProjectConfig ->
    ( forall
        projectId
        brokerGeneration
        recoveredSpecDigest
        planDigest
        planId
        rootId
        candidateSpecDigest
        candidateConfigId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      RecoveredProductionLifecycleProfile
        projectId
        recoveredSpecDigest
        planDigest
        planId
        brokerGeneration ->
      CanonicalProjectRoot (Production projectId) rootId ->
      VerifiedPlanSnapshot
        (Production projectId)
        recoveredSpecDigest
        planDigest ->
      BoundPlanSnapshot
        (Production projectId)
        recoveredSpecDigest
        planDigest
        planId ->
      PlanDigestBinding
        (Production projectId)
        recoveredSpecDigest
        planDigest
        planId ->
      FinalizedProjectSpec
        (Production projectId)
        candidateSpecDigest
        Fixture.ProjectConfig ->
      ValidatedConfig
        (Production projectId)
        candidateSpecDigest
        candidateConfigId
        (Fixture.ProjectConfig (Production projectId)) ->
      IO result
    ) ->
    IO result
withRecoveredProjectPlanCandidateFixtureUsing recordedServices candidatePlan candidateServices use =
    withSnapshotPlanUsing recordedServices singletonPlan $ \store project rootAuthority unbound _persistedSpec root config _drafts plan -> do
        persisted <-
            withPersistedPlanSnapshot
                rootAuthority
                unbound
                plan
                (\_verified _bound _binding _boundLease _active -> pure ())
        either (fail . show) pure persisted
        admitted <-
            withBoundPlanSnapshot
                store
                project
                (\_closeKey -> assertFailure "the recovered-plan fixture entered the terminal callback")
                ( \exactRoot modeLease boundLease verified bound binding recovery ->
                    case withRecoveredProductionLifecycleProfile
                        exactRoot
                        modeLease
                        boundLease
                        verified
                        bound
                        binding
                        recovery
                        ( \profile ->
                            withProductionProjectCodec $ \candidateBaseCodec ->
                                withFinalizedProjectSpec
                                    candidateBaseCodec
                                    candidateServices
                                    (\_ _ -> Right candidatePlan)
                                    Fixture.refusingForwardChildPlan
                                    ( \candidateSpec -> do
                                        candidate <-
                                            withValidatedConfig
                                                (finalizedProjectCodec candidateSpec)
                                                (validatedConfigValue config)
                                                ( \_wire candidateConfig ->
                                                    use
                                                        store
                                                        project
                                                        profile
                                                        root
                                                        verified
                                                        bound
                                                        binding
                                                        candidateSpec
                                                        candidateConfig
                                                )
                                        either fail pure candidate
                                    )
                        ) of
                        Left failure -> fail (show failure)
                        Right action -> action
                )
        either (fail . show) pure admitted

pairedSnapshotEvidence ::
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    IO (Text.Text, Text.Text, ByteString.ByteString)
pairedSnapshotEvidence verified bound _binding =
    pure
        ( planSnapshotSpecDigest verified
        , planSnapshotPlanDigest verified
        , boundPlanSnapshotBytes bound
        )

exerciseFinalizedSpec ::
    LifecycleProfile scope ->
    FinalizedProjectSpec scope specDigest Fixture.ProjectConfig ->
    FilePath ->
    Fixture.ProjectConfig scope ->
    IO (Text.Text, [(StepIdentity, Text.Text)])
exerciseFinalizedSpec profile spec directory value = do
    rooted <-
        withCanonicalProjectRoot
            (directory </> "fixture.dhall")
            directory
            ( \root -> do
                admitted <-
                    withValidatedConfig
                        (finalizedProjectCodec spec)
                        value
                        ( \_wire validated -> do
                            let expectedDigest =
                                    projectCodecSpecDigest
                                        (finalizedProjectCodec spec)
                            validatedConfigSpecDigest validated @?= expectedDigest
                            drafts <- expectRight (projectPlanDrafts spec root validated)
                            steps <-
                                expectRight $
                                    withProjectPlan profile root validated drafts $ \plan ->
                                        [ (plannedStepIdentity node, plannedStepLabel node)
                                        | node <- NonEmpty.toList (forward plan)
                                        ]
                            finalizedServiceVariantNames
                                (finalizedProjectServices spec)
                                @?= ["probe"]
                            pure (expectedDigest, steps)
                        )
                either fail pure admitted
            )
    either (fail . show) pure rooted

fixtureServiceRegistry :: ServiceRegistry Fixture.ProjectConfig
fixtureServiceRegistry = metadataServiceRegistry "probe"

alternateFixtureServiceRegistry :: ServiceRegistry Fixture.ProjectConfig
alternateFixtureServiceRegistry = metadataServiceRegistry "alternate-probe"

-- These registries exercise finalization identity with an empty effect row.
-- Any backend dispatch would violate the fixture's declared purpose.
metadataServiceRegistry :: String -> ServiceRegistry Fixture.ProjectConfig
metadataServiceRegistry name =
    singletonServiceRegistry
        ( serviceProgramDefinition
            (either (error . show) id (serviceId name))
            (\_ -> Right (Just ()))
            NoEffects
            resources
            (backend :: ServiceBackend ())
            (const (pure ()))
        )
  where
    resources =
        ServiceResourceBackend
            { serviceRolePlanDraft = either (error . show) id $ do
                request <- mkRoleResourceRequest "metadata" False
                rolePlanDraft [request]
            , servicePrerequisite = pure PrereqSatisfied
            , serviceAcquireResource = \_ -> pure Acquired
            , serviceProbeResource = \_ -> pure ProbeReadyNow
            , serviceReleaseResource = \_ -> pure Released
            }
    backend =
        ServiceBackend
            { backendServe = \_ -> fail "NoEffects fixture dispatched listen"
            , backendCallDigest = \_ _ -> Nothing
            , backendWorkDigest = \_ _ -> Nothing
            , backendCall = \_ _ -> fail "NoEffects fixture dispatched call"
            , backendWork = \_ _ -> fail "NoEffects fixture dispatched work"
            }

withFoundation ::
    ( forall projectId specDigest rootId configId.
      ProjectCodec (Production projectId) specDigest Fixture.ProjectConfig ->
      LifecycleProfile (Production projectId) ->
      CanonicalProjectRoot (Production projectId) rootId ->
      ValidatedConfig
        (Production projectId)
        specDigest
        configId
        (Fixture.ProjectConfig (Production projectId)) ->
      IO result
    ) ->
    IO result
withFoundation = withFoundationAt "."

withFoundationAt ::
    FilePath ->
    ( forall projectId specDigest rootId configId.
      ProjectCodec (Production projectId) specDigest Fixture.ProjectConfig ->
      LifecycleProfile (Production projectId) ->
      CanonicalProjectRoot (Production projectId) rootId ->
      ValidatedConfig (Production projectId) specDigest configId (Fixture.ProjectConfig (Production projectId)) ->
      IO result
    ) ->
    IO result
withFoundationAt sourceRoot use =
    withSystemTempDirectory "hostbootstrap-project-plan" $ \directory -> do
        store <- openProtectedStore (directory </> "protected") >>= either (fail . show) pure
        Fixture.withFixtureInstalledProject $ \(project :: InstalledProjectIdentity projectId) -> do
            rooted <-
                withCanonicalProjectRoot
                    (directory </> "fixture.dhall")
                    sourceRoot
                    ( \(root :: CanonicalProjectRoot (Production projectId) rootId) ->
                        withProductionRoot store project ProjectUp $ \productionRoot -> do
                            opened <-
                                withProductionLifecycleProfile
                                    (rootScopeAuthority (productionRootAuthority productionRoot))
                                    (productionActiveMode (productionRootModeLease productionRoot))
                                    (productionRootUnboundLease productionRoot)
                                    ( \profile ->
                                        withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \codec -> do
                                            let value =
                                                    Fixture.defaultProjectConfig
                                                        (installedProjectName project)
                                                        (Text.pack (canonicalProjectRootPath root))
                                                        Context.HostOrchestrator
                                            validated <-
                                                withValidatedConfig codec value $ \_wire config ->
                                                    use codec profile root config
                                            either fail pure validated
                                    )
                            case opened of
                                Left failure -> pure (Left (ModeAuthorityFailure failure))
                                Right action -> Right <$> action
                    )
            admitted <- either (fail . show) pure rooted
            either (fail . show) pure admitted

withSnapshotPlan ::
    StepPlan ->
    ( forall projectId brokerGeneration specDigest rootId configId planId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
      UnboundRunLease (Production projectId) brokerGeneration ->
      FinalizedProjectSpec
        (Production projectId)
        specDigest
        Fixture.ProjectConfig ->
      CanonicalProjectRoot (Production projectId) rootId ->
      ValidatedConfig
        (Production projectId)
        specDigest
        configId
        (Fixture.ProjectConfig (Production projectId)) ->
      NonEmpty
        ( PlanDraft
            (Production projectId)
            specDigest
            (Fixture.ProjectConfig (Production projectId))
        ) ->
      ProjectPlan
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
      IO result
    ) ->
    IO result
withSnapshotPlan = withSnapshotPlanUsing fixtureServiceRegistry

{- | The default fixture records `fixtureServiceRegistry`; this variant lets a
test choose the registry retained by the recorded finalization.
-}
withSnapshotPlanUsing ::
    ServiceRegistry Fixture.ProjectConfig ->
    StepPlan ->
    ( forall projectId brokerGeneration specDigest rootId configId planId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
      UnboundRunLease (Production projectId) brokerGeneration ->
      FinalizedProjectSpec
        (Production projectId)
        specDigest
        Fixture.ProjectConfig ->
      CanonicalProjectRoot (Production projectId) rootId ->
      ValidatedConfig
        (Production projectId)
        specDigest
        configId
        (Fixture.ProjectConfig (Production projectId)) ->
      NonEmpty
        ( PlanDraft
            (Production projectId)
            specDigest
            (Fixture.ProjectConfig (Production projectId))
        ) ->
      ProjectPlan
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
      IO result
    ) ->
    IO result
withSnapshotPlanUsing recordedServices stepPlan use =
    withSystemTempDirectory "hostbootstrap-plan-digest-binding" $ \directory -> do
        store <- openProtectedStore (directory </> "protected") >>= either (fail . show) pure
        Fixture.withFixtureInstalledProject $ \(project :: InstalledProjectIdentity projectId) -> do
            rooted <-
                withCanonicalProjectRoot
                    (directory </> "fixture.dhall")
                    "."
                    ( \(root :: CanonicalProjectRoot (Production projectId) rootId) ->
                        withProductionRoot store project ProjectUp $ \productionRoot -> do
                            let unbound = productionRootUnboundLease productionRoot
                            opened <-
                                withProductionLifecycleProfile
                                    (rootScopeAuthority (productionRootAuthority productionRoot))
                                    (productionActiveMode (productionRootModeLease productionRoot))
                                    unbound
                                    ( \profile ->
                                        withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \baseCodec ->
                                            withFinalizedProjectSpec
                                                baseCodec
                                                recordedServices
                                                (\_ _ -> Right stepPlan)
                                                Fixture.refusingForwardChildPlan
                                                ( \spec -> do
                                                    let value =
                                                            Fixture.defaultProjectConfig
                                                                (installedProjectName project)
                                                                (Text.pack (canonicalProjectRootPath root))
                                                                Context.HostOrchestrator
                                                    validated <-
                                                        withValidatedConfig
                                                            (finalizedProjectCodec spec)
                                                            value
                                                            ( \_wire config -> do
                                                                drafts <- expectRight (projectPlanDrafts spec root config)
                                                                action <-
                                                                    expectRight
                                                                        ( withProjectPlan
                                                                            profile
                                                                            root
                                                                            config
                                                                            drafts
                                                                            ( use
                                                                                store
                                                                                project
                                                                                (productionRootAuthority productionRoot)
                                                                                unbound
                                                                                spec
                                                                                root
                                                                                config
                                                                                drafts
                                                                            )
                                                                        )
                                                                action
                                                            )
                                                    either fail pure validated
                                                )
                                    )
                            case opened of
                                Left failure -> pure (Left (ModeAuthorityFailure failure))
                                Right action -> Right <$> action
                    )
            admitted <- either (fail . show) pure rooted
            either (fail . show) pure admitted

writeRawPlanSnapshot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    Text.Text ->
    Text.Text ->
    Text.Text ->
    Text.Text ->
    ByteString.ByteString ->
    IO ()
writeRawPlanSnapshot store project runName specDigest planDigest configDigest canonicalBytes = do
    key <-
        either
            (fail . show)
            pure
            (fixtureSnapshotKey project runName)
    written <-
        withProtectedEntry store $ \session ->
            fmap
                (fmap (const ()))
                ( compareAndSwapProtectedRecord
                    session
                    key
                    ExpectAbsent
                    payload
                )
    either (fail . show) pure written
  where
    payload =
        LazyByteString.toStrict
            ( Builder.toLazyByteString
                ( Builder.byteString "HOSTBOOTSTRAP-SNAPSHOT"
                    <> Builder.word64BE 1
                    <> Builder.word64BE 1
                    <> encodeSnapshotText specDigest
                    <> encodeSnapshotText planDigest
                    <> Builder.word8 1
                    <> encodeSnapshotText configDigest
                    <> encodeSnapshotBytes canonicalBytes
                )
            )

fixtureSnapshotKey :: InstalledProjectIdentity projectId -> Text.Text -> Either ProtectedError RecordKey
fixtureSnapshotKey project runName = do
    encodedProject <- mkRecordName (installedProjectName project)
    encodedRun <- mkRecordName runName
    mkRecordKey ("snapshot." <> encodedProject <> recordTupleSeparator <> encodedRun)

encodeSnapshotText :: Text.Text -> Builder.Builder
encodeSnapshotText = encodeSnapshotBytes . TextEncoding.encodeUtf8

encodeSnapshotBytes :: ByteString.ByteString -> Builder.Builder
encodeSnapshotBytes bytes =
    Builder.word64BE (fromIntegral (ByteString.length bytes))
        <> Builder.byteString bytes

draftsFor ::
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId config ->
    StepPlan ->
    IO (NonEmpty (PlanDraft scope specDigest config))
draftsFor root config plan =
    expectRight
        (planDraftsFromValidatedBuilder root config (\_ _ -> Right plan))

withAdmittedProjectPlan ::
    LifecycleProfile scope ->
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    StepPlan ->
    (forall planId. ProjectPlan scope specDigest planId configId cfg -> IO result) ->
    IO result
withAdmittedProjectPlan profile root config plan use = do
    drafts <- draftsFor root config plan
    action <- expectRight (withProjectPlan profile root config drafts use)
    action

snapshotFor ::
    LifecycleProfile scope ->
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    StepPlan ->
    IO StablePlanSnapshot
snapshotFor profile root config plan =
    withAdmittedProjectPlan profile root config plan (pure . renderSnapshot)

singletonPlan :: StepPlan
singletonPlan =
    expectStepPlan
        [ contextInitStep
            "context"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        ]

jointFinalizationPlan :: StepPlan
jointFinalizationPlan =
    expectStepPlan
        [ contextInitStep "first root step" frame (const (pure StepChanged))
        , ensureStep "ghc" "second tool step" frame (const (pure StepChanged))
        ]
  where
    frame = StepFrame "host" "Host"

guestOnlyPlan :: StepPlan
guestOnlyPlan =
    expectStepPlan
        [ ensureStep
            "ghc"
            "ensure ghc"
            (StepFrame "guest" "Guest")
            (const (pure StepChanged))
        ]

relabelledHostPlan :: StepPlan
relabelledHostPlan =
    expectStepPlan
        [ ensureStep
            "ghc"
            "ensure ghc"
            (StepFrame "host" "Relabelled host")
            (const (pure StepChanged))
        ]

hostWithPostHandoffPlan :: StepPlan
hostWithPostHandoffPlan =
    expectStepPlan
        [ contextInitStep
            "context"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        , postHandoffStep
            "verify"
            "verify after handoff"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        ]

topologyFixturePlan :: StepPlan
topologyFixturePlan =
    expectStepPlan
        [ descendsVia
            localContext
            ( contextInitStep
                "context"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        , ensureStep
            "ghc"
            "ensure ghc"
            (StepFrame "guest" "Guest")
            (const (pure StepChanged))
        ]

closedResourceFamilyPlan :: StepPlan
closedResourceFamilyPlan =
    expectStepPlan
        [ deployVMStep
            "provider"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        , copySourceStep
            "durable share"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        , ensureStep
            "docker"
            "Docker daemon"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        , projectStep
            (either error id (projectStepId "deploy-object-store"))
            PreserveOnReverse
            "object store"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        , projectStep
            (either error id (projectStepId "deploy-registry"))
            PreserveOnReverse
            "registry"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        , deployKindStep
            "cluster"
            (StepFrame "host" "Host")
            (const (pure StepChanged))
        ]

-- The provider is authored at the host frame and declares its resource at the one immediate child.
childProviderProjectionPlan :: StepPlan
childProviderProjectionPlan =
    expectStepPlan
        [ descendsVia
            localContext
            ( declaresProviderResource
                providerResourceAtImmediateChild
                ( deployVMStep
                    "provider"
                    (StepFrame "host" "Host")
                    (const (pure StepChanged))
                )
            )
        , projectsOperation
            "core:deploy-vm/core:copy-source/guest-alias"
            ( copySourceStep
                "durable share"
                (StepFrame "guest" "Guest")
                (const (pure StepChanged))
            )
        , deployKindStep
            "cluster"
            (StepFrame "guest" "Guest")
            (const (pure StepChanged))
        ]

-- A project-keyed provider that declares its resource at the current frame.
directDeclaredProviderPlan :: StepPlan
directDeclaredProviderPlan =
    expectStepPlan
        [ descendsVia
            localContext
            ( declaresProviderResource
                providerResourceAtCurrentFrame
                ( projectStep
                    (either error id (projectStepId "direct-provider"))
                    ProjectManagedReverse
                    "reserve direct provider"
                    (StepFrame "host" "Host")
                    (const (pure StepChanged))
                )
            )
        , ensureStep "guest" "guest" (StepFrame "guest" "Guest") (const (pure StepChanged))
        ]

resourceProjectionPlan :: StepPlan
resourceProjectionPlan =
    expectStepPlan
        [ descendsVia
            localContext
            ( deployVMStep
                "provider"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        , projectsOperation
            "core:deploy-vm/core:copy-source/guest-alias"
            ( copySourceStep
                "durable share"
                (StepFrame "provider" "Provider")
                (const (pure StepChanged))
            )
        , deployKindStep
            "cluster"
            (StepFrame "provider" "Provider")
            (const (pure StepChanged))
        ]

-- Keep both resources valid while the share has no earlier provider dependency.
-- The later cluster admits both resources, in the opposite order to the alias.
shareBeforeProviderResourcePlan :: StepPlan
shareBeforeProviderResourcePlan =
    expectStepPlan
        [ copySourceStep "durable share" frame (const (pure StepChanged))
        , deployVMStep "provider" frame (const (pure StepChanged))
        , deployKindStep "cluster" frame (const (pure StepChanged))
        ]
  where
    frame = StepFrame "host" "Host"

chartWorkloadPlan :: Text.Text -> StepPlan
chartWorkloadPlan = chartWorkloadPlanAt "service"

chartWorkloadPlanAt :: Text.Text -> Text.Text -> StepPlan
chartWorkloadPlanAt activationFrame workloadDigest =
    expectStepPlan
        [ deployKindStep
            "cluster"
            (StepFrame "cluster" "Cluster")
            (const (pure StepChanged))
        , declaresChartWorkloadResource
            (Fixture.chartWorkloadFixture "sha256:chart" "demo" "demo-system" "sha256:values" "registry.example/demo@sha256:image" "workload/demo" workloadDigest activationFrame "api" ["namespace:demo-system", "deployment:demo"])
            ( deployChartStep
                "workload"
                (StepFrame "cluster" "Cluster")
                (const (pure StepChanged))
            )
        ]

serviceActivationPlan :: Text.Text -> Text.Text -> [Text.Text] -> StepPlan
serviceActivationPlan activationFrame serviceRole effects =
    expectStepPlan
        [ declaresServiceActivation
            (ActivationFrame activationFrame)
            (ServiceRole serviceRole)
            effects
            ( ensureStep
                "accelerator"
                "activate accelerator service"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        ]

doubleServiceActivationPlan :: StepPlan
doubleServiceActivationPlan =
    expectStepPlan
        [ declaresServiceActivation
            (ActivationFrame "daemon-b")
            (ServiceRole "accelerator")
            ["process-spawn"]
            ( declaresServiceActivation
                (ActivationFrame "daemon-a")
                (ServiceRole "accelerator")
                ["process-spawn"]
                ( ensureStep
                    "accelerator"
                    "activate accelerator service"
                    (StepFrame "host" "Host")
                    (const (pure StepChanged))
                )
            )
        ]

duplicateStandaloneActivationPlan :: StepPlan
duplicateStandaloneActivationPlan =
    expectStepPlan
        [ declaresServiceActivation
            (ActivationFrame "daemon-a")
            (ServiceRole "accelerator")
            ["process-spawn"]
            ( ensureStep
                "accelerator-one"
                "activate the first accelerator service"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        , declaresServiceActivation
            (ActivationFrame "daemon-a")
            (ServiceRole "accelerator")
            ["process-spawn"]
            ( ensureStep
                "accelerator-two"
                "activate the second accelerator service"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        ]

collidingServiceActivationPlan :: StepPlan
collidingServiceActivationPlan =
    case NonEmpty.toList (stepPlanSteps (chartWorkloadPlanAt "shared-service-frame" "sha256:workload")) of
        [cluster, chart] ->
            expectStepPlan
                [ cluster
                , declaresServiceActivation (ActivationFrame "shared-service-frame") (ServiceRole "accelerator") ["process-spawn"] chart
                ]
        _ -> error "chart workload fixture shape changed"

undeclaredChartPlan :: StepPlan
undeclaredChartPlan =
    expectStepPlan
        [ deployKindStep
            "cluster"
            (StepFrame "cluster" "Cluster")
            (const (pure StepChanged))
        , deployChartStep
            "workload"
            (StepFrame "cluster" "Cluster")
            (const (pure StepChanged))
        ]

declaredChartStepIn :: StepFrame -> Step
declaredChartStepIn frame =
    declaresChartWorkloadResource
        (Fixture.chartWorkloadFixture "sha256:chart" "demo" "demo-system" "sha256:values" "registry.example/demo@sha256:image" "workload/demo" "sha256:workload" "service" "api" ["namespace:demo-system", "deployment:demo"])
        ( deployChartStep
            "workload"
            frame
            (const (pure StepChanged))
        )

chartWorkloadCrossFrameClusterPlan :: StepPlan
chartWorkloadCrossFrameClusterPlan =
    expectStepPlan
        [ descendsVia localContext (deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged)))
        , deployKindStep "cluster" (StepFrame "provider" "Provider") (const (pure StepChanged))
        , descendsVia localContext (ensureStep "enter" "enter the inner frame" (StepFrame "provider" "Provider") (const (pure StepChanged)))
        , declaredChartStepIn (StepFrame "inner" "Inner")
        ]

chartWorkloadWithoutClusterPlan :: StepPlan
chartWorkloadWithoutClusterPlan =
    expectStepPlan
        [ declaresChartWorkloadResource
            (Fixture.chartWorkloadFixture "sha256:chart" "demo" "demo-system" "sha256:values" "registry.example/demo@sha256:image" "workload/demo" "sha256:workload" "service" "api" ["namespace:demo-system", "deployment:demo"])
            ( deployChartStep
                "workload"
                (StepFrame "cluster" "Cluster")
                (const (pure StepChanged))
            )
        ]

unprojectedResourcePlan :: StepPlan
unprojectedResourcePlan =
    expectStepPlan
        [ descendsVia
            localContext
            ( deployVMStep
                "provider"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        , copySourceStep
            "durable share"
            (StepFrame "provider" "Provider")
            (const (pure StepChanged))
        , deployKindStep
            "cluster"
            (StepFrame "provider" "Provider")
            (const (pure StepChanged))
        ]

projectedOperationPlan :: StepPlan
projectedOperationPlan =
    expectStepPlan
        [ projectsOperation
            "core:context-init/relation"
            ( contextInitStep
                "context"
                (StepFrame "host" "Host")
                (const (pure StepChanged))
            )
        ]

callbackReplacementPlan :: StepPlan
callbackReplacementPlan =
    expectStepPlan
        [ contextInitStep
            "context"
            (StepFrame "host" "Host")
            (const (pure StepUnchanged))
        ]

framedLabelPlan :: String -> String -> StepPlan
framedLabelPlan fid label =
    expectStepPlan
        [ contextInitStep
            "same step label"
            (StepFrame fid label)
            (const (pure StepChanged))
        ]

sha256Text :: ByteString.ByteString -> Text.Text
sha256Text payload = Text.pack (show (Hash.hashWith Hash.SHA256 payload))

encodedWord64 :: Word64 -> ByteString.ByteString
encodedWord64 =
    LazyByteString.toStrict
        . Builder.toLazyByteString
        . Builder.word64BE

framedCount :: Text.Text -> Word64 -> ByteString.ByteString
framedCount tag count =
    LazyByteString.toStrict
        ( Builder.toLazyByteString
            ( Builder.word64BE (fromIntegral (ByteString.length bytes))
                <> Builder.byteString bytes
                <> Builder.word64BE count
            )
        )
  where
    bytes = TextEncoding.encodeUtf8 tag

framedText :: Text.Text -> ByteString.ByteString
framedText = LazyByteString.toStrict . Builder.toLazyByteString . encodeSnapshotText

hexBytes :: ByteString.ByteString -> Text.Text
hexBytes = Text.pack . concatMap byteHex . ByteString.unpack
  where
    byteHex byte =
        [ ByteStringChar8.index "0123456789abcdef" (fromIntegral (byte `div` 16))
        , ByteStringChar8.index "0123456789abcdef" (fromIntegral (byte `mod` 16))
        ]

goldenSnapshotBytesHex :: FilePath -> Text.Text
goldenSnapshotBytesHex root =
    Text.concat
        [ "484f5354424f4f5453545241502d504c414e000000000000000b"
        , hexFramedText "root"
        , hexRoot root
        , "000000000000000b737065632d646967657374"
        , "000000000000001038343033636432393734356430636239000000000000000d636f6e6669672d646967657374"
        , "00000000000000403430366337353637343137313330386530623433626239633765306135333930326466626134"
        , "35313836353635623834363265633130383361613136326663340000000000000005737465707300000000000000"
        , "01000000000000000473746570000000000000001400000000000000076f7264696e616c000000000000000100"
        , "000000000000086964656e746974790000000000000009636f72652d73746570000000000000000c636f6e7465"
        , "78742d696e69740000000000000000000000000000000e696d706c656d656e746174696f6e0000000000000013"
        , "636f72652d696d706c656d656e746174696f6e000000000000000200000000000000086964656e746974790000"
        , "00000000000c636f6e746578742d696e6974000000000000000000000000000000087265766973696f6e000000"
        , "000000000100000000000000096f7065726174696f6e0000000000000011636f72653a636f6e746578742d696e"
        , "6974000000000000001470726f6a65637465642d6f7065726174696f6e73000000000000000100000000000000"
        , "1a636f72653a636f6e746578742d696e69742f72656c6174696f6e000000000000001270726f76696465722d72"
        , "65736f75726365730000000000000000"
        , hexFramedText "provider-probes"
        , "0000000000000000"
        , hexFramedText "share-probes"
        , "0000000000000000"
        , hexFramedText "alias-probes"
        , "0000000000000000"
        , hexFramedText "cluster-object-probes"
        , "0000000000000000"
        , hexFramedText "empty-child-frames"
        , "0000000000000000"
        , hexFramedText "recovery-observers"
        , "0000000000000000000000000000000f63686172742d776f726b6c6f61647300000000000000000000000000000013736572766963652d61637469766174696f6e73000000000000000000000000000000056c6162656c0000000000"
        , "000007636f6e7465787400000000000000056672616d6500000000000000020000000000000002696400000000"
        , "00000004686f737400000000000000056c6162656c0000000000000004486f7374000000000000000c64657065"
        , "6e64656e636965730000000000000000000000000000000e726576657273652d706f6c69637900000000000000"
        , "0f70726f6a6563742d6d616e616765640000000000000000000000000000000f726576657273652d6164617074"
        , "6572000000000000000f70726f6a6563742d6d616e616765640000000000000002000000000000000e696d706c"
        , "656d656e746174696f6e010000000000000013636f72652d696d706c656d656e746174696f6e00000000000000"
        , "0200000000000000086964656e74697479000000000000000c636f6e746578742d696e69740000000000000000"
        , "00000000000000087265766973696f6e000000000000000100000000000000087265766973696f6e0000000000"
        , "000001000000000000000864657363656e74730000000000000000"
        ]

hexFramedText :: Text.Text -> Text.Text
hexFramedText value =
    let bytes = TextEncoding.encodeUtf8 value
     in hexBytes
            ( LazyByteString.toStrict
                ( Builder.toLazyByteString
                    ( Builder.word64BE (fromIntegral (ByteString.length bytes))
                        <> Builder.byteString bytes
                    )
                )
            )

hexRoot :: FilePath -> Text.Text
hexRoot root =
    hexBytes
        ( LazyByteString.toStrict
            ( Builder.toLazyByteString
                ( Builder.word64BE (fromIntegral (length root) * 4)
                    <> foldMap (Builder.word32BE . fromIntegral . ord) root
                )
            )
        )

expectStepPlan :: [Step] -> StepPlan
expectStepPlan = either (error . show) id . mkStepPlan

joinPlan :: Either PlanError (Either PlanError value) -> Either PlanError value
joinPlan = either Left id

expectPlanAccepted :: Either PlanError () -> IO ()
expectPlanAccepted = either (assertFailure . show) pure

-- A real bound link, observed through the plan-described Incus guest frame,
-- which the prepared-alias fixture runs as a local frame child.
rootedAliasObservationRow :: IO ()
rootedAliasObservationRow =
    withSystemTempDirectory "root-alias-observation" $ \directory -> do
        let source = directory </> "source"
            name = "hb-root-alias"
            frame = StepFrame "host" "Host"
            aliasKey = "core:deploy-vm/core:copy-source/guest-alias"
            aliasPath = directory </> "stable-alias"
            refused label outcome = case outcome of
                Left _ -> pure ()
                Right _ -> assertFailure label
        createDirectory source
        executable <- getExecutablePath
        incus <- expectRight (mkAbsExe executable)
        self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
        let host = HostConfig (Substrate LinuxCpu Amd64) (Map.singleton Incus incus)
        _ <- FakeProvider.newProviderFixture directory "prepared-alias" FakeProvider.ProviderAnswers
        FakeProvider.writeInstances directory [(name, FakeProvider.ProviderInstance "RUNNING" "native-1" "" [] True [])]
        FakeProvider.withFakeProviderClient directory $
            withFoundationAt source $ \_codec profile root config -> do
                let sourcePath = canonicalProjectRootPath root
                    target = sourcePath </> "guest"
                    provider =
                        declaresProviderProbe
                            (IncusProviderProbe (Text.pack name) "images:ubuntu/24.04" "hb-" (directory </> "provider-state") 2 "2GiB" "12GiB")
                            (deployVMStep "provider" frame (const (pure StepChanged)))
                    share =
                        declaresAliasProbe (AliasProbeDescription aliasPath target) $
                            declaresShareProbe (ShareProbeDescription sourcePath target) $
                                projectsOperation (Text.unpack aliasKey) (copySourceStep "share" frame (const (pure StepChanged)))
                createDirectory target
                withAdmittedProjectPlan profile root config (expectStepPlan [provider, share]) $ \plan -> do
                    (identity, _) <- expectRight (TestLifecyclePlan.plannedRootProbeIdentitiesKernel plan (NonEmpty.last (forward plan)) aliasKey)
                    shareIdentity <- expectRight (TestLifecyclePlan.rootAliasShareProbeIdentityKernel plan identity)
                    store <- expectRight =<< openProtectedStore (directory </> "root-store")
                    rows <- forM [identity, shareIdentity] (writeRootAliasRecord store)
                    spec <- expectRight (ProviderAlias.mkGuestAliasSpec aliasPath target)
                    target' <- expectRight (ProviderBackend.rootedAliasTarget store plan identity rows)
                    refused "an alias that was never taken was observed" =<< ProviderAlias.observeRootedAlias host self store target'
                    taken <-
                        runShippedOwnership
                            ownershipRowForHost
                            (ProviderAlias.guestAliasOwnershipTransaction spec (ShipTakeSymbolicLink (ProviderAlias.guestAliasLinkTarget spec)))
                    case taken of
                        ShippedSymbolicLinkCreated _ -> pure ()
                        other -> assertFailure ("expected the alias to be taken, got " <> show other)
                    observed <- expectRight =<< ProviderAlias.observeRootedAlias host self store target'
                    ProviderAlias.recheckRootedAlias host self store observed >>= (@?= Right ())
                    refused "an alias without its own record was selected" (ProviderBackend.rootedAliasTarget store plan identity (drop 1 rows))
                    -- Keep the original inode allocated while constructing its replacement.
                    renameFile aliasPath (directory </> "original-alias")
                    createFileLink target aliasPath
                    refused "a replaced alias passed the root recheck" =<< ProviderAlias.recheckRootedAlias host self store observed
                    removeFile aliasPath
                    refused "a removed alias passed the root recheck" =<< ProviderAlias.recheckRootedAlias host self store observed
                    doesPathExist aliasPath >>= (@?= False)

-- Where this host's ownership row has no symbolic-link support, the shipped
-- observation the root alias route depends on refuses rather than reports.
rootedAliasObservationRefusal :: IO ()
rootedAliasObservationRefusal = do
    spec <- expectRight (ProviderAlias.mkGuestAliasSpec "/var/tmp/hb-root-alias" "/var/tmp/hb-root-alias-target")
    outcome <-
        runShippedOwnership
            ownershipRowForHost
            (ProviderAlias.guestAliasOwnershipTransaction spec (ShipObserveSymbolicLink (ProviderAlias.guestAliasLinkTarget spec)))
    case outcome of
        ShippedRefused _ -> pure ()
        other -> assertFailure ("expected the shipped observation to refuse, got " <> show other)

writeRootAliasRecord :: ProtectedStore -> TestLifecyclePlan.RootProbeIdentity -> IO TestRootedSession.RootedResourceObservation
writeRootAliasRecord store identity = do
    let (digest, frameId, operation, _) = TestLifecyclePlan.rootProbeIdentityCoordinatesKernel identity
        bytes = ByteString.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, TextEncoding.encodeUtf8 frameId, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
    keyText <- expectRight (Reconcile.resourceRecordKey digest frameId operation)
    key <- expectRight (mkRecordKey keyText)
    _ <- expectRight =<< withProtectedEntry store (\protected -> compareAndSwapProtectedRecord protected key ExpectAbsent bytes)
    expectRight =<< expectRight =<< withProtectedEntry store (\protected -> Right <$> TestRootedSession.observeRootedResourceInEntryKernel protected frameId digest operation)
