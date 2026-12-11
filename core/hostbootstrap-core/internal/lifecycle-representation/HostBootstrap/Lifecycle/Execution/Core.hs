{-# LANGUAGE RoleAnnotations #-}

{- | Shared package-private execution-state representation.

The main library specializes the gate and dependency payload to its own types
and owns registry, service and gate policy. This module retains the actual
references without importing descriptor, gate or dependency representations.
-}
module HostBootstrap.Lifecycle.Execution.Core (
    ResourceGeneration (..),
    ObservationVersion (..),
    CarriedFrame (..),
    CarriedOperation (..),
    CarriedResource,
    mintTransferredCarriedResource,
    mintSettledCarriedResource,
    carriedResourceKey,
    carriedResourceGeneration,
    carriedResourceObservationVersion,
    carriedResourceOwnershipOperation,
    carriedResourceIsOwned,
    carriedResourceSettlement,
    ResourceCarrierCore,
    newResourceCarrierCore,
    resourceCarrierCoreRefs,
    pushCarriedResource,
    readCarriedResources,
    StepRuntimeCore,
    newStepRuntimeCore,
    stepRuntimeCoreRefs,
) where

import Data.ByteString (ByteString)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Word (Word64)

{- | The ownership generation a carried resource was settled or transferred at.

A role newtype: the generation and the observation version are both counters,
so a swap between them compiles unless each has its own type.
-}
newtype ResourceGeneration = ResourceGeneration {resourceGenerationWord :: Word64}
    deriving (Eq, Show)

-- | The observation version a carried resource was last settled at.
newtype ObservationVersion = ObservationVersion {observationVersionWord :: Word64}
    deriving (Eq, Show)

-- | The frame whose canonical resource member a settlement must publish.
newtype CarriedFrame = CarriedFrame {carriedFrameText :: Text}
    deriving (Eq, Show)

-- | The ownership operation key a carried resource's evidence names.
newtype CarriedOperation = CarriedOperation {carriedOperationText :: Text}
    deriving (Eq, Show)

{- | One resource settlement or transferred ownership receipt, erased of its
generative indices. Only an owned entry can be opened as managed authority.

"HostBootstrap.Reconcile" retains local managed identities with their settlement
and reopens handles under fresh skolems. "HostBootstrap.Handoff.Process" seeds
authenticated transferred ownership without the parent frame's settlement;
"HostBootstrap.Chain" publishes local settlements before acknowledging outcomes.
A generative handle is never serialised (§ EE), so dependent nodes reopen the
retained evidence inside one interpretation.
-}
data CarriedResource = CarriedResource Text ResourceGeneration ObservationVersion CarriedOperation Bool (Maybe (CarriedFrame, Maybe ByteString, ByteString))
    deriving (Eq, Show)

{- | Reconstitute authenticated ownership evidence transferred from another
lifecycle frame without claiming that this frame owns its settlement.
-}
mintTransferredCarriedResource :: Text -> ResourceGeneration -> ObservationVersion -> CarriedOperation -> CarriedResource
mintTransferredCarriedResource key generation version operation =
    CarriedResource key generation version operation True Nothing

{- | Retain the exact frame and canonical resource member that Chain must
publish before acknowledging the matching operation outcome.
-}
mintSettledCarriedResource :: Text -> ResourceGeneration -> ObservationVersion -> CarriedFrame -> CarriedOperation -> Bool -> Maybe ByteString -> ByteString -> CarriedResource
mintSettledCarriedResource key generation version frame operation owned expected bytes =
    CarriedResource key generation version operation owned (Just (frame, expected, bytes))

carriedResourceKey :: CarriedResource -> Text
carriedResourceKey (CarriedResource key _ _ _ _ _) = key

carriedResourceGeneration :: CarriedResource -> ResourceGeneration
carriedResourceGeneration (CarriedResource _ generation _ _ _ _) = generation

carriedResourceObservationVersion :: CarriedResource -> ObservationVersion
carriedResourceObservationVersion (CarriedResource _ _ version _ _ _) = version

carriedResourceOwnershipOperation :: CarriedResource -> CarriedOperation
carriedResourceOwnershipOperation (CarriedResource _ _ _ operation _ _) = operation

carriedResourceIsOwned :: CarriedResource -> Bool
carriedResourceIsOwned (CarriedResource _ _ _ _ owned _) = owned

carriedResourceSettlement :: CarriedResource -> Maybe (CarriedFrame, Maybe ByteString, ByteString)
carriedResourceSettlement (CarriedResource _ _ _ _ _ settlement) = settlement

{- | The references shared by one exact plan interpretation.

The dependency payload is supplied by the main library. All parameters are
nominal so neither a carrier's scope, plan nor payload identity can be relabelled.
-}
newtype ResourceCarrierCore scope planId dependencyPayload
    = ResourceCarrierCore
        ( IORef [CarriedResource]
        , IORef [dependencyPayload]
        , IORef [(Text, Text, ByteString -> IO (Either Text ByteString))]
        , IORef (Maybe (ByteString -> IO (Either Text ByteString)))
        )

type role ResourceCarrierCore nominal nominal nominal

newResourceCarrierCore :: IO (ResourceCarrierCore scope planId dependencyPayload)
newResourceCarrierCore = do
    carried <- newIORef []
    packages <- newIORef []
    services <- newIORef []
    activation <- newIORef Nothing
    pure (ResourceCarrierCore (carried, packages, services, activation))

-- | Borrow the actual references for main's registry and service algorithms.
resourceCarrierCoreRefs ::
    ResourceCarrierCore scope planId dependencyPayload ->
    ( IORef [CarriedResource]
    , IORef [dependencyPayload]
    , IORef [(Text, Text, ByteString -> IO (Either Text ByteString))]
    , IORef (Maybe (ByteString -> IO (Either Text ByteString)))
    )
resourceCarrierCoreRefs (ResourceCarrierCore refs) = refs

{- | Keep one entry per resource key. A release replaces any previous owned
entry, leaving only its settlement for publication.
-}
pushCarriedResource :: ResourceCarrierCore scope planId dependencyPayload -> CarriedResource -> IO ()
pushCarriedResource (ResourceCarrierCore (entries, _, _, _)) entry =
    atomicModifyIORef'
        entries
        ( \carried ->
            ( filter ((/= carriedResourceKey entry) . carriedResourceKey) carried ++ [entry]
            , ()
            )
        )

readCarriedResources :: ResourceCarrierCore scope planId dependencyPayload -> IO [CarriedResource]
readCarriedResources (ResourceCarrierCore (entries, _, _, _)) = readIORef entries

{- | One node's gate references and its interpretation's shared carrier.

The gate and dependency payload are supplied by main. This representation
contains no operation-key projection or gate-matching policy.
-}
data StepRuntimeCore scope planId gate dependencyPayload
    = StepRuntimeCore
        (IORef (Maybe gate))
        (IORef [gate])
        (IORef [gate])
        (ResourceCarrierCore scope planId dependencyPayload)

type role StepRuntimeCore nominal nominal nominal nominal

-- | Allocate empty own, available and taken gate references over the actual carrier.
newStepRuntimeCore ::
    ResourceCarrierCore scope planId dependencyPayload ->
    IO (StepRuntimeCore scope planId gate dependencyPayload)
newStepRuntimeCore carrier = do
    own <- newIORef Nothing
    available <- newIORef []
    taken <- newIORef []
    pure (StepRuntimeCore own available taken carrier)

-- | Borrow the actual gate references and carrier for main's runtime algorithms.
stepRuntimeCoreRefs ::
    StepRuntimeCore scope planId gate dependencyPayload ->
    ( IORef (Maybe gate)
    , IORef [gate]
    , IORef [gate]
    , ResourceCarrierCore scope planId dependencyPayload
    )
stepRuntimeCoreRefs (StepRuntimeCore own available taken carrier) =
    (own, available, taken, carrier)
