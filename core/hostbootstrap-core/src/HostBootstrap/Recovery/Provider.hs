{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | Provider recovery at the lifecycle boundary.

The recovery interpreter owns the recovery wire. It verifies the admitted
protected gate, the retained plan snapshot and the owned predecessor bundle,
reduces them to the provider's own checked 'RetainedProviderGeneration', and
asks the provider boundary for the conditional stop or release. The provider
modules never see a snapshot, a gate or a predecessor wire, and the native
transaction keeps validating the origin claim under its held entry.
-}
module HostBootstrap.Recovery.Provider (
    runRecoveredProviderDelete,
    runRecoveredProviderStop,
)
where

import Control.Monad (unless)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT, throwE)
import qualified Data.ByteString as ByteString
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.Lifecycle.Plan (CanonicalPlanSnapshot, canonicalPlanRecoveryProviderKernel, canonicalPlanSnapshotDigest)
import HostBootstrap.Lifecycle.Prepared (
    PreparedGate,
    preparedGateFence,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
 )
import HostBootstrap.Lifecycle.Prepared.Internal (preparedGateSupersessionGeneration)
import HostBootstrap.Lifecycle.ResourceRecord (verifyExactResourceRecordBundleKernel, withVerifiedResourceRecordBundleKernel)
import HostBootstrap.Reconcile (FailureDetail (..), ReconcileError (Failure), RecoveryDisposition (ReprobeBeforeRetry))
import HostBootstrap.Substrate.Provider.Backend (
    RetainedProviderGeneration (..),
    StrongProviderBackend,
    discoverStrongProviderBackend,
    rootedProviderBackendSpec,
    runRetainedGenerationProviderDelete,
    runRetainedGenerationProviderStop,
 )

-- | Release only the provider generation named by the admitted recovery gate, retained plan and owned predecessor.
runRecoveredProviderDelete ::
    HostConfig -> CanonicalPlanSnapshot -> Text -> PreparedGate -> ByteString.ByteString -> IO (Either ReconcileError ())
runRecoveredProviderDelete =
    runRecoveredProvider "delete recovered provider" runRetainedGenerationProviderDelete

-- | Stop the exact retained provider without relinquishing its ownership.
runRecoveredProviderStop ::
    HostConfig -> CanonicalPlanSnapshot -> Text -> PreparedGate -> ByteString.ByteString -> IO (Either ReconcileError ())
runRecoveredProviderStop =
    runRecoveredProvider "stop recovered provider" runRetainedGenerationProviderStop

runRecoveredProvider ::
    Text ->
    (forall backendId. StrongProviderBackend backendId -> RetainedProviderGeneration -> IO (Either ReconcileError ())) ->
    HostConfig ->
    CanonicalPlanSnapshot ->
    Text ->
    PreparedGate ->
    ByteString.ByteString ->
    IO (Either ReconcileError ())
runRecoveredProvider action transact cfg snapshot frame gate predecessor = runExceptT $ do
    unless
        ( preparedGatePlan gate == plan
            && operation == "core:deploy-vm"
            && preparedGateFence gate > 0
            && maybe False (> 0) (preparedGateSupersessionGeneration gate)
            && not (Text.null (preparedGateSession gate))
        )
        (throwE (refuse "the protected recovery gate names another provider operation"))
    record <- either (throwE . refuse) pure (verifyExactResourceRecordBundleKernel plan frame operation predecessor)
    generation <-
        withVerifiedResourceRecordBundleKernel
            record
            (\_ owned _ -> pure owned)
            (\_ _ _ _ _ _ _ -> throwE (refuse "the recovered provider predecessor is already released"))
    description <- either (throwE . refuse) pure (canonicalPlanRecoveryProviderKernel snapshot frame operation)
    spec <- either throwE pure (rootedProviderBackendSpec cfg description)
    resolved <-
        lift $
            discoverStrongProviderBackend cfg spec $ \backend ->
                transact backend (RetainedProviderGeneration plan operation generation)
    ExceptT (pure (resolved >>= id))
  where
    plan = canonicalPlanSnapshotDigest snapshot
    operation = preparedGateOperation gate
    refuse reason = Failure (FailureDetail action reason ReprobeBeforeRetry)
