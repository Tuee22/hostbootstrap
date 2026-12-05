{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE MultiWayIf #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE StandaloneDeriving #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE TypeOperators #-}
{-# LANGUAGE UndecidableInstances #-}

{- | The phase-indexed role lifecycle engine (the composition-and-network-algebra phase).

This module replaced a public callback bag — @RoleSpec@ with @roleAcquire@ /
@roleServe@ / @roleDrain@, driven by a @runRole@ that was one @finally@ — with
the engine @development_plan_standards.md@ § AA describes.  The difference is
not cosmetic: the old skeleton let any caller assemble an arbitrary phase
sequence, handed the acquired environment straight to project code, and had no
notion of who was allowed to run at all.

What a runtime role must now pass through, in order:

1. an inseparable 'HostBootstrap.Activation.VerifiedRuntimeRoleActivation' — the
   broker-signed manifest paired with the identity the process measured for
   itself (§ X);
2. 'verifyRolePlanDraft', which checks the project's own non-empty draft against
   the manifest's signed @rolePlanDigest@ and performs **no durable mutation**;
3. 'withRoleLifecycleAdmission', which atomically reserves the instance's
   **one-use** durable admission, or reports that a predecessor invocation left
   recovery owed;
4. 'withRuntimeRolePlan', which linearly compare-and-swap-consumes that exact
   reservation and yields the opaque 'RolePlan', its 'RolePlanDigestBinding'
   back to the parent plan digest, the 'VerifiedServicePlacement' carrying the
   signed effect ceiling, and the sole initial cursor — @Prereq@.

After that 'runRoleLifecycle' privately drives Prereq → Acquire → Ready → Serve
→ Drain → Exit.  Project code supplies typed per-resource callbacks and gets
exactly one value back: 'RoleExitReport'.  No phase cursor, receipt, managed
handle, or generation lease is reachable from a project callback, and there is
no serve-time bind/spawn hatch — Serve sees only the names of handles Acquire
created and Ready probed.

Failure branches carry their only legal successor.  A prerequisite refusal
before any acquisition is the only route to 'exitWithNoRoleResources', which
demands the 'VerifiedNoRoleResources' proof; anything after the first
acquisition can reach Exit only through Drain, and Drain carries every owned and
every unknown resource.  The lease requirement is derived from the signed
ceiling **before** Acquire, so a caller cannot select the cheaper no-lease
branch for a role whose permitted effects include an exclusive one.

the service-runtime phase consumes 'RolePlan' / 'VerifiedServicePlacement' with the finalized
registry to mint the effect-indexed one-use service command authority; this
module deliberately does not decide which handler runs.
-}
module HostBootstrap.RoleLifecycle (
    -- * The descriptive phase labels
    RolePhase (..),
    rolePhases,

    -- * The phase index
    PrereqPhase,
    RoleCursor,

    -- * The project-owned draft
    RoleResourceRequest,
    mkRoleResourceRequest,
    roleResourceName,
    roleResourceExclusive,
    RolePlanDraft,
    rolePlanDraft,
    rolePlanDraftDigest,
    VerifiedRolePlanDraft,
    verifyRolePlanDraft,

    -- * Effects and the lease requirement they imply
    RoleEffect (..),
    roleEffectName,
    parseRoleEffect,
    roleEffectExclusive,
    roleLivenessName,
    LeaseRequirement (..),

    -- * The declared effect row and its authorization
    EffectName (..),
    effectNameOf,
    DeclaredEffects (..),
    declaredEffectList,
    HasEffect,
    EffectAuthorization,
    authorizedEffects,
    authorizeServiceEffects,
    authorizationLeaseRequirement,

    -- * One-use durable lifecycle admission
    ReservedRoleAdmission,
    reservedRoleAdmissionKey,
    RoleAdmissionOutcome (..),
    withRoleLifecycleAdmission,

    -- * The narrowed role plan
    RolePlan,
    rolePlanFrame,
    rolePlanRevision,
    rolePlanInstance,
    RoleReceiptRecord (..),
    roleReceiptSet,
    roleFenceGeneration,
    settleRoleReceipts,
    rolePlanResourceNames,
    RolePlanDigestBinding,
    rolePlanDigestBindingPlanDigest,
    rolePlanDigestBindingRolePlanDigest,
    VerifiedServicePlacement,
    placementService,
    placementPermittedEffects,
    placementLeaseRequirement,
    withRuntimeRolePlan,
    withRuntimeRolePlanForRequest,
    resumeRuntimeRolePlanOpen,
    resumeRuntimeRolePlanOpenForRequest,

    -- * What a project supplies to the engine
    RoleEngine (..),
    RolePrereqOutcome (..),
    RoleAcquireOutcome (..),
    RoleProbeOutcome (..),
    RoleServeOutcome (..),
    RoleReleaseOutcome (..),
    ReadyRoleHandles,
    readyRoleHandleNames,

    -- * The engine and its only public result
    VerifiedNoRoleResources,
    RoleExitReport (..),
    roleExitReportOk,
    renderRoleExitReport,
    runRoleLifecycle,

    -- * Failures
    RoleLifecycleError (..),
    roleLifecycleErrorMessage,
) where

import Control.Exception (evaluate)
import qualified Control.Exception as Exception
import Control.Exception.Safe (SomeException, displayException, mask)
import Control.Monad (void)
import qualified Data.ByteString as ByteString
import Data.Char (isControl)
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Kind (Constraint)
import Data.List (group, sort)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Activation (
    VerifiedRuntimeRoleActivation,
    activationConfigDigest,
    activationErrorMessage,
    activationFrame,
    activationInstance,
    activationPermittedEffects,
    activationPlanDigest,
    activationRevision,
    activationRolePlanDigest,
    activationService,
    activationSpecDigest,
    foldMeasuredInstance,
    instanceIdentityText,
    validateActivationStoreOrigin,
 )
import HostBootstrap.Config.Fields.Internal (
    FrameworkValidation (frameworkLocalContext, frameworkSpecDigest),
    LocalContextView (localContextKind, localCurrentFrame),
    ValidatedServiceRequest (ValidatedServiceRequest),
 )
import qualified HostBootstrap.Context as Context
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.Handoff (frameWire)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError (ProtectedInvalid, ProtectedVersionMismatch),
    ProtectedSession,
    ProtectedStore,
    ProtectedStoreIdentity,
    RecordKey,
    RecordVersion,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    protectedErrorMessage,
    protectedRecordBytes,
    protectedRecordVersion,
    protectedStoreIdentity,
    readProtectedRecord,
    recordKeyText,
    sessionStoreIdentity,
    withProtectedEntry,
    withRunLiveness,
 )

-- ---------------------------------------------------------------------------
-- Descriptive labels

{- | The historical the composition-and-network-algebra phase phase labels, retained for rendering and
reporting only.  @Load@ survives as a label: activation, config, secret, and
role-plan verification all happen *before* a cursor exists, and the sole initial
cursor is @Prereq@ (there is no @RoleCursor … LoadPhase@).
-}
data RolePhase = Load | Prereq | Acquire | Ready | Serve | Drain | Exit
    deriving (Eq, Ord, Show, Enum, Bounded)

-- | The labels in order. Pure.
rolePhases :: [RolePhase]
rolePhases = [minBound .. maxBound]

-- ---------------------------------------------------------------------------
-- Phase index

data PrereqPhase

{- | The engine's position in the phase machine.

Its constructor is not exported and it has no public eliminator, so project code
cannot fabricate a cursor, retain one past its phase, or serve before Ready.
-}
data RoleCursor scope planId frame instanceId phase = RoleCursor RolePhase (IORef Bool)

type role RoleCursor nominal nominal nominal nominal nominal

instance Show (RoleCursor scope planId frame instanceId phase) where
    show (RoleCursor phase _) = "RoleCursor " <> show phase

-- ---------------------------------------------------------------------------
-- The project-owned draft

{- | One resource the role must hold before it can serve.

The @exclusive@ flag is the project's declaration that acquiring this resource
mutates state another instance could also be mutating.  It does not *decide* the
lease requirement — that comes from the signed effect ceiling, which a project
cannot edit — but a draft declaring an exclusive resource under a ceiling that
permits no exclusive effect is refused, so the two cannot disagree silently.
-}
data RoleResourceRequest = RoleResourceRequest Text Bool
    deriving (Eq, Ord, Show)

mkRoleResourceRequest :: Text -> Bool -> Either RoleLifecycleError RoleResourceRequest
mkRoleResourceRequest name exclusive
    | Text.null name = Left (RoleDraftInvalid "a role resource name must not be empty")
    | Text.any isLineBreakOrControl name =
        Left (RoleDraftInvalid ("a role resource name must be one plain line: " <> name))
    | otherwise = Right (RoleResourceRequest name exclusive)

-- | A control character or a Unicode line or paragraph separator.
isLineBreakOrControl :: Char -> Bool
isLineBreakOrControl character =
    isControl character || character == '\x85' || character == '\x2028' || character == '\x2029'

roleResourceName :: RoleResourceRequest -> Text
roleResourceName (RoleResourceRequest name _) = name

roleResourceExclusive :: RoleResourceRequest -> Bool
roleResourceExclusive (RoleResourceRequest _ exclusive) = exclusive

{- | A project's declared acquisition plan for one role instance.  Deliberately
unindexed: it is untrusted project description until 'verifyRolePlanDraft'
compares it with the manifest the broker signed.
-}
newtype RolePlanDraft = RolePlanDraft [RoleResourceRequest]
    deriving (Eq, Show)

-- | Build a draft. Refuses an empty draft and duplicate resource names.
rolePlanDraft :: [RoleResourceRequest] -> Either RoleLifecycleError RolePlanDraft
rolePlanDraft requests
    | null requests =
        Left (RoleDraftInvalid "a role plan draft must declare at least one resource")
    | not (null duplicates) =
        Left
            ( RoleDraftInvalid
                ("duplicate role resource names: " <> Text.intercalate ", " duplicates)
            )
    | otherwise = Right (RolePlanDraft requests)
  where
    duplicates = [name | (name : _ : _) <- group (sort (map roleResourceName requests))]

{- | The draft's canonical digest.  A project renders this the same way when it
asks the root broker to sign the manifest, so the runtime comparison is exact
rather than structural.  Fields are length-prefixed, so two resource names
cannot be re-read as one longer name.
-}
rolePlanDraftDigest :: RolePlanDraft -> Text
rolePlanDraftDigest (RolePlanDraft requests) =
    sha256Hex
        ( frameWire "hostbootstrap/role-plan-draft/v1"
            <> ByteString.concat
                [ frameWire (TextEncoding.encodeUtf8 (roleResourceName request))
                    <> frameWire (if roleResourceExclusive request then "exclusive" else "shared")
                | request <- requests
                ]
        )

{- | The draft after it has been proved to be the one the broker signed.

The fresh @rolePlanDigest@ index is minted inside 'verifyRolePlanDraft''s
continuation, so a draft verified for one activation cannot be presented with
another.
-}
data VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest
    = VerifiedRolePlanDraft [RoleResourceRequest] Text

type role VerifiedRolePlanDraft nominal nominal nominal nominal nominal nominal

{- | Check a project draft against the activation, with **no durable mutation**.

Refuses an empty signed digest, a draft that does not render to the signed
@rolePlanDigest@, an unparseable entry in the signed effect row, and a draft
declaring an exclusive resource when the ceiling permits no exclusive effect.
-}
verifyRolePlanDraft ::
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    RolePlanDraft ->
    ( forall rolePlanDigest.
      VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
      result
    ) ->
    Either RoleLifecycleError result
verifyRolePlanDraft activation draft@(RolePlanDraft requests) consume = do
    effects <- parsePermittedEffects (activationPermittedEffects activation)
    let signed = activationRolePlanDigest activation
        computed = rolePlanDraftDigest draft
    if
        | Text.null signed ->
            Left (RoleDraftInvalid "the manifest signs an empty role-plan digest")
        | computed /= signed -> Left (RoleDraftDigestMismatch signed computed)
        | any roleResourceExclusive requests
        , leaseRequirementOf effects == NoExclusiveEffects ->
            Left
                ( RoleDraftInvalid
                    "the draft declares an exclusive resource but the signed effect ceiling permits none"
                )
        | otherwise -> Right (consume (VerifiedRolePlanDraft requests computed))

-- ---------------------------------------------------------------------------
-- Effects and the lease requirement

{- | The closed effect family a signed ceiling may name.  An unparseable entry is
refused rather than assumed harmless, because the ceiling is what decides whether
a live generation lease is required.
-}
data RoleEffect
    = NetworkListen
    | NetworkConnect
    | DurableStore
    | ProcessSpawn
    deriving (Eq, Ord, Show, Enum, Bounded)

roleEffectName :: RoleEffect -> Text
roleEffectName effect = case effect of
    NetworkListen -> "network-listen"
    NetworkConnect -> "network-connect"
    DurableStore -> "durable-store"
    ProcessSpawn -> "process"

parseRoleEffect :: Text -> Maybe RoleEffect
parseRoleEffect raw =
    case [effect | effect <- [minBound .. maxBound], roleEffectName effect == raw] of
        (effect : _) -> Just effect
        [] -> Nothing

-- | Whether an effect mutates state another instance could also be mutating.
roleEffectExclusive :: RoleEffect -> Bool
roleEffectExclusive effect = case effect of
    NetworkListen -> False
    NetworkConnect -> False
    DurableStore -> True
    ProcessSpawn -> True

parsePermittedEffects :: [Text] -> Either RoleLifecycleError [RoleEffect]
parsePermittedEffects = traverse parseOne
  where
    parseOne value = case parseRoleEffect value of
        Just effect -> Right effect
        Nothing -> Left (RoleEffectUnsupported value)

{- | A term-level tag for one effect, so a value can report its own index.

The same shape "HostBootstrap.Network" uses for 'HostBootstrap.Network.ScopeName':
a promoted closed family plus a GADT whose constructors are in bijection with it,
so a type-level effect always has exactly one term-level witness and vice versa.
-}
data EffectName (e :: RoleEffect) where
    NetworkListenName :: EffectName 'NetworkListen
    NetworkConnectName :: EffectName 'NetworkConnect
    DurableStoreName :: EffectName 'DurableStore
    ProcessSpawnName :: EffectName 'ProcessSpawn

deriving instance Eq (EffectName e)

deriving instance Show (EffectName e)

effectNameOf :: EffectName e -> RoleEffect
effectNameOf NetworkListenName = NetworkListen
effectNameOf NetworkConnectName = NetworkConnect
effectNameOf DurableStoreName = DurableStore
effectNameOf ProcessSpawnName = ProcessSpawn

{- | The effect row a service definition declares, as a type-level list with a
term-level twin that agrees with it __by construction__.

A project writes its row directly — @WithEffect NetworkListenName (WithEffect
DurableStoreName NoEffects)@ — and 'declaredEffectList' reads back exactly the
effects the type names. There is no reification class and no @Proxy@: the value
/is/ the evidence, the same way 'HostBootstrap.Network.reachableFrom' cannot
disagree with @Reachability@.
-}
data DeclaredEffects (effects :: [RoleEffect]) where
    NoEffects :: DeclaredEffects '[]
    WithEffect :: EffectName e -> DeclaredEffects es -> DeclaredEffects (e ': es)

deriving instance Show (DeclaredEffects effects)

-- | The term-level view of a declared row, in declaration order.
declaredEffectList :: DeclaredEffects effects -> [RoleEffect]
declaredEffectList NoEffects = []
declaredEffectList (WithEffect name rest) = effectNameOf name : declaredEffectList rest

{- | Membership of an effect in a declared row, as a constraint.

There is deliberately no @'[]@ equation: a program constructor demanding an
effect the row does not carry produces an /unsolved constraint/ naming both the
effect and the row, so an undeclared effect is a compile error rather than a
runtime refusal. This is the piece that makes "a handler performs only what its
role declared" unrepresentable rather than checked.
-}
type family HasEffect (e :: RoleEffect) (es :: [RoleEffect]) :: Constraint where
    HasEffect e (e ': _) = ()
    HasEffect e (_ ': es) = HasEffect e es

{- | Authority to run a program demanding exactly @effects@.

Its constructor is private and 'authorizeServiceEffects' is the sole producer, so
the row a program is indexed by can only be one the signed placement ceiling
admits. The index is the __declared__ row rather than the ceiling: the registry
fixes what a handler may do, and the signature is what validates that choice.
-}
data EffectAuthorization scope specDigest planId frame revision instanceId service (effects :: [RoleEffect])
    = EffectAuthorization Text [RoleEffect] LeaseRequirement

type role EffectAuthorization nominal nominal nominal nominal nominal nominal nominal nominal

-- | The effects this authorization admits, in the row's own order.
authorizedEffects ::
    EffectAuthorization scope specDigest planId frame revision instanceId service effects ->
    [RoleEffect]
authorizedEffects (EffectAuthorization _ effects _) = effects

{- | The lease the declared row requires: exclusive only when the row itself names an
exclusive effect, so a role declaring less than its ceiling permits does not hold the
generation lease the ceiling alone would have required.
-}
authorizationLeaseRequirement ::
    EffectAuthorization scope specDigest planId frame revision instanceId service effects ->
    LeaseRequirement
authorizationLeaseRequirement (EffectAuthorization _ _ requirement) = requirement

{- | Admit a declared effect row against the signed placement ceiling.

Every declared effect must appear in @placementPermittedEffects@; one that does
not refuses by name. A row may be narrower than the ceiling — declaring less than
you are permitted is the point — but never wider. The authorization carries the lease
requirement recomputed from the declared row ('authorizationLeaseRequirement'), so a
narrower row does not hold a lease only the ceiling's wider effects would need.
-}
authorizeServiceEffects ::
    VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
    DeclaredEffects effects ->
    Either
        RoleLifecycleError
        (EffectAuthorization scope specDigest planId frame revision instanceId service effects)
authorizeServiceEffects placement declared =
    case [effect | effect <- requested, effect `notElem` permitted] of
        (outside : _) -> Left (RoleEffectNotPermitted (placementService placement) (roleEffectName outside))
        [] ->
            Right
                ( EffectAuthorization
                    (placementService placement)
                    requested
                    (leaseRequirementOf requested)
                )
  where
    requested = declaredEffectList declared
    permitted = placementPermittedEffects placement

{- | What the run must hold.  Derived from the signed ceiling before Acquire;
never selected by a caller.
-}
data LeaseRequirement
    = -- | the ceiling prohibits every exclusive/mutating effect
      NoExclusiveEffects
    | -- | an exclusive generation lease must be held through Drain
      RequiresGenerationLease
    deriving (Eq, Show)

leaseRequirementOf :: [RoleEffect] -> LeaseRequirement
leaseRequirementOf effects
    | any roleEffectExclusive effects = RequiresGenerationLease
    | otherwise = NoExclusiveEffects

-- ---------------------------------------------------------------------------
-- One-use durable lifecycle admission

{- | Proof that this exact instance reserved — and has not yet consumed — its
single lifecycle admission.  It carries the protected record version it was
observed at, so consumption is a compare-and-swap against that exact version.
-}
data ReservedRoleAdmission scope planDigest frame revision instanceId
    = ReservedRoleAdmission Text Expectation

type role ReservedRoleAdmission nominal nominal nominal nominal nominal

instance Show (ReservedRoleAdmission scope planDigest frame revision instanceId) where
    show (ReservedRoleAdmission key _) = "ReservedRoleAdmission " <> Text.unpack key

reservedRoleAdmissionKey :: ReservedRoleAdmission scope planDigest frame revision instanceId -> Text
reservedRoleAdmissionKey (ReservedRoleAdmission key _) = key

{- | The total classification of one admission attempt.

A predecessor record is never overwritten.  A matching Reserved row rehydrates
the same CAS-bound reservation, a matching Consumed row reports
'RoleAdmissionOpenUnknown' for 'resumeRuntimeRolePlanOpen', and any contradictory
row is recovery-required state.  'RoleAdmissionUnknown' means the store did not
provide enough evidence to classify the reservation.  A session from a different protected store is
deterministically 'RoleAdmissionRefused' before any durable operation is
attempted.
-}
data RoleAdmissionOutcome scope planDigest frame revision instanceId
    = RoleAdmissionReserved (ReservedRoleAdmission scope planDigest frame revision instanceId)
    | -- | the matching admission was already consumed; reopen its exact plan
      RoleAdmissionOpenUnknown Text
    | -- | the admission key, then the predecessor record's own text
      RoleAdmissionRecoveryRequired Text Text
    | -- | a deterministic precondition refusal; no durable operation ran
      RoleAdmissionRefused Text
    | -- | a protected-store failure left reservation status unclassified; not resume evidence
      RoleAdmissionUnknown Text

{- | Atomically reserve the instance's one-use lifecycle admission.

The fixed-size key is a domain-separated SHA-256 digest over canonical framed
coordinates: the exact parent plan digest, frame, immutable rollout revision,
and **measured** instance.  No descriptive character is discarded, and
arbitrarily long valid coordinates cannot exceed the protected store's key
limit.  A genuine restart (a different container restart count, or a fresh host
invocation nonce) therefore gets its own admission while a duplicated
activation does not.  The reserved value records the verified role-plan digest,
so a future resumption owned by the
[composition-and-network-algebra phase](../../../../DEVELOPMENT_PLAN/phase-21-composition-and-network-algebra.md)
cannot silently change the plan the admission was taken for.  Matching durable
Reserved and Consumed states are the only lost-acknowledgement reopen edges.
-}
withRoleLifecycleAdmission ::
    ProtectedSession session ->
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
    IO (RoleAdmissionOutcome scope planDigest frame revision instanceId)
withRoleLifecycleAdmission session activation (VerifiedRolePlanDraft _ digest) =
    case validateActivationStoreOrigin session activation of
        Left failure -> pure (RoleAdmissionRefused (Text.pack (activationErrorMessage failure)))
        Right () ->
            case mkRecordKey rawKey of
                Left failure -> pure (RoleAdmissionUnknown (protectedErrorMessage failure))
                Right key -> do
                    observed <- readProtectedRecord session key
                    case observed of
                        Left failure -> pure (RoleAdmissionUnknown (protectedErrorMessage failure))
                        Right (Just record) ->
                            let persisted = TextEncoding.decodeUtf8Lenient (protectedRecordBytes record)
                             in pure $ case persisted of
                                    value
                                        | value == "reserved " <> digest ->
                                            RoleAdmissionReserved
                                                (ReservedRoleAdmission rawKey (ExpectVersion (protectedRecordVersion record)))
                                        | value == "consumed " <> digest -> RoleAdmissionOpenUnknown rawKey
                                        | value == "opened " <> digest ->
                                            RoleAdmissionRefused ("the lifecycle admission " <> rawKey <> " was already opened")
                                        | otherwise -> RoleAdmissionRecoveryRequired rawKey persisted
                        Right Nothing -> do
                            written <-
                                compareAndSwapProtectedRecord
                                    session
                                    key
                                    ExpectAbsent
                                    (TextEncoding.encodeUtf8 ("reserved " <> digest))
                            pure $ case written of
                                Left failure ->
                                    RoleAdmissionUnknown (rawKey <> ": " <> protectedErrorMessage failure)
                                Right version ->
                                    RoleAdmissionReserved
                                        (ReservedRoleAdmission rawKey (ExpectVersion version))
  where
    rawKey = roleAdmissionKey activation

roleAdmissionKey ::
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    Text
roleAdmissionKey activation =
    "role-admission."
        <> sha256Hex
            ( ByteString.concat
                ( [ field "hostbootstrap/role-admission/v1"
                  , field (activationPlanDigest activation)
                  , field (activationFrame activation)
                  , field (activationRevision activation)
                  ]
                    <> measuredInstanceFields (activationInstance activation)
                )
            )
  where
    field = frameWire . TextEncoding.encodeUtf8

    measuredInstanceFields =
        foldMeasuredInstance
            ( \uid restartCount ->
                [ field "kubernetes"
                , field uid
                , field (Text.pack (show restartCount))
                ]
            )
            ( \nonce ->
                [ field "host-service"
                , field nonce
                ]
            )

roleLivenessName :: Text -> Text -> Either ProtectedError Text
roleLivenessName service frame =
    recordKeyText
        <$> mkRecordKey
            ( "role-lease."
                <> sha256Hex
                    ( ByteString.concat
                        [ frameWire (TextEncoding.encodeUtf8 "hostbootstrap/role-lease/v1")
                        , frameWire (TextEncoding.encodeUtf8 service)
                        , frameWire (TextEncoding.encodeUtf8 frame)
                        ]
                    )
            )

-- ---------------------------------------------------------------------------
-- The narrowed role plan

{- | The role's own narrowed plan.  It is **not** a lifecycle @ProjectPlan@: it
has no reverse projection, mints no root authority, and does not claim to
recompute the parent's plan digest.
-}
data RolePlan scope specDigest planId configId secretDigest frame revision instanceId
    = RolePlan Text Text Text [RoleResourceRequest] ProtectedStoreIdentity RoleFence

{- | The admission row this plan was opened from: its key, the version of the Consumed row, and the
role-plan digest it names.  Private; 'runRoleLifecycle' compare-and-swaps that row to @opened@ before Prereq.
-}
data RoleFence = RoleFence Text RecordVersion Text

type role RolePlan nominal nominal nominal nominal nominal nominal nominal nominal

rolePlanFrame :: RolePlan scope specDigest planId configId secretDigest frame revision instanceId -> Text
rolePlanFrame (RolePlan frame _ _ _ _ _) = frame

rolePlanRevision :: RolePlan scope specDigest planId configId secretDigest frame revision instanceId -> Text
rolePlanRevision (RolePlan _ revision _ _ _ _) = revision

rolePlanInstance :: RolePlan scope specDigest planId configId secretDigest frame revision instanceId -> Text
rolePlanInstance (RolePlan _ _ instanceText _ _ _) = instanceText

-- | The resource names the plan will acquire, for diagnostics only.
rolePlanResourceNames ::
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId -> [Text]
rolePlanResourceNames (RolePlan _ _ _ requests _ _) = map roleResourceName requests

rolePlanStoreOrigin ::
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    ProtectedStoreIdentity
rolePlanStoreOrigin (RolePlan _ _ _ _ origin _) = origin

{- | The proof that this narrowed role plan belongs to the parent lifecycle plan
the broker signed.  It states "my @rolePlanDigest@ was signed under that
@planDigest@" — not "I recomputed the parent plan from my least-authority wire".
-}
data RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId
    = RolePlanDigestBinding Text Text

type role RolePlanDigestBinding nominal nominal nominal nominal nominal

rolePlanDigestBindingPlanDigest ::
    RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId -> Text
rolePlanDigestBindingPlanDigest (RolePlanDigestBinding value _) = value

rolePlanDigestBindingRolePlanDigest ::
    RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId -> Text
rolePlanDigestBindingRolePlanDigest (RolePlanDigestBinding _ value) = value

{- | The placement the service-runtime phase revalidates before it mints a service command
authority.  It carries the signed effect ceiling and the lease requirement
derived from it.
-}
data VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects
    = VerifiedServicePlacement Text [RoleEffect] LeaseRequirement

type role VerifiedServicePlacement nominal nominal nominal nominal nominal nominal nominal nominal

placementService ::
    VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
    Text
placementService (VerifiedServicePlacement service _ _) = service

placementPermittedEffects ::
    VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
    [RoleEffect]
placementPermittedEffects (VerifiedServicePlacement _ effects _) = effects

placementLeaseRequirement ::
    VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
    LeaseRequirement
placementLeaseRequirement (VerifiedServicePlacement _ _ requirement) = requirement

{- | Linearly consume the exact reservation and open the role plan.

The compare-and-swap is against the version the reservation was observed at, so
two holders of the same reservation value have exactly one winner and the loser
sees 'RoleAdmissionAlreadyConsumed'.  The plan, binding, placement, and the sole
@Prereq@ cursor are minted together inside a rank-2 continuation, so a caller
cannot choose the plan identity, keep the cursor, or reserve a second one.  The
activation's retained protected-store origin is checked before the
compare-and-swap, so a valid reservation from one store cannot consume a
same-shaped row in another.  If cursor delivery is lost after the durable
consume, 'resumeRuntimeRolePlanOpen' reconstructs only this same lineage.
-}
withRuntimeRolePlan ::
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
withRuntimeRolePlan
    session
    activation
    (VerifiedRolePlanDraft requests digest)
    (ReservedRoleAdmission rawKey expectation)
    use =
        case validateActivationStoreOrigin session activation of
            Left failure ->
                pure
                    ( Left
                        (RoleAdmissionStoreOriginMismatch (Text.pack (activationErrorMessage failure)))
                    )
            Right () ->
                case parsePermittedEffects (activationPermittedEffects activation) of
                    Left failure -> pure (Left failure)
                    Right effects -> case mkRecordKey rawKey of
                        Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                        Right key -> do
                            consumed <-
                                compareAndSwapProtectedRecord
                                    session
                                    key
                                    expectation
                                    (TextEncoding.encodeUtf8 ("consumed " <> digest))
                            case consumed of
                                Left ProtectedVersionMismatch{} ->
                                    pure (Left (RoleAdmissionAlreadyConsumed rawKey))
                                Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                                Right consumedVersion -> do
                                    cursorUse <- newIORef False
                                    Right
                                        <$> use
                                            ( RolePlan
                                                (activationFrame activation)
                                                (activationRevision activation)
                                                (instanceIdentityText (activationInstance activation))
                                                requests
                                                (sessionStoreIdentity session)
                                                (RoleFence rawKey consumedVersion digest)
                                            )
                                            (RolePlanDigestBinding (activationPlanDigest activation) digest)
                                            ( VerifiedServicePlacement
                                                (activationService activation)
                                                effects
                                                (leaseRequirementOf effects)
                                            )
                                            (RoleCursor Prereq cursorUse)

{- | Consume a reservation while retaining the exact config, secret, and
service indices carried by the decoded activation-bound request.

The older 'withRuntimeRolePlan' remains the low-level lifecycle primitive used
by phase-machine tests.  The service runtime uses this stricter adopter: it
first compares the request's measured config digest, sealed specification
digest, and selected service with the signed activation, then mints the plan
and placement at the request's own indices.  Consequently the effect
authorization produced from that placement can interpret only the program
built from this same request.
-}
withRuntimeRolePlanForRequest ::
    ProtectedSession session ->
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
    ReservedRoleAdmission scope planDigest frame revision instanceId ->
    Text ->
    ValidatedServiceRequest specDigest configId secretDigest fields service ->
    ( forall planId permittedEffects.
      RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
      RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId ->
      VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
      RoleCursor scope planId frame instanceId PrereqPhase ->
      IO result
    ) ->
    IO (Either RoleLifecycleError result)
withRuntimeRolePlanForRequest
    session
    activation
    (VerifiedRolePlanDraft requests digest)
    (ReservedRoleAdmission rawKey expectation)
    selectedService
    (ValidatedServiceRequest validation configDigest _params)
    use
        | configDigest /= activationConfigDigest activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire does not have the activation's config digest"))
        | frameworkSpecDigest validation /= activationSpecDigest activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire does not have the activation's specification digest"))
        | selectedService /= activationService activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role definition is not the service selected by the activation"))
        | localCurrentFrame (frameworkLocalContext validation) /= activationFrame activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire does not name the activation's frame"))
        | localContextKind (frameworkLocalContext validation) `notElem` [Context.ClusterService, Context.Daemon] =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire is not a service-leaf context"))
        | otherwise =
            case validateActivationStoreOrigin session activation of
                Left failure ->
                    pure (Left (RoleAdmissionStoreOriginMismatch (Text.pack (activationErrorMessage failure))))
                Right () ->
                    case parsePermittedEffects (activationPermittedEffects activation) of
                        Left failure -> pure (Left failure)
                        Right effects -> case mkRecordKey rawKey of
                            Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                            Right key -> do
                                consumed <-
                                    compareAndSwapProtectedRecord
                                        session
                                        key
                                        expectation
                                        (TextEncoding.encodeUtf8 ("consumed " <> digest))
                                case consumed of
                                    Left ProtectedVersionMismatch{} ->
                                        pure (Left (RoleAdmissionAlreadyConsumed rawKey))
                                    Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                                    Right consumedVersion -> do
                                        cursorUse <- newIORef False
                                        Right
                                            <$> use
                                                ( RolePlan
                                                    (activationFrame activation)
                                                    (activationRevision activation)
                                                    (instanceIdentityText (activationInstance activation))
                                                    requests
                                                    (sessionStoreIdentity session)
                                                    (RoleFence rawKey consumedVersion digest)
                                                )
                                                (RolePlanDigestBinding (activationPlanDigest activation) digest)
                                                ( VerifiedServicePlacement
                                                    selectedService
                                                    effects
                                                    (leaseRequirementOf effects)
                                                )
                                                (RoleCursor Prereq cursorUse)

{- | Reopen only the exact plan whose durable Reserved→Consumed transition is
already visible.  This is the lost-acknowledgement edge: it allocates no new
admission key and reuses the activation/draft identities that name the row.
-}
resumeRuntimeRolePlanOpen ::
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
resumeRuntimeRolePlanOpen session activation (VerifiedRolePlanDraft requests digest) use =
    case validateActivationStoreOrigin session activation of
        Left failure -> pure (Left (RoleAdmissionStoreOriginMismatch (Text.pack (activationErrorMessage failure))))
        Right () -> case parsePermittedEffects (activationPermittedEffects activation) of
            Left failure -> pure (Left failure)
            Right effects -> case mkRecordKey (roleAdmissionKey activation) of
                Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                Right key -> do
                    observed <- readProtectedRecord session key
                    case observed of
                        Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                        Right (Just record)
                            | TextEncoding.decodeUtf8Lenient (protectedRecordBytes record) == "consumed " <> digest -> do
                                cursorUse <- newIORef False
                                Right
                                    <$> use
                                        (RolePlan (activationFrame activation) (activationRevision activation) (instanceIdentityText (activationInstance activation)) requests (sessionStoreIdentity session) (RoleFence (roleAdmissionKey activation) (protectedRecordVersion record) digest))
                                        (RolePlanDigestBinding (activationPlanDigest activation) digest)
                                        (VerifiedServicePlacement (activationService activation) effects (leaseRequirementOf effects))
                                        (RoleCursor Prereq cursorUse)
                        _ -> pure (Left (RoleAdmissionAlreadyConsumed (roleAdmissionKey activation)))

{- | Request-indexed counterpart of 'resumeRuntimeRolePlanOpen'.  It reopens
only the matching Consumed row and retains the already-decoded request's
config, secret, specification, and service indices.
-}
resumeRuntimeRolePlanOpenForRequest ::
    ProtectedSession session ->
    VerifiedRuntimeRoleActivation scope planDigest specDigest binaryDigest frame revision instanceId ->
    VerifiedRolePlanDraft scope planDigest frame revision instanceId rolePlanDigest ->
    Text ->
    ValidatedServiceRequest specDigest configId secretDigest fields service ->
    ( forall planId permittedEffects.
      RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
      RolePlanDigestBinding scope specDigest planDigest rolePlanDigest planId ->
      VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
      RoleCursor scope planId frame instanceId PrereqPhase ->
      IO result
    ) ->
    IO (Either RoleLifecycleError result)
resumeRuntimeRolePlanOpenForRequest
    session
    activation
    (VerifiedRolePlanDraft requests digest)
    selectedService
    (ValidatedServiceRequest validation configDigest _params)
    use
        | configDigest /= activationConfigDigest activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire does not have the activation's config digest"))
        | frameworkSpecDigest validation /= activationSpecDigest activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire does not have the activation's specification digest"))
        | selectedService /= activationService activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role definition is not the service selected by the activation"))
        | localCurrentFrame (frameworkLocalContext validation) /= activationFrame activation =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire does not name the activation's frame"))
        | localContextKind (frameworkLocalContext validation) `notElem` [Context.ClusterService, Context.Daemon] =
            pure (Left (RoleActivationRequestMismatch "the decoded role wire is not a service-leaf context"))
        | otherwise =
            case validateActivationStoreOrigin session activation of
                Left failure -> pure (Left (RoleAdmissionStoreOriginMismatch (Text.pack (activationErrorMessage failure))))
                Right () -> case parsePermittedEffects (activationPermittedEffects activation) of
                    Left failure -> pure (Left failure)
                    Right effects -> case mkRecordKey (roleAdmissionKey activation) of
                        Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                        Right key -> do
                            observed <- readProtectedRecord session key
                            case observed of
                                Left failure -> pure (Left (RoleAdmissionStoreFailure failure))
                                Right (Just record)
                                    | TextEncoding.decodeUtf8Lenient (protectedRecordBytes record) == "consumed " <> digest -> do
                                        cursorUse <- newIORef False
                                        Right
                                            <$> use
                                                (RolePlan (activationFrame activation) (activationRevision activation) (instanceIdentityText (activationInstance activation)) requests (sessionStoreIdentity session) (RoleFence (roleAdmissionKey activation) (protectedRecordVersion record) digest))
                                                (RolePlanDigestBinding (activationPlanDigest activation) digest)
                                                (VerifiedServicePlacement selectedService effects (leaseRequirementOf effects))
                                                (RoleCursor Prereq cursorUse)
                                _ -> pure (Left (RoleAdmissionAlreadyConsumed (roleAdmissionKey activation)))

-- ---------------------------------------------------------------------------
-- Retained resources

{- | An acquired resource the engine owns.  Private: a project callback never
receives one, so it cannot release a resource out from under Drain.
-}
data RoleReceipt = RoleReceipt
    { receiptResource :: RoleResourceRequest
    , receiptState :: ReceiptState
    , receiptVersion :: RecordVersion
    -- ^ the version of the durable receipt record this transition last wrote
    }

data ReceiptState
    = -- | acquisition was acknowledged
      ReceiptOwned
    | -- | the acquisition call's outcome is not known; Drain must reprobe
      ReceiptUnknown
    deriving (Eq, Show)

{- | Proof that a role reached Exit without acquiring anything.  Only a refusal
that provably precedes the first acquisition produces one, which is what § Y
means by "only a refusal proven to precede every acquisition has an empty
rollback set".
-}
data VerifiedNoRoleResources scope planId frame instanceId
    = VerifiedNoRoleResources

type role VerifiedNoRoleResources nominal nominal nominal nominal

{- | The identities Serve may use.  Read-only, populated only from resources
Acquire created and Ready probed, so there is no serve-time bind/spawn hatch.
-}
newtype ReadyRoleHandles = ReadyRoleHandles [Text]

readyRoleHandleNames :: ReadyRoleHandles -> [Text]
readyRoleHandleNames (ReadyRoleHandles names) = names

-- ---------------------------------------------------------------------------
-- The project's callbacks

-- | The prerequisite check's total outcome.
data RolePrereqOutcome
    = PrereqSatisfied
    | PrereqRefused Text
    deriving (Eq, Show)

{- | One acquisition's total outcome.  @AcquireUnknown@ is not a failure label:
it records that the call's result is unknown, so Drain still reprobes it.
-}
data RoleAcquireOutcome
    = Acquired
    | AcquireFailed Text
    | AcquireUnknown Text
    deriving (Eq, Show)

-- | One readiness probe's total outcome.
data RoleProbeOutcome
    = ProbeReadyNow
    | ProbeNotReady Text
    | ProbeTerminal Text
    deriving (Eq, Show)

-- | Serve's total outcome. A catchable controller shutdown is not a failure.
data RoleServeOutcome
    = ServeCompleted
    | ServeShutdown Text
    | ServeFailed Text
    deriving (Eq, Show)

-- | One release's total outcome.
data RoleReleaseOutcome
    = Released
    | ReleaseFailed Text
    deriving (Eq, Show)

{- | What a project contributes.  Every callback is per-resource or takes only
'ReadyRoleHandles': none can observe a cursor, a receipt, or the lease.
-}
data RoleEngine = RoleEngine
    { enginePrereq :: IO RolePrereqOutcome
    , engineAcquire :: RoleResourceRequest -> IO RoleAcquireOutcome
    , engineProbe :: RoleResourceRequest -> IO RoleProbeOutcome
    , engineServe :: ReadyRoleHandles -> IO RoleServeOutcome
    , engineRelease :: RoleResourceRequest -> IO RoleReleaseOutcome
    }

-- For an acquisition whose acknowledgement was lost, @engineRelease@ is the
-- backend's total idempotent reprobe-and-release operation: 'Released' proves
-- the identity is now absent/released, while 'ReleaseFailed' keeps it in the
-- report's unknown set for durable recovery.  There is intentionally no
-- promise that the generic engine can infer existence from a readiness probe.

-- ---------------------------------------------------------------------------
-- The report

{- | The only value project code receives from the engine.  It names where the
role turned around, whether it got there cleanly, and every cleanup failure Drain
aggregated — Drain attempts each independent release even when an earlier one
fails.
-}
data RoleExitReport = RoleExitReport
    { exitTurnedAtPhase :: RolePhase
    , exitReason :: Maybe Text
    , exitDrainFailures :: [Text]
    , exitOwnedResources :: [Text]
    , exitUnknownResources :: [Text]
    }
    deriving (Eq, Show)

roleExitReportOk :: RoleExitReport -> Bool
roleExitReportOk report =
    case exitReason report of
        Just reason
            | "shutdown: " `Text.isPrefixOf` reason ->
                null (exitDrainFailures report) && null (exitUnknownResources report)
            | otherwise -> False
        Nothing -> null (exitDrainFailures report) && null (exitUnknownResources report)

renderRoleExitReport :: RoleExitReport -> String
renderRoleExitReport report =
    Text.unpack
        ( Text.intercalate
            "\n"
            ( ("role exit: turned at " <> Text.pack (show (exitTurnedAtPhase report)))
                : concat
                    [ ["  reason: " <> reason | Just reason <- [exitReason report]]
                    , ["  drain failure: " <> failure | failure <- exitDrainFailures report]
                    , ["  unknown: " <> name | name <- exitUnknownResources report]
                    ]
            )
        )

{- | The only route to Exit with an empty rollback set.  It demands the proof, so
a branch that acquired something cannot report itself as a pre-effect refusal.
-}
exitWithNoRoleResources ::
    VerifiedNoRoleResources scope planId frame instanceId -> Text -> RoleExitReport
exitWithNoRoleResources VerifiedNoRoleResources reason =
    RoleExitReport
        { exitTurnedAtPhase = Prereq
        , exitReason = Just reason
        , exitDrainFailures = []
        , exitOwnedResources = []
        , exitUnknownResources = []
        }

-- ---------------------------------------------------------------------------
-- The engine

{- | Compare-and-swap the admission row from the Consumed version this plan was opened from to
@opened@, inside the supplied store.  Of two holders of one Consumed row exactly one wins; the other, and
any run after a completed one, is refused before any callback runs.
-}
openAdmissionFence ::
    ProtectedStore ->
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    IO (Maybe Text)
openAdmissionFence store (RolePlan _ _ _ _ _ (RoleFence rawKey version digest)) =
    case mkRecordKey rawKey of
        Left failure -> pure (Just (fenceFailure failure))
        Right key -> do
            outcome <-
                withProtectedEntry store $ \session ->
                    Right
                        <$> compareAndSwapProtectedRecord
                            session
                            key
                            (ExpectVersion version)
                            (TextEncoding.encodeUtf8 ("opened " <> digest))
            pure $ case outcome of
                Right (Right _) -> Nothing
                Right (Left ProtectedVersionMismatch{}) -> Just "the lifecycle admission was already opened"
                Right (Left failure) -> Just (fenceFailure failure)
                Left failure -> Just (fenceFailure failure)
  where
    fenceFailure failure = "the lifecycle admission could not be opened: " <> protectedErrorMessage failure

{- | Drive Prereq → Acquire → Ready → Serve → Drain → Exit.

The body runs under 'mask', with each project callback restored individually, so
a catchable asynchronous shutdown lands inside a callback and is converted to
that callback's typed branch rather than escaping between Acquire and Drain.  A
callback that throws therefore cannot skip Drain.

When the declared row's authorization requires it, the whole Acquire→Drain bracket is held
inside 'withRunLiveness' — the § EE clause-1 primitive, a kernel lock the OS
releases on process death.  A live exclusive predecessor is refused *before* the
first acquisition, so the refusal carries 'VerifiedNoRoleResources'; a dead one
never blocks, because the kernel already released its lock.  Before either the
liveness operation or a project callback can run, the supplied store must match
the origin retained privately by the role plan.
-}
runRoleLifecycle ::
    ProtectedStore ->
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    VerifiedServicePlacement scope specDigest planId frame revision instanceId service permittedEffects ->
    LeaseRequirement ->
    RoleCursor scope planId frame instanceId PrereqPhase ->
    RoleEngine ->
    IO RoleExitReport
runRoleLifecycle store plan placement leaseRequirement (RoleCursor _ cursorUse) engine = do
    alreadyUsed <- atomicModifyIORef' cursorUse (\used -> (True, used))
    if alreadyUsed
        then
            pure
                ( exitWithNoRoleResources
                    (noRoleResources plan)
                    "the role lifecycle admission cursor was already consumed"
                )
        else runFresh
  where
    runFresh
        | protectedStoreIdentity store /= rolePlanStoreOrigin plan =
            pure
                ( exitWithNoRoleResources
                    (noRoleResources plan)
                    "the role plan belongs to a different protected store"
                )
        | otherwise = do
            fenced <- openAdmissionFence store plan
            case fenced of
                Just refusal -> pure (exitWithNoRoleResources (noRoleResources plan) refusal)
                Nothing -> leased

    leased =
        case leaseRequirement of
            NoExclusiveEffects -> drive
            RequiresGenerationLease -> case roleLivenessName (placementService placement) (rolePlanFrame plan) of
                Left failure -> pure (leaseRefused failure)
                Right leaseName -> do
                    held <- withRunLiveness store leaseName (advancing >>= either (pure . fenceRefused) (const drive))
                    pure $ case held of
                        Left failure -> leaseRefused failure
                        Right Nothing ->
                            exitWithNoRoleResources
                                (noRoleResources plan)
                                ( "another live instance holds the exclusive generation lease for "
                                    <> placementService placement
                                    <> " in frame "
                                    <> rolePlanFrame plan
                                )
                        Right (Just report) -> report
    advancing = advanceFenceGeneration store (placementService placement) (rolePlanFrame plan)
    fenceRefused failure =
        exitWithNoRoleResources
            (noRoleResources plan)
            ("the exclusive generation fence could not advance: " <> protectedErrorMessage failure)
    leaseRefused failure =
        exitWithNoRoleResources
            (noRoleResources plan)
            ("the exclusive generation lease is unavailable: " <> protectedErrorMessage failure)

    requests = planRequests plan

    site = receiptSiteFor store plan (placementService placement)

    drive = mask $ \restoreIO -> do
        let restore = Restore restoreIO
        prereq <- guarded restore (PrereqRefused . exceptionText) (enginePrereq engine)
        case prereq of
            PrereqRefused reason ->
                pure (exitWithNoRoleResources (noRoleResources plan) reason)
            PrereqSatisfied -> acquirePhase restore

    acquirePhase restore = go [] requests
      where
        go held [] = readyPhase restore (reverse held)
        go held (request : rest) = do
            published <- publishReceipt site request
            case published of
                Left detail ->
                    -- Nothing was acquired for this request, so only what is already held drains.
                    drainPhase
                        restore
                        Acquire
                        (Just ("recording the receipt for " <> roleResourceName request <> " failed: " <> detail))
                        (reverse held)
                Right unknownVersion -> do
                    outcome <-
                        guarded restore (AcquireUnknown . exceptionText) (engineAcquire engine request)
                    case outcome of
                        Acquired -> do
                            ownedVersion <- ownReceipt site request unknownVersion
                            go (RoleReceipt request ReceiptOwned ownedVersion : held) rest
                        AcquireUnknown detail ->
                            -- The call may have landed, so the resource is retained for
                            -- Drain and the role does not proceed on partial acquisition.
                            drainPhase
                                restore
                                Acquire
                                ( Just
                                    ( "acquiring "
                                        <> roleResourceName request
                                        <> " has an unknown outcome: "
                                        <> detail
                                    )
                                )
                                (reverse (RoleReceipt request ReceiptUnknown unknownVersion : held))
                        AcquireFailed detail -> do
                            -- A failed acquisition provably holds nothing, so its receipt is withdrawn.
                            forgetReceipt site request unknownVersion
                            drainPhase
                                restore
                                Acquire
                                (Just ("acquiring " <> roleResourceName request <> " failed: " <> detail))
                                (reverse held)

    readyPhase restore held = go [] held
      where
        go probed [] = servePhase restore held (ReadyRoleHandles (reverse probed))
        go probed (receipt : rest) = do
            outcome <-
                guarded
                    restore
                    (ProbeTerminal . exceptionText)
                    (engineProbe engine (receiptResource receipt))
            case outcome of
                ProbeReadyNow -> go (roleResourceName (receiptResource receipt) : probed) rest
                ProbeNotReady detail -> notReady receipt "is not ready" detail
                ProbeTerminal detail -> notReady receipt "failed its readiness probe" detail
        notReady receipt what detail =
            drainPhase
                restore
                Ready
                (Just (roleResourceName (receiptResource receipt) <> " " <> what <> ": " <> detail))
                held

    servePhase restore held ready = do
        outcome <-
            guarded
                restore
                ( \failure -> case Exception.fromException failure of
                    Just (Exception.SomeAsyncException _) -> ServeShutdown (exceptionText failure)
                    Nothing -> ServeFailed (exceptionText failure)
                )
                (engineServe engine ready)
        case outcome of
            ServeCompleted -> drainPhase restore Serve Nothing held
            ServeShutdown detail -> drainPhase restore Serve (Just ("shutdown: " <> detail)) held
            ServeFailed detail -> drainPhase restore Serve (Just ("serve failed: " <> detail)) held

    -- Drain attempts every independent release regardless of individual failures,
    -- then aggregates. It is the sole producer of Exit once anything is acquired.
    drainPhase restore turnedAt reason held = do
        releases <- traverse release held
        pure
            RoleExitReport
                { exitTurnedAtPhase = turnedAt
                , exitReason = reason
                , exitDrainFailures = concatMap fst releases
                , exitOwnedResources = namesWith ReceiptOwned
                , exitUnknownResources = concatMap snd releases
                }
      where
        namesWith state =
            [ roleResourceName (receiptResource receipt)
            | receipt <- held
            , receiptState receipt == state
            ]
        release receipt = do
            outcome <-
                guarded
                    restore
                    (ReleaseFailed . exceptionText)
                    (engineRelease engine (receiptResource receipt))
            case outcome of
                Released -> do
                    forgetReceipt site (receiptResource receipt) (receiptVersion receipt)
                    pure ([], [])
                ReleaseFailed detail -> do
                    recordReleaseFailure site receipt detail
                    pure
                        ( [roleResourceName (receiptResource receipt) <> ": " <> detail]
                        , [roleResourceName (receiptResource receipt) | receiptState receipt == ReceiptUnknown]
                        )

    guarded restore toFailure action = do
        outcome <- Exception.try (unRestore restore (action >>= forceDetail))
        pure $ case outcome of
            Right value -> value
            Left failure -> toFailure failure

-- ---------------------------------------------------------------------------
-- Durable receipts

{- | What a durable receipt record says about one acquisition: its state (@unknown@ or @owned@), the instance
that made it, the resource, whether the resource is exclusive, and the failure text of a release that failed.
-}
data RoleReceiptRecord = RoleReceiptRecord
    { receiptRecordState :: Text
    , receiptRecordInstance :: Text
    , receiptRecordResource :: Text
    , receiptRecordExclusive :: Bool
    , receiptRecordFailure :: Text
    }
    deriving (Eq, Show)

-- | The store, signed role-plan digest, frame, service, and instance a lifecycle's receipts are written under.
data ReceiptSite = ReceiptSite ProtectedStore Text Text Text Text

receiptSiteFor ::
    ProtectedStore ->
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    Text ->
    ReceiptSite
receiptSiteFor store (RolePlan frame _ instanceText _ _ (RoleFence _ _ planDigest)) service =
    ReceiptSite store planDigest frame service instanceText

receiptDomain :: Text
receiptDomain = "hostbootstrap/role-receipt/v1"

receiptField :: Text -> ByteString.ByteString
receiptField = frameWire . TextEncoding.encodeUtf8

-- | The key prefix shared by every instance's receipts for one plan digest, frame, and service.
receiptGroupPrefix :: Text -> Text -> Text -> Text
receiptGroupPrefix planDigest frame service =
    "role-receipt." <> sha256Hex (ByteString.concat (map receiptField [receiptDomain, planDigest, frame, service])) <> "."

receiptKeyOf :: ReceiptSite -> RoleResourceRequest -> Either ProtectedError RecordKey
receiptKeyOf (ReceiptSite _ planDigest frame service instanceText) request =
    mkRecordKey
        ( receiptGroupPrefix planDigest frame service
            <> sha256Hex (ByteString.concat (map receiptField [instanceText, roleResourceName request]))
        )

receiptBytesOf :: ReceiptSite -> Text -> RoleResourceRequest -> Text -> ByteString.ByteString
receiptBytesOf (ReceiptSite _ planDigest frame service instanceText) state request failure =
    ByteString.concat
        ( map
            receiptField
            [ receiptDomain
            , state
            , planDigest
            , frame
            , service
            , instanceText
            , roleResourceName request
            , if roleResourceExclusive request then "exclusive" else "shared"
            , failure
            ]
        )

-- | Split a byte string into its 8-byte-length-prefixed frames, or refuse a truncated one.
unframeAll :: ByteString.ByteString -> Maybe [ByteString.ByteString]
unframeAll raw
    | ByteString.null raw = Just []
    | ByteString.length raw < 8 = Nothing
    | size > toInteger (ByteString.length body) = Nothing
    | otherwise = (field :) <$> unframeAll rest
  where
    (prefix, body) = ByteString.splitAt 8 raw
    size = ByteString.foldl' (\value byte -> value * 256 + toInteger byte) 0 prefix
    (field, rest) = ByteString.splitAt (fromInteger size) body

decodeReceiptRecord :: ByteString.ByteString -> Maybe RoleReceiptRecord
decodeReceiptRecord raw = do
    frames <- unframeAll raw
    fields <- traverse (either (const Nothing) Just . TextEncoding.decodeUtf8') frames
    case fields of
        [domain, state, _, _, _, instanceText, resource, exclusivity, failure]
            | domain == receiptDomain && state `elem` ["unknown", "owned"] && exclusivity `elem` ["exclusive", "shared"] ->
                Just (RoleReceiptRecord state instanceText resource (exclusivity == "exclusive") failure)
        _ -> Nothing

{- | Every durable receipt of one signed role-plan digest, frame, and service, across all instances, read from the
protected store alone. A record that does not decode is refused rather than skipped.
-}
roleReceiptSet ::
    ProtectedStore ->
    -- | the signed role-plan digest
    Text ->
    -- | the frame
    Text ->
    -- | the service
    Text ->
    IO (Either ProtectedError [RoleReceiptRecord])
roleReceiptSet store planDigest frame service =
    withProtectedEntry store $ \session -> do
        listed <- listProtectedRecords session
        case listed of
            Left failure -> pure (Left failure)
            Right keys -> do
                let wanted = [key | key <- keys, receiptGroupPrefix planDigest frame service `Text.isPrefixOf` recordKeyText key]
                observed <- traverse (readProtectedRecord session) wanted
                pure (traverse decodeObserved =<< sequence observed)
  where
    decodeObserved maybeRecord = case maybeRecord >>= decodeReceiptRecord . protectedRecordBytes of
        Just decoded -> Right decoded
        Nothing -> Left (ProtectedInvalid "a role receipt record is missing or does not decode")

{- | Settle every durable receipt of one signed role-plan digest, frame, and service by releasing its resource through
the given release operation.  A receipt whose release is acknowledged is deleted by compare-and-delete; the first
release that fails stops the settlement and names that resource, leaving its receipt in place.  Nothing is
released for a receipt that does not decode.
-}
settleRoleReceipts ::
    ProtectedStore ->
    -- | the signed role-plan digest
    Text ->
    -- | the frame
    Text ->
    -- | the service
    Text ->
    (RoleResourceRequest -> IO RoleReleaseOutcome) ->
    IO (Either Text [Text])
settleRoleReceipts store planDigest frame service release = do
    listed <- withProtectedEntry store listProtectedRecords
    case listed of
        Left failure -> pure (Left (protectedErrorMessage failure))
        Right keys -> settleEach [] [key | key <- keys, receiptGroupPrefix planDigest frame service `Text.isPrefixOf` recordKeyText key]
  where
    settleEach seen [] = pure (Right (reverse seen))
    settleEach seen (key : rest) = do
        observed <- withProtectedEntry store (\session -> readProtectedRecord session key)
        case observed of
            Left failure -> pure (Left (protectedErrorMessage failure))
            Right Nothing -> settleEach seen rest
            Right (Just record) -> case decodeReceiptRecord (protectedRecordBytes record) of
                Nothing -> pure (Left ("the role receipt " <> recordKeyText key <> " does not decode"))
                Just decoded -> case mkRoleResourceRequest (receiptRecordResource decoded) (receiptRecordExclusive decoded) of
                    Left failure -> pure (Left (Text.pack (roleLifecycleErrorMessage failure)))
                    Right request -> do
                        released <- release request
                        case released of
                            ReleaseFailed detail ->
                                pure (Left ("the predecessor resource " <> receiptRecordResource decoded <> " did not release: " <> detail))
                            Released -> do
                                deleted <-
                                    withProtectedEntry store $ \session ->
                                        compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion record))
                                case deleted of
                                    Left failure -> pure (Left (protectedErrorMessage failure))
                                    Right _ -> settleEach (if receiptRecordInstance decoded `elem` seen then seen else receiptRecordInstance decoded : seen) rest

fenceKey :: Text -> Text -> Either ProtectedError RecordKey
fenceKey service frame =
    mkRecordKey ("role-fence." <> sha256Hex (ByteString.concat (map (frameWire . TextEncoding.encodeUtf8) ["hostbootstrap/role-fence/v1", service, frame])))

{- | The durable fence generation of one service and frame: the number of exclusive-lease transfers recorded, or
@Nothing@ before the first.  Every run under 'RequiresGenerationLease' advances it by compare-and-swap after the
liveness lock admits it and before Prereq, so a generation names exactly one successor.
-}
roleFenceGeneration :: ProtectedStore -> Text -> Text -> IO (Either ProtectedError (Maybe Integer))
roleFenceGeneration store service frame = case fenceKey service frame of
    Left failure -> pure (Left failure)
    Right key -> withProtectedEntry store $ \session -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left failure
            Right Nothing -> Right Nothing
            Right (Just record) -> Just <$> parseGeneration (protectedRecordBytes record)

parseGeneration :: ByteString.ByteString -> Either ProtectedError Integer
parseGeneration bytes = case reads (Text.unpack (TextEncoding.decodeUtf8Lenient bytes)) of
    [(generation, "")] | generation >= 0 -> Right generation
    _ -> Left (ProtectedInvalid "the role fence generation record does not decode")

advanceFenceGeneration :: ProtectedStore -> Text -> Text -> IO (Either ProtectedError Integer)
advanceFenceGeneration store service frame = case fenceKey service frame of
    Left failure -> pure (Left failure)
    Right key -> withProtectedEntry store $ \session -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left failure)
            Right Nothing -> write session key ExpectAbsent 1
            Right (Just record) -> case parseGeneration (protectedRecordBytes record) of
                Left failure -> pure (Left failure)
                Right generation -> write session key (ExpectVersion (protectedRecordVersion record)) (generation + 1)
  where
    write session key expectation generation =
        fmap (const generation)
            <$> compareAndSwapProtectedRecord session key expectation (TextEncoding.encodeUtf8 (Text.pack (show generation)))

-- | Publish a receipt in state @unknown@ before the acquisition is attempted.
publishReceipt :: ReceiptSite -> RoleResourceRequest -> IO (Either Text RecordVersion)
publishReceipt site@(ReceiptSite store _ _ _ _) request = case receiptKeyOf site request of
    Left failure -> pure (Left (protectedErrorMessage failure))
    Right key ->
        either (Left . protectedErrorMessage) Right
            <$> withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent (receiptBytesOf site "unknown" request ""))

{- | Move an acknowledged acquisition's receipt to @owned@. A store failure leaves the @unknown@ record in place,
which still names the acquisition for a successor, so the prior version is kept.
-}
ownReceipt :: ReceiptSite -> RoleResourceRequest -> RecordVersion -> IO RecordVersion
ownReceipt site@(ReceiptSite store _ _ _ _) request version = case receiptKeyOf site request of
    Left _ -> pure version
    Right key -> do
        moved <-
            withProtectedEntry store $ \session ->
                compareAndSwapProtectedRecord session key (ExpectVersion version) (receiptBytesOf site "owned" request "")
        pure (either (const version) id moved)

{- | Withdraw a receipt whose resource was released or provably never acquired. A refusal leaves the record, which
only over-reports what a successor must probe.
-}
forgetReceipt :: ReceiptSite -> RoleResourceRequest -> RecordVersion -> IO ()
forgetReceipt site@(ReceiptSite store _ _ _ _) request version = case receiptKeyOf site request of
    Left _ -> pure ()
    Right key ->
        void (withProtectedEntry store (\session -> compareAndDeleteProtectedRecord session key (ExpectVersion version)))

-- | Keep a receipt whose release failed, with the failure text, in the state it already had.
recordReleaseFailure :: ReceiptSite -> RoleReceipt -> Text -> IO ()
recordReleaseFailure site@(ReceiptSite store _ _ _ _) receipt detail = case receiptKeyOf site (receiptResource receipt) of
    Left _ -> pure ()
    Right key ->
        void $
            withProtectedEntry store $ \session ->
                compareAndSwapProtectedRecord
                    session
                    key
                    (ExpectVersion (receiptVersion receipt))
                    (receiptBytesOf site (case receiptState receipt of ReceiptOwned -> "owned"; ReceiptUnknown -> "unknown") (receiptResource receipt) detail)

planRequests ::
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    [RoleResourceRequest]
planRequests (RolePlan _ _ _ requests _ _) = requests

{- | The empty-rollback proof, available only where the engine can show nothing
was acquired.  It is private, so project code cannot manufacture it.
-}
noRoleResources ::
    RolePlan scope specDigest planId configId secretDigest frame revision instanceId ->
    VerifiedNoRoleResources scope planId frame instanceId
noRoleResources _ = VerifiedNoRoleResources

{- | 'mask' hands back a rank-2 @restore@; wrapping it keeps it polymorphic when
the phase functions pass it to one another.
-}
newtype Restore = Restore {unRestore :: forall value. IO value -> IO value}

-- | Force the outcome's detail text so a lazy failure inside it is caught by 'guarded'.
class ForceDetail outcome where
    forceDetail :: outcome -> IO outcome

forceText :: Text -> IO ()
forceText detail = void (evaluate (Text.length detail))

instance ForceDetail RolePrereqOutcome where
    forceDetail outcome =
        outcome <$ case outcome of
            PrereqSatisfied -> pure ()
            PrereqRefused detail -> forceText detail

instance ForceDetail RoleAcquireOutcome where
    forceDetail outcome =
        outcome <$ case outcome of
            Acquired -> pure ()
            AcquireFailed detail -> forceText detail
            AcquireUnknown detail -> forceText detail

instance ForceDetail RoleProbeOutcome where
    forceDetail outcome =
        outcome <$ case outcome of
            ProbeReadyNow -> pure ()
            ProbeNotReady detail -> forceText detail
            ProbeTerminal detail -> forceText detail

instance ForceDetail RoleServeOutcome where
    forceDetail outcome =
        outcome <$ case outcome of
            ServeCompleted -> pure ()
            ServeShutdown detail -> forceText detail
            ServeFailed detail -> forceText detail

instance ForceDetail RoleReleaseOutcome where
    forceDetail outcome =
        outcome <$ case outcome of
            Released -> pure ()
            ReleaseFailed detail -> forceText detail

exceptionText :: SomeException -> Text
exceptionText = Text.pack . displayException

-- ---------------------------------------------------------------------------
-- Failures

data RoleLifecycleError
    = RoleDraftInvalid Text
    | -- | the signed digest, then the one this binary's draft renders to
      RoleDraftDigestMismatch Text Text
    | RoleEffectUnsupported Text
    | -- | the service, then the declared effect its signed ceiling does not permit
      RoleEffectNotPermitted Text Text
    | RoleActivationRequestMismatch Text
    | RoleAdmissionAlreadyConsumed Text
    | RoleAdmissionStoreOriginMismatch Text
    | RoleAdmissionStoreFailure ProtectedError
    deriving (Eq, Show)

roleLifecycleErrorMessage :: RoleLifecycleError -> String
roleLifecycleErrorMessage failure = case failure of
    RoleDraftInvalid detail -> "role lifecycle: " <> Text.unpack detail
    RoleDraftDigestMismatch signed computed ->
        "role lifecycle: the manifest signs role plan "
            <> Text.unpack signed
            <> " but this binary's draft renders to "
            <> Text.unpack computed
    RoleEffectUnsupported value ->
        "role lifecycle: the signed effect ceiling names an unsupported effect: "
            <> Text.unpack value
    RoleEffectNotPermitted service effect ->
        "role lifecycle: service "
            <> Text.unpack service
            <> " declares the effect "
            <> Text.unpack effect
            <> ", which its signed ceiling does not permit"
    RoleActivationRequestMismatch detail ->
        "role lifecycle: activation/request mismatch: " <> Text.unpack detail
    RoleAdmissionAlreadyConsumed key ->
        "role lifecycle: lifecycle admission " <> Text.unpack key <> " is already consumed"
    RoleAdmissionStoreOriginMismatch detail -> "role lifecycle: " <> Text.unpack detail
    RoleAdmissionStoreFailure detail ->
        "role lifecycle: " <> Text.unpack (protectedErrorMessage detail)

-- ---------------------------------------------------------------------------
-- Helpers
