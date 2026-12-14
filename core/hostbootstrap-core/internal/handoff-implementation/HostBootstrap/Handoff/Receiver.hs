{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | The in-binary receiver: the child half of the authenticated handoff
exchange (§ X, § EE, the authenticated-handoff-and-child-admission phase).

A descending binary does not read its config from a file some wrapper wrote for
it. It runs this exchange on its own duplex channel and ends up holding a
'VerifiedHandoff' — or nothing at all:

@
parent                          child (this module)
  │   Offer(payload, token, binding, scope/key/evidence)
  │                                           ──▶ verify scope capsule first
  │   ◀──  Challenge(fresh nonce)                      mint inside that scope
  │   Grant(signature, signerKeyDigest)           ──▶  verify against the
  │                                                    /installed/ key
  │   ◀──  Accepted(payload digest)                    classify signed kind,
  │                                                    verify exact evidence
  │   ◀──  Completed(status) | Refused(code, detail)
@

Four properties are worth stating because they are what a shell writer cannot
have. The root-signed scope capsule is verified before the binding or payload is
interpreted, so received bytes cannot choose a Production or Harness phantom.
The challenge is minted *here*, inside that scope after the offer arrives, so a
transcript recorded from an earlier descent carries a signature over a nonce
this receiver never issued. The verification key is a separate installed
input; the offer's key digest is compared against it and is never used as one,
so an envelope that certifies itself certifies nothing. A refusal is sent before
return only while the parent has not already ended the admitted exchange.

The message sequence is checked by 'ChildProtocolState' rather than by the
order of statements here, so a receiver cannot answer a grant it never asked
for.
-}
module HostBootstrap.Handoff.Receiver (
    -- * Closed authenticated branches
    ReceivedEdge,
    ReceivedRecoveryDescent,

    -- * The exchange
    withIsolatedReceivedHandoffEdge,
    withProviderDependencyClientKernel,
    requireProviderDependencyPackageAdmissionKernel,
    subtreeDependencyKeysKernel,
    seedProviderDependencyCarrierKernel,

    -- * Failures
    ReceiverError (..),
    receiverErrorMessage,
) where

import Control.Concurrent.MVar (modifyMVar, modifyMVarMasked, newMVar)
import qualified Control.Exception as Exception
import Control.Exception.Safe (SomeException, throwIO, try)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    ProjectVerb (ProjectDestroy, ProjectDown, ProjectUp),
 )
import HostBootstrap.Config.Vocab (Harness, Production)
import HostBootstrap.Handoff (
    AuthenticatedConfigPayload,
    AuthenticatedRootScope,
    HandoffBinding,
    HandoffError (HandoffBindingMismatch, HandoffWireTrailingBytes),
    HandoffPayloadKind (NarrowedProjectConfig, ProductionMigrationFrameWire, RecoveredFrameAdapterWire, RecoveryAdapterWire),
    HandoffScope,
    ProjectVerificationKey,
    VerifiedHandoff,
    authenticatedConfigDigest,
    challengeBytes,
    frameWire,
    freshChallenge,
    handoffChildConfigDigest,
    handoffChildFrame,
    handoffErrorMessage,
    handoffGrantFromSignature,
    handoffInstalledProject,
    handoffParentFrame,
    handoffPayloadKind,
    handoffPhase,
    handoffPlanRevision,
    handoffScope,
    handoffScopeProject,
    handoffScopeTag,
    handoffSpecDigest,
    handoffVerb,
    harnessScopeCapsuleRun,
    mkRecoveryProjectionBindingFromRoute,
    productionScopeTag,
    providerDependencyPackagesFromFields,
    providerDependencyProbeRequestFields,
    providerDependencyProbeResponseFromFields,
    recoveryWireGrantFromSignature,
    renderAuthenticatedRootScope,
    renderRecoveryProjectionBinding,
    takeHandoffFrame,
    verificationKeyDigest,
    verifiedConfigPayload,
    verifiedHandoffBinding,
    verifiedHandoffRoute,
    verifyHandoff,
    withAuthenticatedRootScopeFromWire,
    withHandoffBindingFromWire,
    withRecoveryProjectionBindingInput,
    withVerifiedRecoveryChildPackage,
    withVerifiedRecoveryWire,
    withVerifiedRootedPayloadBinding,
 )
import HostBootstrap.Handoff.Protocol (
    ChildProtocolState,
    HandoffChannel,
    ProtocolError,
    ProtocolMessage,
    ProtocolTag (AcceptedTag, AcknowledgedTag, ChallengeTag, CompletedTag, GrantTag, OfferTag, ProviderDependencyPackageTag, ProviderDependencyProbeRequestTag, ProviderDependencyProbeResponseTag, RefusedTag),
    channelReceive,
    channelSend,
    childProtocolFinished,
    childProtocolReceive,
    childProtocolSend,
    initialChildProtocolState,
    protocolErrorMessage,
    protocolMessage,
    protocolMessageFields,
    protocolMessageRequestId,
    protocolMessageTag,
    withPrivateProtocolStdio,
 )
import HostBootstrap.Handoff.Receiver.Internal (
    ReceivedEdge,
    ReceivedRecoveryDescent,
    claimReceivedEdgeClient,
    closeReceivedEdgeClient,
    mkReceivedEdge,
    mkReceivedRecoveryDescent,
    newReceivedEdgeClient,
    receivedEdgeChannel,
    receivedEdgeProgressOpen,
    receivedEdgeRequestId,
    releaseReceivedEdgeClient,
    stopReceivedEdgeAnnouncement,
 )
import qualified HostBootstrap.Lifecycle.Dependency.Internal as Dependency
import HostBootstrap.Lifecycle.Execution.Internal (
    CarriedOperation (..),
    ObservationVersion (..),
    ResourceCarrier,
    ResourceGeneration (..),
    mintCarriedPlanBinding,
    mintTransferredCarriedResource,
    newStepRuntime,
    pushCarriedResource,
    registerStepRuntimeDependencyPackage,
    replaceStepRuntimeDependencyService,
 )
import HostBootstrap.Lifecycle.Recovery (decodeRecoveryAdapterWire, isRecoveredFrameBatchWireKernel, isRecoveryAdapterWire, withVerifiedRecoveredFrameWorkKernel)

-- ---------------------------------------------------------------------------
-- The exchange

{- | Run the dedicated child exchange on descriptors nothing else can reach.

A child launched for a recursive lifecycle is handed one duplex channel and it
is the process's own standard input and output. That is a workable transport
and an unworkable ambient environment: the very descriptors the root's frames
travel on are also the ones an ordinary @getLine@ reads from and an ordinary
@putStrLn@ writes to. A single diagnostic line printed by a configuration
decoder, a plan projection, or a lifecycle effect is not a cosmetic problem —
it is a byte in the middle of a length-framed protocol message.

So the receiver takes the descriptors before anything else can, through
'withPrivateProtocolStdio' — the one owner of that isolation, shared with every
other end of this channel, because a second copy of a descriptor bracket is a
second chance to get the ordering wrong. Nothing here inspects, chooses, or
accepts a descriptor: the entry takes no channel and no handle, so there is no
argument through which a caller supplies one and no seam through which a test
substitutes one.
-}
withIsolatedReceivedHandoffEdge ::
    InstalledProjectIdentity projectId ->
    -- | the independently installed verification key — never one the offer supplied
    ProjectVerificationKey ->
    ( forall receivedGeneration.
      ReceivedEdge (Production projectId) receivedGeneration ->
      AuthenticatedConfigPayload (Production projectId) receivedGeneration ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall receivedGeneration planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb.
      ReceivedRecoveryDescent
        (Production projectId)
        receivedGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall runId receivedGeneration.
      ReceivedEdge (Harness projectId runId) receivedGeneration ->
      AuthenticatedConfigPayload (Harness projectId runId) receivedGeneration ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall runId receivedGeneration planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb.
      ReceivedRecoveryDescent
        (Harness projectId runId)
        receivedGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    IO (Either ReceiverError ())
withIsolatedReceivedHandoffEdge
    project
    key
    useProductionConfig
    useProductionRecovery
    useHarnessConfig
    useHarnessRecovery =
        withPrivateProtocolStdio $ \channel ->
            withReceivedHandoffEdge
                project
                channel
                key
                useProductionConfig
                useProductionRecovery
                useHarnessConfig
                useHarnessRecovery

{- | Run the child half of one handoff exchange, then act under it.

The independently installed project identity and key verify the leading scope
capsule before one of four closed continuations becomes reachable. Production
remains indexed by the installed @projectId@; each Harness continuation is
rank-2 in a fresh @runId@ introduced by the verified capsule. Every continuation
is also rank-2 in the authenticated broker generation. Config and recovery
evidence are classified only after the ordinary grant succeeds, and the fixed
unit result leaves no ordinary evidence-return channel.

A continuation that returns 'Left' declines the edge and returns 'ReceiverDeclined'.
Its reason, or an exception it throws, is announced only while the parent has not
already refused or acknowledged the admitted exchange. After acknowledgement a
later decline sends nothing; an exception is still re-thrown. Before that terminal
outcome, the refusal distinguishes a child failure from a lost channel.
-}
withReceivedHandoffEdge ::
    InstalledProjectIdentity projectId ->
    HandoffChannel ->
    -- | the independently installed verification key — never one the offer supplied
    ProjectVerificationKey ->
    ( forall receivedGeneration.
      ReceivedEdge (Production projectId) receivedGeneration ->
      AuthenticatedConfigPayload (Production projectId) receivedGeneration ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall receivedGeneration planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb.
      ReceivedRecoveryDescent
        (Production projectId)
        receivedGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall runId receivedGeneration.
      ReceivedEdge (Harness projectId runId) receivedGeneration ->
      AuthenticatedConfigPayload (Harness projectId runId) receivedGeneration ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall runId receivedGeneration planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb.
      ReceivedRecoveryDescent
        (Harness projectId runId)
        receivedGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    IO (Either ReceiverError ())
withReceivedHandoffEdge
    project
    channel
    key
    useProductionConfig
    useProductionRecovery
    useHarnessConfig
    useHarnessRecovery = do
        active <- newIORef (0, Just initialChildProtocolState)
        let attempt = do
                (offer, afterOffer) <- receiveMessage active channel initialChildProtocolState
                let requestId = protocolMessageRequestId offer
                (payload, token, bindingBytes, authentication) <- offerFields offer
                (scopeWire, authenticationRemainder) <-
                    fromHandoff (takeHandoffFrame authentication)
                scoped <-
                    fromHandoff
                        ( withAuthenticatedRootScopeFromWire
                            project
                            key
                            scopeWire
                            ( \authenticated scope ->
                                receiveScopedHandoffEdge
                                    authenticated
                                    scope
                                    channel
                                    key
                                    afterOffer
                                    requestId
                                    active
                                    payload
                                    token
                                    bindingBytes
                                    authenticationRemainder
                                    useProductionConfig
                                    useProductionRecovery
                            )
                            ( \authenticated scope ->
                                receiveScopedHandoffEdge
                                    authenticated
                                    scope
                                    channel
                                    key
                                    afterOffer
                                    requestId
                                    active
                                    payload
                                    token
                                    bindingBytes
                                    authenticationRemainder
                                    useHarnessConfig
                                    useHarnessRecovery
                            )
                        )
                scoped
        outcome <- runAttempt attempt
        case outcome of
            Right value -> pure (Right value)
            Left failure -> do
                announceRefusal channel active failure
                pure (Left failure)

{- | Open the hidden child client only for the lifetime of an authenticated
edge. It permits one in-flight request, consumes each nonce before sending,
and accepts one exact response carrying the edge's request identity.
-}
withProviderDependencyClientKernel ::
    ReceivedEdge scope brokerGeneration ->
    (Maybe [ByteString] -> (ByteString -> Text -> IO (Either ReceiverError (Either Text Word64))) -> IO (Either ReceiverError result)) ->
    IO (Either ReceiverError result)
withProviderDependencyClientKernel edge use = do
    claimed <- claimReceivedEdgeClient edge
    case claimed of
        Left reason -> pure (Left (ReceiverDeclined reason))
        Right () -> Exception.finally announcePackage (releaseReceivedEdgeClient edge)
  where
    announcePackage = case protocolMessage ProviderDependencyPackageTag requestId [ByteString.empty] of
        Left failure -> pure (Left (ReceiverProtocolFailure failure))
        Right requestMessage -> do
            sent <- sendIfOpen requestMessage
            case sent of
                Left failure -> pure (Left failure)
                Right () -> receivePackage
    channel = receivedEdgeChannel edge
    requestId = receivedEdgeRequestId edge
    sendIfOpen message = do
        open <- receivedEdgeProgressOpen edge
        if open
            then fmap (either (Left . ReceiverProtocolFailure) Right) (channelSend channel message)
            else pure (Left (ReceiverDeclined "the handoff protocol is already finished"))
    receiveClientMessage = Exception.mask $ \restore -> do
        incoming <- restore (channelReceive channel)
        case incoming of
            Right message
                | protocolMessageRequestId message == requestId
                    && protocolMessageTag message == RefusedTag ->
                    stopReceivedEdgeAnnouncement edge
            _ -> pure ()
        pure incoming
    receivePackage = do
        announced <- receiveClientMessage
        case announced of
            Left failure -> pure (Left (ReceiverProtocolFailure failure))
            Right message
                | protocolMessageRequestId message /= requestId ->
                    pure (Left (ReceiverWrongEdge "the provider dependency package has another request identity"))
                | protocolMessageTag message == RefusedTag -> do
                    pure (Left (refusalFrom message))
                | protocolMessageTag message /= ProviderDependencyPackageTag ->
                    pure (Left (ReceiverMalformedMessage (protocolMessageTag message) (length (protocolMessageFields message))))
                | protocolMessageFields message == [ByteString.empty] ->
                    use Nothing (\_ _ -> pure (Left (ReceiverDeclined "no provider dependency package is admitted")))
                | otherwise -> case providerDependencyPackagesFromFields (protocolMessageFields message) of
                    Left failure -> pure (Left (ReceiverDeclined failure))
                    Right packageWires -> do
                        state <- newMVar (False, [])
                        use (Just packageWires) (probe packageWires state)
    probe packageWires state packageWire nonce
        | packageWire `notElem` packageWires = pure (Left (ReceiverDeclined "the provider dependency package is not admitted"))
        | otherwise = do
            admitted <- modifyMVar state $ \current@(busy, consumed) ->
                if busy
                    then pure (current, Left (ReceiverDeclined "a provider dependency request is already outstanding"))
                    else
                        if (packageWire, nonce) `elem` consumed
                            then pure (current, Left (ReceiverDeclined "the provider dependency nonce was replayed"))
                            else
                                if length consumed >= providerClientRequestLimit
                                    then pure (current, Left (ReceiverDeclined "the provider dependency client request limit was reached"))
                                    else pure ((True, (packageWire, nonce) : consumed), Right ())
            case admitted of
                Left failure -> pure (Left failure)
                Right () -> Exception.finally (exchange packageWire nonce) (modifyMVar state (\(_, consumed) -> pure ((False, consumed), ())))
    exchange packageWire nonce = case providerDependencyProbeRequestFields packageWire nonce of
        Left failure -> pure (Left (ReceiverDeclined failure))
        Right fields -> case protocolMessage ProviderDependencyProbeRequestTag requestId fields of
            Left failure -> pure (Left (ReceiverProtocolFailure failure))
            Right message -> do
                sent <- sendIfOpen message
                case sent of
                    Left failure -> pure (Left failure)
                    Right () -> do
                        answer <- receiveClientMessage
                        case answer of
                            Left failure -> pure (Left (ReceiverProtocolFailure failure))
                            Right response
                                | protocolMessageRequestId response /= requestId ->
                                    pure (Left (ReceiverWrongEdge "the provider dependency response has another request identity"))
                                | protocolMessageTag response == RefusedTag -> do
                                    pure (Left (refusalFrom response))
                                | protocolMessageTag response /= ProviderDependencyProbeResponseTag ->
                                    pure (Left (ReceiverMalformedMessage (protocolMessageTag response) (length (protocolMessageFields response))))
                                | otherwise ->
                                    pure $
                                        either
                                            (Left . ReceiverDeclined)
                                            Right
                                            (providerDependencyProbeResponseFromFields packageWire nonce (protocolMessageFields response))

{- | Check one authenticated parent-selected package against the edge it
arrived on, before the child opens its frame executor. The edge's signed
lineage lists every frame from the root through the parent with the digest of
the plan each executes, and must end at the parent frame. The package frame
must be one of those frames (a package forwarded through several descents
keeps its producer's frame) and the plan commitment must be exactly that
frame's own plan digest, which is what the producer stamps; the scope must be
the edge's authenticated root scope; and the resource must be a dependency key
of a node placed in the child's frame or a frame below it. The first mismatch
names its field.
-}
requireProviderDependencyPackageAdmissionKernel ::
    [(Text, Text)] ->
    Text ->
    Text ->
    Text ->
    [(Text, Text)] ->
    [(Text, [Text])] ->
    ByteString ->
    Either Text ()
requireProviderDependencyPackageAdmissionKernel lineage scope parentFrame childFrame edges nodes wire = do
    package <- Dependency.runtimeDependencyPackageFromWire wire
    refuseUnless
        (endsAtParent (reverse lineage))
        "has no authenticated lineage ending at the edge's parent frame"
    refuseUnless
        (Dependency.carriedRuntimeDependencyPackageDomain package `elem` ["provider", "provider-share"])
        "is not a provider or provider-share package"
    refuseUnless (Dependency.carriedRuntimeDependencyPackageFrame package `elem` map fst lineage) "names a frame outside the authenticated edge's ancestry"
    refuseUnless
        ((Dependency.carriedRuntimeDependencyPackageFrame package, Dependency.carriedRuntimeDependencyPackagePlan package) `elem` lineage)
        "names another plan commitment"
    refuseUnless (Dependency.carriedRuntimeDependencyPackageScope package == scope) "names another authenticated scope"
    refuseUnless
        (Dependency.carriedRuntimeDependencyPackageResource package `elem` subtreeDependencyKeysKernel edges nodes childFrame)
        "names a resource no admitted local node depends on"
  where
    refuseUnless ok detail
        | ok = Right ()
        | otherwise = Left ("forward child: the admitted dependency package " <> detail)
    endsAtParent ((frame, _) : _) = frame == parentFrame
    endsAtParent [] = False

{- | The dependency keys of every node placed in the named frame or a frame below
it, given the plan's descent edges and each node's frame with its dependency keys.
A parent forwards a provider package to a child only when its resource is among
them, and the child admits one only on the same condition.
-}
subtreeDependencyKeysKernel :: [(Text, Text)] -> [(Text, [Text])] -> Text -> [Text]
subtreeDependencyKeysKernel edges nodes childFrame =
    [key | (frame, keys) <- nodes, frame `elem` subtree, key <- keys]
  where
    subtree = walkDown (length edges) childFrame
    walkDown fuel frame
        | fuel < 0 = []
        | otherwise = frame : concat [walkDown (fuel - 1) child | (parent, child) <- edges, parent == frame]

{- | Seed one admitted package, and only its canonical commitment, into the
invocation-wide registry. The package transfers ownership evidence without
the parent frame's settlement, and the hidden client becomes its live service.

The decoded package is carried data: it is rebound under a binding built from
the edge's signed lineage entry for the package's own frame and the edge's
authenticated scope, so a package that names another plan or scope is refused
before it can be registered at the receiving frame's indices.
-}
seedProviderDependencyCarrierKernel ::
    ResourceCarrier scope planId ->
    ByteString ->
    [(Text, Text)] ->
    Text ->
    (Text -> IO (Either Text (Either Text Word64))) ->
    IO (Either Text ())
seedProviderDependencyCarrierKernel carrier packageWire lineage scope client =
    case Dependency.runtimeDependencyPackageFromWire packageWire >>= rebindAdmitted of
        Left failure -> pure (Left failure)
        Right package
            | Dependency.runtimeDependencyPackageDomain package `notElem` ["provider", "provider-share"] ->
                pure (Left "forward child: the admitted dependency package is not a provider or provider-share package")
            | otherwise -> do
                -- The authenticated package transfers ownership evidence, but
                -- not the parent frame's settlement.  Version 1 is only the
                -- descriptive child-side handle version; the package binds the
                -- exact resource, generation, receipt, and live reprobe.
                pushCarriedResource
                    carrier
                    ( mintTransferredCarriedResource
                        (Dependency.runtimeDependencyPackageResource package)
                        (ResourceGeneration (Dependency.runtimeDependencyPackageGeneration package))
                        (ObservationVersion 1)
                        (CarriedOperation (Dependency.runtimeDependencyPackageResource package))
                    )
                runtime <- newStepRuntime carrier
                registered <- registerStepRuntimeDependencyPackage runtime package
                case registered of
                    Left failure -> pure (Left failure)
                    Right () -> replaceStepRuntimeDependencyService runtime package $ \requestWire ->
                        case Dependency.withRuntimeDependencyProbeRequest package requestWire id of
                            Left failure -> pure (Left failure)
                            -- The client reads the parent channel. An endpoint
                            -- deadline must not interrupt it part way, or the
                            -- late answer is read by the next request.
                            Right nonce -> Exception.uninterruptibleMask_ (fmap (encodeOutcome package nonce) (client nonce))
  where
    rebindAdmitted carried = do
        plan <-
            maybe
                (Left "forward child: the admitted dependency package names a frame outside the authenticated edge's ancestry")
                Right
                (lookup (Dependency.carriedRuntimeDependencyPackageFrame carried) lineage)
        either
            (Left . ("forward child: the admitted dependency package is refused: " <>))
            Right
            (Dependency.rebindCarriedRuntimeDependencyPackage (mintCarriedPlanBinding carrier plan scope) carried)
    encodeOutcome package nonce outcome = case outcome of
        Left failure -> Left failure
        Right (Left reason) -> Dependency.renderRuntimeDependencyProbeRefusal package nonce reason
        Right (Right observed) -> Dependency.renderRuntimeDependencyProbeResponse package nonce observed

providerClientRequestLimit :: Int
providerClientRequestLimit = 64

-- | Continue only after the capsule verifier has fixed the execution scope.
receiveScopedHandoffEdge ::
    AuthenticatedRootScope scope ->
    HandoffScope scope ->
    HandoffChannel ->
    ProjectVerificationKey ->
    ChildProtocolState ->
    Word64 ->
    IORef (Word64, Maybe ChildProtocolState) ->
    ByteString ->
    ByteString ->
    ByteString ->
    ByteString ->
    ( forall receivedGeneration.
      ReceivedEdge scope receivedGeneration ->
      AuthenticatedConfigPayload scope receivedGeneration ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall receivedGeneration planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb.
      ReceivedRecoveryDescent
        scope
        receivedGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    Attempt ()
receiveScopedHandoffEdge
    authenticated
    scope
    channel
    key
    afterOffer
    requestId
    active
    payload
    token
    bindingBytes
    authentication
    useConfig
    useRecovery = do
        requireOfferPayloadBound payload
        (offeredKeyDigest, evidence) <- fromHandoff (takeHandoffFrame authentication)
        requireInstalledKey key offeredKeyDigest
        bound <-
            fromHandoff
                ( withHandoffBindingFromWire scope bindingBytes $ \binding -> do
                    checkScope scope binding
                    challenge <- liftAttempt freshChallenge
                    afterChallenge <-
                        sendMessage
                            active
                            channel
                            afterOffer
                            ChallengeTag
                            requestId
                            [challengeBytes challenge]
                    (grantMessage, afterGrant) <- receiveMessage active channel afterChallenge
                    (signature, signerKeyDigest) <- grantFields grantMessage
                    requireInstalledKey key signerKeyDigest
                    verified <-
                        fromHandoff
                            ( verifyHandoff
                                key
                                (frameWire payload <> frameWire token <> frameWire bindingBytes)
                                binding
                                challenge
                                (handoffGrantFromSignature signature)
                            )
                    (acceptedDigest, branch) <-
                        classifyVerified
                            authenticated
                            channel
                            requestId
                            active
                            key
                            evidence
                            verified
                            useConfig
                            useRecovery
                    afterAccepted <-
                        sendMessage
                            active
                            channel
                            afterGrant
                            AcceptedTag
                            requestId
                            [TextEncoding.encodeUtf8 acceptedDigest]
                    used <-
                        liftAttempt
                            (try (runTerminalAction channel afterAccepted requestId active branch))
                    case used of
                        Left (failure :: SomeException) -> do
                            liftAttempt
                                ( announceRefusal
                                    channel
                                    active
                                    (ReceiverCrashed (firstLine (show failure)))
                                )
                            liftAttempt (throwIO failure)
                        Right (Left failure) -> failAttempt failure
                        Right (Right ()) -> pure ()
                )
        bound

runTerminalAction ::
    HandoffChannel ->
    ChildProtocolState ->
    Word64 ->
    IORef (Word64, Maybe ChildProtocolState) ->
    ((ByteString -> IO (Either ReceiverError ())) -> IO (Either Text ())) ->
    IO (Either ReceiverError ())
runTerminalAction channel state requestId active useTerminal = Exception.mask $ \restore -> do
    sendState <- newMVar (False, False, False)
    let sendReport report = do
            sent <- modifyMVarMasked sendState $ \current@(closed, attempted, _) ->
                if closed
                    then
                        pure
                            ( current
                            , Right (Left (ReceiverDeclined "the terminal report sender is closed"))
                            )
                    else
                        if attempted
                            then
                                pure
                                    ( current
                                    , Right
                                        (Left (ReceiverDeclined "the terminal report sender was already used"))
                                    )
                            else do
                                attemptedSend <-
                                    Exception.try
                                        ( runAttempt $ do
                                            awaiting <- sendMessage active channel state CompletedTag requestId [report]
                                            (acknowledged, _finished) <- receiveMessage active channel awaiting
                                            if protocolMessageTag acknowledged == AcknowledgedTag
                                                then pure ()
                                                else failAttempt (ReceiverDeclined "the parent did not acknowledge the terminal report")
                                        )
                                case attemptedSend of
                                    Left (failure :: SomeException) ->
                                        pure ((False, True, False), Left failure)
                                    Right outcome -> do
                                        pure
                                            ( (False, True, either (const False) (const True) outcome)
                                            , Right (() <$ outcome)
                                            )
            case sent of
                Left failure -> Exception.throwIO failure
                Right outcome -> pure outcome
    used <- Exception.try (restore (useTerminal sendReport))
    delivered <-
        Exception.uninterruptibleMask_
            ( modifyMVar sendState $ \(_, attempted, completed) ->
                pure ((True, attempted, completed), completed)
            )
    case used of
        Left (failure :: SomeException) -> Exception.throwIO failure
        Right (Left reason) -> pure (Left (ReceiverDeclined reason))
        Right (Right ())
            | delivered -> pure (Right ())
            | otherwise ->
                pure
                    ( Left
                        (ReceiverDeclined "the terminal action returned without one successful report send")
                    )

-- ---------------------------------------------------------------------------
-- Message shapes

offerFields :: ProtocolMessage -> Attempt (ByteString, ByteString, ByteString, ByteString)
offerFields message = case protocolMessageFields message of
    [payload, token, binding, authentication] ->
        pure (payload, token, binding, authentication)
    fields -> failAttempt (ReceiverMalformedMessage OfferTag (length fields))

maxEmbeddedOfferPayloadBytes :: Int
maxEmbeddedOfferPayloadBytes = 7 * 1024 * 1024

requireOfferPayloadBound :: ByteString -> Attempt ()
requireOfferPayloadBound payload
    | ByteString.length payload <= maxEmbeddedOfferPayloadBytes = pure ()
    | otherwise =
        failAttempt
            (ReceiverWrongEdge "the embedded Offer payload exceeds its strict sub-ceiling")

grantFields :: ProtocolMessage -> Attempt (ByteString, ByteString)
grantFields message = case protocolMessageFields message of
    [signature, keyDigest] -> pure (signature, keyDigest)
    fields -> failAttempt (ReceiverMalformedMessage GrantTag (length fields))

{- | Compare the digest the peer named against the digest of the key this
binary has installed.

This is a fast, legible refusal for the ordinary operational mistake — a child
image carrying last generation's installed key. It is never a key *source*: the
signature is checked against 'ProjectVerificationKey' regardless of what the
message said.
-}
requireInstalledKey :: ProjectVerificationKey -> ByteString -> Attempt ()
requireInstalledKey key offered
    | TextEncoding.encodeUtf8 (verificationKeyDigest key) == offered = pure ()
    | otherwise = failAttempt ReceiverKeyMismatch

-- | Narrow only the independently installed scope before signature work.
checkScope ::
    HandoffScope scope ->
    HandoffBinding scope brokerGeneration ->
    Attempt ()
checkScope scope binding = do
    require
        (handoffInstalledProject binding == handoffScopeProject scope)
        ("the offered edge names project " <> handoffInstalledProject binding)
    require
        (handoffScope binding == handoffScopeTag scope)
        ("the offered edge names scope " <> handoffScope binding)
  where
    require True _ = pure ()
    require False detail = failAttempt (ReceiverWrongEdge detail)

{- | Classify only after the ordinary one-use edge is authenticated.

The returned action is deliberately not run here. The caller first advances
the protocol through 'AcceptedTag'; only then can either callback observe its
joint branch evidence.
-}
classifyVerified ::
    AuthenticatedRootScope scope ->
    HandoffChannel ->
    Word64 ->
    IORef (Word64, Maybe ChildProtocolState) ->
    ProjectVerificationKey ->
    ByteString ->
    VerifiedHandoff scope brokerGeneration ->
    ( ReceivedEdge scope brokerGeneration ->
      AuthenticatedConfigPayload scope brokerGeneration ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    ( forall planDigest parentFrame childFrame recoveryWireDigest recoveryWireId verb.
      ReceivedRecoveryDescent
        scope
        brokerGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
      (ByteString -> IO (Either ReceiverError ())) ->
      IO (Either Text ())
    ) ->
    Attempt (Text, (ByteString -> IO (Either ReceiverError ())) -> IO (Either Text ()))
classifyVerified authenticated channel requestId active key evidence verified useConfig useRecovery =
    case handoffPayloadKind binding of
        NarrowedProjectConfig -> do
            rootedBytes <- configEvidence evidence
            _ <- fromHandoff (withVerifiedRootedPayloadBinding verified rootedBytes id)
            admitted <- fromHandoff (verifiedConfigPayload verified)
            pure
                ( authenticatedConfigDigest admitted
                , \sendReport -> do
                    client <- newReceivedEdgeClient
                    let edge = mkReceivedEdge authenticated verified channel requestId active client
                    useConfig edge admitted (\report -> closeReceivedEdgeClient edge >> sendReport report)
                )
        RecoveryAdapterWire ->
            case (handoffVerb binding, handoffPhase binding) of
                ("down", "teardown") ->
                    classifyRecovery ProjectDown
                ("destroy", "teardown") ->
                    classifyRecovery ProjectDestroy
                ("up", "teardown") ->
                    classifyRecovery ProjectUp
                (verb, "teardown") ->
                    failAttempt
                        ( ReceiverWrongEdge
                            ("a recovery adapter has an unsupported verb, received " <> verb)
                        )
                (_, phase) ->
                    failAttempt
                        ( ReceiverWrongEdge
                            ("a recovery adapter must authorize teardown, received " <> phase)
                        )
        RecoveredFrameAdapterWire ->
            case (handoffVerb binding, handoffPhase binding) of
                ("destroy", "teardown") -> classifyRecovery ProjectDestroy
                _ -> failAttempt (ReceiverWrongEdge "a recovered-frame adapter must authorize Destroy teardown")
        ProductionMigrationFrameWire ->
            case (handoffVerb binding, handoffPhase binding) of
                ("down", "teardown") -> classifyRecovery ProjectDown
                ("destroy", "teardown") -> classifyRecovery ProjectDestroy
                _ -> failAttempt (ReceiverWrongEdge "a Production migration frame must authorize Down or Destroy teardown")
  where
    binding = verifiedHandoffBinding verified
    harnessScope = case harnessScopeCapsuleRun (renderAuthenticatedRootScope authenticated) of
        Right _ -> True
        Left _ -> False

    validBatchScope = case handoffPayloadKind binding of
        RecoveredFrameAdapterWire -> harnessScope && handoffVerb binding == "destroy"
        ProductionMigrationFrameWire ->
            handoffScope binding == productionScopeTag && handoffVerb binding `elem` ["down", "destroy"]
        _ -> False

    classifyRecovery ::
        ProjectVerb verb ->
        Attempt (Text, (ByteString -> IO (Either ReceiverError ())) -> IO (Either Text ()))
    classifyRecovery verb = do
        (rootedBytes, projectionBytes, signature) <- recoveryEvidence evidence
        rooted <- fromHandoff (withVerifiedRootedPayloadBinding verified rootedBytes id)
        (package, startup, adapter) <-
            fromHandoff
                (withVerifiedRecoveryChildPackage verified rooted (,,))
        if isRecoveredFrameBatchWireKernel adapter
            then
                if not validBatchScope
                    then failAttempt (ReceiverWrongEdge "the recovered resource batch names an incompatible scope or verb")
                    else case withVerifiedRecoveredFrameWorkKernel (handoffSpecDigest binding) (handoffChildFrame binding) adapter startup (\_ _ -> ()) of
                        Left reason -> failAttempt (ReceiverWrongEdge reason)
                        Right () -> pure ()
            else validateLegacyAdapter adapter
        inputAction <-
            fromHandoff
                ( withRecoveryProjectionBindingInput
                    (handoffPlanRevision binding)
                    (handoffParentFrame binding)
                    (handoffChildFrame binding)
                    ( \input ->
                        case mkRecoveryProjectionBindingFromRoute
                            verb
                            (verifiedHandoffRoute verified)
                            input
                            adapter
                            ( \projection ->
                                if renderRecoveryProjectionBinding projection /= projectionBytes
                                    then
                                        Left
                                            ( HandoffBindingMismatch
                                                "the recovery evidence projection is not canonical for the authenticated adapter"
                                            )
                                    else do
                                        grant <- recoveryWireGrantFromSignature projection signature
                                        withVerifiedRecoveryWire
                                            key
                                            projection
                                            adapter
                                            grant
                                            ( \wire sendReport -> do
                                                client <- newReceivedEdgeClient
                                                let edge =
                                                        mkReceivedEdge
                                                            authenticated
                                                            verified
                                                            channel
                                                            requestId
                                                            active
                                                            client
                                                    descent =
                                                        mkReceivedRecoveryDescent
                                                            edge
                                                            rooted
                                                            package
                                                            verb
                                                            projection
                                                            grant
                                                            wire
                                                useRecovery descent sendReport
                                            )
                            ) of
                            Left failure -> failAttempt (ReceiverHandoffFailure failure)
                            Right result -> fromHandoff result
                    )
                )
        action <- inputAction
        pure (handoffChildConfigDigest binding, action)

    validateLegacyAdapter adapter
        | handoffPayloadKind binding == ProductionMigrationFrameWire =
            failAttempt (ReceiverWrongEdge "a Production migration frame binding requires an exact resource batch")
        | isRecoveryAdapterWire adapter = case decodeRecoveryAdapterWire adapter of
            Left reason -> failAttempt (ReceiverWrongEdge reason)
            Right (_setDigest, frame, kind, revision)
                | frame /= handoffChildFrame binding ->
                    failAttempt (ReceiverWrongEdge "the recovered-frame adapter names a different child frame")
                | kind `notElem` ["preserve", "core-managed", "project-managed", "step-declared"] || revision /= 1 ->
                    failAttempt (ReceiverWrongEdge "the recovered-frame adapter is not in the core's closed table")
                | otherwise -> pure ()
        | handoffPayloadKind binding == RecoveredFrameAdapterWire =
            failAttempt (ReceiverWrongEdge "the abandoned recovery edge requires a recovered-frame adapter")
        | otherwise = pure ()

configEvidence :: ByteString -> Attempt ByteString
configEvidence evidence = do
    (rooted, trailing) <- fromHandoff (takeHandoffFrame evidence)
    if ByteString.null trailing
        then pure rooted
        else
            failAttempt
                (ReceiverHandoffFailure (HandoffWireTrailingBytes (ByteString.length trailing)))

recoveryEvidence :: ByteString -> Attempt (ByteString, ByteString, ByteString)
recoveryEvidence evidence = do
    (rooted, afterRooted) <- fromHandoff (takeHandoffFrame evidence)
    (projection, afterProjection) <- fromHandoff (takeHandoffFrame afterRooted)
    (signature, trailing) <- fromHandoff (takeHandoffFrame afterProjection)
    if ByteString.null trailing
        then pure (rooted, projection, signature)
        else
            failAttempt
                ( ReceiverHandoffFailure
                    (HandoffWireTrailingBytes (ByteString.length trailing))
                )

-- ---------------------------------------------------------------------------
-- Sequenced transport

{- | Receive one message and advance the child's protocol state.

An explicit refusal from the parent is reported as such rather than as an
invalid transition, because "the parent declined" and "the parent is speaking a
protocol this receiver does not know" are different operational facts.
-}
receiveMessage ::
    IORef (Word64, Maybe ChildProtocolState) ->
    HandoffChannel ->
    ChildProtocolState ->
    Attempt (ProtocolMessage, ChildProtocolState)
receiveMessage active channel state = Attempt $ Exception.mask $ \restore -> do
    received <- restore (channelReceive channel)
    runAttempt $ do
        message <- either (failAttempt . ReceiverProtocolFailure) pure received
        next <- either (failAttempt . ReceiverProtocolFailure) pure (childProtocolReceive state message)
        liftAttempt (recordProgress active message next)
        case protocolMessageTag message of
            RefusedTag -> failAttempt (refusalFrom message)
            _ -> pure (message, next)

refusalFrom :: ProtocolMessage -> ReceiverError
refusalFrom message = case protocolMessageFields message of
    [code, detail] -> ReceiverRefusedByParent (lossyText code) (lossyText detail)
    _ -> ReceiverRefusedByParent "unspecified" ""

-- | Build, validate, send, and advance the child's protocol state.
sendMessage ::
    IORef (Word64, Maybe ChildProtocolState) ->
    HandoffChannel ->
    ChildProtocolState ->
    ProtocolTag ->
    Word64 ->
    [ByteString] ->
    Attempt ChildProtocolState
sendMessage active channel state tag requestId fields = do
    (_, open) <- liftAttempt (readIORef active)
    case open of
        Nothing -> failAttempt (ReceiverDeclined "the handoff protocol is already finished")
        Just _ -> pure ()
    message <- either (failAttempt . ReceiverProtocolFailure) pure (protocolMessage tag requestId fields)
    next <- either (failAttempt . ReceiverProtocolFailure) pure (childProtocolSend state message)
    sent <- liftAttempt (channelSend channel message)
    either (failAttempt . ReceiverProtocolFailure) pure sent
    liftAttempt (recordProgress active message next)
    pure next

-- The first Offer establishes the request; no later transition reopens a stop.
recordProgress ::
    IORef (Word64, Maybe ChildProtocolState) -> ProtocolMessage -> ChildProtocolState -> IO ()
recordProgress active message state =
    atomicModifyIORef' active $ \(_, current) ->
        (
            ( protocolMessageRequestId message
            , case current of
                Nothing -> Nothing
                Just _ -> if childProtocolFinished state then Nothing else Just state
            )
        , ()
        )

{- | Tell the parent why this receiver stopped.

Best effort by construction: the channel may already be gone, and a failure to
report a failure must not replace it. A refusal before the offer arrived has no
request id to answer, so there is nothing well-formed to send.
-}
announceRefusal :: HandoffChannel -> IORef (Word64, Maybe ChildProtocolState) -> ReceiverError -> IO ()
announceRefusal channel active failure = do
    claimed <- atomicModifyIORef' active $ \current@(requestId, state) ->
        case (requestId, state, failure) of
            (0, _, _) -> (current, Nothing)
            (_, _, ReceiverRefusedByParent _ _) -> ((requestId, Nothing), Nothing)
            (_, Nothing, _) -> (current, Nothing)
            (_, Just actual, _) ->
                case protocolMessage RefusedTag requestId [refusalCode failure, refusalDetail failure] of
                    Left _ -> (current, Nothing)
                    Right message -> case childProtocolSend actual message of
                        Left _ -> (current, Nothing)
                        Right _ -> ((requestId, Nothing), Just message)
    case claimed of
        Nothing -> pure ()
        Just message -> do
            _ <- channelSend channel message
            pure ()

refusalCode :: ReceiverError -> ByteString
refusalCode failure = case failure of
    ReceiverProtocolFailure _ -> "protocol"
    ReceiverHandoffFailure _ -> "unauthenticated"
    ReceiverKeyMismatch -> "installed-key-mismatch"
    ReceiverWrongEdge _ -> "wrong-edge"
    ReceiverMalformedMessage _ _ -> "malformed-message"
    ReceiverRefusedByParent _ _ -> "parent-refused"
    ReceiverDeclined _ -> "child-declined"
    ReceiverCrashed _ -> "child-failed"

refusalDetail :: ReceiverError -> ByteString
refusalDetail = TextEncoding.encodeUtf8 . Text.pack . receiverErrorMessage

-- ---------------------------------------------------------------------------
-- Failures

{- | Every way a receiver stops.

No constructor carries the one-time token, the challenge, the signature bytes,
or the config payload; the digests a binding already publishes are the most
identifying thing a diagnostic contains.
-}
data ReceiverError
    = ReceiverProtocolFailure ProtocolError
    | ReceiverHandoffFailure HandoffError
    | -- | the offer names a key other than the one this binary installed
      ReceiverKeyMismatch
    | -- | the edge does not describe this binary
      ReceiverWrongEdge Text
    | -- | the tag arrived with a field count its shape does not have
      ReceiverMalformedMessage ProtocolTag Int
    | -- | the parent declined: code, then detail
      ReceiverRefusedByParent Text Text
    | -- | this binary declined the edge it authenticated
      ReceiverDeclined Text
    | -- | this binary failed under an edge it had accepted
      ReceiverCrashed Text
    deriving (Eq, Show)

-- | A one-line diagnostic.
receiverErrorMessage :: ReceiverError -> String
receiverErrorMessage failure = case failure of
    ReceiverProtocolFailure detail -> protocolErrorMessage detail
    ReceiverHandoffFailure detail -> handoffErrorMessage detail
    ReceiverKeyMismatch ->
        "handoff receiver: the offer names a project key other than the installed one"
    ReceiverWrongEdge detail -> "handoff receiver: " <> Text.unpack detail
    ReceiverMalformedMessage tag actual ->
        "handoff receiver: " <> show tag <> " arrived with " <> show actual <> " fields"
    ReceiverRefusedByParent code detail ->
        "handoff receiver: the parent refused (" <> Text.unpack code <> "): " <> Text.unpack detail
    ReceiverDeclined reason -> "handoff receiver: declined the edge: " <> Text.unpack reason
    ReceiverCrashed detail ->
        "handoff receiver: failed under the accepted edge: " <> Text.unpack detail

-- ---------------------------------------------------------------------------
-- A short-circuiting exchange

{- | The exchange is a sequence in which any step can refuse, so it is written
as one. The alternative — nesting a @case@ per message — buries the protocol
order under its error handling, which is the part a reader most needs to see.
-}
newtype Attempt a = Attempt {runAttempt :: IO (Either ReceiverError a)}

instance Functor Attempt where
    fmap f (Attempt action) = Attempt (fmap (fmap f) action)

instance Applicative Attempt where
    pure = Attempt . pure . Right
    Attempt f <*> Attempt x =
        Attempt $ do
            function <- f
            case function of
                Left failure -> pure (Left failure)
                Right g -> fmap (fmap g) x

instance Monad Attempt where
    Attempt action >>= f =
        Attempt $ do
            outcome <- action
            case outcome of
                Left failure -> pure (Left failure)
                Right value -> runAttempt (f value)

liftAttempt :: IO a -> Attempt a
liftAttempt = Attempt . fmap Right

failAttempt :: ReceiverError -> Attempt a
failAttempt = Attempt . pure . Left

fromHandoff :: Either HandoffError a -> Attempt a
fromHandoff = either (failAttempt . ReceiverHandoffFailure) pure

lossyText :: ByteString -> Text
lossyText = TextEncoding.decodeUtf8Lenient

firstLine :: String -> Text
firstLine = Text.pack . takeWhile (/= '\n')
