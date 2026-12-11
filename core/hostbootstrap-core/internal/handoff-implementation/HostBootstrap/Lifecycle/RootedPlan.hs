{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE NoMonoLocalBinds #-}

{- | The root-owned recursive plan catalog.

One root process recursively projects and admits every declared descendant
configuration and plan before any remote frame performs a lifecycle effect.
The catalog is the exact result of that recursion: it retains the root's own
finalized specification, invocation authority, plan, current frame, and
root-resident lifecycle context, plus one entry per admitted descent edge.

The value is inert.  It grants no journal, cursor, session, grant, signing,
process, or protected-store operation, and its entries are reachable only
through the rank-2 folds below — no entry, row, or nested lifecycle context
escapes as an independently constructible value.

The same owner renders the catalog's one bounded canonical manifest and
strictly compares an observed durable manifest with it.  Both are pure: this
module names no store, session, record, or compare-and-swap operation, so the
root entry that persists the manifest holds the only durable authority.
-}
module HostBootstrap.Lifecycle.RootedPlan (
    RootedPlanCatalog,
    ParentFrameId (..),
    ChildFrameId (..),
    RawLiftRoute (..),
    StrippedLiftRoute (..),
    ConfigDigest (..),
    PayloadDigest (..),
    withRootedPlanCatalogKernel,
    withRootedPlanCatalogForAcquisitionKernel,
    withRootedPlanCatalogRootKernel,
    withRootedPlanCatalogEntriesKernel,
    withRootedPlanCatalogEntriesContinuationKernel,
    withRootedPlanCatalogEdgeKernel,
    rootedPlanCatalogLineageKernel,
    rootedPlanCatalogChildRoutesKernel,
    admittedActivationPlacementsKernel,
    rootedPlanCatalogRecordIdentityKernel,
    rootedPlanCatalogManifestKernel,
    rootedPlanCatalogRecoverySnapshotsKernel,
    RecordedRootedChildSnapshot,
    recordedRootedChildSnapshotKeyKernel,
    recordedRootedChildSnapshotsKernel,
    verifyRecordedRootedChildSnapshotKernel,
    rootedPlanCatalogManifestMatchesKernel,
    recordedRootedPlanCatalogFramesKernel,
    rebaseRecordedRootedPlanCatalogKernel,
)
where

import Data.ByteString (ByteString)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Authority.Kernel (
    RootInvocationAuthority,
    brokerEpochWord,
    rootAuthorityEpoch,
    rootAuthorityProjectName,
    rootAuthorityStoreIdentity,
 )
import HostBootstrap.Config.Class (ProjectCfg)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Lifecycle.Context.Internal (
    ValidatedLifecycleContext,
    withValidatedRootLifecycleContext,
 )
import HostBootstrap.Lifecycle.Plan (
    PlanDigestBinding,
    ProjectPlan,
    forwardKernel,
    plannedStepFrameIdKernel,
    plannedStepOperationKeyKernel,
    plannedStepProjectedOperationKeysKernel,
    plannedStepStepKernel,
    projectPlanProfileEpochKernel,
    projectPlanProfileNameKernel,
    projectPlanProfileProjectNameKernel,
    projectPlanProfileStoreIdentityKernel,
    projectPlanStepPlanKernel,
    renderSnapshotKernel,
    serviceActivationPlacementsKernel,
    stablePlanSnapshotDigestKernel,
    topologyDescentEdgesKernel,
    topologyFrameOrderKernel,
    topologyKernel,
    withChartWorkloadResourceDetailsKernel,
    withProjectChartWorkloadResourceKernel,
 )
import HostBootstrap.Lifecycle.RootedPlan.Internal (
    ChildFrameId (..),
    ConfigDigest (..),
    ParentFrameId (..),
    PayloadDigest (..),
    RawLiftRoute (..),
    RecordedRootedChildSnapshot,
    RootedPlanCatalog (..),
    StrippedLiftRoute (..),
    rebaseRecordedRootedPlanCatalogKernel,
    recordedRootedChildSnapshotKeyKernel,
    recordedRootedChildSnapshotsKernel,
    recordedRootedPlanCatalogFramesKernel,
    rootedPlanCatalogManifestKernel,
    rootedPlanCatalogManifestMatchesKernel,
    rootedPlanCatalogRecoverySnapshotsKernel,
    verifyRecordedRootedChildSnapshotKernel,
    withRootedPlanCatalogEntriesKernel,
    withRootedPlanCatalogRootKernel,
 )
import HostBootstrap.Lifecycle.Session (AcquisitionJournal, acquisitionJournalMigratedRevision)
import HostBootstrap.Lift.Context (LiftContext, liftContextFromLayers, liftLayers)
import HostBootstrap.ProjectPlan.Construct.Internal (FinalizedProjectSpec)
import HostBootstrap.ProjectPlan.Frame (
    CurrentFrame,
    currentFrameId,
    projectFrameId,
    validatedContextValue,
 )
import HostBootstrap.ProjectPlan.Projection.Internal (withImmediateTargetAtKernel)
import HostBootstrap.Step (OperationKey, stepPlanDescentTargets)

{- | Construct the catalog for one root frame.

The supplied current frame must be the lifecycle context's own root-resident
frame and its admitted context's endpoint, and the invocation authority must
name the same installed project, durable store identity, and broker epoch the root plan
retains.  Only then does the shared immediate-target kernel project each
declared descent in turn, each level's admitted target becoming the next
level's parent, until a frame declares no further descent.  The recursion is
bounded by the root topology's own frame count, and no effect runs before the
continuation receives the completed catalog.
-}
withRootedPlanCatalogKernel ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest rootPlanId rootConfigId cfg ->
    CurrentFrame scope rootPlanId rootFrame ->
    ValidatedLifecycleContext scope specDigest rootPlanId rootConfigId rootFrame ->
    ( forall catalogId.
      RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRootedPlanCatalogKernel = withRootedPlanCatalogAtKernel Nothing

{- | Keep the old broker's ordinary catalog address intact after activating a
new canonical plan under its allocation. Only the admitted acquisition
journal selects the migrated catalog address.
-}
withRootedPlanCatalogForAcquisitionKernel ::
    (ProjectCfg cfg) =>
    AcquisitionJournal scope rootPlanId brokerGeneration ->
    FinalizedProjectSpec scope specDigest cfg ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest rootPlanId rootConfigId cfg ->
    CurrentFrame scope rootPlanId rootFrame ->
    ValidatedLifecycleContext scope specDigest rootPlanId rootConfigId rootFrame ->
    ( forall catalogId.
      RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRootedPlanCatalogForAcquisitionKernel journal =
    withRootedPlanCatalogAtKernel (acquisitionJournalMigratedRevision journal)

withRootedPlanCatalogAtKernel ::
    (ProjectCfg cfg) =>
    Maybe Text ->
    FinalizedProjectSpec scope specDigest cfg ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest rootPlanId rootConfigId cfg ->
    CurrentFrame scope rootPlanId rootFrame ->
    ValidatedLifecycleContext scope specDigest rootPlanId rootConfigId rootFrame ->
    ( forall catalogId.
      RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRootedPlanCatalogAtKernel migrated finalized authority rootPlan rootCurrent lifecycle use =
    case withValidatedRootLifecycleContext lifecycle borrow of
        Left failure -> pure (Left (failureText "lifecycle context" failure))
        Right action -> action
  where
    borrow _ _ retainedCurrent projectFrame validated =
        admitRoot retainedCurrent (projectFrameId projectFrame) (validatedContextValue validated)

    admitRoot retainedCurrent projectId rootContext
        | rootId /= currentFrameId retainedCurrent || rootId /= projectId =
            pure (refusal "root frame evidence differs")
        | rootId /= Context.currentFrame rootContext =
            pure (refusal "root frame evidence differs from its admitted context")
        | rootAuthorityProjectName authority /= projectPlanProfileProjectNameKernel rootPlan =
            pure (refusal "root invocation authority names another installed project")
        | rootAuthorityStoreIdentity authority /= projectPlanProfileStoreIdentityKernel rootPlan =
            pure (refusal "root invocation authority names another durable store identity")
        | brokerEpochWord (rootAuthorityEpoch authority) /= projectPlanProfileEpochKernel rootPlan =
            pure (refusal "root invocation authority names another broker epoch")
        | Just revision <- migrated
        , revision /= stablePlanSnapshotDigestKernel (renderSnapshotKernel rootPlan) =
            pure (refusal "the migrated catalog lineage differs from the admitted root plan")
        | otherwise =
            descendRootedPlanCatalogKernel
                finalized
                (length (NonEmpty.toList (topologyFrameOrderKernel (topologyKernel rootPlan))))
                (RootedPlanCatalogRoot finalized authority rootPlan rootCurrent lifecycle migrated)
                rootPlan
                rootCurrent
                rootContext
                use
      where
        rootId = currentFrameId rootCurrent

-- | Extend the catalog one admitted child and its descendants at a time.
descendRootedPlanCatalogKernel ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    Int ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ProjectPlan scope specDigest planId configId cfg ->
    CurrentFrame scope planId frame ->
    Context.BinaryContext ->
    (RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> IO (Either Text ())) ->
    IO (Either Text ())
descendRootedPlanCatalogKernel finalized budget catalog plan current context use =
    collect catalog children
  where
    frameName = currentFrameId current
    children =
        [ ChildFrameId child
        | (parent, child, _) <- topologyDescentEdgesKernel (topologyKernel plan)
        , parent == frameName
        ]

    collect accumulated [] = use accumulated
    collect accumulated (child : remaining)
        | budget <= 0 = pure (refusal "the recursive catalog exceeds the root topology depth")
        | otherwise =
            withImmediateTargetAtKernel (Just child) finalized plan current context $
                \targetPlan binding targetCurrent childContext parentFrame childFrame raw route payload configDigest payloadDigest _input ->
                    descendRootedPlanCatalogKernel
                        finalized
                        (budget - 1)
                        ( RootedPlanCatalogDescent
                            accumulated
                            targetPlan
                            binding
                            targetCurrent
                            (ParentFrameId parentFrame)
                            (ChildFrameId childFrame)
                            (RawLiftRoute raw)
                            (StrippedLiftRoute route)
                            payload
                            (ConfigDigest configDigest)
                            (PayloadDigest payloadDigest)
                            (projectedNodeKeys plan parentFrame childFrame)
                        )
                        targetPlan
                        targetCurrent
                        childContext
                        (\advanced -> collect advanced remaining)

{- | The exact plan-owned operation keys one frame's steps project onto their
declared descent.
-}
projectedNodeKeys ::
    ProjectPlan scope specDigest planId configId cfg -> Text -> Text -> [OperationKey]
projectedNodeKeys plan frameName childFrame =
    concat
        [ plannedStepProjectedOperationKeysKernel step
        | step <- NonEmpty.toList (forwardKernel plan)
        , plannedStepFrameIdKernel step == frameName
        , oneChild || childFrame `elem` map (Text.pack . fst) (stepPlanDescentTargets graph (plannedStepStepKernel step))
        ]
  where
    graph = projectPlanStepPlanKernel plan
    oneChild = case [child | (parent, child, _) <- topologyDescentEdgesKernel (topologyKernel plan), parent == frameName] of
        [_] -> True
        _ -> False

{- | Visit admitted entries root-first without allowing an existential plan to
escape through an intermediate list.

Each entry receives the accumulated caller state and the sole continuation to
the next entry. This is the effectful counterpart of the pure list fold and is
used when opening rank-2 frame sessions around one final root action.
-}
withRootedPlanCatalogEntriesContinuationKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    state ->
    ( forall specDigest childPlanDigest childPlanId childConfigId childFrame cfg.
      (ProjectCfg cfg) =>
      ProjectPlan scope specDigest childPlanId childConfigId cfg ->
      PlanDigestBinding scope specDigest childPlanDigest childPlanId ->
      CurrentFrame scope childPlanId childFrame ->
      ParentFrameId ->
      ChildFrameId ->
      RawLiftRoute ->
      StrippedLiftRoute ->
      ByteString ->
      ConfigDigest ->
      PayloadDigest ->
      [OperationKey] ->
      state ->
      (state -> IO (Either Text ())) ->
      IO (Either Text ())
    ) ->
    (state -> IO (Either Text ())) ->
    IO (Either Text ())
withRootedPlanCatalogEntriesContinuationKernel catalog initial visit done =
    walk catalog initial done
  where
    walk (RootedPlanCatalogRoot _ _ _ _ _ _) state continue = continue state
    walk (RootedPlanCatalogDescent ancestors plan binding current parent child raw route payload configDigest payloadDigest keys) state continue =
        walk ancestors state $ \next ->
            visit plan binding current parent child raw route payload configDigest payloadDigest keys next continue

{- | Select the one admitted descent edge a storeless forward package may be
produced for, together with the parent level's own retained evidence.

Selection is by exact parent and child frame.  A child frame no entry names is
missing; a child frame more than one entry names is a duplicate; a child frame
whose single admitted entry was reached from another parent is a sibling of the
requested edge rather than the edge itself.  The selected entry is then
rechecked against the parent level's own retained plan and current frame: the
retained parent frame must be that level's own current frame, the parent plan
must declare exactly the retained raw route as the single descent out of that
frame, and the frame's plan-owned projected node keys must be the ones the
entry retains.  Coordinates or keys that came from an independent projection
rather than from this catalog's own recursion therefore refuse here, before any
continuation runs.

The fold exposes no entry, row, or nested lifecycle context as an
independently constructible value.  The parent level contributes only its own
frame identity: the parent plan is what the rechecks are made against, never
what the continuation receives.
-}

{- | Each admitted descent's child frame with its route from the root frame,
root-first.

A descent's own route is one stripped edge from its parent. The route from the
root composes the stripped edges of its whole ancestry, so a frame below the
root's immediate child is reached through every frame above it, never along its
single edge from the root. A catalog whose edges do not chain from the root
frame, or whose composed layers are not a lift context, refuses.
-}
rootedPlanCatalogChildRoutesKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> Either Text [(ChildFrameId, LiftContext)]
rootedPlanCatalogChildRoutesKernel catalog =
    withRootedPlanCatalogRootKernel catalog (\_ _ _ rootCurrent _ -> chain [(currentFrameId rootCurrent, [])] edges)
  where
    edges =
        withRootedPlanCatalogEntriesKernel catalog $ \_ _ _ (ParentFrameId parent) child@(ChildFrameId childName) _ (StrippedLiftRoute route) _ _ _ _ ->
            (parent, (child, childName), liftLayers route)
    chain _ [] = Right []
    chain known ((parent, (child, childName), layers) : rest) = case lookup parent known of
        Nothing -> refusal "the catalog's descent edges do not chain from the root frame"
        Just _ | childName `elem` map fst known -> refusal "the catalog has more than one route to a child frame"
        Just prefix -> do
            let composed = prefix ++ layers
            route <- either (const (refusal "the composed root route is not a lift context")) Right (liftContextFromLayers composed)
            ((child, route) :) <$> chain ((childName, composed) : known) rest

{- | Every closed `(activation frame, plan digest, service, permitted effects)`
placement the catalog admits: the root plan's and each admitted child plan's
chart-declared and step-declared placements, root first. Frames are not
deduplicated here: a frame placed more than once stays visible so that the
signing selection refuses it instead of choosing one.
-}
admittedActivationPlacementsKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    [(Text, Text, Text, [Text])]
admittedActivationPlacementsKernel catalog =
    withRootedPlanCatalogRootKernel catalog (\_ _ plan _ _ -> activationPlacementsOfPlan plan)
        <> concat (withRootedPlanCatalogEntriesKernel catalog (\plan _ _ _ _ _ _ _ _ _ _ -> activationPlacementsOfPlan plan))

activationPlacementsOfPlan :: ProjectPlan scope specDigest planId configId cfg -> [(Text, Text, Text, [Text])]
activationPlacementsOfPlan plan =
    [ placement
    | planned <- NonEmpty.toList (forwardKernel plan)
    , Right placement <-
        [ withProjectChartWorkloadResourceKernel plan (plannedStepOperationKeyKernel planned) $ \chart ->
            withChartWorkloadResourceDetailsKernel chart $ \_ _ _ _ _ _ _ activationFrame role effects planDigest _ ->
                (activationFrame, planDigest, role, filter (not . Text.isPrefixOf "deployment:") effects)
        ]
    ]
        <> serviceActivationPlacementsKernel plan

{- | Every frame from the root through the named frame, root first, each paired with
the digest of the plan that frame executes. The pairs come from the catalog's own
admitted plans along its parent chain, so a child edge's signed lineage is exactly
the evidence a parent-produced package names: its producer's frame and that
frame's own plan digest.
-}
rootedPlanCatalogLineageKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    Text ->
    Either Text [(Text, Text)]
rootedPlanCatalogLineageKernel catalog wanted = case catalog of
    RootedPlanCatalogRoot _ _ plan current _ _
        | currentFrameId current == wanted -> Right [(wanted, digestOf plan)]
        | otherwise -> refusal "no admitted frame has the requested lineage"
    RootedPlanCatalogDescent ancestors plan _ current (ParentFrameId parent) _ _ _ _ _ _ _
        | currentFrameId current == wanted ->
            (++ [(wanted, digestOf plan)]) <$> rootedPlanCatalogLineageKernel ancestors parent
        | otherwise -> rootedPlanCatalogLineageKernel ancestors wanted
  where
    digestOf plan = stablePlanSnapshotDigestKernel (renderSnapshotKernel plan)

withRootedPlanCatalogEdgeKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ParentFrameId ->
    ChildFrameId ->
    ( forall parentPlanId parentFrame specDigest childPlanDigest childPlanId childConfigId childFrame cfg.
      (ProjectCfg cfg) =>
      CurrentFrame scope parentPlanId parentFrame ->
      ProjectPlan scope specDigest childPlanId childConfigId cfg ->
      PlanDigestBinding scope specDigest childPlanDigest childPlanId ->
      CurrentFrame scope childPlanId childFrame ->
      RawLiftRoute ->
      StrippedLiftRoute ->
      ByteString ->
      ConfigDigest ->
      PayloadDigest ->
      [OperationKey] ->
      result
    ) ->
    Either Text result
withRootedPlanCatalogEdgeKernel catalog requestedParent requestedChild use =
    case collect catalog [] of
        [] -> refusal "no admitted descent edge names the requested child frame"
        [selected] -> selected
        _ -> refusal "more than one admitted descent edge names the requested child frame"
  where
    collect (RootedPlanCatalogRoot _ _ _ _ _ _) collected = collected
    collect (RootedPlanCatalogDescent ancestors plan binding current parent child raw route payload configDigest payloadDigest keys) collected
        | child /= requestedChild = collect ancestors collected
        | otherwise =
            collect
                ancestors
                (admit ancestors plan binding current parent child raw route payload configDigest payloadDigest keys : collected)

    admit ancestors plan binding current parent@(ParentFrameId parentName) (ChildFrameId childName) raw@(RawLiftRoute rawContext) route payload configDigest payloadDigest keys
        | parent /= requestedParent = refusal "the admitted edge names another parent frame"
        | otherwise = withRootedPlanCatalogFrameKernel ancestors parentName joinParent
      where
        joinParent parentPlan parentCurrent
            | currentFrameId parentCurrent /= parentName =
                refusal "the admitted parent frame is not its own retained current frame"
            | (parentName, childName, rawContext) `notElem` topologyDescentEdgesKernel (topologyKernel parentPlan) =
                refusal "the parent plan declares no such descent out of the admitted parent frame"
            | projectedNodeKeys parentPlan parentName childName /= keys =
                refusal "the admitted projected node keys are not the parent plan's own"
            | otherwise =
                Right
                    (use parentCurrent plan binding current raw route payload configDigest payloadDigest keys)

{- | Borrow the plan and current frame one catalog level itself stands on.

The root level stands on the root plan and root frame; every descent level
stands on its own admitted target, which is exactly the parent evidence of the
next level down.
-}
withRootedPlanCatalogFrameKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    Text ->
    ( forall specDigest planId configId frame cfg.
      (ProjectCfg cfg) =>
      ProjectPlan scope specDigest planId configId cfg ->
      CurrentFrame scope planId frame ->
      Either Text result
    ) ->
    Either Text result
withRootedPlanCatalogFrameKernel catalog wanted use =
    case catalog of
        RootedPlanCatalogRoot _ _ plan current _ _
            | currentFrameId current == wanted -> use plan current
            | otherwise -> refusal "the admitted parent frame is not its own retained current frame"
        RootedPlanCatalogDescent ancestors plan _ current _ _ _ _ _ _ _ _
            | currentFrameId current == wanted -> use plan current
            | otherwise -> withRootedPlanCatalogFrameKernel ancestors wanted use

{- | The durable record identity one catalog is keyed by.

The identity is a path of the root plan's own installed project, stable
profile, and broker epoch, so a second invocation lineage never addresses the
record a live one owns.  A stable profile is itself a namespaced identity —
a Harness profile names its run — so the path is returned unencoded and the
root entry that owns the store encodes it into a record name.
-}
rootedPlanCatalogRecordIdentityKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> Text
rootedPlanCatalogRecordIdentityKernel catalog = case catalog of
    RootedPlanCatalogDescent ancestors _ _ _ _ _ _ _ _ _ _ _ ->
        rootedPlanCatalogRecordIdentityKernel ancestors
    RootedPlanCatalogRoot _ _ plan _ _ migrated ->
        let coordinates =
                projectPlanProfileProjectNameKernel plan
                    <> "/"
                    <> projectPlanProfileNameKernel plan
                    <> "/"
                    <> Text.pack (show (projectPlanProfileEpochKernel plan))
         in case migrated of
                Nothing -> "catalog/" <> coordinates
                Just digest -> "catalog-migration/" <> coordinates <> "/" <> digest

refusal :: Text -> Either Text value
refusal detail = Left ("rooted plan catalog: " <> detail)

failureText :: (Show failure) => Text -> failure -> Text
failureText label failure =
    "rooted plan catalog: " <> label <> " refused: " <> Text.pack (show failure)
