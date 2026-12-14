{-# LANGUAGE EmptyDataDecls #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | The authenticated cross-frame handoff transport (§ X, § EE, the operator-root-and-command-authority phase).

A parent frame that descends into a VM, container, or pod must give the child
its narrowed config. The mechanism this replaces was a shell writer: the parent
put the rendered payload on the lift's @stdin@ and overrode the container
entrypoint with @sh -c "cat > \<sibling\> && exec \<binary\> …"@. That delivers
bytes, but it authenticates nothing — whatever arrives on @stdin@ becomes the
child's config, and the child cannot tell a parent-rendered projection from
anything else that reached the same pipe.

The transport here is the authenticated peer:

* every handoff is bound to one exact 'HandoffBinding' — installed project,
  spec and config digests, payload kind, scope, plan revision, broker
  generation, parent→child frame edge, verb\/phase, and a commitment to the
  one-time token. Bindings are rendered with length-prefixed fields, so two
  different bindings cannot render to the same bytes;
* the **root** invocation owns the long-lived, independently installed project
  signing identity ('RootBroker'). Immediate parents get only a keyless
  'BrokerRelay': they can carry an offer and relay a grant request, and they
  cannot sign, delegate, or mint one themselves;
* the child's receiver mints a **fresh** 'HandoffChallenge' and the root signs
  over it, the exact framed token, the canonical binding, the signer identity,
  and the protocol domain\/version, so a recorded transcript cannot be replayed
  or spliced into another protocol;
* the offer's one-time token is consumed by a protected compare-and-swap at the
  root before the grant is issued. Child verification is deliberately
  stateless: a child store can never become the authority for a root token;
* verification recomputes the config digest from the bytes **actually
  received**, and takes the verification key as a separate installed input. A
  key carried in the envelope is never consulted.

Nothing here reads or writes @argv@ or the environment, and no value in this
module is representable in Dhall.
-}
module HostBootstrap.Handoff (
    -- * Length-delimited framing
    frameWire,
    unframeWire,
    takeHandoffFrame,
    maxWireBytes,
    handoffProtocolVersion,

    -- * The exact binding a handoff authenticates
    HandoffScope,
    productionHandoffScope,
    harnessHandoffScope,
    withAbandonedHarnessDestroyBrokerKernel,
    withProductionMigrationReverseBrokerKernel,
    handoffScopeProject,
    handoffScopeTag,
    productionScopeTag,
    harnessScopeTagFor,
    stableScopeFromHandoffScope,
    handoffScopeFromStableScope,

    -- * Root-authenticated project scope
    AuthenticatedRootScope,
    renderAuthenticatedRootScope,
    harnessScopeCapsuleRun,
    signAuthenticatedRootScopeKernel,
    withAuthenticatedRootScopeFromWire,
    HandoffPayloadKind (..),
    HandoffBindingInput (..),
    renderHandoffBindingInput,
    handoffBindingInputFromWire,
    HandoffBinding,
    mkHandoffBinding,
    handoffInstalledProject,
    handoffSpecDigest,
    handoffPayloadKind,
    handoffScope,
    handoffStoreIdentity,
    handoffPlanRevision,
    handoffParentLineage,
    handoffBrokerGeneration,
    handoffParentFrame,
    handoffChildFrame,
    handoffChildConfigDigest,
    handoffVerb,
    handoffPhase,
    handoffTokenCommitment,
    renderHandoffBinding,
    withHandoffBindingFromWire,
    childConfigDigest,

    -- * Root-signed payload and child-config identity
    RootedPayloadBinding,
    rootedPayloadDigest,
    rootedChildConfigDigest,
    renderRootedPayloadBinding,
    signRootedPayloadBindingKernel,
    withVerifiedRootedPayloadBinding,

    -- * Canonical recovery child package
    RecoveryChildPackage,
    renderRecoveryChildPackage,
    signRecoveryChildPackageBindingKernel,
    withVerifiedRecoveryChildPackage,

    -- * Rooted lifecycle response authentication
    RootedLifecycleResponse,
    renderRootedLifecycleResponse,
    signRootedLifecycleResponseKernel,
    withVerifiedRootedLifecycleResponse,

    -- * Canonical provider dependency wire
    providerDependencyPackageFields,
    providerDependencyPackageFromFields,
    providerDependencyPackagesFields,
    providerDependencyPackagesFromFields,
    providerDependencyProbeRequestFields,
    providerDependencyProbeRequestFromFields,
    providerDependencyProbeResponseFields,
    providerDependencyProbeRefusalFields,
    providerDependencyProbeResponseFromFields,
    withAuthenticatedProviderDependencyProbeRequest,
    withProviderDependencyReprobeKernel,
    withProviderDependencyReprobeKernelWithin,
    providerProbeMicros,
    consumeProviderProbeNonce,

    -- * Recovery-wire projection
    RecoveryHandoff,
    RecoveryProjectionBindingInput,
    requestedRecoveryPlanDigest,
    requestedRecoveryParentFrame,
    requestedRecoveryChildFrame,
    withRecoveryProjectionBindingInput,
    RecoveryProjectionBinding,
    mkRecoveryProjectionBinding,
    mkRecoveryProjectionBindingFromRoute,
    renderRecoveryProjectionBinding,
    recoveryProjectionBindingFromWire,
    recoveryRequestFields,
    recoveryRequestFromFields,
    RecoveryWireGrant,
    recoveryWireGrantSignature,
    recoveryWireGrantFromSignature,
    recoveryResponseFields,
    recoveryResponseFromFields,
    signRecoveryWireKernel,
    signFailedUpRecoveryWireKernel,
    VerifiedRecoveryWire,
    verifiedRecoveryWireBytes,
    withVerifiedRecoveryWire,
    VerifiedRecoveryHandoff,
    withVerifiedRecoveryHandoff,
    recoveryWireDigest,

    -- * Independently installed project identity
    ProjectSigningKey,
    projectSigningKeyFromBytes,
    installedProjectSigningKey,
    projectSigningVerificationKey,
    ProjectVerificationKey,
    installedVerificationKey,
    verificationKeyBytes,
    verificationKeyDigest,

    -- * The root broker and its keyless relay
    RootBroker,
    withRootBroker,
    rootBrokerVerificationKey,
    BrokerRoute,
    rootBrokerRoute,
    verifiedHandoffRoute,
    brokerRouteVerificationKeyDigest,
    brokerRouteCurrentFrame,
    BrokerRelay,
    brokerRelay,
    brokerRelayFromRouteWire,
    relayBinding,
    registerHandoffEdge,
    registerAdmittedHandoffEdge,
    registerRecoverableAdmittedHandoffEdgeKernel,
    registerFailedUpRecoverableHandoffEdgeKernel,

    -- * Offer, challenge, grant
    HandoffToken,
    freshHandoffToken,
    handoffTokenBytes,
    handoffTokenFromBytes,
    HandoffOffer,
    mkHandoffOffer,
    handoffOfferWire,
    handoffOfferFrames,
    handoffOfferBinding,
    HandoffChallenge,
    freshChallenge,
    challengeBytes,
    handoffChallengeFromBytes,
    HandoffGrant,
    grantSignature,
    handoffGrantFromSignature,
    grantHandoff,

    -- * Verified results
    VerifiedHandoff,
    verifiedHandoffBinding,
    verifiedHandoffPayload,
    verifyHandoff,
    AuthenticatedConfigPayload,
    verifiedConfigPayload,
    authenticatedConfigDigest,
    authenticatedConfigBytes,

    -- * Lifecycle completion wire
    renderLifecycleObservations,
    lifecycleObservationsFromWire,
    renderForwardCompletedLifecycleReport,
    renderForwardRefusedLifecycleReport,
    renderForwardFailedLifecycleReport,
    renderForwardFailedLifecycleReportWithObservations,
    renderReverseCompletedLifecycleReport,
    renderRecoveredFrameCompletedReportKernel,
    renderReverseRefusedLifecycleReport,
    renderReverseFailedLifecycleReport,
    eliminateLifecycleReport,
    renderLifecycleAcknowledgement,
    verifyLifecycleAcknowledgement,
    publishLifecycleReportKernel,
    receiveLifecycleAcknowledgementKernel,
    prepareLifecycleAcknowledgementKernel,
    adoptLifecycleAcknowledgementKernel,
    rehydrateAdoptedLifecycleReportKernel,

    -- * Failures
    HandoffError (..),
    handoffErrorMessage,
) where

import Control.Concurrent.MVar (MVar, modifyMVar, modifyMVar_, newMVar)
import Control.Exception (IOException, evaluate, finally, try)
import Crypto.Error (CryptoFailable (CryptoFailed, CryptoPassed))
import qualified Crypto.PubKey.Ed25519 as Ed25519
import Crypto.Random (getRandomBytes)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteArray (convert)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64, Word8)
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    ProjectVerb,
    RootInvocationAuthority,
    VerbDestroy,
    VerbUp,
    brokerEpochWord,
    installedProjectName,
    projectVerbName,
    rootAuthorityEpoch,
    rootAuthorityProjectName,
    rootAuthorityVerb,
 )
import HostBootstrap.Authority.Kernel (rootAuthorityStoreIdentity)
import HostBootstrap.Config.Vocab (
    Harness,
    HarnessAuthority,
    Production,
    harnessRunName,
 )
import HostBootstrap.Digest (frameWire, sha256Hex)
import HostBootstrap.Handoff.Internal (
    AbandonedHarnessHandoffScope (AbandonedHarnessHandoffScope),
    ProductionMigrationHandoffScope (ProductionMigrationHandoffScope),
    RecoveryExactReadback (..),
    RecoverySigningKernel,
    RecoveryTokenReadback (..),
    RegisteredEdgeRereadResult (..),
    classifyRecoveryExactReadback,
    classifyRecoveryTokenReadback,
    classifyRegisteredEdgeReread,
    consumeRecoverySigningKernel,
    consumeRootedLifecycleResponseSigningKernel,
 )
import HostBootstrap.Handoff.Recovery (RecoveryChildPackage)
import qualified HostBootstrap.Handoff.Recovery as Recovery
import HostBootstrap.Handoff.Rooted (RootedLifecycleResponse, RootedPayloadBinding)
import qualified HostBootstrap.Handoff.Rooted as Rooted
import qualified HostBootstrap.Lifecycle.Dependency.Internal as Dependency
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    protectedErrorMessage,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordKeyText,
    recordVersionWord,
    withProtectedEntry,
 )
import System.Directory (doesFileExist)
import System.Timeout (timeout)

-- ---------------------------------------------------------------------------
-- Framing

{- | The largest wire a receiver will accept. A declared length beyond this is
refused before any allocation, so a hostile length prefix cannot ask the
receiver to reserve an arbitrary buffer.
-}
maxWireBytes :: Word64
maxWireBytes = 8 * 1024 * 1024

-- | The protocol version included in every grant signature.
handoffProtocolVersion :: Word64
handoffProtocolVersion = 1

handoffGrantDomain :: ByteString
handoffGrantDomain = "hostbootstrap/handoff-grant"

{- | Read exactly one framed payload, and require the frame to be the whole
input. Truncation, a short header, trailing bytes after the declared length, and
an oversized declared length are each a distinct refusal rather than a partial
read.
-}
unframeWire :: ByteString -> Either HandoffError ByteString
unframeWire raw
    | ByteString.length raw < 8 =
        Left (HandoffWireTruncated 8 (ByteString.length raw))
    | declared > maxWireBytes =
        Left (HandoffWireTooLarge declared maxWireBytes)
    | fromIntegral (ByteString.length body) < declared =
        Left (HandoffWireTruncated (fromIntegral declared) (ByteString.length body))
    | not (ByteString.null trailing) =
        Left (HandoffWireTrailingBytes (ByteString.length trailing))
    | otherwise = Right payload
  where
    (header, body) = ByteString.splitAt 8 raw
    declared = bigEndianWord64 (ByteString.unpack header)
    (payload, trailing) = ByteString.splitAt (fromIntegral declared) body

word64BigEndian :: Word64 -> [Word8]
word64BigEndian value =
    [fromIntegral ((value `shiftR` shift) .&. 0xff) | shift <- [56, 48, 40, 32, 24, 16, 8, 0]]

bigEndianWord64 :: [Word8] -> Word64
bigEndianWord64 = foldl (\acc byte -> (acc `shiftL` 8) .|. fromIntegral byte) 0

-- ---------------------------------------------------------------------------
-- Lifecycle completion wire

renderLifecycleObservations :: [(Text, Text, Text)] -> Either HandoffError ByteString
renderLifecycleObservations rows = do
    validateLifecycleRows rows
    bounded "lifecycle observations" wire
    pure wire
  where
    wire =
        ByteString.concat
            ( [frameWire "hostbootstrap/lifecycle-observations", lifecycleWord 1, lifecycleWord (fromIntegral (length rows))]
                ++ concatMap (\(key, status, detail) -> map lifecycleText [key, status, detail]) rows
            )

lifecycleObservationsFromWire :: ByteString -> Either HandoffError [(Text, Text, Text)]
lifecycleObservationsFromWire raw = do
    bounded "lifecycle observations" raw
    (domain, afterDomain) <- takeFrame raw
    (version, afterVersion) <- takeFrame afterDomain
    (countBytes, body) <- takeFrame afterVersion
    requireLifecycle
        (domain == "hostbootstrap/lifecycle-observations" && version == lifecycleWordBytes 1)
        "the lifecycle observations domain or version differs"
    count <- lifecycleCount countBytes
    rows <- takeRows count body []
    validateLifecycleRows rows
    canonical <- renderLifecycleObservations rows
    requireLifecycle (canonical == raw) "lifecycle observations are not canonical"
    pure rows
  where
    takeRows 0 trailing rows = requireLifecycle (ByteString.null trailing) "lifecycle observations have trailing bytes" >> pure (reverse rows)
    takeRows remaining bytes rows = do
        (keyBytes, afterKey) <- takeFrame bytes
        (statusBytes, afterStatus) <- takeFrame afterKey
        (detailBytes, afterDetail) <- takeFrame afterStatus
        key <- lifecycleTextFromWire "observation key" keyBytes
        status <- lifecycleTextFromWire "observation status" statusBytes
        detail <- lifecycleTextFromWire "observation detail" detailBytes
        takeRows (remaining - 1) afterDetail ((key, status, detail) : rows)

validateLifecycleRows :: [(Text, Text, Text)] -> Either HandoffError ()
validateLifecycleRows = go Set.empty
  where
    go _ [] = Right ()
    go seen ((key, status, detail) : rest) = do
        requireLifecycle (not (Text.null key)) "a lifecycle observation key is empty"
        requireLifecycle (Set.notMember key seen) "lifecycle observation keys contain a duplicate"
        case status of
            "succeeded" -> requireLifecycle (detail == "none") "a succeeded observation must carry detail none"
            "released" -> requireLifecycle (detail == "none") "a released observation must carry detail none"
            "foreign-retained" -> nonemptyDetail
            "refused" -> nonemptyDetail
            "failed" -> nonemptyDetail
            _ -> requireLifecycle False "a lifecycle observation status is unknown"
        go (Set.insert key seen) rest
      where
        nonemptyDetail =
            requireLifecycle
                (not (Text.null detail) && detail /= "none")
                "a non-released observation requires non-none detail"

renderForwardCompletedLifecycleReport :: ByteString -> Either HandoffError ByteString
renderForwardCompletedLifecycleReport origin = do
    (binding, _) <- completedOrigin "forward" origin
    emptyRows >>= renderLifecycleReport "forward" "completed" binding origin "none"

renderForwardRefusedLifecycleReport :: ByteString -> Text -> Either HandoffError ByteString
renderForwardRefusedLifecycleReport binding detail = emptyRows >>= renderLifecycleReport "forward" "refused" binding (nonterminalOrigin "forward" "refused" binding) detail

renderForwardFailedLifecycleReport :: ByteString -> Text -> Either HandoffError ByteString
renderForwardFailedLifecycleReport binding detail = emptyRows >>= renderLifecycleReport "forward" "failed" binding (nonterminalOrigin "forward" "failed" binding) detail

renderForwardFailedLifecycleReportWithObservations ::
    ByteString ->
    [(Text, Text, Text)] ->
    Text ->
    Either HandoffError ByteString
renderForwardFailedLifecycleReportWithObservations binding rows detail =
    renderLifecycleObservations rows
        >>= renderLifecycleReport "forward" "failed" binding (nonterminalOrigin "forward" "failed" binding) detail

renderReverseCompletedLifecycleReport :: ByteString -> ByteString -> Either HandoffError ByteString
renderReverseCompletedLifecycleReport origin observations = do
    (binding, _) <- completedOrigin "reverse" origin
    renderLifecycleReport "reverse" "completed" binding origin "none" observations

-- | Report the completed batch for its exact authorized offer and attachment.
renderRecoveredFrameCompletedReportKernel ::
    HandoffOffer scope brokerGeneration ->
    Text ->
    [Text] ->
    Either HandoffError ByteString
renderRecoveredFrameCompletedReportKernel offer attached operations = do
    let origin = ByteString.concat (map frameWire [recoveredFrameReportDomain, "1", renderHandoffBinding (handoffOfferBinding offer), TextEncoding.encodeUtf8 attached])
    observations <- renderLifecycleObservations [(operation, "released", "none") | operation <- operations]
    renderReverseCompletedLifecycleReport origin observations

recoveredFrameReportDomain :: ByteString
recoveredFrameReportDomain = "hostbootstrap/recovered-frame-terminal-origin"

renderReverseRefusedLifecycleReport :: ByteString -> ByteString -> Text -> Either HandoffError ByteString
renderReverseRefusedLifecycleReport binding observations detail =
    renderLifecycleReport "reverse" "refused" binding (nonterminalOrigin "reverse" "refused" binding) detail observations

renderReverseFailedLifecycleReport :: ByteString -> ByteString -> Text -> Either HandoffError ByteString
renderReverseFailedLifecycleReport binding observations detail =
    renderLifecycleReport "reverse" "failed" binding (nonterminalOrigin "reverse" "failed" binding) detail observations

renderLifecycleReport :: Text -> Text -> ByteString -> ByteString -> Text -> ByteString -> Either HandoffError ByteString
renderLifecycleReport branch status binding origin detail observations = do
    rows <- lifecycleObservationsFromWire observations
    requireLifecycle (not (ByteString.null binding)) "a lifecycle report binding is empty"
    requireLifecycle (not (ByteString.null origin)) "a lifecycle report origin is empty"
    _ <- bindingVerb branch binding
    validateLifecycleBranch branch status binding origin rows detail
    bounded "lifecycle report" wire
    pure wire
  where
    wire =
        ByteString.concat
            [ frameWire "hostbootstrap/lifecycle-report"
            , lifecycleWord 1
            , lifecycleText branch
            , lifecycleText status
            , frameWire binding
            , frameWire origin
            , frameWire observations
            , lifecycleText detail
            ]

validateLifecycleBranch :: Text -> Text -> ByteString -> ByteString -> [(Text, Text, Text)] -> Text -> Either HandoffError ()
validateLifecycleBranch branch status binding origin rows detail = do
    case (branch, status) of
        ("forward", "completed") -> noRows >> validCompletedOrigin >> completed
        ("forward", "refused") -> noRows >> nonterminal
        ("forward", "failed") -> forwardFailureRows >> nonterminal
        ("reverse", "completed") -> requireLifecycle (not (null rows) && noFailed) "reverse completion requires non-failed observations" >> validCompletedOrigin >> completed
        ("reverse", "refused") -> requireLifecycle noFailed "reverse refusal cannot carry failed observations" >> nonterminal
        ("reverse", "failed") -> reverseFailureRows >> nonterminal
        _ -> requireLifecycle False "a lifecycle report branch/status pair is illegal"
  where
    noRows = requireLifecycle (null rows) "a forward lifecycle report cannot carry observations"
    forwardFailureRows =
        requireLifecycle
            ( (null rows || any (\(_, rowStatus, _) -> rowStatus == "failed") rows)
                && all (\(_, rowStatus, _) -> rowStatus `elem` ["succeeded", "failed"]) rows
            )
            "a forward failed report with observations requires a failed row"
    noFailed = all (\(_, rowStatus, _) -> rowStatus `notElem` ["failed", "succeeded"]) rows
    -- A reverse child reports teardown outcomes only; "succeeded" is a forward-completion status.
    reverseFailureRows =
        requireLifecycle
            (all (\(_, rowStatus, _) -> rowStatus `elem` ["released", "foreign-retained", "refused", "failed"]) rows)
            "a reverse failed report carries a non-teardown observation status"
    validCompletedOrigin = do
        (originBinding, _) <- completedOrigin branch origin
        requireLifecycle (originBinding == binding) "the terminal origin carries another binding"
    completed = requireLifecycle (detail == "none") "a completed lifecycle report must carry detail none"
    nonterminal = do
        requireLifecycle (not (Text.null detail) && detail /= "none") "a non-completed lifecycle report requires non-none detail"
        requireLifecycle (origin == nonterminalOrigin branch status binding) "a non-completed lifecycle origin is not canonical"

completedOrigin :: Text -> ByteString -> Either HandoffError (ByteString, Text)
completedOrigin branch raw
    | branch == "forward" = forwardOrigin raw
    | branch == "reverse", frameWire recoveredFrameReportDomain `ByteString.isPrefixOf` raw = recoveredFrameOrigin raw
    | branch == "reverse" = reverseOrigin raw
    | otherwise = Left (HandoffBindingMismatch "a terminal lifecycle origin has an unknown branch")

forwardOrigin :: ByteString -> Either HandoffError (ByteString, Text)
forwardOrigin raw = do
    bounded "forward terminal origin" raw
    fields <- takeExactFrames 9 raw
    case fields of
        [domain, binding, invocationBytes, acquisition, executeVersion, teardownVersion, verbBytes, executePhase, teardownPhase] -> do
            invocation <- lifecycleTextFromWire "forward invocation" invocationBytes
            verb <- lifecycleTextFromWire "forward verb" verbBytes
            requireLifecycle (domain == "forward-terminal-origin-v1") "the forward terminal origin domain differs"
            requireLifecycle (not (Text.null invocation)) "the forward terminal invocation is empty"
            versions <- traverse (canonicalPositive "forward terminal version") [acquisition, executeVersion, teardownVersion]
            requireLifecycle (versions == [1, 2, 3]) "the forward terminal record versions are not 1/2/3"
            requireLifecycle
                (verb == "up" && executePhase == "execute" && teardownPhase == "teardown")
                "the forward terminal verb or phase differs"
            signedVerb <- bindingVerb "forward" binding
            requireLifecycle (signedVerb == verb) "the forward terminal binding verb differs"
            pure (binding, verb)
        _ -> Left (HandoffBindingMismatch "the forward terminal origin field count differs")

reverseOrigin :: ByteString -> Either HandoffError (ByteString, Text)
reverseOrigin raw = do
    bounded "reverse terminal origin" raw
    fields <- takeExactFrames 16 raw
    case fields of
        [domain, version, binding, snapshotBytes, planDigestBytes, invocationBytes, acquisition, cursorVersion, frameBytes, broker, verbBytes, commandVerbBytes, phaseBytes, teardownFrameBytes, teardownVerbBytes, adapterBytes] -> do
            coordinates <-
                traverse
                    (uncurry lifecycleTextFromWire)
                    [ ("reverse snapshot", snapshotBytes)
                    , ("reverse digest binding", planDigestBytes)
                    , ("reverse invocation", invocationBytes)
                    , ("reverse frame", frameBytes)
                    , ("reverse verb", verbBytes)
                    , ("reverse command verb", commandVerbBytes)
                    , ("reverse phase", phaseBytes)
                    , ("reverse teardown frame", teardownFrameBytes)
                    , ("reverse teardown verb", teardownVerbBytes)
                    , ("reverse adapter digest", adapterBytes)
                    ]
            case coordinates of
                [snapshot, digest, invocation, frame, verb, commandVerb, phase, teardownFrame, teardownVerb, adapter] -> do
                    requireLifecycle
                        (domain == "child-recovery-terminal-origin-v1" && version == "1")
                        "the reverse terminal origin domain or version differs"
                    requireLifecycle (all (not . Text.null) [snapshot, invocation, frame]) "a reverse terminal coordinate is empty"
                    versions <- traverse (canonicalPositive "reverse terminal version") [acquisition, cursorVersion]
                    requireLifecycle
                        (versions == if verb == "up" then [1, 2] else [1, 3])
                        "the reverse terminal record versions differ from the lifecycle branch"
                    brokerGeneration <- canonicalPositive "reverse terminal broker generation" broker
                    requireLifecycle (snapshot == digest && frame == teardownFrame) "the reverse terminal plan or frame copies differ"
                    requireLifecycle
                        (verb == commandVerb && verb == teardownVerb && verb `elem` ["up", "down", "destroy"])
                        "the reverse terminal verb copies differ"
                    requireLifecycle
                        (phase == if verb == "up" then "execute" else "teardown")
                        "the reverse terminal phase differs"
                    requireLifecycle (Text.length adapter == 64 && Text.all lowerHex adapter) "the reverse adapter digest is not canonical"
                    signed <- validatedLifecycleBinding "reverse" binding
                    requireLifecycle
                        ( snapshot == handoffPlanRevision signed
                            && frame == handoffChildFrame signed
                            && brokerGeneration == handoffBrokerGeneration signed
                            && verb == handoffVerb signed
                            && adapter == handoffChildConfigDigest signed
                        )
                        "the reverse terminal origin differs from its binding"
                    pure (binding, verb)
                _ -> Left (HandoffBindingMismatch "the reverse terminal origin coordinate count differs")
        _ -> Left (HandoffBindingMismatch "the reverse terminal origin field count differs")
  where
    lowerHex character = ('0' <= character && character <= '9') || ('a' <= character && character <= 'f')

recoveredFrameOrigin :: ByteString -> Either HandoffError (ByteString, Text)
recoveredFrameOrigin raw = do
    bounded "recovered frame terminal origin" raw
    fields <- takeExactFrames 4 raw
    case fields of
        [domain, "1", binding, encodedAttachment] | domain == recoveredFrameReportDomain -> do
            opened <- validatedLifecycleBinding "reverse" binding
            attachment <- lifecycleTextFromWire "recovered frame terminal attachment" encodedAttachment
            let validPart part = Text.length part == 64 && Text.all (\c -> ('0' <= c && c <= '9') || ('a' <= c && c <= 'f')) part
            case handoffPayloadKind opened of
                RecoveredFrameAdapterWire -> do
                    requireLifecycle (handoffVerb opened == "destroy") "the recovered frame report does not bind Harness Destroy"
                    run <-
                        maybe (Left (HandoffBindingMismatch "the recovered frame report does not name a Harness run")) Right $
                            Text.stripPrefix (harnessScopeTagFor "") (handoffScope opened)
                    validateAuthenticatedRootScopeKindRun "harness" run
                ProductionMigrationFrameWire ->
                    requireLifecycle
                        (handoffScope opened == productionScopeTag && handoffVerb opened `elem` ["down", "destroy"])
                        "the recovered frame report does not bind Production Down or Destroy"
                _ -> Left (HandoffBindingMismatch "the recovered frame report requires a recovered frame binding")
            case Text.splitOn "-" attachment of
                [token, nonceDigest] | validPart token && validPart nonceDigest -> Right (binding, handoffVerb opened)
                _ -> Left (HandoffBindingMismatch "the recovered frame report attachment is not canonical")
        _ -> Left (HandoffBindingMismatch "the recovered frame terminal origin is not canonical")

bindingVerb :: Text -> ByteString -> Either HandoffError Text
bindingVerb branch raw = handoffVerb <$> validatedLifecycleBinding branch raw

validatedLifecycleBinding :: Text -> ByteString -> Either HandoffError (HandoffBinding scope brokerGeneration)
validatedLifecycleBinding branch raw = do
    binding <- decodeHandoffBinding raw
    requireLifecycle (renderHandoffBinding binding == raw) "the lifecycle report binding is not canonical"
    requireLifecycle (not (Text.null (handoffTokenCommitment binding))) "the lifecycle report token commitment is empty"
    case branch of
        "forward" -> do
            requireLifecycle (handoffPayloadKind binding == NarrowedProjectConfig) "a forward lifecycle binding has the wrong kind"
            requireLifecycle
                (handoffVerb binding == "up" && handoffPhase binding == "execute")
                "a forward lifecycle binding has the wrong verb or phase"
        "reverse" -> do
            requireLifecycle (isRecoveryPayloadKind (handoffPayloadKind binding)) "a reverse lifecycle binding has the wrong kind"
            requireLifecycle
                (handoffVerb binding `elem` ["up", "down", "destroy"] && handoffPhase binding == "teardown")
                "a reverse lifecycle binding has the wrong verb or phase"
        _ -> requireLifecycle False "a lifecycle report branch is unknown"
    pure binding

canonicalPositive :: Text -> ByteString -> Either HandoffError Word64
canonicalPositive field bytes = do
    value <- lifecycleTextFromWire field bytes
    requireLifecycle (Text.length value <= 20) (field <> " is too large")
    case reads (Text.unpack value) of
        [(word, "")] | word > (0 :: Word64), Text.pack (show word) == value -> Right word
        _ -> Left (HandoffBindingMismatch (field <> " is not a canonical positive word"))

eliminateLifecycleReport ::
    ByteString ->
    (ByteString -> ByteString -> ByteString -> Text -> Text -> result) ->
    (ByteString -> ByteString -> ByteString -> Text -> Text -> result) ->
    (ByteString -> ByteString -> ByteString -> Text -> Text -> result) ->
    (ByteString -> ByteString -> ByteString -> Text -> Text -> result) ->
    (ByteString -> ByteString -> ByteString -> Text -> Text -> result) ->
    (ByteString -> ByteString -> ByteString -> Text -> Text -> result) ->
    Either HandoffError result
eliminateLifecycleReport raw forwardCompleted forwardRefused forwardFailed reverseCompleted reverseRefused reverseFailed = do
    bounded "lifecycle report" raw
    fields <- takeExactFrames 8 raw
    case fields of
        [domain, version, branchBytes, statusBytes, binding, origin, observations, detailBytes] -> do
            branch <- lifecycleTextFromWire "report branch" branchBytes
            status <- lifecycleTextFromWire "report status" statusBytes
            detail <- lifecycleTextFromWire "report detail" detailBytes
            requireLifecycle
                (domain == "hostbootstrap/lifecycle-report" && version == lifecycleWordBytes 1)
                "the lifecycle report domain or version differs"
            canonical <- renderLifecycleReport branch status binding origin detail observations
            requireLifecycle (canonical == raw) "the lifecycle report is not canonical"
            verb <- bindingVerb branch binding
            case (branch, status) of
                ("forward", "completed") -> pure (forwardCompleted binding origin observations detail verb)
                ("forward", "refused") -> pure (forwardRefused binding origin observations detail verb)
                ("forward", "failed") -> pure (forwardFailed binding origin observations detail verb)
                ("reverse", "completed") -> pure (reverseCompleted binding origin observations detail verb)
                ("reverse", "refused") -> pure (reverseRefused binding origin observations detail verb)
                ("reverse", "failed") -> pure (reverseFailed binding origin observations detail verb)
                _ -> requireLifecycle False "a lifecycle report branch/status pair is illegal" >> pure (forwardFailed binding origin observations detail verb)
        _ -> Left (HandoffBindingMismatch "the lifecycle report field count differs")

renderLifecycleAcknowledgement :: ByteString -> Either HandoffError ByteString
renderLifecycleAcknowledgement report = do
    validateLifecycleReport report
    bounded "lifecycle acknowledgement" acknowledgement
    pure acknowledgement
  where
    acknowledgement =
        ByteString.concat
            [ frameWire "hostbootstrap/lifecycle-acknowledgement"
            , lifecycleWord 1
            , lifecycleText (recoveryWireDigest report)
            ]

verifyLifecycleAcknowledgement :: ByteString -> ByteString -> Either HandoffError ()
verifyLifecycleAcknowledgement report observed = do
    expected <- renderLifecycleAcknowledgement report
    bounded "lifecycle acknowledgement" observed
    fields <- takeExactFrames 3 observed
    case fields of
        [domain, version, digest] -> do
            requireLifecycle (domain == "hostbootstrap/lifecycle-acknowledgement") "the lifecycle acknowledgement domain differs"
            requireLifecycle (version == lifecycleWordBytes 1) "the lifecycle acknowledgement version differs"
            requireLifecycle (digest == TextEncoding.encodeUtf8 (recoveryWireDigest report)) "the lifecycle acknowledgement names another report"
            requireLifecycle (observed == expected) "the lifecycle acknowledgement is not canonical"
        _ -> Left (HandoffBindingMismatch "the lifecycle acknowledgement field count differs")

-- ---------------------------------------------------------------------------
-- Durable lifecycle acknowledgement

{- | Publish one exact child report before it is sent.

The hidden admission is consumed before the store or report is inspected.  An
exact Published retry converges, as does a retry after that same report has
already reached Received; no other row can be repaired or replaced here.
-}
publishLifecycleReportKernel ::
    RecoverySigningKernel ->
    ProtectedStore ->
    ByteString ->
    IO (Either HandoffError ())
{-# OPAQUE publishLifecycleReportKernel #-}
publishLifecycleReportKernel kernel =
    case consumeRecoverySigningKernel kernel () of
        () -> \store report -> case lifecycleChildMaterial store report of
            Left failure -> pure (Left failure)
            Right (key, published, received) -> inLifecycleEntry store $ \session -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (HandoffStoreFailure failure))
                    Right Nothing -> publishChildRow session key published received
                    Right (Just record)
                        | exactLifecycleRow 1 published record || exactLifecycleRow 2 received record ->
                            pure (Right ())
                        | otherwise -> pure lifecycleRowConflict

-- | Record the exact acknowledgement returned for one published child report.
receiveLifecycleAcknowledgementKernel ::
    RecoverySigningKernel ->
    ProtectedStore ->
    ByteString ->
    ByteString ->
    IO (Either HandoffError ())
{-# OPAQUE receiveLifecycleAcknowledgementKernel #-}
receiveLifecycleAcknowledgementKernel kernel =
    case consumeRecoverySigningKernel kernel () of
        () -> \store report acknowledgement ->
            case verifyLifecycleAcknowledgement report acknowledgement
                >> lifecycleChildMaterial store report of
                Left failure -> pure (Left failure)
                Right (key, published, received) -> inLifecycleEntry store $ \session -> do
                    observed <- readProtectedRecord session key
                    case observed of
                        Left failure -> pure (Left (HandoffStoreFailure failure))
                        Right (Just record)
                            | exactLifecycleRow 2 received record -> pure (Right ())
                            | exactLifecycleRow 1 published record ->
                                do
                                    written <-
                                        writeLifecycleRow
                                            session
                                            key
                                            (ExpectVersion (protectedRecordVersion record))
                                            2
                                            received
                                    pure (() <$ written)
                            | otherwise -> pure lifecycleRowConflict
                        Right Nothing -> pure lifecycleRowConflict

{- | Prepare the root-owned acknowledgement row under the broker lifetime.

Both continuations are fixed-unit and run after the protected entry and broker
lifetime guard unlock.  An invocation admitted while the broker was live may
therefore finish its response and synchronously enter adoption; an already
expired broker refuses before either continuation.
The first is selected for an exact v2 Acknowledged row; the second for an exact
v3 Adopted retry.  Relay uses that closed distinction to render the first
stage of the routed acknowledgement protocol without exposing a durable row.
-}
prepareLifecycleAcknowledgementKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    HandoffChallenge ->
    ByteString ->
    ByteString ->
    (ByteString -> IO (Either rejection ())) ->
    (ByteString -> IO (Either rejection ())) ->
    IO (Either HandoffError (Either rejection ()))
{-# OPAQUE prepareLifecycleAcknowledgementKernel #-}
prepareLifecycleAcknowledgementKernel kernel =
    case consumeRecoverySigningKernel kernel () of
        () -> \broker offer challenge report acknowledgement pending alreadyAdopted -> do
            prepared <- withActiveRootBroker broker $ case lifecycleParentMaterial broker offer report acknowledgement of
                Left failure -> pure (Left failure)
                Right (key, reported, acknowledged, adopted) -> do
                    inLifecycleEntry (brokerProtectedStore broker) $ \session -> do
                        authenticated <- validateGrantedLifecycleOffer session broker offer challenge
                        case authenticated of
                            Left failure -> pure (Left failure)
                            Right () -> prepareParentRow session key reported acknowledged adopted
            case prepared of
                Left failure -> pure (Left failure)
                Right False -> Right <$> pending acknowledgement
                Right True -> Right <$> alreadyAdopted acknowledgement

{- | Adopt one prepared parent acknowledgement after Relay sent it.

Only the process that wins the v2→v3 compare-and-swap receives the first
continuation.  An exact v3 retry receives the replay continuation, allowing
Relay to answer the routed retry without running semantic completion twice.
Both continuations run after the broker lifetime guard releases.
-}
adoptLifecycleAcknowledgementKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    HandoffChallenge ->
    ByteString ->
    ByteString ->
    IO (Either rejection ()) ->
    IO (Either rejection ()) ->
    IO (Either HandoffError (Either rejection ()))
{-# OPAQUE adoptLifecycleAcknowledgementKernel #-}
adoptLifecycleAcknowledgementKernel kernel =
    case consumeRecoverySigningKernel kernel () of
        () -> \broker offer challenge report acknowledgement fresh replay -> do
            advanced <- withActiveRootBroker broker $ case lifecycleParentMaterial broker offer report acknowledgement of
                Left failure -> pure (Left failure)
                Right (key, _reported, acknowledged, adopted) -> do
                    inLifecycleEntry (brokerProtectedStore broker) $ \session -> do
                        authenticated <- validateGrantedLifecycleOffer session broker offer challenge
                        case authenticated of
                            Left failure -> pure (Left failure)
                            Right () -> adoptParentRow session key acknowledged adopted
            case advanced of
                Left failure -> pure (Left failure)
                Right True -> Right <$> fresh
                Right False -> Right <$> replay

{- | Read the report retained by an Adopted row for the same lifecycle edge.

Parent rows are scanned because an adopted report may carry a previous token
binding for that edge. Pre-adoption versions are ordinary misses; one canonical
version-three matching row yields its binding and report. Rows whose decoded
binding names another edge are skipped; duplicate matches, malformed matching
rows, and later matching versions refuse. A row whose binding cannot be decoded
is attributable to this edge only by its key: under this binding's own exact
key it refuses, and under any other key it cannot be this edge's current row and
is skipped, so an unrelated corrupt row no longer blocks recovery. No token,
offer, or acknowledgement is reopened.
-}
rehydrateAdoptedLifecycleReportKernel ::
    RecoverySigningKernel ->
    ProtectedStore ->
    ByteString ->
    IO (Either HandoffError (Maybe (ByteString, ByteString)))
{-# OPAQUE rehydrateAdoptedLifecycleReportKernel #-}
rehydrateAdoptedLifecycleReportKernel kernel =
    case consumeRecoverySigningKernel kernel () of
        () -> \store bindingBytes -> case (,) <$> parentMaterial store bindingBytes <*> lifecycleRecordKey "parent" bindingBytes of
            Left failure -> pure (Left failure)
            Right (expected, ownKey) -> inLifecycleEntry store $ \session -> do
                listed <- listProtectedRecords session
                case listed of
                    Left failure -> pure (Left (HandoffStoreFailure failure))
                    Right keys -> do
                        candidates <- traverse (candidate session expected ownKey) (filter isParentKey keys)
                        pure $ case sequence candidates of
                            Left failure -> Left failure
                            Right rows -> case [row | Just row <- rows] of
                                [] -> Right Nothing
                                [row] -> Right (Just row)
                                _ -> lifecycleRowConflict
  where
    parentMaterial store bindingBytes = do
        binding <- decodeHandoffBinding bindingBytes
        requireLifecycle
            (handoffStoreIdentity binding == protectedStoreIdentityText (protectedStoreIdentity store))
            "the adopted lifecycle binding names another protected store"
        pure binding

    isParentKey key = "lifecycle-parent." `Text.isPrefixOf` recordKeyText key

    candidate session expected ownKey key = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (HandoffStoreFailure failure)
            Right Nothing -> Right Nothing
            Right (Just record)
                | recordVersionWord (protectedRecordVersion record) < 3 -> Right Nothing
                | otherwise -> case storedEdgeBinding (protectedRecordBytes record) of
                    Nothing
                        | key == ownKey -> lifecycleRowConflict
                        | otherwise -> Right Nothing
                    Just (bindingBytes, binding) ->
                        if not (sameLifecycleEdge expected binding)
                            then Right Nothing
                            else do
                                requireLifecycle (recordVersionWord (protectedRecordVersion record) == 3) "the adopted lifecycle row version differs"
                                row <- adoptedReport (protectedRecordBytes record)
                                expectedKey <- lifecycleRecordKey "parent" bindingBytes
                                requireLifecycle (key == expectedKey) "the adopted lifecycle row key differs"
                                pure (Just row)

    -- The row's own binding, when its frames and binding decode.
    storedEdgeBinding raw = case takeExactFrames 7 raw of
        Right [_, _, _, _, storedBinding, _, _] -> case decodeHandoffBinding storedBinding of
            Right binding -> Just (storedBinding, binding)
            Left _ -> Nothing
        _ -> Nothing

    adoptedReport raw = do
        fields <- takeExactFrames 7 raw
        case fields of
            [domain, version, side, stage, storedBinding, report, acknowledgement] -> do
                requireLifecycle (domain == "hostbootstrap/lifecycle-durable") "the adopted lifecycle row domain differs"
                requireLifecycle (version == lifecycleWordBytes 1) "the adopted lifecycle row version differs"
                requireLifecycle (side == "parent") "the adopted lifecycle row side differs"
                requireLifecycle (stage == "adopted") "the adopted lifecycle row stage differs"
                verifyLifecycleAcknowledgement report acknowledgement
                expected <- lifecycleDurableRow "parent" "adopted" storedBinding report acknowledgement
                requireLifecycle (raw == expected) "the adopted lifecycle row is not canonical"
                pure (storedBinding, report)
            _ -> lifecycleRowConflict

    sameLifecycleEdge expected observed =
        and
            [ handoffInstalledProject expected == handoffInstalledProject observed
            , handoffSpecDigest expected == handoffSpecDigest observed
            , handoffPayloadKind expected == handoffPayloadKind observed
            , handoffScope expected == handoffScope observed
            , handoffStoreIdentity expected == handoffStoreIdentity observed
            , handoffPlanRevision expected == handoffPlanRevision observed
            , handoffParentLineage expected == handoffParentLineage observed
            , handoffBrokerGeneration expected == handoffBrokerGeneration observed
            , handoffParentFrame expected == handoffParentFrame observed
            , handoffChildFrame expected == handoffChildFrame observed
            , handoffChildConfigDigest expected == handoffChildConfigDigest observed
            , handoffVerb expected == handoffVerb observed
            , handoffPhase expected == handoffPhase observed
            ]

lifecycleChildMaterial ::
    ProtectedStore ->
    ByteString ->
    Either HandoffError (RecordKey, ByteString, ByteString)
lifecycleChildMaterial store report = do
    bindingBytes <- lifecycleReportBinding report
    binding <- decodeHandoffBinding bindingBytes
    requireLifecycle
        (handoffStoreIdentity binding == protectedStoreIdentityText (protectedStoreIdentity store))
        "the lifecycle report names a different protected store"
    key <- lifecycleRecordKey "child" bindingBytes
    published <- lifecycleDurableRow "child" "published" bindingBytes report ByteString.empty
    acknowledgement <- renderLifecycleAcknowledgement report
    received <- lifecycleDurableRow "child" "received" bindingBytes report acknowledgement
    pure (key, published, received)

lifecycleParentMaterial ::
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    ByteString ->
    ByteString ->
    Either HandoffError (RecordKey, ByteString, ByteString, ByteString)
lifecycleParentMaterial broker offer report acknowledgement = do
    bindingBytes <- lifecycleReportBinding report
    let binding = handoffOfferBinding offer
    _ <- brokerRelay broker binding
    requireLifecycle
        (bindingBytes == renderHandoffBinding binding)
        "the lifecycle report does not name the authenticated offer"
    requireLifecycle
        (handoffChildConfigDigest binding == childConfigDigest (offerPayload offer))
        "the lifecycle offer payload differs from its binding"
    requireLifecycle
        (handoffTokenCommitment binding == tokenCommitment (offerToken offer))
        "the lifecycle offer token differs from its binding"
    verifyLifecycleAcknowledgement report acknowledgement
    key <- lifecycleRecordKey "parent" bindingBytes
    reported <- lifecycleDurableRow "parent" "reported" bindingBytes report ByteString.empty
    acknowledged <- lifecycleDurableRow "parent" "acknowledged" bindingBytes report acknowledgement
    adopted <- lifecycleDurableRow "parent" "adopted" bindingBytes report acknowledgement
    pure (key, reported, acknowledged, adopted)

lifecycleReportBinding :: ByteString -> Either HandoffError ByteString
lifecycleReportBinding report = eliminateLifecycleReport report binding binding binding binding binding binding
  where
    binding raw _ _ _ _ = raw

lifecycleRecordKey :: Text -> ByteString -> Either HandoffError RecordKey
lifecycleRecordKey side binding =
    either
        (Left . HandoffStoreFailure)
        Right
        (mkRecordKey ("lifecycle-" <> side <> "." <> recoveryWireDigest binding))

lifecycleDurableRow :: Text -> Text -> ByteString -> ByteString -> ByteString -> Either HandoffError ByteString
lifecycleDurableRow side stage binding report acknowledgement = do
    bounded "lifecycle durable row" raw
    pure raw
  where
    raw =
        ByteString.concat
            [ frameWire "hostbootstrap/lifecycle-durable"
            , lifecycleWord 1
            , lifecycleText side
            , lifecycleText stage
            , frameWire binding
            , frameWire report
            , frameWire acknowledgement
            ]

validateGrantedLifecycleOffer ::
    ProtectedSession session ->
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    HandoffChallenge ->
    IO (Either HandoffError ())
validateGrantedLifecycleOffer session broker offer challenge =
    case mkRecordKey (tokenRecordKey binding) of
        Left failure -> pure (Left (HandoffStoreFailure failure))
        Right key -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (HandoffStoreFailure failure)
                Right (Just record)
                    | recordVersionWord (protectedRecordVersion record) == 2
                    , protectedRecordBytes record
                        == grantedEdgeRecord
                            (TextEncoding.encodeUtf8 (sha256Hex material)) ->
                        Right ()
                _ -> Left (HandoffBindingMismatch "the lifecycle offer is not an authenticated granted edge")
  where
    binding = handoffOfferBinding offer
    material =
        signedMaterial
            (rootBrokerVerificationKey broker)
            binding
            (tokenFrame (offerToken offer))
            challenge

prepareParentRow ::
    ProtectedSession session ->
    RecordKey ->
    ByteString ->
    ByteString ->
    ByteString ->
    IO (Either HandoffError Bool)
prepareParentRow session key reported acknowledged adopted = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (HandoffStoreFailure failure))
        Right Nothing -> do
            written <- compareAndSwapProtectedRecord session key ExpectAbsent reported
            latest <- readProtectedRecord session key
            case latest of
                Left failure -> pure (Left (HandoffStoreFailure failure))
                Right (Just record)
                    | exactLifecycleRow 1 reported record -> case written of
                        Right version | recordVersionWord version == 1 -> advance
                        Left _ -> advance
                        _ -> pure lifecycleRowConflict
                    | exactLifecycleRow 2 acknowledged record -> pure (Right False)
                    | exactLifecycleRow 3 adopted record -> pure (Right True)
                -- A rejected write that left no row is the store's failure, not a conflict.
                Right Nothing | Left writeFailure <- written -> pure (Left (HandoffStoreFailure writeFailure))
                _ -> pure lifecycleRowConflict
        Right (Just record)
            | exactLifecycleRow 1 reported record -> advance
            | exactLifecycleRow 2 acknowledged record -> pure (Right False)
            | exactLifecycleRow 3 adopted record -> pure (Right True)
            | otherwise -> pure lifecycleRowConflict
  where
    advance = do
        current <- readProtectedRecord session key
        case current of
            Left failure -> pure (Left (HandoffStoreFailure failure))
            Right (Just record)
                | exactLifecycleRow 1 reported record -> do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            key
                            (ExpectVersion (protectedRecordVersion record))
                            acknowledged
                    latest <- readProtectedRecord session key
                    pure $ case latest of
                        Left failure -> Left (HandoffStoreFailure failure)
                        Right (Just row)
                            | exactLifecycleRow 2 acknowledged row -> case written of
                                Right version | recordVersionWord version == 2 -> Right False
                                Left _ -> Right False
                                _ -> lifecycleRowConflict
                            | exactLifecycleRow 3 adopted row -> Right True
                            | exactLifecycleRow 1 reported row
                            , Left writeFailure <- written ->
                                Left (HandoffStoreFailure writeFailure)
                        _ -> lifecycleRowConflict
                | exactLifecycleRow 2 acknowledged record -> pure (Right False)
                | exactLifecycleRow 3 adopted record -> pure (Right True)
            _ -> pure lifecycleRowConflict

publishChildRow ::
    ProtectedSession session ->
    RecordKey ->
    ByteString ->
    ByteString ->
    IO (Either HandoffError ())
publishChildRow session key published received = do
    written <- compareAndSwapProtectedRecord session key ExpectAbsent published
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (HandoffStoreFailure failure)
        Right (Just record)
            | exactLifecycleRow 1 published record -> case written of
                Right version | recordVersionWord version == 1 -> Right ()
                Left _ -> Right ()
                _ -> lifecycleRowConflict
            | exactLifecycleRow 2 received record -> Right ()
        Right Nothing | Left writeFailure <- written -> Left (HandoffStoreFailure writeFailure)
        _ -> lifecycleRowConflict

adoptParentRow ::
    ProtectedSession session ->
    RecordKey ->
    ByteString ->
    ByteString ->
    IO (Either HandoffError Bool)
adoptParentRow session key acknowledged adopted = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (HandoffStoreFailure failure))
        Right (Just record)
            | exactLifecycleRow 3 adopted record -> pure (Right False)
            | exactLifecycleRow 2 acknowledged record -> do
                written <-
                    compareAndSwapProtectedRecord
                        session
                        key
                        (ExpectVersion (protectedRecordVersion record))
                        adopted
                latest <- readProtectedRecord session key
                pure $ case latest of
                    Left failure -> Left (HandoffStoreFailure failure)
                    Right (Just row) | exactLifecycleRow 3 adopted row -> case written of
                        Right version | recordVersionWord version == 3 -> Right True
                        Left _ -> Right False
                        _ -> lifecycleRowConflict
                    Right (Just row)
                        | exactLifecycleRow 2 acknowledged row
                        , Left writeFailure <- written ->
                            Left (HandoffStoreFailure writeFailure)
                    _ -> lifecycleRowConflict
            | otherwise -> pure lifecycleRowConflict
        Right Nothing -> pure lifecycleRowConflict

writeLifecycleRow ::
    ProtectedSession session ->
    RecordKey ->
    Expectation ->
    Word64 ->
    ByteString ->
    IO (Either HandoffError Bool)
writeLifecycleRow session key expectation expectedVersion bytes = do
    written <- compareAndSwapProtectedRecord session key expectation bytes
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (HandoffStoreFailure failure)
        Right (Just record) | exactLifecycleRow expectedVersion bytes record -> case written of
            Right version | recordVersionWord version == expectedVersion -> Right True
            Left _ -> Right False
            _ -> lifecycleRowConflict
        Right Nothing | Left writeFailure <- written -> Left (HandoffStoreFailure writeFailure)
        Right (Just record)
            | recordVersionWord (protectedRecordVersion record) + 1 == expectedVersion
            , Left writeFailure <- written ->
                Left (HandoffStoreFailure writeFailure)
        _ -> lifecycleRowConflict

exactLifecycleRow :: Word64 -> ByteString -> ProtectedRecord -> Bool
exactLifecycleRow version bytes record =
    recordVersionWord (protectedRecordVersion record) == version
        && protectedRecordBytes record == bytes

inLifecycleEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either HandoffError result)) ->
    IO (Either HandoffError result)
inLifecycleEntry store action = do
    entered <- withProtectedEntry store $ \session -> do
        classified <- action session
        case classified of
            Left failure -> failure `seq` pure (Right (Left failure))
            Right result -> result `seq` pure (Right (Right result))
    case entered of
        Left failure -> failure `seq` pure (Left (HandoffStoreFailure failure))
        Right result -> result `seq` pure result

lifecycleRowConflict :: Either HandoffError result
lifecycleRowConflict = Left (HandoffBindingMismatch "the lifecycle durable row conflicts")

validateLifecycleReport :: ByteString -> Either HandoffError ()
validateLifecycleReport raw = eliminateLifecycleReport raw done done done done done done
  where
    done _ _ _ _ _ = ()

emptyRows :: Either HandoffError ByteString
emptyRows = renderLifecycleObservations []

nonterminalOrigin :: Text -> Text -> ByteString -> ByteString
nonterminalOrigin branch status binding =
    ByteString.concat
        [ frameWire "hostbootstrap/lifecycle-nonterminal-origin"
        , lifecycleWord 1
        , lifecycleText branch
        , lifecycleText status
        , lifecycleText (recoveryWireDigest binding)
        ]

takeExactFrames :: Int -> ByteString -> Either HandoffError [ByteString]
takeExactFrames count raw = go count raw
  where
    go 0 trailing = requireLifecycle (ByteString.null trailing) "a lifecycle wire has trailing bytes" >> pure []
    go remaining bytes = do
        (field, rest) <- takeFrame bytes
        (field :) <$> go (remaining - 1) rest

lifecycleText :: Text -> ByteString
lifecycleText = frameWire . TextEncoding.encodeUtf8

lifecycleTextFromWire :: Text -> ByteString -> Either HandoffError Text
lifecycleTextFromWire field bytes =
    either (const (Left (HandoffBindingMismatch (field <> " is not UTF-8")))) Right (TextEncoding.decodeUtf8' bytes)

lifecycleWord :: Word64 -> ByteString
lifecycleWord = frameWire . lifecycleWordBytes

lifecycleWordBytes :: Word64 -> ByteString
lifecycleWordBytes = ByteString.pack . word64BigEndian

lifecycleCount :: ByteString -> Either HandoffError Word64
lifecycleCount bytes
    | ByteString.length bytes == 8 = Right (bigEndianWord64 (ByteString.unpack bytes))
    | otherwise = Left (HandoffBindingMismatch "a lifecycle observation count is not one word")

bounded :: Text -> ByteString -> Either HandoffError ()
bounded subject bytes = requireLifecycle (fromIntegral (ByteString.length bytes) <= maxWireBytes) (subject <> " exceeds the wire bound")

requireLifecycle :: Bool -> Text -> Either HandoffError ()
requireLifecycle True _ = Right ()
requireLifecycle False detail = Left (HandoffBindingMismatch detail)

-- ---------------------------------------------------------------------------
-- Bindings

{- | Opaque typed evidence for the exact config scope a root may hand off.

Production evidence comes from the installed project identity. Harness
evidence additionally requires the generative authority minted only by the
matching acquired Harness root. Callers never supply a descriptive scope tag.
-}
data HandoffScope scope where
    ProductionHandoffScope ::
        InstalledProjectIdentity projectId ->
        HandoffScope (Production projectId)
    HarnessHandoffScope ::
        InstalledProjectIdentity projectId ->
        HarnessAuthority projectId runId ->
        HandoffScope (Harness projectId runId)
    ReceivedHarnessHandoffScope ::
        InstalledProjectIdentity projectId ->
        Text ->
        HandoffScope (Harness projectId runId)

type role HandoffScope nominal

-- | Narrow an installed project identity to Production handoff scope.
productionHandoffScope :: InstalledProjectIdentity projectId -> HandoffScope (Production projectId)
productionHandoffScope = ProductionHandoffScope

-- | Narrow an acquired Harness root's authority to its exact run scope.
harnessHandoffScope ::
    InstalledProjectIdentity projectId ->
    HarnessAuthority projectId runId ->
    HandoffScope (Harness projectId runId)
harnessHandoffScope = HarnessHandoffScope

handoffScopeProject :: HandoffScope scope -> Text
handoffScopeProject (ProductionHandoffScope project) = installedProjectName project
handoffScopeProject (HarnessHandoffScope project _) = installedProjectName project
handoffScopeProject (ReceivedHarnessHandoffScope project _) = installedProjectName project

{- | The descriptive tag a Production binding carries in its scope field.

Exported because a receiving frame states the scope it expects before it has
any config: the tag is what its declaration is compared against, and one
encoding must serve both sides.
-}
productionScopeTag :: Text
productionScopeTag = "Production"

{- | The descriptive tag a Harness binding carries for one named run.
| The stable mode spelling (@production@, @harness:<run>@) of a signed handoff scope tag.
-}
stableScopeFromHandoffScope :: Text -> Either Text Text
stableScopeFromHandoffScope scope
    | scope == productionScopeTag = Right "production"
    | Just runName <- Text.stripPrefix (harnessScopeTagFor "") scope
    , not (Text.null runName) =
        Right ("harness:" <> runName)
    | otherwise = Left "reverse child: the authenticated handoff carries an unknown lifecycle scope"

-- | The inverse of 'stableScopeFromHandoffScope' on its two shapes; any other text is returned unchanged.
handoffScopeFromStableScope :: Text -> Text
handoffScopeFromStableScope stable
    | stable == "production" = productionScopeTag
    | Just runName <- Text.stripPrefix "harness:" stable = harnessScopeTagFor runName
    | otherwise = stable

harnessScopeTagFor :: Text -> Text
harnessScopeTagFor runName = "Harness " <> runName

handoffScopeTag :: HandoffScope scope -> Text
handoffScopeTag (ProductionHandoffScope _) = productionScopeTag
handoffScopeTag (HarnessHandoffScope _ authority) = harnessScopeTagFor (harnessRunName authority)
handoffScopeTag (ReceivedHarnessHandoffScope _ run) = harnessScopeTagFor run

-- ---------------------------------------------------------------------------
-- Root-authenticated project scope

{- | Root-signed evidence for one exact installed Production or Harness scope.

The nominal scope index prevents typed substitution, while the opaque payload
retains the exact canonical bytes that were signed. This capsule authenticates
only project scope and installed-key identity; it carries no broker generation,
Offer, edge, payload, store, command, or Harness authority.
-}
newtype AuthenticatedRootScope scope = AuthenticatedRootScope ByteString

type role AuthenticatedRootScope nominal

authenticatedRootScopeCodecDomain :: ByteString
authenticatedRootScopeCodecDomain = "hostbootstrap/authenticated-root-scope"

authenticatedRootScopeSigningDomain :: ByteString
authenticatedRootScopeSigningDomain = "hostbootstrap/authenticated-root-scope/v1"

authenticatedRootScopeVersion :: ByteString
authenticatedRootScopeVersion = ByteString.pack (word64BigEndian 1)

authenticatedRootScopeSignatureBytes :: Int
authenticatedRootScopeSignatureBytes = 64

-- | Recover the exact seven-frame capsule wire.
renderAuthenticatedRootScope :: AuthenticatedRootScope scope -> ByteString
renderAuthenticatedRootScope (AuthenticatedRootScope raw) = raw

{- | Authenticate the exact scope that created a still-live root broker.

The hidden capability keeps signing behind the package-owned root admission.
All signed fields are derived from the scope and broker; none are supplied as
descriptive caller input.
-}
signAuthenticatedRootScopeKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    HandoffScope scope ->
    IO (Either HandoffError (AuthenticatedRootScope scope))
{-# OPAQUE signAuthenticatedRootScopeKernel #-}
signAuthenticatedRootScopeKernel kernel =
    kernel `seq` consumeRecoverySigningKernel kernel sign
  where
    sign broker scope =
        withActiveRootBroker broker $
            case authenticatedRootScopeUnsigned broker scope of
                Left failure -> pure (Left failure)
                Right (keyDigest, unsigned) -> do
                    let signature =
                            convert
                                ( Ed25519.sign
                                    (brokerSecret broker)
                                    (brokerPublic broker)
                                    (authenticatedRootScopeSignedMaterial keyDigest unsigned)
                                )
                        wire = unsigned <> frameWire signature
                    _ <- evaluate (ByteString.length signature)
                    pure $ do
                        bounded "authenticated root scope" wire
                        pure (AuthenticatedRootScope wire)

authenticatedRootScopeUnsigned ::
    RootBroker scope brokerGeneration verb ->
    HandoffScope scope ->
    Either HandoffError (ByteString, ByteString)
authenticatedRootScopeUnsigned broker scope = do
    requireAuthenticatedRootScope
        (handoffScopeProject scope == brokerProjectName broker)
        "the scope evidence names a different installed project than the root broker"
    requireAuthenticatedRootScope
        (handoffScopeTag scope == brokerScopeTag broker)
        "the scope evidence differs from the root broker scope"
    let project = TextEncoding.encodeUtf8 (handoffScopeProject scope)
        (kind, run) = authenticatedRootScopeKindAndRun scope
        keyDigest =
            TextEncoding.encodeUtf8
                (verificationKeyDigest (rootBrokerVerificationKey broker))
        unsigned =
            ByteString.concat
                ( map
                    frameWire
                    [ authenticatedRootScopeCodecDomain
                    , authenticatedRootScopeVersion
                    , project
                    , kind
                    , TextEncoding.encodeUtf8 run
                    , keyDigest
                    ]
                )
    validateAuthenticatedRootScopeKindRun kind run
    bounded "authenticated root scope unsigned wire" unsigned
    pure (keyDigest, unsigned)

authenticatedRootScopeKindAndRun :: HandoffScope scope -> (ByteString, Text)
authenticatedRootScopeKindAndRun (ProductionHandoffScope _) = ("production", "")
authenticatedRootScopeKindAndRun (HarnessHandoffScope _ authority) =
    ("harness", harnessRunName authority)
authenticatedRootScopeKindAndRun (ReceivedHarnessHandoffScope _ run) =
    ("harness", run)

authenticatedRootScopeSignedMaterial :: ByteString -> ByteString -> ByteString
authenticatedRootScopeSignedMaterial keyDigest unsigned =
    frameWire authenticatedRootScopeSigningDomain
        <> frameWire keyDigest
        <> frameWire unsigned

{- | Verify a received scope capsule against independently installed identity.

Production is closed over the caller's @projectId@. Harness introduces a fresh
local @runId@ only inside the rank-2 callback and returns matching opaque scope
evidence; descriptive run text never recreates 'HarnessAuthority'.
-}
withAuthenticatedRootScopeFromWire ::
    InstalledProjectIdentity projectId ->
    ProjectVerificationKey ->
    ByteString ->
    ( AuthenticatedRootScope (Production projectId) ->
      HandoffScope (Production projectId) ->
      result
    ) ->
    ( forall runId.
      AuthenticatedRootScope (Harness projectId runId) ->
      HandoffScope (Harness projectId runId) ->
      result
    ) ->
    Either HandoffError result
withAuthenticatedRootScopeFromWire project key raw useProduction useHarness = do
    bounded "authenticated root scope" raw
    fields <- takeExactFrames 7 raw
    case fields of
        [domain, version, projectBytes, kind, runBytes, keyDigest, signatureBytes] -> do
            run <- authenticatedRootScopeText "run" runBytes
            let unsigned =
                    ByteString.concat
                        (map frameWire [domain, version, projectBytes, kind, runBytes, keyDigest])
                canonical = unsigned <> frameWire signatureBytes
                installedProject = TextEncoding.encodeUtf8 (installedProjectName project)
                installedKeyDigest = TextEncoding.encodeUtf8 (verificationKeyDigest key)
            requireAuthenticatedRootScope
                (domain == authenticatedRootScopeCodecDomain)
                "the authenticated root scope codec domain differs"
            requireAuthenticatedRootScope
                (version == authenticatedRootScopeVersion)
                "the authenticated root scope version differs"
            requireAuthenticatedRootScope
                (projectBytes == installedProject)
                "the authenticated root scope names another installed project"
            requireAuthenticatedRootScope
                (keyDigest == installedKeyDigest)
                "the authenticated root scope names another installed verification key"
            requireAuthenticatedRootScope
                (ByteString.length signatureBytes == authenticatedRootScopeSignatureBytes)
                "the authenticated root scope signature has the wrong width"
            requireAuthenticatedRootScope
                (canonical == raw)
                "the authenticated root scope wire is not canonical"
            validateAuthenticatedRootScopeKindRun kind run
            verifyAuthenticatedRootScopeSignature key keyDigest unsigned signatureBytes
            case kind of
                "production" ->
                    pure
                        ( useProduction
                            (AuthenticatedRootScope canonical)
                            (ProductionHandoffScope project)
                        )
                "harness" ->
                    pure
                        ( useHarness
                            (AuthenticatedRootScope canonical)
                            (ReceivedHarnessHandoffScope project run)
                        )
                _ -> Left (HandoffBindingMismatch "the authenticated root scope kind is not closed")
        _ -> Left (HandoffBindingMismatch "the authenticated root scope field count differs")

validateAuthenticatedRootScopeKindRun :: ByteString -> Text -> Either HandoffError ()
validateAuthenticatedRootScopeKindRun "production" run =
    requireAuthenticatedRootScope
        (Text.null run)
        "a Production authenticated root scope carries a Harness run"
validateAuthenticatedRootScopeKindRun "harness" run = do
    requireAuthenticatedRootScope
        (not (Text.null run))
        "a Harness authenticated root scope has an empty run"
    requireAuthenticatedRootScope
        (Text.length run <= 48)
        "a Harness authenticated root scope run exceeds 48 characters"
    requireAuthenticatedRootScope
        (Text.all isCanonicalRunCharacter run)
        "a Harness authenticated root scope run is not canonical"
  where
    isCanonicalRunCharacter character =
        character == '-'
            || ('a' <= character && character <= 'z')
            || ('A' <= character && character <= 'Z')
            || ('0' <= character && character <= '9')
validateAuthenticatedRootScopeKindRun _ _ =
    Left (HandoffBindingMismatch "the authenticated root scope kind is not closed")

verifyAuthenticatedRootScopeSignature ::
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    ByteString ->
    Either HandoffError ()
verifyAuthenticatedRootScopeSignature
    (ProjectVerificationKey public)
    keyDigest
    unsigned
    signatureBytes =
        case Ed25519.signature signatureBytes of
            CryptoFailed _ -> Left HandoffAuthenticatedRootScopeSignatureInvalid
            CryptoPassed signature
                | Ed25519.verify
                    public
                    (authenticatedRootScopeSignedMaterial keyDigest unsigned)
                    signature ->
                    Right ()
                | otherwise -> Left HandoffAuthenticatedRootScopeSignatureInvalid

authenticatedRootScopeText :: Text -> ByteString -> Either HandoffError Text
authenticatedRootScopeText field bytes =
    either
        (const (Left (HandoffBindingMismatch ("the authenticated root scope " <> field <> " is not UTF-8"))))
        Right
        (TextEncoding.decodeUtf8' bytes)

requireAuthenticatedRootScope :: Bool -> Text -> Either HandoffError ()
requireAuthenticatedRootScope True _ = Right ()
requireAuthenticatedRootScope False detail = Left (HandoffBindingMismatch detail)

{- | The exact tuple a handoff token and grant are bound to.

Everything that distinguishes one legitimate handoff from another lives here, so
a grant for one edge cannot authorize a different one. In particular the
@parent -> child@ frame pair is part of the signed material: a sibling frame
cannot present a grant minted for its peer.
-}
data HandoffPayloadKind
    = NarrowedProjectConfig
    | RecoveryAdapterWire
    | RecoveredFrameAdapterWire
    | ProductionMigrationFrameWire
    deriving (Eq, Ord, Show)

handoffPayloadKindName :: HandoffPayloadKind -> Text
handoffPayloadKindName NarrowedProjectConfig = "narrowed-project-config"
handoffPayloadKindName RecoveryAdapterWire = "recovery-adapter-wire"
handoffPayloadKindName RecoveredFrameAdapterWire = "recovered-frame-adapter-wire"
handoffPayloadKindName ProductionMigrationFrameWire = "production-migration-frame-wire"

isRecoveryPayloadKind :: HandoffPayloadKind -> Bool
isRecoveryPayloadKind NarrowedProjectConfig = False
isRecoveryPayloadKind RecoveryAdapterWire = True
isRecoveryPayloadKind RecoveredFrameAdapterWire = True
isRecoveryPayloadKind ProductionMigrationFrameWire = True

{- | Public, non-authorizing inputs for a handoff binding.

The token commitment is intentionally absent. 'mkHandoffBinding' derives it
from an opaque, freshly minted 'HandoffToken', so callers cannot accidentally
describe one token and transmit another.
-}
data HandoffBindingInput = HandoffBindingInput
    { requestedSpecDigest :: Text
    , requestedPayloadKind :: HandoffPayloadKind
    , requestedPlanRevision :: Text
    , requestedParentLineage :: [(Text, Text)]
    {- ^ every frame from the root through the parent, root first, each paired with the digest
    of the plan that frame executes; empty for an edge that admits no parent package
    -}
    , requestedParentFrame :: Text
    , requestedChildFrame :: Text
    , requestedChildConfigDigest :: Text
    , requestedPhase :: Text
    }
    deriving (Eq, Show)

data HandoffBinding scope brokerGeneration = HandoffBinding
    { bindingInstalledProjectValue :: Text
    , bindingSpecDigestValue :: Text
    , bindingPayloadKindValue :: HandoffPayloadKind
    , bindingScopeValue :: Text
    -- ^ the descriptive scope tag (@Production@ or @Harness \<runId\>@)
    , bindingStoreIdentityValue :: Text
    -- ^ the durable protected-store identity that owns the root broker
    , bindingPlanRevisionValue :: Text
    , bindingParentLineageValue :: [(Text, Text)]
    , bindingBrokerGenerationValue :: Word64
    , bindingParentFrameValue :: Text
    , bindingChildFrameValue :: Text
    , bindingChildConfigDigestValue :: Text
    , bindingVerbValue :: Text
    , bindingPhaseValue :: Text
    , bindingTokenCommitmentValue :: Text
    }
    deriving (Eq)

type role HandoffBinding nominal nominal

-- | Read the coordinates retained by the admitted binding.
handoffInstalledProject :: HandoffBinding scope brokerGeneration -> Text
handoffInstalledProject = bindingInstalledProjectValue

handoffSpecDigest :: HandoffBinding scope brokerGeneration -> Text
handoffSpecDigest = bindingSpecDigestValue

handoffPayloadKind :: HandoffBinding scope brokerGeneration -> HandoffPayloadKind
handoffPayloadKind = bindingPayloadKindValue

handoffScope :: HandoffBinding scope brokerGeneration -> Text
handoffScope = bindingScopeValue

handoffStoreIdentity :: HandoffBinding scope brokerGeneration -> Text
handoffStoreIdentity = bindingStoreIdentityValue

handoffPlanRevision :: HandoffBinding scope brokerGeneration -> Text
handoffPlanRevision = bindingPlanRevisionValue

{- | The signed lineage of the parent: every frame from the root through the parent,
root first, with the digest of the plan each executes. A parent-produced package
names its producer's frame and that frame's plan digest, so a child admits it only
when the pair appears here.
-}
handoffParentLineage :: HandoffBinding scope brokerGeneration -> [(Text, Text)]
handoffParentLineage = bindingParentLineageValue

handoffBrokerGeneration :: HandoffBinding scope brokerGeneration -> Word64
handoffBrokerGeneration = bindingBrokerGenerationValue

handoffParentFrame :: HandoffBinding scope brokerGeneration -> Text
handoffParentFrame = bindingParentFrameValue

handoffChildFrame :: HandoffBinding scope brokerGeneration -> Text
handoffChildFrame = bindingChildFrameValue

handoffChildConfigDigest :: HandoffBinding scope brokerGeneration -> Text
handoffChildConfigDigest = bindingChildConfigDigestValue

handoffVerb :: HandoffBinding scope brokerGeneration -> Text
handoffVerb = bindingVerbValue

handoffPhase :: HandoffBinding scope brokerGeneration -> Text
handoffPhase = bindingPhaseValue

handoffTokenCommitment :: HandoffBinding scope brokerGeneration -> Text
handoffTokenCommitment = bindingTokenCommitmentValue

instance Show (HandoffBinding scope brokerGeneration) where
    show binding =
        "HandoffBinding {project = "
            <> show (handoffInstalledProject binding)
            <> ", payloadKind = "
            <> show (handoffPayloadKind binding)
            <> ", store = "
            <> show (handoffStoreIdentity binding)
            <> ", parentFrame = "
            <> show (handoffParentFrame binding)
            <> ", childFrame = "
            <> show (handoffChildFrame binding)
            <> ", verb = "
            <> show (handoffVerb binding)
            <> ", phase = "
            <> show (handoffPhase binding)
            <> ", digests = <redacted>, token = <redacted>}"

-- | Build the canonical binding for one freshly minted token.
mkHandoffBinding ::
    RootBroker scope brokerGeneration verb ->
    HandoffBindingInput ->
    HandoffToken ->
    Either HandoffError (HandoffBinding scope brokerGeneration)
mkHandoffBinding broker input token = do
    requireBindingField "spec digest" (requestedSpecDigest input)
    requireBindingField "plan revision" (requestedPlanRevision input)
    requireBindingField "parent frame" (requestedParentFrame input)
    requireBindingField "child frame" (requestedChildFrame input)
    requireBindingField "child config digest" (requestedChildConfigDigest input)
    requireBindingField "phase" (requestedPhase input)
    pure
        HandoffBinding
            { bindingInstalledProjectValue = brokerProjectName broker
            , bindingSpecDigestValue = requestedSpecDigest input
            , bindingPayloadKindValue = requestedPayloadKind input
            , bindingScopeValue = brokerScopeTag broker
            , bindingStoreIdentityValue = brokerStoreIdentity broker
            , bindingPlanRevisionValue = requestedPlanRevision input
            , bindingParentLineageValue = requestedParentLineage input
            , bindingBrokerGenerationValue = brokerEpochValue broker
            , bindingParentFrameValue = requestedParentFrame input
            , bindingChildFrameValue = requestedChildFrame input
            , bindingChildConfigDigestValue = requestedChildConfigDigest input
            , bindingVerbValue = brokerVerbName broker
            , bindingPhaseValue = requestedPhase input
            , bindingTokenCommitmentValue = tokenCommitment token
            }

{- | Canonical bytes for the *request* to open an edge.

A frame that is not the root cannot open one itself, so it describes the edge it
needs and asks upward. That description is public: it names frames, a phase, and
digests, and it carries no token, key, or authority. The root re-derives every
field it owns — project, scope, generation, verb — from its own typed evidence,
so the description can influence only what it is entitled to influence.
-}
renderHandoffBindingInput :: HandoffBindingInput -> ByteString
renderHandoffBindingInput input =
    ByteString.concat
        [ field (requestedSpecDigest input)
        , field (handoffPayloadKindName (requestedPayloadKind input))
        , field (requestedPlanRevision input)
        , field (requestedParentFrame input)
        , field (requestedChildFrame input)
        , field (requestedChildConfigDigest input)
        , field (requestedPhase input)
        , lineageWire (requestedParentLineage input)
        ]
  where
    field = frameWire . TextEncoding.encodeUtf8

-- | Parse an edge-opening request. The exact inverse of 'renderHandoffBindingInput'.
handoffBindingInputFromWire :: ByteString -> Either HandoffError HandoffBindingInput
handoffBindingInputFromWire raw = do
    (specDigest, afterSpec) <- bindingTextField raw
    (kindName, afterKind) <- bindingTextField afterSpec
    (planRevision, afterRevision) <- bindingTextField afterKind
    (parentFrame, afterParent) <- bindingTextField afterRevision
    (childFrame, afterChild) <- bindingTextField afterParent
    (configDigest, afterConfig) <- bindingTextField afterChild
    (phase, afterPhase) <- bindingTextField afterConfig
    (lineage, trailing) <- bindingLineageField afterPhase
    if not (ByteString.null trailing)
        then Left (HandoffWireTrailingBytes (ByteString.length trailing))
        else do
            kind <- payloadKindFromName kindName
            pure
                HandoffBindingInput
                    { requestedSpecDigest = specDigest
                    , requestedPayloadKind = kind
                    , requestedPlanRevision = planRevision
                    , requestedParentLineage = lineage
                    , requestedParentFrame = parentFrame
                    , requestedChildFrame = childFrame
                    , requestedChildConfigDigest = configDigest
                    , requestedPhase = phase
                    }

requireBindingField :: Text -> Text -> Either HandoffError ()
requireBindingField name value
    | Text.null value = Left (HandoffBindingMismatch (name <> " must not be empty"))
    | otherwise = Right ()

{- | Canonical bytes for a binding.

Each field is length-prefixed rather than separator-joined. With a separator, a
parent frame named @"a-b"@ and child @"c"@ would render identically to parent
@"a"@ and child @"b-c"@, and one grant would authenticate two different edges.
Length prefixes make the field boundaries unambiguous.
-}
renderHandoffBinding :: HandoffBinding scope brokerGeneration -> ByteString
renderHandoffBinding binding =
    ByteString.concat
        [ field (handoffInstalledProject binding)
        , field (handoffSpecDigest binding)
        , field (handoffPayloadKindName (handoffPayloadKind binding))
        , field (handoffScope binding)
        , field (handoffStoreIdentity binding)
        , field (handoffPlanRevision binding)
        , frameWire (ByteString.pack (word64BigEndian (handoffBrokerGeneration binding)))
        , field (handoffParentFrame binding)
        , field (handoffChildFrame binding)
        , field (handoffChildConfigDigest binding)
        , field (handoffVerb binding)
        , field (handoffPhase binding)
        , field (handoffTokenCommitment binding)
        , lineageWire (handoffParentLineage binding)
        ]
  where
    field = frameWire . TextEncoding.encodeUtf8

{- | Parse canonical binding bytes only under independently obtained scope
evidence.

The broker generation read from the wire is introduced only inside the rank-2
continuation. A caller therefore cannot choose @scope@ or @brokerGeneration@
phantoms for descriptive bytes and then ask 'verifyHandoff' to authenticate
that relabelling. The opaque 'HandoffScope' also fixes the expected installed
project and descriptive scope tag before the parsed value is exposed.
-}
withHandoffBindingFromWire ::
    HandoffScope scope ->
    ByteString ->
    (forall brokerGeneration. HandoffBinding scope brokerGeneration -> result) ->
    Either HandoffError result
withHandoffBindingFromWire scope raw use = do
    binding <- decodeHandoffBinding raw
    if handoffInstalledProject binding /= handoffScopeProject scope
        then Left (HandoffBindingMismatch "the received binding names a different installed project than the fixed handoff scope")
        else
            if handoffScope binding /= handoffScopeTag scope
                then Left (HandoffBindingMismatch "the received binding names a different scope than the fixed handoff scope")
                else Right (use binding)

{- | Structural decoder used only behind a refinement that already fixes the
result's authority indices. Keeping it private is essential: a polymorphic
@ByteString -> HandoffBinding scope brokerGeneration@ would let the caller
select those phantoms.
-}
decodeHandoffBinding ::
    ByteString ->
    Either HandoffError (HandoffBinding scope brokerGeneration)
decodeHandoffBinding raw = do
    (project, afterProject) <- bindingTextField raw
    (specDigest, afterSpec) <- bindingTextField afterProject
    (kindName, afterKind) <- bindingTextField afterSpec
    (scope, afterScope) <- bindingTextField afterKind
    (storeIdentity, afterStore) <- bindingTextField afterScope
    (planRevision, afterRevision) <- bindingTextField afterStore
    (generationBytes, afterGeneration) <- takeFrame afterRevision
    (parentFrame, afterParent) <- bindingTextField afterGeneration
    (childFrame, afterChild) <- bindingTextField afterParent
    (configDigest, afterConfig) <- bindingTextField afterChild
    (verb, afterVerb) <- bindingTextField afterConfig
    (phase, afterPhase) <- bindingTextField afterVerb
    (commitment, afterCommitment) <- bindingTextField afterPhase
    (lineage, trailing) <- bindingLineageField afterCommitment
    if not (ByteString.null trailing)
        then Left (HandoffWireTrailingBytes (ByteString.length trailing))
        else do
            kind <- payloadKindFromName kindName
            generation <- bindingGenerationField generationBytes
            requireBindingField "installed project" project
            requireBindingField "spec digest" specDigest
            requireBindingField "scope" scope
            requireBindingField "protected store identity" storeIdentity
            requireBindingField "plan revision" planRevision
            requireBindingField "parent frame" parentFrame
            requireBindingField "child frame" childFrame
            requireBindingField "child config digest" configDigest
            requireBindingField "verb" verb
            requireBindingField "phase" phase
            requireBindingField "token commitment" commitment
            pure
                HandoffBinding
                    { bindingInstalledProjectValue = project
                    , bindingSpecDigestValue = specDigest
                    , bindingPayloadKindValue = kind
                    , bindingScopeValue = scope
                    , bindingStoreIdentityValue = storeIdentity
                    , bindingPlanRevisionValue = planRevision
                    , bindingParentLineageValue = lineage
                    , bindingBrokerGenerationValue = generation
                    , bindingParentFrameValue = parentFrame
                    , bindingChildFrameValue = childFrame
                    , bindingChildConfigDigestValue = configDigest
                    , bindingVerbValue = verb
                    , bindingPhaseValue = phase
                    , bindingTokenCommitmentValue = commitment
                    }

{- | One lineage field: a single frame holding the alternating frame names and plan
digests, each length-prefixed, so a frame name cannot be read as a digest.
-}
lineageWire :: [(Text, Text)] -> ByteString
lineageWire pairs =
    frameWire (ByteString.concat [frameWire (TextEncoding.encodeUtf8 frame) <> frameWire (TextEncoding.encodeUtf8 digest) | (frame, digest) <- pairs])

bindingLineageField :: ByteString -> Either HandoffError ([(Text, Text)], ByteString)
bindingLineageField raw = do
    (body, rest) <- takeFrame raw
    pairs <- pairsFrom body
    pure (pairs, rest)
  where
    pairsFrom body
        | ByteString.null body = Right []
        | otherwise = do
            (frame, afterFrame) <- bindingTextField body
            (digest, afterDigest) <- bindingTextField afterFrame
            requireBindingField "lineage frame" frame
            requireBindingField "lineage plan digest" digest
            ((frame, digest) :) <$> pairsFrom afterDigest

bindingTextField :: ByteString -> Either HandoffError (Text, ByteString)
bindingTextField raw = do
    (bytes, rest) <- takeFrame raw
    case TextEncoding.decodeUtf8' bytes of
        Left _ -> Left (HandoffBindingMismatch "a binding field is not valid UTF-8")
        Right value -> Right (value, rest)

bindingGenerationField :: ByteString -> Either HandoffError Word64
bindingGenerationField bytes
    | ByteString.length bytes /= 8 =
        Left (HandoffBindingMismatch "the binding's broker generation is not a 64-bit field")
    | otherwise = Right (bigEndianWord64 (ByteString.unpack bytes))

payloadKindFromName :: Text -> Either HandoffError HandoffPayloadKind
payloadKindFromName name
    | name == handoffPayloadKindName NarrowedProjectConfig = Right NarrowedProjectConfig
    | name == handoffPayloadKindName RecoveryAdapterWire = Right RecoveryAdapterWire
    | name == handoffPayloadKindName RecoveredFrameAdapterWire = Right RecoveredFrameAdapterWire
    | name == handoffPayloadKindName ProductionMigrationFrameWire = Right ProductionMigrationFrameWire
    | otherwise = Left (HandoffBindingMismatch ("unknown handoff payload kind " <> name))

-- ---------------------------------------------------------------------------
-- Recovery projection

-- | Constructor-hidden recovery payload discriminator.
data RecoveryHandoff

-- | Public coordinates; project, scope, and wire digest are root-derived.
data RecoveryProjectionBindingInput planDigest parentFrame childFrame = RecoveryProjectionBindingInput
    { recoveryInputPlanDigestValue :: Text
    , recoveryInputParentFrameValue :: Text
    , recoveryInputChildFrameValue :: Text
    }
    deriving (Eq)

type role RecoveryProjectionBindingInput nominal nominal nominal

instance Show (RecoveryProjectionBindingInput planDigest parentFrame childFrame) where
    showsPrec precedence input =
        input `seq`
            showParen
                (precedence > 10)
                ( showString "RecoveryProjectionBindingInput {requestedRecoveryPlanDigest = "
                    . shows (requestedRecoveryPlanDigest input)
                    . showString ", requestedRecoveryParentFrame = "
                    . shows (requestedRecoveryParentFrame input)
                    . showString ", requestedRecoveryChildFrame = "
                    . shows (requestedRecoveryChildFrame input)
                    . showString "}"
                )

-- | Read the coordinates retained by the generative recovery-input bracket.
requestedRecoveryPlanDigest :: RecoveryProjectionBindingInput planDigest parentFrame childFrame -> Text
requestedRecoveryPlanDigest = recoveryInputPlanDigestValue

requestedRecoveryParentFrame :: RecoveryProjectionBindingInput planDigest parentFrame childFrame -> Text
requestedRecoveryParentFrame = recoveryInputParentFrameValue

requestedRecoveryChildFrame :: RecoveryProjectionBindingInput planDigest parentFrame childFrame -> Text
requestedRecoveryChildFrame = recoveryInputChildFrameValue

{- | Introduce descriptive recovery coordinates under fresh, unselectable
plan/frame indices.

The record constructor is private. Text received from a peer therefore cannot
be labelled as a caller-chosen plan or frame; the
[recursive-lifecycle-command phase](../../../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
may add a separate constructor that consumes exact plan-derived evidence, while
this wire-facing bracket remains generative.
-}
withRecoveryProjectionBindingInput ::
    Text ->
    Text ->
    Text ->
    ( forall planDigest parentFrame childFrame.
      RecoveryProjectionBindingInput planDigest parentFrame childFrame ->
      result
    ) ->
    Either HandoffError result
withRecoveryProjectionBindingInput planDigest parentFrame childFrame use = do
    requireBindingField "recovery plan digest" planDigest
    requireBindingField "recovery parent frame" parentFrame
    requireBindingField "recovery child frame" childFrame
    Right
        ( use
            RecoveryProjectionBindingInput
                { recoveryInputPlanDigestValue = planDigest
                , recoveryInputParentFrameValue = parentFrame
                , recoveryInputChildFrameValue = childFrame
                }
        )

-- | Constructor-hidden identity of one parent-to-child recovery wire.
data RecoveryProjectionBinding scope brokerGeneration verb planDigest parentFrame childFrame recoveryWireDigest
    = RecoveryProjectionBinding
    { recoveryProjectionInstalledProject :: Text
    , recoveryProjectionScope :: Text
    , recoveryProjectionStoreIdentity :: Text
    , recoveryProjectionBrokerGeneration :: Word64
    , recoveryProjectionVerb :: Text
    , recoveryProjectionPlanDigest :: Text
    , recoveryProjectionParentFrame :: Text
    , recoveryProjectionChildFrame :: Text
    , recoveryProjectionWireDigest :: Text
    }
    deriving (Eq)

type role RecoveryProjectionBinding nominal nominal nominal nominal nominal nominal nominal

-- | Construct an indexed projection inside a rank-2 scope owned by the root.
mkRecoveryProjectionBinding ::
    RootBroker scope brokerGeneration verb ->
    RecoveryProjectionBindingInput planDigest parentFrame childFrame ->
    ByteString ->
    ( forall recoveryWireDigest.
      RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
mkRecoveryProjectionBinding broker input wire use = do
    requireBindingField "recovery plan digest" (requestedRecoveryPlanDigest input)
    requireBindingField "recovery parent frame" (requestedRecoveryParentFrame input)
    requireBindingField "recovery child frame" (requestedRecoveryChildFrame input)
    if ByteString.null wire
        then Left (HandoffBindingMismatch "the recovery adapter wire must not be empty")
        else
            pure
                ( use
                    RecoveryProjectionBinding
                        { recoveryProjectionInstalledProject = brokerProjectName broker
                        , recoveryProjectionScope = brokerScopeTag broker
                        , recoveryProjectionStoreIdentity = brokerStoreIdentity broker
                        , recoveryProjectionBrokerGeneration = brokerEpochValue broker
                        , recoveryProjectionVerb = brokerVerbName broker
                        , recoveryProjectionPlanDigest = requestedRecoveryPlanDigest input
                        , recoveryProjectionParentFrame = requestedRecoveryParentFrame input
                        , recoveryProjectionChildFrame = requestedRecoveryChildFrame input
                        , recoveryProjectionWireDigest = recoveryWireDigest wire
                        }
                )

{- | Construct a descriptive recovery projection from an already authenticated
route rather than from the live root broker.

This is the keyless nested-frame constructor. The opaque route fixes project,
scope, protected-store identity, and broker generation; the closed verb
evidence must name the route's authenticated runtime verb. The result still
authorizes nothing until the root signs it.
-}
mkRecoveryProjectionBindingFromRoute ::
    ProjectVerb verb ->
    BrokerRoute scope brokerGeneration ->
    RecoveryProjectionBindingInput planDigest parentFrame childFrame ->
    ByteString ->
    ( forall recoveryWireDigest.
      RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
mkRecoveryProjectionBindingFromRoute verb route input wire use = do
    requireBindingField "recovery plan digest" (requestedRecoveryPlanDigest input)
    requireBindingField "recovery parent frame" (requestedRecoveryParentFrame input)
    requireBindingField "recovery child frame" (requestedRecoveryChildFrame input)
    if projectVerbName verb /= routeVerb route
        then
            Left
                ( HandoffBindingMismatch
                    "the recovery verb evidence does not match the authenticated broker route"
                )
        else
            if ByteString.null wire
                then Left (HandoffBindingMismatch "the recovery adapter wire must not be empty")
                else
                    Right
                        ( use
                            RecoveryProjectionBinding
                                { recoveryProjectionInstalledProject = routeInstalledProject route
                                , recoveryProjectionScope = routeScopeTag route
                                , recoveryProjectionStoreIdentity = routeStoreIdentity route
                                , recoveryProjectionBrokerGeneration = routeBrokerGeneration route
                                , recoveryProjectionVerb = routeVerb route
                                , recoveryProjectionPlanDigest = requestedRecoveryPlanDigest input
                                , recoveryProjectionParentFrame = requestedRecoveryParentFrame input
                                , recoveryProjectionChildFrame = requestedRecoveryChildFrame input
                                , recoveryProjectionWireDigest = recoveryWireDigest wire
                                }
                        )

-- | Canonical, length-delimited bytes for the exact recovery projection.
renderRecoveryProjectionBinding ::
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString
renderRecoveryProjectionBinding binding =
    ByteString.concat
        [ field (recoveryProjectionInstalledProject binding)
        , field (recoveryProjectionScope binding)
        , field (recoveryProjectionStoreIdentity binding)
        , frameWire
            ( ByteString.pack
                (word64BigEndian (recoveryProjectionBrokerGeneration binding))
            )
        , field (recoveryProjectionVerb binding)
        , field (recoveryProjectionPlanDigest binding)
        , field (recoveryProjectionParentFrame binding)
        , field (recoveryProjectionChildFrame binding)
        , field (recoveryProjectionWireDigest binding)
        ]
  where
    field = frameWire . TextEncoding.encodeUtf8

-- | Parse non-authorizing canonical bytes under the live root's scope.
recoveryProjectionBindingFromWire ::
    RootBroker scope brokerGeneration verb ->
    RecoveryProjectionBindingInput planDigest parentFrame childFrame ->
    ByteString ->
    ( forall recoveryWireDigest.
      RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
recoveryProjectionBindingFromWire broker expected raw use = do
    (project, afterProject) <- bindingTextField raw
    (scope, afterScope) <- bindingTextField afterProject
    (storeIdentity, afterStore) <- bindingTextField afterScope
    (generationBytes, afterGeneration) <- takeFrame afterStore
    generation <- bindingGenerationField generationBytes
    (verb, afterVerb) <- bindingTextField afterGeneration
    (planDigest, afterPlan) <- bindingTextField afterVerb
    (parentFrame, afterParent) <- bindingTextField afterPlan
    (childFrame, afterChild) <- bindingTextField afterParent
    (wireDigest, trailing) <- bindingTextField afterChild
    if not (ByteString.null trailing)
        then Left (HandoffWireTrailingBytes (ByteString.length trailing))
        else do
            requireBindingField "recovery installed project" project
            requireBindingField "recovery scope" scope
            requireBindingField "recovery protected store identity" storeIdentity
            requireBindingField "recovery verb" verb
            requireBindingField "recovery plan digest" planDigest
            requireBindingField "recovery parent frame" parentFrame
            requireBindingField "recovery child frame" childFrame
            requireBindingField "recovery wire digest" wireDigest
            if or
                [ project /= brokerProjectName broker
                , scope /= brokerScopeTag broker
                , storeIdentity /= brokerStoreIdentity broker
                , generation /= brokerEpochValue broker
                , verb /= brokerVerbName broker
                , planDigest /= requestedRecoveryPlanDigest expected
                , parentFrame /= requestedRecoveryParentFrame expected
                , childFrame /= requestedRecoveryChildFrame expected
                ]
                then Left (HandoffBindingMismatch "the recovery projection does not match the expected root plan and edge")
                else
                    Right
                        ( use
                            RecoveryProjectionBinding
                                { recoveryProjectionInstalledProject = project
                                , recoveryProjectionScope = scope
                                , recoveryProjectionStoreIdentity = storeIdentity
                                , recoveryProjectionBrokerGeneration = generation
                                , recoveryProjectionVerb = verb
                                , recoveryProjectionPlanDigest = planDigest
                                , recoveryProjectionParentFrame = parentFrame
                                , recoveryProjectionChildFrame = childFrame
                                , recoveryProjectionWireDigest = wireDigest
                                }
                        )

-- | The single canonical provider dependency-package request field.
providerDependencyPackageFields :: ByteString -> Either Text [ByteString]
providerDependencyPackageFields wire = do
    package <- Dependency.runtimeDependencyPackageFromWire wire
    requireProviderPackage package
    pure [Dependency.carriedRuntimeDependencyPackageWire package]

providerDependencyPackageFromFields :: [ByteString] -> Either Text ByteString
providerDependencyPackageFromFields fields = case fields of
    [wire] -> do
        package <- Dependency.runtimeDependencyPackageFromWire wire
        requireProviderPackage package
        pure (Dependency.carriedRuntimeDependencyPackageWire package)
    _ -> Left "provider dependency package field count differs"

providerDependencyPackagesFields :: ByteString -> Either Text [ByteString]
providerDependencyPackagesFields bundleWire = do
    packages <- Dependency.runtimeDependencyPackagesFromBundleWire bundleWire
    mapM_ requireCarriedProviderDependencyPackage packages
    canonical <- Dependency.carriedRuntimeDependencyPackageBundleWire packages
    pure [canonical]

providerDependencyPackagesFromFields :: [ByteString] -> Either Text [ByteString]
providerDependencyPackagesFromFields fields = case fields of
    [bundleWire] -> do
        packages <- Dependency.runtimeDependencyPackagesFromBundleWire bundleWire
        mapM_ requireCarriedProviderDependencyPackage packages
        pure (map Dependency.carriedRuntimeDependencyPackageWire packages)
    _ -> Left "provider dependency package bundle field count differs"

providerDependencyProbeRequestFields :: ByteString -> Text -> Either Text [ByteString]
providerDependencyProbeRequestFields packageWire nonce = do
    package <- Dependency.runtimeDependencyPackageFromWire packageWire
    requireCarriedProviderDependencyPackage package
    request <- Dependency.carriedRuntimeDependencyProbeRequest package nonce
    pure [request]

providerDependencyProbeRequestFromFields :: ByteString -> [ByteString] -> Either Text Text
providerDependencyProbeRequestFromFields packageWire fields = do
    package <- Dependency.runtimeDependencyPackageFromWire packageWire
    requireCarriedProviderDependencyPackage package
    case fields of
        [request] -> Dependency.withCarriedRuntimeDependencyProbeRequest package request id
        _ -> Left "provider dependency probe request field count differs"

providerDependencyProbeResponseFields :: ByteString -> Text -> Word64 -> Either Text [ByteString]
providerDependencyProbeResponseFields packageWire nonce generation = do
    package <- Dependency.runtimeDependencyPackageFromWire packageWire
    requireCarriedProviderDependencyPackage package
    (: []) <$> Dependency.renderCarriedRuntimeDependencyProbeResponse package nonce generation

providerDependencyProbeRefusalFields :: ByteString -> Text -> Text -> Either Text [ByteString]
providerDependencyProbeRefusalFields packageWire nonce reason = do
    package <- Dependency.runtimeDependencyPackageFromWire packageWire
    requireCarriedProviderDependencyPackage package
    response <- Dependency.renderCarriedRuntimeDependencyProbeRefusal package nonce reason
    pure [response]

providerDependencyProbeResponseFromFields :: ByteString -> Text -> [ByteString] -> Either Text (Either Text Word64)
providerDependencyProbeResponseFromFields packageWire nonce fields = do
    package <- Dependency.runtimeDependencyPackageFromWire packageWire
    requireCarriedProviderDependencyPackage package
    case fields of
        [response] -> Dependency.verifyCarriedRuntimeDependencyProbeOutcome package nonce response
        _ -> Left "provider dependency probe response field count differs"

{- | Admit one provider probe request against every coordinate journaled by
the owning frame.  The decoded package is rebound under the owner's own plan
binding before any coordinate is opened, so a package naming another plan or
scope is refused first.  The package and nonce remain data; only the lexical
continuation supplied by the live owner can perform a probe.
-}
withAuthenticatedProviderDependencyProbeRequest ::
    ByteString ->
    Dependency.PlanBinding scope planId ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    [ByteString] ->
    (Text -> result) ->
    Either Text result
withAuthenticatedProviderDependencyProbeRequest packageWire binding resource frame origin generation journal receipt route now fields use = do
    carried <- Dependency.runtimeDependencyPackageFromWire packageWire
    requireProviderPackage carried
    package <- Dependency.rebindCarriedRuntimeDependencyPackage binding carried
    request <- case fields of
        [single] -> Right single
        _ -> Left "provider dependency probe request field count differs"
    _ <-
        Dependency.withProviderRuntimeDependencyPackage
            (Dependency.planBindingPlanDigest binding)
            (Dependency.planBindingScopeCommitment binding)
            resource
            frame
            origin
            generation
            journal
            receipt
            route
            now
            package
            id
    Dependency.withRuntimeDependencyProbeRequest package request use

{- | Bracket one caller-free provider reprobe kernel around its lexical live
probe. Installation in a Process channel is separate: the continuation sees
only a bounded data request handler, never the probe or backend authority.
-}
withProviderDependencyReprobeKernel ::
    ByteString ->
    Dependency.PlanBinding scope planId ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    IO (Either Text Word64) ->
    (([ByteString] -> IO (Either Text [ByteString])) -> IO result) ->
    IO result
withProviderDependencyReprobeKernel = withProviderDependencyReprobeKernelWithin providerProbeMicros

-- | 'withProviderDependencyReprobeKernel' under a caller-chosen probe deadline.
withProviderDependencyReprobeKernelWithin ::
    Int ->
    ByteString ->
    Dependency.PlanBinding scope planId ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    IO (Either Text Word64) ->
    (([ByteString] -> IO (Either Text [ByteString])) -> IO result) ->
    IO result
withProviderDependencyReprobeKernelWithin deadline packageWire binding resource frame origin generation journal receipt route now probe use = do
    consumed <- newMVar Set.empty
    use (answer consumed)
  where
    answer consumed fields =
        case withAuthenticatedProviderDependencyProbeRequest
            packageWire
            binding
            resource
            frame
            origin
            generation
            journal
            receipt
            route
            now
            fields
            id of
            Left failure -> pure (Left failure)
            Right nonce -> do
                admitted <- consumeProviderProbeNonce consumed nonce
                case admitted of
                    Left reason -> pure (providerDependencyProbeRefusalFields packageWire nonce reason)
                    Right () -> do
                        observed <- timeout deadline probe
                        case observed of
                            Nothing -> pure (providerDependencyProbeRefusalFields packageWire nonce "provider dependency probe timed out")
                            Just (Left reason) -> pure (providerDependencyProbeRefusalFields packageWire nonce reason)
                            Just (Right actual)
                                | actual == generation -> pure (providerDependencyProbeResponseFields packageWire nonce actual)
                                | otherwise -> pure (providerDependencyProbeRefusalFields packageWire nonce "provider dependency generation changed")

{- | Spend one bracket-local nonce, refusing a replay and the request past
the 64-nonce capacity. Both the caller-free kernel and the Process-owned
carrier endpoint use this one rule.
-}
consumeProviderProbeNonce :: MVar (Set.Set Text) -> Text -> IO (Either Text ())
consumeProviderProbeNonce consumed nonce = modifyMVar consumed $ \nonces ->
    if Set.member nonce nonces
        then pure (nonces, Left "provider dependency probe nonce was replayed")
        else
            if Set.size nonces >= providerProbeRequestLimit
                then pure (nonces, Left "provider dependency probe request limit was reached")
                else pure (Set.insert nonce nonces, Right ())

providerProbeRequestLimit :: Int
providerProbeRequestLimit = 64

{- | The probe deadline held at the owning endpoint, in microseconds. A live
observation runs the provider's own command line across the handoff hops, so
the bound is generous while staying under the control-frame deadline.
-}
providerProbeMicros :: Int
providerProbeMicros = 60 * 1000000

requireProviderPackage :: Dependency.CarriedRuntimeDependencyPackage -> Either Text ()
requireProviderPackage package =
    if Dependency.carriedRuntimeDependencyPackageDomain package == "provider"
        then Right ()
        else Left "provider dependency package domain mismatch"

requireCarriedProviderDependencyPackage :: Dependency.CarriedRuntimeDependencyPackage -> Either Text ()
requireCarriedProviderDependencyPackage package =
    if Dependency.carriedRuntimeDependencyPackageDomain package `elem` ["provider", "provider-share"]
        then Right ()
        else Left "carried provider dependency package domain mismatch"

-- | Exact request fields: canonical binding, then adapter wire.
recoveryRequestFields ::
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    Either HandoffError [ByteString]
recoveryRequestFields binding wire
    | recoveryWireDigest wire /= recoveryProjectionWireDigest binding =
        Left
            ( HandoffPayloadDigestMismatch
                (recoveryProjectionWireDigest binding)
                (recoveryWireDigest wire)
            )
    | otherwise = Right [renderRecoveryProjectionBinding binding, wire]

-- | Decode and validate the exact two fields carried by 'RecoveryRequestTag'.
recoveryRequestFromFields ::
    RootBroker scope brokerGeneration verb ->
    RecoveryProjectionBindingInput planDigest parentFrame childFrame ->
    [ByteString] ->
    ( forall recoveryWireDigest.
      RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
      ByteString ->
      result
    ) ->
    Either HandoffError result
recoveryRequestFromFields broker expected [bindingBytes, wire] use =
    either Left id $
        recoveryProjectionBindingFromWire broker expected bindingBytes $ \binding ->
            recoveryRequestFields binding wire >> Right (use binding wire)
recoveryRequestFromFields _ _ fields _ =
    Left (HandoffRecoveryFieldCount "request" 2 (length fields))

-- ---------------------------------------------------------------------------
-- Keys

{- | The root-only, long-lived project signing identity.

Its constructor and bytes are deliberately hidden. Provisioning code may load
the 32-byte Ed25519 seed from a protected file or validate provisioned bytes;
the receiving binary independently installs only the corresponding public key.
The offer and grant never carry either key.
-}
newtype ProjectSigningKey = ProjectSigningKey Ed25519.SecretKey

instance Show ProjectSigningKey where
    show _ = "ProjectSigningKey <redacted>"

-- | Validate a provisioned 32-byte Ed25519 signing seed.
projectSigningKeyFromBytes :: ByteString -> Either HandoffError ProjectSigningKey
projectSigningKeyFromBytes raw = case Ed25519.secretKey raw of
    CryptoFailed _ -> Left HandoffSigningKeyInvalid
    CryptoPassed key -> Right (ProjectSigningKey key)

{- | Load the root-only signing seed. Missing, unreadable, and malformed files
are typed refusals, and diagnostics never contain the file's contents.
Asynchronous exceptions propagate from the read.
-}
installedProjectSigningKey :: FilePath -> IO (Either HandoffError ProjectSigningKey)
installedProjectSigningKey path = do
    present <- doesFileExist path
    if not present
        then pure (Left (HandoffSigningKeyUnavailable ("no installed signing key at " <> Text.pack path)))
        else do
            loaded <- try (ByteString.readFile path) :: IO (Either IOException ByteString)
            pure $ case loaded of
                Left err ->
                    Left
                        ( HandoffSigningKeyUnavailable
                            ("failed to read " <> Text.pack path <> ": " <> firstLine (show err))
                        )
                Right raw -> projectSigningKeyFromBytes raw

{- | The project's public verification key, installed alongside the binary and
independent of any config.

It is deliberately *not* reachable from a 'HandoffOffer': a receiver that took
its verification key from the envelope would verify every well-formed forgery.
-}
newtype ProjectVerificationKey = ProjectVerificationKey Ed25519.PublicKey
    deriving (Eq)

instance Show ProjectVerificationKey where
    show _ = "ProjectVerificationKey <installed>"

-- | The raw public key bytes, for writing an installed key file.
verificationKeyBytes :: ProjectVerificationKey -> ByteString
verificationKeyBytes (ProjectVerificationKey key) = convert key

-- | Stable identity of the independently installed public key.
verificationKeyDigest :: ProjectVerificationKey -> Text
verificationKeyDigest = sha256Hex . verificationKeyBytes

-- | Derive the public half for independent installation.
projectSigningVerificationKey :: ProjectSigningKey -> ProjectVerificationKey
projectSigningVerificationKey (ProjectSigningKey secret) =
    ProjectVerificationKey (Ed25519.toPublic secret)

{- | Load the installed verification key from an absolute path. A missing,
unreadable, or wrong-length key file is a typed refusal — never a silently
skipped verification. Asynchronous exceptions propagate from the read.
-}
installedVerificationKey :: FilePath -> IO (Either HandoffError ProjectVerificationKey)
installedVerificationKey path = do
    present <- doesFileExist path
    if not present
        then pure (Left (HandoffVerificationKeyUnavailable ("no installed key at " <> Text.pack path)))
        else do
            loaded <- try (ByteString.readFile path) :: IO (Either IOException ByteString)
            pure $ case loaded of
                Left err ->
                    Left
                        ( HandoffVerificationKeyUnavailable
                            ("failed to read " <> Text.pack path <> ": " <> firstLine (show err))
                        )
                Right raw -> case Ed25519.publicKey raw of
                    CryptoFailed err ->
                        Left
                            ( HandoffVerificationKeyUnavailable
                                ("malformed key at " <> Text.pack path <> ": " <> Text.pack (show err))
                            )
                    CryptoPassed key -> Right (ProjectVerificationKey key)

{- | The root invocation's signing capability.

Constructed only by 'withRootBroker' from a verified
'RootInvocationAuthority'. The opaque value can be retained by its callback;
its operational lifetime is therefore enforced by the lock-held runtime guard:
every durable/signing operation on a retained broker refuses after the bracket,
and bracket finalization waits for any already-running operation before
expiring it. Its nominal indices prevent cross-scope, cross-generation, or
cross-verb coercion; they are not a claim that the value cannot be retained.
-}
data RootBroker scope brokerGeneration verb = RootBroker
    { brokerSecret :: Ed25519.SecretKey
    , brokerPublic :: Ed25519.PublicKey
    , brokerEpochValue :: Word64
    , brokerVerbName :: Text
    , brokerProjectName :: Text
    , brokerScopeTag :: Text
    , brokerRecoveryBatchKind :: Maybe HandoffPayloadKind
    , brokerStoreIdentity :: Text
    , brokerProtectedStore :: ProtectedStore
    , brokerLifetime :: MVar BrokerLifetime
    }

data BrokerLifetime
    = BrokerLifetimeActive
    | BrokerLifetimeExpired

type role RootBroker nominal nominal nominal

instance Show (RootBroker scope brokerGeneration verb) where
    show broker = "RootBroker <signing> " <> show (brokerEpochValue broker)

-- | The public half a child binary must have installed to verify this broker.
rootBrokerVerificationKey :: RootBroker scope brokerGeneration verb -> ProjectVerificationKey
rootBrokerVerificationKey = ProjectVerificationKey . brokerPublic

{- | Opaque identity of one route to a live root broker.

It retains only the root-owned coordinates needed to refine bindings returned
over a relay and the digest of the independently provisioned verification key.
It contains neither the signing key nor the protected store. A route can come
only from the live root or from an already verified parent handoff.
-}
data BrokerRoute scope brokerGeneration = BrokerRoute
    { routeInstalledProject :: Text
    , routeScopeTag :: Text
    , routeStoreIdentity :: Text
    , routeBrokerGeneration :: Word64
    , routeVerb :: Text
    , routeVerificationKeyDigest :: ByteString
    , routeCurrentFrame :: Maybe Text
    }

type role BrokerRoute nominal nominal

instance Show (BrokerRoute scope brokerGeneration) where
    show _ = "BrokerRoute <verified root identity>"

-- | Derive the route identity directly from the live root broker.
rootBrokerRoute :: RootBroker scope brokerGeneration verb -> BrokerRoute scope brokerGeneration
rootBrokerRoute broker =
    BrokerRoute
        { routeInstalledProject = brokerProjectName broker
        , routeScopeTag = brokerScopeTag broker
        , routeStoreIdentity = brokerStoreIdentity broker
        , routeBrokerGeneration = brokerEpochValue broker
        , routeVerb = brokerVerbName broker
        , routeVerificationKeyDigest =
            TextEncoding.encodeUtf8
                (verificationKeyDigest (rootBrokerVerificationKey broker))
        , routeCurrentFrame = Nothing
        }

-- | The installed verification-key digest a child offer advertises.
brokerRouteVerificationKeyDigest :: BrokerRoute scope brokerGeneration -> ByteString
brokerRouteVerificationKeyDigest = routeVerificationKeyDigest

-- | The authenticated frame holding a relayed route; absent only at the root.
brokerRouteCurrentFrame :: BrokerRoute scope brokerGeneration -> Maybe Text
brokerRouteCurrentFrame = routeCurrentFrame

{- | Run an action with the independently provisioned project signer, narrowed
to one verified root invocation's project, epoch, and verb.

The resulting broker exists only inside the continuation. Unlike the previous
ephemeral-key design, a child can authenticate it against a public key that was
installed independently of this invocation and its handoff envelope.
-}
withRootBroker ::
    HandoffScope scope ->
    ProtectedStore ->
    ProjectSigningKey ->
    RootInvocationAuthority scope brokerGeneration verb ->
    (RootBroker scope brokerGeneration verb -> IO result) ->
    IO (Either HandoffError result)
withRootBroker scope store (ProjectSigningKey secret) root use
    | handoffScopeProject scope /= rootAuthorityProjectName root =
        pure (Left (HandoffBindingMismatch "the scope evidence names a different installed project than the root authority"))
    | storeIdentity /= rootAuthorityStoreIdentity root =
        pure (Left (HandoffBindingMismatch "the protected store does not belong to the root authority"))
    | otherwise = do
        lifetime <- newMVar BrokerLifetimeActive
        let broker =
                RootBroker
                    { brokerSecret = secret
                    , brokerPublic = Ed25519.toPublic secret
                    , brokerEpochValue = brokerEpochWord (rootAuthorityEpoch root)
                    , brokerVerbName = projectVerbName (rootAuthorityVerb root)
                    , brokerProjectName = rootAuthorityProjectName root
                    , brokerScopeTag = handoffScopeTag scope
                    , brokerRecoveryBatchKind = Nothing
                    , brokerStoreIdentity = storeIdentity
                    , brokerProtectedStore = store
                    , brokerLifetime = lifetime
                    }
        result <- use broker `finally` expireRootBroker broker
        pure (Right result)
  where
    storeIdentity = protectedStoreIdentityText (protectedStoreIdentity store)

-- | Use the run's exact reopened Destroy authority for its recovery handoff.
withAbandonedHarnessDestroyBrokerKernel ::
    AbandonedHarnessHandoffScope projectId runId brokerGeneration ->
    ProtectedStore ->
    ProjectSigningKey ->
    ( HandoffScope (Harness projectId runId) ->
      RootBroker (Harness projectId runId) brokerGeneration VerbDestroy ->
      IO result
    ) ->
    IO (Either HandoffError result)
withAbandonedHarnessDestroyBrokerKernel (AbandonedHarnessHandoffScope project run root) store key use =
    case validateAuthenticatedRootScopeKindRun "harness" run of
        Left failure -> pure (Left failure)
        Right () -> withRootBroker scope store key root $ \broker ->
            use scope broker{brokerRecoveryBatchKind = Just RecoveredFrameAdapterWire}
  where
    scope = ReceivedHarnessHandoffScope project run

-- | Sign only the configless batch for an admitted Production migration reverse.
withProductionMigrationReverseBrokerKernel ::
    ProductionMigrationHandoffScope projectId brokerGeneration verb ->
    ProtectedStore ->
    ProjectSigningKey ->
    (HandoffScope (Production projectId) -> RootBroker (Production projectId) brokerGeneration verb -> IO result) ->
    IO (Either HandoffError result)
withProductionMigrationReverseBrokerKernel (ProductionMigrationHandoffScope project root) store key use
    | projectVerbName (rootAuthorityVerb root) `notElem` ["down", "destroy"] =
        pure (Left (HandoffBindingMismatch "a Production migration batch requires Down or Destroy"))
    | otherwise =
        withRootBroker scope store key root $ \broker ->
            use scope broker{brokerRecoveryBatchKind = Just ProductionMigrationFrameWire}
  where
    scope = productionHandoffScope project

withActiveRootBroker ::
    RootBroker scope brokerGeneration verb ->
    IO (Either HandoffError result) ->
    IO (Either HandoffError result)
withActiveRootBroker broker action =
    modifyMVar (brokerLifetime broker) $ \lifetime -> case lifetime of
        BrokerLifetimeExpired ->
            pure (BrokerLifetimeExpired, Left HandoffBrokerExpired)
        BrokerLifetimeActive -> do
            result <- action
            pure (BrokerLifetimeActive, result)

expireRootBroker :: RootBroker scope brokerGeneration verb -> IO ()
expireRootBroker broker =
    modifyMVar_ (brokerLifetime broker) (const (pure BrokerLifetimeExpired))

-- ---------------------------------------------------------------------------
-- Rooted payload binding

rootedPayloadBindingDomain :: ByteString
rootedPayloadBindingDomain = "hostbootstrap/rooted-payload-binding/v1"

-- | Digest of the complete authenticated payload carried by this edge.
rootedPayloadDigest :: RootedPayloadBinding scope brokerGeneration -> Text
rootedPayloadDigest = Rooted.payloadDigestText . Rooted.rootedPayloadDigestKernel

-- | Digest of the exact child-config bytes inside that complete payload.
rootedChildConfigDigest :: RootedPayloadBinding scope brokerGeneration -> Text
rootedChildConfigDigest = Rooted.childConfigDigestText . Rooted.rootedChildConfigDigestKernel

-- | Canonical signed wire retained in the Offer authentication field.
renderRootedPayloadBinding ::
    RootedPayloadBinding scope brokerGeneration ->
    ByteString
renderRootedPayloadBinding = Rooted.renderRootedPayloadBindingKernel

{- | Sign one ordinary config binding under the live root broker.

The hidden first argument prevents a public caller from selecting signing
inputs.  Recovery deliberately refuses here.  The separate
'signRecoveryChildPackageBindingKernel' derives both claims from one checked
canonical package.
-}
signRootedPayloadBindingKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    ByteString ->
    IO (Either HandoffError (RootedPayloadBinding scope brokerGeneration))
{-# OPAQUE signRootedPayloadBindingKernel #-}
signRootedPayloadBindingKernel kernel =
    kernel `seq` consumeRecoverySigningKernel kernel sign
  where
    sign broker offer childConfig =
        withActiveRootBroker broker $
            case validateRootedConfigSigning broker offer childConfig of
                Left failure -> pure (Left failure)
                Right (edge, payloadDigest, configDigest) ->
                    case rootedUnsigned edge payloadDigest configDigest of
                        Left failure -> pure (Left failure)
                        Right unsigned -> do
                            let signature =
                                    convert
                                        ( Ed25519.sign
                                            (brokerSecret broker)
                                            (brokerPublic broker)
                                            ( rootedPayloadSignedMaterial
                                                (rootBrokerVerificationKey broker)
                                                unsigned
                                            )
                                        )
                            _ <- evaluate (ByteString.length signature)
                            pure
                                ( rootedFailure
                                    ( Rooted.rootedPayloadBindingKernel
                                        edge
                                        payloadDigest
                                        configDigest
                                        signature
                                    )
                                )

validateRootedConfigSigning ::
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    ByteString ->
    Either HandoffError (ByteString, Rooted.PayloadDigest, Rooted.ChildConfigDigest)
validateRootedConfigSigning broker offer childConfig = do
    let binding = handoffOfferBinding offer
        payload = offerPayload offer
        payloadDigest = childConfigDigest payload
        configDigest = childConfigDigest childConfig
    _ <- brokerRelay broker binding
    requireRooted
        (handoffPayloadKind binding == NarrowedProjectConfig)
        "recovery signing requires canonical RecoveryChildPackage admission"
    requireRooted (not (ByteString.null payload)) "the complete payload is empty"
    requireRooted (not (ByteString.null childConfig)) "the child config is empty"
    requireRooted
        (payload == childConfig)
        "a config payload and its child config are not the same exact bytes"
    requireRooted
        (handoffChildConfigDigest binding == payloadDigest)
        "the immediate edge does not bind the complete payload digest"
    checkedPayloadDigest <- rootedFailure (Rooted.mkPayloadDigest payloadDigest)
    checkedConfigDigest <- rootedFailure (Rooted.mkChildConfigDigest configDigest)
    pure (renderHandoffBinding binding, checkedPayloadDigest, checkedConfigDigest)

{- | Verify rooted bytes only after the exact ordinary one-use handoff.

For a config edge this also proves payload/config byte identity.  For a
recovery edge it authenticates two distinct root claims but alone grants no
config admission; 'withVerifiedRecoveryChildPackage' independently reverifies
this value and recomputes the package-field digest before admission.
-}
withVerifiedRootedPayloadBinding ::
    VerifiedHandoff scope brokerGeneration ->
    ByteString ->
    (RootedPayloadBinding scope brokerGeneration -> result) ->
    Either HandoffError result
withVerifiedRootedPayloadBinding verified raw use = do
    rooted <- rootedFailure (Rooted.rootedPayloadBindingFromWireKernel raw)
    let binding = verifiedHandoffBinding verified
        payloadDigest = childConfigDigest (verifiedHandoffPayload verified)
        claimedPayloadDigest = rootedPayloadDigest rooted
        claimedConfigDigest = rootedChildConfigDigest rooted
    requireRooted
        (Rooted.rootedPayloadBindingEdgeKernel rooted == renderHandoffBinding binding)
        "the rooted edge is not the verified one-use edge"
    requireRooted
        (claimedPayloadDigest == handoffChildConfigDigest binding)
        "the rooted payload digest differs from the immediate edge"
    if claimedPayloadDigest /= payloadDigest
        then Left (HandoffPayloadDigestMismatch claimedPayloadDigest payloadDigest)
        else pure ()
    requireRooted
        (not (ByteString.null (verifiedHandoffPayload verified)))
        "the complete payload is empty"
    if isRecoveryPayloadKind (handoffPayloadKind binding)
        then
            requireRooted
                (claimedConfigDigest /= claimedPayloadDigest)
                "a recovery payload has conflated payload and child-config digests"
        else
            requireRooted
                (claimedConfigDigest == claimedPayloadDigest)
                "a config payload has different payload and child-config digests"
    verifyRootedPayloadSignature (verifiedProjectKey verified) rooted
    pure (use rooted)

verifyRootedPayloadSignature ::
    ProjectVerificationKey ->
    RootedPayloadBinding scope brokerGeneration ->
    Either HandoffError ()
verifyRootedPayloadSignature key@(ProjectVerificationKey public) rooted =
    case Ed25519.signature (Rooted.rootedPayloadSignatureKernel rooted) of
        CryptoFailed _ -> Left HandoffRootedSignatureInvalid
        CryptoPassed signature
            | Ed25519.verify
                public
                ( rootedPayloadSignedMaterial
                    key
                    (Rooted.renderRootedPayloadUnsignedKernel rooted)
                )
                signature ->
                Right ()
            | otherwise -> Left HandoffRootedSignatureInvalid

rootedPayloadSignedMaterial :: ProjectVerificationKey -> ByteString -> ByteString
rootedPayloadSignedMaterial key unsigned =
    frameWire rootedPayloadBindingDomain
        <> frameWire (TextEncoding.encodeUtf8 (verificationKeyDigest key))
        <> frameWire unsigned

rootedUnsigned :: ByteString -> Rooted.PayloadDigest -> Rooted.ChildConfigDigest -> Either HandoffError ByteString
rootedUnsigned edge payloadDigest configDigest =
    rootedFailure
        (Rooted.renderRootedPayloadUnsignedPartsKernel edge payloadDigest configDigest)

rootedFailure :: Either Text result -> Either HandoffError result
rootedFailure = either (Left . HandoffBindingMismatch . ("rooted payload binding " <>)) Right

requireRooted :: Bool -> Text -> Either HandoffError ()
requireRooted True _ = Right ()
requireRooted False detail = Left (HandoffBindingMismatch detail)

-- ---------------------------------------------------------------------------
-- Canonical recovery child package

-- | Canonical two-frame recovery package bytes.
renderRecoveryChildPackage :: RecoveryChildPackage -> ByteString
renderRecoveryChildPackage = Recovery.renderRecoveryChildPackageKernel

{- | Sign a recovery package whose exact bytes are already carried by an offer.

The caller supplies neither digest nor a separate child configuration. Both
claims are derived from the checked package, and the hidden first argument
keeps package signing behind the package-owned recovery admission.
-}
signRecoveryChildPackageBindingKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    RecoveryChildPackage ->
    IO (Either HandoffError (RootedPayloadBinding scope brokerGeneration))
{-# OPAQUE signRecoveryChildPackageBindingKernel #-}
signRecoveryChildPackageBindingKernel kernel =
    kernel `seq` consumeRecoverySigningKernel kernel sign
  where
    sign broker offer package =
        withActiveRootBroker broker $
            case validateRecoveryChildPackageSigning broker offer package of
                Left failure -> pure (Left failure)
                Right (edge, payloadDigest, configDigest) ->
                    case rootedUnsigned edge payloadDigest configDigest of
                        Left failure -> pure (Left failure)
                        Right unsigned -> do
                            let signature =
                                    convert
                                        ( Ed25519.sign
                                            (brokerSecret broker)
                                            (brokerPublic broker)
                                            ( rootedPayloadSignedMaterial
                                                (rootBrokerVerificationKey broker)
                                                unsigned
                                            )
                                        )
                            _ <- evaluate (ByteString.length signature)
                            pure
                                ( rootedFailure
                                    ( Rooted.rootedPayloadBindingKernel
                                        edge
                                        payloadDigest
                                        configDigest
                                        signature
                                    )
                                )

requireRecoveryBatchBroker :: RootBroker scope brokerGeneration verb -> HandoffPayloadKind -> Either HandoffError ()
requireRecoveryBatchBroker broker kind
    | brokerRecoveryBatchKind broker == Just kind = Right ()
    | kind == ProductionMigrationFrameWire =
        Left (HandoffBindingMismatch "a Production resource batch requires the admitted migration reverse signer")
    | otherwise =
        Left (HandoffBindingMismatch "a recovered resource batch requires the abandoned Harness Destroy signer")

validateRecoveryChildPackageSigning ::
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    RecoveryChildPackage ->
    Either HandoffError (ByteString, Rooted.PayloadDigest, Rooted.ChildConfigDigest)
validateRecoveryChildPackageSigning broker offer package =
    Recovery.withRecoveryChildPackageKernel package $ \childConfig adapter -> do
        let binding = handoffOfferBinding offer
            packageBytes = renderRecoveryChildPackage package
            payloadDigest = childConfigDigest packageBytes
            configDigest = childConfigDigest childConfig
        _ <- brokerRelay broker binding
        requireRooted
            (isRecoveryPayloadKind (handoffPayloadKind binding))
            "a recovery child package requires a recovery-adapter-wire edge"
        if Recovery.isRecoveredFrameBatchWireKernel adapter
            then requireRecoveryBatchBroker broker (handoffPayloadKind binding)
            else
                requireRooted
                    (handoffPayloadKind binding /= ProductionMigrationFrameWire)
                    "a Production migration frame binding requires an exact resource batch"
        requireRooted
            (offerPayload offer == packageBytes)
            "the recovery offer does not carry the exact canonical package"
        requireRooted
            (handoffChildConfigDigest binding == payloadDigest)
            "the immediate edge does not bind the complete recovery package"
        requireRooted
            (payloadDigest /= configDigest)
            "a recovery package has conflated package and child-config digests"
        checkedPayloadDigest <- rootedFailure (Rooted.mkPayloadDigest payloadDigest)
        checkedConfigDigest <- rootedFailure (Rooted.mkChildConfigDigest configDigest)
        pure (renderHandoffBinding binding, checkedPayloadDigest, checkedConfigDigest)

{- | Admit recovery package fields only after both authentication layers agree.

The supplied rooted value is descriptive despite its opaque type: it is
rendered and verified again against this exact one-use handoff and its installed
key before the canonical package is decoded from the already verified payload.
-}
withVerifiedRecoveryChildPackage ::
    VerifiedHandoff scope brokerGeneration ->
    RootedPayloadBinding scope brokerGeneration ->
    (RecoveryChildPackage -> ByteString -> ByteString -> result) ->
    Either HandoffError result
withVerifiedRecoveryChildPackage verified suppliedRooted use = do
    rooted <-
        withVerifiedRootedPayloadBinding
            verified
            (renderRootedPayloadBinding suppliedRooted)
            id
    let binding = verifiedHandoffBinding verified
        packageBytes = verifiedHandoffPayload verified
    requireRooted
        (isRecoveryPayloadKind (handoffPayloadKind binding))
        "the authenticated payload is not a recovery child package"
    package <-
        recoveryPackageFailure
            (Recovery.recoveryChildPackageFromWireKernel packageBytes)
    requireRooted
        (renderRecoveryChildPackage package == packageBytes)
        "the recovery package is not the exact authenticated payload"
    requireRooted
        (Rooted.rootedPayloadBindingEdgeKernel rooted == renderHandoffBinding binding)
        "the recovery package rooted edge is not the verified one-use edge"
    Recovery.withRecoveryChildPackageKernel package $ \childConfig adapter -> do
        requireRooted
            (rootedPayloadDigest rooted == childConfigDigest packageBytes)
            "the rooted payload digest does not name the recovery package"
        requireRooted
            (rootedChildConfigDigest rooted == childConfigDigest childConfig)
            "the rooted child-config digest does not name the package field"
        pure (use package childConfig adapter)

recoveryPackageFailure :: Either Text result -> Either HandoffError result
recoveryPackageFailure =
    either (Left . HandoffBindingMismatch . ("recovery child package " <>)) Right

-- ---------------------------------------------------------------------------
-- Rooted lifecycle response authentication

rootedLifecycleResponseSigningDomain :: ByteString
rootedLifecycleResponseSigningDomain = "hostbootstrap/rooted-lifecycle-response/v1"

-- | Render one complete descriptive response, including its signature.
renderRootedLifecycleResponse :: RootedLifecycleResponse -> ByteString
renderRootedLifecycleResponse = Rooted.renderRootedLifecycleResponseKernel

{- | Sign one exact canonical response under the still-live root broker.

The hidden admission is consumed at partial application.  Request decoding,
structural pairing, and the lifecycle-report join all occur while the broker is
live; the caller never selects a signing domain or arbitrary transcript.
-}
signRootedLifecycleResponseKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    ByteString ->
    ByteString ->
    IO (Either HandoffError RootedLifecycleResponse)
{-# OPAQUE signRootedLifecycleResponseKernel #-}
signRootedLifecycleResponseKernel kernel =
    kernel `seq` consumeRootedLifecycleResponseSigningKernel kernel sign
  where
    sign broker exactRequest canonicalUnsigned =
        withActiveRootBroker broker $
            case rootedLifecycleUnsignedPair exactRequest canonicalUnsigned of
                Left failure -> pure (Left failure)
                Right report -> case validateRootedLifecycleResponseReport report of
                    Left failure -> pure (Left failure)
                    Right () -> do
                        let signature =
                                convert
                                    ( Ed25519.sign
                                        (brokerSecret broker)
                                        (brokerPublic broker)
                                        ( rootedLifecycleResponseSignedMaterial
                                            (rootBrokerVerificationKey broker)
                                            exactRequest
                                            canonicalUnsigned
                                        )
                                    )
                        _ <- evaluate (ByteString.length signature)
                        case rootedLifecycleFailure
                            (Rooted.rootedLifecycleResponseFromUnsignedKernel canonicalUnsigned signature) of
                            Left failure -> pure (Left failure)
                            Right response -> pure (Right response)

{- | Verify one response against an independently installed key and request.

The callback is entered only after canonical decoding and pairing, signature
verification, and any required canonical lifecycle-report validation.
-}
withVerifiedRootedLifecycleResponse ::
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    (RootedLifecycleResponse -> result) ->
    Either HandoffError result
withVerifiedRootedLifecycleResponse key exactRequest signedWire use = do
    request <- rootedLifecycleRequestFromExactWire exactRequest
    response <- rootedLifecycleFailure (Rooted.rootedLifecycleResponseFromWireKernel signedWire)
    report <-
        rootedLifecycleFailure
            ( Rooted.rootedLifecycleResponsePairKernel
                (childConfigDigest exactRequest)
                request
                response
            )
    verifyRootedLifecycleResponseSignature key exactRequest response
    validateRootedLifecycleResponseReport report
    pure (enterRootedLifecycleResponseFold response use)

enterRootedLifecycleResponseFold :: RootedLifecycleResponse -> (RootedLifecycleResponse -> result) -> result
enterRootedLifecycleResponseFold response use =
    Rooted.withRootedLifecycleResponseKernel response opened prepared post post post textPost textPost
  where
    accepted = use response
    opened _ _ _ _ _ _ = accepted
    prepared _ _ _ _ _ _ _ _ _ _ _ = accepted
    post _ _ _ _ _ _ _ _ = accepted
    textPost _ _ _ _ _ _ _ _ = accepted

rootedLifecycleUnsignedPair ::
    ByteString ->
    ByteString ->
    Either HandoffError (Maybe ByteString)
rootedLifecycleUnsignedPair exactRequest unsigned = do
    request <- rootedLifecycleRequestFromExactWire exactRequest
    rootedLifecycleFailure
        ( Rooted.rootedLifecycleUnsignedResponsePairKernel
            (childConfigDigest exactRequest)
            request
            unsigned
        )

rootedLifecycleRequestFromExactWire ::
    ByteString ->
    Either HandoffError Rooted.RootedLifecycleRequest
rootedLifecycleRequestFromExactWire =
    rootedLifecycleFailure . Rooted.rootedLifecycleRequestFromWireKernel

verifyRootedLifecycleResponseSignature ::
    ProjectVerificationKey ->
    ByteString ->
    RootedLifecycleResponse ->
    Either HandoffError ()
verifyRootedLifecycleResponseSignature (ProjectVerificationKey public) exactRequest response =
    case Ed25519.signature (Rooted.rootedLifecycleResponseSignatureKernel response) of
        CryptoFailed _ -> Left HandoffRootedLifecycleSignatureInvalid
        CryptoPassed signature
            | Ed25519.verify
                public
                ( rootedLifecycleResponseSignedMaterial
                    (ProjectVerificationKey public)
                    exactRequest
                    (Rooted.renderRootedLifecycleUnsignedResponseKernel response)
                )
                signature ->
                Right ()
            | otherwise -> Left HandoffRootedLifecycleSignatureInvalid

rootedLifecycleResponseSignedMaterial ::
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    ByteString
rootedLifecycleResponseSignedMaterial key exactRequest unsigned =
    ByteString.concat
        [ frameWire rootedLifecycleResponseSigningDomain
        , frameWire (TextEncoding.encodeUtf8 (verificationKeyDigest key))
        , frameWire exactRequest
        , frameWire unsigned
        ]

validateRootedLifecycleResponseReport :: Maybe ByteString -> Either HandoffError ()
validateRootedLifecycleResponseReport Nothing = Right ()
validateRootedLifecycleResponseReport (Just report) = validateLifecycleReport report

rootedLifecycleFailure :: Either Text result -> Either HandoffError result
rootedLifecycleFailure =
    either (Left . HandoffBindingMismatch . ("rooted lifecycle response " <>)) Right

-- ---------------------------------------------------------------------------
-- Recovery-wire signing

recoveryWireDomain :: ByteString
recoveryWireDomain = "hostbootstrap/recovery-wire/v1"

-- | Opaque recovery-domain signature; response bytes are not verification.
newtype RecoveryWireGrant scope brokerGeneration verb planDigest parentFrame childFrame recoveryWireDigest
    = RecoveryWireGrant ByteString
    deriving (Eq)

type role RecoveryWireGrant nominal nominal nominal nominal nominal nominal nominal

-- | Exact signature bytes carried by 'RecoveryResponseTag'.
recoveryWireGrantSignature ::
    RecoveryWireGrant
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString
recoveryWireGrantSignature (RecoveryWireGrant signature) = signature

-- | Structurally adopt a response; cryptographic verification remains separate.
recoveryWireGrantFromSignature ::
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    Either
        HandoffError
        ( RecoveryWireGrant
            scope
            brokerGeneration
            verb
            planDigest
            parentFrame
            childFrame
            recoveryWireDigest
        )
recoveryWireGrantFromSignature binding signature
    | ByteString.length signature /= recoverySignatureBytes =
        Left (HandoffRecoverySignatureLength recoverySignatureBytes (ByteString.length signature))
    | otherwise = binding `seq` Right (RecoveryWireGrant signature)

recoverySignatureBytes :: Int
recoverySignatureBytes = 64

-- | The exact one field of 'RecoveryResponseTag'.
recoveryResponseFields ::
    RecoveryWireGrant
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    [ByteString]
recoveryResponseFields grant = [recoveryWireGrantSignature grant]

-- | Decode the exact one field carried by 'RecoveryResponseTag'.
recoveryResponseFromFields ::
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    [ByteString] ->
    Either
        HandoffError
        ( RecoveryWireGrant
            scope
            brokerGeneration
            verb
            planDigest
            parentFrame
            childFrame
            recoveryWireDigest
        )
recoveryResponseFromFields binding [signature] = recoveryWireGrantFromSignature binding signature
recoveryResponseFromFields _ fields =
    Left (HandoffRecoveryFieldCount "response" 1 (length fields))

{- | Sign one exact plan-admitted recovery envelope.

The first argument is a Cabal-hidden capability.  It is consumed strictly by
partial application, before the broker, admission action, binding, or adapter
wire can be inspected.  The remaining operation runs under one uninterrupted
live-broker guard: root-derived binding and candidate-wire validation precede
the plan admission callback, the callback returns the exact expected adapter
bytes, byte equality precedes signing, and the cryptographic result is forced
before the guard closes.
-}
signRecoveryWireKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    IO (Either rejection ByteString) ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    IO
        ( Either
            HandoffError
            ( Either
                rejection
                ( RecoveryWireGrant
                    scope
                    brokerGeneration
                    verb
                    planDigest
                    parentFrame
                    childFrame
                    recoveryWireDigest
                )
            )
        )
signFailedUpRecoveryWireKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration VerbUp ->
    IO (Either rejection ByteString) ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        VerbUp
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    IO
        ( Either
            HandoffError
            ( Either
                rejection
                ( RecoveryWireGrant
                    scope
                    brokerGeneration
                    VerbUp
                    planDigest
                    parentFrame
                    childFrame
                    recoveryWireDigest
                )
            )
        )
{-# OPAQUE signRecoveryWireKernel #-}
signRecoveryWireKernel = signRecoveryWireWithAdmission False

-- Only the prepared failed-Up reverse coordinator may use this private-kernel route.
signFailedUpRecoveryWireKernel = signRecoveryWireWithAdmission True

signRecoveryWireWithAdmission ::
    Bool ->
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    IO (Either rejection ByteString) ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    IO
        ( Either
            HandoffError
            ( Either
                rejection
                ( RecoveryWireGrant
                    scope
                    brokerGeneration
                    verb
                    planDigest
                    parentFrame
                    childFrame
                    recoveryWireDigest
                )
            )
        )
signRecoveryWireWithAdmission allowFailedUp kernel =
    kernel `seq` consumeRecoverySigningKernel kernel sign
  where
    sign broker admission binding wire =
        withActiveRootBroker broker $
            case validateRecoverySigningEnvelopeActive allowFailedUp broker binding wire of
                Left failure -> pure (Left failure)
                Right () -> do
                    admitted <- admission
                    case admitted of
                        Left rejection -> pure (Right (Left rejection))
                        Right expectedWire
                            | expectedWire /= wire ->
                                pure
                                    ( Left
                                        ( HandoffPayloadDigestMismatch
                                            (recoveryWireDigest expectedWire)
                                            (recoveryWireDigest wire)
                                        )
                                    )
                            | otherwise ->
                                fmap (fmap Right) (signValidatedRecoveryWireActive broker binding wire)

validateRecoverySigningEnvelopeActive ::
    Bool ->
    RootBroker scope brokerGeneration verb ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    Either HandoffError ()
validateRecoverySigningEnvelopeActive allowFailedUp broker binding wire
    | brokerVerbName broker /= "down" && brokerVerbName broker /= "destroy" && not (allowFailedUp && brokerVerbName broker == "up") =
        Left (HandoffRecoveryVerbInvalid (brokerVerbName broker))
    | recoveryProjectionInstalledProject binding /= brokerProjectName broker =
        Left (HandoffBindingMismatch "the recovery projection names a different installed project than the live root broker")
    | recoveryProjectionScope binding /= brokerScopeTag broker =
        Left (HandoffBindingMismatch "the recovery projection names a different scope than the live root broker")
    | recoveryProjectionStoreIdentity binding /= brokerStoreIdentity broker =
        Left (HandoffBindingMismatch "the recovery projection names a different protected store than the live root broker")
    | recoveryProjectionBrokerGeneration binding /= brokerEpochValue broker =
        Left (HandoffBindingMismatch "the recovery projection names a different broker generation than the live root broker")
    | recoveryProjectionVerb binding /= brokerVerbName broker =
        Left (HandoffBindingMismatch "the recovery projection names a different verb than the live root broker")
    | ByteString.null wire =
        Left (HandoffBindingMismatch "the recovery adapter wire is empty")
    | recoveryWireDigest wire /= recoveryProjectionWireDigest binding =
        Left
            ( HandoffPayloadDigestMismatch
                (recoveryProjectionWireDigest binding)
                (recoveryWireDigest wire)
            )
    | otherwise = Right ()

signValidatedRecoveryWireActive ::
    RootBroker scope brokerGeneration verb ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    IO
        ( Either
            HandoffError
            ( RecoveryWireGrant
                scope
                brokerGeneration
                verb
                planDigest
                parentFrame
                childFrame
                recoveryWireDigest
            )
        )
signValidatedRecoveryWireActive broker binding wire = do
    let signature =
            convert
                ( Ed25519.sign
                    (brokerSecret broker)
                    (brokerPublic broker)
                    (recoverySignedMaterial (rootBrokerVerificationKey broker) binding wire)
                )
    -- Do not let the pure cryptographic thunk escape the lifetime lock.
    _ <- evaluate (ByteString.length signature)
    pure (Right (RecoveryWireGrant signature))

recoverySignedMaterial ::
    ProjectVerificationKey ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    ByteString ->
    ByteString
recoverySignedMaterial key binding wire =
    ByteString.concat
        [ frameWire recoveryWireDomain
        , frameWire (TextEncoding.encodeUtf8 (verificationKeyDigest key))
        , frameWire (renderRecoveryProjectionBinding binding)
        , frameWire wire
        ]

{- | What an immediate parent is given: the binding it may carry, and nothing
else.

There is deliberately no field here from which a signature can be produced. A
parent relays; the root signs.
-}
newtype BrokerRelay scope brokerGeneration
    = BrokerRelay (HandoffBinding scope brokerGeneration)
    deriving (Eq, Show)

type role BrokerRelay nominal nominal

-- | Hand a parent the relay for one edge.
brokerRelay ::
    RootBroker scope brokerGeneration verb ->
    HandoffBinding scope brokerGeneration ->
    Either HandoffError (BrokerRelay scope brokerGeneration)
brokerRelay broker binding
    | handoffInstalledProject binding /= brokerProjectName broker =
        Left
            ( HandoffBindingMismatch
                "the binding names a different installed project than the live root broker"
            )
    | handoffBrokerGeneration binding /= brokerEpochValue broker =
        Left
            ( HandoffBindingMismatch
                "the binding names a different broker generation than the live root broker"
            )
    | handoffStoreIdentity binding /= brokerStoreIdentity broker =
        Left
            ( HandoffBindingMismatch
                "the binding names a different protected store than the live root broker"
            )
    | handoffScope binding /= brokerScopeTag broker =
        Left
            ( HandoffBindingMismatch
                "the binding names a different scope than the live root broker"
            )
    | handoffVerb binding /= brokerVerbName broker =
        Left
            ( HandoffBindingMismatch
                "the binding names a different verb than the root invocation authorized"
            )
    | otherwise = Right (BrokerRelay binding)

-- | The binding a relay carries. Descriptive; it authorizes nothing on its own.
relayBinding :: BrokerRelay scope brokerGeneration -> HandoffBinding scope brokerGeneration
relayBinding (BrokerRelay binding) = binding

{- | Refine an edge returned over a relay against the already authenticated
route that carried it.

When an opening request is available, every caller-controlled binding field is
also compared with that exact request before the typed relay is constructed.
For a later grant request, @Nothing@ still checks all root-owned coordinates;
the root's durable registered-edge record then checks the complete binding and
token transcript before signing.
-}
brokerRelayFromRouteWire ::
    BrokerRoute scope brokerGeneration ->
    Maybe HandoffBindingInput ->
    ByteString ->
    Either HandoffError (BrokerRelay scope brokerGeneration)
brokerRelayFromRouteWire route expected raw = do
    binding <- decodeHandoffBinding raw
    requireRouteField
        "installed project"
        (handoffInstalledProject binding == routeInstalledProject route)
    requireRouteField "scope" (handoffScope binding == routeScopeTag route)
    requireRouteField
        "protected store"
        (handoffStoreIdentity binding == routeStoreIdentity route)
    requireRouteField
        "broker generation"
        (handoffBrokerGeneration binding == routeBrokerGeneration route)
    requireRouteField "verb" (handoffVerb binding == routeVerb route)
    case expected of
        Nothing -> pure ()
        Just input -> do
            requireRouteField "specification digest" (handoffSpecDigest binding == requestedSpecDigest input)
            requireRouteField "payload kind" (handoffPayloadKind binding == requestedPayloadKind input)
            requireRouteField "plan revision" (handoffPlanRevision binding == requestedPlanRevision input)
            requireRouteField "parent frame" (handoffParentFrame binding == requestedParentFrame input)
            requireRouteField "child frame" (handoffChildFrame binding == requestedChildFrame input)
            requireRouteField "child config digest" (handoffChildConfigDigest binding == requestedChildConfigDigest input)
            requireRouteField "phase" (handoffPhase binding == requestedPhase input)
            requireRouteField "parent lineage" (handoffParentLineage binding == requestedParentLineage input)
    pure (BrokerRelay binding)
  where
    requireRouteField _ True = Right ()
    requireRouteField fieldName False =
        Left
            ( HandoffBindingMismatch
                ("the relayed binding's " <> fieldName <> " does not match its authenticated route or opening request")
            )

{- | Open one edge the root intends to hand off: mint its one-time token,
build its canonical binding, and record the edge durably before anyone can ask
for a grant over it.

This is what makes relaying *weaker* than signing. Without it, a root that
signs any well-formed request it receives has given an intermediate frame the
signer's power one message removed: the intermediary could name an edge the
root never planned — a different child frame, a different phase — and get it
authenticated. With it, 'grantHandoff' answers only for an edge this function
already opened, so a frame that can relay still cannot invent.

The record is written under the store's exclusive entry, keyed by the token
commitment, and expects to be absent — a freshly minted token names a record
that cannot already exist. It carries the canonical binding bytes, so grant
issuance compares what it is asked about against what was planned rather than
against a bare presence.
-}
registerHandoffEdge ::
    RootBroker scope brokerGeneration verb ->
    HandoffBindingInput ->
    IO (Either HandoffError (BrokerRelay scope brokerGeneration, HandoffToken))
registerHandoffEdge broker input =
    withActiveRootBroker broker (registerHandoffEdgeActive broker input)

{- | Run an edge-plan admission decision and its durable registration under
one uninterrupted broker-lifetime guard.

The nested result preserves the plan's rejection type. The relay uses this
compound form so an escaped root link refuses before invoking admission IO;
ordinary root callers use 'registerHandoffEdge'.
-}
registerAdmittedHandoffEdge ::
    RootBroker scope brokerGeneration verb ->
    IO (Either rejection ()) ->
    HandoffBindingInput ->
    IO
        ( Either
            HandoffError
            (Either rejection (BrokerRelay scope brokerGeneration, HandoffToken))
        )
registerAdmittedHandoffEdge broker admission input =
    withActiveRootBroker broker $ do
        admitted <- admission
        case admitted of
            Left rejection -> pure (Right (Left rejection))
            Right () -> fmap (fmap Right) (registerHandoffEdgeActive broker input)

{- | Recover one exact recovery edge before repairing its ordinary token row.

The existing hidden recovery capability is forced before any broker or input.
The durable map owns the binding/token choice across crashes; only after that
choice is read back may the ordinary planned-token record be created or
reused. A granted token remains consumed forever; an exact later recovery
registration advances the map to a fresh token before another child transcript
can begin.
-}
registerRecoverableAdmittedHandoffEdgeKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    IO (Either rejection ()) ->
    HandoffBindingInput ->
    ByteString ->
    IO
        ( Either
            HandoffError
            (Either rejection (BrokerRelay scope brokerGeneration, HandoffToken))
        )
registerFailedUpRecoverableHandoffEdgeKernel ::
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration VerbUp ->
    IO (Either rejection ()) ->
    HandoffBindingInput ->
    ByteString ->
    IO
        ( Either
            HandoffError
            (Either rejection (BrokerRelay scope brokerGeneration, HandoffToken))
        )
{-# OPAQUE registerRecoverableAdmittedHandoffEdgeKernel #-}
registerRecoverableAdmittedHandoffEdgeKernel = registerRecoverableHandoffEdgeWithAdmission False

-- The caller must supply the exact admission from a prepared failed-Up descent.
registerFailedUpRecoverableHandoffEdgeKernel = registerRecoverableHandoffEdgeWithAdmission True

registerRecoverableHandoffEdgeWithAdmission ::
    Bool ->
    RecoverySigningKernel ->
    RootBroker scope brokerGeneration verb ->
    IO (Either rejection ()) ->
    HandoffBindingInput ->
    ByteString ->
    IO
        ( Either
            HandoffError
            (Either rejection (BrokerRelay scope brokerGeneration, HandoffToken))
        )
registerRecoverableHandoffEdgeWithAdmission allowFailedUp kernel =
    kernel `seq` consumeRecoverySigningKernel kernel recover
  where
    recover broker admission input adapter = withActiveRootBroker broker $
        case recoveryOpenIdentity broker input adapter of
            Left failure -> pure (Left failure)
            Right identity -> do
                admitted <- admission
                case admitted of
                    Left rejection -> pure (Right (Left rejection))
                    Right () -> do
                        entered <- withProtectedEntry (brokerProtectedStore broker) $ \session ->
                            Right <$> recoverEdge session broker input identity
                        pure $ case entered of
                            Left failure -> Left (HandoffStoreFailure failure)
                            Right (Left failure) -> Left failure
                            Right (Right edge) -> Right (Right edge)

    recoverEdge session broker input identity =
        case mkRecordKey ("recovery-open." <> sha256Hex identity) of
            Left failure -> pure (Left (HandoffStoreFailure failure))
            Right mapKey -> do
                selection <- select session mapKey broker input identity
                case selection of
                    Left failure -> pure (Left failure)
                    Right selected -> do
                        repaired <- repair session mapKey broker input identity selected
                        case repaired of
                            Left failure -> pure (Left failure)
                            Right (mapVersion, edge@(relay, token)) ->
                                fmap (edge <$) (verify session mapKey identity mapVersion relay token)

    recoveryOpenIdentity broker input adapter
        | requestedPayloadKind input `elem` [RecoveredFrameAdapterWire, ProductionMigrationFrameWire] = do
            requireRecoveredFrameOpen broker input adapter
            makeIdentity
        | requestedPayloadKind input /= RecoveryAdapterWire = mismatch "recoverable open requires recovery-adapter-wire"
        | brokerVerbName broker /= "down" && brokerVerbName broker /= "destroy" && not (allowFailedUp && brokerVerbName broker == "up") =
            Left (HandoffRecoveryVerbInvalid (brokerVerbName broker))
        | otherwise = makeIdentity
      where
        makeIdentity
            | any Text.null [requestedSpecDigest input, requestedPlanRevision input, requestedParentFrame input, requestedChildFrame input] =
                mismatch "the recoverable-open binding input contains an empty coordinate"
            | requestedPhase input /= "teardown" = mismatch "recoverable open requires teardown"
            | ByteString.null adapter = mismatch "the recovery adapter wire is empty"
            | requestedChildConfigDigest input /= childConfigDigest adapter =
                mismatch "the recovery adapter digest differs from the binding input"
            | fromIntegral (ByteString.length identity) > maxWireBytes =
                Left (HandoffWireTooLarge (fromIntegral (ByteString.length identity)) maxWireBytes)
            | otherwise = Right identity
        identity =
            ByteString.concat
                [ frameWire "hostbootstrap/recovery-open-map"
                , frameWire (ByteString.pack (word64BigEndian 1))
                , frameWire (TextEncoding.encodeUtf8 (brokerProjectName broker))
                , frameWire (TextEncoding.encodeUtf8 (brokerScopeTag broker))
                , frameWire (TextEncoding.encodeUtf8 (brokerStoreIdentity broker))
                , frameWire (ByteString.pack (word64BigEndian (brokerEpochValue broker)))
                , frameWire (TextEncoding.encodeUtf8 (brokerVerbName broker))
                , frameWire (TextEncoding.encodeUtf8 (verificationKeyDigest (rootBrokerVerificationKey broker)))
                , frameWire (renderHandoffBindingInput input)
                , frameWire adapter
                ]
        mismatch = Left . HandoffBindingMismatch

    requireRecoveredFrameOpen broker input raw = do
        requireRecoveryBatchBroker broker (requestedPayloadKind input)
        either (Left . HandoffBindingMismatch) Right $ do
            package <- Recovery.recoveryChildPackageFromWireKernel raw
            Recovery.withRecoveryChildPackageKernel package $ \startup descriptor -> do
                Recovery.RecoveredFrameAdapters set frame _ <- Recovery.readRecoveredFrameAdaptersKernel descriptor
                work <- Recovery.readRecoveredFrameWorkKernel startup
                if (frame, Recovery.recoveredWorkFrame work, Recovery.recoveredWorkSetDigest work, Recovery.recoveredWorkSpec work)
                    == (requestedChildFrame input, frame, set, requestedSpecDigest input)
                    then Right ()
                    else Left "the recovered resource batch does not match its opening coordinates"

    select session key broker input identity = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (HandoffStoreFailure failure))
            Right (Just record)
                | recordVersionWord (protectedRecordVersion record) < 1 -> pure mapConflict
                | otherwise ->
                    pure
                        ( (,) (protectedRecordVersion record)
                            <$> decode broker input identity (protectedRecordBytes record)
                        )
            Right Nothing -> do
                token <- freshHandoffToken
                case mkHandoffBinding broker input token >>= brokerRelay broker of
                    Left failure -> pure (Left failure)
                    Right relay -> do
                        let bytes = recoveryRecord identity relay token
                        publishMap session key broker input identity bytes

    publishMap session key broker input identity bytes = do
        written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
        case written of
            Right version
                | recordVersionWord version /= 1 -> pure mapConflict
            _ -> do
                observed <- readProtectedRecord session key
                pure $ case observed of
                    Left failure -> Left (HandoffStoreFailure failure)
                    Right (Just record)
                        | recordVersionWord (protectedRecordVersion record) == 1 ->
                            (,) (protectedRecordVersion record)
                                <$> decode broker input identity (protectedRecordBytes record)
                    -- A failed write that left no record is a store failure, not a
                    -- conflict: only a different record present is a conflict.
                    Right Nothing | Left writeFailure <- written -> Left (HandoffStoreFailure writeFailure)
                    _ -> mapConflict

    recoveryRecord identity relay token =
        ByteString.concat
            [ frameWire "hostbootstrap/recovery-open-record"
            , frameWire (ByteString.pack (word64BigEndian 1))
            , frameWire identity
            , frameWire (renderHandoffBinding (relayBinding relay))
            , frameWire (handoffTokenBytes token)
            ]

    decode broker input identity raw = do
        (domain, afterDomain) <- takeFrame raw
        (version, afterVersion) <- takeFrame afterDomain
        (storedIdentity, afterIdentity) <- takeFrame afterVersion
        (bindingBytes, afterBinding) <- takeFrame afterIdentity
        (tokenBytes, trailing) <- takeFrame afterBinding
        require (domain == "hostbootstrap/recovery-open-record")
        require (version == ByteString.pack (word64BigEndian 1))
        require (storedIdentity == identity)
        require (ByteString.null trailing)
        relay <- brokerRelayFromRouteWire (rootBrokerRoute broker) (Just input) bindingBytes
        token <- handoffTokenFromBytes tokenBytes
        expected <- mkHandoffBinding broker input token
        require (renderHandoffBinding expected == bindingBytes)
        require (recoveryRecord identity relay token == raw)
        pure (relay, token)

    repair session mapKey broker input identity selected@(mapVersion, (relay, _token)) =
        case mkRecordKey (tokenRecordKey binding) of
            Left failure -> pure (Left (HandoffStoreFailure failure))
            Right key -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (HandoffStoreFailure failure))
                    Right (Just record)
                        | protectedRecordBytes record == plannedEdgeRecord binding
                        , recordVersionWord (protectedRecordVersion record) == 1 ->
                            pure (Right selected)
                        | "granted:" `ByteString.isPrefixOf` protectedRecordBytes record
                        , requestedPayloadKind input == RecoveryAdapterWire ->
                            rotate session mapKey broker input identity mapVersion
                        | requestedPayloadKind input == ProductionMigrationFrameWire
                        , recordVersionWord (protectedRecordVersion record) == 2
                        , Just digest <- ByteString.stripPrefix "granted:" (protectedRecordBytes record)
                        , ByteString.length digest == 64
                        , ByteString.all isLowerHexByte digest ->
                            rotate session mapKey broker input identity mapVersion
                        | otherwise -> pure tokenConflict
                    Right Nothing ->
                        fmap (selected <$) (writeExact session key (plannedEdgeRecord binding) tokenConflict)
      where
        binding = relayBinding relay

    isLowerHexByte byte = (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)

    rotate session mapKey broker input identity mapVersion = do
        token <- freshHandoffToken
        case mkHandoffBinding broker input token >>= brokerRelay broker of
            Left failure -> pure (Left failure)
            Right relay -> case mkRecordKey (tokenRecordKey (relayBinding relay)) of
                Left failure -> pure (Left (HandoffStoreFailure failure))
                Right tokenKey -> do
                    planned <-
                        writeExact
                            session
                            tokenKey
                            (plannedEdgeRecord (relayBinding relay))
                            tokenConflict
                    case planned of
                        Left failure -> pure (Left failure)
                        Right () -> do
                            let bytes = recoveryRecord identity relay token
                            advanced <-
                                compareAndSwapProtectedRecord
                                    session
                                    mapKey
                                    (ExpectVersion mapVersion)
                                    bytes
                            pure $ case advanced of
                                Left failure -> Left (HandoffStoreFailure failure)
                                Right version
                                    | recordVersionWord version == recordVersionWord mapVersion + 1 ->
                                        Right (version, (relay, token))
                                    | otherwise -> mapConflict

    verify session mapKey identity mapVersion relay token = do
        checked <-
            readExact
                session
                mapKey
                mapVersion
                (recoveryRecord identity relay token)
                mapReadbackConflict
        case checked of
            Left failure -> pure (Left failure)
            Right () -> case mkRecordKey (tokenRecordKey binding) of
                Left failure -> pure (Left (HandoffStoreFailure failure))
                Right key -> readToken session key binding tokenReadbackConflict
      where
        binding = relayBinding relay

    writeExact session key bytes conflict = do
        written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
        case written of
            Left writeFailure -> readExactInitial session key bytes conflict writeFailure
            Right version
                | recordVersionWord version /= 1 -> pure conflict
                | otherwise -> readExact session key version bytes conflict

    readExactInitial session key bytes conflict writeFailure = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (HandoffStoreFailure failure)
            Right (Just record)
                | recordVersionWord (protectedRecordVersion record) == 1
                , protectedRecordBytes record == bytes ->
                    Right ()
            -- Nothing is present, so the compare-and-swap failure is the cause.
            Right Nothing -> Left (HandoffStoreFailure writeFailure)
            _ -> conflict

    readExact session key version bytes conflict = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (HandoffStoreFailure failure)
            Right record ->
                case classifyRecoveryExactReadback (recordVersionWord version) bytes (recordFacts <$> record) of
                    RecoveryExactMatch -> Right ()
                    RecoveryExactChanged -> conflict

    readToken session key binding conflict = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (HandoffStoreFailure failure)
            Right record ->
                case classifyRecoveryTokenReadback (plannedEdgeRecord binding) (recordFacts <$> record) of
                    RecoveryTokenPlanned -> Right ()
                    RecoveryTokenConsumed -> Left HandoffTokenConsumed
                    RecoveryTokenChanged -> conflict

    recordFacts record = (recordVersionWord (protectedRecordVersion record), protectedRecordBytes record)

    require True = Right ()
    require False = Left (HandoffBindingMismatch "the recoverable-open map is malformed or conflicting")
    mapConflict = Left (HandoffBindingMismatch "the recoverable-open map conflicts")
    tokenConflict = Left (HandoffBindingMismatch "the recoverable token record conflicts")
    mapReadbackConflict = Left (HandoffBindingMismatch "the recoverable-open map readback differs")
    tokenReadbackConflict = Left (HandoffBindingMismatch "the recoverable token readback differs")

registerHandoffEdgeActive ::
    RootBroker scope brokerGeneration verb ->
    HandoffBindingInput ->
    IO (Either HandoffError (BrokerRelay scope brokerGeneration, HandoffToken))
registerHandoffEdgeActive broker input = do
    token <- freshHandoffToken
    case mkHandoffBinding broker input token >>= brokerRelay broker of
        Left failure -> pure (Left failure)
        Right relay -> do
            entered <-
                withProtectedEntry (brokerProtectedStore broker) $ \session ->
                    Right <$> recordPlannedEdge session (relayBinding relay)
            pure $ case entered of
                Left failure -> Left (HandoffStoreFailure failure)
                Right (Left failure) -> Left failure
                Right (Right ()) -> Right (relay, token)

recordPlannedEdge ::
    ProtectedSession session ->
    HandoffBinding scope brokerGeneration ->
    IO (Either HandoffError ())
recordPlannedEdge session binding =
    case mkRecordKey (tokenRecordKey binding) of
        Left failure -> pure (Left (HandoffStoreFailure failure))
        Right key -> do
            written <-
                compareAndSwapProtectedRecord
                    session
                    key
                    ExpectAbsent
                    (plannedEdgeRecord binding)
            pure $ case written of
                Right _ -> Right ()
                Left failure -> Left (HandoffStoreFailure failure)

{- | The two states an edge record has, tagged so they cannot be confused.

An untagged encoding would ask a reader to tell a rendered binding from a
transcript digest by their shapes, and "these two byte strings happen not to
collide" is not a property worth depending on.
-}
plannedEdgeRecord :: HandoffBinding scope brokerGeneration -> ByteString
plannedEdgeRecord binding = "planned:" <> renderHandoffBinding binding

grantedEdgeRecord :: ByteString -> ByteString
grantedEdgeRecord transcriptDigest = "granted:" <> transcriptDigest

-- ---------------------------------------------------------------------------
-- Offer, challenge, grant

{- | An unpredictable, fixed-width one-time token minted by the root side.

Its constructor is hidden and its 'Show' instance is permanently redacted.
The public transport accessor and width-checked adopter below intentionally let
an immediate peer carry the token through framed protocol fields. Secrecy of a
Haskell constructor is not the one-use guarantee: the root's registered durable
edge and transcript compare-and-swap enforce that guarantee.
-}
newtype HandoffToken = HandoffToken ByteString
    deriving (Eq)

instance Show HandoffToken where
    show _ = "HandoffToken <redacted>"

-- | Mint a cryptographically fresh protocol-v1 token.
freshHandoffToken :: IO HandoffToken
freshHandoffToken = HandoffToken <$> (getRandomBytes tokenBytesLength :: IO ByteString)

tokenBytesLength :: Int
tokenBytesLength = 32

{- | The token's exact bytes, for a transport that carries fields.

Deliberately narrow: this is the same disclosure 'handoffOfferWire' already
makes to the peer it is being handed to, expressed as a value instead of a
concatenation. It is not a way to *learn* a token — only a holder can call it.
-}
handoffTokenBytes :: HandoffToken -> ByteString
handoffTokenBytes (HandoffToken value) = value

{- | Adopt received bytes as the token they claim to be.

A token is one-use because the root's registered edge says so, not because the
value is hard to build: 'consumeRegisteredEdge' answers for exactly one
transcript per opened edge, and refuses an edge that was never opened. A frame
relaying an edge downward must be able to reconstruct the token it was handed,
so the adoption is explicit and width-checked rather than implicit.
-}
handoffTokenFromBytes :: ByteString -> Either HandoffError HandoffToken
handoffTokenFromBytes raw
    | ByteString.length raw /= tokenBytesLength = Left HandoffTokenInvalid
    | otherwise = Right (HandoffToken raw)

tokenFrame :: HandoffToken -> ByteString
tokenFrame (HandoffToken token) = frameWire token

tokenCommitment :: HandoffToken -> Text
tokenCommitment = sha256Hex . tokenFrame

{- | What crosses the boundary: the length-delimited narrowed config wire plus
the one-time token identifying this handoff.

The payload is carried as bytes and the token is a separate framed field, so the
receiver never has to parse config to find where the token starts.
-}
data HandoffOffer scope brokerGeneration = HandoffOffer
    { offerBinding :: HandoffBinding scope brokerGeneration
    , offerPayload :: ByteString
    , offerToken :: HandoffToken
    }
    deriving (Eq)

type role HandoffOffer nominal nominal

instance Show (HandoffOffer scope brokerGeneration) where
    show offer =
        "HandoffOffer {binding = "
            <> show (offerBinding offer)
            <> ", payload = <redacted>, token = <redacted>}"

{- | Build an offer from a relay and the exact child config bytes.

The binding's declared child-config digest must match the bytes being sent. This
is checked here so a parent cannot construct an offer whose digest describes a
different payload than the one it is about to transmit.
-}
mkHandoffOffer ::
    BrokerRelay scope brokerGeneration ->
    -- | the exact narrowed child config bytes
    ByteString ->
    -- | the one-time token identifying this handoff
    HandoffToken ->
    Either HandoffError (HandoffOffer scope brokerGeneration)
mkHandoffOffer (BrokerRelay binding) payload token
    | handoffTokenCommitment binding /= tokenCommitment token =
        Left
            ( HandoffBindingMismatch
                "the binding's token commitment does not describe the offered token"
            )
    | handoffChildConfigDigest binding /= childConfigDigest payload =
        Left
            ( HandoffBindingMismatch
                "the binding's child config digest does not describe the payload being offered"
            )
    | otherwise =
        Right
            HandoffOffer
                { offerBinding = binding
                , offerPayload = payload
                , offerToken = token
                }

{- | The framed bytes an offer transmits: exact config bytes, exact token, then
the canonical binding. Including the binding lets a real receiver compare what
arrived with the edge it independently expects; it need not obtain that binding
from an ambient config or command-line argument.
-}
handoffOfferWire :: HandoffOffer scope brokerGeneration -> ByteString
handoffOfferWire offer =
    frameWire (offerPayload offer)
        <> tokenFrame (offerToken offer)
        <> frameWire (renderHandoffBinding (offerBinding offer))

{- | The three values 'handoffOfferWire' concatenates, as separate fields:
the exact config bytes, the exact token, and the canonical binding.

A transport that carries typed fields rather than one opaque blob needs them
apart, and re-splitting the concatenation at the sender would be a second
parser of the sender's own output. Nothing is disclosed that
'handoffOfferWire' does not already transmit — the receiver reassembles
exactly @frameWire payload <> frameWire token <> frameWire binding@, and that
reassembly is what its signature is checked over.
-}
handoffOfferFrames ::
    HandoffOffer scope brokerGeneration ->
    (ByteString, ByteString, ByteString)
handoffOfferFrames offer =
    ( offerPayload offer
    , tokenBytes (offerToken offer)
    , renderHandoffBinding (offerBinding offer)
    )
  where
    tokenBytes (HandoffToken value) = value

-- | The binding an offer claims. Descriptive until a grant authenticates it.
handoffOfferBinding ::
    HandoffOffer scope brokerGeneration ->
    HandoffBinding scope brokerGeneration
handoffOfferBinding = offerBinding

{- | A receiver-generated nonce.

Freshness is the whole point: because the root signs over the challenge, a
transcript recorded from an earlier handoff carries a signature over a challenge
this receiver did not issue, and fails verification.
-}
newtype HandoffChallenge = HandoffChallenge ByteString
    deriving (Eq)

instance Show HandoffChallenge where
    show _ = "HandoffChallenge <fresh>"

-- | The raw challenge bytes, for transmission back to the root.
challengeBytes :: HandoffChallenge -> ByteString
challengeBytes (HandoffChallenge value) = value

-- | Mint a fresh challenge in the receiving binary.
freshChallenge :: IO HandoffChallenge
freshChallenge = HandoffChallenge <$> (getRandomBytes challengeBytesLength :: IO ByteString)

challengeBytesLength :: Int
challengeBytesLength = 32

{- | Adopt received bytes as the challenge a receiver issued.

A signer cannot answer a challenge it is unable to reconstruct, so the root
side of a real exchange needs this. Adopting a nonce grants nothing: the whole
value of a challenge is that the *receiver* chose it and will compare the
signature against the one it holds, so bytes that arrive here are answered, not
trusted. A width other than the protocol's is refused rather than padded.
-}
handoffChallengeFromBytes :: ByteString -> Either HandoffError HandoffChallenge
handoffChallengeFromBytes raw
    | ByteString.length raw /= challengeBytesLength =
        Left
            ( HandoffBindingMismatch
                ( "a challenge is "
                    <> Text.pack (show challengeBytesLength)
                    <> " bytes, received "
                    <> Text.pack (show (ByteString.length raw))
                )
            )
    | otherwise = Right (HandoffChallenge raw)

{- | The root's signature over one challenge and one binding. Opaque: a
consumer cannot alter which binding a grant speaks for.
-}
newtype HandoffGrant scope brokerGeneration = HandoffGrant ByteString
    deriving (Eq)

type role HandoffGrant nominal nominal

instance Show (HandoffGrant scope brokerGeneration) where
    show _ = "HandoffGrant <signed>"

-- | The raw signature bytes, for transmission.
grantSignature :: HandoffGrant scope brokerGeneration -> ByteString
grantSignature (HandoffGrant value) = value

{- | Adopt received bytes as the grant they claim to be.

This is not a way to mint authority: a grant is exactly a signature, and
'verifyHandoff' is the only thing that decides whether one speaks for an edge.
A receiver must be able to form the value from the bytes that arrived, so the
constructor that admits them is explicit rather than a byte-shaped hole in
'verifyHandoff'.
-}
handoffGrantFromSignature :: ByteString -> HandoffGrant scope brokerGeneration
handoffGrantFromSignature = HandoffGrant

{- | Consume one token at the root and issue its grant.

The broker opens the exact root protected store captured when the typed root
and scope evidence minted it. The first request publishes only a digest of the
signed transcript. Repeating the identical request is idempotent and yields the
same deterministic Ed25519 signature; any other challenge or transcript for
the token is refused. There is intentionally no public pure signing function
and no caller-selected store argument.
-}
grantHandoff ::
    RootBroker scope brokerGeneration verb ->
    HandoffOffer scope brokerGeneration ->
    HandoffChallenge ->
    IO (Either HandoffError (HandoffGrant scope brokerGeneration))
grantHandoff broker offer challenge = withActiveRootBroker broker $
    case brokerRelay broker binding of
        Left failure -> pure (Left failure)
        Right _ -> do
            entered <-
                withProtectedEntry (brokerProtectedStore broker) $ \session ->
                    Right <$> consumeRegisteredEdge session binding material
            case entered of
                Left failure -> pure (Left (HandoffStoreFailure failure))
                Right (Left failure) -> pure (Left failure)
                Right (Right ()) -> Right <$> issueGrant broker material
  where
    binding = handoffOfferBinding offer
    material =
        signedMaterial
            (rootBrokerVerificationKey broker)
            binding
            (tokenFrame (offerToken offer))
            challenge

issueGrant ::
    RootBroker scope brokerGeneration verb ->
    ByteString ->
    IO (HandoffGrant scope brokerGeneration)
issueGrant broker material = do
    let signature =
            convert
                ( Ed25519.sign
                    (brokerSecret broker)
                    (brokerPublic broker)
                    material
                )
    -- The signature must be fully constructed before the lifetime lock opens.
    _ <- evaluate (ByteString.length signature)
    pure (HandoffGrant signature)

{- | Exactly what a signature covers, in protocol order.

The token argument is already its exact wire frame. Every other variable-width
component is length-framed, and the protocol version is fixed-width. This is
both canonical and domain separated from every other Ed25519 use in the
project.
-}
signedMaterial ::
    ProjectVerificationKey ->
    HandoffBinding scope brokerGeneration ->
    ByteString ->
    HandoffChallenge ->
    ByteString
signedMaterial key binding exactTokenFrame (HandoffChallenge challenge) =
    ByteString.concat
        [ frameWire handoffGrantDomain
        , frameWire (ByteString.pack (word64BigEndian handoffProtocolVersion))
        , frameWire (TextEncoding.encodeUtf8 (verificationKeyDigest key))
        , frameWire (renderHandoffBinding binding)
        , exactTokenFrame
        , frameWire challenge
        ]

-- ---------------------------------------------------------------------------
-- Verification

{- | An authenticated handoff. Minted only by 'verifyHandoff'; the constructor
is private, so raw wire cannot be promoted into one.
-}
data VerifiedHandoff scope brokerGeneration = VerifiedHandoff
    { verifiedBinding :: HandoffBinding scope brokerGeneration
    , verifiedPayload :: ByteString
    , verifiedProjectKey :: ProjectVerificationKey
    }

type role VerifiedHandoff nominal nominal

instance Show (VerifiedHandoff scope brokerGeneration) where
    show handoff = "VerifiedHandoff " <> show (verifiedBinding handoff)

-- | The authenticated binding.
verifiedHandoffBinding ::
    VerifiedHandoff scope brokerGeneration ->
    HandoffBinding scope brokerGeneration
verifiedHandoffBinding = verifiedBinding

-- | The exact bytes whose digest the signature covered.
verifiedHandoffPayload :: VerifiedHandoff scope brokerGeneration -> ByteString
verifiedHandoffPayload = verifiedPayload

-- | Derive a child frame's root route from the exact handoff it verified.
verifiedHandoffRoute :: VerifiedHandoff scope brokerGeneration -> BrokerRoute scope brokerGeneration
verifiedHandoffRoute handoff =
    BrokerRoute
        { routeInstalledProject = handoffInstalledProject binding
        , routeScopeTag = handoffScope binding
        , routeStoreIdentity = handoffStoreIdentity binding
        , routeBrokerGeneration = handoffBrokerGeneration binding
        , routeVerb = handoffVerb binding
        , routeVerificationKeyDigest =
            TextEncoding.encodeUtf8
                (verificationKeyDigest (verifiedProjectKey handoff))
        , routeCurrentFrame = Just (handoffChildFrame binding)
        }
  where
    binding = verifiedBinding handoff

-- | Opaque verified wire with a rank-2 local @recoveryWireId@.
data VerifiedRecoveryWire scope brokerGeneration verb planDigest frame recoveryWireDigest recoveryWireId where
    VerifiedRecoveryWire ::
        RecoveryProjectionBinding
            scope
            brokerGeneration
            verb
            planDigest
            parentFrame
            frame
            recoveryWireDigest ->
        ByteString ->
        VerifiedRecoveryWire
            scope
            brokerGeneration
            verb
            planDigest
            frame
            recoveryWireDigest
            recoveryWireId

type role VerifiedRecoveryWire nominal nominal nominal nominal nominal nominal nominal

verifiedRecoveryWireBytes ::
    VerifiedRecoveryWire
        scope
        brokerGeneration
        verb
        planDigest
        frame
        recoveryWireDigest
        recoveryWireId ->
    ByteString
verifiedRecoveryWireBytes (VerifiedRecoveryWire _ wire) = wire

-- | Verify the exact binding and wire against the independent project key.
withVerifiedRecoveryWire ::
    ProjectVerificationKey ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        frame
        recoveryWireDigest ->
    ByteString ->
    RecoveryWireGrant
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        frame
        recoveryWireDigest ->
    ( forall recoveryWireId.
      VerifiedRecoveryWire
        scope
        brokerGeneration
        verb
        planDigest
        frame
        recoveryWireDigest
        recoveryWireId ->
      result
    ) ->
    Either HandoffError result
withVerifiedRecoveryWire installedKey@(ProjectVerificationKey key) binding wire (RecoveryWireGrant signature) use
    | recoveryWireDigest wire /= recoveryProjectionWireDigest binding =
        Left
            ( HandoffPayloadDigestMismatch
                (recoveryProjectionWireDigest binding)
                (recoveryWireDigest wire)
            )
    | otherwise = case Ed25519.signature signature of
        CryptoFailed _ -> Left HandoffRecoverySignatureInvalid
        CryptoPassed parsed
            | not
                ( Ed25519.verify
                    key
                    (recoverySignedMaterial installedKey binding wire)
                    parsed
                ) ->
                Left HandoffRecoverySignatureInvalid
            | otherwise -> Right (use (VerifiedRecoveryWire binding wire))

-- | Opaque join of the one-use edge and independently verified recovery wire.
data VerifiedRecoveryHandoff scope brokerGeneration planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb
    = VerifiedRecoveryHandoff
        (VerifiedHandoff scope brokerGeneration)
        ( VerifiedRecoveryWire
            scope
            brokerGeneration
            verb
            planDigest
            childFrame
            recoveryWireDigest
            recoveryWireId
        )

type role VerifiedRecoveryHandoff nominal nominal nominal nominal nominal nominal nominal nominal

-- | Join only an exact recovery-kind, exact-verb teardown edge.
withVerifiedRecoveryHandoff ::
    ProjectVerb verb ->
    RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    RecoveryWireGrant
        scope
        brokerGeneration
        verb
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest ->
    VerifiedHandoff scope brokerGeneration ->
    ( forall recoveryWireId.
      VerifiedRecoveryHandoff
        scope
        brokerGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      result
    ) ->
    Either HandoffError result
withVerifiedRecoveryHandoff verb projection grant handoff use
    | not (isRecoveryPayloadKind (handoffPayloadKind binding)) =
        Left (HandoffBindingMismatch "the authenticated payload is not a recovery adapter wire")
    | handoffVerb binding /= projectVerbName verb =
        Left (HandoffBindingMismatch "the recovery handoff does not authorize the requested verb")
    | handoffVerb binding /= "up" && handoffVerb binding /= "down" && handoffVerb binding /= "destroy" =
        Left (HandoffRecoveryVerbInvalid (handoffVerb binding))
    | handoffPhase binding /= "teardown" =
        Left (HandoffBindingMismatch "the recovery handoff is not in the teardown phase")
    | not exactProjection =
        Left (HandoffBindingMismatch "the recovery handoff and projection bindings differ")
    | otherwise =
        withVerifiedRecoveryWire (verifiedProjectKey handoff) projection (verifiedHandoffPayload handoff) grant $
            \wire -> use (VerifiedRecoveryHandoff handoff wire)
  where
    binding = verifiedHandoffBinding handoff
    exactProjection =
        and
            [ handoffInstalledProject binding == recoveryProjectionInstalledProject projection
            , handoffScope binding == recoveryProjectionScope projection
            , handoffStoreIdentity binding == recoveryProjectionStoreIdentity projection
            , handoffBrokerGeneration binding
                == recoveryProjectionBrokerGeneration projection
            , handoffVerb binding == recoveryProjectionVerb projection
            , handoffPlanRevision binding == recoveryProjectionPlanDigest projection
            , handoffParentFrame binding == recoveryProjectionParentFrame projection
            , handoffChildFrame binding == recoveryProjectionChildFrame projection
            , handoffChildConfigDigest binding == recoveryProjectionWireDigest projection
            ]

{- | An opaque witness that exact config bytes were authenticated under a
binding whose payload kind is 'NarrowedProjectConfig'. This is the narrow seam
for config admission: it carries neither the handoff token nor a protected-store
capability.
-}
data AuthenticatedConfigPayload scope brokerGeneration = AuthenticatedConfigPayload
    { authenticatedBinding :: HandoffBinding scope brokerGeneration
    , authenticatedBytes :: ByteString
    }

type role AuthenticatedConfigPayload nominal nominal

instance Show (AuthenticatedConfigPayload scope brokerGeneration) where
    show payload =
        "AuthenticatedConfigPayload {binding = "
            <> show (authenticatedBinding payload)
            <> ", bytes = <redacted>}"

-- | Narrow a verified handoff to the config-admission witness.
verifiedConfigPayload ::
    VerifiedHandoff scope brokerGeneration ->
    Either HandoffError (AuthenticatedConfigPayload scope brokerGeneration)
verifiedConfigPayload handoff
    | handoffPayloadKind binding == NarrowedProjectConfig =
        Right
            AuthenticatedConfigPayload
                { authenticatedBinding = binding
                , authenticatedBytes = verifiedHandoffPayload handoff
                }
    | otherwise = Left (HandoffBindingMismatch "the authenticated payload is not a project config")
  where
    binding = verifiedHandoffBinding handoff

-- | The signed digest of the exact authenticated config bytes.
authenticatedConfigDigest :: AuthenticatedConfigPayload scope brokerGeneration -> Text
authenticatedConfigDigest = handoffChildConfigDigest . authenticatedBinding

-- | The exact authenticated bytes for atomic config admission.
authenticatedConfigBytes :: AuthenticatedConfigPayload scope brokerGeneration -> ByteString
authenticatedConfigBytes = authenticatedBytes

{- | Statelessly verify one received handoff.

The token was authoritatively consumed by 'grantHandoff' in the root protected
store before this grant could exist. The child neither receives nor accepts a
store capability here. It recomputes the config digest and token commitment
from the exact received frames, requires the transmitted canonical binding to
match the independently expected binding, and takes its key as a separate
installed input — never from the message.
-}
verifyHandoff ::
    ProjectVerificationKey ->
    -- | the exact framed bytes received
    ByteString ->
    -- | the binding the receiver expects for its own edge
    HandoffBinding scope brokerGeneration ->
    HandoffChallenge ->
    HandoffGrant scope brokerGeneration ->
    Either HandoffError (VerifiedHandoff scope brokerGeneration)
verifyHandoff installedKey@(ProjectVerificationKey key) received expected challenge (HandoffGrant signature) =
    case decodeOfferWire received of
        Left err -> Left err
        Right (payload, token, receivedBinding)
            | childConfigDigest payload /= handoffChildConfigDigest expected ->
                Left
                    ( HandoffPayloadDigestMismatch
                        (handoffChildConfigDigest expected)
                        (childConfigDigest payload)
                    )
            | tokenCommitment token /= handoffTokenCommitment expected ->
                Left (HandoffBindingMismatch "the received token does not match the bound token commitment")
            | receivedBinding /= renderHandoffBinding expected ->
                Left (HandoffBindingMismatch "the received canonical binding is not the expected edge binding")
            | otherwise -> case Ed25519.signature signature of
                CryptoFailed _ -> Left HandoffSignatureInvalid
                CryptoPassed parsed
                    | not
                        ( Ed25519.verify
                            key
                            (signedMaterial installedKey expected (tokenFrame token) challenge)
                            parsed
                        ) ->
                        Left HandoffSignatureInvalid
                    | otherwise ->
                        Right
                            VerifiedHandoff
                                { verifiedBinding = expected
                                , verifiedPayload = payload
                                , verifiedProjectKey = installedKey
                                }

{- | Split the received wire into its three framed fields. A message with a
missing frame, a non-v1 token width, or trailing bytes is refused.
-}
decodeOfferWire :: ByteString -> Either HandoffError (ByteString, HandoffToken, ByteString)
decodeOfferWire raw = do
    (payload, afterPayload) <- takeFrame raw
    (tokenBytes, afterToken) <- takeFrame afterPayload
    (bindingBytes, trailing) <- takeFrame afterToken
    if ByteString.length tokenBytes /= tokenBytesLength
        then Left HandoffTokenInvalid
        else
            if not (ByteString.null trailing)
                then Left (HandoffWireTrailingBytes (ByteString.length trailing))
                else Right (payload, HandoffToken tokenBytes, bindingBytes)

{- | Split one leading frame off a concatenation, leaving the remainder.

'unframeWire' requires its frame to be the whole input, which is right at a
message boundary and wrong for the three-frame offer wire. This is the reader
that walks such a concatenation, and it is the same one every parser in this
module uses, so no consumer invents a second framing.
-}

{- | The run named by a rendered Harness root-scope capsule: exactly seven frames whose kind
field is @harness@ and whose run field is UTF-8. This is the pure parse a child performs on the
capsule its parent authenticated, reachable here so a unit test can drive it.
-}
harnessScopeCapsuleRun :: ByteString -> Either Text Text
harnessScopeCapsuleRun capsule = do
    fields <- takeFrames (7 :: Int) capsule
    case fields of
        [_domain, _version, _project, "harness", runBytes, _keyDigest, _signature] ->
            case TextEncoding.decodeUtf8' runBytes of
                Left _ -> Left "the authenticated Harness scope run is not UTF-8"
                Right runName -> Right runName
        _ -> Left "the authenticated Harness scope capsule differs"
  where
    takeFrames 0 trailing
        | ByteString.null trailing = Right []
        | otherwise = Left "the authenticated Harness scope capsule has trailing bytes"
    takeFrames count raw = do
        (field, trailing) <- either (Left . Text.pack . handoffErrorMessage) Right (takeHandoffFrame raw)
        (field :) <$> takeFrames (count - 1) trailing

takeHandoffFrame :: ByteString -> Either HandoffError (ByteString, ByteString)
takeHandoffFrame = takeFrame

takeFrame :: ByteString -> Either HandoffError (ByteString, ByteString)
takeFrame raw
    | ByteString.length raw < 8 = Left (HandoffWireTruncated 8 (ByteString.length raw))
    | declared > maxWireBytes = Left (HandoffWireTooLarge declared maxWireBytes)
    | fromIntegral (ByteString.length body) < declared =
        Left (HandoffWireTruncated (fromIntegral declared) (ByteString.length body))
    | otherwise = Right (ByteString.splitAt (fromIntegral declared) body)
  where
    (header, body) = ByteString.splitAt 8 raw
    declared = bigEndianWord64 (ByteString.unpack header)

{- | Consume the registered edge in the root store.

Three observations, three answers. A record that still holds the planned
binding is this edge's first grant: it moves to the transcript digest, at the
exact version just observed, so a concurrent peer loses the swap rather than
issuing a second first-grant. A record that already holds *this* transcript is
an identical retry — the same challenge, the same material, and therefore the
same deterministic signature — so it succeeds without advancing the version. A
record holding some other transcript is a token being used a second time, for a
challenge it did not authorize, and is refused.

Absence is the fourth case and the important one: no edge was ever opened here,
so there is nothing to authenticate. That is what stops a frame that can relay
from also being able to invent (see 'registerHandoffEdge').
-}
consumeRegisteredEdge ::
    ProtectedSession session ->
    HandoffBinding scope brokerGeneration ->
    ByteString ->
    IO (Either HandoffError ())
consumeRegisteredEdge session binding material =
    case mkRecordKey (tokenRecordKey binding) of
        Left failure -> pure (Left (HandoffStoreFailure failure))
        Right key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (HandoffStoreFailure failure))
                Right Nothing -> pure (Left HandoffEdgeUnregistered)
                Right (Just record)
                    | protectedRecordBytes record == granted -> pure (Right ())
                    | protectedRecordBytes record /= plannedEdgeRecord binding ->
                        pure (Left HandoffTokenConsumed)
                    | otherwise -> do
                        written <-
                            compareAndSwapProtectedRecord
                                session
                                key
                                (ExpectVersion (protectedRecordVersion record))
                                granted
                        case written of
                            Right _ -> pure (Right ())
                            Left writeFailure -> do
                                raced <- readProtectedRecord session key
                                pure $
                                    case classifyRegisteredEdgeReread
                                        (plannedEdgeRecord binding)
                                        granted
                                        writeFailure
                                        (fmap (fmap protectedRecordBytes) raced) of
                                        RegisteredEdgeGranted -> Right ()
                                        RegisteredEdgeConsumed -> Left HandoffTokenConsumed
                                        RegisteredEdgeStoreFailure failure -> Left (HandoffStoreFailure failure)
  where
    granted = grantedEdgeRecord (TextEncoding.encodeUtf8 (sha256Hex material))

tokenRecordKey :: HandoffBinding scope brokerGeneration -> Text
tokenRecordKey binding = "handoff-token." <> handoffTokenCommitment binding

-- ---------------------------------------------------------------------------
-- Digests and failures

{- | The digest a binding carries for its child config payload.

Exported because a parent must be able to compute it: 'mkHandoffOffer' requires
the binding's declared digest to describe the exact bytes being sent, so a
parent that could not derive this value could not build a legitimate offer at
all.
-}
childConfigDigest :: ByteString -> Text
childConfigDigest = sha256Hex

-- | Digest of the exact non-secret recovery adapter bytes.
recoveryWireDigest :: ByteString -> Text
recoveryWireDigest = sha256Hex

-- | Every way a handoff can fail to authenticate.
data HandoffError
    = -- | expected at least this many bytes, saw this many
      HandoffWireTruncated Int Int
    | -- | the frame declared more bytes than a receiver will accept
      HandoffWireTooLarge Word64 Word64
    | -- | bytes remained after the last declared frame
      HandoffWireTrailingBytes Int
    | HandoffTokenInvalid
    | -- | this token has already been used
      HandoffTokenConsumed
    | -- | the root never opened this edge, so there is nothing to authenticate
      HandoffEdgeUnregistered
    | -- | the rank-2 broker bracket has already closed
      HandoffBrokerExpired
    | HandoffSignatureInvalid
    | HandoffRootedSignatureInvalid
    | HandoffRootedLifecycleSignatureInvalid
    | HandoffAuthenticatedRootScopeSignatureInvalid
    | -- | expected digest, then the digest of the bytes received
      HandoffPayloadDigestMismatch Text Text
    | HandoffBindingMismatch Text
    | -- | request/response name, exact expected count, observed count
      HandoffRecoveryFieldCount Text Int Int
    | -- | exact expected signature width, observed width
      HandoffRecoverySignatureLength Int Int
    | HandoffRecoverySignatureInvalid
    | HandoffRecoveryVerbInvalid Text
    | HandoffSigningKeyInvalid
    | HandoffSigningKeyUnavailable Text
    | HandoffVerificationKeyUnavailable Text
    | HandoffStoreFailure ProtectedError
    deriving (Eq)

instance Show HandoffError where
    show = handoffErrorMessage

-- | A one-line diagnostic.
handoffErrorMessage :: HandoffError -> String
handoffErrorMessage err = case err of
    HandoffWireTruncated expected actual ->
        "handoff: truncated wire (expected " <> show expected <> " bytes, saw " <> show actual <> ")"
    HandoffWireTooLarge declared limit ->
        "handoff: declared frame of " <> show declared <> " bytes exceeds the " <> show limit <> "-byte limit"
    HandoffWireTrailingBytes count ->
        "handoff: " <> show count <> " unexpected bytes after the last frame"
    HandoffTokenInvalid -> "handoff: invalid one-time token"
    HandoffTokenConsumed -> "handoff: one-time token has already authorized another transcript"
    HandoffEdgeUnregistered -> "handoff: the root opened no such edge"
    HandoffBrokerExpired -> "handoff: the root broker bracket has expired"
    HandoffSignatureInvalid -> "handoff: the grant signature is invalid for this transcript"
    HandoffRootedSignatureInvalid ->
        "handoff: the rooted payload signature is invalid for this binding"
    HandoffRootedLifecycleSignatureInvalid ->
        "handoff: the rooted lifecycle response signature is invalid"
    HandoffAuthenticatedRootScopeSignatureInvalid ->
        "handoff: the authenticated root scope signature is invalid"
    HandoffPayloadDigestMismatch expected actual ->
        "handoff: payload digest " <> Text.unpack actual <> " does not match the bound " <> Text.unpack expected
    HandoffBindingMismatch detail -> "handoff: " <> Text.unpack detail
    HandoffRecoveryFieldCount message expected actual ->
        "handoff: recovery "
            <> Text.unpack message
            <> " expects "
            <> show expected
            <> " fields, saw "
            <> show actual
    HandoffRecoverySignatureLength expected actual ->
        "handoff: recovery response signature must be "
            <> show expected
            <> " bytes, saw "
            <> show actual
    HandoffRecoverySignatureInvalid ->
        "handoff: the recovery response signature is invalid for this projection"
    HandoffRecoveryVerbInvalid verb ->
        "handoff: recovery admits only down or destroy, not " <> Text.unpack verb
    HandoffSigningKeyInvalid -> "handoff: the installed signing key is malformed"
    HandoffSigningKeyUnavailable detail ->
        "handoff: no usable signing key: " <> Text.unpack detail
    HandoffVerificationKeyUnavailable detail ->
        "handoff: no usable verification key: " <> Text.unpack detail
    HandoffStoreFailure failure -> "handoff: " <> Text.unpack (protectedErrorMessage failure)

firstLine :: String -> Text
firstLine = Text.pack . takeWhile (/= '\n')
