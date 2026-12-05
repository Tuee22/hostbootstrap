module CrossMigrationBarrierActivation where

import HostBootstrap.Authority (BrokerEpoch)
import HostBootstrap.Lifecycle.Mode (BoundRunLease, ModeError, PlanMigrationBarrier, activateMigratedPlanConfigless)
import HostBootstrap.Lifecycle.Session (RehydratedResourceSet)
import HostBootstrap.Protected (ProtectedSession)

crossMigration ::
    ProtectedSession session ->
    PlanMigrationBarrier projectId oldPlanDigest firstNewPlanDigest ->
    BoundRunLease scope newSpecDigest secondNewPlanDigest brokerGeneration ->
    BrokerEpoch brokerGeneration ->
    RehydratedResourceSet scope oldPlanId brokerGeneration ->
    IO (Either ModeError ())
crossMigration session barrier bound epoch resources =
    fmap (fmap (const ())) (activateMigratedPlanConfigless session barrier bound epoch resources)
