{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | Who owns a child process for exactly as long as its edge lasts.

Spawning is the easy half. The hard half is that a child is a resource with
three ways of outliving the thing that wanted it: it can keep running after the
exchange fails, it can leave descendants behind after it exits, and it can hold
descriptors open after nobody is reading them. A lifecycle that treats
@createProcess@ as the end of its responsibility acquires all three.

So the child lives inside one bracket and nothing else may hold it. The bracket
spawns exactly one sanitized 'LifecycleProcessRoute' — never an argv, image, or
executable a caller chose — into a new process group with its standard input
and output on private pipes and its standard error inherited, so diagnostics
reach the operator while the protocol keeps the pipes to itself. It hands those
pipes to the relay for the exchange's lifetime, runs one fixed completion
operation, waits for the child, and closes every descriptor it opened. On the
way out — normal return, refusal, protocol failure, exception, or asynchronous
cancellation alike — it signals the whole group, waits a fixed grace, escalates
to an unignorable kill if the group is still there, and reaps unconditionally.
Signalling the group rather than the process is what makes a shell or provider
the child launched go away with it.

What the bracket deliberately does not own is a deadline over the work itself.
Its constant bounds the termination grace; the relay bounds the
frames a peer owes immediately. Between admission and the completed report sits
whatever the admitted backend effect takes, and that effect has its own closed
policy — one wall-clock deadline across it would turn every slow provisioning
step into a protocol failure. A child that is working is not a child that has
stopped talking, and this module does not confuse the two.

Nor does exiting mean succeeding. EOF on the pipe, a zero exit status,
reassuring text on standard error, and a closed channel are all things a child
that never completed its edge can produce. The only evidence that an edge
finished is the rooted completion the relay obtained and the root recorded, so
that is the only thing this bracket reports as success.

The shared child-group owner supplies both host rows. On Windows the acquired
kill-on-close job survives leader polling and is terminated and closed on every
exit of its bracket. The POSIX row retains the group identity captured at
launch, so its stop, grace and kill still reach descendants after the leader
has been reaped. Its outer cleanup keeps a kill fallback when inner teardown
fails. Both rows keep the same protocol, relay, and rooted completion obligations.
-}
module HostBootstrap.Handoff.Process (
    withForwardLifecycleChildProcess,
    withProviderDependencyForwardLifecycleChildProcess,
    withCarriedProviderDependencyForwardLifecycleChildProcess,
    seedProviderDependencyCarrierKernel,
    withCarriedProviderDependencyFromCarrierKernel,
    withPreparedReverseLifecycleChildProcess,
    withReverseLifecycleChildProcess,
    withRecoveredFrameBatchChildProcessKernel,
)
where

import qualified Control.Exception as Exception
import Data.ByteString (ByteString)
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)
import HostBootstrap.Effect.ChildGroup (
    ChildGroup,
    askChildGroupToStop,
    awaitChildGroupExit,
    closeQuietly,
    killChildGroup,
    terminationGraceMicros,
    withChildGroupProcess,
 )
import HostBootstrap.Handoff (
    HandoffBindingInput,
    RecoveryChildPackage,
    handoffErrorMessage,
    providerDependencyPackagesFields,
    providerDependencyProbeRequestFromFields,
    renderLifecycleAcknowledgement,
    withProviderDependencyReprobeKernel,
 )
import HostBootstrap.Handoff.Completion (
    withAcknowledgedBoundReverseLifecycleCompletionKernel,
    withAcknowledgedForwardLifecycleCompletionKernel,
 )
import HostBootstrap.Handoff.Process.Route (
    LifecycleProcessRoute,
    RegistryProcessDelivery (..),
    withLifecycleProcessRouteLaunchKernel,
    withRecoveryLifecycleProcessRouteForKernel,
 )
import HostBootstrap.Handoff.Protocol (HandoffChannel, handoffChannel)
import HostBootstrap.Handoff.Relay (
    BrokerLink,
    RelayError,
    offerHandoffEdge,
    offerRecoveredFrameBatchKernel,
    offerReverseDescentKernel,
    relayErrorMessage,
    withProviderDependencyReprobeEndpointKernel,
 )
import HostBootstrap.HostConfig (HostConfig, resolveInstalled)
import HostBootstrap.HostTool (absExePath, hostToolProcessArguments)
import qualified HostBootstrap.Lifecycle.Dependency.Internal as Dependency
import HostBootstrap.Lifecycle.Execution.Internal (
    ResourceCarrier,
    invokeStepRuntimeDependencyService,
    mintTransferredCarriedResource,
    newStepRuntime,
    pushCarriedResource,
    registerStepRuntimeDependencyPackage,
    replaceStepRuntimeDependencyService,
    stepRuntimeDependencyPackages,
 )
import HostBootstrap.Registry (registryDockerForwardEnvironment, writeRegistryHandoffAuth)
import HostBootstrap.Teardown.Internal (ReverseDescent)
import System.Exit (ExitCode)
import System.IO (Handle)
import System.Process (
    CreateProcess (close_fds, create_group, env, std_err, std_in, std_out),
    ProcessHandle,
    StdStream (CreatePipe, Inherit),
    proc,
    waitForProcess,
 )
import System.Timeout (timeout)

{- | Launch one forward child and complete its edge, or leave nothing running.

The offered payload and binding input are the catalog's own, and the completion
operation is fixed rather than supplied: a forward edge is acknowledged through
the forward completion kernel and no other. The continuation a caller might
otherwise have passed does not exist, so there is no way to run arbitrary work
inside a live child's exchange.
-}
withForwardLifecycleChildProcess ::
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    Word64 ->
    HandoffBindingInput ->
    ByteString ->
    IO (Either Text ())
withForwardLifecycleChildProcess config link route request input payload =
    withLifecycleChild config route $ \channel ->
        offerHandoffEdge link channel request input payload $ \offer report persist ->
            withAcknowledgedForwardLifecycleCompletionKernel offer report persist $
                \_ -> pure (Right ())

{- | Install one lexical provider reprobe service inside the same Process
exchange that owns the child. Closing the exchange closes both endpoint and
kernel; the child receives no probe, handle, or reusable authority.
-}
withProviderDependencyForwardLifecycleChildProcess ::
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    Word64 ->
    HandoffBindingInput ->
    ByteString ->
    ByteString ->
    Text ->
    Text ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    IO (Either Text Word64) ->
    IO (Either Text ())
withProviderDependencyForwardLifecycleChildProcess config link route request input payload packageWire plan scope resource frame origin generation journal receipt providerRoute now probe =
    withProviderDependencyReprobeKernel
        packageWire
        plan
        scope
        resource
        frame
        origin
        generation
        journal
        receipt
        providerRoute
        now
        probe
        $ \endpoint ->
            case Dependency.runtimeDependencyPackageFromWire packageWire >>= Dependency.runtimeDependencyPackageBundleWire . pure of
                Left failure -> pure (Left failure)
                Right bundleWire ->
                    withProviderDependencyReprobeEndpointKernel link bundleWire endpoint $ \installed ->
                        withForwardLifecycleChildProcess config installed route request input payload

{- | Carry an already registered invocation-local provider package and its
fixed live service into one authenticated child exchange. The endpoint checks
the canonical package/request join before invoking the retained service.
-}
withCarriedProviderDependencyForwardLifecycleChildProcess ::
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    Word64 ->
    HandoffBindingInput ->
    ByteString ->
    [(ByteString, ByteString -> IO (Either Text ByteString))] ->
    IO (Either Text ())
withCarriedProviderDependencyForwardLifecycleChildProcess config link route request input payload dependencies =
    case traverse (Dependency.runtimeDependencyPackageFromWire . fst) dependencies >>= Dependency.runtimeDependencyPackageBundleWire of
        Left failure -> pure (Left failure)
        Right bundleWire -> case providerDependencyPackagesFields bundleWire of
            Left failure -> pure (Left failure)
            Right _ ->
                withProviderDependencyReprobeEndpointKernel link bundleWire endpoint $ \installed ->
                    withForwardLifecycleChildProcess config installed route request input payload
  where
    endpoint fields = case candidates of
        [] -> pure (Left "provider dependency request names no admitted package")
        [(_, service)] -> case fields of
            [requestWire] -> fmap (fmap pure) (service requestWire)
            _ -> pure (Left "provider dependency request fields changed after validation")
        _ -> pure (Left "provider dependency request ambiguously names multiple packages")
      where
        candidates =
            [ dependency
            | dependency@(packageWire, _) <- dependencies
            , Right _ <- [providerDependencyProbeRequestFromFields packageWire fields]
            ]

seedProviderDependencyCarrierKernel ::
    ResourceCarrier scope planId ->
    ByteString ->
    (Text -> IO (Either Text (Either Text Word64))) ->
    IO (Either Text ())
seedProviderDependencyCarrierKernel carrier packageWire client =
    case Dependency.runtimeDependencyPackageFromWire packageWire of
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
                        (Dependency.runtimeDependencyPackageGeneration package)
                        1
                        (Dependency.runtimeDependencyPackageResource package)
                    )
                runtime <- newStepRuntime carrier
                registered <- registerStepRuntimeDependencyPackage runtime package
                case registered of
                    Left failure -> pure (Left failure)
                    Right () -> replaceStepRuntimeDependencyService runtime package $ \requestWire ->
                        case Dependency.withRuntimeDependencyProbeRequest package requestWire id of
                            Left failure -> pure (Left failure)
                            Right nonce -> fmap (encodeOutcome package nonce) (client nonce)
  where
    encodeOutcome package nonce outcome = case outcome of
        Left failure -> Left failure
        Right (Left reason) -> Dependency.renderRuntimeDependencyProbeRefusal package nonce reason
        Right (Right observed) -> Right (Dependency.renderRuntimeDependencyProbeResponse package nonce observed)

withCarriedProviderDependencyFromCarrierKernel ::
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    Word64 ->
    HandoffBindingInput ->
    ByteString ->
    ResourceCarrier scope planId ->
    IO (Either Text ())
withCarriedProviderDependencyFromCarrierKernel config link route request input payload carrier = do
    runtime <- newStepRuntime carrier
    packages <- stepRuntimeDependencyPackages runtime
    case filter ((`elem` ["provider", "provider-share"]) . Dependency.runtimeDependencyPackageDomain) packages of
        [] -> withForwardLifecycleChildProcess config link route request input payload
        dependencies ->
            withCarriedProviderDependencyForwardLifecycleChildProcess
                config
                link
                route
                request
                input
                payload
                [ (Dependency.runtimeDependencyPackageWire package, invokeStepRuntimeDependencyService runtime package)
                | package <- dependencies
                ]

{- | Launch one reverse child and complete its edge on the same terms.

The prepared descent carries its own catalog-admitted package, so this entry
takes no payload at all, and the reverse completion kernel is the fixed one
here for the same reason the forward kernel is fixed there.
-}
withReverseLifecycleChildProcess ::
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    Word64 ->
    ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId ->
    IO (Either Text ())

{- | Derive and own one reverse child directly from its prepared descent.

The target binary is the only platform-dependent description supplied by the
root coordinator. Package, lift route, binding input, and verb all come from
the opaque prepared value and remain lexical to route construction.
-}
withPreparedReverseLifecycleChildProcess ::
    forall scope brokerGeneration planId parentFrame childFrame verb descentId.
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    Word64 ->
    Text ->
    ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId ->
    IO (Either Text ())

withReverseLifecycleChildProcess config link route request descent =
    withLifecycleChild config route $ \channel ->
        offerReverseDescentKernel link channel request descent $ \bound report persist ->
            withAcknowledgedBoundReverseLifecycleCompletionKernel bound report persist $
                \_ -> pure (Right ())

withPreparedReverseLifecycleChildProcess config link request targetBinary descent =
    withRecoveryLifecycleProcessRouteForKernel descent targetBinary $ \processRoute ->
        withReverseLifecycleChildProcess config link processRoute request descent

-- | Complete only the report already published by the recovered frame service.
withRecoveredFrameBatchChildProcessKernel ::
    HostConfig ->
    BrokerLink scope brokerGeneration ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    Word64 ->
    HandoffBindingInput ->
    RecoveryChildPackage ->
    IO (Maybe ByteString) ->
    IO (Either Text ())
withRecoveredFrameBatchChildProcessKernel config link route request input package readConfirmedReport =
    withLifecycleChild config route $ \channel ->
        offerRecoveredFrameBatchKernel link channel request input package $ \_offer report acknowledge -> do
            confirmed <- readConfirmedReport
            case confirmed of
                Just expected | report == expected -> case renderLifecycleAcknowledgement report of
                    Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                    Right receipt -> acknowledge report receipt
                _ -> pure (Left "the recovered child reported outside its confirmed journal completion")

{- | Hold one child, its pipes, and its group for exactly one exchange.

The route decides what runs: its host tool is resolved to an absolute path
through the installed configuration, so a bare command name cannot be executed
even if one reached the argument vector. Standard error is inherited deliberately — it is where
the isolated child sends everything that is not a protocol frame.

Resolution goes through 'resolveInstalled' rather than the pure lookup, because
on a pristine host the provider this route crosses is installed by the chain's
own @ensure@ step, after the configuration threaded in here was measured.
-}
withLifecycleChild ::
    HostConfig ->
    LifecycleProcessRoute scope rootPlanId brokerGeneration catalogId parent child verb ->
    (HandoffChannel -> IO (Either RelayError ())) ->
    IO (Either Text ())
withLifecycleChild config route serve =
    withLifecycleProcessRouteLaunchKernel route $ \tool argv registry -> do
        resolved <- resolveInstalled config tool
        case resolved of
            Nothing ->
                pure (Left (processFailure "the route's host tool resolves to no absolute path"))
            Just exe ->
                spawned
                    (absExePath exe)
                    (hostToolProcessArguments tool exe (map Text.unpack argv))
                    registry
  where
    spawned executable arguments registry = do
        attempted <-
            Exception.try
                ( do
                    environment <- case registry of
                        ContainerRegistryEnvironment credential -> Just <$> registryDockerForwardEnvironment credential
                        _ -> pure Nothing
                    withChildGroupProcess (childProcess executable arguments environment) $
                        \inbound outbound _ child group ->
                            case (inbound, outbound) of
                                (Just childStdin, Just childStdout) ->
                                    Exception.bracket_
                                        (pure ())
                                        (terminateChildGroup group child childStdin childStdout)
                                        ( do
                                            case registry of
                                                ProviderRegistryInput credential -> writeRegistryHandoffAuth childStdin credential
                                                _ -> pure ()
                                            result <- exchange childStdin childStdout serve
                                            case result of
                                                Right () -> do
                                                    _ <- timeout terminationGraceMicros (waitForProcess child)
                                                    pure result
                                                Left _ -> pure result
                                        )
                                _ ->
                                    pure (Left (processFailure "the child was launched without its own pipes"))
                ) ::
                IO (Either Exception.SomeException (Either Text ()))
        case attempted of
            Left failure -> case Exception.fromException failure :: Maybe Exception.SomeAsyncException of
                Just _ -> Exception.throwIO failure
                Nothing -> pure (Left (processFailure (Text.pack (Exception.displayException failure))))
            Right result -> pure result

-- | The only process shape this owner ever launches.
childProcess :: FilePath -> [String] -> Maybe [(String, String)] -> CreateProcess
childProcess executable arguments environment =
    (proc executable arguments)
        { env = environment
        , std_in = CreatePipe
        , std_out = CreatePipe
        , std_err = Inherit
        , create_group = True
        , close_fds = True
        }

{- | Run the exchange on the child's own pipes and report only rooted completion.

The relay bounds the frames the child owes immediately and leaves admitted work
to its own policy.
-}
exchange ::
    Handle ->
    Handle ->
    (HandoffChannel -> IO (Either RelayError ())) ->
    IO (Either Text ())
exchange childStdin childStdout serve = do
    channel <- handoffChannel childStdout childStdin
    attempted <- Exception.try (serve channel)
    case attempted of
        Left (failure :: Exception.SomeException) ->
            case Exception.fromException failure :: Maybe Exception.SomeAsyncException of
                Just _ -> Exception.throwIO failure
                Nothing -> pure (Left (processFailure ("the rooted relay service raised an exception: " <> Text.pack (Exception.displayException failure))))
        Right served -> pure (either (Left . processFailure . Text.pack . relayErrorMessage) Right served)

{- | End the child's whole group, then reap it, whatever happened above.

The group is signalled rather than the process, so a shell, provider, or nested
tool the child launched goes away with it. An already absent group needs no
signal; a remaining group gets TERM and then KILL if it survives the grace.
The wait is unconditional — a reaped child is the only kind
that is not a zombie — and the pipes are closed last, quietly, because a
descriptor left open outlives the process that justified it.
-}
terminateChildGroup :: ChildGroup -> ProcessHandle -> Handle -> Handle -> IO ()
terminateChildGroup group child childStdin childStdout = do
    alreadyEnded <- awaitChildGroupExit 0 group
    if alreadyEnded
        then pure ()
        else do
            askChildGroupToStop group
            ended <- awaitChildGroupExit terminationGraceMicros group
            if ended then pure () else killChildGroup group
    _ <- Exception.try (waitForProcess child) :: IO (Either Exception.IOException ExitCode)
    closeQuietly childStdin
    closeQuietly childStdout

processFailure :: Text -> Text
processFailure detail = "lifecycle child process: " <> detail
