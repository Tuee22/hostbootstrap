{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

module SettleStoppedProviderAsRunning where

import HostBootstrap.Lifecycle.Execution (StepExecution)
import HostBootstrap.Reconcile (
    Managed,
    OwnershipReceipt,
    ProviderResource,
    ReconcileError,
    ResourceHandle,
    Running,
    Stopped,
    carryManagedResourceSettlement,
 )

settleStoppedAsRunning ::
    forall scope planId providerId.
    StepExecution scope planId ->
    ResourceHandle scope planId providerId ProviderResource Managed Stopped ->
    OwnershipReceipt scope planId providerId ProviderResource ->
    IO (Either ReconcileError ())
settleStoppedAsRunning execution stopped receipt =
    carryManagedResourceSettlement @scope @planId @providerId @ProviderResource @Running
        execution
        stopped
        receipt
        "provider-adapter-1"
