{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | Exclusive ownership of one harness run.

This is the production implementation of the engine's
'HostBootstrap.Harness.HarnessRunOwnership' seam, and the replacement for the
bare @createDirectory@ lock whose crash left both @.test_data@ and a
@.test_data.hostbootstrap-run-owner@ directory behind with nothing to
distinguish a dead predecessor from a live one — an operator had to remove both
by hand.

In order, a run now:

0. takes the project-wide **run-liveness lock** and holds it for the whole run.
   This is the § EE clause-1 primitive applied to the run itself, and it is what
   makes the sweep in step 1 sound: without it, a *live* run's lease is
   indistinguishable from an abandoned one, so a concurrent starter would sweep
   the live owner's lease, release its mode, and take ownership — two runs then
   both believe they own the project. The kernel releases this lock when the
   process dies, so a genuinely dead predecessor never blocks the next run;
1. sweeps every abandoned run recorded in the protected store. A lease that
   never bound a plan is closed after the protected proof that it recorded no
   effect; a lease that *did* bind one is reopened through
   'HostBootstrap.Lifecycle.Mode.withAbandonedHarnessRun', which yields the old
   snapshot, the retained lease and mode, a @destroy@-only root, and a recovered
   close authority on a fresh broker generation. The reopened run is resolved
   by whichever branch its records prove: a pre-effect close, finalization of a
   persisted @Closing@ epoch, or teardown of its recovered forest through the
   'RecoveredResourceExecutor'. A run whose records name a migration is refused
   by recovery scope, because migration belongs to Production, and its lease, mode,
   and snapshot are left as found. Only the executor's refusal, an unresolved
   ownership error, or that scope refusal names the exact run that needs operator
   recovery and stops a new run from starting;
2. takes the project-wide Harness mode and this run's lease in one protected
   compare-and-swap, so a Production opener cannot interleave between the
   safety recheck and ownership;
3. takes ownership of its own generation @.test_data\/\<runId\>@ through
   "HostBootstrap.Harness.DataRoot", which holds all four § EE clauses for that
   directory inside one protected entry: the durable origin record naming the
   exact prior identity-or-absence is published /before/ the directory is
   created, and the created directory's own kernel identity is then bound to
   the receipt. The shared @.test_data@ parent is scaffolding — created if
   missing, never owned and never removed — so a run releases exactly the
   generation its generative @runId@ names and can never remove another run's
   (§ Z);
4. takes ownership of its generated sibling @\<project\>.dhall@ through
   "HostBootstrap.Harness.GeneratedConfig" — the same four clauses over a file,
   through the same seam and against the same row, so the durable record one
   owner writes is the record the other reads;
5. on exit settles both owned objects and only then closes the lease and
   releases the mode. The directory and the config are removed only after
   re-observing their exact kernel identities; a @.test_data@ (or @.data@) the
   run merely found is preserved, and an object that was /replaced/ under the
   run is reported as a conflict and left intact (§ Z). Settling the config
   record here is what keeps it from outliving the lease that indexes it: the
   sweep enumerates incomplete __leases__, so a record still standing when this
   run's lease closes is unreachable forever after.

Both owned objects are also what the __sweep__ resolves. An abandoned unbound
run's data root and generated config are reclaimed from their durable origin
records before its lease closes; an abandoned __bound__ run is reopened,
classified, and resolved through the branch its records prove under the
reopening's own close authority, where it previously could only be named in a
refusal an operator had to resolve by deleting protected records by hand.
-}
module HostBootstrap.Harness.Ownership (
    OwnedHarnessRoot,
    OwnedHarnessCloseControl,
    withOwnedHarnessRoot,
    ownedHarnessConfigPath,
    acquireOwnedRunConfig,
    releaseOwnedRunConfig,
    SiblingDirectory (..),
    DataParent (..),
    testDataGeneration,
    protectedProjectRunOwnership,
    protectedProjectRunOwnershipWithRecovery,
    RecoveredResourceExecutor,
    protectedRunOwnership,
    harnessAuthorityStoreDirectory,
) where

import Control.Exception.Safe (catch, fromException, generalBracket, onException, throwIO)
import Control.Monad (void)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (..), runExceptT, throwE)
import Data.ByteString (ByteString)
import qualified Data.ByteString as BS
import Data.Either (isLeft)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    ProjectVerb (ProjectUp),
    VerbUp,
    installedProjectName,
 )
import HostBootstrap.Cluster.Backend (runRecoveredKindDelete)
import HostBootstrap.Command.LifecycleEntry (runRecoveredChildBatchLifecycleKernel)
import HostBootstrap.Handoff (handoffErrorMessage, installedProjectSigningKey)
import HostBootstrap.Harness (
    HarnessRunAborted (..),
    HarnessRunCleanupFailure (..),
    HarnessRunOwnership (..),
    SafetyRefusal (SafetyRefusal),
 )
import HostBootstrap.Harness.DataRoot (
    DataRootError (DataRootStoreFailure),
    DataRootOwnership,
    acquireDataRoot,
    dataRootErrorMessage,
    recoverDataRoot,
    releaseDataRoot,
 )
import HostBootstrap.Harness.GeneratedConfig (
    GeneratedConfigError (GeneratedConfigFailure, GeneratedConfigStoreFailure),
    GeneratedConfigOwnership,
    acquireGeneratedConfig,
    generatedConfigErrorMessage,
    recoverGeneratedConfig,
    releaseGeneratedConfig,
 )
import HostBootstrap.Harness.Ownership.Internal (
    OwnedHarnessCloseControl,
    consumeOwnedHarnessClose,
    newOwnedHarnessCloseControl,
 )
import HostBootstrap.HostConfig (buildHostConfig)
import HostBootstrap.Lifecycle.Mode (
    AbandonedHarnessRun,
    BoundRunLease,
    HarnessBoundRecovery (HarnessOpenRevisionRecovery, HarnessPersistedClosing),
    HarnessCloseRoot,
    HarnessMode,
    HarnessRoot,
    IncompleteLeaseKind (IncompleteBound, IncompleteUnbound),
    ModeError (ModeOwnershipUnresolved, ModeStoreFailure, ModeWrongRecoveryScope),
    OpenRevisionKind (CompletedMigration, IncompleteMigration, NormalRevision),
    ProjectClosureEvidence,
    ProjectModeLease,
    RecoveredForestSettled,
    RunId,
    VerifiedIncompleteRunLease,
    abandonedHarnessBoundLease,
    abandonedHarnessCloseRoot,
    abandonedHarnessModeLease,
    abandonedHarnessRecovery,
    authorizeHarnessClose,
    closeHarnessRun,
    currentHarnessCloseRoot,
    finalizeHarnessClose,
    harnessPreconditions,
    harnessRootModeLease,
    harnessRootRunId,
    harnessRootUnboundLease,
    incompleteRunLeaseKind,
    incompleteRunLeaseRunText,
    modeErrorMessage,
    openRevisionKind,
    recoverAbandonedHarnessRuns,
    recoveredDestroySettledClosure,
    recoveredRequestOperation,
    recoveredRequestRecordKey,
    recoveredRunId,
    recoveredRunSnapshot,
    resumeHarnessClose,
    runIdText,
    runLocalRecoveredRootReleaseKernel,
    settleAbandonedHarnessResources,
    verifyAbandonedHarnessRunHasNoResourcesAcquired,
    verifyAbandonedHarnessSessionsClosed,
    verifyBoundRunHasNoProjectResourcesAcquired,
    verifyNoProjectResourcesAcquired,
    withAbandonedHarnessRun,
    withHarnessRoot,
    withRecoveredFrameTarget,
    withRehydratedAbandonedHarnessResourceSet,
 )
import HostBootstrap.Lifecycle.Rooted (
    RecoveredResourceExecutor (RecoveredResourceExecutor),
    recoveredRequestAdapter,
    recoveredRequestRevision,
 )
import HostBootstrap.Ownership.Primitive (OwnershipRow)
import HostBootstrap.Ownership.Row (ownershipRowForHost)
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
 )
import HostBootstrap.ProjectScope (Harness)
import HostBootstrap.Protected (
    ProtectedError,
    ProtectedRecord (..),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    mkRecordKey,
    mkRecordName,
    openProtectedStore,
    protectedErrorMessage,
    readProtectedRecord,
    recordTupleSeparator,
    withProtectedEntry,
    withRunLiveness,
 )
import HostBootstrap.Recovery.Provider (runRecoveredProviderDelete)
import HostBootstrap.Substrate (detect)
import System.Environment (getExecutablePath)
import System.FilePath ((<.>), (</>))

-- | Where the protected authority store lives, relative to the state root.
harnessAuthorityStoreDirectory :: FilePath
harnessAuthorityStoreDirectory = ".hostbootstrap" </> "authority"

{- | Build the run-ownership bracket for one project.

The typed constructor is the production boundary: its project identity is the
one installed by the project config family, and the value supplied to the body
contains the exact generative root acquired by 'withHarnessRoot'.
-}
data OwnedHarnessRoot projectId where
    OwnedHarnessRoot ::
        ProtectedStore ->
        InstalledProjectIdentity projectId ->
        -- | the sibling config path, derived from installed project identity
        FilePath ->
        HarnessRoot projectId runId brokerGeneration VerbUp ->
        OwnedHarnessCloseControl projectId runId brokerGeneration ->
        OwnedHarnessRoot projectId

withOwnedHarnessRoot ::
    OwnedHarnessRoot projectId ->
    ( forall runId brokerGeneration.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      HarnessRoot projectId runId brokerGeneration VerbUp ->
      OwnedHarnessCloseControl projectId runId brokerGeneration ->
      result
    ) ->
    result
withOwnedHarnessRoot (OwnedHarnessRoot store project _ root closeControl) use =
    use store project root closeControl

{- | The sibling @\<project\>.dhall@ this run generates. It is derived from the
installed project identity and the directory the binary sits in — the same
derivation the harness precondition uses — so a caller cannot name a different
file as "the generated config".
-}
ownedHarnessConfigPath :: OwnedHarnessRoot projectId -> FilePath
ownedHarnessConfigPath (OwnedHarnessRoot _ _ path _ _) = path

{- | Install this run's generated config under all four § EE clauses. An object
already at the path is refused before any mutation. That refusal is the
acquisition-time one: 'HostBootstrap.Lifecycle.Mode.harnessPreconditions' is the
authoritative recheck inside the mode compare-and-swap, and this refusal closes
the window after it, inside the ownership bracket and therefore /after/ the
abandoned-run sweep.
-}
acquireOwnedRunConfig ::
    OwnedHarnessRoot projectId ->
    -- | the exact bytes to install
    ByteString ->
    IO (Either String GeneratedConfigOwnership)
acquireOwnedRunConfig (OwnedHarnessRoot store project path root _) payload = do
    let run = runIdText (harnessRootRunId root)
    outcome <-
        inConfigEntry store $ \session ->
            case ( generatedConfigKey project run
                 , harnessOriginKey "lease." project run
                 , mkRecordName (installedProjectName project) >>= \name -> mkRecordKey ("mode." <> name)
                 ) of
                (Right key, Right leaseKey, Right modeKey) -> do
                    -- The root can outlive its bracket (a body may return it), and a
                    -- record installed for a closed run is one no release or sweep
                    -- reaches again. Admit only while this run's lease is open and the
                    -- project's mode record still names this run.
                    lease <- readProtectedRecord session leaseKey
                    mode <- readProtectedRecord session modeKey
                    case (lease, mode) of
                        (Right (Just leaseRecord), Right (Just modeRecord))
                            | not ("closed\t" `BS.isPrefixOf` protectedRecordBytes leaseRecord)
                            , TextEncoding.encodeUtf8 run `BS.isInfixOf` protectedRecordBytes modeRecord ->
                                acquireGeneratedConfig ownershipRow session key path payload
                        _ ->
                            pure
                                ( Left
                                    ( GeneratedConfigFailure
                                        "acquire the generated config"
                                        ("run " <> run <> " is no longer the open Harness run")
                                    )
                                )
                (Left failure, _, _) -> pure (Left failure)
                (_, Left failure, _) -> pure (Left (GeneratedConfigStoreFailure failure))
                (_, _, Left failure) -> pure (Left (GeneratedConfigStoreFailure failure))
    pure (either (Left . Text.unpack . generatedConfigErrorMessage) Right outcome)

{- | Give the generated config back. It is unlinked only after its exact kernel
identity and payload are re-observed; an edited or replaced file is a reported
conflict and is left intact.
-}
releaseOwnedRunConfig ::
    OwnedHarnessRoot projectId ->
    GeneratedConfigOwnership ->
    IO (Either String ())
releaseOwnedRunConfig (OwnedHarnessRoot store project _ root _) owned = do
    outcome <-
        inConfigEntry store $ \session ->
            case generatedConfigKey project (runIdText (harnessRootRunId root)) of
                Left failure -> pure (Left failure)
                Right key ->
                    fmap
                        (fmap (const ()))
                        (releaseGeneratedConfig ownershipRow session key owned)
    pure (either (Left . Text.unpack . generatedConfigErrorMessage) Right outcome)

-- | Supply the native recovery adapters only after the sweep proves ownership.
projectRecoveredResourceExecutor :: InstalledProjectIdentity projectId -> ProtectedStore -> RecoveredResourceExecutor
projectRecoveredResourceExecutor project store =
    RecoveredResourceExecutor $ \context target requests acknowledge -> runExceptT $ do
        substrate <- ExceptT (fmap (either (Left . Text.pack) Right) detect)
        host <- lift (buildHostConfig substrate)
        let snapshot = recoveredRunSnapshot context
            installed = installedProjectName project
            profile = "harness:" <> recoveredRunId context
            runLocal request = do
                dispatch <- case (recoveredRequestAdapter request, recoveredRequestRevision request, recoveredRequestOperation request) of
                    ("core-managed", 1, "core:deploy-kind") -> pure $ \gate frame previous ->
                        runRecoveredKindDelete host installed profile snapshot frame gate previous
                    (adapter, 1, "core:deploy-vm")
                        | adapter `elem` ["project-managed", "step-declared"] -> pure $ \gate frame previous ->
                            fmap (either (Left . Text.pack . show) Right) (runRecoveredProviderDelete host snapshot frame gate previous)
                    _ -> throwE ("the installed root release adapter is unavailable for " <> recoveredRequestOperation request)
                observed <- ExceptT (runLocalRecoveredRootReleaseKernel store context request dispatch)
                ExceptT (acknowledge (recoveredRequestRecordKey request) observed)
            runChild = do
                executable <- lift getExecutablePath
                signing <- ExceptT (fmap (either (Left . Text.pack . handoffErrorMessage) Right) (installedProjectSigningKey (executable <> ".handoff.key")))
                ExceptT (runRecoveredChildBatchLifecycleKernel host store signing ("/usr/local/bin/" <> installed) context target requests acknowledge)
        withRecoveredFrameTarget target (const (mapM_ runLocal requests)) (\_ _ -> runChild)

{- | The durable generation one harness run owns: @.test_data\/\<runId\>@
(development_plan_standards § Z). The run identity is generative, so no two runs
— concurrent or sequential — can name the same generation, and the terminal
close projection releases exactly the generation its own @runId@ names.
-}
testDataGeneration :: FilePath -> RunId runId -> FilePath
testDataGeneration parent run = parent </> Text.unpack (runIdText run)

-- | The directory a sibling production config would occupy.
newtype SiblingDirectory = SiblingDirectory FilePath

-- | The shared @.test_data@ parent a run's generation sits under.
newtype DataParent = DataParent FilePath

protectedProjectRunOwnership ::
    InstalledProjectIdentity projectId ->
    CanonicalProjectRoot rootScope rootId ->
    SiblingDirectory ->
    DataParent ->
    HarnessRunOwnership (OwnedHarnessRoot projectId)
protectedProjectRunOwnership project =
    protectedProjectRunOwnershipFor (projectRecoveredResourceExecutor project) project

protectedProjectRunOwnershipWithRecovery ::
    RecoveredResourceExecutor ->
    InstalledProjectIdentity projectId ->
    CanonicalProjectRoot rootScope rootId ->
    SiblingDirectory ->
    DataParent ->
    HarnessRunOwnership (OwnedHarnessRoot projectId)
protectedProjectRunOwnershipWithRecovery executor = protectedProjectRunOwnershipFor (const executor)

protectedProjectRunOwnershipFor ::
    (ProtectedStore -> RecoveredResourceExecutor) ->
    InstalledProjectIdentity projectId ->
    CanonicalProjectRoot rootScope rootId ->
    SiblingDirectory ->
    DataParent ->
    HarnessRunOwnership (OwnedHarnessRoot projectId)
protectedProjectRunOwnershipFor executor project stateRoot (SiblingDirectory siblingDirectory) (DataParent dataParent) =
    HarnessRunOwnership
        ( ownProjectRun
            executor
            project
            ( canonicalProjectRootPath stateRoot
                </> harnessAuthorityStoreDirectory
                </> Text.unpack (installedProjectName project)
            )
            siblingDirectory
            dataParent
        )

{- | Text-only compatibility wrapper for low-level ownership tests. It still
acquires a real typed root and exposes only that root's descriptive run name;
it cannot mint config authority and is not used by the command path.
-}
protectedRunOwnership ::
    -- | the executable-verified installed project
    InstalledProjectIdentity projectId ->
    -- | the state root the protected store and data root sit under
    FilePath ->
    -- | the directory a sibling production config would occupy
    FilePath ->
    -- | the shared @.test_data@ parent the run's generation sits under
    FilePath ->
    HarnessRunOwnership Text
protectedRunOwnership project stateRoot siblingDirectory dataParent =
    HarnessRunOwnership (ownRun project stateRoot siblingDirectory dataParent)

ownRun ::
    forall projectId result.
    InstalledProjectIdentity projectId ->
    FilePath ->
    FilePath ->
    FilePath ->
    IO (Either String ()) ->
    (Text -> IO result) ->
    IO (Either String (result, Maybe HarnessRunCleanupFailure))
ownRun project stateRoot siblingDirectory dataParent safety body =
    ownProjectRun
        (projectRecoveredResourceExecutor project)
        project
        (stateRoot </> harnessAuthorityStoreDirectory)
        siblingDirectory
        dataParent
        safety
        ( \owned ->
            withOwnedHarnessRoot owned $ \_store _project root _closeControl ->
                body (runIdText (harnessRootRunId root))
        )

ownProjectRun ::
    forall projectId result.
    (ProtectedStore -> RecoveredResourceExecutor) ->
    InstalledProjectIdentity projectId ->
    FilePath ->
    FilePath ->
    FilePath ->
    IO (Either String ()) ->
    (OwnedHarnessRoot projectId -> IO result) ->
    IO (Either String (result, Maybe HarnessRunCleanupFailure))
ownProjectRun recoveryExecutor project storeRoot siblingDirectory dataParent safety body =
    case mkRecordName (installedProjectName project) of
        Left failure -> pure (Left (storeRefused failure))
        Right livenessName -> do
            opened <- openProtectedStore storeRoot
            case opened of
                Left failure -> pure (Left (storeRefused failure))
                Right store -> do
                    -- Recovery and the run share the same encoded project
                    -- liveness identity as the reverse-snapshot entry.
                    held <- withRunLiveness store livenessName (owning store)
                    pure $ case held of
                        Left failure -> Left (storeRefused failure)
                        Right Nothing -> Left (refused liveRunHoldsProject)
                        Right (Just inner) -> inner
  where
    configPath :: FilePath
    configPath =
        siblingDirectory </> Text.unpack (installedProjectName project) <.> "dhall"
    owning ::
        ProtectedStore ->
        IO (Either String (result, Maybe HarnessRunCleanupFailure))
    owning store = do
        swept <-
            recoverAbandonedHarnessRuns
                store
                project
                (reclaimAbandonedRun store project dataParent configPath)
                (resolveBoundRun (recoveryExecutor store) store project dataParent configPath)
        case swept of
            Left failure -> pure (Left (modeRefused failure))
            Right proof -> do
                safe <- safety
                either (throwIO . SafetyRefusal) pure safe
                outcome <-
                    withHarnessRoot
                        store
                        project
                        ProjectUp
                        -- Both halves are re-run inside the same entry that takes the
                        -- mode: the sibling config, and the suite's own safety probe,
                        -- so a production cluster that appears after recovery refuses.
                        (harnessPreconditions project siblingDirectory (isLeft <$> safety))
                        proof
                        (runOwned store)
                pure (either (Left . modeRefused) Right outcome)
    runOwned ::
        forall runId brokerGeneration.
        ProtectedStore ->
        HarnessRoot projectId runId brokerGeneration VerbUp ->
        IO (Either ModeError (result, Maybe HarnessRunCleanupFailure))
    runOwned store root = do
        -- § Z: the run owns @.test_data/<runId>@, not the shared parent.
        let generation = testDataGeneration dataParent run
        terminalClose <- newOwnedHarnessCloseControl
        verdict <- newIORef Nothing
        let recorded settle = do
                settled <- settle
                writeIORef verdict settled
                pure settled
        (outcome, cleanupFailure) <-
            ( generalBracket
                -- A throw out of the acquisition leaves the fresh unbound lease and
                -- Harness mode open exactly as a refusal does, so it settles them
                -- too before the exception continues.
                ( takeDataRoot store project run generation
                    `onException` void (releaseRefused terminalClose generation)
                )
                ( \started _ -> case started of
                    Left _ -> recorded (releaseRefused terminalClose generation)
                    Right receipt -> recorded (releaseRun terminalClose receipt)
                )
                ( \started -> case started of
                    Left failure ->
                        pure
                            ( Left
                                ( ModeOwnershipUnresolved
                                    (runIdText run)
                                    (dataRootErrorMessage failure)
                                )
                            )
                    Right _ ->
                        Right
                            <$> body
                                ( OwnedHarnessRoot
                                    store
                                    project
                                    configPath
                                    root
                                    terminalClose
                                )
                )
            )
                `catch` \raised -> do
                    -- Only synchronous exceptions reach here ('catch' from
                    -- safe-exceptions never intercepts an asynchronous one), so
                    -- the finalizer's verdict is kept instead of discarded.
                    settled <- readIORef verdict
                    case fromException raised of
                        Just aborted -> throwIO (aborted :: HarnessRunAborted)
                        Nothing -> throwIO (HarnessRunAborted raised settled)
        pure (fmap (\result -> (result, cleanupFailure)) outcome)
      where
        -- These two close over the exact live root, so the terminal close is
        -- authorized by *this* run's own authority rather than by its run
        -- identity: 'currentHarnessCloseRoot' is one of the two producers of
        -- 'HarnessCloseRoot', and recovery's opener is the other.
        run = harnessRootRunId root
        -- A refused acquisition owns no data root, but it did record the run's
        -- origin record and opened the lease and mode: settle the record, then
        -- close, and report a failure of either instead of dropping it.
        releaseRefused terminalClose generation = do
            reclaimed <- reclaimAbandonedDataRoot store project (runIdText run) generation
            case reclaimed of
                Left failure ->
                    pure
                        ( Just
                            (HarnessDataRootCleanupFailed (Text.unpack (dataRootErrorMessage failure)))
                        )
                Right () -> cleanupResult (runTerminalClose terminalClose (pure (Right ())))

        releaseRun terminalClose receipt =
            cleanupResult (runTerminalClose terminalClose (releaseRunObjects receipt))

        cleanupResult = fmap (either Just (const Nothing))

        releaseRunObjects receipt = do
            released <- giveUpDataRoot store project run receipt
            case released of
                Left failure ->
                    pure (Left (HarnessDataRootCleanupFailed (Text.unpack (dataRootErrorMessage failure))))
                Right () -> do
                    settled <- reclaimAbandonedConfig store project (runIdText run) configPath
                    pure $ case settled of
                        Left failure -> Left (HarnessGeneratedConfigCleanupFailed (Text.unpack (generatedConfigErrorMessage failure)))
                        Right () -> Right ()

        -- Prove the selected closure branch before reclaiming either object.
        -- A bound run whose effects are unresolved retains its exact generation
        -- and generated-config origin for the next run's recovery sweep.
        runTerminalClose terminalClose releaseObjects =
            consumeOwnedHarnessClose
                terminalClose
                HarnessModeCloseFailed
                (closeUnbound releaseObjects)
                (closeBound releaseObjects)
                (finishAfterCleanup releaseObjects . finalizeSettled)

        finishAfterCleanup releaseObjects finish = do
            released <- releaseObjects
            case released of
                Left failure -> pure (Left failure)
                Right () -> fmap (either (Left . HarnessModeCloseFailed) Right) finish

        closeUnbound releaseObjects = do
            evidence <- verifyNoProjectResourcesAcquired (harnessRootUnboundLease root)
            case evidence of
                Left failure -> pure (Left (HarnessModeCloseFailed (Text.unpack (modeErrorMessage failure))))
                Right proof ->
                    finishAfterCleanup releaseObjects $
                        closeShort
                            (currentHarnessCloseRoot root)
                            (harnessRootModeLease root)
                            proof
        closeBound ::
            forall fallbackBrokerGeneration specDigest planDigest.
            IO (Either HarnessRunCleanupFailure ()) ->
            HarnessCloseRoot projectId runId fallbackBrokerGeneration ->
            ProjectModeLease projectId (HarnessMode runId) fallbackBrokerGeneration ->
            BoundRunLease
                (Harness projectId runId)
                specDigest
                planDigest
                fallbackBrokerGeneration ->
            IO (Either HarnessRunCleanupFailure ())
        closeBound releaseObjects closeRoot modeLease bound = do
            evidence <- verifyBoundRunHasNoProjectResourcesAcquired bound
            case evidence of
                Left failure -> pure (Left (HarnessModeCloseFailed (Text.unpack (modeErrorMessage failure))))
                Right proof -> finishAfterCleanup releaseObjects (closeShort closeRoot modeLease proof)
        closeShort ::
            forall fallbackBrokerGeneration.
            HarnessCloseRoot projectId runId fallbackBrokerGeneration ->
            ProjectModeLease projectId (HarnessMode runId) fallbackBrokerGeneration ->
            ProjectClosureEvidence (Harness projectId runId) ->
            IO (Either String ())
        closeShort closeRoot modeLease proof = do
            closed <-
                withProtectedEntry store $ \session -> do
                    outcome <-
                        closeHarnessRun
                            session
                            project
                            closeRoot
                            modeLease
                            proof
                    pure (Right outcome)
            pure $ case closed of
                Left failure -> Left (Text.unpack (protectedErrorMessage failure))
                Right (Left failure) -> Left (Text.unpack (modeErrorMessage failure))
                Right (Right ()) -> Right ()
        finalizeSettled authorization = do
            finalized <-
                withProtectedEntry store $ \session -> do
                    outcome <- finalizeHarnessClose session project authorization
                    pure (Right outcome)
            pure $ case finalized of
                Left failure -> Left (Text.unpack (protectedErrorMessage failure))
                Right (Left failure) -> Left (Text.unpack (modeErrorMessage failure))
                Right (Right _) -> Right ()

{- | Reclaim an abandoned run's two owned filesystem objects from their durable
origin records. For an unbound lease the sweep runs this /before/ closing the
lease, so whatever the dead run acquired outside the lease is reclaimed while it
is still identifiable.

The recorded origin is the authority in both cases: a data-root generation that
run created is removed and the recorded absence restored, while a directory it
merely found is left alone; a generated config is unlinked only when both its
bound kernel identity and its recorded payload still match. A conflict — the
path now holds a different object, or bytes the record does not name — is
reported and blocks the new run rather than deleting a stranger's file.
-}
reclaimAbandonedRun ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    -- | the shared @.test_data@ parent
    FilePath ->
    -- | the sibling config path the run would have generated
    FilePath ->
    VerifiedIncompleteRunLease projectId ->
    IO (Either ModeError ())
reclaimAbandonedRun store project dataParent configPath lease = do
    reclaimedData <-
        reclaimAbandonedDataRoot
            store
            project
            run
            (dataParent </> Text.unpack run)
    case reclaimedData of
        Left failure -> pure (Left (unresolved (dataRootErrorMessage failure)))
        Right () -> do
            reclaimedConfig <- reclaimAbandonedConfig store project run configPath
            pure $ case reclaimedConfig of
                Left failure -> Left (unresolved (generatedConfigErrorMessage failure))
                Right () -> Right ()
  where
    run = incompleteRunLeaseRunText lease
    unresolved = ModeOwnershipUnresolved run

{- | The bound-lease fold callback.

A bound lease reached a plan, so it /may/ own real lifecycle resources — and
until this landed it was simply reported: the sweep's recheck refused the new run
and named the run, with nothing able to act on that name. An operator's only
route forward was deleting the run's protected records by hand.

The whole callback now runs inside 'withAbandonedHarnessRun', so the abandoned
run is /reopened/ before any branch is taken: the lease is rechecked as still
bound to the digests the sweep observed, the old snapshot is read back, the
durable invocation record is classified, and the run's mode and lease are retained
onto a fresh broker generation together with a @destroy@-only root and a
'RecoveredHarnessClose' close root. Previously each of those was either skipped or
done piecemeal by this function, and the close it did perform was authorized by a
bare 'RunId'.

It then resolves the one branch it can prove is safe: an ordinary Open revision
whose records show that the run acquired __nothing__.
'verifyNoProjectResourcesAcquired' is that proof and it is the sprint's own
producer for the true-pre-effect branch — a single effect-shaped record refuses, so
partial @up@ work can never be relabelled as a refusal that preceded acquisition.
That branch reclaims the run's two owned objects and closes its lease and mode
under the reopening's own close authority, which is exactly the interrupted-run
case the reservation exists for.

    A persisted @Closing@ epoch is the second branch it resolves. That run already
proved ordinary destroy settled and proved its sessions closed; only then could
'authorizeHarnessClose' consume that closure evidence and persist the epoch. The
remaining gap is terminal finalization, so recovery finishes the close it started
rather than reopening the run: it reclaims the two owned objects (already settled
on the ordinary path, and reclaiming from a durable origin record is idempotent),
resumes the authorization for that exact persisted epoch through
'resumeHarnessClose', and runs the same 'finalizeHarnessClose' the live run would
have.

A run whose recorded revision kind is an __incomplete__ or a __completed__
migration is refused with a recovery-scope error and left exactly as found: the
migration brackets consume a Production root, so a Harness run can never
legitimately carry one, and the Production recovery route owns resuming or
cancelling it. A run that /did/ record effects needs the recursive teardown
forest, not a lease close.
-}
resolveBoundRun ::
    forall projectId.
    RecoveredResourceExecutor ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    FilePath ->
    FilePath ->
    VerifiedIncompleteRunLease projectId ->
    IO (Either ModeError ())
resolveBoundRun recoveryExecutor store project dataParent configPath lease =
    case incompleteRunLeaseKind lease of
        IncompleteUnbound -> pure (Right ())
        IncompleteBound _ _ ->
            withAbandonedHarnessRun store project lease $ \reopened ->
                case abandonedHarnessRecovery reopened of
                    HarnessPersistedClosing epoch -> finishPersistedClose reopened epoch
                    HarnessOpenRevisionRecovery revision ->
                        case openRevisionKind revision of
                            -- Migration is Production-only, so a harness run
                            -- recording either migration kind is foreign
                            -- evidence: the lease, mode, snapshot, and records
                            -- stay exactly as they are.
                            IncompleteMigration _ ->
                                pure (Left (ModeWrongRecoveryScope "harness recovery" "incomplete-migration"))
                            CompletedMigration _ ->
                                pure (Left (ModeWrongRecoveryScope "harness recovery" "completed-migration"))
                            NormalRevision -> closeOrRecoverResources reopened
  where
    {- Finish a close the abandoned run had already authorized. Ordinary project
    destroy and its closure proof precede that authorization; the terminal
    projection over the generated config and data-root generation follows it.
    Recovery therefore reclaims those objects first from their durable origin
    records, then resumes the exact persisted authorization. -}
    finishPersistedClose ::
        forall oldRunId specDigest planDigest planId brokerGeneration.
        AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration ->
        Word64 ->
        IO (Either ModeError ())
    finishPersistedClose reopened epoch = do
        reclaimed <- reclaimAbandonedRun store project dataParent configPath lease
        case reclaimed of
            Left failure -> pure (Left failure)
            Right () -> do
                resumed <-
                    runInEntry store $ \session ->
                        resumeHarnessClose
                            session
                            project
                            (abandonedHarnessCloseRoot reopened)
                            (abandonedHarnessModeLease reopened)
                            (abandonedHarnessBoundLease reopened)
                            epoch
                case resumed of
                    Left failure -> pure (Left failure)
                    Right authorization ->
                        runInEntry store $ \session ->
                            fmap (fmap (const ())) (finalizeHarnessClose session project authorization)

    closeOrRecoverResources ::
        forall oldRunId specDigest planDigest planId brokerGeneration.
        AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration ->
        IO (Either ModeError ())
    closeOrRecoverResources reopened = do
        proved <- verifyAbandonedHarnessRunHasNoResourcesAcquired reopened
        case proved of
            Right evidence -> closeWithNoResources reopened evidence
            Left _ownershipFailure -> do
                recovered <- withRehydratedAbandonedHarnessResourceSet
                    store
                    reopened
                    $ \resources -> do
                        settled <- settleAbandonedHarnessResources store reopened recoveryExecutor resources
                        case settled of
                            Left failure -> pure (Left failure)
                            Right forest -> finishRecoveredClose reopened forest
                pure $ case recovered of
                    Left failure -> Left failure
                    Right () -> Right ()

    finishRecoveredClose ::
        forall oldRunId specDigest planDigest planId recoveredPlanId brokerGeneration.
        AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration ->
        RecoveredForestSettled (Harness projectId oldRunId) recoveredPlanId brokerGeneration ->
        IO (Either ModeError ())
    finishRecoveredClose reopened forest = do
        closed <- runInEntry store (\session -> verifyAbandonedHarnessSessionsClosed session reopened)
        case closed of
            Left failure -> pure (Left failure)
            Right sessions ->
                case recoveredDestroySettledClosure (abandonedHarnessBoundLease reopened) sessions forest of
                    Left failure -> pure (Left failure)
                    Right closure -> do
                        authorized <-
                            runInEntry store $ \session ->
                                authorizeHarnessClose
                                    session
                                    project
                                    (abandonedHarnessCloseRoot reopened)
                                    (abandonedHarnessModeLease reopened)
                                    (abandonedHarnessBoundLease reopened)
                                    sessions
                                    closure
                        case authorized of
                            Left failure -> pure (Left failure)
                            Right authorization -> do
                                reclaimed <- reclaimAbandonedRun store project dataParent configPath lease
                                case reclaimed of
                                    Left failure -> pure (Left failure)
                                    Right () ->
                                        runInEntry store $ \session ->
                                            fmap (fmap (const ())) (finalizeHarnessClose session project authorization)

    closeWithNoResources ::
        forall oldRunId specDigest planDigest planId brokerGeneration.
        AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration ->
        ProjectClosureEvidence (Harness projectId oldRunId) ->
        IO (Either ModeError ())
    closeWithNoResources reopened evidence = do
        reclaimed <- reclaimAbandonedRun store project dataParent configPath lease
        case reclaimed of
            Left failure -> pure (Left failure)
            Right () ->
                runInEntry store $ \session ->
                    closeHarnessRun
                        session
                        project
                        (abandonedHarnessCloseRoot reopened)
                        (abandonedHarnessModeLease reopened)
                        evidence

-- | Run one recovery decision inside the store's exclusive entry.
runInEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
runInEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure $ case outcome of
        Left failure -> Left (ModeStoreFailure failure)
        Right inner -> inner

{- | The ownership row this host's kernel supplies.

One selector, so the data root's clauses are held by the same primitives the
generated config's are, and there is one place that decides which kernel holds a
clause.
-}
ownershipRow :: OwnershipRow
ownershipRow = ownershipRowForHost

{- | Take the data root under all four § EE clauses.  The whole
observe → record-origin → create → bind-identity sequence runs inside one
protected entry, so it cannot straddle another opener's transaction and the
kernel releases the entry if this process dies part-way through.
-}
takeDataRoot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    FilePath ->
    IO (Either DataRootError DataRootOwnership)
takeDataRoot store project run path =
    inEntry store $ \session ->
        case dataRootOriginKey project (runIdText run) of
            Left failure -> pure (Left failure)
            Right key -> acquireDataRoot ownershipRow session key path

{- | Give the data root back.  A directory this run created is removed only
after its exact kernel identity is re-observed; one the run merely found is
preserved; a replaced directory is a conflict and is left intact.  A conflict
here is reported, not raised: the run's report card already reflects the body's
outcome, and refusing to remove a stranger's directory is the correct end state.
-}
giveUpDataRoot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    DataRootOwnership ->
    IO (Either DataRootError ())
giveUpDataRoot store project run owned =
    inEntry store $ \session ->
        case dataRootOriginKey project (runIdText run) of
            Left failure -> pure (Left failure)
            Right key ->
                fmap (fmap (const ())) (releaseDataRoot ownershipRow session key owned)

{- | Resolve an abandoned run's data-root record: restore the recorded absence,
or leave a recorded pre-existing directory alone.  Exposed to the sweep's fold
so a crashed predecessor's generation does not survive the next run.
-}
reclaimAbandonedDataRoot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    Text ->
    FilePath ->
    IO (Either DataRootError ())
reclaimAbandonedDataRoot store project run path =
    inEntry store $ \session ->
        case dataRootOriginKey project run of
            Left failure -> pure (Left failure)
            Right key ->
                fmap (fmap (const ())) (recoverDataRoot ownershipRow session key path)

{- | Resolve an abandoned run's generated-config record: unlink exactly the file
that run installed, or refuse an edited or replaced one and leave it intact.
This is what makes the interrupted-run config self-healing, and it is reachable
only because the existence refusal now runs after the sweep.
-}
reclaimAbandonedConfig ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    Text ->
    FilePath ->
    IO (Either GeneratedConfigError ())
reclaimAbandonedConfig store project run path =
    inConfigEntry store $ \session ->
        case generatedConfigKey project run of
            Left failure -> pure (Left failure)
            Right key ->
                fmap
                    (fmap (const ()))
                    (recoverGeneratedConfig ownershipRow session key path)

{- | Run a data-root decision inside the store's exclusive entry, flattening the
store's own refusal into the data-root failure vocabulary.
-}
inEntry ::
    ProtectedStore ->
    ( forall session.
      ProtectedSession session ->
      IO (Either DataRootError result)
    ) ->
    IO (Either DataRootError result)
inEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure $ case outcome of
        Left failure -> Left (DataRootStoreFailure failure)
        Right inner -> inner

dataRootOriginKey ::
    InstalledProjectIdentity projectId -> Text -> Either DataRootError RecordKey
dataRootOriginKey project run =
    case harnessOriginKey "dataroot." project run of
        Left failure -> Left (DataRootStoreFailure failure)
        Right key -> Right key

{- | Run a generated-config decision inside the store's exclusive entry,
flattening the store's own refusal into that protocol's failure vocabulary.
-}
inConfigEntry ::
    ProtectedStore ->
    ( forall session.
      ProtectedSession session ->
      IO (Either GeneratedConfigError result)
    ) ->
    IO (Either GeneratedConfigError result)
inConfigEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure $ case outcome of
        Left failure -> Left (GeneratedConfigStoreFailure failure)
        Right inner -> inner

generatedConfigKey ::
    InstalledProjectIdentity projectId -> Text -> Either GeneratedConfigError RecordKey
generatedConfigKey project run =
    case harnessOriginKey "config." project run of
        Left failure -> Left (GeneratedConfigStoreFailure failure)
        Right key -> Right key

harnessOriginKey :: Text -> InstalledProjectIdentity projectId -> Text -> Either ProtectedError RecordKey
harnessOriginKey prefix project run = do
    encodedProject <- mkRecordName (installedProjectName project)
    encodedRun <- mkRecordName run
    mkRecordKey (prefix <> encodedProject <> recordTupleSeparator <> encodedRun)

{- | The refusal a competing run gets while another process still holds the
project. It is a *stated* exclusion, not a sweep that quietly takes ownership.
-}
liveRunHoldsProject :: Text
liveRunHoldsProject =
    "another hostbootstrap invocation (a test run or a production lifecycle command) is running for this \
    \project (its liveness lock is held); refusing to start a second one"

refused :: Text -> String
refused reason = "test run refused: " <> Text.unpack reason

modeRefused :: ModeError -> String
modeRefused = refused . modeErrorMessage

storeRefused :: ProtectedError -> String
storeRefused = refused . protectedErrorMessage
