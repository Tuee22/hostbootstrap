{-# LANGUAGE OverloadedStrings #-}

{- | The Docker daemon as a managed resource whose generation is its start.

A project installs the daemon with its own tool; this module owns what a read of
the daemon's service means, how an acquisition settles against it, and what a
later consumer's probe reports from it.

The resource generation is the instant, in seconds since the Unix epoch, at
which the running daemon's service last became active. A restart is therefore a
strictly newer generation of the same resource, and a consumer holding the
handle of the earlier start refuses it through
'HostBootstrap.Readiness.awaitManagedPlanReady'. Two starts within one second
share a generation.

The daemon's settlement is carried under 'dockerDaemonResourceAdapter'. A
repeated @project up@ against the same start renders the same record, and a
restarted daemon's strictly newer start replaces its own owned record.

The prepared acquisition is 'HostBootstrap.Reconcile.withPreparedDockerDaemon'.
-}
module HostBootstrap.DockerDaemon (
    DockerDaemonObservation (..),
    dockerDaemonResourceAdapter,
    dockerDaemonServiceArgs,
    parseDockerDaemonObservation,
    settleDockerDaemon,
    dockerDaemonReport,
)
where

import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)
import HostBootstrap.Lifecycle.ResourceRecord (dockerDaemonResourceAdapter)
import HostBootstrap.Readiness (
    BackendReady (..),
    ProbeResult (..),
 )
import HostBootstrap.Reconcile (
    BackendReconcileObservation (..),
    DockerResource,
    FailureDetail (..),
    Managed,
    Observed,
    PreparedOperation,
    PreparedPreconditions,
    Provisioned,
    ReconcileError (..),
    ReconcileResult,
    RecoveryDisposition (..),
    ResourceHandle,
    Unclassified,
    completeReconcile,
    resourceHandleObservationVersion,
 )
import Text.Read (readMaybe)

{- | What a read of the daemon's service reported. It is plan-independent backend
data: holding one authorizes nothing.
-}
data DockerDaemonObservation
    = -- | The service is not active, so no running daemon has a start.
      DockerDaemonInactive
    | -- | The service is active, with the start instant of the running daemon.
      DockerDaemonActive Word64
    deriving (Eq, Show)

-- | The @systemctl@ arguments whose output 'parseDockerDaemonObservation' reads.
dockerDaemonServiceArgs :: [String]
dockerDaemonServiceArgs =
    [ "show"
    , "docker.service"
    , "--timestamp=unix"
    , "--property=ActiveState"
    , "--property=ActiveEnterTimestamp"
    ]

-- | Read the output of @systemctl@ under 'dockerDaemonServiceArgs'.
parseDockerDaemonObservation :: String -> Either Text DockerDaemonObservation
parseDockerDaemonObservation raw = do
    state <- property "ActiveState"
    -- A unit that was never active reports an empty start, so the start is read
    -- only for an active one.
    if state /= "active"
        then Right DockerDaemonInactive
        else do
            entered <- property "ActiveEnterTimestamp"
            case Text.stripPrefix "@" entered >>= readMaybe . Text.unpack of
                Just started | started > (0 :: Integer), started <= fromIntegral (maxBound :: Word64) -> Right (DockerDaemonActive (fromInteger started))
                _ -> Left ("the Docker daemon start instant is unreadable: " <> entered)
  where
    fields = map (Text.breakOn "=" . Text.strip) (Text.lines (Text.pack raw))
    property name = case [Text.drop 1 value | (key, value) <- fields, key == name, not (Text.null value)] of
        [value] -> Right value
        _ -> Left ("the Docker daemon status does not name " <> name <> " once")

{- | Settle a prepared daemon acquisition against the service read after the
project installed or started it. An inactive daemon is a retryable 'Failure',
never a managed handle. A daemon still on the start observed before the install
is a repaired resource; any other start is created at that generation.
-}
settleDockerDaemon ::
    ResourceHandle scope planId id DockerResource Unclassified Observed ->
    PreparedOperation scope planId id DockerResource operationKey callDigest attempt journalVersion ->
    PreparedPreconditions scope planId id DockerResource operationKey callDigest attempt journalVersion ->
    Maybe Word64 ->
    DockerDaemonObservation ->
    Either ReconcileError (ReconcileResult scope planId id DockerResource Provisioned)
settleDockerDaemon observed prepared preconditions prior after = case after of
    DockerDaemonInactive ->
        Left (Failure (FailureDetail "settle docker daemon" "the Docker daemon is not active" ReprobeBeforeRetry))
    DockerDaemonActive started
        | prior == Just started -> completeReconcile observed prepared preconditions (BackendRepaired started)
        | otherwise -> completeReconcile observed prepared preconditions (BackendCreated started)

{- | A daemon probe's report from one read of the service, held against the
managed handle the consumer carries. A restarted daemon reports a start the
handle does not hold, and the freshness check refuses it.
-}
dockerDaemonReport ::
    ResourceHandle scope planId id DockerResource Managed phase ->
    DockerDaemonObservation ->
    ProbeResult (BackendReady ())
dockerDaemonReport handle observation = case observation of
    DockerDaemonInactive -> NotReady "the Docker daemon is not active"
    DockerDaemonActive started ->
        ProbeReady (BackendReady started 1 (resourceHandleObservationVersion handle) ())
