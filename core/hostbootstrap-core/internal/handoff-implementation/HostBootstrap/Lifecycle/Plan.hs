{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

{- | Canonical, non-secret lifecycle-plan snapshots.

The encoder is deliberately independent of 'Show' instances and delimiter
joining. Every variable-width value is length-framed, every list carries an
explicit count, and the fixed header carries a format version. Executable
callbacks are not serializable and are never inspected or rendered. Instead,
the snapshot records closed implementation and reverse-adapter identities made
from the step's typed identity, declared reverse shape, and explicit positive
implementation/adapter revisions.

The exact canonical project root is length-framed into the snapshot before the
plan identities. Configuration enters this representation only through the
specification and configuration digests retained by the validated config
evidence and as the digest of an in-place child-config payload. The raw payload
is never present in the canonical bytes.
-}
module HostBootstrap.Lifecycle.Plan (
    PlanDraft,
    ProjectPlan,
    PlannedStep,
    PlannedResource,
    ProviderResource,
    DurableShareResource,
    DurableAliasResource,
    DockerResource,
    ObjectStoreResource,
    RegistryResource,
    ClusterResource,
    ChartWorkloadResource,
    withProjectChartWorkloadResourceKernel,
    chartWorkloadResourceKeyKernel,
    chartWorkloadResourceFrameKernel,
    chartWorkloadActivationFrameKernel,
    chartWorkloadReverseIdentityKernel,
    withChartWorkloadResourceDetailsKernel,
    serviceActivationPlacementsKernel,
    PlannedResourceKind (..),
    PlannedEdge,
    DerivedTopology (..),
    StablePlanSnapshot (..),
    IndexedPlanSnapshot,
    PlanDigestBinding,
    BoundPlanSnapshot,
    PlanError (..),
    planDraftsFromValidatedStepPlanKernel,
    canonicalProjectedRootKernel,
    withProjectPlanKernel,
    withProjectedProjectPlanKernel,
    withChildProjectPlanKernel,
    withRecoveredProjectPlanKernel,
    withProspectiveProjectPlanKernel,
    withCompletedMigrationProjectPlanKernel,
    projectPlanMatchesRecordedDigestKernel,
    matchRecordedPlanEncoding,
    forwardKernel,
    plannedStepStepKernel,
    plannedStepLabelKernel,
    plannedStepFrameIdKernel,
    plannedStepFrameLabelKernel,
    plannedStepOperationKeyKernel,
    plannedRecoveryObserverKernel,
    withPreviewPlannedStepsKernel,
    plannedStepDependencyOperationsKernel,
    plannedResourceDependencyFramesKernel,
    plannedResourceDependencyKindsKernel,
    plannedResourceMembersKernel,
    plannedResourceCoordinatesKernel,
    plannedGuestAliasCoordinatesKernel,
    RootProbeIdentity,
    RootProbeFamily (..),
    rootProbeIdentityFamilyKernel,
    withRootProviderProbeDescriptionKernel,
    withRootShareProbeDescriptionKernel,
    withRootAliasProbeDescriptionKernel,
    withRootClusterObjectProbeDescriptionKernel,
    rootAliasShareProbeIdentityKernel,
    plannedRootAliasProbeIdentitiesKernel,
    rootShareProviderProbeIdentityKernel,
    withRootChartProbeResourceKernel,
    rootProbeIdentityCoordinatesKernel,
    plannedRootProbeIdentitiesKernel,
    plannedStepProjectedOperationKeysKernel,
    runPlannedStepKernel,
    PlannedEffectProposal,
    preflightPlannedStepKernel,
    preflightDeclaredPlannedStepKernel,
    withPlannedEffectProposalKernel,
    plannedResourceKeyKernel,
    plannedResourceFrameKernel,
    plannedResourcePlanDigestKernel,
    plannedEdgeTargetKeyKernel,
    plannedEdgeDependencyKeyKernel,
    plannedResourceFamilyKeysKernel,
    plannedResourceKindKeyKernel,
    withProjectPlannedResourceOfKindKernel,
    withProjectPlannedEdgeKernel,
    withProjectProviderGuestAliasProjectionKernel,
    withPlannedStepResourceOfKindKernel,
    withPlannedStepGuestAliasProjectionKernel,
    withCompatibilityNodeResourceOfKindKernel,
    withCompatibilityNodeGuestAliasProjectionKernel,
    topologyKernel,
    topologyFrameOrderKernel,
    topologyParentEdgesKernel,
    topologyDescentEdgesKernel,
    topologyContainsFrameKernel,
    topologyFrameLabelKernel,
    topologyParentFrameKernel,
    topologyDescentFromKernel,
    renderSnapshotKernel,
    stablePlanSnapshotFormatVersionKernel,
    stablePlanSnapshotRootKernel,
    stablePlanSnapshotSpecDigestKernel,
    stablePlanSnapshotConfigDigestKernel,
    stablePlanSnapshotBytesKernel,
    stablePlanSnapshotDigestKernel,
    projectPlanProfileNameKernel,
    projectPlanProfileEpochKernel,
    projectPlanProfileProjectNameKernel,
    projectPlanProfileStoreIdentityKernel,
    projectPlanValidatedConfigKernel,
    projectPlanStepPlanKernel,
    projectPlanCanonicalSnapshotKernel,
    projectPlanIndexedSnapshotKernel,
    projectPlanExecutionTermsKernel,
    withExecutionChartWorkloadResourceKernel,
    indexedPlanSnapshotCanonicalKernel,
    mintPlanDigestBindingKernel,
    planDigestBindingDigestKernel,
    mintBoundPlanSnapshotKernel,
    boundPlanSnapshotBytesKernel,
    ExistingBoundSnapshotAdmission,
    existingBoundSnapshotAdmissionKernel,
    consumeExistingBoundSnapshotAdmissionKernel,
    AcquisitionJournalAdmission,
    acquisitionJournalAdmissionKernel,
    consumeAcquisitionJournalAdmissionKernel,
    admitPersistedCanonicalPlanSnapshotKernel,
    withPersistedBoundPlanSnapshotKernel,
    CanonicalPlanSnapshot,
    canonicalPlanSnapshotFormatVersion,
    canonicalPlanSnapshotRoot,
    canonicalPlanSnapshotSpecDigest,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotDigest,
    canonicalPlanResourceMembersKernel,
    canonicalPlanRecoveryFramesKernel,
    canonicalPlanRecoveryEdgesKernel,
    canonicalPlanRecoveryLiftRoutesKernel,
    canonicalPlanRecoveryProviderKernel,
    canonicalPlanRecoveryClusterObjectKernel,
    canonicalPlanClusterHostedKernel,
    canonicalPlanNodeOperationsKernel,
    decodeCanonicalRecoveryLiftKernel,
    StepImplementationId,
    stepImplementationId,
    ReverseAdapterId,
    reverseAdapterId,
)
where

import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as ByteStringChar8
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (chr, ord)
import Data.Kind (Type)
import Data.List (find)
import qualified Data.List as List
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word32, Word64)
import HostBootstrap.Config.Schema (
    ValidatedConfig,
    validatedConfigDigest,
    validatedConfigSpecDigest,
 )
import HostBootstrap.Config.Vocab (Mount (..))
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.Lifecycle.Dependency.Internal (ClusterKey (..))
import HostBootstrap.Lifecycle.Execution (StepExecution, stepExecutionFrame, stepExecutionOperationKey)
import HostBootstrap.Lifecycle.Execution.Internal (
    ExecutionConfigDigest (..),
    ExecutionPlanDigest (..),
    ExecutionSpecDigest (..),
 )
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateCallDigest (GateCallDigest),
    GateOperationKey (GateOperationKey),
    GateUnknownPhase (GateUnknownPhase),
    renderEffectProposalsKernel,
 )
import HostBootstrap.Lifecycle.Snapshot.Core (
    CanonicalPlanSnapshot (..),
    StablePlanSnapshot (..),
    canonicalPlanSnapshotFormatVersion,
 )
import HostBootstrap.Lift.Context (
    ConfigDelivery (..),
    ContainerLift (..),
    ContainerPlacement (ProviderGuestContainer),
    IncusVM (..),
    LiftContext,
    LiftLayer (..),
    LimaVM (..),
    Wsl2VM (..),
    liftContextFromLayers,
    liftLayers,
    terminalContainer,
 )
import HostBootstrap.Plan.Resource (
    ClusterResource,
    DockerResource,
    DurableAliasResource,
    DurableShareResource,
    ObjectStoreResource,
    PlannedResource (..),
    ProviderResource,
    RegistryResource,
 )
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
 )
import HostBootstrap.Step (
    ActivationFrame (..),
    AliasProbeDescription (..),
    ChartArtifactDigest (..),
    ChartNamespace (..),
    ChartRelease (..),
    ChartValuesDigest (..),
    ChartWorkloadDeclaration,
    ClusterObjectProbeDescription (..),
    CoreStepId (..),
    ImageIdentity (..),
    OperationKey,
    ProviderProbeDescription (..),
    ProviderResourceDeclaration,
    RecoveryObserver,
    ReversePolicy (..),
    ServiceRole (..),
    ShareProbeDescription (..),
    Step,
    StepFrame,
    StepIdentity (..),
    StepImplementationRevision,
    StepObservation (..),
    StepPlan,
    StepPlanError,
    StepReverseAdapterRevision,
    WorkloadDigest (..),
    WorkloadKey (..),
    chainFrames,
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
    frameDescents,
    frameId,
    frameLabel,
    initialStepReverseAdapterRevision,
    mkStepPlan,
    operationKeyText,
    providerResourceDeclarationTargetsChild,
    recoveryObserverIdentity,
    recoveryObserverRevision,
    runStep,
    stepAliasProbeDescriptions,
    stepChartWorkloadResourceDeclarations,
    stepClusterObjectProbeDescriptions,
    stepDependencies,
    stepEffectPreflight,
    stepEmptyChildFrames,
    stepFrame,
    stepHasOwnResourceRecord,
    stepIdentity,
    stepImplementationRevision,
    stepImplementationRevisionNumber,
    stepLabel,
    stepOperationKey,
    stepPlanDescentTargets,
    stepPlanSteps,
    stepProjectedOperations,
    stepProviderProbeDescriptions,
    stepProviderResourceDeclarations,
    stepRecoveryObserver,
    stepReverseAdapterRevision,
    stepReverseAdapterRevisionNumber,
    stepReversePolicy,
    stepReverses,
    stepServiceActivationDeclarations,
    stepShareProbeDescriptions,
    stepUsesNativeProviderReverse,
 )
import System.FilePath (isAbsolute)
import qualified System.FilePath.Posix as Posix

{- | One authored node before a local plan identity exists.

The constructor is private.  The retained root, specification digest, and
configuration digest all come from opaque evidence at the draft-construction
boundary; they are checked again when independently authored streams are
combined into one project plan.
-}
data PlanDraft scope specDigest config = PlanDraft
    { internalDraftRoot :: FilePath
    , internalDraftSpecDigest :: Text
    , internalDraftConfigDigest :: Text
    , internalDraftStep :: Step
    }

type role PlanDraft nominal nominal nominal

data ChartWorkloadResource scope planId resourceId frame
    = ChartWorkloadResource
        Text
        Text
        Text
        Text
        Text
        Text
        Text
        Text
        Text
        [Text]
        Text
        Text
        Text
        Text

type role ChartWorkloadResource nominal nominal nominal nominal

chartWorkloadResourceKeyKernel :: ChartWorkloadResource scope planId resourceId frame -> Text
chartWorkloadResourceKeyKernel (ChartWorkloadResource _ _ _ _ _ _ _ _ _ _ key _ _ _) = key

chartWorkloadResourceFrameKernel :: ChartWorkloadResource scope planId resourceId frame -> Text
chartWorkloadResourceFrameKernel (ChartWorkloadResource _ _ _ _ _ _ _ _ _ _ _ frame _ _) = frame

chartWorkloadActivationFrameKernel :: ChartWorkloadResource scope planId resourceId frame -> Text
chartWorkloadActivationFrameKernel (ChartWorkloadResource _ _ _ _ _ _ _ activationFrame _ _ _ _ _ _) = activationFrame

chartWorkloadReverseIdentityKernel :: ChartWorkloadResource scope planId resourceId frame -> (Text, Text, Text)
chartWorkloadReverseIdentityKernel (ChartWorkloadResource _ release namespace _ _ workloadKey _ _ _ _ _ _ _ _) = (release, namespace, workloadKey)

withChartWorkloadResourceDetailsKernel ::
    ChartWorkloadResource scope planId resourceId frame ->
    (Text -> Text -> Text -> Text -> Text -> Text -> Text -> Text -> Text -> [Text] -> Text -> Text -> result) ->
    result
withChartWorkloadResourceDetailsKernel
    (ChartWorkloadResource artifact release namespace values image workloadKey workloadDigest activationFrame role effects _ _ planDigest clusterKey)
    consume = consume artifact release namespace values image workloadKey workloadDigest activationFrame role effects planDigest clusterKey

{- | The sole admitted project graph.

Every field is retained only in this hidden representation kernel.  Public
consumers observe the graph through the typed projections introduced by the
subsequent projection sprints.
-}
data ProjectPlan scope specDigest planId configId (cfg :: Type -> Type)
    = ProjectPlan
        Text
        Word64
        Text
        Text
        FilePath
        (ValidatedConfig scope specDigest configId (cfg scope))
        StepPlan
        (DerivedTopology scope planId)
        (IndexedPlanSnapshot scope specDigest planId configId)

type role ProjectPlan nominal nominal nominal nominal nominal

{- | One forward node projected from an exact admitted plan.

The ordered dependency view is retained beside the opaque executable node so
later interpreters do not need the whole graph, or a second dependency
derivation, to mint the node's execution descriptor.
-}
data PlannedStep scope planId configId config
    = -- | digest, step, raw dependency view, resource members (key, resource frame, provider admission)
      PlannedStep Text Step [(OperationKey, Text)] [(Text, Text, Bool)]

type role PlannedStep nominal nominal nominal nominal

-- | Descriptive effects retained under the exact admitted plan identity.
data PlannedEffectProposal scope planId = PlannedEffectProposal Text Text ByteString

type role PlannedEffectProposal nominal nominal

-- | The closed relation between a resource family and its plan operation.
data PlannedResourceKind resource where
    ProviderResourceKind :: PlannedResourceKind ProviderResource
    DurableShareResourceKind :: PlannedResourceKind DurableShareResource
    DockerResourceKind :: PlannedResourceKind DockerResource
    ObjectStoreResourceKind :: PlannedResourceKind ObjectStoreResource
    RegistryResourceKind :: PlannedResourceKind RegistryResource
    ClusterResourceKind :: PlannedResourceKind ClusterResource

type role PlannedResourceKind nominal

-- | One exact dependency edge between two resources of the same plan.
data PlannedEdge scope planId targetId target targetFrame dependencyId dependency dependencyFrame
    = PlannedEdge Text Text

type role PlannedEdge nominal nominal nominal nominal nominal nominal nominal nominal

-- | One internal frame and its exact chain edges.
data TopologyFrame = TopologyFrame
    { internalTopologyFrameId :: Text
    , internalTopologyFrameLabel :: Text
    , internalTopologyParent :: Maybe Text
    , internalTopologyDescents :: [(Text, LiftContext)]
    }

{- | The topology projected from an exact admitted plan.

The ordered membership is non-empty.  Parent and descent edges are retained in
the same nodes and were derived while the admitted 'StepPlan' was still in
scope, so no public caller can supply either graph independently.
-}
data DerivedTopology scope planId = DerivedTopology (NonEmpty TopologyFrame)

type role DerivedTopology nominal nominal

{- | The kernel-retained brand joining canonical bytes to the exact admitted
scope, specification, local plan identity, and validated configuration.

The public 'StablePlanSnapshot' remains an unindexed, non-authorizing byte
view.  Persistence and recovery leaves instead consume this internal branded
value through the exact 'ProjectPlan', so verified bytes cannot be relabelled
with a caller-selected phantom.
-}
newtype IndexedPlanSnapshot scope specDigest planId configId
    = IndexedPlanSnapshot CanonicalPlanSnapshot

type role IndexedPlanSnapshot nominal nominal nominal nominal

{- | The checked relation between one local plan identity and one stable plan
digest.

The constructor stays in this hidden kernel.  The value contains no command,
journal, cursor, lease, or mutation capability; the snapshot evidence leaf is
the only fresh public producer.
-}
newtype PlanDigestBinding scope specDigest planDigest planId
    = PlanDigestBinding Text

type role PlanDigestBinding nominal nominal nominal nominal

{- | Exact canonical snapshot bytes interpreted under one verified stable
digest and one local plan identity.

The constructor stays in this hidden kernel.  The fresh public evidence leaf
mints the value only after the indexed snapshot has passed protected
verification and only beside its matching 'PlanDigestBinding'.  The value is
descriptive evidence: it grants no lease, journal, cursor, command, or mutation
authority.
-}
newtype BoundPlanSnapshot scope specDigest planDigest planId
    = BoundPlanSnapshot CanonicalPlanSnapshot

type role BoundPlanSnapshot nominal nominal nominal nominal

-- | Hidden-leaf access to the exact lifecycle profile that admitted a plan.
projectPlanProfileNameKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    Text
projectPlanProfileNameKernel (ProjectPlan profileName _ _ _ _ _ _ _ _) = profileName

-- | Hidden-leaf access to the broker epoch retained at plan admission.
projectPlanProfileEpochKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    Word64
projectPlanProfileEpochKernel (ProjectPlan _ profileEpoch _ _ _ _ _ _ _) = profileEpoch

-- | Hidden-leaf access to the installed project retained at plan admission.
projectPlanProfileProjectNameKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    Text
projectPlanProfileProjectNameKernel (ProjectPlan _ _ projectName _ _ _ _ _ _) = projectName

-- | Hidden-leaf access to the protected store retained at plan admission.
projectPlanProfileStoreIdentityKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    Text
projectPlanProfileStoreIdentityKernel (ProjectPlan _ _ _ storeIdentity _ _ _ _ _) = storeIdentity

{- | Hidden-leaf access to the exact validated configuration retained by a
plan.  Evidence leaves use this projection to compare descriptive inputs with
the admitted configuration; the public pure facade does not expose it.
-}
projectPlanValidatedConfigKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    ValidatedConfig scope specDigest configId (cfg scope)
projectPlanValidatedConfigKernel (ProjectPlan _ _ _ _ _ config _ _ _) = config

-- | Package-private access to the exact validated graph retained by a plan.
projectPlanStepPlanKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    StepPlan
projectPlanStepPlanKernel (ProjectPlan _ _ _ _ _ _ plan _ _) = plan

{- | Project only canonical, backend-neutral execution terms from one exact
plan and one of its opaque forward nodes. Construction of the execution package
itself belongs solely to the reconciler, keeping this kernel independent of
the execution representation.
-}
projectPlanExecutionTermsKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    ( (ExecutionSpecDigest, ExecutionPlanDigest, ExecutionConfigDigest, Text)
    , (Text, Word64, Text, FilePath)
    , (Text, Text, [(Text, Text)], [Text], Maybe (ChartWorkloadDeclaration, ClusterKey))
    )
projectPlanExecutionTermsKernel plan plannedStep =
    (
        ( ExecutionSpecDigest (validatedConfigSpecDigest (projectPlanValidatedConfigKernel plan))
        , ExecutionPlanDigest (canonicalPlanSnapshotDigest snapshot)
        , ExecutionConfigDigest (canonicalPlanSnapshotConfigDigest snapshot)
        , Text.pack (show (stepIdentity step))
        )
    ,
        ( projectPlanProfileNameKernel plan
        , projectPlanProfileEpochKernel plan
        , projectPlanProfileProjectNameKernel plan
        , canonicalPlanSnapshotRoot snapshot
        )
    ,
        ( Text.pack (operationKeyText (stepOperationKey step))
        , Text.pack (frameId (stepFrame step))
        , [(Text.pack (operationKeyText key), frame) | (key, frame) <- dependencies]
        , map (Text.pack . operationKeyText) (stepProjectedOperations step)
        , chartDeclaration
        )
    )
  where
    snapshot = projectPlanCanonicalSnapshotKernel plan
    PlannedStep _ step dependencies _ = plannedStep
    -- Only a non-chart node carries no declaration.  Admission refuses every
    -- other projection failure, so one reaching this branch is a defect and is
    -- reported as its own binding mismatch rather than as a missing operation.
    chartDeclaration =
        case withProjectChartWorkloadResourceKernel plan (stepOperationKey step) projectClusterKey of
            Right clusterKey -> case stepChartWorkloadResourceDeclarations step of
                [declaration] -> Just (declaration, ClusterKey clusterKey)
                _ -> error "admitted chart workload lost its single declaration"
            Left (PlanResourceKindMismatch _ _) -> Nothing
            Left failure -> error ("admitted chart workload failed projection: " <> show failure)
    projectClusterKey chart =
        withChartWorkloadResourceDetailsKernel chart $ \_ _ _ _ _ _ _ _ _ _ _ clusterKey -> clusterKey

withExecutionChartWorkloadResourceKernel ::
    Text ->
    Text ->
    Text ->
    Maybe (ChartWorkloadDeclaration, ClusterKey) ->
    (forall resourceId frame. ChartWorkloadResource scope planId resourceId frame -> result) ->
    Either PlanError result
withExecutionChartWorkloadResourceKernel planDigest operation frame declaration consume =
    case declaration of
        Nothing -> Left (PlanResourceOperationMissing operation)
        Just (chart, ClusterKey clusterKey) ->
            Right (consume (chartWorkloadResourceOf chart operation frame planDigest clusterKey))

-- | Unwrap one declaration's role types into the resource's retained coordinates.
chartWorkloadResourceOf ::
    ChartWorkloadDeclaration ->
    Text ->
    Text ->
    Text ->
    Text ->
    ChartWorkloadResource scope planId resourceId frame
chartWorkloadResourceOf declaration key frame planDigest clusterKey =
    ChartWorkloadResource
        (chartArtifactDigestText (chartDeclarationArtifact declaration))
        (chartReleaseText (chartDeclarationRelease declaration))
        (chartNamespaceText (chartDeclarationNamespace declaration))
        (chartValuesDigestText (chartDeclarationValuesDigest declaration))
        (imageIdentityText (chartDeclarationImage declaration))
        (workloadKeyText (chartDeclarationWorkloadKey declaration))
        (workloadDigestText (chartDeclarationWorkloadDigest declaration))
        (activationFrameText (chartDeclarationActivationFrame declaration))
        (serviceRoleText (chartDeclarationServiceRole declaration))
        (chartDeclarationEffects declaration)
        key
        frame
        planDigest
        clusterKey

-- | Package-private access used by the transitional reconciliation consumer.
projectPlanCanonicalSnapshotKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    CanonicalPlanSnapshot
projectPlanCanonicalSnapshotKernel
    (ProjectPlan _ _ _ _ _ _ _ _ (IndexedPlanSnapshot snapshot)) = snapshot

-- | Hidden-leaf access to the exact branded snapshot retained by a plan.
projectPlanIndexedSnapshotKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    IndexedPlanSnapshot scope specDigest planId configId
projectPlanIndexedSnapshotKernel (ProjectPlan _ _ _ _ _ _ _ _ snapshot) = snapshot

{- | Hidden-leaf access to canonical bytes without weakening the snapshot's
indices at the function boundary.
-}
indexedPlanSnapshotCanonicalKernel ::
    IndexedPlanSnapshot scope specDigest planId configId ->
    CanonicalPlanSnapshot
indexedPlanSnapshotCanonicalKernel (IndexedPlanSnapshot snapshot) = snapshot

{- | Trusted evidence-leaf constructor.

The indexed snapshot supplies the existing scope, specification, and local
plan identities.  The hidden caller may instantiate @planDigest@ only after
the lifecycle-mode verifier has read and matched the protected snapshot.
-}
mintPlanDigestBindingKernel ::
    IndexedPlanSnapshot scope specDigest planId configId ->
    Text ->
    PlanDigestBinding scope specDigest planDigest planId
mintPlanDigestBindingKernel _ digest = PlanDigestBinding digest

-- | Hidden-leaf access to the digest retained by an exact local binding.
planDigestBindingDigestKernel ::
    PlanDigestBinding scope specDigest planDigest planId ->
    Text
planDigestBindingDigestKernel (PlanDigestBinding digest) = digest

{- | Bind the exact indexed canonical bytes to the stable digest witnessed by
the matching local digest binding.

The public snapshot leaf calls this only inside the successful continuation of
the exact indexed verifier.  Taking the binding as an argument keeps
@planDigest@ and @planId@ identical in both values without introducing another
quantifier.
-}
mintBoundPlanSnapshotKernel ::
    IndexedPlanSnapshot scope specDigest planId configId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    BoundPlanSnapshot scope specDigest planDigest planId
mintBoundPlanSnapshotKernel (IndexedPlanSnapshot snapshot) _ =
    BoundPlanSnapshot snapshot

-- | Non-authorizing projection of the exact verified canonical bytes.
boundPlanSnapshotBytesKernel ::
    BoundPlanSnapshot scope specDigest planDigest planId ->
    ByteString
boundPlanSnapshotBytesKernel (BoundPlanSnapshot snapshot) =
    canonicalPlanSnapshotBytes snapshot

{- | Unforgeable package-local witness for the existing-bound recovery leaf.

The lifecycle mode module is public for historical reasons, so its lower-level
kernel takes this hidden witness.  The public snapshot facade supplies the sole
real value and the mode kernel forces it before entering the protected store;
passing bottom therefore cannot turn that lower-level seam into a second
admission API.
-}
data ExistingBoundSnapshotAdmission = ExistingBoundSnapshotAdmission

existingBoundSnapshotAdmissionKernel :: ExistingBoundSnapshotAdmission
existingBoundSnapshotAdmissionKernel = ExistingBoundSnapshotAdmission

-- Not inlined: an inlined single-constructor match is cheap, and GHC then eta-expands the
-- wrappers over it, so a partial application would no longer force the admission.
{-# NOINLINE consumeExistingBoundSnapshotAdmissionKernel #-}
consumeExistingBoundSnapshotAdmissionKernel :: ExistingBoundSnapshotAdmission -> ()
consumeExistingBoundSnapshotAdmissionKernel ExistingBoundSnapshotAdmission = ()

{- | Unforgeable package-local witness for the sole public acquisition-journal
admission in "HostBootstrap.Lifecycle.Mode".

The cycle-free durable implementation is split between lifecycle Mode (which
owns the bound lease and its retained store) and Session (which owns the
dedicated protected acquisition record). Their lower kernels therefore need one value
that public callers cannot construct.  Both kernels force this witness before
reading or writing the protected store, so passing bottom cannot open a second
admission path.
-}
data AcquisitionJournalAdmission = AcquisitionJournalAdmission

acquisitionJournalAdmissionKernel :: AcquisitionJournalAdmission
acquisitionJournalAdmissionKernel = AcquisitionJournalAdmission

consumeAcquisitionJournalAdmissionKernel :: AcquisitionJournalAdmission -> ()
consumeAcquisitionJournalAdmissionKernel AcquisitionJournalAdmission = ()

{- | Reconstruct the descriptive canonical snapshot retained in a durable
record.

This proves the current header/version, the exact embedded canonical-root and
specification/configuration prefix, the complete canonical shape of every
encoded step, and the content-derived digest.  It does not reconstruct
executable callbacks or recover the graph's semantic evidence; full graph
reconstruction and equality remain a later admission phase.
-}
admitPersistedCanonicalPlanSnapshotKernel ::
    Text ->
    Text ->
    Maybe Text ->
    Maybe ByteString ->
    Either Text CanonicalPlanSnapshot
admitPersistedCanonicalPlanSnapshotKernel specDigest planDigest maybeConfig maybeBytes = do
    configDigest <-
        maybe (Left "the canonical configuration digest is missing") Right maybeConfig
    bytes <- maybe (Left "the canonical plan bytes are missing") Right maybeBytes
    require (not (Text.null specDigest)) "the canonical specification digest is empty"
    require (not (Text.null configDigest)) "the canonical configuration digest is empty"
    require (not (Text.null planDigest)) "the canonical plan digest is empty"
    require (not (ByteString.null bytes)) "the canonical plan bytes are empty"
    remainder0 <-
        maybe
            (Left "the canonical plan header is malformed")
            Right
            (ByteString.stripPrefix canonicalPlanMagic bytes)
    (formatVersion, remainder1) <-
        maybe (Left "the canonical plan version is malformed") Right (takeWord64BE remainder0)
    require
        (supportedSnapshotVersion formatVersion)
        "the canonical plan version is unsupported"
    remainderAfterRootTag <- consumeCanonicalTag "root" remainder1
    (rootBytes, remainder2) <-
        maybe
            (Left "the canonical project root is malformed")
            Right
            (takeLengthFrame remainderAfterRootTag)
    root <- decodeCanonicalRoot rootBytes
    require
        (isAbsolute root)
        "the canonical project root is not absolute"
    remainder3 <- requireTaggedText "spec-digest" specDigest remainder2
    remainder4 <- requireTaggedText "config-digest" configDigest remainder3
    (stepsTag, remainder5) <-
        maybe (Left "the canonical steps tag is malformed") Right (takeLengthFrame remainder4)
    require (stepsTag == "steps") "the canonical steps tag is malformed"
    (stepCount, stepBytes) <-
        maybe (Left "the canonical step count is malformed") Right (takeWord64BE remainder5)
    require (stepCount > 0) "the canonical step stream is empty"
    require (not (ByteString.null stepBytes)) "the canonical step stream is truncated"
    trailing <- consumeCanonicalItems "step stream" stepCount (consumeCanonicalStep formatVersion) stepBytes
    require (ByteString.null trailing) "the canonical plan has trailing bytes"
    let expectedDigest = specDigest <> ":" <> sha256Hex bytes
    require (planDigest == expectedDigest) "the canonical plan digest does not match its bytes"
    Right
        CanonicalPlanSnapshot
            { internalSnapshotFormatVersion = formatVersion
            , internalSnapshotRoot = root
            , internalSnapshotSpecDigest = specDigest
            , internalSnapshotConfigDigest = configDigest
            , internalSnapshotBytes = bytes
            , internalSnapshotDigest = planDigest
            }
  where
    require condition failure
        | condition = Right ()
        | otherwise = Left failure

{- | Decode the exact durable resource key space from a structurally admitted
snapshot. A reverse-managed step contributes its own operation unless the
snapshot declares otherwise. Every projected relation contributes a member
in the declaring frame. The decoder uses the snapshot's versioned grammar.
-}
canonicalPlanResourceMembersKernel :: CanonicalPlanSnapshot -> Either Text [(Text, Text)]
canonicalPlanResourceMembersKernel snapshot = do
    remainder0 <-
        maybe (Left "the canonical plan header is malformed") Right $
            ByteString.stripPrefix canonicalPlanMagic (canonicalPlanSnapshotBytes snapshot)
    (formatVersion, remainder1) <-
        maybe (Left "the canonical plan version is malformed") Right (takeWord64BE remainder0)
    requireCanonical
        (supportedSnapshotVersion formatVersion)
        "the canonical plan version is unsupported"
    remainderAfterRoot <- consumeCanonicalTag "root" remainder1
    (_rootBytes, remainder2) <-
        maybe (Left "the canonical project root is malformed") Right (takeLengthFrame remainderAfterRoot)
    remainder3 <- consumeCanonicalTaggedText "spec-digest" remainder2
    remainder4 <- consumeCanonicalTaggedText "config-digest" remainder3
    remainder5 <- consumeCanonicalTag "steps" remainder4
    (count, stepBytes) <- takeCanonicalWord "steps count" remainder5
    (members, trailing) <- decodeMembers formatVersion count stepBytes
    requireCanonical (ByteString.null trailing) "the canonical plan has trailing bytes"
    let sorted = List.sort members
    requireCanonical
        (length sorted == length (List.nub sorted))
        "the canonical resource member set contains a duplicate"
    Right sorted
  where
    decodeMembers _ 0 input = Right ([], input)
    decodeMembers version remaining input = do
        (current, trailing) <- decodeStepMembers version input
        (rest, final) <- decodeMembers version (remaining - 1) trailing
        Right (current <> rest, final)

{- | Decode the non-secret frame and reverse-adapter coordinates needed by
configless recovery. The same strict canonical grammar and trailing-byte
check as resource membership applies.
-}
canonicalPlanRecoveryFramesKernel :: CanonicalPlanSnapshot -> Either Text [(Text, [Text], Text, Word64)]
canonicalPlanRecoveryFramesKernel snapshot =
    map (\(RecoveryRow frame operations kind revision _ _ _) -> (frame, operations, kind, revision)) . snd
        <$> decodeRecoveryRows snapshot

{- | The durable parent-to-child frame edges. Version 11 reads each descent's
destination frame; the historical version 10 has no destination, so its
documented linear interpretation (each frame descends into the next) holds.
Conflicting parents, a root with a parent, and cycles refuse.
-}
canonicalPlanRecoveryEdgesKernel :: CanonicalPlanSnapshot -> Either Text [(Text, Text)]
canonicalPlanRecoveryEdgesKernel snapshot = do
    (formatVersion, rows) <- decodeRecoveryRows snapshot
    let names = List.nub [frame | RecoveryRow frame _ _ _ _ _ _ <- rows]
        declared = List.nub [(frame, child) | RecoveryRow frame _ _ _ children _ _ <- rows, (Just child, _) <- children]
        edges
            | formatVersion == historicalLinearSnapshotFormatVersion = zip names (drop 1 names)
            | otherwise = declared
        parents = [(child, parent) | (parent, child) <- edges]
    requireCanonical
        (length (List.nub (map fst parents)) == length parents)
        "the recovered snapshot gives a frame conflicting parents"
    requireCanonical
        (all ((`elem` names) . snd) edges && all ((`elem` names) . fst) edges)
        "the recovered snapshot descends into an undeclared frame"
    requireCanonical
        (all (\name -> acyclic parents [name] name) names)
        "the recovered snapshot descent edges are cyclic"
    case names of
        (root : _) -> requireCanonical (root `notElem` map fst parents) "the recovered snapshot's root frame has a parent"
        [] -> Right ()
    Right edges
  where
    acyclic parents seen name = case lookup name parents of
        Nothing -> True
        Just parent -> parent `notElem` seen && acyclic parents (parent : seen) parent

{- | Return the exact canonical lift bytes for each committed edge. The
historical linear format retains its lift even though it omits the destination.
The path verifier above establishes each destination before any route escapes.
-}
canonicalPlanRecoveryLiftRoutesKernel :: CanonicalPlanSnapshot -> Either Text [(Text, Text, ByteString)]
canonicalPlanRecoveryLiftRoutesKernel snapshot = do
    edges <- canonicalPlanRecoveryEdgesKernel snapshot
    (_, rows) <- decodeRecoveryRows snapshot
    traverse (select rows) edges
  where
    select rows (parent, child) =
        case List.nub [wire | RecoveryRow frame _ _ _ descents _ _ <- rows, frame == parent, (destination, wire) <- descents, maybe True (== child) destination] of
            [wire] -> Right (parent, child, wire)
            [] -> Left "the recovered descent has no canonical lift"
            _ -> Left "the recovered descent has conflicting canonical lifts"

-- | Select the recorded provider coordinates from the step that owns its call.
canonicalPlanRecoveryProviderKernel :: CanonicalPlanSnapshot -> Text -> Text -> Either Text ProviderProbeDescription
canonicalPlanRecoveryProviderKernel snapshot frame operation = do
    (_, rows) <- decodeRecoveryRows snapshot
    case [description | RecoveryRow ownerFrame (owner : _) _ _ _ (Just description) _ <- rows, ownerFrame == frame, owner == operation] of
        [description] -> Right description
        [] -> Left "the recovered provider operation has no retained backend description"
        _ -> Left "the recovered provider operation has more than one backend description"

{- | Select the declared cluster object retained by the step that owns an
operation. Only the owning step's own operation key selects it.
-}
canonicalPlanRecoveryClusterObjectKernel :: CanonicalPlanSnapshot -> Text -> Text -> Either Text ClusterObjectProbeDescription
canonicalPlanRecoveryClusterObjectKernel snapshot frame operation = do
    (_, rows) <- decodeRecoveryRows snapshot
    case [description | RecoveryRow ownerFrame (owner : _) _ _ _ _ (Just description) <- rows, ownerFrame == frame, owner == operation] of
        [description] -> Right description
        [] -> Left "the recovered operation has no retained cluster object"
        _ -> Left "the recovered operation has more than one retained cluster object"

{- | The operations of a frame whose retained object lives in the cluster that
the released operation removes. Only the cluster operation hosts anything, so
every other operation hosts nothing.
-}
canonicalPlanClusterHostedKernel :: CanonicalPlanSnapshot -> Text -> Text -> Either Text [Text]
canonicalPlanClusterHostedKernel snapshot frame released
    | released /= "core:deploy-kind" = Right []
    | otherwise = do
        (_, rows) <- decodeRecoveryRows snapshot
        Right [owner | RecoveryRow ownerFrame (owner : _) _ _ _ _ (Just _) <- rows, ownerFrame == frame, owner /= released]

-- | A node's own operation and the operations it projects, which name its resources.
canonicalPlanNodeOperationsKernel :: CanonicalPlanSnapshot -> Text -> Text -> Either Text [Text]
canonicalPlanNodeOperationsKernel snapshot frame operation = do
    (_, rows) <- decodeRecoveryRows snapshot
    Right [member | RecoveryRow ownerFrame operations@(owner : _) _ _ _ _ _ <- rows, ownerFrame == frame, owner == operation, member <- operations]

{- | Decode an exact retained lift without delivering a config payload. The
caller supplies the placement from the admitted execution context, alongside
the fields carried in the canonical lift. The complete route is
still subject to the ordinary child-launch sanitizer.
-}
decodeCanonicalRecoveryLiftKernel :: Maybe ContainerPlacement -> ByteString -> Either Text LiftContext
decodeCanonicalRecoveryLiftKernel placement bytes = do
    (layers, trailing) <- takeCanonicalList "lift-layers" (takeCanonicalLiftLayer placement) bytes
    requireCanonical (ByteString.null trailing) "the recovered lift has trailing bytes"
    route <- either (Left . Text.pack) Right (liftContextFromLayers layers)
    requireCanonical (fmap clPlacement (terminalContainer route) == placement) "the retained placement does not describe this lift"
    pure route

takeCanonicalLiftLayer :: Maybe ContainerPlacement -> ByteString -> Either Text (LiftLayer, ByteString)
takeCanonicalLiftLayer placement raw = do
    (kind, remainder0) <- takeCanonicalText "lift layer" raw
    (count, remainder1) <- takeCanonicalWord "lift layer field count" remainder0
    case (kind, count) of
        ("incus", 2) -> do
            (name, remainder2) <- takeCanonicalTaggedText "name" remainder1
            (image, trailing) <- takeCanonicalTaggedText "image" remainder2
            Right (ViaVM (IncusVM (Text.unpack name) (Text.unpack image)), trailing)
        ("lima", 1) -> withName ViaLimaVM LimaVM "name" remainder1
        ("wsl2", 1) -> withName ViaWsl2VM Wsl2VM "distro" remainder1
        ("container", 5) -> takeContainer remainder1
        _
            | kind `elem` ["incus", "lima", "wsl2", "container"] ->
                Left "the canonical lift layer field count is malformed"
            | otherwise -> Left "the canonical lift layer is malformed"
  where
    withName layer provider field input = do
        (name, trailing) <- takeCanonicalTaggedText field input
        Right (layer (provider (Text.unpack name)), trailing)

    takeContainer input = do
        retainedPlacement <- maybe (Left "the recovered container lift has no exact retained placement") Right placement
        (image, remainder0) <- takeCanonicalTaggedText "image" input
        (mounts, remainder1) <- takeCanonicalList "mounts" takeMount remainder0
        (extraArgs, remainder2) <- takeCanonicalTextList "extra-args" remainder1
        (removeAfter, remainder3) <- takeCanonicalTaggedBool "remove-after" remainder2
        trailing <- consumeCanonicalTag "config-delivery" remainder3 >>= consumeCanonicalMaybe "config delivery" consumeCanonicalConfigDelivery
        Right (ViaContainer (ContainerLift (Text.unpack image) retainedPlacement mounts (map Text.unpack extraArgs) removeAfter Nothing), trailing)

    takeMount input = do
        remainder0 <- consumeCanonicalRecordHeader "mount" 3 input
        (sourcePath, remainder1) <- takeCanonicalTaggedText "source" remainder0
        (targetPath, remainder2) <- takeCanonicalTaggedText "target" remainder1
        (readonly, trailing) <- takeCanonicalTaggedBool "read-only" remainder2
        Right (Mount sourcePath targetPath readonly, trailing)

supportedSnapshotVersion :: Word64 -> Bool
supportedSnapshotVersion version =
    version == historicalLinearSnapshotFormatVersion || version `elem` authoredSnapshotFormatVersions

authoredSnapshotFormatVersions :: [Word64]
authoredSnapshotFormatVersions =
    [canonicalPlanSnapshotFormatVersion, explicitResourceMembershipFormatVersion, nativeProviderReverseFormatVersion]

explicitResourceMembershipFormatVersion :: Word64
explicitResourceMembershipFormatVersion = 12

nativeProviderReverseFormatVersion :: Word64
nativeProviderReverseFormatVersion = 13

historicalLinearSnapshotFormatVersion :: Word64
historicalLinearSnapshotFormatVersion = 10

takeCanonicalStepHeader :: Word64 -> ByteString -> Either Text ByteString
takeCanonicalStepHeader version =
    consumeCanonicalRecordHeader "step" (if version >= explicitResourceMembershipFormatVersion then 21 else 20)

takeCanonicalOwnResourceOmission :: Word64 -> ByteString -> Either Text (Bool, ByteString)
takeCanonicalOwnResourceOmission version input
    | version >= explicitResourceMembershipFormatVersion = takeCanonicalTaggedBool "omits-own-resource-record" input
    | otherwise = Right (False, input)

-- | Versions 11 and later name the destination frame. Version 10 retains bare lifts.
consumeCanonicalDescents :: Word64 -> ByteString -> Either Text ByteString
consumeCanonicalDescents version input
    | version == historicalLinearSnapshotFormatVersion = consumeCanonicalList "descents" consumeCanonicalLiftContext input
    | otherwise = snd <$> takeCanonicalDescents input

takeCanonicalDescents :: ByteString -> Either Text ([(Text, ByteString)], ByteString)
takeCanonicalDescents = takeCanonicalList "descents" takeDescent
  where
    takeDescent bytes = do
        remainder0 <- consumeCanonicalRecordHeader "descent" 2 bytes
        (destination, remainder1) <- takeCanonicalTaggedText "destination" remainder0
        (liftWire, trailing) <- consumeCanonicalTag "lift" remainder1 >>= takeLiftWire
        Right ((destination, liftWire), trailing)

takeLiftWire :: ByteString -> Either Text (ByteString, ByteString)
takeLiftWire bytes = do
    trailing <- consumeCanonicalLiftContext bytes
    Right (ByteString.take (ByteString.length bytes - ByteString.length trailing) bytes, trailing)

takeCanonicalList :: Text -> (ByteString -> Either Text (value, ByteString)) -> ByteString -> Either Text ([value], ByteString)
takeCanonicalList tag takeItem input = do
    remainder <- consumeCanonicalTag tag input
    (count, items) <- takeCanonicalWord (tag <> " count") remainder
    go count items
  where
    go 0 trailing = Right ([], trailing)
    go remaining bytes = do
        (item, remainder) <- takeItem bytes
        (rest, final) <- go (remaining - 1) remainder
        Right (item : rest, final)

data RecoveryRow = RecoveryRow Text [Text] Text Word64 [(Maybe Text, ByteString)] (Maybe ProviderProbeDescription) (Maybe ClusterObjectProbeDescription)

decodeRecoveryRows :: CanonicalPlanSnapshot -> Either Text (Word64, [RecoveryRow])
decodeRecoveryRows snapshot = do
    remainder0 <-
        maybe (Left "the canonical plan header is malformed") Right $
            ByteString.stripPrefix canonicalPlanMagic (canonicalPlanSnapshotBytes snapshot)
    (formatVersion, remainder1) <- maybe (Left "the canonical plan version is malformed") Right (takeWord64BE remainder0)
    requireCanonical (supportedSnapshotVersion formatVersion) "the canonical plan version is unsupported"
    remainderAfterRoot <- consumeCanonicalTag "root" remainder1
    (_rootBytes, remainder2) <- maybe (Left "the canonical project root is malformed") Right (takeLengthFrame remainderAfterRoot)
    remainder3 <- consumeCanonicalTaggedText "spec-digest" remainder2
    remainder4 <- consumeCanonicalTaggedText "config-digest" remainder3
    remainder5 <- consumeCanonicalTag "steps" remainder4
    (count, stepBytes) <- takeCanonicalWord "steps count" remainder5
    (frames, trailing) <- go formatVersion count stepBytes
    requireCanonical (ByteString.null trailing) "the canonical plan has trailing bytes"
    Right (formatVersion, frames)
  where
    go _ 0 input = Right ([], input)
    go version remaining input = do
        (frames, trailing) <- decodeRecoveryFrame version input
        (rest, final) <- go version (remaining - 1) trailing
        Right (frames <> rest, final)

decodeRecoveryFrame :: Word64 -> ByteString -> Either Text ([RecoveryRow], ByteString)
decodeRecoveryFrame version input = do
    remainder0 <- takeCanonicalStepHeader version input
    (_ordinal, remainder1) <- consumeCanonicalTaggedWord "ordinal" remainder0
    remainder2 <- consumeCanonicalTag "identity" remainder1 >>= consumeCanonicalStepIdentity
    remainder3 <- consumeCanonicalTag "implementation" remainder2 >>= consumeCanonicalImplementation
    (operation, remainder4) <- takeCanonicalTaggedText "operation" remainder3
    (projected, remainder5) <- takeCanonicalTextList "projected-operations" remainder4
    remainder5a <- consumeCanonicalProviderResources remainder5
    (providerDescription, remainder5p) <- takeCanonicalProviderProbe remainder5a
    remainderObject <- consumeCanonicalShareProbes remainder5p >>= consumeCanonicalAliasProbes
    (clusterObject, remainder5o) <- takeCanonicalClusterObjectProbe remainderObject
    (emptyChild, remainder5e) <- takeCanonicalEmptyChildFrame remainder5o
    remainder5s <- consumeCanonicalRecoveryObservers remainder5e
    remainder5b <- consumeCanonicalList "chart-workloads" consumeCanonicalChartWorkload remainder5s
    remainder5c <- consumeCanonicalList "service-activations" consumeCanonicalServiceActivation remainder5b
    remainder6 <- consumeCanonicalTaggedText "label" remainder5c
    (frame, remainder7) <- takeCanonicalFrame remainder6
    remainder8 <- consumeCanonicalList "dependencies" consumeCanonicalDependencyIdentity remainder7
    remainder9 <- consumeCanonicalTag "reverse-policy" remainder8 >>= consumeCanonicalReversePolicy
    remainder10 <- consumeCanonicalTag "reverse-adapter" remainder9
    ((kind, revision), remainder11) <- takeCanonicalRecoveryAdapter version operation remainder10
    (_, remainder12) <- takeCanonicalOwnResourceOmission version remainder11
    (destinations, trailing) <-
        if version == historicalLinearSnapshotFormatVersion
            then takeCanonicalList "descents" (fmap (\(wire, rest) -> ((Nothing, wire), rest)) . takeLiftWire) remainder12
            else fmap (\(descents, rest) -> (map (\(child, wire) -> (Just child, wire)) descents, rest)) (takeCanonicalDescents remainder12)
    let current = RecoveryRow frame (operation : projected) kind revision destinations providerDescription clusterObject
        children = maybe [] (\child -> [RecoveryRow child [] "preserve" 0 [] Nothing Nothing]) emptyChild
    Right (current : children, trailing)

takeCanonicalRecoveryAdapter :: Word64 -> Text -> ByteString -> Either Text ((Text, Word64), ByteString)
takeCanonicalRecoveryAdapter version operation input = do
    (kind, remainder0) <- takeCanonicalText "reverse adapter" input
    (fieldCount, remainder1) <- takeCanonicalWord "reverse adapter field count" remainder0
    requireCanonical (fieldCount == 2) "the canonical reverse adapter field count is malformed"
    remainder2 <- consumeCanonicalTag "implementation" remainder1
    remainder3 <- case kind of
        "preserve" -> consumeCanonicalAbsent "reverse adapter implementation" remainder2
        "core-managed" -> consumeImplementation remainder2
        "project-managed" -> consumeImplementation remainder2
        "step-declared" -> consumeImplementation remainder2
        "native-provider"
            | version == nativeProviderReverseFormatVersion
            , operation `elem` ["core:deploy-vm", "core:copy-source"] ->
                consumeImplementation remainder2
        _ -> Left "the canonical reverse adapter is malformed"
    (revision, trailing) <- consumeCanonicalTaggedWord "revision" remainder3
    requireCanonical (revision > 0 && (kind /= "native-provider" || revision == 1)) "the canonical reverse adapter revision is malformed"
    Right ((kind, revision), trailing)
  where
    consumeImplementation = consumeCanonicalPresent "reverse adapter implementation" consumeCanonicalImplementation

decodeStepMembers :: Word64 -> ByteString -> Either Text ([(Text, Text)], ByteString)
decodeStepMembers formatVersion input = do
    remainder0 <- takeCanonicalStepHeader formatVersion input
    (_ordinal, remainder1) <- consumeCanonicalTaggedWord "ordinal" remainder0
    remainder2 <- consumeCanonicalTag "identity" remainder1 >>= consumeCanonicalStepIdentity
    remainder3 <- consumeCanonicalTag "implementation" remainder2 >>= consumeCanonicalImplementation
    (operation, remainder4) <- takeCanonicalTaggedText "operation" remainder3
    (projected, remainder5) <- takeCanonicalTextList "projected-operations" remainder4
    remainder5a <- consumeCanonicalProviderResources remainder5
    remainder5p <- consumeCanonicalProviderProbes remainder5a
    remainder5s <- consumeCanonicalShareProbes remainder5p >>= consumeCanonicalAliasProbes >>= consumeCanonicalClusterObjectProbes >>= consumeCanonicalEmptyChildFrames >>= consumeCanonicalRecoveryObservers
    remainder5b <- consumeCanonicalList "chart-workloads" consumeCanonicalChartWorkload remainder5s
    remainder5c <- consumeCanonicalList "service-activations" consumeCanonicalServiceActivation remainder5b
    remainder6 <- consumeCanonicalTaggedText "label" remainder5c
    (frame, remainder7) <- takeCanonicalFrame remainder6
    remainder8 <- consumeCanonicalList "dependencies" consumeCanonicalDependencyIdentity remainder7
    remainder9 <- consumeCanonicalTag "reverse-policy" remainder8
    (reverseKind, remainder10) <- takeCanonicalText "reverse policy" remainder9
    remainder11 <- consumeCanonicalEmptyText "reverse policy" remainder10
    remainder12 <- consumeCanonicalTag "reverse-adapter" remainder11 >>= consumeCanonicalReverseAdapter formatVersion operation
    (omitsOwnRecord, remainder13) <- takeCanonicalOwnResourceOmission formatVersion remainder12
    trailing <- consumeCanonicalDescents formatVersion remainder13
    let own = [(frame, operation) | reverseKind /= "preserve" && not omitsOwnRecord]
    Right (own <> map (\operationKey -> (frame, operationKey)) projected, trailing)

takeCanonicalTaggedText :: Text -> ByteString -> Either Text (Text, ByteString)
takeCanonicalTaggedText tag input =
    consumeCanonicalTag tag input >>= takeCanonicalText (tag <> " value")

takeCanonicalTextList :: Text -> ByteString -> Either Text ([Text], ByteString)
takeCanonicalTextList tag = takeCanonicalList tag (takeCanonicalText (tag <> " item"))

consumeCanonicalProviderResources :: ByteString -> Either Text ByteString
consumeCanonicalProviderResources input = do
    remainder <- consumeCanonicalTag "provider-resources" input
    (count, items) <- takeCanonicalWord "provider-resources count" remainder
    go count items
  where
    go 0 trailing = Right trailing
    go remaining bytes = do
        (value, trailing) <- takeCanonicalText "provider-resources item" bytes
        requireCanonical
            (value == "current-frame" || value == "immediate-child")
            "the provider-resource target is malformed"
        go (remaining - 1) trailing

consumeCanonicalProviderProbes :: ByteString -> Either Text ByteString
consumeCanonicalProviderProbes = fmap snd . takeCanonicalProviderProbe

takeCanonicalProviderProbe :: ByteString -> Either Text (Maybe ProviderProbeDescription, ByteString)
takeCanonicalProviderProbe input = do
    remainder <- consumeCanonicalTag "provider-probes" input
    (count, items) <- takeCanonicalWord "provider-probes count" remainder
    case count of
        0 -> Right (Nothing, items)
        1 -> do
            (probe, trailing) <- readCanonicalProviderProbe items
            Right (Just probe, trailing)
        _ -> Left "the canonical provider probe count is malformed"

consumeCanonicalShareProbes :: ByteString -> Either Text ByteString
consumeCanonicalShareProbes input = do
    remainder <- consumeCanonicalTag "share-probes" input
    (count, items) <- takeCanonicalWord "share-probes count" remainder
    case count of
        0 -> Right items
        1 -> do
            fields <- consumeCanonicalRecordHeader "share-probe" 2 items
            host <- consumeProbePath "host" isAbsolute fields
            consumeProbePath "guest" Posix.isAbsolute host
        _ -> Left "the canonical share probe count is malformed"

consumeCanonicalAliasProbes :: ByteString -> Either Text ByteString
consumeCanonicalAliasProbes input = do
    remainder <- consumeCanonicalTag "alias-probes" input
    (count, items) <- takeCanonicalWord "alias-probes count" remainder
    case count of
        0 -> Right items
        1 -> do
            fields <- consumeCanonicalRecordHeader "alias-probe" 2 items
            alias <- consumeProbePath "alias" Posix.isAbsolute fields
            consumeProbePath "target" Posix.isAbsolute alias
        _ -> Left "the canonical alias probe count is malformed"

consumeCanonicalClusterObjectProbes :: ByteString -> Either Text ByteString
consumeCanonicalClusterObjectProbes = fmap snd . takeCanonicalClusterObjectProbe

takeCanonicalClusterObjectProbe :: ByteString -> Either Text (Maybe ClusterObjectProbeDescription, ByteString)
takeCanonicalClusterObjectProbe input = do
    remainder <- consumeCanonicalTag "cluster-object-probes" input
    (count, items) <- takeCanonicalWord "cluster-object-probes count" remainder
    case count of
        0 -> Right (Nothing, items)
        1 -> do
            fields <- consumeCanonicalRecordHeader "cluster-object-probe" 5 items
            (state, afterState) <- takeProbePath "state" Posix.isAbsolute fields
            (cluster, afterCluster) <- takeProbeText "cluster" afterState
            (namespace, afterNamespace) <- takeProbeText "namespace" afterCluster
            (kind, afterKind) <- takeProbeText "kind" afterNamespace
            (name, trailing) <- takeProbeText "name" afterKind
            Right (Just (ClusterObjectProbeDescription state cluster namespace kind name), trailing)
        _ -> Left "the canonical cluster object probe count is malformed"

consumeCanonicalRecoveryObservers :: ByteString -> Either Text ByteString
consumeCanonicalRecoveryObservers input = do
    remainder <- consumeCanonicalTag "recovery-observers" input
    (count, items) <- takeCanonicalWord "recovery-observers count" remainder
    case count of
        0 -> Right items
        1 -> do
            fields <- consumeCanonicalRecordHeader "recovery-observer" 2 items
            afterIdentity <- consumeProbeText "identity" fields
            afterTag <- consumeCanonicalTag "revision" afterIdentity
            (_, afterRevision) <- takeCanonicalWord "recovery observer revision" afterTag
            Right afterRevision
        _ -> Left "the canonical recovery observer count is malformed"

consumeCanonicalEmptyChildFrames :: ByteString -> Either Text ByteString
consumeCanonicalEmptyChildFrames = fmap snd . takeCanonicalEmptyChildFrame

takeCanonicalEmptyChildFrame :: ByteString -> Either Text (Maybe Text, ByteString)
takeCanonicalEmptyChildFrame input = do
    remainder <- consumeCanonicalTag "empty-child-frames" input
    (count, items) <- takeCanonicalWord "empty-child-frames count" remainder
    case count of
        0 -> Right (Nothing, items)
        1 -> do
            fields <- consumeCanonicalRecordHeader "empty-child-frame" 2 items
            (child, afterId) <- takeCanonicalTaggedText "id" fields
            requireCanonical (not (Text.null child) && Text.length child <= 32768 && not (Text.any (== '\0') child)) "the canonical empty child frame identity is malformed"
            trailing <- consumeProbeText "label" afterId
            Right (Just child, trailing)
        _ -> Left "the canonical empty child frame count is malformed"

readCanonicalProviderProbe :: ByteString -> Either Text (ProviderProbeDescription, ByteString)
readCanonicalProviderProbe input = do
    (kind, afterKind) <- takeCanonicalText "provider probe kind" input
    (count, fields) <- takeCanonicalWord "provider probe field count" afterKind
    case kind of
        "direct-provider-probe" -> do
            requireCanonical (count == 2) "the canonical Direct provider probe is malformed"
            (root, afterRoot) <- takeProbePath "root" isAbsolute fields
            (image, trailing) <- takeProbeText "image" afterRoot
            Right (DirectProviderProbe root image, trailing)
        "incus-provider-probe" -> do
            requireCanonical (count == 7) "the canonical Incus provider probe is malformed"
            (name, afterName) <- takeProbeText "name" fields
            (image, afterImage) <- takeProbeText "image" afterName
            (guard, afterGuard) <- takeProbeText "guard" afterImage
            (state, afterState) <- takeProbePath "state" isAbsolute afterGuard
            (cpu, mem, disk, trailing) <- sizing afterState
            Right (IncusProviderProbe name image guard state cpu mem disk, trailing)
        "lima-provider-probe" -> guest LimaProviderProbe count fields
        "wsl2-provider-probe" -> guest Wsl2ProviderProbe count fields
        _ -> Left "the canonical provider probe kind is malformed"
  where
    guest make count fields = do
        requireCanonical (count == 6) "the canonical guest provider probe is malformed"
        (name, afterName) <- takeProbeText "name" fields
        (cpu, mem, disk, afterStorage) <- sizing afterName
        (host, afterHost) <- takeProbePath "host" isAbsolute afterStorage
        (insideGuest, trailing) <- takeProbePath "guest" Posix.isAbsolute afterHost
        Right (make name cpu mem disk host insideGuest, trailing)

    sizing fields = do
        (cpu, afterCpu) <- consumeCanonicalTaggedWord "cpu" fields
        requireCanonical (cpu > 0) "the canonical cpu value is malformed"
        (memory, afterMemory) <- takeProbeText "memory" afterCpu
        (storage, trailing) <- takeProbeText "storage" afterMemory
        Right (cpu, memory, storage, trailing)

consumeProbeText :: Text -> ByteString -> Either Text ByteString
consumeProbeText tag = fmap snd . takeProbeText tag

takeProbeText :: Text -> ByteString -> Either Text (Text, ByteString)
takeProbeText tag input = do
    (value, trailing) <- takeCanonicalTaggedText tag input
    requireCanonical
        (not (Text.null value) && Text.length value <= 32768 && not (Text.any (== '\0') value))
        ("the canonical provider probe " <> tag <> " is malformed")
    pure (value, trailing)

consumeProbePath :: Text -> (FilePath -> Bool) -> ByteString -> Either Text ByteString
consumeProbePath tag absolute = fmap snd . takeProbePath tag absolute

takeProbePath :: Text -> (FilePath -> Bool) -> ByteString -> Either Text (FilePath, ByteString)
takeProbePath tag absolute input = do
    tagged <- consumeCanonicalTag tag input
    (bytes, trailing) <- maybe (Left "the canonical provider probe path is malformed") Right (takeLengthFrame tagged)
    path <- decodeCanonicalRoot bytes
    requireCanonical (absolute path) ("the canonical provider probe " <> tag <> " is not absolute")
    pure (path, trailing)

consumeCanonicalChartWorkload :: ByteString -> Either Text ByteString
consumeCanonicalChartWorkload input = do
    remainder0 <- consumeCanonicalRecordHeader "chart-workload" 10 input
    remainder1 <- consumeCanonicalTaggedText "artifact-digest" remainder0
    remainder2 <- consumeCanonicalTaggedText "release" remainder1
    remainder3 <- consumeCanonicalTaggedText "namespace" remainder2
    remainder4 <- consumeCanonicalTaggedText "values-digest" remainder3
    remainder5 <- consumeCanonicalTaggedText "image-identity" remainder4
    remainder6 <- consumeCanonicalTaggedText "workload-key" remainder5
    remainder7 <- consumeCanonicalTaggedText "workload-digest" remainder6
    remainder8 <- consumeCanonicalTaggedText "activation-frame" remainder7
    remainder9 <- consumeCanonicalTaggedText "service-role" remainder8
    consumeCanonicalTextList "effects" remainder9

consumeCanonicalServiceActivation :: ByteString -> Either Text ByteString
consumeCanonicalServiceActivation input = do
    remainder0 <- consumeCanonicalRecordHeader "service-activation" 3 input
    remainder1 <- consumeCanonicalTaggedText "activation-frame" remainder0
    remainder2 <- consumeCanonicalTaggedText "service-role" remainder1
    consumeCanonicalTextList "effects" remainder2

takeCanonicalFrame :: ByteString -> Either Text (Text, ByteString)
takeCanonicalFrame input = do
    remainder0 <- consumeCanonicalRecordHeader "frame" 2 input
    (frame, remainder1) <- takeCanonicalTaggedText "id" remainder0
    remainder2 <- consumeCanonicalTaggedText "label" remainder1
    Right (frame, remainder2)

{- | Consume exactly the structural grammar emitted by 'encodeStep'.

The decoder deliberately returns no reconstructed step.  Its only result is
the unconsumed suffix, which lets the enclosing list prove both its declared
count and the absence of trailing bytes without manufacturing callbacks or
semantic graph evidence from durable data.
-}
consumeCanonicalStep :: Word64 -> ByteString -> Either Text ByteString
consumeCanonicalStep formatVersion input = do
    remainder0 <- takeCanonicalStepHeader formatVersion input
    (ordinal, remainder1) <- consumeCanonicalTaggedWord "ordinal" remainder0
    requireCanonical (ordinal > 0) "the canonical step ordinal is malformed"
    remainder2 <- consumeCanonicalTag "identity" remainder1 >>= consumeCanonicalStepIdentity
    remainder3 <- consumeCanonicalTag "implementation" remainder2 >>= consumeCanonicalImplementation
    (operation, remainder4) <- takeCanonicalTaggedText "operation" remainder3
    remainder5 <- consumeCanonicalTextList "projected-operations" remainder4
    remainder5a <- consumeCanonicalProviderResources remainder5
    remainder5p <- consumeCanonicalProviderProbes remainder5a
    remainder5s <- consumeCanonicalShareProbes remainder5p >>= consumeCanonicalAliasProbes >>= consumeCanonicalClusterObjectProbes >>= consumeCanonicalEmptyChildFrames >>= consumeCanonicalRecoveryObservers
    remainder5b <- consumeCanonicalList "chart-workloads" consumeCanonicalChartWorkload remainder5s
    remainder5c <- consumeCanonicalList "service-activations" consumeCanonicalServiceActivation remainder5b
    remainder6 <- consumeCanonicalTaggedText "label" remainder5c
    remainder7 <- consumeCanonicalFrame remainder6
    remainder8 <-
        consumeCanonicalList
            "dependencies"
            consumeCanonicalDependencyIdentity
            remainder7
    remainder9 <- consumeCanonicalTag "reverse-policy" remainder8 >>= consumeCanonicalReversePolicy
    remainder10 <- consumeCanonicalTag "reverse-adapter" remainder9 >>= consumeCanonicalReverseAdapter formatVersion operation
    (_, remainder11) <- takeCanonicalOwnResourceOmission formatVersion remainder10
    consumeCanonicalDescents formatVersion remainder11

consumeCanonicalStepIdentity :: ByteString -> Either Text ByteString
consumeCanonicalStepIdentity input = do
    (kind, remainder) <- takeCanonicalText "step identity" input
    case kind of
        "core-step" -> consumeCanonicalCoreStepId remainder
        "project-step" -> consumeCanonicalText "project step identity" remainder
        _ -> Left "the canonical step identity is malformed"

consumeCanonicalDependencyIdentity :: ByteString -> Either Text ByteString
consumeCanonicalDependencyIdentity input = do
    (kind, remainder) <- takeCanonicalText "dependency identity" input
    case kind of
        "core-step" -> consumeCanonicalCoreStepId remainder
        "project-step" -> consumeCanonicalText "project dependency identity" remainder
        _ -> Left "the canonical dependency identity is malformed"

consumeCanonicalCoreStepId :: ByteString -> Either Text ByteString
consumeCanonicalCoreStepId input = do
    (kind, remainder) <- takeCanonicalText "core step identity" input
    case kind of
        "ensure-tool" -> consumeCanonicalText "tool identity" remainder
        "post-handoff" -> consumeCanonicalText "handoff identity" remainder
        "deploy-vm" -> emptyValue remainder
        "copy-source" -> emptyValue remainder
        "build-pb" -> emptyValue remainder
        "build-image" -> emptyValue remainder
        "context-init" -> emptyValue remainder
        "deploy-kind" -> emptyValue remainder
        "deploy-chart" -> emptyValue remainder
        "expose-port" -> emptyValue remainder
        _ -> Left "the canonical core step identity is malformed"
  where
    emptyValue = consumeCanonicalEmptyText "core step identity"

consumeCanonicalImplementation :: ByteString -> Either Text ByteString
consumeCanonicalImplementation input = do
    (kind, remainder0) <- takeCanonicalText "step implementation" input
    (fieldCount, remainder1) <- takeCanonicalWord "step implementation field count" remainder0
    requireCanonical
        (fieldCount == 2)
        "the canonical step implementation field count is malformed"
    case kind of
        "core-implementation" -> do
            remainder2 <- consumeCanonicalTag "identity" remainder1 >>= consumeCanonicalCoreStepId
            consumeCanonicalPositiveTaggedWord "revision" remainder2
        "project-implementation" -> do
            remainder2 <- consumeCanonicalTaggedText "operation" remainder1
            consumeCanonicalPositiveTaggedWord "revision" remainder2
        _ -> Left "the canonical step implementation is malformed"

consumeCanonicalFrame :: ByteString -> Either Text ByteString
consumeCanonicalFrame input = do
    remainder0 <- consumeCanonicalRecordHeader "frame" 2 input
    remainder1 <- consumeCanonicalTaggedText "id" remainder0
    consumeCanonicalTaggedText "label" remainder1

consumeCanonicalReversePolicy :: ByteString -> Either Text ByteString
consumeCanonicalReversePolicy input = do
    (kind, remainder) <- takeCanonicalText "reverse policy" input
    case kind of
        "preserve" -> emptyValue remainder
        "core-managed" -> emptyValue remainder
        "project-managed" -> emptyValue remainder
        _ -> Left "the canonical reverse policy is malformed"
  where
    emptyValue = consumeCanonicalEmptyText "reverse policy"

consumeCanonicalReverseAdapter :: Word64 -> Text -> ByteString -> Either Text ByteString
consumeCanonicalReverseAdapter version operation = fmap snd . takeCanonicalRecoveryAdapter version operation

consumeCanonicalLiftContext :: ByteString -> Either Text ByteString
consumeCanonicalLiftContext = consumeCanonicalList "lift-layers" consumeCanonicalLiftLayer

consumeCanonicalLiftLayer :: ByteString -> Either Text ByteString
consumeCanonicalLiftLayer = fmap snd . takeCanonicalLiftLayer (Just ProviderGuestContainer)

consumeCanonicalConfigDelivery :: ByteString -> Either Text ByteString
consumeCanonicalConfigDelivery input = do
    remainder0 <- consumeCanonicalRecordHeader "config-delivery" 2 input
    remainder1 <- consumeCanonicalTaggedText "write-path" remainder0
    consumeCanonicalTaggedText "payload-digest" remainder1

consumeCanonicalRecordHeader :: Text -> Word64 -> ByteString -> Either Text ByteString
consumeCanonicalRecordHeader tag expectedFields input = do
    remainder <- consumeCanonicalTag tag input
    (observedFields, trailing) <- takeCanonicalWord (tag <> " field count") remainder
    requireCanonical
        (observedFields == expectedFields)
        ("the canonical " <> tag <> " field count is malformed")
    Right trailing

consumeCanonicalList ::
    Text ->
    (ByteString -> Either Text ByteString) ->
    ByteString ->
    Either Text ByteString
consumeCanonicalList tag consumeItem input = do
    remainder <- consumeCanonicalTag tag input
    (count, items) <- takeCanonicalWord (tag <> " count") remainder
    consumeCanonicalItems tag count consumeItem items

consumeCanonicalTextList :: Text -> ByteString -> Either Text ByteString
consumeCanonicalTextList tag = consumeCanonicalList tag (consumeCanonicalText (tag <> " item"))

consumeCanonicalItems ::
    Text ->
    Word64 ->
    (ByteString -> Either Text ByteString) ->
    ByteString ->
    Either Text ByteString
consumeCanonicalItems subject = go
  where
    go 0 _ input = Right input
    go remaining consumeItem input
        | ByteString.null input = Left ("the canonical " <> subject <> " is truncated")
        | otherwise =
            case consumeItem input of
                Left failure -> Left failure
                Right trailing
                    | ByteString.length trailing >= ByteString.length input ->
                        Left ("the canonical " <> subject <> " item is malformed")
                    | otherwise -> go (remaining - 1) consumeItem trailing

consumeCanonicalTag :: Text -> ByteString -> Either Text ByteString
consumeCanonicalTag expected input = do
    (observed, remainder) <- takeCanonicalText (expected <> " tag") input
    requireCanonical
        (observed == expected)
        ("the canonical " <> expected <> " tag is malformed")
    Right remainder

consumeCanonicalTaggedText :: Text -> ByteString -> Either Text ByteString
consumeCanonicalTaggedText tag input =
    consumeCanonicalTag tag input >>= consumeCanonicalText (tag <> " value")

consumeCanonicalTaggedWord :: Text -> ByteString -> Either Text (Word64, ByteString)
consumeCanonicalTaggedWord tag input = do
    remainder <- consumeCanonicalTag tag input
    takeCanonicalWord (tag <> " value") remainder

consumeCanonicalPositiveTaggedWord :: Text -> ByteString -> Either Text ByteString
consumeCanonicalPositiveTaggedWord tag input = do
    (value, remainder) <- consumeCanonicalTaggedWord tag input
    requireCanonical (value > 0) ("the canonical " <> tag <> " value is malformed")
    Right remainder

takeCanonicalTaggedBool :: Text -> ByteString -> Either Text (Bool, ByteString)
takeCanonicalTaggedBool tag input = do
    remainder <- consumeCanonicalTag tag input
    case ByteString.uncons remainder of
        Just (0, trailing) -> Right (False, trailing)
        Just (1, trailing) -> Right (True, trailing)
        _ -> Left ("the canonical " <> tag <> " boolean is malformed")

consumeCanonicalMaybe ::
    Text ->
    (ByteString -> Either Text ByteString) ->
    ByteString ->
    Either Text ByteString
consumeCanonicalMaybe subject consumePresent input =
    case ByteString.uncons input of
        Just (0, remainder) -> Right remainder
        Just (1, remainder) -> consumePresent remainder
        _ -> Left ("the canonical " <> subject <> " presence tag is malformed")

consumeCanonicalAbsent :: Text -> ByteString -> Either Text ByteString
consumeCanonicalAbsent subject input =
    case ByteString.uncons input of
        Just (0, remainder) -> Right remainder
        _ -> Left ("the canonical " <> subject <> " presence tag is malformed")

consumeCanonicalPresent ::
    Text ->
    (ByteString -> Either Text ByteString) ->
    ByteString ->
    Either Text ByteString
consumeCanonicalPresent subject consumePresent input =
    case ByteString.uncons input of
        Just (1, remainder) -> consumePresent remainder
        _ -> Left ("the canonical " <> subject <> " presence tag is malformed")

consumeCanonicalText :: Text -> ByteString -> Either Text ByteString
consumeCanonicalText subject input = snd <$> takeCanonicalText subject input

consumeCanonicalEmptyText :: Text -> ByteString -> Either Text ByteString
consumeCanonicalEmptyText subject input = do
    (value, remainder) <- takeCanonicalText subject input
    requireCanonical (Text.null value) ("the canonical " <> subject <> " value is malformed")
    Right remainder

takeCanonicalText :: Text -> ByteString -> Either Text (Text, ByteString)
takeCanonicalText subject input = do
    (bytes, remainder) <-
        maybe
            (Left ("the canonical " <> subject <> " is malformed"))
            Right
            (takeLengthFrame input)
    case TextEncoding.decodeUtf8' bytes of
        Left _ -> Left ("the canonical " <> subject <> " is not valid UTF-8")
        Right value -> Right (value, remainder)

takeCanonicalWord :: Text -> ByteString -> Either Text (Word64, ByteString)
takeCanonicalWord subject input =
    maybe
        (Left ("the canonical " <> subject <> " is malformed"))
        Right
        (takeWord64BE input)

requireCanonical :: Bool -> Text -> Either Text ()
requireCanonical condition failure
    | condition = Right ()
    | otherwise = Left failure

{- | Generate the local plan identity only after protected admission has
finished, and mint the exact bound snapshot/binding pair under that identity.
-}
withPersistedBoundPlanSnapshotKernel ::
    CanonicalPlanSnapshot ->
    ( forall planId.
      BoundPlanSnapshot scope specDigest planDigest planId ->
      PlanDigestBinding scope specDigest planDigest planId ->
      result
    ) ->
    result
withPersistedBoundPlanSnapshotKernel snapshot use =
    use
        (BoundPlanSnapshot snapshot)
        (PlanDigestBinding (canonicalPlanSnapshotDigest snapshot))

{- | A failure to admit an authored draft stream.

The structural failures are the existing closed 'StepPlanError' vocabulary;
the three draft-binding failures detect a stream assembled from evidence other
than the root and validated configuration supplied to this admission.
'PlanRecoveryEvidenceMismatch' reports which descriptive recovery term
disagreed without exposing canonical bytes.
-}
data PlanError
    = PlanDraftRootMismatch FilePath FilePath
    | PlanDraftSpecificationMismatch Text Text
    | PlanDraftConfigurationMismatch Text Text
    | PlanProjectedRootInvalid FilePath
    | PlanRecoveryEvidenceMismatch Text Text Text
    | PlanHandoffEvidenceMismatch Text Text Text
    | PlanResourceOperationMissing Text
    | PlanResourceKindMismatch Text Text
    | PlanDependencyEdgeMissing Text Text
    | PlanResourceBindingMismatch Text Text Text
    | PlanNodeResourceOutsidePrefix Text
    | PlanProjectedOperationMissing Text
    | InvalidProjectPlan StepPlanError
    deriving (Eq, Show)

{- | Narrow foundation seam for the finalized project-specification stream.

The caller supplies an already validated, non-empty 'StepPlan'; this function
only binds each node to the exact opaque root and validated configuration under
which the static project specification produced it.  The finalized
project-specification layer is responsible for invoking the project builder
with those same two values.
-}
planDraftsFromValidatedStepPlanKernel ::
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId config ->
    StepPlan ->
    NonEmpty (PlanDraft scope specDigest config)
planDraftsFromValidatedStepPlanKernel root config plan =
    planDraftsAtRoot (canonicalProjectRootPath root) config plan

planDraftsAtRoot ::
    FilePath -> ValidatedConfig scope specDigest configId config -> StepPlan -> NonEmpty (PlanDraft scope specDigest config)
planDraftsAtRoot root config plan =
    let firstStep :| remainingSteps = stepPlanSteps plan
     in makeDraft firstStep :| map makeDraft remainingSteps
  where
    makeDraft step =
        PlanDraft
            { internalDraftRoot = root
            , internalDraftSpecDigest = validatedConfigSpecDigest config
            , internalDraftConfigDigest = validatedConfigDigest config
            , internalDraftStep = step
            }

{- | Admit one exact draft stream and generate its local @planId@ only inside
the continuation.

The lifecycle-profile projections are supplied by the trusted construction
leaf, while specification and configuration identities are read directly from
the opaque 'ValidatedConfig'.  No independently supplied digest participates
in admission.
-}
withProjectPlanKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    (forall planId. ProjectPlan scope specDigest planId configId cfg -> a) ->
    Either PlanError a
withProjectPlanKernel profileName profileEpoch projectName storeIdentity root config drafts use = do
    admitted <-
        admitProjectPlanKernel
            profileName
            profileEpoch
            projectName
            storeIdentity
            root
            config
            drafts
    Right (use admitted)

{- | Build a migration-local plan from the root retained by its opaque drafts.
The returned digest binding is local to the same generative plan identity;
neither value is durable authority until Mode has persisted and read back
the canonical snapshot.
-}
withProspectiveProjectPlanKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    ( forall planDigest planId.
      ProjectPlan scope specDigest planId configId cfg ->
      PlanDigestBinding scope specDigest planDigest planId ->
      CanonicalPlanSnapshot ->
      result
    ) ->
    Either PlanError result
withProspectiveProjectPlanKernel profileName profileEpoch projectName storeIdentity config drafts use = do
    admitted <-
        admitProjectPlanAtRootKernel
            profileName
            profileEpoch
            projectName
            storeIdentity
            (internalDraftRoot (NonEmpty.head drafts))
            config
            drafts
    let snapshot = projectPlanCanonicalSnapshotKernel admitted
    pure (use admitted (mintPlanDigestBindingKernel (projectPlanIndexedSnapshotKernel admitted) (canonicalPlanSnapshotDigest snapshot)) snapshot)

{- | Reconstruct the caller's persisted plan-digest index under a fresh local
plan identity. Every canonical field is compared before minting the binding.
-}
withCompletedMigrationProjectPlanKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Text ->
    ByteString ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    (forall planId. ProjectPlan scope specDigest planId configId cfg -> PlanDigestBinding scope specDigest planDigest planId -> result) ->
    Either PlanError result
withCompletedMigrationProjectPlanKernel profileName profileEpoch projectName storeIdentity expectedPlan expectedConfig expectedBytes config drafts use = do
    candidate <- admitProjectPlanAtRootKernel profileName profileEpoch projectName storeIdentity (internalDraftRoot (NonEmpty.head drafts)) config drafts
    let admitted = matchRecordedPlanEncoding expectedPlan candidate
        snapshot = projectPlanCanonicalSnapshotKernel admitted
    requireEvidence "plan digest" expectedPlan (canonicalPlanSnapshotDigest snapshot)
    requireEvidence "configuration digest" expectedConfig (canonicalPlanSnapshotConfigDigest snapshot)
    if canonicalPlanSnapshotBytes snapshot /= expectedBytes
        then Left (PlanHandoffEvidenceMismatch "canonical snapshot bytes" "persisted bytes" "different bytes")
        else pure (use admitted (mintPlanDigestBindingKernel (projectPlanIndexedSnapshotKernel admitted) expectedPlan))
  where
    requireEvidence label expected observed
        | expected == observed = Right ()
        | otherwise = Left (PlanHandoffEvidenceMismatch label expected observed)

-- | Admit an independently projected plan at a canonical POSIX descriptor.
withProjectedProjectPlanKernel ::
    ProjectPlan scope specDigest parentPlanId parentConfigId cfg ->
    FilePath ->
    ValidatedConfig scope specDigest childConfigId (cfg scope) ->
    StepPlan ->
    ( forall childPlanDigest childPlanId.
      ProjectPlan scope specDigest childPlanId childConfigId cfg ->
      PlanDigestBinding scope specDigest childPlanDigest childPlanId ->
      result
    ) ->
    Either PlanError result
withProjectedProjectPlanKernel parent descriptor config plan use
    | not (canonicalProjectedRootKernel descriptor) =
        Left (PlanProjectedRootInvalid descriptor)
    | otherwise = do
        candidate <-
            admitProjectPlanAtRootKernel
                (projectPlanProfileNameKernel parent)
                (projectPlanProfileEpochKernel parent)
                (projectPlanProfileProjectNameKernel parent)
                (projectPlanProfileStoreIdentityKernel parent)
                descriptor
                config
                (planDraftsAtRoot descriptor config plan)
        let admitted = withProjectPlanSnapshotFormat (internalSnapshotFormatVersion (projectPlanCanonicalSnapshotKernel parent)) candidate
            snapshot = projectPlanIndexedSnapshotKernel admitted
            digest = projectPlanDigestKernel admitted
        Right (use admitted (mintPlanDigestBindingKernel snapshot digest))

canonicalProjectedRootKernel :: FilePath -> Bool
canonicalProjectedRootKernel descriptor =
    Posix.isAbsolute descriptor
        && Posix.isValid descriptor
        && '\\' `notElem` descriptor
        && all (`notElem` [".", ".."]) (Posix.splitDirectories descriptor)
        && Posix.normalise descriptor == descriptor
        && (descriptor == "/" || not (Posix.hasTrailingPathSeparator descriptor))

{- | Admit a child-local plan directly from the constructor-hidden draft root.

The authenticated handoff supplies the root-owned lifecycle/profile fields and
stable plan digest.  The first opaque draft supplies the canonical root; the
ordinary draft validator proves every remaining draft has that same root,
specification, and configuration.  The stable digest is compared before the
matching local 'PlanDigestBinding' is minted, and both local identities remain
inside the continuation.
-}
withChildProjectPlanKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    ( forall planId.
      ProjectPlan scope specDigest planId configId cfg ->
      PlanDigestBinding scope specDigest planDigest planId ->
      a
    ) ->
    Either PlanError a
withChildProjectPlanKernel profileName profileEpoch projectName storeIdentity signedPlanDigest config drafts use = do
    candidate <-
        admitProjectPlanAtRootKernel
            profileName
            profileEpoch
            projectName
            storeIdentity
            (internalDraftRoot (NonEmpty.head drafts))
            config
            drafts
    let admitted = matchRecordedPlanEncoding signedPlanDigest candidate
        observedPlanDigest = projectPlanDigestKernel admitted
    if observedPlanDigest /= signedPlanDigest
        then
            Left
                ( PlanHandoffEvidenceMismatch
                    "stable plan digest"
                    signedPlanDigest
                    observedPlanDigest
                )
        else
            Right
                ( use
                    admitted
                    ( mintPlanDigestBindingKernel
                        (projectPlanIndexedSnapshotKernel admitted)
                        signedPlanDigest
                    )
                )

{- | Admit a recovered plan under the fixed @planId@ generated by existing
snapshot admission.

The shared candidate builder performs exactly the fresh path's root, draft,
configuration, and structural validation. This seam has no rank-2 local
identity quantifier; the public recovery leaf validates the candidate against
the protected evidence package before exposing it.
-}
withRecoveredProjectPlanKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    (ProjectPlan scope specDigest planId configId cfg -> a) ->
    Either PlanError a
withRecoveredProjectPlanKernel profileName profileEpoch projectName storeIdentity retainedPlanDigest root config drafts use = do
    admitted <-
        admitProjectPlanKernel
            profileName
            profileEpoch
            projectName
            storeIdentity
            root
            config
            drafts
    Right (use (matchRecordedPlanEncoding retainedPlanDigest admitted))

projectPlanMatchesRecordedDigestKernel :: Text -> ProjectPlan scope specDigest planId configId cfg -> Bool
projectPlanMatchesRecordedDigestKernel expected plan =
    projectPlanDigestKernel (matchRecordedPlanEncoding expected plan) == expected

{- | Select another encoding only when it reproduces the exact recorded or
signed digest. The admitted configuration, steps, and reverse work stay the
same. Each caller still verifies its own protected or authenticated evidence.
-}
matchRecordedPlanEncoding :: Text -> ProjectPlan scope specDigest planId configId cfg -> ProjectPlan scope specDigest planId configId cfg
matchRecordedPlanEncoding expected candidate
    | projectPlanDigestKernel candidate == expected = candidate
    | otherwise = fromMaybe candidate (find ((== expected) . projectPlanDigestKernel) alternatives)
  where
    current = internalSnapshotFormatVersion (projectPlanCanonicalSnapshotKernel candidate)
    alternatives = [withProjectPlanSnapshotFormat version candidate | version <- authoredSnapshotFormatVersions, version /= current]

withProjectPlanSnapshotFormat :: Word64 -> ProjectPlan scope specDigest planId configId cfg -> ProjectPlan scope specDigest planId configId cfg
withProjectPlanSnapshotFormat version candidate@(ProjectPlan profile epoch project store root config plan topology (IndexedPlanSnapshot snapshot))
    | internalSnapshotFormatVersion snapshot == version = candidate
    | otherwise =
        let encoded = canonicalPlanSnapshotAtVersion version root (canonicalPlanSnapshotSpecDigest snapshot) (canonicalPlanSnapshotConfigDigest snapshot) plan
         in ProjectPlan profile epoch project store root config plan topology (IndexedPlanSnapshot encoded)

admitProjectPlanKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    Either PlanError (ProjectPlan scope specDigest planId configId cfg)
admitProjectPlanKernel profileName profileEpoch projectName storeIdentity root config drafts = do
    admitProjectPlanAtRootKernel
        profileName
        profileEpoch
        projectName
        storeIdentity
        (canonicalProjectRootPath root)
        config
        drafts

admitProjectPlanAtRootKernel ::
    Text ->
    Word64 ->
    Text ->
    Text ->
    FilePath ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    Either PlanError (ProjectPlan scope specDigest planId configId cfg)
admitProjectPlanAtRootKernel profileName profileEpoch projectName storeIdentity expectedRoot config drafts = do
    plan <- admitStepPlanAtRootKernel expectedRoot config drafts
    let admittedTopology = topologyFromAdmittedPlan plan
        snapshot =
            canonicalPlanSnapshot
                expectedRoot
                (validatedConfigSpecDigest config)
                (validatedConfigDigest config)
                plan
    Right
        ( ProjectPlan
            profileName
            profileEpoch
            projectName
            storeIdentity
            expectedRoot
            config
            plan
            admittedTopology
            (IndexedPlanSnapshot snapshot)
        )

{- | The forward projection a project plan admission at this root would build,
without a lifecycle profile.

It runs every profile-free admission check: the drafts' root, specification
and configuration bindings, the step plan's own validation, and the chart
workload, service activation and provider probe root declarations. The planned
steps carry a fresh plan identity that no admitted 'ProjectPlan' or
'StepExecution' shares, so they can be rendered but never run. It consumes no
profile slot and names no store, so a preview such as @project up --dry-run@
renders the chain an admission would run without holding Production authority.
-}
withPreviewPlannedStepsKernel ::
    CanonicalProjectRoot scope rootId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    (forall planId. NonEmpty (PlannedStep scope planId configId (cfg scope)) -> a) ->
    Either PlanError a
withPreviewPlannedStepsKernel root config drafts use = do
    let expectedRoot = canonicalProjectRootPath root
    plan <- admitStepPlanAtRootKernel expectedRoot config drafts
    let snapshot =
            canonicalPlanSnapshot
                expectedRoot
                (validatedConfigSpecDigest config)
                (validatedConfigDigest config)
                plan
    Right (use (plannedStepsOfKernel (canonicalPlanSnapshotDigest snapshot) plan))

admitStepPlanAtRootKernel ::
    FilePath ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    NonEmpty (PlanDraft scope specDigest (cfg scope)) ->
    Either PlanError StepPlan
admitStepPlanAtRootKernel expectedRoot config drafts = do
    validateDraftBindings
    plan <-
        case mkStepPlan (map internalDraftStep (NonEmpty.toList drafts)) of
            Left failure -> Left (InvalidProjectPlan failure)
            Right admitted -> Right admitted
    validateChartWorkloadDeclarations plan
    validateServiceActivationDeclarations plan
    validateProviderProbeRoots expectedRoot plan
    Right plan
  where
    expectedSpecDigest = validatedConfigSpecDigest config
    expectedConfigDigest = validatedConfigDigest config
    validateDraftBindings =
        case find ((/= expectedRoot) . internalDraftRoot) (NonEmpty.toList drafts) of
            Just draft ->
                Left
                    ( PlanDraftRootMismatch
                        expectedRoot
                        (internalDraftRoot draft)
                    )
            Nothing ->
                case find ((/= expectedSpecDigest) . internalDraftSpecDigest) (NonEmpty.toList drafts) of
                    Just draft ->
                        Left
                            ( PlanDraftSpecificationMismatch
                                expectedSpecDigest
                                (internalDraftSpecDigest draft)
                            )
                    Nothing ->
                        case find ((/= expectedConfigDigest) . internalDraftConfigDigest) (NonEmpty.toList drafts) of
                            Just draft ->
                                Left
                                    ( PlanDraftConfigurationMismatch
                                        expectedConfigDigest
                                        (internalDraftConfigDigest draft)
                                    )
                            Nothing -> Right ()

validateProviderProbeRoots :: FilePath -> StepPlan -> Either PlanError ()
validateProviderProbeRoots expectedRoot plan = mapM_ validate (NonEmpty.toList (stepPlanSteps plan))
  where
    validate step = case stepProviderProbeDescriptions step of
        [DirectProviderProbe root _]
            | root /= expectedRoot -> Left (PlanResourceBindingMismatch "direct provider probe root" (Text.pack expectedRoot) (Text.pack root))
        _ -> Right ()

validateChartWorkloadDeclarations :: StepPlan -> Either PlanError ()
validateChartWorkloadDeclarations plan = mapM_ validate (NonEmpty.toList (stepPlanSteps plan))
  where
    validate step = case stepChartWorkloadResourceDeclarations step of
        []
            | stepIdentity step == CoreStepIdentity DeployChartId ->
                binding "chart workload declaration count" "one" "0"
            | otherwise -> Right ()
        [declaration]
            | stepIdentity step /= CoreStepIdentity DeployChartId ->
                binding "chart operation" "core:deploy-chart" (Text.pack (operationKeyText (stepOperationKey step)))
            | otherwise -> do
                validateFields declaration
                let clusters =
                        [ dependency
                        | dependencyIdentity <- stepDependencies plan step
                        , Just dependency <- [find ((== dependencyIdentity) . stepIdentity) (NonEmpty.toList (stepPlanSteps plan))]
                        , stepIdentity dependency == CoreStepIdentity DeployKindId
                        , frameId (stepFrame dependency) == frameId (stepFrame step)
                        ]
                case clusters of
                    [_] -> Right ()
                    [] -> binding "chart cluster parent" "one same-frame cluster dependency" "none"
                    _ -> binding "chart cluster parent" "one same-frame cluster dependency" "duplicate"
        declarations -> binding "chart workload declaration count" "one" (Text.pack (show (length declarations)))
    -- The declaration's coordinates are non-empty by construction; its effect set is checked here.
    validateFields declaration =
        let effects = chartDeclarationEffects declaration
         in if null effects || length effects /= length (List.nub effects) || any Text.null effects
                then binding "chart effects" "a non-empty unique set" "empty or duplicate"
                else Right ()
    binding field expected observed = Left (PlanResourceBindingMismatch field expected observed)

validateServiceActivationDeclarations :: StepPlan -> Either PlanError ()
validateServiceActivationDeclarations plan = do
    mapM_ validate (NonEmpty.toList (stepPlanSteps plan))
    let frames =
            [ activationFrameText activationFrame
            | step <- NonEmpty.toList (stepPlanSteps plan)
            , (activationFrame, _, _) <- stepServiceActivationDeclarations step
            ]
                ++ [ activationFrameText (chartDeclarationActivationFrame declaration)
                   | step <- NonEmpty.toList (stepPlanSteps plan)
                   , declaration <- stepChartWorkloadResourceDeclarations step
                   ]
    if length frames == length (List.nub frames)
        then Right ()
        else binding "service activation frame" "unique" "duplicate"
  where
    validate step = case stepServiceActivationDeclarations step of
        [] -> Right ()
        [(activationFrame, serviceRole, effects)] -> do
            mapM_
                (\(label, value) -> if Text.null value then binding label "non-empty" "empty" else Right ())
                [("service activation frame", activationFrameText activationFrame), ("service activation role", serviceRoleText serviceRole)]
            if null effects || length effects /= length (List.nub effects) || any Text.null effects
                then binding "service activation effects" "a non-empty unique set" "empty or duplicate"
                else Right ()
        declarations -> binding "service activation declaration count" "at most one per step" (Text.pack (show (length declarations)))
    binding field expected observed = Left (PlanResourceBindingMismatch field expected observed)

serviceActivationPlacementsKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    [(Text, Text, Text, [Text])]
serviceActivationPlacementsKernel plan =
    [ (activationFrameText activationFrame, planDigest, serviceRoleText serviceRole, effects)
    | step <- NonEmpty.toList (stepPlanSteps (projectPlanStepPlanKernel plan))
    , (activationFrame, serviceRole, effects) <- stepServiceActivationDeclarations step
    ]
  where
    planDigest = canonicalPlanSnapshotDigest (projectPlanCanonicalSnapshotKernel plan)

withProjectChartWorkloadResourceKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    OperationKey ->
    (forall resourceId frame. ChartWorkloadResource scope planId resourceId frame -> result) ->
    Either PlanError result
withProjectChartWorkloadResourceKernel plan operation consume = do
    step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep graph key)
    if stepIdentity step /= CoreStepIdentity DeployChartId
        then Left (PlanResourceKindMismatch key "chart workload")
        else case stepChartWorkloadResourceDeclarations step of
            [declaration] ->
                case [ Text.pack (operationKeyText (stepOperationKey dependency))
                     | dependencyIdentity <- stepDependencies graph step
                     , Just dependency <- [find ((== dependencyIdentity) . stepIdentity) (NonEmpty.toList (stepPlanSteps graph))]
                     , stepIdentity dependency == CoreStepIdentity DeployKindId
                     , frameId (stepFrame dependency) == frameId (stepFrame step)
                     ] of
                    [clusterKey] ->
                        pure
                            ( consume
                                ( chartWorkloadResourceOf
                                    declaration
                                    key
                                    (Text.pack (frameId (stepFrame step)))
                                    (canonicalPlanSnapshotDigest snapshot)
                                    clusterKey
                                )
                            )
                    _ -> Left (PlanResourceBindingMismatch "chart cluster parent" "one same-frame cluster dependency" "not one")
            _ -> Left (PlanResourceBindingMismatch "chart workload declaration count" "one" "not one")
  where
    graph = projectPlanStepPlanKernel plan
    snapshot = case plan of ProjectPlan _ _ _ _ _ _ _ _ (IndexedPlanSnapshot retained) -> retained
    key = Text.pack (operationKeyText operation)

{- | Project the exact admitted graph in its validated dependency order.

The first node has an empty prefix.  Every later node retains the operation key
and frame of each earlier node, which is exactly the dependency relation
validated by 'mkStepPlan'.
-}
forwardKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    NonEmpty (PlannedStep scope planId configId (cfg scope))
forwardKernel
    (ProjectPlan _ _ _ _ _ _ plan _ (IndexedPlanSnapshot snapshot)) =
        plannedStepsOfKernel (canonicalPlanSnapshotDigest snapshot) plan

-- | Project an admitted step plan's forward nodes under one plan digest.
plannedStepsOfKernel :: Text -> StepPlan -> NonEmpty (PlannedStep scope planId configId config)
plannedStepsOfKernel digest plan =
    let firstStep :| remainingSteps = stepPlanSteps plan
     in PlannedStep digest firstStep [] (resourceMembers [firstStep]) :| go [firstStep] remainingSteps
  where
    go _ [] = []
    go preceding (step : rest) =
        PlannedStep digest step (map dependencyView preceding) (resourceMembers (preceding ++ [step]))
            : go (preceding ++ [step]) rest
    dependencyView dependency =
        ( stepOperationKey dependency
        , Text.pack (frameId (stepFrame dependency))
        )
    -- The resource-bearing steps of a node's prefix and the node itself, each placed
    -- by the one 'resourceFrame' rule and marked provider or not, so the node route
    -- places and admits a provider exactly as the plan route does.
    resourceMembers steps =
        [ member
        | step <- steps
        , Just member <- [resourceMember plan step]
        ]

-- | The one resource a step bears, with its placed frame and provider admission.
resourceMember :: StepPlan -> Step -> Maybe (Text, Text, Bool)
resourceMember graph step =
    case resourceKindsForStep step of
        [SomePlannedResourceKind kind] ->
            either
                (const Nothing)
                (\frame -> Just (Text.pack (operationKeyText (stepOperationKey step)), frame, providerKind kind))
                (resourceFrame graph kind step)
        _ -> Nothing

-- | Retain raw-step projection inside the kernel and its facade/child consumers.
plannedStepStepKernel :: PlannedStep scope planId configId config -> Step
plannedStepStepKernel (PlannedStep _ step _ _) = step

plannedStepLabelKernel :: PlannedStep scope planId configId config -> Text
plannedStepLabelKernel (PlannedStep _ step _ _) = Text.pack (stepLabel step)

plannedStepFrameIdKernel :: PlannedStep scope planId configId config -> Text
plannedStepFrameIdKernel (PlannedStep _ step _ _) = Text.pack (frameId (stepFrame step))

plannedStepFrameLabelKernel :: PlannedStep scope planId configId config -> Text
plannedStepFrameLabelKernel (PlannedStep _ step _ _) = Text.pack (frameLabel (stepFrame step))

plannedStepOperationKeyKernel :: PlannedStep scope planId configId config -> OperationKey
plannedStepOperationKeyKernel (PlannedStep _ step _ _) = stepOperationKey step

{- | The recovery observer the admitted plan binds to one of its operations:
the operation's frame, its step, and the step's declared observer. Descriptive
only; an operation the plan does not admit, or whose step declares no observer,
has none.
-}
plannedRecoveryObserverKernel ::
    ProjectPlan scope specDigest planId configId cfg -> Text -> Maybe (Text, Step, RecoveryObserver)
plannedRecoveryObserverKernel plan operation =
    case [ (Text.pack (frameId (stepFrame step)), step, observer)
         | PlannedStep _ step _ _ <- NonEmpty.toList (forwardKernel plan)
         , Text.pack (operationKeyText (stepOperationKey step)) == operation
         , Just observer <- [stepRecoveryObserver step]
         ] of
        [declared] -> Just declared
        _ -> Nothing

plannedStepDependencyOperationsKernel ::
    PlannedStep scope planId configId config ->
    [(OperationKey, Text)]
plannedStepDependencyOperationsKernel (PlannedStep _ _ dependencies _) = dependencies

{- | Resolve closed-family and declared provider dependencies to resource frames
from the admitted graph. Synthetic resources need their own projections.
A provider declaration may place its resource in the immediate child frame.
-}
plannedResourceDependencyFramesKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Either PlanError [(OperationKey, Text)]
plannedResourceDependencyFramesKernel plan planned@(PlannedStep digest _ dependencies _) = do
    requireBinding "resource prerequisite plan" (projectPlanDigestKernel plan) digest
    targetStep <- maybe (Left (PlanResourceOperationMissing targetKey)) Right (findStep graph targetKey)
    let exact = [(stepOperationKey step, Text.pack (frameId (stepFrame step))) | step <- NonEmpty.toList (stepPlanSteps graph), stepIdentity step `elem` stepDependencies graph targetStep]
    if dependencies /= exact
        then Left (PlanResourceBindingMismatch "resource prerequisite prefix" "the retained plan prefix" "a different prefix")
        else concat <$> traverse resolve dependencies
  where
    graph = projectPlanStepPlanKernel plan
    targetKey = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned))
    resolve (key, _) = do
        step <- maybe (Left (PlanResourceOperationMissing (Text.pack (operationKeyText key)))) Right (findStep graph (Text.pack (operationKeyText key)))
        case resourceKindsForStep step of
            [] -> Right []
            [kind] -> (: []) <$> resource key step kind
            _ -> Left (PlanResourceBindingMismatch "resource declaration" "one resource kind" "duplicate")
    resource key step (SomePlannedResourceKind kind) = do
        frame <- resourceFrame graph kind step
        pure (key, frame)

{- | Retain the plan's resource kind alongside each ordered dependency key.
The Boolean marks the provider family, including project-declared providers.
-}
plannedResourceDependencyKindsKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Either PlanError [(Text, Bool)]
plannedResourceDependencyKindsKernel plan planned = do
    dependencies <- plannedResourceDependencyFramesKernel plan planned
    traverse classify dependencies
  where
    graph = projectPlanStepPlanKernel plan
    classify (key, _) = do
        let name = Text.pack (operationKeyText key)
        step <- maybe (Left (PlanResourceOperationMissing name)) Right (findStep graph name)
        case resourceKindsForStep step of
            [SomePlannedResourceKind kind] -> Right (name, providerKind kind)
            _ -> Left (PlanResourceBindingMismatch "resource declaration" "one resource kind" "not one")

{- | The exact resource-bearing prefix and own resource, with their real
resource frames. Non-resource steps remain absent from this authority view.
-}
plannedResourceMembersKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Either PlanError [(Text, Text, Bool)]
plannedResourceMembersKernel plan planned = do
    dependencies <- plannedResourceDependencyFramesKernel plan planned
    prefix <- traverse member dependencies
    let ownKey = plannedStepOperationKeyKernel planned
        ownName = Text.pack (operationKeyText ownKey)
    own <- maybe (Left (PlanResourceOperationMissing ownName)) Right (findStep graph ownName)
    ownMembers <- case resourceKindsForStep own of
        [] -> Right []
        [SomePlannedResourceKind kind] -> do
            frame <- resourceFrame graph kind own
            Right [(ownName, frame, providerKind kind)]
        _ -> Left (PlanResourceBindingMismatch "resource declaration" "one resource kind" "duplicate")
    pure (prefix <> ownMembers)
  where
    graph = projectPlanStepPlanKernel plan
    member (key, frame) = do
        let name = Text.pack (operationKeyText key)
        step <- maybe (Left (PlanResourceOperationMissing name)) Right (findStep graph name)
        case resourceKindsForStep step of
            [SomePlannedResourceKind kind] -> Right (name, frame, providerKind kind)
            _ -> Left (PlanResourceBindingMismatch "resource declaration" "one resource kind" "not one")

resourceKindsForStep :: Step -> [SomePlannedResourceKind]
resourceKindsForStep step =
    if null (stepProviderResourceDeclarations step) || any isProvider matching
        then matching
        else SomePlannedResourceKind ProviderResourceKind : matching
  where
    key = Text.pack (operationKeyText (stepOperationKey step))
    matching = [wrapped | wrapped@(SomePlannedResourceKind kind) <- plannedResourceKinds, key == plannedKindKey kind]
    isProvider (SomePlannedResourceKind kind) = providerKind kind

{- | Project only resource identities justified by the admitted node. Existing
resources use the same coordinates as newly acquired resources; their
existence and readiness are established separately by root-owned probes.
-}
plannedResourceCoordinatesKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Text ->
    Either PlanError ((Text, Text), [(Text, Text)])
plannedResourceCoordinatesKernel plan planned requested
    | requested /= nodeKey = plannedGuestAliasCoordinatesKernel plan planned requested
    | otherwise = do
        dependencies <- plannedResourceDependencyFramesKernel plan planned
        step <- maybe (Left (PlanResourceOperationMissing nodeKey)) Right (findStep graph nodeKey)
        if stepIdentity step == CoreStepIdentity DeployChartId
            then withProjectChartWorkloadResourceKernel plan (stepOperationKey step) $ \chart ->
                withChartWorkloadResourceDetailsKernel chart $ \_ _ _ _ _ _ _ _ _ _ _ clusterKey ->
                    let frame = chartWorkloadResourceFrameKernel chart
                     in ((nodeKey, frame), [(clusterKey, frame)])
            else case resourceKindsForStep step of
                [SomePlannedResourceKind kind] -> do
                    frame <- resourceFrame graph kind step
                    pure ((nodeKey, frame), [(Text.pack (operationKeyText key), dependencyFrame) | (key, dependencyFrame) <- dependencies])
                [] -> Left (PlanResourceKindMismatch nodeKey "managed resource")
                _ -> Left (PlanResourceBindingMismatch "resource declaration" "one resource kind" "duplicate")
  where
    graph = projectPlanStepPlanKernel plan
    nodeKey = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned))

{- | Descriptive identity for a root-selected probe. This value contains no
backend observation, callback, readiness evidence, or permission to grant.
-}
data RootProbeFamily
    = RootProviderProbe
    | RootDurableShareProbe
    | RootDurableAliasProbe
    | RootDockerProbe
    | RootObjectStoreProbe
    | RootRegistryProbe
    | RootClusterProbe
    | RootChartWorkloadProbe
    deriving (Eq, Show)

data RootProbeIdentity = RootProbeIdentity Text Text Text RootProbeFamily
    deriving (Eq, Show)

rootProbeIdentityCoordinatesKernel :: RootProbeIdentity -> (Text, Text, Text, Text)
rootProbeIdentityCoordinatesKernel (RootProbeIdentity digest frame key kind) =
    (digest, frame, key, rootProbeFamilyName kind)

rootProbeIdentityFamilyKernel :: RootProbeIdentity -> RootProbeFamily
rootProbeIdentityFamilyKernel (RootProbeIdentity _ _ _ family) = family

{- | Reconstruct only the description bound to this exact provider identity.
This describes a target and grants no observation or mutation authority.
-}
withRootProviderProbeDescriptionKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    RootProbeIdentity ->
    (ProviderProbeDescription -> result) ->
    Either PlanError result
withRootProviderProbeDescriptionKernel plan (RootProbeIdentity digest frame key family) consume = do
    requireBinding "provider root probe plan" (projectPlanDigestKernel plan) digest
    if family /= RootProviderProbe
        then Left (PlanResourceKindMismatch key "provider")
        else do
            let graph = projectPlanStepPlanKernel plan
            step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep graph key)
            _ <- resourceFrame graph ProviderResourceKind step
            requireBinding "provider root probe frame" (Text.pack (frameId (stepFrame step))) frame
            case stepProviderProbeDescriptions step of
                [description] -> Right (consume description)
                _ -> Left (PlanResourceBindingMismatch "provider root probe description" "one admitted description" "not one")

-- | Recover descriptive share paths only from the exact admitted share identity.
withRootShareProbeDescriptionKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    RootProbeIdentity ->
    (ShareProbeDescription -> result) ->
    Either PlanError result
withRootShareProbeDescriptionKernel plan (RootProbeIdentity digest frame key family) consume = do
    requireBinding "share root probe plan" (projectPlanDigestKernel plan) digest
    if family /= RootDurableShareProbe
        then Left (PlanResourceKindMismatch key "durable share")
        else do
            let graph = projectPlanStepPlanKernel plan
            step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep graph key)
            actualFrame <- resourceFrame graph DurableShareResourceKind step
            requireBinding "share root probe frame" actualFrame frame
            case stepShareProbeDescriptions step of
                [description] -> Right (consume description)
                _ -> Left (PlanResourceBindingMismatch "share root probe description" "one admitted description" "not one")

{- | Recover the guest alias path and link target only from the exact admitted
alias identity: the one step projecting it must declare exactly one alias.
-}
withRootAliasProbeDescriptionKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    RootProbeIdentity ->
    (AliasProbeDescription -> result) ->
    Either PlanError result
withRootAliasProbeDescriptionKernel plan (RootProbeIdentity digest frame key family) consume = do
    requireBinding "alias root probe plan" (projectPlanDigestKernel plan) digest
    if family /= RootDurableAliasProbe
        then Left (PlanResourceKindMismatch key "durable alias")
        else do
            let graph = projectPlanStepPlanKernel plan
                projects step = key `elem` map (Text.pack . operationKeyText) (stepProjectedOperations step)
            step <- case filter projects (NonEmpty.toList (stepPlanSteps graph)) of
                [declaring] -> Right declaring
                [] -> Left (PlanResourceOperationMissing key)
                _ -> Left (PlanResourceBindingMismatch "alias root probe step" "one projecting step" "several")
            shareFrame <- resourceFrame graph DurableShareResourceKind step
            requireBinding "alias root probe frame" shareFrame frame
            case stepAliasProbeDescriptions step of
                [description] -> Right (consume description)
                _ -> Left (PlanResourceBindingMismatch "alias root probe description" "one admitted description" "not one")

{- | Select the alias's sole durable-share edge from the admitted graph: the
share is the step projecting the alias, so a caller cannot name another.
-}
rootAliasShareProbeIdentityKernel ::
    ProjectPlan scope specDigest planId configId cfg -> RootProbeIdentity -> Either PlanError RootProbeIdentity
rootAliasShareProbeIdentityKernel plan identity = do
    _ <- withRootAliasProbeDescriptionKernel plan identity id
    let (_, _, key, _) = rootProbeIdentityCoordinatesKernel identity
        projects planned = key `elem` map (Text.pack . operationKeyText) (plannedStepProjectedOperationKeysKernel planned)
    node <- maybe (Left (PlanResourceOperationMissing key)) Right (find projects (NonEmpty.toList (forwardKernel plan)))
    (selected, dependencies) <- plannedRootProbeIdentitiesKernel plan node key
    if identity /= selected
        then Left (PlanResourceBindingMismatch "alias root probe identity" "the admitted alias" "a different resource")
        else pure ()
    case dependencies of
        [share] | rootProbeIdentityFamilyKernel share == RootDurableShareProbe -> Right share
        _ -> Left (PlanResourceBindingMismatch "alias root probe share" "one admitted durable share" "not one")

{- | The guest-alias probe identities the admitted plan itself declares: each
projected guest-alias operation of a step that declares an alias probe.
-}
plannedRootAliasProbeIdentitiesKernel ::
    ProjectPlan scope specDigest planId configId cfg -> Either PlanError [RootProbeIdentity]
plannedRootAliasProbeIdentitiesKernel plan =
    fmap concat . sequence $
        [ fmap
            (\(identity, _) -> [identity | rootProbeIdentityFamilyKernel identity == RootDurableAliasProbe])
            (plannedRootProbeIdentitiesKernel plan node key)
        | node <- NonEmpty.toList (forwardKernel plan)
        , not (null (stepAliasProbeDescriptions (plannedStepStepKernel node)))
        , key <- map (Text.pack . operationKeyText) (plannedStepProjectedOperationKeysKernel node)
        , "/guest-alias" `Text.isSuffixOf` key
        ]

{- | Recover the cluster object only from the exact admitted object-store,
registry, cluster or chart-workload identity; the step must declare exactly
one cluster object.
-}
withRootClusterObjectProbeDescriptionKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    RootProbeIdentity ->
    (ClusterObjectProbeDescription -> result) ->
    Either PlanError result
withRootClusterObjectProbeDescriptionKernel plan identity@(RootProbeIdentity _ _ key RootChartWorkloadProbe) consume = do
    -- The chart identity is checked against the admitted chart resource, its plan and frame.
    _ <- withRootChartProbeResourceKernel plan identity (const ())
    step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep (projectPlanStepPlanKernel plan) key)
    case stepClusterObjectProbeDescriptions step of
        [description] -> Right (consume description)
        _ -> Left (PlanResourceBindingMismatch "cluster object root probe description" "one admitted description" "not one")
withRootClusterObjectProbeDescriptionKernel plan (RootProbeIdentity digest frame key family) consume = do
    requireBinding "cluster object root probe plan" (projectPlanDigestKernel plan) digest
    resourceKind <- case family of
        RootObjectStoreProbe -> Right (SomePlannedResourceKind ObjectStoreResourceKind)
        RootRegistryProbe -> Right (SomePlannedResourceKind RegistryResourceKind)
        RootClusterProbe -> Right (SomePlannedResourceKind ClusterResourceKind)
        _ -> Left (PlanResourceKindMismatch key "cluster object")
    let graph = projectPlanStepPlanKernel plan
    step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep graph key)
    actualFrame <- case resourceKind of
        SomePlannedResourceKind kind -> resourceFrame graph kind step
    requireBinding "cluster object root probe frame" actualFrame frame
    case stepClusterObjectProbeDescriptions step of
        [description] -> Right (consume description)
        _ -> Left (PlanResourceBindingMismatch "cluster object root probe description" "one admitted description" "not one")

-- | Select the share's sole declared provider dependency from the admitted graph.
rootShareProviderProbeIdentityKernel ::
    ProjectPlan scope specDigest planId configId cfg -> RootProbeIdentity -> Either PlanError RootProbeIdentity
rootShareProviderProbeIdentityKernel plan identity = do
    _ <- withRootShareProbeDescriptionKernel plan identity id
    let (_, _, key, _) = rootProbeIdentityCoordinatesKernel identity
        matches planned = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned)) == key
    node <- maybe (Left (PlanResourceOperationMissing key)) Right (find matches (NonEmpty.toList (forwardKernel plan)))
    (selected, dependencies) <- plannedRootProbeIdentitiesKernel plan node key
    if identity == selected
        then Right ()
        else Left (PlanResourceBindingMismatch "share root probe identity" "the admitted share" "a different resource")
    case filter ((== RootProviderProbe) . rootProbeIdentityFamilyKernel) dependencies of
        [provider] -> Right provider
        _ -> Left (PlanResourceBindingMismatch "share provider dependency" "one admitted provider" "not one")

{- | Reconstruct a chart's declared backend inputs only from the admitted
graph and the exact root-selected identity. This projection supplies no
backend observation or authority to prepare an effect.
-}
withRootChartProbeResourceKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    RootProbeIdentity ->
    (forall resourceId frame. ChartWorkloadResource scope planId resourceId frame -> result) ->
    Either PlanError result
withRootChartProbeResourceKernel plan (RootProbeIdentity digest frame key family) consume = do
    requireBinding "chart root probe plan" (projectPlanDigestKernel plan) digest
    if family /= RootChartWorkloadProbe
        then Left (PlanResourceKindMismatch key "chart workload")
        else do
            step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep (projectPlanStepPlanKernel plan) key)
            withProjectChartWorkloadResourceKernel
                plan
                (stepOperationKey step)
                ( \chart ->
                    if chartWorkloadResourceFrameKernel chart == frame
                        then Right (consume chart)
                        else Left (PlanResourceBindingMismatch "chart root probe frame" (chartWorkloadResourceFrameKernel chart) frame)
                )
                >>= id

rootProbeFamilyName :: RootProbeFamily -> Text
rootProbeFamilyName family = case family of
    RootProviderProbe -> "provider"
    RootDurableShareProbe -> "durable share"
    RootDurableAliasProbe -> "durable alias"
    RootDockerProbe -> "Docker daemon"
    RootObjectStoreProbe -> "object store"
    RootRegistryProbe -> "registry"
    RootClusterProbe -> "cluster"
    RootChartWorkloadProbe -> "chart workload"

plannedRootProbeFamily :: PlannedResourceKind resource -> RootProbeFamily
plannedRootProbeFamily kind = case kind of
    ProviderResourceKind -> RootProviderProbe
    DurableShareResourceKind -> RootDurableShareProbe
    DockerResourceKind -> RootDockerProbe
    ObjectStoreResourceKind -> RootObjectStoreProbe
    RegistryResourceKind -> RootRegistryProbe
    ClusterResourceKind -> RootClusterProbe

{- | Bind probe identities to the exact retained plan resource coordinates.
Probe execution and conditional-version evidence are separate obligations.
-}
plannedRootProbeIdentitiesKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Text ->
    Either PlanError (RootProbeIdentity, [RootProbeIdentity])
plannedRootProbeIdentitiesKernel plan planned requested = do
    (targetCoordinate, dependencies) <- plannedResourceCoordinatesKernel plan planned requested
    targetIdentity <- identify targetCoordinate
    dependencyIdentities <- traverse identify dependencies
    pure (targetIdentity, dependencyIdentities)
  where
    graph = projectPlanStepPlanKernel plan
    digest = projectPlanDigestKernel plan
    ownKey = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned))
    -- The identity's frame is where the protected store files the resource:
    -- the frame of the step that owns it, as the canonical member set records
    -- it. A provider placed in its immediate child is filed there too, not at
    -- its placed frame.
    identify (key, frame)
        | key == requested && key /= ownKey = Right (RootProbeIdentity digest frame key RootDurableAliasProbe)
        | otherwise = do
            step <- maybe (Left (PlanResourceOperationMissing key)) Right (findStep graph key)
            let recorded = Text.pack (frameId (stepFrame step))
            if stepIdentity step == CoreStepIdentity DeployChartId
                then Right (RootProbeIdentity digest recorded key RootChartWorkloadProbe)
                else case resourceKindsForStep step of
                    [SomePlannedResourceKind kind] -> Right (RootProbeIdentity digest recorded key (plannedRootProbeFamily kind))
                    _ -> Left (PlanResourceBindingMismatch "root probe resource kind" "one admitted kind" "not one")

{- | Resolve the synthetic guest-alias target and its one durable-share edge.
The declaring share and its provider must both belong to the retained plan;
arbitrary projected operation keys do not imply a guest-alias resource.
-}
plannedGuestAliasCoordinatesKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Text ->
    Either PlanError ((Text, Text), [(Text, Text)])
plannedGuestAliasCoordinatesKernel plan planned requested = do
    _ <- plannedResourceDependencyFramesKernel plan planned
    share <- maybe (Left (PlanResourceOperationMissing shareKey)) Right (findStep graph shareKey)
    shareFrame <- resourceFrame graph DurableShareResourceKind share
    requireProjectedAlias share requested
    case providers of
        [provider] -> do
            _ <- resourceFrame graph ProviderResourceKind provider
            pure ((requested, shareFrame), [(shareKey, shareFrame)])
        [] -> Left (PlanResourceBindingMismatch "guest alias provider" "one admitted provider dependency" "none")
        _ -> Left (PlanResourceBindingMismatch "guest alias provider" "one admitted provider dependency" "duplicate")
  where
    graph = projectPlanStepPlanKernel plan
    shareKey = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned))
    providers =
        [ provider
        | (key, _) <- plannedStepDependencyOperationsKernel planned
        , let providerKey = Text.pack (operationKeyText key)
        , requested == providerKey <> "/" <> shareKey <> "/guest-alias"
        , Just provider <- [findStep graph providerKey]
        ]

plannedStepProjectedOperationKeysKernel ::
    PlannedStep scope planId configId config ->
    [OperationKey]
plannedStepProjectedOperationKeysKernel (PlannedStep _ step _ _) =
    stepProjectedOperations step

plannedResourceKeyKernel ::
    PlannedResource scope planId resourceId resource frame ->
    Text
plannedResourceKeyKernel (PlannedResource _ key _) = key

plannedResourceFrameKernel ::
    PlannedResource scope planId resourceId resource frame ->
    Text
plannedResourceFrameKernel (PlannedResource _ _ frame) = frame

plannedResourcePlanDigestKernel ::
    PlannedResource scope planId resourceId resource frame ->
    Text
plannedResourcePlanDigestKernel (PlannedResource digest _ _) = digest

plannedEdgeTargetKeyKernel ::
    PlannedEdge scope planId targetId target targetFrame dependencyId dependency dependencyFrame ->
    Text
plannedEdgeTargetKeyKernel (PlannedEdge targetKey _) = targetKey

plannedEdgeDependencyKeyKernel ::
    PlannedEdge scope planId targetId target targetFrame dependencyId dependency dependencyFrame ->
    Text
plannedEdgeDependencyKeyKernel (PlannedEdge _ dependency) = dependency

plannedKindKey :: PlannedResourceKind resource -> Text
plannedKindKey resourceKind =
    case resourceKind of
        ProviderResourceKind -> "core:deploy-vm"
        DurableShareResourceKind -> "core:copy-source"
        DockerResourceKind -> "core:ensure-docker"
        ObjectStoreResourceKind -> "project:deploy-object-store"
        RegistryResourceKind -> "project:deploy-registry"
        ClusterResourceKind -> "core:deploy-kind"

plannedKindName :: PlannedResourceKind resource -> Text
plannedKindName = rootProbeFamilyName . plannedRootProbeFamily

data SomePlannedResourceKind where
    SomePlannedResourceKind :: PlannedResourceKind resource -> SomePlannedResourceKind

-- | The canonical operation key for one closed plan resource family.
plannedResourceKindKeyKernel :: PlannedResourceKind resource -> Text
plannedResourceKindKeyKernel = plannedKindKey

plannedResourceFamilyKeysKernel :: [Text]
plannedResourceFamilyKeysKernel =
    [ plannedKindKey resourceKind
    | SomePlannedResourceKind resourceKind <- plannedResourceKinds
    ]

plannedResourceKinds :: [SomePlannedResourceKind]
plannedResourceKinds =
    [ SomePlannedResourceKind ProviderResourceKind
    , SomePlannedResourceKind DurableShareResourceKind
    , SomePlannedResourceKind DockerResourceKind
    , SomePlannedResourceKind ObjectStoreResourceKind
    , SomePlannedResourceKind RegistryResourceKind
    , SomePlannedResourceKind ClusterResourceKind
    ]

withProjectPlannedResourceOfKindKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResourceKind resource ->
    OperationKey ->
    ( forall resourceId frame.
      PlannedResource scope planId resourceId resource frame ->
      result
    ) ->
    Either PlanError result
withProjectPlannedResourceOfKindKernel plan resourceKind operationKey consume =
    withGraphResourceOfKind
        (projectPlanDigestKernel plan)
        (projectPlanStepPlanKernel plan)
        resourceKind
        (Text.pack (operationKeyText operationKey))
        consume

withProjectPlannedEdgeKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId targetId target targetFrame ->
    PlannedResource scope planId dependencyId dependency dependencyFrame ->
    ( PlannedEdge
        scope
        planId
        targetId
        target
        targetFrame
        dependencyId
        dependency
        dependencyFrame ->
      result
    ) ->
    Either PlanError result
withProjectPlannedEdgeKernel plan targetResource dependency consume = do
    targetStep <- validateGraphResource digest graph Nothing targetResource
    dependencyStep <- validateGraphResource digest graph Nothing dependency
    if stepIdentity dependencyStep `elem` stepDependencies graph targetStep
        then
            Right
                ( consume
                    ( PlannedEdge
                        (plannedResourceKeyKernel targetResource)
                        (plannedResourceKeyKernel dependency)
                    )
                )
        else
            Left
                ( PlanDependencyEdgeMissing
                    (plannedResourceKeyKernel targetResource)
                    (plannedResourceKeyKernel dependency)
                )
  where
    digest = projectPlanDigestKernel plan
    graph = projectPlanStepPlanKernel plan

withProjectProviderGuestAliasProjectionKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId shareId DurableShareResource shareFrame ->
    ( forall aliasId.
      PlannedResource scope planId aliasId DurableAliasResource shareFrame ->
      PlannedEdge
        scope
        planId
        aliasId
        DurableAliasResource
        shareFrame
        shareId
        DurableShareResource
        shareFrame ->
      result
    ) ->
    Either PlanError result
withProjectProviderGuestAliasProjectionKernel plan provider share consume = do
    providerStep <- validateGraphResource digest graph (Just (SomePlannedResourceKind ProviderResourceKind)) provider
    shareStep <- validateGraphResource digest graph (Just (SomePlannedResourceKind DurableShareResourceKind)) share
    requireKind ProviderResourceKind provider
    requireKind DurableShareResourceKind share
    requireDependency providerStep shareStep
    requireProjectedAlias shareStep aliasKey
    Right
        ( consume
            (PlannedResource digest aliasKey (plannedResourceFrameKernel share))
            (PlannedEdge aliasKey (plannedResourceKeyKernel share))
        )
  where
    digest = projectPlanDigestKernel plan
    graph = projectPlanStepPlanKernel plan
    aliasKey = guestAliasKey provider share
    requireDependency providerStep shareStep
        | stepIdentity providerStep `elem` stepDependencies graph shareStep = Right ()
        | otherwise =
            Left
                ( PlanDependencyEdgeMissing
                    (plannedResourceKeyKernel share)
                    (plannedResourceKeyKernel provider)
                )

withPlannedStepResourceOfKindKernel ::
    PlannedStep scope planId configId config ->
    PlannedResourceKind resource ->
    OperationKey ->
    ( forall resourceId frame.
      PlannedResource scope planId resourceId resource frame ->
      result
    ) ->
    Either PlanError result
withPlannedStepResourceOfKindKernel plannedStep resourceKind operationKey =
    withNodeResourceOfKind
        (plannedStepDigest plannedStep)
        (plannedStepResourceMembers plannedStep)
        resourceKind
        (Text.pack (operationKeyText operationKey))

withPlannedStepGuestAliasProjectionKernel ::
    PlannedStep scope planId configId config ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId shareId DurableShareResource shareFrame ->
    ( forall aliasId.
      PlannedResource scope planId aliasId DurableAliasResource shareFrame ->
      PlannedEdge
        scope
        planId
        aliasId
        DurableAliasResource
        shareFrame
        shareId
        DurableShareResource
        shareFrame ->
      result
    ) ->
    Either PlanError result
withPlannedStepGuestAliasProjectionKernel plannedStep =
    withNodeGuestAliasProjection
        (plannedStepDigest plannedStep)
        (plannedStepResourcePrefix plannedStep)
        (map (Text.pack . operationKeyText) (plannedStepProjectedOperationKeysKernel plannedStep))

withCompatibilityNodeResourceOfKindKernel ::
    Text ->
    [(Text, Text, Bool)] ->
    PlannedResourceKind resource ->
    Text ->
    ( forall resourceId frame.
      PlannedResource scope planId resourceId resource frame ->
      result
    ) ->
    Either PlanError result
withCompatibilityNodeResourceOfKindKernel digest resources resourceKind requestedKey consume =
    case find (\(key, _, _) -> key == requestedKey) resources of
        Nothing -> Left (PlanNodeResourceOutsidePrefix requestedKey)
        Just (_, frame, isProvider)
            | isProvider == providerKind resourceKind
                && (isProvider || requestedKey == plannedKindKey resourceKind) ->
                Right (consume (PlannedResource digest requestedKey frame))
            | otherwise -> Left (PlanResourceKindMismatch requestedKey (plannedKindName resourceKind))

withCompatibilityNodeGuestAliasProjectionKernel ::
    Text ->
    [(Text, Text)] ->
    [Text] ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId shareId DurableShareResource shareFrame ->
    ( forall aliasId.
      PlannedResource scope planId aliasId DurableAliasResource shareFrame ->
      PlannedEdge
        scope
        planId
        aliasId
        DurableAliasResource
        shareFrame
        shareId
        DurableShareResource
        shareFrame ->
      result
    ) ->
    Either PlanError result
withCompatibilityNodeGuestAliasProjectionKernel = withNodeGuestAliasProjection

withGraphResourceOfKind ::
    Text ->
    StepPlan ->
    PlannedResourceKind resource ->
    Text ->
    ( forall resourceId frame.
      PlannedResource scope planId resourceId resource frame ->
      result
    ) ->
    Either PlanError result
withGraphResourceOfKind digest graph resourceKind requestedKey consume
    | otherwise = case findStep graph requestedKey of
        Nothing -> Left (PlanResourceOperationMissing requestedKey)
        Just step -> do
            frame <- resourceFrame graph resourceKind step
            Right (consume (PlannedResource digest requestedKey frame))

withNodeResourceOfKind ::
    Text ->
    [(Text, Text, Bool)] ->
    PlannedResourceKind resource ->
    Text ->
    ( forall resourceId frame.
      PlannedResource scope planId resourceId resource frame ->
      result
    ) ->
    Either PlanError result
withNodeResourceOfKind digest members resourceKind requestedKey consume
    | not (providerKind resourceKind) && requestedKey /= plannedKindKey resourceKind =
        Left (PlanResourceKindMismatch requestedKey (plannedKindName resourceKind))
    | otherwise =
        case find (\(key, _, _) -> key == requestedKey) members of
            Nothing -> Left (PlanNodeResourceOutsidePrefix requestedKey)
            Just (_, frame, admitted)
                | admitted == providerKind resourceKind -> Right (consume (PlannedResource digest requestedKey frame))
                | otherwise -> Left (PlanResourceKindMismatch requestedKey (plannedKindName resourceKind))

withNodeGuestAliasProjection ::
    Text ->
    [(Text, Text)] ->
    [Text] ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId shareId DurableShareResource shareFrame ->
    ( forall aliasId.
      PlannedResource scope planId aliasId DurableAliasResource shareFrame ->
      PlannedEdge
        scope
        planId
        aliasId
        DurableAliasResource
        shareFrame
        shareId
        DurableShareResource
        shareFrame ->
      result
    ) ->
    Either PlanError result
withNodeGuestAliasProjection digest resources projected provider share consume = do
    validateNodeResource digest resources provider
    validateNodeResource digest resources share
    requireKind ProviderResourceKind provider
    requireKind DurableShareResourceKind share
    if precedes (plannedResourceKeyKernel provider) (plannedResourceKeyKernel share) resources
        then Right ()
        else
            Left
                ( PlanDependencyEdgeMissing
                    (plannedResourceKeyKernel share)
                    (plannedResourceKeyKernel provider)
                )
    requireProjectedKey projected aliasKey
    Right
        ( consume
            (PlannedResource digest aliasKey (plannedResourceFrameKernel share))
            (PlannedEdge aliasKey (plannedResourceKeyKernel share))
        )
  where
    aliasKey = guestAliasKey provider share

{- | Check a minted resource against the graph: the plan, the operation, and the
frame the one 'resourceFrame' rule places it at. A provider resource is placed by
its declaration, so it is checked against that frame rather than the authoring
step's own. A caller that knows the resource's kind names it; an edge, whose two
resources are kind-agnostic, passes 'Nothing' and the step's own admitted kinds
decide the accepted frames.
-}
validateGraphResource ::
    Text ->
    StepPlan ->
    Maybe SomePlannedResourceKind ->
    PlannedResource scope planId resourceId resource frame ->
    Either PlanError Step
validateGraphResource digest graph requestedKind resource = do
    requireBinding "plan digest" digest (plannedResourcePlanDigestKernel resource)
    step <-
        maybe
            (Left (PlanResourceOperationMissing (plannedResourceKeyKernel resource)))
            Right
            (findStep graph (plannedResourceKeyKernel resource))
    let current = Text.pack (frameId (stepFrame step))
        placed (SomePlannedResourceKind kind)
            | providerKind kind = resourceFrame graph kind step
            | otherwise = Right current
    accepted <- case requestedKind of
        Just kind -> (: []) <$> placed kind
        Nothing -> case resourceKindsForStep step of
            [] -> Right [current]
            kinds -> traverse placed kinds
    let observed = plannedResourceFrameKernel resource
    if observed `elem` accepted
        then Right step
        else case accepted of
            expected : _ -> Left (PlanResourceBindingMismatch "resource frame" expected observed)
            [] -> Left (PlanResourceBindingMismatch "resource frame" current observed)

validateNodeResource ::
    Text ->
    [(Text, Text)] ->
    PlannedResource scope planId resourceId resource frame ->
    Either PlanError ()
validateNodeResource digest resources resource = do
    requireBinding "plan digest" digest (plannedResourcePlanDigestKernel resource)
    case find ((== plannedResourceKeyKernel resource) . fst) resources of
        Nothing -> Left (PlanNodeResourceOutsidePrefix (plannedResourceKeyKernel resource))
        Just (_, frame) -> requireBinding "resource frame" frame (plannedResourceFrameKernel resource)

requireKind ::
    PlannedResourceKind resource ->
    PlannedResource scope planId resourceId resource frame ->
    Either PlanError ()
requireKind resourceKind resource
    | providerKind resourceKind = Right ()
    | plannedResourceKeyKernel resource == plannedKindKey resourceKind = Right ()
    | otherwise =
        Left
            ( PlanResourceKindMismatch
                (plannedResourceKeyKernel resource)
                (plannedKindName resourceKind)
            )

providerKind :: PlannedResourceKind resource -> Bool
providerKind ProviderResourceKind = True
providerKind _ = False

resourceFrame :: StepPlan -> PlannedResourceKind resource -> Step -> Either PlanError Text
resourceFrame graph resourceKind step
    | not (providerKind resourceKind) =
        if Text.pack (operationKeyText (stepOperationKey step)) == plannedKindKey resourceKind
            then Right currentFrame
            else Left (PlanResourceKindMismatch (Text.pack (operationKeyText (stepOperationKey step))) (plannedKindName resourceKind))
    | otherwise =
        case stepProviderResourceDeclarations step of
            [declaration]
                | providerResourceDeclarationTargetsChild declaration ->
                    maybe
                        (Left (PlanResourceBindingMismatch "provider target frame" "one immediate child" "none"))
                        (Right . Text.pack . frameId)
                        (immediateChild graph step)
                | otherwise -> Right currentFrame
            []
                | Text.pack (operationKeyText (stepOperationKey step)) == plannedKindKey ProviderResourceKind ->
                    Right currentFrame
            _ -> Left (PlanResourceKindMismatch (Text.pack (operationKeyText (stepOperationKey step))) (plannedKindName resourceKind))
  where
    currentFrame = Text.pack (frameId (stepFrame step))

immediateChild :: StepPlan -> Step -> Maybe StepFrame
immediateChild graph author = do
    child <- case frameDescents (frameId (stepFrame author)) graph of
        [(onlyChild, _)] -> Just onlyChild
        _ -> case stepPlanDescentTargets graph author of
            [(declaredChild, _)] -> Just declaredChild
            _ -> Nothing
    find ((== child) . frameId) (NonEmpty.toList (chainFrames graph))

requireProjectedAlias :: Step -> Text -> Either PlanError ()
requireProjectedAlias step =
    requireProjectedKey (map (Text.pack . operationKeyText) (stepProjectedOperations step))

requireProjectedKey :: [Text] -> Text -> Either PlanError ()
requireProjectedKey projected key
    | key `elem` projected = Right ()
    | otherwise = Left (PlanProjectedOperationMissing key)

requireBinding :: Text -> Text -> Text -> Either PlanError ()
requireBinding field expected observed
    | expected == observed = Right ()
    | otherwise = Left (PlanResourceBindingMismatch field expected observed)

findStep :: StepPlan -> Text -> Maybe Step
findStep graph requestedKey =
    find
        ((== Text.unpack requestedKey) . operationKeyText . stepOperationKey)
        (NonEmpty.toList (stepPlanSteps graph))

precedes :: Text -> Text -> [(Text, frame)] -> Bool
precedes earlier later ordered =
    case break ((== earlier) . fst) ordered of
        (_, _ : after) -> later `elem` map fst after
        (_, []) -> False

guestAliasKey ::
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId shareId DurableShareResource shareFrame ->
    Text
guestAliasKey provider share =
    plannedResourceKeyKernel provider
        <> "/"
        <> plannedResourceKeyKernel share
        <> "/guest-alias"

plannedStepDigest :: PlannedStep scope planId configId config -> Text
plannedStepDigest (PlannedStep digest _ _ _) = digest

plannedStepResourceMembers ::
    PlannedStep scope planId configId config ->
    [(Text, Text, Bool)]
plannedStepResourceMembers (PlannedStep _ _ _ members) = members

plannedStepResourcePrefix ::
    PlannedStep scope planId configId config ->
    [(Text, Text)]
plannedStepResourcePrefix (PlannedStep _ _ _ members) =
    [(key, frame) | (key, frame, _) <- members]

projectPlanDigestKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    Text
projectPlanDigestKernel = canonicalPlanSnapshotDigest . projectPlanCanonicalSnapshotKernel

-- | Evaluate only this node's pure preflight and require its exact ordered operations.
preflightPlannedStepKernel ::
    PlannedStep scope planId configId config -> HostConfig -> Either Text (PlannedEffectProposal scope planId)
preflightPlannedStepKernel planned host =
    maybe (Left "planned effect preflight: declaration is missing") id (preflightDeclaredPlannedStepKernel planned host)

-- | The undeclared route is explicit. A declared refusal must reach the caller.
preflightDeclaredPlannedStepKernel ::
    PlannedStep scope planId configId config ->
    HostConfig ->
    Maybe (Either Text (PlannedEffectProposal scope planId))
preflightDeclaredPlannedStepKernel planned@(PlannedStep _ step _ _) host =
    fmap (>>= validate) (stepEffectPreflight step host (operation :| projected))
  where
    operation = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned))
    projected = map (Text.pack . operationKeyText) (plannedStepProjectedOperationKeysKernel planned)
    validate proposed
        | [key | (key, _, _) <- proposed] /= operation : projected =
            Left "planned effect preflight: operations differ from the admitted node"
        | otherwise = do
            wire <-
                renderEffectProposalsKernel
                    [(GateOperationKey key, GateUnknownPhase phase, GateCallDigest digest) | (key, phase, digest) <- proposed]
            pure (PlannedEffectProposal operation (plannedStepFrameIdKernel planned) wire)

-- | Observe the exact node identity and canonical descriptive proposal.
withPlannedEffectProposalKernel :: PlannedEffectProposal scope planId -> (Text -> Text -> ByteString -> result) -> result
withPlannedEffectProposalKernel (PlannedEffectProposal operation frame wire) use = use operation frame wire

{- | Execute only the callback retained by this exact projected node.

The descriptor's @scope@ and @planId@ match the projected node by type. Its
operation and frame must also match before the retained callback runs.
-}
runPlannedStepKernel ::
    PlannedStep scope planId configId config ->
    StepExecution scope planId ->
    IO StepObservation
runPlannedStepKernel planned@(PlannedStep _ step _ _) execution
    | observedOperation /= expectedOperation || observedFrame /= expectedFrame =
        pure $
            StepRefused
                ( "planned step "
                    <> expectedOperation
                    <> " in frame "
                    <> expectedFrame
                    <> " cannot run descriptor "
                    <> observedOperation
                    <> " in frame "
                    <> observedFrame
                )
    | otherwise = runStep step execution
  where
    expectedOperation = Text.pack (operationKeyText (plannedStepOperationKeyKernel planned))
    expectedFrame = plannedStepFrameIdKernel planned
    observedOperation = stepExecutionOperationKey execution
    observedFrame = stepExecutionFrame execution

-- | Project the exact frame graph retained by an admitted plan.
topologyKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    DerivedTopology scope planId
topologyKernel (ProjectPlan _ _ _ _ _ _ _ derived _) = derived

topologyFrameOrderKernel ::
    DerivedTopology scope planId ->
    NonEmpty (Text, Text)
topologyFrameOrderKernel (DerivedTopology frames) =
    fmap
        (\frame -> (internalTopologyFrameId frame, internalTopologyFrameLabel frame))
        frames

-- | Ordered @(parent, child)@ edges.
topologyParentEdgesKernel :: DerivedTopology scope planId -> [(Text, Text)]
topologyParentEdgesKernel (DerivedTopology frames) =
    [ (parent, internalTopologyFrameId frame)
    | frame <- NonEmpty.toList frames
    , Just parent <- [internalTopologyParent frame]
    ]

-- | Ordered @(parent, child, lift)@ descent edges.
topologyDescentEdgesKernel ::
    DerivedTopology scope planId ->
    [(Text, Text, LiftContext)]
topologyDescentEdgesKernel (DerivedTopology frames) =
    [ (internalTopologyFrameId frame, child, context)
    | frame <- NonEmpty.toList frames
    , (child, context) <- internalTopologyDescents frame
    ]

topologyContainsFrameKernel :: DerivedTopology scope planId -> Text -> Bool
topologyContainsFrameKernel (DerivedTopology frames) requested =
    any ((== requested) . internalTopologyFrameId) frames

topologyFrameLabelKernel :: DerivedTopology scope planId -> Text -> Maybe Text
topologyFrameLabelKernel (DerivedTopology frames) requested =
    internalTopologyFrameLabel
        <$> find ((== requested) . internalTopologyFrameId) (NonEmpty.toList frames)

topologyParentFrameKernel :: DerivedTopology scope planId -> Text -> Maybe Text
topologyParentFrameKernel (DerivedTopology frames) requested =
    internalTopologyParent
        =<< find ((== requested) . internalTopologyFrameId) (NonEmpty.toList frames)

topologyDescentFromKernel ::
    DerivedTopology scope planId ->
    Text ->
    Maybe (Text, LiftContext)
topologyDescentFromKernel (DerivedTopology frames) requested = do
    frame <- find ((== requested) . internalTopologyFrameId) (NonEmpty.toList frames)
    case internalTopologyDescents frame of
        [child] -> Just child
        _ -> Nothing

-- | Build every frame's incoming edge and retained lifts from the admitted graph.
topologyFromAdmittedPlan :: StepPlan -> DerivedTopology scope planId
topologyFromAdmittedPlan plan = DerivedTopology (fmap makeFrame ordered)
  where
    ordered = chainFrames plan
    parents =
        [ (child, Text.pack parent)
        | frame <- NonEmpty.toList ordered
        , let parent = frameId frame
        , (child, _) <- frameDescents parent plan
        ]
    makeFrame frame =
        TopologyFrame
            { internalTopologyFrameId = Text.pack (frameId frame)
            , internalTopologyFrameLabel = Text.pack (frameLabel frame)
            , internalTopologyParent = lookup (frameId frame) parents
            , internalTopologyDescents = [(Text.pack child, lift) | (child, lift) <- frameDescents (frameId frame) plan]
            }

-- | Render the sole stable canonical snapshot retained by this project plan.
renderSnapshotKernel ::
    ProjectPlan scope specDigest planId configId cfg ->
    StablePlanSnapshot
renderSnapshotKernel (ProjectPlan _ _ _ _ _ _ _ _ (IndexedPlanSnapshot snapshot)) =
    StablePlanSnapshot snapshot

stablePlanSnapshotFormatVersionKernel :: StablePlanSnapshot -> Word64
stablePlanSnapshotFormatVersionKernel (StablePlanSnapshot snapshot) = internalSnapshotFormatVersion snapshot

stablePlanSnapshotRootKernel :: StablePlanSnapshot -> FilePath
stablePlanSnapshotRootKernel (StablePlanSnapshot snapshot) =
    canonicalPlanSnapshotRoot snapshot

stablePlanSnapshotSpecDigestKernel :: StablePlanSnapshot -> Text
stablePlanSnapshotSpecDigestKernel (StablePlanSnapshot snapshot) =
    canonicalPlanSnapshotSpecDigest snapshot

stablePlanSnapshotConfigDigestKernel :: StablePlanSnapshot -> Text
stablePlanSnapshotConfigDigestKernel (StablePlanSnapshot snapshot) =
    canonicalPlanSnapshotConfigDigest snapshot

stablePlanSnapshotBytesKernel :: StablePlanSnapshot -> ByteString
stablePlanSnapshotBytesKernel (StablePlanSnapshot snapshot) =
    canonicalPlanSnapshotBytes snapshot

stablePlanSnapshotDigestKernel :: StablePlanSnapshot -> Text
stablePlanSnapshotDigestKernel (StablePlanSnapshot snapshot) =
    canonicalPlanSnapshotDigest snapshot

canonicalPlanMagic :: ByteString
canonicalPlanMagic = "HOSTBOOTSTRAP-PLAN"

canonicalPlanSnapshotSpecDigest :: CanonicalPlanSnapshot -> Text
canonicalPlanSnapshotSpecDigest = internalSnapshotSpecDigest

{- | The exact root descriptor encoded into this snapshot.

A project plan retains the absolute path of its admitted 'CanonicalProjectRoot'.
-}
canonicalPlanSnapshotRoot :: CanonicalPlanSnapshot -> FilePath
canonicalPlanSnapshotRoot = internalSnapshotRoot

canonicalPlanSnapshotConfigDigest :: CanonicalPlanSnapshot -> Text
canonicalPlanSnapshotConfigDigest = internalSnapshotConfigDigest

canonicalPlanSnapshotBytes :: CanonicalPlanSnapshot -> ByteString
canonicalPlanSnapshotBytes = internalSnapshotBytes

canonicalPlanSnapshotDigest :: CanonicalPlanSnapshot -> Text
canonicalPlanSnapshotDigest = internalSnapshotDigest

requireTaggedText :: Text -> Text -> ByteString -> Either Text ByteString
requireTaggedText expectedTag expectedValue input = do
    (observedTag, afterTag) <-
        maybe (Left ("the canonical " <> expectedTag <> " tag is malformed")) Right (takeLengthFrame input)
    if observedTag /= TextEncoding.encodeUtf8 expectedTag
        then Left ("the canonical " <> expectedTag <> " tag is malformed")
        else do
            (observedValue, remainder) <-
                maybe
                    (Left ("the canonical " <> expectedTag <> " value is malformed"))
                    Right
                    (takeLengthFrame afterTag)
            if observedValue == TextEncoding.encodeUtf8 expectedValue
                then Right remainder
                else Left ("the canonical " <> expectedTag <> " value does not match")

takeLengthFrame :: ByteString -> Maybe (ByteString, ByteString)
takeLengthFrame input = do
    (lengthWord, payload) <- takeWord64BE input
    if lengthWord > fromIntegral (ByteString.length payload)
        then Nothing
        else Just (ByteString.splitAt (fromIntegral lengthWord) payload)

takeWord64BE :: ByteString -> Maybe (Word64, ByteString)
takeWord64BE input
    | ByteString.length input < 8 = Nothing
    | otherwise =
        let (prefix, remainder) = ByteString.splitAt 8 input
            value =
                ByteString.foldl'
                    (\accumulator byte -> shiftL accumulator 8 .|. fromIntegral byte)
                    0
                    prefix
         in Just (value, remainder)

takeWord32BE :: ByteString -> Maybe (Word32, ByteString)
takeWord32BE input
    | ByteString.length input < 4 = Nothing
    | otherwise =
        let (prefix, remainder) = ByteString.splitAt 4 input
            value =
                ByteString.foldl'
                    (\accumulator byte -> shiftL accumulator 8 .|. fromIntegral byte)
                    0
                    prefix
         in Just (value, remainder)

decodeCanonicalRoot :: ByteString -> Either Text FilePath
decodeCanonicalRoot bytes
    | ByteString.null bytes = Left "the canonical project root is empty"
    | ByteString.length bytes > maxCanonicalRootBytes =
        Left "the canonical project root exceeds the size limit"
    | ByteString.length bytes `mod` 4 /= 0 =
        Left "the canonical project root has a partial code point"
    | otherwise = go [] bytes
  where
    go reversed remaining
        | ByteString.null remaining = Right (reverse reversed)
        | otherwise = do
            (codePoint, trailing) <-
                maybe
                    (Left "the canonical project root has a partial code point")
                    Right
                    (takeWord32BE remaining)
            character <- decodeCodePoint codePoint
            go (character : reversed) trailing
    decodeCodePoint codePoint
        | codePoint == 0 = Left "the canonical project root contains NUL"
        | codePoint > 0x10FFFF =
            Left "the canonical project root code point is out of range"
        | otherwise = Right (chr (fromIntegral codePoint))

maxCanonicalRootBytes :: Int
maxCanonicalRootBytes = 131072

{- | Closed identity for the step's forward implementation. It deliberately
does not pretend to hash the opaque @IO@ callback: core implementations are
named by their closed core constructor and project implementations by their
validated project operation identity, with the explicit revision attached by
the step vocabulary.
-}
data StepImplementationId
    = CoreStepImplementation CoreStepId StepImplementationRevision
    | ProjectStepImplementation Text StepImplementationRevision
    deriving (Eq)

-- | Closed identity for the adapter used by the reverse projection.
data ReverseAdapterId
    = PreserveReverseAdapter StepReverseAdapterRevision
    | CoreManagedReverseAdapter StepImplementationId StepReverseAdapterRevision
    | ProjectManagedReverseAdapter StepImplementationId StepReverseAdapterRevision
    | DeclaredReverseAdapter StepImplementationId StepReverseAdapterRevision
    | NativeProviderReverseAdapter StepImplementationId
    deriving (Eq)

stepImplementationId :: Step -> StepImplementationId
stepImplementationId step =
    case stepIdentity step of
        CoreStepIdentity identity ->
            CoreStepImplementation identity (stepImplementationRevision step)
        ProjectStepIdentity _ ->
            ProjectStepImplementation
                (Text.pack (operationKeyText (stepOperationKey step)))
                (stepImplementationRevision step)

reverseAdapterId :: Step -> ReverseAdapterId
reverseAdapterId step
    | not (null (stepReverses step)) =
        DeclaredReverseAdapter implementation revision
    | otherwise =
        case stepReversePolicy step of
            PreserveOnReverse -> PreserveReverseAdapter revision
            CoreManagedReverse -> CoreManagedReverseAdapter implementation revision
            ProjectManagedReverse -> ProjectManagedReverseAdapter implementation revision
  where
    implementation = stepImplementationId step
    revision = stepReverseAdapterRevision step

{- | Encode the exact canonical root, a finalized specification identity, the
exact admitted config digest, and the validated step plan. The digest is
domain-separated by the spec identity while its cryptographic suffix covers
the exact canonical bytes.
-}
canonicalPlanSnapshot :: FilePath -> Text -> Text -> StepPlan -> CanonicalPlanSnapshot
canonicalPlanSnapshot root specDigest configDigest plan =
    canonicalPlanSnapshotAtVersion formatVersion root specDigest configDigest plan
  where
    formatVersion
        | any stepUsesNativeProviderReverse (stepPlanSteps plan) = nativeProviderReverseFormatVersion
        | any omitsOwnResourceRecord (stepPlanSteps plan) = explicitResourceMembershipFormatVersion
        | otherwise = canonicalPlanSnapshotFormatVersion

canonicalPlanSnapshotAtVersion :: Word64 -> FilePath -> Text -> Text -> StepPlan -> CanonicalPlanSnapshot
canonicalPlanSnapshotAtVersion formatVersion root specDigest configDigest plan =
    CanonicalPlanSnapshot
        { internalSnapshotFormatVersion = formatVersion
        , internalSnapshotRoot = root
        , internalSnapshotSpecDigest = specDigest
        , internalSnapshotConfigDigest = configDigest
        , internalSnapshotBytes = bytes
        , internalSnapshotDigest = specDigest <> ":" <> sha256Hex bytes
        }
  where
    steps = NonEmpty.toList (stepPlanSteps plan)
    bytes =
        LazyByteString.toStrict
            ( Builder.toLazyByteString
                ( Builder.byteString canonicalPlanMagic
                    <> Builder.word64BE formatVersion
                    <> taggedBuilder "root" (encodeCanonicalRoot root)
                    <> taggedText "spec-digest" specDigest
                    <> taggedText "config-digest" configDigest
                    <> taggedList "steps" (encodeStep formatVersion steps plan) steps
                )
            )

omitsOwnResourceRecord :: Step -> Bool
omitsOwnResourceRecord step = stepReversePolicy step /= PreserveOnReverse && not (stepHasOwnResourceRecord step)

encodeStep :: Word64 -> [Step] -> StepPlan -> Step -> Builder.Builder
encodeStep formatVersion allSteps plan step =
    taggedRecord "step" (fields <> membership <> [descent])
  where
    fields =
        [ taggedWord "ordinal" ordinal
        , taggedBuilder "identity" (encodeStepIdentity step)
        , taggedBuilder "implementation" (encodeImplementationId (stepImplementationId step))
        , taggedText "operation" (Text.pack (operationKeyText (stepOperationKey step)))
        , taggedList
            "projected-operations"
            (encodeText . Text.pack . operationKeyText)
            (stepProjectedOperations step)
        , taggedList
            "provider-resources"
            encodeProviderResourceDeclaration
            (stepProviderResourceDeclarations step)
        , taggedList "provider-probes" encodeProviderProbeDescription (stepProviderProbeDescriptions step)
        , taggedList "share-probes" encodeShareProbeDescription (stepShareProbeDescriptions step)
        , taggedList "alias-probes" encodeAliasProbeDescription (stepAliasProbeDescriptions step)
        , taggedList "cluster-object-probes" encodeClusterObjectProbeDescription (stepClusterObjectProbeDescriptions step)
        , taggedList "empty-child-frames" encodeEmptyChildFrame (stepEmptyChildFrames step)
        , taggedList "recovery-observers" encodeRecoveryObserver (maybe [] pure (stepRecoveryObserver step))
        , taggedList
            "chart-workloads"
            encodeChartWorkloadDeclaration
            (stepChartWorkloadResourceDeclarations step)
        , taggedList
            "service-activations"
            encodeServiceActivationDeclaration
            (stepServiceActivationDeclarations step)
        , taggedText "label" (Text.pack (stepLabel step))
        , taggedRecord
            "frame"
            [ taggedText "id" (Text.pack (frameId (stepFrame step)))
            , taggedText "label" (Text.pack (frameLabel (stepFrame step)))
            ]
        , taggedList
            "dependencies"
            (encodeDependency allSteps)
            (stepDependencies plan step)
        , taggedBuilder "reverse-policy" (encodeReversePolicy (stepReversePolicy step))
        , taggedBuilder "reverse-adapter" (encodeReverseAdapterId adapter)
        ]
    membership =
        [taggedBool "omits-own-resource-record" (omitsOwnResourceRecord step) | formatVersion >= explicitResourceMembershipFormatVersion]
    adapter
        | formatVersion == nativeProviderReverseFormatVersion && stepUsesNativeProviderReverse step = NativeProviderReverseAdapter (stepImplementationId step)
        | otherwise = reverseAdapterId step
    descent = taggedList "descents" (\(child, route) -> encodeDescent (Text.pack child) route) (stepPlanDescentTargets plan step)
    ordinal =
        fromIntegral
            ( length
                (takeWhile ((/= stepIdentity step) . stepIdentity) allSteps)
                + 1
            )

encodeProviderResourceDeclaration :: ProviderResourceDeclaration -> Builder.Builder
encodeProviderResourceDeclaration declaration =
    encodeText
        ( if providerResourceDeclarationTargetsChild declaration
            then "immediate-child"
            else "current-frame"
        )

encodeShareProbeDescription :: ShareProbeDescription -> Builder.Builder
encodeShareProbeDescription (ShareProbeDescription host guest) =
    taggedRecord
        "share-probe"
        [ taggedBuilder "host" (encodeCanonicalRoot host)
        , taggedBuilder "guest" (encodeCanonicalRoot guest)
        ]

encodeAliasProbeDescription :: AliasProbeDescription -> Builder.Builder
encodeAliasProbeDescription (AliasProbeDescription alias linkTarget) =
    taggedRecord
        "alias-probe"
        [ taggedBuilder "alias" (encodeCanonicalRoot alias)
        , taggedBuilder "target" (encodeCanonicalRoot linkTarget)
        ]

encodeRecoveryObserver :: RecoveryObserver -> Builder.Builder
encodeRecoveryObserver observer =
    taggedRecord
        "recovery-observer"
        [ taggedText "identity" (recoveryObserverIdentity observer)
        , taggedWord "revision" (recoveryObserverRevision observer)
        ]

encodeEmptyChildFrame :: StepFrame -> Builder.Builder
encodeEmptyChildFrame frame =
    taggedRecord
        "empty-child-frame"
        [ taggedText "id" (Text.pack (frameId frame))
        , taggedText "label" (Text.pack (frameLabel frame))
        ]

encodeClusterObjectProbeDescription :: ClusterObjectProbeDescription -> Builder.Builder
encodeClusterObjectProbeDescription (ClusterObjectProbeDescription state cluster namespace kind name) =
    taggedRecord
        "cluster-object-probe"
        [ taggedBuilder "state" (encodeCanonicalRoot state)
        , taggedText "cluster" cluster
        , taggedText "namespace" namespace
        , taggedText "kind" kind
        , taggedText "name" name
        ]

encodeProviderProbeDescription :: ProviderProbeDescription -> Builder.Builder
encodeProviderProbeDescription description = case description of
    DirectProviderProbe root image ->
        taggedRecord "direct-provider-probe" [path "root" root, taggedText "image" image]
    IncusProviderProbe name image guardPrefix state cpu memory storage ->
        taggedRecord
            "incus-provider-probe"
            [ taggedText "name" name
            , taggedText "image" image
            , taggedText "guard" guardPrefix
            , path "state" state
            , taggedWord "cpu" cpu
            , taggedText "memory" memory
            , taggedText "storage" storage
            ]
    LimaProviderProbe name cpu memory storage host guest -> guestProbe "lima-provider-probe" name cpu memory storage host guest
    Wsl2ProviderProbe name cpu memory storage host guest -> guestProbe "wsl2-provider-probe" name cpu memory storage host guest
  where
    path tag = taggedBuilder tag . encodeCanonicalRoot
    guestProbe tag name cpu memory storage host guest =
        taggedRecord
            tag
            [ taggedText "name" name
            , taggedWord "cpu" cpu
            , taggedText "memory" memory
            , taggedText "storage" storage
            , path "host" host
            , path "guest" guest
            ]

encodeChartWorkloadDeclaration :: ChartWorkloadDeclaration -> Builder.Builder
encodeChartWorkloadDeclaration declaration =
    taggedRecord
        "chart-workload"
        [ taggedText "artifact-digest" (chartArtifactDigestText (chartDeclarationArtifact declaration))
        , taggedText "release" (chartReleaseText (chartDeclarationRelease declaration))
        , taggedText "namespace" (chartNamespaceText (chartDeclarationNamespace declaration))
        , taggedText "values-digest" (chartValuesDigestText (chartDeclarationValuesDigest declaration))
        , taggedText "image-identity" (imageIdentityText (chartDeclarationImage declaration))
        , taggedText "workload-key" (workloadKeyText (chartDeclarationWorkloadKey declaration))
        , taggedText "workload-digest" (workloadDigestText (chartDeclarationWorkloadDigest declaration))
        , taggedText "activation-frame" (activationFrameText (chartDeclarationActivationFrame declaration))
        , taggedText "service-role" (serviceRoleText (chartDeclarationServiceRole declaration))
        , taggedList "effects" encodeText (chartDeclarationEffects declaration)
        ]

encodeServiceActivationDeclaration :: (ActivationFrame, ServiceRole, [Text]) -> Builder.Builder
encodeServiceActivationDeclaration (activationFrame, serviceRole, effects) =
    taggedRecord
        "service-activation"
        [ taggedText "activation-frame" (activationFrameText activationFrame)
        , taggedText "service-role" (serviceRoleText serviceRole)
        , taggedList "effects" encodeText effects
        ]

encodeDependency :: [Step] -> StepIdentity -> Builder.Builder
encodeDependency allSteps identity =
    case find ((== identity) . stepIdentity) allSteps of
        Just dependency -> encodeStepIdentity dependency
        Nothing -> taggedText "invalid-missing-dependency" ""

encodeStepIdentity :: Step -> Builder.Builder
encodeStepIdentity step =
    case stepIdentity step of
        CoreStepIdentity identity ->
            taggedBuilder "core-step" (encodeCoreStepId identity)
        ProjectStepIdentity _ ->
            taggedText "project-step" (Text.pack (operationKeyText (stepOperationKey step)))

encodeImplementationId :: StepImplementationId -> Builder.Builder
encodeImplementationId implementation =
    case implementation of
        CoreStepImplementation identity revision ->
            taggedRecord
                "core-implementation"
                [ taggedBuilder "identity" (encodeCoreStepId identity)
                , taggedWord "revision" (stepImplementationRevisionNumber revision)
                ]
        ProjectStepImplementation operation revision ->
            taggedRecord
                "project-implementation"
                [ taggedText "operation" operation
                , taggedWord "revision" (stepImplementationRevisionNumber revision)
                ]

encodeReverseAdapterId :: ReverseAdapterId -> Builder.Builder
encodeReverseAdapterId adapter =
    case adapter of
        PreserveReverseAdapter revision ->
            encodeVersionedReverseAdapter "preserve" Nothing revision
        CoreManagedReverseAdapter implementation revision ->
            encodeVersionedReverseAdapter "core-managed" (Just implementation) revision
        ProjectManagedReverseAdapter implementation revision ->
            encodeVersionedReverseAdapter "project-managed" (Just implementation) revision
        DeclaredReverseAdapter implementation revision ->
            encodeVersionedReverseAdapter "step-declared" (Just implementation) revision
        NativeProviderReverseAdapter implementation ->
            encodeVersionedReverseAdapter "native-provider" (Just implementation) initialStepReverseAdapterRevision

encodeVersionedReverseAdapter ::
    Text ->
    Maybe StepImplementationId ->
    StepReverseAdapterRevision ->
    Builder.Builder
encodeVersionedReverseAdapter kind implementation revision =
    taggedRecord
        kind
        [ taggedMaybe "implementation" encodeImplementationId implementation
        , taggedWord "revision" (stepReverseAdapterRevisionNumber revision)
        ]

encodeCoreStepId :: CoreStepId -> Builder.Builder
encodeCoreStepId identity =
    case identity of
        DeployVMId -> taggedText "deploy-vm" ""
        EnsureToolId tool -> taggedText "ensure-tool" (Text.pack tool)
        CopySourceId -> taggedText "copy-source" ""
        BuildPbId -> taggedText "build-pb" ""
        BuildImageId -> taggedText "build-image" ""
        ContextInitId -> taggedText "context-init" ""
        DeployKindId -> taggedText "deploy-kind" ""
        DeployChartId -> taggedText "deploy-chart" ""
        ExposePortId -> taggedText "expose-port" ""
        PostHandoffId name -> taggedText "post-handoff" (Text.pack name)

encodeReversePolicy :: ReversePolicy -> Builder.Builder
encodeReversePolicy policy =
    case policy of
        PreserveOnReverse -> taggedText "preserve" ""
        CoreManagedReverse -> taggedText "core-managed" ""
        ProjectManagedReverse -> taggedText "project-managed" ""

-- | The frame a step's descent enters: the chain frame after the step's own.
encodeDescent :: Text -> LiftContext -> Builder.Builder
encodeDescent destination context =
    taggedRecord
        "descent"
        [ taggedText "destination" destination
        , taggedBuilder "lift" (encodeLiftContext context)
        ]

encodeLiftContext :: LiftContext -> Builder.Builder
encodeLiftContext context = taggedList "lift-layers" encodeLiftLayer (liftLayers context)

encodeLiftLayer :: LiftLayer -> Builder.Builder
encodeLiftLayer layer =
    case layer of
        ViaVM vm ->
            taggedRecord
                "incus"
                [ taggedText "name" (Text.pack (vmName vm))
                , taggedText "image" (Text.pack (vmImage vm))
                ]
        ViaLimaVM vm ->
            taggedRecord "lima" [taggedText "name" (Text.pack (limaName vm))]
        ViaWsl2VM vm ->
            taggedRecord "wsl2" [taggedText "distro" (Text.pack (wsl2Distro vm))]
        ViaContainer container -> encodeContainer container

encodeContainer :: ContainerLift -> Builder.Builder
encodeContainer container =
    taggedRecord
        "container"
        [ taggedText "image" (Text.pack (clImage container))
        , taggedList "mounts" encodeMount (clMounts container)
        , taggedList "extra-args" (encodeText . Text.pack) (clExtraArgs container)
        , taggedBool "remove-after" (clRemoveAfter container)
        , taggedMaybe "config-delivery" encodeConfigDelivery (clConfigDelivery container)
        ]

encodeMount :: Mount -> Builder.Builder
encodeMount mount =
    taggedRecord
        "mount"
        [ taggedText "source" (source mount)
        , taggedText "target" (target mount)
        , taggedBool "read-only" (readOnly mount)
        ]

encodeConfigDelivery :: ConfigDelivery -> Builder.Builder
encodeConfigDelivery delivery =
    taggedRecord
        "config-delivery"
        [ taggedText "write-path" (Text.pack (cdWritePath delivery))
        , taggedText
            "payload-digest"
            (sha256Hex (TextEncoding.encodeUtf8 (cdPayload delivery)))
        ]

taggedBuilder :: Text -> Builder.Builder -> Builder.Builder
taggedBuilder tag value = encodeText tag <> value

taggedText :: Text -> Text -> Builder.Builder
taggedText tag value = taggedBuilder tag (encodeText value)

taggedWord :: Text -> Word64 -> Builder.Builder
taggedWord tag value = encodeText tag <> Builder.word64BE value

taggedBool :: Text -> Bool -> Builder.Builder
taggedBool tag value =
    encodeText tag <> Builder.word8 (if value then 1 else 0)

taggedRecord :: Text -> [Builder.Builder] -> Builder.Builder
taggedRecord tag fields =
    encodeText tag
        <> Builder.word64BE (fromIntegral (length fields))
        <> mconcat fields

taggedList :: Text -> (value -> Builder.Builder) -> [value] -> Builder.Builder
taggedList tag encodeValue values =
    encodeText tag
        <> Builder.word64BE (fromIntegral (length values))
        <> foldMap encodeValue values

taggedMaybe :: Text -> (value -> Builder.Builder) -> Maybe value -> Builder.Builder
taggedMaybe tag encodeValue value =
    encodeText tag
        <> case value of
            Nothing -> Builder.word8 0
            Just present -> Builder.word8 1 <> encodeValue present

encodeText :: Text -> Builder.Builder
encodeText value =
    let bytes = TextEncoding.encodeUtf8 value
     in Builder.word64BE (fromIntegral (ByteStringChar8.length bytes))
            <> Builder.byteString bytes

encodeCanonicalRoot :: FilePath -> Builder.Builder
encodeCanonicalRoot root =
    Builder.word64BE (fromIntegral (length root) * 4)
        <> foldMap (Builder.word32BE . fromIntegral . ord) root
