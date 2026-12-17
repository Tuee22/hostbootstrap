{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | The signed handoff's refusal of a payload swapped after signing, shared with its
isolated mutation proof.

A grant signs the canonical binding, the one-time token and the receiver's fresh
challenge. It does not sign the payload bytes: the binding carries only their digest, so a
receiver that stops recomputing the digest of the bytes it actually received would admit
any payload under a perfectly valid grant. The case swaps the payload frame after the root
has signed and requires the receiver to refuse the envelope before any verified payload
exists.

The designated assertion reads what an admitting receiver would hand on. If the verdict is
an admission at all, the verified payload must still be the exact bytes the root
authenticated. That literal is written here independently of the digest comparison under
test, so a receiver that no longer compares digests is exposed by the bytes it accepted and
not by a diagnostic it never produced.
-}
module HandoffPayloadAdmissionSpec (BrokerProvider, payloadSwapRefused) where

import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.Kind (Type)
import HostBootstrap.Authority (VerbUp)
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Handoff (
    HandoffBinding,
    HandoffBindingInput (..),
    HandoffError (HandoffPayloadDigestMismatch),
    HandoffOffer,
    HandoffPayloadKind (NarrowedProjectConfig),
    RootBroker,
    childConfigDigest,
    frameWire,
    freshChallenge,
    grantHandoff,
    handoffOfferWire,
    mkHandoffOffer,
    registerHandoffEdge,
    relayBinding,
    rootBrokerVerificationKey,
    verifiedHandoffPayload,
    verifyHandoff,
 )
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | How a caller brackets a genuine root broker for one production project. The core suite
supplies its lifecycle-rooted bracket; the isolated prefix supplies the same broker minted
directly from the authority kernel, because the full lifecycle layer is not part of the
handoff's import closure.
-}
type BrokerProvider =
    ( forall projectId (brokerGeneration :: Type).
      RootBroker (Production projectId) brokerGeneration VerbUp ->
      IO ()
    ) ->
    IO ()

{- | A payload swapped after the root signed is refused against the digest the binding
carries, and no verified payload is produced for the swapped bytes.

The first check runs only when the receiver admitted the swapped envelope: whatever it then
returns as the verified payload must be the bytes the root authenticated. Admitting the
attacker's bytes is exactly what a receiver without the digest comparison does, because
the grant's signature covers the binding and not the payload.
-}
payloadSwapRefused :: BrokerProvider -> TestTree
payloadSwapRefused withBroker =
    testCase "a payload swapped after signing fails its bound digest" $
        withBroker $ \broker -> do
            (binding, offer) <- newOffer broker childPayload
            challenge <- freshChallenge
            grant <- expectRight =<< grantHandoff broker offer challenge
            let original = handoffOfferWire offer
                swapped = frameWire "message = \"attacker\"" <> dropFirstFrame original
                verdict = verifyHandoff (rootBrokerVerificationKey broker) swapped binding challenge grant
            case verdict of
                Right admitted -> verifiedHandoffPayload admitted @?= childPayload
                Left _ -> pure ()
            case verdict of
                Left (HandoffPayloadDigestMismatch expected actual) ->
                    assertBool "the digests differ" (expected /= actual)
                other -> assertFailure ("expected a digest refusal, got " <> show other)

childPayload :: ByteString.ByteString
childPayload = ByteStringChar8.pack "{ message = \"Hello, world!\" }"

dropFirstFrame :: ByteString.ByteString -> ByteString.ByteString
dropFirstFrame = ByteString.drop (ByteString.length (frameWire childPayload))

bindingInputFor :: ByteString.ByteString -> HandoffBindingInput
bindingInputFor payload =
    HandoffBindingInput
        { requestedSpecDigest = "spec-digest-1"
        , requestedPayloadKind = NarrowedProjectConfig
        , requestedPlanRevision = "rev-1"
        , requestedParentLineage = []
        , requestedParentFrame = "vm-orchestrator-1"
        , requestedChildFrame = "vm-project-container-2"
        , requestedChildConfigDigest = childConfigDigest payload
        , requestedPhase = "execute"
        }

newOffer ::
    RootBroker scope brokerGeneration verb ->
    ByteString.ByteString ->
    IO
        ( HandoffBinding scope brokerGeneration
        , HandoffOffer scope brokerGeneration
        )
newOffer broker payload = do
    (relay, token) <- expectRight =<< registerHandoffEdge broker (bindingInputFor payload)
    offer <- expectRight (mkHandoffOffer relay payload token)
    pure (relayBinding relay, offer)

expectRight :: (Show failure) => Either failure value -> IO value
expectRight = either (assertFailure . show) pure
