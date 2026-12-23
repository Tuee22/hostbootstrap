{- | Reviewed export declarations for facades that import sealed implementation
modules and explicitly inventoried surfaces whose sealed constructors are local.

Only export-list text is pinned. The guard compares lexical tokens, so body
changes, comments and whitespace do not alter the reviewed public surface.
-}
module SealedExportInventory (pinnedExportLists, pinnedPrivateExportLists) where

pinnedExportLists :: [(String, String)]
pinnedExportLists =
    [
        ( "HostBootstrap.Protected"
        , "ProtectedStore, openProtectedStore, openExistingProtectedStore, protectedStoreRoot, ProtectedStoreIdentity, "
            <> "protectedStoreIdentity, protectedStoreIdentityText, ProtectedSession, withProtectedEntry, "
            <> "tryProtectedEntry, verifyProtectedSession, withRunLiveness, sessionStoreIdentity, sessionStoreRoot, "
            <> "verifyProtectedStoreWritable, RecordKey, mkRecordKey, recordKeyText, mkRecordName, "
            <> "mkRecordSegment, recordNameIdentity, recordTupleSeparator, RecordVersion, recordVersionWord, "
            <> "ProtectedRecord (..), Expectation (..), readProtectedRecord, listProtectedRecords, "
            <> "compareAndSwapProtectedRecord, compareAndDeleteProtectedRecord, ProtectedError (..), "
            <> "protectedErrorMessage, classifyProtectedException,"
        )
    ,
        ( "HostBootstrap.Activation"
        , "ActivationSecretDigest, activationSecretDigestFromBytes, activationSecretDigestText, "
            <> "ActivationManifestInput (..), activationManifest, selectActivationPlacementKernel, "
            <> "ActivationManifest, manifestScope, manifestPlanDigest, manifestSpecDigest, manifestBinaryDigest, "
            <> "manifestFrame, manifestRevision, manifestConfigDigest, manifestSecretDigest, manifestService, "
            <> "manifestRolePlanDigest, manifestPermittedEffects, manifestSecretChannel, renderActivationManifest, activationManifestFromWire, SelectedActivationManifest, selectedActivationManifest, selectedActivationManifestValue, ReceivedActivationManifest, receivedActivationManifest, receivedActivationManifestValue, ActivationSigningKey, "
            <> "activationSigningKeyFromBytes, ActivationVerificationKey, activationVerificationKeyFromBytes, "
            <> "activationSigningVerificationKey, activationVerificationKeyBytes, ActivationSigningPolicy, "
            <> "activationSigningPolicy, ActivationBroker, withActivationBroker, ActivationGrant, "
            <> "activationGrantSignature, signActivationManifest, adoptRelayedActivationGrant, verifyActivationGrant, MeasuredInstance, "
            <> "kubernetesInstance, hostServiceInstance, foldMeasuredInstance, instanceIdentityText, RuntimeMeasurement (..), VerifiedRuntimeRoleActivation, "
            <> "activationRevision, activationInstance, activationService, activationPermittedEffects, "
            <> "activationSecretChannel, activationPlanDigest, activationSpecDigest, activationFrame, "
            <> "activationConfigDigest, activationSecretDigest, activationRolePlanDigest, "
            <> "validateActivationStoreOrigin, verifyRuntimeRoleActivation, ActivationError (..), "
            <> "activationErrorMessage,"
        )
    ,
        ( "HostBootstrap.Authority"
        , "VerbUp, VerbDown, VerbDestroy, ProjectVerb (..), projectVerbName, SomeProjectVerb (..), "
            <> "parseProjectVerb, PreparePhase, ExecutePhase, TeardownPhase, LifecyclePhase (..), "
            <> "lifecyclePhaseName, InstalledProjectIdentity, withInstalledProjectIdentity, "
            <> "normalizeExecutableIdentity, installedProjectName, VerifiedOsPrincipal, verifyOsPrincipal, "
            <> "BrokerEpoch, brokerEpochWord, RootInvocationAuthority, RootScopeAuthority, rootScopeAuthority, "
            <> "rootAuthorityVerb, rootAuthorityEpoch, rootAuthorityProjectName, CommandAuthority, "
            <> "commandAuthorityVerb, commandAuthorityPhase, commandAuthorityFrame, commandAuthorityEpoch, "
            <> "commandAuthorityInvocation, commandAuthorityMatchesStore, InvocationId, invocationIdText, "
            <> "AuthorityError (..), authorityErrorMessage,"
        )
    ,
        ( "HostBootstrap.Authority.ProjectPlan"
        , "authorizeRootProject,"
        )
    ,
        ( "HostBootstrap.CLI"
        , "ProjectSpec, ProjectSpecBuilder, ProjectSpecError (..), projectSpec, addArtifacts, "
            <> "addAssemblyInputs, addSteps, addServices, addForwardChildPlan, ParentFrameId (..), ChildFrameId (..), finalizeProjectSpec, "
            <> "projectServiceVariantNames, projectArtifactNames, projectStepPlan, CommonQualitySelection (..), "
            <> "CommonQualityError (..), currentCommonQualityRelease, CheckExtension, projectActionExtension, "
            <> "ExtensionFailure (..), ExtensionResult (..), runCheckExtension, CommonFinding (..), CommonResult (..), "
            <> "CheckVerdict (..), combineChecks, checkVerdictExitCode, renderCheckVerdict, projectCheckVerdict, "
            <> "runProjectChecks, runHostBootstrapCLI, "
            <> "runBareHostBootstrapCLI, interpretFrameTransaction, interpretProjectFrameTransaction,"
        )
    ,
        ( "HostBootstrap.Chain"
        , "renderChain, renderChainPreview, nextFrameAfter, runChainFromFrameWithDescentFailure,"
        )
    ,
        ( "HostBootstrap.Cluster.Backend"
        , "StrongClusterBackend, discoverStrongClusterBackend, runClusterReconcileCall, "
            <> "releaseRetainedCluster, releaseRetainedClusterFenced, retainedClusterPlan, runRecoveredKindDelete, releaseHostedRegistryDeployment, withPreparedReadyRegistryDeployment, runClusterCordonCall, ClusterStatusObservation (..), runClusterStatusCall, runRetainedClusterStatusCall, "
            <> "classifyClusterStatus, runClusterReadinessCall, registerClusterRuntimeDependencyPackage, "
            <> "withFreshClusterRuntimeDependency, PreparedChartWorkload, describeChartWorkloadEffect, withPreparedActivatedChartWorkload, "
            <> "runChartWorkloadCall, runChartWorkloadCleanupCall, "
            <> "runVerifiedChartWorkloadCleanupCall, ExposureIntent, mkExposureIntent, exposureIntentService, "
            <> "exposureIntentTargetHost, exposureIntentTargetPort, PreparedClusterExposure, "
            <> "withPreparedClusterExposure, ResolvedExposure, ResolvedExposureSet, withResolvedExposures, withResolvedExposure, resolvedExposureScope, resolvedExposureService, "
            <> "resolvedExposureListenAddress, resolvedExposureHostPort, resolvedExposureTargetHost, "
            <> "resolvedExposureTargetPort, resolvedExposureRelayIdentity, resolvedExposureClusterGeneration, "
            <> "resolvedExposureOwnershipOperation, RelayIdentity (..), ClusterGeneration (..), OwnershipOperation (..), "
            <> "RuntimeIdentity (..), resolvedExposureRuntimeIdentity, runClusterExposureCall, releaseClusterExposureCall, "
            <> "RecordedClusterExposure, recordedClusterExposureHostPort, observeRecordedClusterExposure, "
            <> "releaseRecordedClusterExposure, releaseRecordedClusterExposureFenced,"
        )
    ,
        ( "HostBootstrap.Cluster.Budget"
        , "ProviderBackend (..), ColimaProvider, LimaProvider, IncusProvider, Wsl2Provider, "
            <> "DockerNodeProvider, BareLinuxProvider, ProviderKey (..), providerBackend, "
            <> "withProviderKeyForBackend, BudgetError (..), BudgetCfg (..), ValidatedBudget, "
            <> "withValidatedBudget, withExecutionValidatedBudget, validatedBudgetValue, "
            <> "ProviderBudgetCapability, withProviderBudgetCapability, withExecutionProviderBudgetCapability, "
            <> "ProviderWallSpec, EffectiveBudget, admitProviderBudget, effectiveBudgetValue, Workload, "
            <> "mkWorkload, workloadName, workloadFrame, PlannedWorkloadSet, withPlannedWorkloadSet, "
            <> "withExecutionPlannedWorkloadSet, plannedWorkloadSetDeclarationKey, plannedWorkloadSetDigest, "
            <> "VerifiedWorkloadFit, verifyPlannedWorkloadFit, SliceRequest, mkSliceRequest, BudgetPartition, "
            <> "budgetPartitionDigest, workloadPartitionDigest, ResourceSlice, SomeResourceSlice, "
            <> "withBudgetPartition, forResourceSlices, withResourceSliceFor, "
            <> "WorkloadShape (..), workloadShape, workloadSetIdentity, workloadShapesFit, "
            <> "budgetPartitionIdentity, chartDeclarationIdentity, WorkloadQuantity (..), ProviderOverhead, "
            <> "providerKeepsBack, providerKeepsNothing, ClusterBudgetShape "
            <> "(..), ClusterBudgetPlan, clusterBudgetPlan, clusterBudgetPlanSlice, "
            <> "clusterBudgetPlanWorkloadKey, clusterBudgetPlanWorkloadDigest, withExecutionClusterBudget, "
            <> "resourceSliceName, resourceSliceFrame, resourceSliceBudget, ProviderWallReservation, "
            <> "withProviderWallReservation, withStepProviderWallReservation, PreparedProviderWallCall, prepareProviderWallCall, "
            <> "preparePlanOwnedProviderWallCall, providerWallCallArgs, providerWallCallFence, "
            <> "WallAcquireObservation (..), ProviderWallSettlementPermit, ProviderWallAuthority, "
            <> "providerWallEpoch, providerWallFence, WslGlobalWallLease, LiveProviderWall, "
            <> "settleProviderWallCall, withLiveProviderWall, PreparedStorageWallCall, prepareStorageWallCall, "
            <> "storageWallCallArgs, storageWallCallMechanism, storageWallCeilingBytes, "
            <> "StorageWallSettlementPermit, AppliedStorageWall, appliedStorageWallChange, "
            <> "settleStorageWallCall,"
        )
    ,
        ( "HostBootstrap.Cluster.Cordon.Foundation"
        , "BudgetDimension (..), QuantityError (..), renderQuantityError, ResourceBudget, mkResourceBudget, "
            <> "budgetCpu, budgetMemoryBytes, budgetStorageBytes, HostCapacity (..), CpuSource (..), "
            <> "MemorySource (..), StorageSource (..), "
            <> "CapacityReadPlan (..), StorageCordonTarget (..), StorageCordonMechanism (..), "
            <> "StorageCordonUnsupportedReason (..), StorageCordonResult (..), capacityReadPlan, "
            <> "storageCordonPolicy, parseQuantity, verifyBudget, verifyHostBudget, hostMemoryReserveBytes, "
            <> "colimaSizingArgsForBudget, limaSizingArgsForBudget, wsl2SizingArgsForBudget, wsl2VhdSizeArgForBudget, "
            <> "managedWslIdleTimeoutHours, managedWslIdleTimeoutMillis, kindNodeCordonArgsForBudget, "
            <> "kindNodeCordonLimitsForBudget, incusSizingArgsForBudget, resolveHostCapacity, "
            <> "parseCpuinfoProcessors, parseMemAvailableBytes, parsePositiveInteger, parseDfAvailableKBytes, gibibytes,"
        )
    ,
        ( "HostBootstrap.Cluster.Lifecycle"
        , "ClusterProfile (Production), mkTestCaseProfile, clusterProfileRunKey, ClusterDriver (..), ClusterPlan (..), RetainedClusterProjection, "
            <> "retainedClusterProjection, retainedClusterName, retainedClusterNodeNames, "
            <> "retainedClusterStateDirectory, retainedClusterKubeconfigPath, ClusterPackageError (..), "
            <> "PlanOwnedCluster, withPlanOwnedCluster, withExecutionOwnedCluster, PlanOwnedClusterConfig, "
            <> "ExposureIntent, mkPlanExposureIntent, validExposureService, exposureIntentService, exposureIntentTargetHost, "
            <> "exposureIntentTargetPort, withPlanOwnedClusterConfig, planOwnedClusterConfigBase, "
            <> "planOwnedClusterConfigDriver, planOwnedClusterConfigBytes, planOwnedClusterConfigDigest, "
            <> "planOwnedClusterConfigStatePath, planOwnedRenderedConfigPath, planOwnedClusterConfigExposureIntents, "
            <> "planOwnedClusterConfigNodeMappings, planOwnedClusterConfigWorkloadSlice, "
            <> "withPlanOwnedClusterPreparation, planOwnedClusterName, planOwnedClusterDriver, planOwnedClusterStateDirectory, "
            <> "planOwnedClusterDurableRoot, planOwnedClusterConfigPath, planOwnedClusterPlacement, "
            <> "planOwnedClusterProviderKey, planOwnedClusterOwnershipIdentity, planOwnedClusterBudget, "
            <> "planOwnedClusterNodeNames, AcceleratorDaemonPlacement (..), AcceleratorIngressPlan "
            <> "(ClusterIpIngress, NodePortIngress), ingressServiceType, ingressServicePort, ingressNodePort, "
            <> "ingressKindListenAddress, TeardownKind (..), durableDataPath, ensureDurableDataPath, "
            <> "profileDataSegments, profileDataPath, profileFromPlanName, ensureProfileDataPath, resolvePlan, "
            <> "resolvePlanWithDriver, clusterRuntimeStateDirectory, clusterKubeconfigPath, resolveAcceleratorPlan, "
            <> "clusterDriverForSubstrate, "
            <> "acceleratorIngressPlan, nvidiaRuntimeProbeArgs, nvidiaRuntimeProbeReady, "
            <> "nvidiaRuntimeClassProbeArgs, nvidiaRuntimeClassObserved, nvidiaDevicePluginHelmArgs, "
            <> "nvidiaDevicePluginReadyArgs, nvidiaAllocatableProbeArgs, nvidiaAllocatableReady, "
            <> "NvidiaDevicePluginOps (..), ensureNvidiaDevicePluginWith, clusterNodeNames, "
            <> "clusterNodeCordonArgs, teardown,"
        )
    ,
        ( "HostBootstrap.Cluster.Reconcile"
        , "ClusterReconcileCallResult, ClusterReconcileResultView (..), clusterReconcileResultView, "
            <> "PreparedClusterReconcile, configuredClusterCallDigest, withPreparedClusterReconcile, preparedClusterReconcileHandle, "
            <> "preparedClusterName, preparedClusterStateDirectory, preparedClusterDurableRoot, "
            <> "preparedClusterConfigPath, preparedClusterConfigDigest, preparedClusterDriver, "
            <> "preparedClusterConfigBytes, preparedClusterExposureIntents, preparedClusterNodeMappings, "
            <> "preparedClusterWorkloadSlice, withPreparedPlanOwnedClusterConfig, preparedClusterPlacement, "
            <> "preparedClusterProviderKey, preparedClusterOwnershipIdentity, preparedClusterBudget, "
            <> "preparedClusterNodeNames, ManagedClusterHandle, managedClusterKey, managedClusterGeneration, "
            <> "managedClusterBackendIdentity, ClusterReconcileSettlement, withClusterReconcileSettlement, carryClusterReconcileSettlement, "
            <> "settleClusterReconcile, ClusterCordonCallResult, ClusterCordonResultView (..), "
            <> "clusterCordonResultView, PreparedClusterCordon, withPreparedClusterCordon, "
            <> "preparedClusterCordonHandle, preparedClusterCordonName, preparedClusterCordonStateDirectory, "
            <> "preparedClusterCordonOwnershipIdentity, preparedClusterCordonNodeNames, preparedClusterCordonBudget, "
            <> "AppliedClusterCordon, appliedClusterCordonHandle, appliedClusterCordonName, "
            <> "appliedClusterCordonStateDirectory, appliedClusterCordonOwnershipIdentity, "
            <> "appliedClusterCordonNodeNames, appliedClusterCordonFrameContext, settleClusterCordon, ClusterReadinessCallResult, "
            <> "ClusterReadinessResultView (..), clusterReadinessResultView, clusterApiNotReadyRefusal, ClusterReadiness, "
            <> "settleClusterReadiness, withFreshClusterReadiness, reprobeClusterReadiness, clusterReadinessProbe, "
            <> "withClusterReadinessResourceHandle,"
        )
    ,
        ( "HostBootstrap.Cluster.Report"
        , "ClusterPresence (..), ContainerRunState (..), ApiReadiness (..), NodeReadiness (..), "
            <> "ClusterReportFault (..), clusterReportFaultMessage, classifyClusterListing, classifyClusterCommandRun, classifyNodeContainer, "
            <> "classifyNodeContainerIdentity, classifyContainerRunState, classifyKubeconfig, classifyApiReadiness, "
            <> "classifyApiNodes, containerReference, classifyClusterReport, classifyNvkindCreateReport, classifyClusterMutationReport, "
            <> "clusterReportLineBound, kubeconfigByteBound, safeClusterName,"
        )
    ,
        ( "HostBootstrap.Cluster.Resume"
        , "ClusterStanding (..), standingIdentity, ClusterStandingConflict (..), "
            <> "clusterStandingConflictMessage, clusterStanding, nodeStanding, validateClusterOriginRecord, refusedCreateOriginsMayRetire, clusterReleaseStanding, nodeReleaseStanding, nodeRemovalComplete,"
        )
    ,
        ( "HostBootstrap.Cluster.Shipped"
        , "encodeShippedClusterExposureRequest, decodeShippedClusterExposureRequest, "
            <> "encodeShippedClusterExposureResponse, decodeShippedClusterExposureResponse, "
            <> "observeShippedClusterExposureAt, "
            <> "observeShippedClusterExposure, interpretShippedClusterExposure, "
            <> "ClusterObjectKind (..), ClusterObjectIdentity (..), encodeShippedClusterObjectRequest, "
            <> "decodeShippedClusterObjectRequest, decodeShippedClusterObjectResponse, observeClusterObject, "
            <> "observeShippedClusterObjectAt, interpretShippedClusterObject,"
        )
    ,
        ( "HostBootstrap.Cluster.Workload.Binding"
        , "ChartWorkloadBinding, withMatchingChartWorkloadDeclaration, withChartWorkloadBindingDetails, "
            <> "chartWorkloadBindingWorkloadKey, chartWorkloadBindingWorkloadDigest,"
        )
    ,
        ( "HostBootstrap.Command"
        , "coreCommands, coreCommandNames, allReconcilers, LifecycleEntry, lifecycleEntryFrameName,"
        )
    ,
        ( "HostBootstrap.Config.Class"
        , "ProjectCfg (..), TestCfg (..), GateId, gateIdText, mkGateId, FullSelection, fullGate, fullRoster, fullPrerequisites, fullCost, FullSelectionError (..), mkFullSelection, "
            <> "ExistingOutputPolicy (..), InitArgs (..), AssemblyRequest (..), "
            <> "ConfigAssembly, ConfigInput, configInput, configInputPath, pureConfigAssembly, failConfigAssembly, "
            <> "readConfigInput, runConfigAssembly, ProjectCodec, withProjectCodec, withMappedProjectCodec, "
            <> "withFinalizedProjectCodec, projectCodecLabel, projectCodecSchemaText, projectCodecSpecDigest, "
            <> "decodeProjectCodecFile, decodeProjectCodecWithSettings, renderProjectCodecValue, "
            <> "renderProjectCodecHoisted,"
        )
    ,
        ( "HostBootstrap.Config.Fields"
        , "WireKind (..), ScopeKind (..), KnownScopeKind (..), FrameworkValidation, frameworkWireKind, frameworkScopeKind, "
            <> "frameworkSpecDigest, frameworkLocalContext, LocalContextView, localProject, localBinary, "
            <> "localSourceRoot, localContextKind, localRoleName, localCurrentFrame, inspectLocalContext, "
            <> "RuntimeRoleWire, roleFrameworkValidation, roleServiceFields, RoleCodec, roleCodecName, "
            <> "roleCodecScopeKind, roleCodecSpecDigest, roleCodecSchemaText, renderRoleWire, decodeRoleWire, inspectConfigWireKind, "
            <> "FrameworkEnvelopeCodec, frameworkEnvelopeCodec, decodeFrameworkEnvelopeWithSettings, inspectFullConfig, RoleParams, roleParamsValue, "
            <> "ValidatedServiceRequest, requestFrameworkValidation, requestVerifiedDigest, requestRoleParams, "
            <> "renderValidatedServiceRequest,"
        )
    ,
        ( "HostBootstrap.Config.Schema"
        , "projectConfigFileName, projectConfigPathForExecutable, siblingProjectConfigPath, "
            <> "siblingTestConfigPath, TestConfigWrite, testConfigWriteFor, testConfigWritePath, "
            <> "TestConfigReplacement (..), TestConfigWriteOutcome (..), installTestConfig, configRoleNames, "
            <> "parseConfigRole, renderConfigRole, writeProjectConfigFile, ConfigPublishOutcome (..), publishScopedProjectConfigFile, "
            <> "renderScopedProjectConfigBytes, withSiblingProjectConfigContext, "
            <> "withSiblingValidatedProjectConfigRoot, VerifiedConfigWire, "
            <> "verifiedConfigDigest, ValidatedConfig, validatedConfigSpecDigest, validatedConfigDigest, "
            <> "validatedConfigValue, withValidatedConfig, ConfigWireAdmissionError (..), "
            <> "configWireAdmissionErrorMessage, withAuthenticatedConfigWire, VerifiedConfigHandoff, "
            <> "verifiedConfigHandoffBinding, verifiedConfigHandoffPhase, withVerifiedConfigHandoff, "
            <> "withAssembledHarnessConfig, SiblingConfigInstallResult (..), SiblingConfigInstallError (..), "
            <> "siblingConfigInstallErrorMessage, installAuthenticatedProductionSiblingConfig, "
            <> "installAuthenticatedHarnessSiblingConfig, validateProjectConfigForProject, "
            <> "projectConfigSnapshotHash, projectConfigSnapshotHashBytes, renderProjectConfigSnapshotLog,"
        )
    ,
        ( "HostBootstrap.Config.Vocab"
        , "Resources (..), Budget (..), PodResources (..), KindNode (..), Mount (..), Weight (..), Production, "
            <> "Harness, HarnessAuthority, HarnessConfigAuthority, harnessConfigAuthority, harnessConfigAuthorityNamesRun, harnessRunName, "
            <> "TestSecret (..), SecretRef, vaultSecret, transitKeySecret, promptSecret, testPlaintextSecret, "
            <> "SecretRefView (..), secretRefView, ProductionSecretRefWire (..), HarnessSecretRefWire (..), "
            <> "productionSecretRef, harnessSecretRef, productionSecretRefWire, harnessSecretRefWire, VaultRef (..),"
        )
    ,
        ( "HostBootstrap.DocValidator"
        , "Violation (..), validateRepo, renderViolation, findRepoRoot, allowedTaxonomy, checkGovernedMeta, "
            <> "checkRootDoc, checkBroadDoctrine, checkDocRequirements, checkLinks, checkReadmeRefs, checkNaming, "
            <> "checkTaxonomy, checkPhaseNumbering, checkPhaseHeader, checkPhaseStatusHarmony, checkPhaseOrdering, "
            <> "checkRemainingWorkOrdering, checkNoReversal, checkSprintStructure, checkActivePhaseRemainingWork, "
            <> "checkActivePhaseOwnsRemainingWork, checkDoneSprintRemainingWork, checkDonePhaseRemainingWork, "
            <> "checkSubstrateBudget, checkLegacyLedger, checkContractOwnership, checkArchitectureDrift, "
            <> "checkAcceptanceTerminal, checkImplementationPaths, checkFencedHaskell, checkGateEvidence, checkValidationCitations, checkUtf8Encoding, phaseHeaderBlock, phaseHeaderFieldValue, checkIdentifierResolution, checkIdentifierAllowlistLive, "
            <> "identifierAllowlist, checkRootDocStatus, checkEntryDocAgreement, audienceMapping, checkLinkAnchors, "
            <> "checkPhaseHeaderFields, checkGateEvidenceLegs,"
        )
    ,
        ( "HostBootstrap.Effect"
        , "module HostBootstrap.Effect.Vocabulary, module HostBootstrap.Effect.Interpreter, shellQuoteArg, "
            <> "shellQuoteArgs, powerShellQuoteArg, CapturedRun (..), capturedTriple, RunFailure (..), "
            <> "renderRunFailure, runCaptured, RunNamespace (..), RunBounds (..), BoundedRun (..), "
            <> "runBoundedGrouped, runBoundedGroupedWithInput, workingDirectoryEntryArguments, "
            <> "runWorkingDirectoryEntry,"
        )
    ,
        ( "HostBootstrap.Effect.Interpreter"
        , "resolveLaunch, interpretHostCommand, EffectEnvironment (..), EffectFailurePolicy (..), EffectFailure "
            <> "(..), renderEffectFailure, interpretHostEffects,"
        )
    ,
        ( "HostBootstrap.Ensure"
        , "Reconciler (..), appliesTo, requirement, decide, diagnostic, runReconciler, runEnsure, "
            <> "environmentNonRootUser, invokingNonRootUser, withProbeDir, FrameTable, FrameRow, FramePlan (..), "
            <> "frameTable, linuxRow, linuxGpuRow, appleRow, windowsRow, windowsGpuRow, tableRows, tableApplies, "
            <> "tableRequirement, reconcilerInstallSteps, toolPresent, runTool, runToolWithStdin, requireSudoStep, "
            <> "reportedGpu, withInvokingGroupMember, withInvokingGroupMemberWith, grantSocketAccess, InstallStep (..), StepOutcome (..), "
            <> "classifyStepOutcome, normalizeWslText, installAndVerify, installAndVerifyWith,"
        )
    ,
        ( "HostBootstrap.Ensure.AppleMetal"
        , "reconciler, installSteps, macosSdkArgs, systemProfilerMetalArgs, swiftMetalCompileArgs, "
            <> "swiftMetalProbeSource,"
        )
    ,
        ( "HostBootstrap.Ensure.Colima"
        , "ColimaInstance (..), ColimaWallObservation, "
            <> "PreparedColimaWallCall, prepareColimaWallCall, prepareColimaWallCallWithGate, preparedColimaProfileName, "
            <> "runPreparedColimaWallCall, LiveColimaWall, settleColimaWallCall, liveColimaWallEpoch, "
            <> "liveColimaWallChange, liveColimaProviderChange, liveColimaDockerContext, liveColimaDockerArgs, "
            <> "runLiveColimaDocker, ColimaDockerRun (..), ColimaCleanupAuthority, withColimaCleanupAuthority, PreparedColimaCleanupCall, "
            <> "prepareColimaCleanupCall, prepareColimaCleanupCallWithGate, runColimaCleanup, validColimaProjectProfileName, colimaSocketNamespaceFits,"
        )
    ,
        ( "HostBootstrap.Ensure.GuestBootstrap"
        , "GuestPackage (..), allGuestPackages, guestPackageName, PinnedToolchain (..), "
            <> "GuestPath, mkGuestPath, guestPathValue, GuestSourceRoot, mkGuestSourceRoot, guestSourceRootPath, "
            <> "GuestProjectDir, mkGuestProjectDir, guestProjectDirPath, "
            <> "GuestToolchainHome, mkGuestToolchainHome, guestToolchainHomePath, "
            <> "GuestBootstrapperExe, mkGuestBootstrapperExe, guestBootstrapperExePath, "
            <> "GuestBuiltBinary, mkGuestBuiltBinary, guestBuiltBinaryPath, "
            <> "GuestInstalledBinary, mkGuestInstalledBinary, guestInstalledBinaryPath, "
            <> "GuestBootstrapTarget, mkGuestBootstrapTarget, "
            <> "guestSourceRoot, guestProjectDir, guestToolchainHome, guestBootstrapperExe, guestBuiltBinary, "
            <> "guestInstalledBinary, guestToolchain, GuestBootstrapStep, GuestStepKind (..), guestBootstrapPlan, "
            <> "stepKind, stepLabel, stepProbe, floorPackagesSatisfied, stepActions, GuestStepOutcome (..), "
            <> "runGuestBootstrap, runGuestBootstrapWith,"
        )
    ,
        ( "HostBootstrap.Ensure.Colima.Command"
        , "ColimaProfile, mkColimaProfile, DockerContextName, dockerContextForProfile, dockerContextNameText, ColimaStartArguments, mkColimaStartArguments, colimaStartProfile, listColimaProfilesCommand, startColimaProfileCommand, "
            <> "deleteColimaProfileCommand, readColimaMachineIdCommand, listLimaDisksCommand, "
            <> "inspectDockerContextCommand, listDockerContextsCommand, removeDockerContextCommand, "
            <> "routedDockerCommand,"
        )
    ,
        ( "HostBootstrap.Ensure.Colima.Report"
        , "ColimaInstance (..), ColimaReportFault (..), ColimaDockerRun (..), colimaDockerRunResult, ColimaInstallPolicy (..), ColimaResolutionChoice (..), colimaResolutionChoice, colimaCleanupCompletion, LimaDisk (..), "
            <> "classifyColimaListing, classifyLimaDiskListing, classifyDockerContextListing, "
            <> "classifyDockerContextInspect, dockerContextFingerprint, classifyMachineIdentity,"
        )
    ,
        ( "HostBootstrap.Handoff"
        , "frameWire, unframeWire, takeHandoffFrame, maxWireBytes, handoffProtocolVersion, HandoffScope, "
            <> "productionHandoffScope, harnessHandoffScope, withAbandonedHarnessDestroyBrokerKernel, withProductionMigrationReverseBrokerKernel, handoffScopeProject, handoffScopeTag, "
            <> "productionScopeTag, harnessScopeTagFor, stableScopeFromHandoffScope, handoffScopeFromStableScope, AuthenticatedRootScope, renderAuthenticatedRootScope, harnessScopeCapsuleRun, "
            <> "signAuthenticatedRootScopeKernel, withAuthenticatedRootScopeFromWire, HandoffPayloadKind (..), "
            <> "HandoffBindingInput (..), renderHandoffBindingInput, handoffBindingInputFromWire, HandoffBinding, "
            <> "mkHandoffBinding, handoffInstalledProject, handoffSpecDigest, handoffPayloadKind, handoffScope, "
            <> "handoffStoreIdentity, handoffPlanRevision, handoffParentLineage, handoffBrokerGeneration, handoffParentFrame, "
            <> "handoffChildFrame, handoffChildConfigDigest, handoffVerb, handoffPhase, handoffTokenCommitment, "
            <> "renderHandoffBinding, withHandoffBindingFromWire, childConfigDigest, RootedPayloadBinding, "
            <> "rootedPayloadDigest, rootedChildConfigDigest, renderRootedPayloadBinding, "
            <> "signRootedPayloadBindingKernel, withVerifiedRootedPayloadBinding, RecoveryChildPackage, "
            <> "renderRecoveryChildPackage, signRecoveryChildPackageBindingKernel, withVerifiedRecoveryChildPackage, "
            <> "RootedLifecycleResponse, renderRootedLifecycleResponse, signRootedLifecycleResponseKernel, "
            <> "withVerifiedRootedLifecycleResponse, providerDependencyPackageFields, "
            <> "providerDependencyPackageFromFields, providerDependencyPackagesFields, "
            <> "providerDependencyPackagesFromFields, providerDependencyProbeRequestFields, "
            <> "providerDependencyProbeRequestFromFields, providerDependencyProbeResponseFields, "
            <> "providerDependencyProbeRefusalFields, providerDependencyProbeResponseFromFields, "
            <> "withAuthenticatedProviderDependencyProbeRequest, withProviderDependencyReprobeKernel, withProviderDependencyReprobeKernelWithin, providerProbeMicros, consumeProviderProbeNonce, "
            <> "RecoveryHandoff, RecoveryProjectionBindingInput, requestedRecoveryPlanDigest, "
            <> "requestedRecoveryParentFrame, requestedRecoveryChildFrame, withRecoveryProjectionBindingInput, "
            <> "RecoveryProjectionBinding, mkRecoveryProjectionBinding, mkRecoveryProjectionBindingFromRoute, "
            <> "renderRecoveryProjectionBinding, recoveryProjectionBindingFromWire, recoveryRequestFields, "
            <> "recoveryRequestFromFields, RecoveryWireGrant, recoveryWireGrantSignature, "
            <> "recoveryWireGrantFromSignature, recoveryResponseFields, recoveryResponseFromFields, "
            <> "signRecoveryWireKernel, signFailedUpRecoveryWireKernel, VerifiedRecoveryWire, verifiedRecoveryWireBytes, withVerifiedRecoveryWire, "
            <> "VerifiedRecoveryHandoff, withVerifiedRecoveryHandoff, recoveryWireDigest, ProjectSigningKey, "
            <> "projectSigningKeyFromBytes, installedProjectSigningKey, projectSigningVerificationKey, "
            <> "ProjectVerificationKey, installedVerificationKey, verificationKeyBytes, verificationKeyDigest, "
            <> "RootBroker, withRootBroker, rootBrokerVerificationKey, BrokerRoute, rootBrokerRoute, "
            <> "verifiedHandoffRoute, brokerRouteVerificationKeyDigest, brokerRouteCurrentFrame, BrokerRelay, "
            <> "brokerRelay, brokerRelayFromRouteWire, relayBinding, registerHandoffEdge, "
            <> "registerAdmittedHandoffEdge, registerRecoverableAdmittedHandoffEdgeKernel, registerFailedUpRecoverableHandoffEdgeKernel, HandoffToken, "
            <> "freshHandoffToken, handoffTokenBytes, handoffTokenFromBytes, HandoffOffer, mkHandoffOffer, "
            <> "handoffOfferWire, handoffOfferFrames, handoffOfferBinding, HandoffChallenge, freshChallenge, "
            <> "challengeBytes, handoffChallengeFromBytes, HandoffGrant, grantSignature, handoffGrantFromSignature, "
            <> "grantHandoff, VerifiedHandoff, verifiedHandoffBinding, verifiedHandoffPayload, verifyHandoff, "
            <> "AuthenticatedConfigPayload, verifiedConfigPayload, authenticatedConfigDigest, "
            <> "authenticatedConfigBytes, renderLifecycleObservations, lifecycleObservationsFromWire, "
            <> "renderForwardCompletedLifecycleReport, renderForwardRefusedLifecycleReport, "
            <> "renderForwardFailedLifecycleReport, renderForwardFailedLifecycleReportWithObservations, "
            <> "renderReverseCompletedLifecycleReport, renderRecoveredFrameCompletedReportKernel, renderReverseRefusedLifecycleReport, "
            <> "renderReverseFailedLifecycleReport, eliminateLifecycleReport, renderLifecycleAcknowledgement, "
            <> "verifyLifecycleAcknowledgement, publishLifecycleReportKernel, receiveLifecycleAcknowledgementKernel, "
            <> "prepareLifecycleAcknowledgementKernel, adoptLifecycleAcknowledgementKernel, "
            <> "rehydrateAdoptedLifecycleReportKernel, HandoffError "
            <> "(..), handoffErrorMessage,"
        )
    ,
        ( "HostBootstrap.Handoff.Transaction"
        , "FrameChildEntry, classifyFrameChild, frameChildArguments, FrameInterpreter, frameInterpreter, "
            <> "runFrameChildEntry, withFrameChildTransaction, FrameAnswer (..), readFrameAnswer,"
        )
    ,
        ( "HostBootstrap.Harness"
        , "CaseId, caseIdText, mkCaseId, VariantId, variantIdText, mkVariantId, IdentifierError (..), "
            <> "CaseSelector, parseCaseSelector, VariantDraft, variantDraft, variantDraftId, variantDraftValue, "
            <> "TestMatrix, TestMatrixError (..), mkTestMatrix, emptyTestMatrix, testMatrixCaseIds, "
            <> "testMatrixVariantIds, SelectedVariant, selectedVariantDraft, selectedVariantCaseIds, "
            <> "selectTestMatrix, Case (..), CaseLifecycle (..), AssertionPhase (..), AssertionVerdict (..), CaseResult (..), "
            <> "caseResultPassed, caseResultLabel, caseResultReason, Report (..), Seams (..), TestSuite (..), "
            <> "emptySuite, testSuiteCaseIds, testSuiteCaseCount, allCasesSelector, HarnessLifecycle, "
            <> "runHarnessForward, runHarnessRestart, runHarnessReverse, ConfigVariant (..), variantId, variantCaseIds, variantWithLifecycle, SafetyRefusal (..), "
            <> "safetyRefusalMarker, LifecycleFailure (..), lifecycleFailureMarker, conflictObservationMarker, "
            <> "unsupportedObservationMarker, refusedObservationMarker, classifyLifecycleReason, runSuiteSelection, "
            <> "ProductionStateObservation, observeProductionState, productionStateChange, "
            <> "testSafetyPreconditions, testDataRoot, selfCreatedTestDataRemoval, "
            <> "HarnessRunCleanupFailure (..), HarnessRunAborted (..), HarnessRunOwnership (..), runWithOwnedRun, runMatrix, reportCard, "
            <> "allPassed,"
        )
    ,
        ( "HostBootstrap.Harness.DataRoot"
        , "Origin (..), DataRootOwnership, dataRootOwnershipOrigin, dataRootOwnershipManaged, "
            <> "dataRootOwnershipPath, DataRootError (..), dataRootErrorMessage, acquireDataRoot, DataRootRelease "
            <> "(..), releaseDataRoot, RecoveredDataRoot (..), recoverDataRoot,"
        )
    ,
        ( "HostBootstrap.Harness.GeneratedConfig"
        , "GeneratedConfigOwnership, generatedConfigOwnershipPath, generatedConfigOwnershipDigest, "
            <> "generatedConfigOwnershipManaged, GeneratedConfigError (..), generatedConfigErrorMessage, "
            <> "acquireGeneratedConfig, GeneratedConfigRelease (..), releaseGeneratedConfig, "
            <> "RecoveredGeneratedConfig (..), recoverGeneratedConfig,"
        )
    ,
        ( "HostBootstrap.Harness.Ownership"
        , "OwnedHarnessRoot, OwnedHarnessCloseControl, withOwnedHarnessRoot, ownedHarnessConfigPath, "
            <> "acquireOwnedRunConfig, releaseOwnedRunConfig, SiblingDirectory (..), DataParent (..), testDataGeneration, protectedProjectRunOwnership, "
            <> "protectedProjectRunOwnershipWithRecovery, RecoveredResourceExecutor, protectedRunOwnership, "
            <> "harnessAuthorityStoreDirectory,"
        )
    ,
        ( "HostBootstrap.Harness.Mutation.Run"
        , "ExecutorEnv (..), Candidate (..), OpenCandidate, openCandidate, exerciseCandidate, closeCandidate, runMutation,"
        )
    ,
        ( "HostBootstrap.Harness.Evidence.Store"
        , "EvidenceStore, openEvidenceStore, evidenceStoreTag, evidenceProtectedStore, StoreFault (..), publishEntry, "
            <> "readAttempt, listAttempts, claimCase, ClaimOutcome (..), holdAttempt, attemptLiveness,"
        )
    ,
        ( "HostBootstrap.Harness.Evidence.Supervise"
        , "Dispatch (..), SuperviseFault (..), measureIdentity, superviseAttempt, reclaimDeadAttempts, loadSweepView,"
        )
    ,
        ( "HostBootstrap.Harness.Supervised"
        , "StepBounds (..), StepResult (..), runStep, allowedEnvironment, OwnedWorkspace, WorkspaceFault (..), "
            <> "openWorkspace, workspaceRoot, closeWorkspace, recoverWorkspace, freshHexId,"
        )
    ,
        ( "HostBootstrap.Recovery.Provider"
        , "runRecoveredProviderDelete, runRecoveredProviderStop,"
        )
    ,
        ( "HostBootstrap.HostTool"
        , "HostTool (..), allHostTools, toolCommandName, AbsExe, absExePath, mkAbsExe, "
            <> "hostToolProcessArguments, discover, ghcupBinCandidates, cudaCandidatePaths, newestToolkitVersions,"
        )
    ,
        ( "HostBootstrap.Identity.Install"
        , "provisionInstalledIdentity, validateInstalledIdentity, publishNoReplaceWith,"
        )
    ,
        ( "HostBootstrap.Lifecycle.Context"
        , "ValidatedLifecycleContext, LifecycleContextError (..), withValidatedLifecycleContext, "
            <> "lifecycleContextErrorMessage,"
        )
    ,
        ( "HostBootstrap.Lifecycle.Execution"
        , "StepExecution, stepExecutionHostConfig, stepExecutionPlanDigest, stepExecutionSpecDigest, "
            <> "stepExecutionConfigDigest, stepExecutionNodeIdentity, stepExecutionOperationKey, stepExecutionFrame, "
            <> "stepExecutionDependencyKeys, stepExecutionSignActivationManifest, stepExecutionPreparedGate, withStepExecutionEffectSuccessor, "
            <> "stepExecutionProjectedOperations, stepExecutionTakeProjectedGate, StepRuntime, "
            <> "ResourceCarrier, carriedResourceKeys,"
        )
    ,
        ( "HostBootstrap.Lifecycle.Mode"
        , "RunId, runIdText, ProductionMode, HarnessMode, ProjectModeLease, projectModeLeaseName, "
            <> "projectModeLeaseEpoch, ActiveProjectMode, activeProjectModeEpoch, productionActiveMode, "
            <> "harnessActiveMode, VerifiedPlanSnapshot, planSnapshotRunText, planSnapshotProjectName, "
            <> "planSnapshotStoreIdentity, planSnapshotRevision, planSnapshotSpecDigest, planSnapshotPlanDigest, "
            <> "planSnapshotConfigDigest, planSnapshotCanonicalBytes, VerifiedResourceRecordSet, recordSetDigest, "
            <> "withVerifiedResourceRecordSet, PlanSnapshotView, planSnapshotViewRevision, "
            <> "planSnapshotViewSpecDigest, planSnapshotViewPlanDigest, planSnapshotViewConfigDigest, "
            <> "planSnapshotViewCanonicalBytes, inspectPlanSnapshot, "
            <> "persistCanonicalPlanSnapshot, verifyPlanSnapshot, verifyIndexedPlanSnapshot, "
            <> "validateFreshPlanSnapshotEvidence, validateRestartedPlanSnapshotEvidence, persistAndVerifyIndexedPlanSnapshotKernel, UnboundRunLease, "
            <> "unboundRunLeaseRunText, BoundRunLease, boundRunLeaseRunText, RunIdentity, boundRunLeaseIdentity, boundRunLeaseSpecDigest, "
            <> "boundRunLeasePlanDigest, AcquisitionJournal, acquisitionJournalStableScope, "
            <> "acquisitionJournalSnapshotDigest, acquisitionJournalRunLease, acquisitionJournalBrokerGeneration, "
            <> "acquisitionJournalRecordVersion, acquisitionJournalRootVerb, withAcquisitionJournalPhase, "
            <> "withAcquisitionJournal, validateBoundRunLeaseAcquisitionJournal, LifecycleCursor, "
            <> "lifecycleCursorFrame, lifecycleCursorRecordVersion, lifecycleCursorVerb, lifecycleCursorPhase, "
            <> "lifecycleCursorMatchesCommandAuthority, validateCurrentLifecycleCursor, withLifecyclePrepareEntry, withLifecycleCursor, "
            <> "withCurrentLifecycleCursor, withExecuteLifecycleCursor, withTeardownLifecycleCursor, "
            <> "NormalActiveRecovery, normalActiveRecoveryRunText, bindRunLease, bindRunLeaseWithPlanRecovery, "
            <> "LeaseConflict, leaseConflictMessage, BoundInvocationRecovery, boundInvocationRecoveryRunText, "
            <> "boundInvocationRecoveryRevisionKind, withBoundPlanSnapshotKernel, "
            <> "withFreshExistingBoundReverseRootKernel, withResumedExistingBoundReverseRootKernel, "
            <> "terminalizeExistingBoundReverseRootKernel, recordRootReverseSessionKernel, recordRootReachSessionKernel, readRootReverseOutcomeKernel, OpenRevisionRecovery, openRevisionRecoveryRunText, "
            <> "OpenRevisionKind (..), openRevisionKind, HarnessBoundRecovery (..), "
            <> "InvocationCloseKey, mkInvocationCloseKey, invocationCloseKeyText, "
            <> "recordProductionInvocationAcknowledgment, "
            <> "readRecordedOpenRevisionKind, LifecycleProfile, lifecycleProfileName, lifecycleProfileEpoch, "
            <> "lifecycleProfileProjectName, lifecycleProfileStoreIdentity, lifecycleProfileRetainedPlanDigest, withProductionLifecycleProfile, "
            <> "withHarnessLifecycleProfile, RecoveredProductionLifecycleProfile, recoveredProductionProfileRunText, "
            <> "recoveredProductionProfileProjectName, recoveredProductionProfileStoreIdentity, "
            <> "recoveredProductionProfileRevision, recoveredProductionProfileSpecDigest, "
            <> "recoveredProductionProfilePlanDigest, recoveredProductionProfileConfigDigest, "
            <> "recoveredProductionProfileCanonicalBytes, recoveredProductionProfileEpoch, "
            <> "recoveredProductionProfileRevisionKind, withRecoveredProductionLifecycleProfile, StableMigrationKey, "
            <> "stableMigrationKeyText, ProspectivePlanSnapshot, prospectiveSnapshotKey, "
            <> "prospectiveSnapshotSpecDigest, prospectiveSnapshotPlanDigest, prospectiveSnapshotConfigDigest, "
            <> "prospectiveSnapshotCanonicalBytes, ProjectUpMigrationProfile, migrationProfileRun, "
            <> "migrationProfileOldSpecDigest, migrationProfileOldPlanDigest, migrationProfileEpoch, "
            <> "withProjectUpMigrationProfile, recoveredProjectUpCandidateDiffers, withActivatedRecoveredProductionMigration, "
            <> "withResumedProductionMigrationUp, validateProductionMigrationReverseRoute, withPreparedProductionMigrationReverse, ProductionMigrationReverseSigning, withProductionMigrationReverseSigning, settleEmptyProductionMigrationReverseKernel, settleLocalProductionMigrationReverseKernel, withProspectiveMigrationPlan, withCompletedMigrationPlan, "
            <> "CompletedMigrationRecoveryProfile, FrozenMigrationRunLease, frozenMigrationKey, "
            <> "frozenMigrationRecordSetDigest, frozenMigrationRun, withPlanMigration, withDurableFrozenMigration, "
            <> "withRecoveredMigrationPlanSnapshot, withFrozenMigrationResourceSet, RecoveredProjectFrame, "
            <> "recoveredFrameName, recoveredFrameParent, recoveredFrameAdapter, withRecoveredProjectFrames, "
            <> "withMigratedRecoveredProjectFrames, withRecoveredChildProjectionBinding, decodeRecoveryAdapterWire, isRecoveryAdapterWire, "
            <> "RecoveredResourceExecutor, RecoveredFrameTarget, RecoveredResourceRequest, "
            <> "recoveredRequestOperation, recoveredRequestRecordKey, recoveredRequestPredecessor, recoveredRequestSuccessor, "
            <> "RecoveredRunContext, withRecoveredRunBroker, recoveredRunDestroyRoot, recoveredRunSnapshot, recoveredRunId, "
            <> "withRecoveredFrameBatchBindingKernel, withRecoveredProductionFrameBatchBindingKernel, withVerifiedRecoveredFrameWorkKernel, RecoveredChildMaterial, withRecoveredChildMaterialKernel, withRecoveredProductionChildMaterialKernel, recoveredChildMaterialParts, "
            <> "RecoveredResourceRelease, RecoveredForestSettled, recoveredForestFrameOrder, recoveredForestOwnedCount, recoveredForestReleasedCount, "
            <> "recoveredForestPlanDigest, driveRecoveredForest, settleAbandonedHarnessResources, runLocalRecoveredRootReleaseKernel, withRecoveredFrameTarget, recoveredFrameTargetName, recordRecoveredResourceReleased, "
            <> "withRehydratedSnapshotResourceSet, withRehydratedAbandonedHarnessResourceSet, verifyAbandonedHarnessRunHasNoResourcesAcquired, verifyAbandonedHarnessSessionsClosed, recoveredDestroySettledClosure, foldRecoveredFrameResources, "
            <> "cancelIncompletePlanMigrationForTeardown, PlanMigrationBarrier, migrationBarrierKey, "
            <> "migrationBarrierOldPlanDigest, migrationBarrierNewPlanDigest, migrationBarrierRecordSetDigest, "
            <> "commitMigrationActivation, activateMigratedPlan, activateMigratedPlanConfigless, "
            <> "withCompletedMigrationRecovery, ProductionRoot, productionRootAuthority, productionRootModeLease, "
            <> "productionRootUnboundLease, withProductionRoot, HarnessRoot, harnessRootAuthority, "
            <> "harnessRootHarnessAuthority, harnessRootRunId, harnessRootModeLease, harnessRootUnboundLease, "
            <> "withHarnessRoot, withFreshHarnessDestroyInvocation, "
            <> "withFreshHarnessInvocationFrom, HarnessPreconditions, harnessPreconditions, "
            <> "HarnessPreconditionFailure (..), ProductionInvocationCompleted, "
            <> "productionInvocationCompletedRun, completeProductionInvocation, ProductionInvocationClose (..), "
            <> "ProductionInvocationClosed, productionInvocationClosedRun, closeCompletedProductionInvocation, "
            <> "HarnessCloseOrigin (..), HarnessCloseRoot, currentHarnessCloseRoot, harnessCloseRootRun, "
            <> "harnessCloseRootOrigin, HarnessCloseAuthorization, harnessCloseEpoch, harnessCloseRun, "
            <> "harnessCloseOrigin, authorizeHarnessClose, resumeHarnessClose, ClosedHarnessProject, "
            <> "closedHarnessProjectRun, finalizeHarnessClose, ProjectClosureEvidence, projectClosureEvidenceKind, "
            <> "verifyNoProjectResourcesAcquired, verifyBoundRunHasNoProjectResourcesAcquired, "
            <> "destroySettledClosure, verifyUnboundLeaseHasNoEffects, VerifiedUnboundLeaseHasNoEffects, "
            <> "ProductionClosureAuthorization, authorizeProductionDestroy, authorizeProductionPreEffect, "
            <> "releaseProductionMode, closeHarnessRun, VerifiedIncompleteRunLease, incompleteRunLeaseRunText, "
            <> "incompleteRunLeaseKind, IncompleteLeaseKind (..), ClosedAbandonedHarnessRuns, "
            <> "closedAbandonedHarnessRunsCount, recoverAbandonedHarnessRuns, AbandonedHarnessRun, "
            <> "abandonedHarnessRunId, abandonedHarnessSnapshot, abandonedHarnessBoundLease, "
            <> "abandonedHarnessModeLease, abandonedHarnessDestroyRoot, abandonedHarnessRecovery, "
            <> "abandonedHarnessCloseRoot, abandonedHarnessBroker, "
            <> "abandonedHarnessAdmission, "
            <> "withAbandonedHarnessRun, withAbandonedHarnessRecoveryBroker, ModeError (..), modeErrorMessage, LifecycleError, lifecycleErrorMessage,"
        )
    ,
        ( "HostBootstrap.Lifecycle.Prepared"
        , "PreparedGate, preparedGatePlan, preparedGateOperation, preparedGateSession, preparedGateFence, "
            <> "preparedGateAttempt, preparedGateJournalVersion, preparedGateFields, preparedGateCommitment, "
            <> "encodeFields, decodeFields,"
        )
    ,
        ( "HostBootstrap.Lifecycle.Session"
        , "AcquisitionBindingCoordinates (..), AcquisitionJournal, acquisitionJournalStableScope, acquisitionJournalSnapshotDigest, "
            <> "acquisitionJournalMigratedRevision, acquisitionJournalRunLease, acquisitionJournalBrokerGeneration, acquisitionJournalRecordVersion, "
            <> "acquisitionJournalRootVerb, validateAcquisitionJournalBindingKernel, withAcquisitionJournalPhase, "
            <> "openAcquisitionJournalKernel, openMigratedAcquisitionJournalKernel, LifecycleCursor, lifecycleCursorFrame, "
            <> "lifecycleCursorRecordVersion, lifecycleCursorVerb, lifecycleCursorPhase, "
            <> "lifecycleCursorMatchesCommandAuthority, validateCurrentLifecycleCursor, withLifecyclePrepareEntry, withLifecycleTeardownPrepareEntry, "
            <> "withReverseRootSourceRecordsKernel, withReverseRootTargetLifecycleCursorKernel, withLifecycleCursor, "
            <> "withCurrentLifecycleCursor, withExecuteLifecycleCursor, withTeardownLifecycleCursor, "
            <> "reserveCurrentLifecycleCommandKernel, ProjectJournalState (..), ProjectPermit, ClosingProjectPermit, "
            <> "ClosedProjectPermit, projectPermitVersion, openProjectJournal, readProjectJournalState, "
            <> "beginClosingProject, VerifiedClosingProject, beginClosingAfterSessionsKernel, verifyClosingProjectEpochKernel, settleHarnessClosingJournalKernel, recordClosedProject, productionProjectCloseTargetKernel, "
            <> "reopenClosedProductionJournalKernel, reopenClosedHarnessJournalKernel, VerifiedAllSessionsClosed, allSessionsClosedCount, "
            <> "allSessionsClosedPlanDigest, verifyAllSessionsClosed, verifySourceSessionGenerations, SessionId, sessionIdText, OperationSession, "
            <> "operationSessionId, operationSessionMatchesPlan, openOperationSession, closeOperationSession, rootedFrameSessionKeyKernel, "
            <> "rootedDirectFrameSessionKeyKernel, MigrationFrameAttempt, migrationFrameAttemptNumber, readMigrationFrameAttemptKernel, advanceMigrationFrameAttemptKernel, "
            <> "openRootedFrameSessionRecordKernel, attachRootedFrameSessionRecordKernel, "
            <> "cancelOpenedRootedFrameSessionRecordKernel, rootedSettlementKeyKernel, rootedSettlementKeysKernel, "
            <> "publishRootedSettlementRowKernel, FencePhase (..), FenceEpoch, fenceEpochWord, establishInitialFence, "
            <> "rotateFence, currentFence, IntentOrigin (NoHistory), readReleasedIntentOrigin, registerOperationIntent, PreparedGate, "
            <> "preparedGatePlan, preparedGateOperation, preparedGateFence, preparedGateAttempt, "
            <> "preparedGateJournalVersion, withPreparedGate, withPreparedGateForEffect, withPreparedGateSuccessorForEffect, withStepPreparedGate, OperationAdvance, "
            <> "acknowledgeOutcome, recordRootOperationOutcome, readRootOperationOutcome, publishLegacyRootReleaseKernel, validatePreparedGateForSettlementKernel, withOperationAdvance, OperationDisposition (..), classifyRecordedPhase, isOutcomeUnknownPhase, "
            <> "RecoveredSessions, recoveredSessionCount, recoveredContinuableCount, recoverAbandonedSessions, "
            <> "OldPermitsFenced, oldPermitsFencedPlanDigest, oldPermitsFencedFrom, oldPermitsFencedTo, "
            <> "oldPermitsFencedOperations, oldPermitsFencedMembers, fenceOldPermits, ManifestSession, manifestSessionId, "
            <> "manifestSessionIsOpen, manifestSessionGeneration, manifestSessionOperations, VerifiedSessionManifest, manifestPlanDigest, "
            <> "manifestSessions, manifestOperationCount, verifySessionManifest, RecoveredSessionGenerations, withVerifiedRecoveredSessionGenerationsKernel, publishRecoveredSessionGenerationsKernel, verifyNoUnknownSessionOperations, UnresolvedOperation, unresolvedOperationFields, unresolvedOperationAttempt, findUnresolvedSessionOperations, describeUnresolvedRefusal, RecoveryVerdict (..), recordRecoveryObservation, reconcileAbandonedRootedReleaseKernel, prepareMigrationRootReleaseKernel, readManifestOperationPhase, readAbandonedRootedReleaseCoordinatesKernel, readLegacyRootedTerminalAttemptKernel, readCommittedResourceDispositions, readPotentialResourceAcquisitions, sourceSessionCommitment, sourceSessionCommitmentFromManifestKernel, RecoveredOperation (..), "
            <> "InterpretedRecovery, interpretedRecoveryPlanDigest, interpretedRecoverySessions, "
            <> "interpretedRecoveryOperations, interpretRecordedSessions, RehydratedResourceSet, "
            <> "RehydratedResourceHandle, RehydratedOwnershipReceipt, RehydratedReleasedTombstone, "
            <> "withRehydratedResourceSet, foldRehydratedResourceSet, CurrentBrokerSessionAdmission, "
            <> "admissionPlanDigest, admissionBrokerGeneration, admissionSessionCount, admissionOperationCount, "
            <> "admitCurrentBroker, LifecycleError, lifecycleErrorMessage, SessionError (..), sessionErrorMessage,"
        )
    ,
        ( "HostBootstrap.Lift"
        , "IncusVM (..), LimaVM (..), Wsl2VM (..), LiftLayer (..), ContainerPlacement (..), ContainerLift (..), "
            <> "ConfigDelivery (..), LiftContext, liftLayers, liftVMStack, VMStack, emptyVMStack, vmContext, liftContextFromLayers, terminalContainer, mapTerminalContainer, localContext, inVM, inLimaVM, inWsl2VM, inContainer, "
            <> "canonicalHostMount, VMPlacement (..), foldPlacement, lifecyclePlacement, execVMArgsAt, shellVMArgsAt, wslExecArgsAt, execVMArgs, shellVMArgs, wslExecArgs, SelfRef, LocalSelfPath (..), InVMSelfPath "
            <> "(..), mkSelfRef, currentSelfRef, selfRefInVMPath, LiftDispatch (..), LiftLeaf (..), foldLeaf, "
            <> "foldLeafCommand, liftContextFrame, selfCommand, foldLift, containerRunArgs, containerCreateArgs, containerExecArgs, configDeliveryTar, "
            <> "liftStdin, liftLeaf, liftLeafWithStdin, liftLeafWithStdinWith, liftSubcommand, liftSubcommandWithStdin, runSelf, "
            <> "runSelfWithStdin, shellQuoteArgs, reachLeaf, blobUploadSessionLeaf, blobUploadPatchLeaf, "
            <> "blobUploadFinishLeaf, blobHeadLeaf, lifecycleProcessLeaf,"
        )
    ,
        ( "HostBootstrap.Lift.Context"
        , "IncusVM (..), LimaVM (..), Wsl2VM (..), LiftLayer (..), ContainerPlacement (..), ContainerLift (..), "
            <> "ConfigDelivery (..), LiftContext, liftLayers, liftVMStack, VMStack, emptyVMStack, vmContext, liftContextFromLayers, "
            <> "terminalContainer, mapTerminalContainer, localContext, inVM, inLimaVM, inWsl2VM, inContainer, "
            <> "canonicalHostMount, VMPlacement (..), foldPlacement, lifecyclePlacement, execVMArgsAt, shellVMArgsAt, wslExecArgsAt, execVMArgs, shellVMArgs, wslExecArgs,"
        )
    ,
        ( "HostBootstrap.Network"
        , "NetworkScope (..), ScopeName (..), scopeNameOf, Endpoint, endpointAuthority, endpointScope, "
            <> "clusterOnlyEndpoint, NetworkClient, clientScope, networkClientForEndpoint, hostLocalClient, vmLocalClient, clusterOnlyClient, "
            <> "Reachability (..), reachabilityClientScope, reachabilityEndpointScope, reachableFrom, decideReachability, Port, mkPort, "
            <> "portNumber, Exposure, exposureEndpoint, exposurePort, exposureService, exposureRuntimeIdentity, "
            <> "RelayIdentity (..), ClusterGeneration (..), OwnershipOperation (..), RuntimeIdentity (..), "
            <> "resolvedLocalExposure, clusterServiceExposure, NetworkError (..),"
        )
    ,
        ( "HostBootstrap.Ownership.Clause"
        , "OwnedTargetPath, Entered, Recorded, Bound, Releasable, enteredEvidence, recordedEvidence, "
            <> "boundEvidence, releasableEvidence,"
        )
    ,
        ( "HostBootstrap.Ownership.Object"
        , "storeFault, ObjectIdentity, mkObjectIdentity, mkKernelObjectIdentity, objectIdentityBytes, "
            <> "objectIdentityText, parseObjectIdentityHex, Payload, mkPayload, payloadBytes, PayloadDigest, "
            <> "payloadDigest, payloadDigestText, parsePayloadDigestHex, OwnerClaim, mkOwnerClaim, "
            <> "ownerClaimText, parseOwnerClaimHex, ObjectKind (..), objectKindIsDirectory, Origin (..), "
            <> "originIdentity, OriginRecord, originRecord, originRecordKind, originRecordOrigin, "
            <> "originRecordBinding, bindOriginRecord, renderOriginRecord, parseOriginRecord, "
            <> "ownershipRecordVersion, OwnershipFault (..), ConflictReport (..), ownershipFault, ownershipFaultMessage,"
        )
    ,
        ( "HostBootstrap.Ownership.Posix"
        , "posixOwnershipRow, posixOwnershipCapabilities, posixOwnershipSupported, posixObserveOwnershipManifest, posixObserveOwnershipManifestAt, posixReleaseManifestEntry,"
        )
    ,
        ( "HostBootstrap.Ownership.Primitive"
        , "OwnershipPrimitive (..), OwnershipRow, ownershipRow, withOwnershipRow, readWholeObject, OwnershipCapabilities (..), "
            <> "OwnershipClause (..), clauseRefusal, enterOwnedObject, StoredOriginRecord, reenterStoredOwnedObject, recordOwnedOrigin, "
            <> "createOwnedDirectory, publishOwnedFile, bindOwnedIdentity, reobserveOwnedIdentity, withReobservedIdentity, "
            <> "releaseOwnedObject, resumeOwnedRemoval, enterReportedObject, reenterStoredReportedObject, recordReportedOrigin, bindReportedIdentity, "
            <> "reobserveReportedIdentity, releaseReportedObject, resumeReportedRemoval,"
        )
    ,
        ( "HostBootstrap.Ownership.Row"
        , "ownershipRowForHost, hostOwnershipSupported, observeOwnershipManifestForHost,"
        )
    ,
        ( "HostBootstrap.Ownership.Shipped"
        , "ShippedAuthorityPath, mkShippedAuthorityPath, shippedAuthorityPath, "
            <> "ShippedTargetPath, mkShippedTargetPath, shippedTargetPath, "
            <> "ShippedLinkTargetPath, mkShippedLinkTargetPath, shippedLinkTargetPath, ShippedOwnership, mkShippedOwnership, "
            <> "shippedAuthority, shippedRecord, shippedTarget, shippedAct, ShippedAct (..), encodeShippedOwnership, decodeShippedOwnership, "
            <> "ShippedOutcome (..), encodeShippedOutcome, decodeShippedOutcome, ShippedFailure (..), classifyShippedOutcome, shipOwnedTransaction, "
            <> "interpretShippedOwnership, runShippedOwnership, ShippedDirectoryLease, withShippedDirectoryLease, withExistingShippedDirectoryLease, useShippedDirectoryLease,"
        )
    ,
        ( "HostBootstrap.Ownership.Tape"
        , "RecordSubject (..), RecordTape, recordTape, StoredOriginRecord, storedOriginRecord, storedRecordVersion, "
            <> "readStoredRecordUnder, publishFreshRecord, publishBoundRecord, forgetRecord, forgetRecordAtVersion, "
            <> "readRecordUnder, readVersionedRecordUnder, readRawRecordUnder, publishAbsentRawRecord, replaceRawRecordAtVersion, forgetRawRecordAtVersion, OwnershipCarrier (..), carryClause, carryClauseFault,"
        )
    ,
        ( "HostBootstrap.Ownership.Windows"
        , "windowsOwnershipRow, windowsOwnershipCapabilities, windowsOwnershipSupported, windowsIdentityFilesystem,"
        )
    ,
        ( "HostBootstrap.ProjectPlan"
        , "PlanDraft, ProjectPlan, PlannedStep, OperationKey, operationKeyText, PlannedResource, "
            <> "ProviderResource, DurableShareResource, DurableAliasResource, DockerResource, ObjectStoreResource, "
            <> "RegistryResource, ClusterResource, ChartWorkloadResource, PlannedResourceKind (..), PlannedEdge, "
            <> "DerivedTopology, StablePlanSnapshot, PlanError (..), planDraftsFromValidatedBuilder, forward, withProjectPlanPreview, "
            <> "plannedStepLabel, plannedStepFrameId, plannedStepFrameLabel, plannedStepOperationKey, "
            <> "plannedStepDependencyOperations, plannedStepProjectedOperationKeys, plannedStepIdentity, "
            <> "plannedStepRunsAfterHandoff, plannedStepReversePolicy, plannedStepReverseRun, "
            <> "PlannedStepObservation, plannedStepObservationSucceeded, plannedStepObservationDetail, "
            <> "runPlannedStep, plannedResourceKey, plannedResourceFrame, "
            <> "plannedEdgeTargetKey, plannedEdgeDependencyKey, withPlannedResourceOfKind, "
            <> "withChartWorkloadResource, chartWorkloadResourceKey, chartWorkloadResourceFrame, "
            <> "chartWorkloadActivationFrame, chartWorkloadReverseIdentity, withPlannedEdge, "
            <> "withProviderGuestAliasProjection, withPlannedStepResourceOfKind, "
            <> "withPlannedStepGuestAliasProjection, topology, topologyFrameOrder, topologyParentEdges, "
            <> "topologyDescentEdges, topologyContainsFrame, topologyFrameLabel, topologyParentFrame, "
            <> "topologyDescentFrom, projectPlanProfileName, projectPlanProjectName, renderSnapshot, "
            <> "stablePlanSnapshotFormatVersion, stablePlanSnapshotRoot, stablePlanSnapshotSpecDigest, "
            <> "stablePlanSnapshotConfigDigest, stablePlanSnapshotBytes, stablePlanSnapshotDigest,"
        )
    ,
        ( "HostBootstrap.ProjectPlan.Construct"
        , "FinalizedProjectSpec, withFinalizedProjectSpec, withHarnessFinalizedProjectSpec, "
            <> "withFinalizedProjectSpecParts, finalizedProjectCodec, finalizedProjectServices, projectPlanStepPlan, "
            <> "projectPlanDrafts, withProjectPlan, ChildPlanAuthority, childPlanAuthorityBinding, "
            <> "withChildProjectPlan, withRecoveredProductionProjectPlanInputs, withRecoveredProductionProjectPlan,"
        )
    ,
        ( "HostBootstrap.ProjectPlan.Frame"
        , "CurrentFrame, ProjectFrame, ValidatedContext, FrameError (..), withCurrentFrame, currentFrameId, "
            <> "projectFrameId, validatedContextValue,"
        )
    ,
        ( "HostBootstrap.ProjectPlan.Snapshot"
        , "PlanDigestBinding, BoundPlanSnapshot, boundPlanSnapshotBytes, SnapshotError (..), "
            <> "withPlanDigestBinding, withFreshBoundPlanSnapshot, withPersistedPlanSnapshot, "
            <> "withRestartedBoundPlanSnapshot, withBoundPlanSnapshot, withReauthorizedBoundPlanSnapshotKernel,"
        )
    ,
        ( "HostBootstrap.Readiness"
        , "Micros, microsValue, seconds, PollPolicy, PollPolicyError (..), mkPollPolicy, withAttempts, "
            <> "pollAttempts, pollDelay, pollSchedule, rolloutPoll, pushPoll, reachPoll, vmBootPoll, networkPoll, "
            <> "dockerPoll, nodePoll, ProbeResult (..), ProbeConflict (..), ProbeFailure (..), PollError (..), "
            <> "renderPollError, Decision (..), pollStep, pollUntilReady, pollUntilReadyWith, ObservedReady, "
            <> "awaitObservedReady, awaitObservedReadyWith, BackendProbeKey (..), ProviderResponding, ProviderNetworkReady, DurableShareReady, DockerDaemonReady, ObjectStoreRolloutReady, RegistryReady, ClusterApiReady, GpuPluginReady, "
            <> "BackendReady (..), ProbeVersionError (..), Probe, withPlanProbe, Ready, readyGeneration, readyPhaseVersion, "
            <> "readyObservationVersion, planDependencyProbe, awaitManagedPlanReady, awaitPlanReady, awaitPlanReadyWith,"
        )
    ,
        ( "HostBootstrap.Reconcile"
        , "CanonicalPlanSnapshot, canonicalPlanSnapshotFormatVersion, canonicalPlanSnapshotRoot, "
            <> "canonicalPlanSnapshotSpecDigest, canonicalPlanSnapshotConfigDigest, canonicalPlanSnapshotBytes, "
            <> "canonicalPlanSnapshotDigest, stepExecutionFor, ResourcePhaseName, carryManagedResourceSettlement, "
            <> "carryManagedResourcePhaseSettlement, carryReleasedResourceSettlement, withCarriedManagedResource, "
            <> "withCarriedManagedResourceOfKind, withCarriedManagedResourceReceipt, Unclassified, Managed, "
            <> "Unmanaged, Observed, Provisioned, ReadyPhase, Staged, Built, Running, Stopped, Destroyed, "
            <> "ResourceHandle, resourceHandleKey, resourceHandleGeneration, resourceHandleObservationVersion, "
            <> "PlannedResource, ProviderResource, DurableShareResource, DurableAliasResource, DockerResource, "
            <> "ObjectStoreResource, RegistryResource, ClusterResource, PlannedResourceKind (..), plannedResourceKey, "
            <> "plannedResourceFrame, plannedResourcePlanDigest, PlannedEdge, withNodeResourceOfKind, "
            <> "withNodeGuestAliasProjection, withNodeObservedResource, withNodeChartWorkloadResource, "
            <> "plannedNodeOperation, plannedNodePhaseOperation, withObservedPlannedResource, "
            <> "withObservedProjectResource, withPreparedChartWorkloadOperation, withPreparedStepChartWorkloadOperation, withPreparedRegistryDeployment, withPreparedDockerDaemon, OwnershipReceipt, "
            <> "ownershipReceiptOperationKey, validateOwnershipReceipt, rebindOwnershipReceipt, "
            <> "withPlannedReboundManagedResourceEvidence, freshManagedResourcePhase, "
            <> "VerifiedResourceRecordBundle, resourceRecordKey, renderResourceRecordBundle, "
            <> "verifyResourceRecordBundle, verifyProjectChartResourceRecordBundle, "
            <> "withVerifiedResourceRecordBundle, ReconcileError (..), ConflictDetail (..), SafetyDetail (..), "
            <> "UnsupportedDetail (..), FailureDetail (..), RecoveryDisposition (..), ChangedKind (..), ChangeView "
            <> "(..), ForeignObservation (..), VerifiedForeignOrigin, withVerifiedForeignOrigin, AdoptionAuthority, "
            <> "withAdoptionAuthority, completeAdoption, BackendReconcileObservation (..), OperationDescriptor, "
            <> "plannedOperation, plannedAdoptionOperation, plannedProjectOperation, plannedProjectPhaseOperation, plannedGuestAliasOperation, "
            <> "operationDescriptorDependencies, operationEffectCoordinates, pendingReconcileEffects, withStepExecutionOperationEffect, DependencyProbe, DependencySnapshot, "
            <> "emptyDependencySnapshot, withDependencySnapshotEntry, "
            <> "PreparedOperation, PreparedPreconditions, withPreparedOperation, withPreparedZeroDependencyOperation, PreparedProviderStart, "
            <> "withPreparedProviderStart, withPreparedProviderStartParts, completePreparedProviderStart, "
            <> "ReconcileResult, completeReconcile, withReconcileResult, PersistedJournalPhase (..), "
            <> "PersistedJournalRecord (..), legalJournalTransition, advancePersistedJournalRecord, "
            <> "VerifiedJournalRecord, verifyPersistedJournalRecord, verifyChartPersistedJournalRecord, PriorCommitProof, withPriorCommitProof, "
            <> "completePreparedUnchanged, PhaseTransition, planMarkReady, planStage, planBuild, planProviderBoot, "
            <> "planRun, planStop, planRestart, planDestroy, planProviderForceDestroy, withStepExecutionPhaseSuccessor, PreparedPhaseTransition, "
            <> "withPreparedPhaseTransition, withPreparedZeroDependencyPhaseTransition, preparedPhaseTransitionHandle, completePreparedPhaseTransition, "
            <> "VerifiedAtPhase, PhaseAdvance, withPhaseAdvance,"
        )
    ,
        ( "HostBootstrap.Registry.Deployment"
        , "RegistryDeploymentObservation (..), registryDeploymentStatusJsonPath, parseRegistryDeploymentObservation, "
            <> "registryDeploymentNotFound, registryDeploymentGeneration, settleRegistryDeployment, registryServingReport,"
        )
    ,
        ( "HostBootstrap.DockerDaemon"
        , "DockerDaemonObservation (..), dockerDaemonResourceAdapter, dockerDaemonServiceArgs, parseDockerDaemonObservation, settleDockerDaemon, dockerDaemonReport,"
        )
    ,
        ( "HostBootstrap.RegistryPlan"
        , "RegistryPlan, registryPlanClient, registryPlanExposure, registryPlanEndpoint, registryPlanStore, "
            <> "registryPlanDelivery, registryPlanRevision, hostServedRegistryPlan, inClusterRegistryPlan, "
            <> "BlobDelivery, blobDeliveryStrategy, DeliveryStrategy (..), proxyThroughRegistry, redirectToStore, "
            <> "renderStorageRedirect, renderStorageStoreEndpoint, BlobRouteObservation, observedProbe, observedService, observedPort, observedRuntimeIdentity, "
            <> "observedStatus, observedRedirect, observedRevision, blobRouteObservation, clusterBlobRouteObservation, "
            <> "BlobProbe (..), ReadyBlobRoute, "
            <> "readyBlobRouteRevision, readyBlobRouteFor, settleBlobRoute, RegistryPlanError (..),"
        )
    ,
        ( "HostBootstrap.RoleLifecycle"
        , "RolePhase (..), rolePhases, PrereqPhase, "
            <> "RoleCursor, RoleResourceRequest, mkRoleResourceRequest, roleResourceName, "
            <> "roleResourceExclusive, RolePlanDraft, rolePlanDraft, rolePlanDraftDigest, VerifiedRolePlanDraft, "
            <> "verifyRolePlanDraft, RoleEffect (..), roleEffectName, parseRoleEffect, roleEffectExclusive, roleLivenessName, "
            <> "LeaseRequirement (..), EffectName (..), effectNameOf, DeclaredEffects (..), declaredEffectList, "
            <> "HasEffect, EffectAuthorization, authorizedEffects, "
            <> "authorizeServiceEffects, authorizationLeaseRequirement, ReservedRoleAdmission, reservedRoleAdmissionKey, RoleAdmissionOutcome (..), "
            <> "withRoleLifecycleAdmission, RolePlan, rolePlanFrame, rolePlanRevision, rolePlanInstance, RoleReceiptRecord (..), roleReceiptSet, roleFenceGeneration, settleRoleReceipts, "
            <> "rolePlanResourceNames, RolePlanDigestBinding, rolePlanDigestBindingPlanDigest, "
            <> "rolePlanDigestBindingRolePlanDigest, VerifiedServicePlacement, placementService, "
            <> "placementPermittedEffects, placementLeaseRequirement, withRuntimeRolePlanForRequest, "
            <> "resumeRuntimeRolePlanOpenForRequest, "
            <> "RoleEngine (..), RolePrereqOutcome (..), RoleAcquireOutcome (..), RoleProbeOutcome (..), "
            <> "RoleServeOutcome (..), RoleReleaseOutcome (..), ReadyRoleHandles, readyRoleHandleNames, "
            <> "VerifiedNoRoleResources, RoleExitReport (..), roleExitReportOk, renderRoleExitReport, "
            <> "runRoleLifecycle, RoleLifecycleError (..), roleLifecycleErrorMessage,"
        )
    ,
        ( "HostBootstrap.Service"
        , "ServiceId, serviceId, serviceIdText, ServiceDefinition, ProgramServiceHandler, "
            <> "ServiceResourceBackend (..), serviceProgramDefinition, serviceProgramBuilderDefinition, serviceDeclaredEffects, ServiceRegistry, "
            <> "ServiceRegistryError (..), emptyServiceRegistry, singletonServiceRegistry, serviceRegistry, "
            <> "mergeServiceRegistries, serviceVariantNames, FinalizedServiceRegistry, withFinalizedServiceRegistry, "
            <> "finalizedServiceVariantNames, serviceRoleSchemaFamilies, withSelectedServiceProgram, "
            <> "withDecodedServiceProgram, ServiceActivationRevision, serviceActivationRevision, "
            <> "serviceActivationRevisionPath, ServiceActivationError (..), serviceActivationErrorMessage, "
            <> "installServiceActivationRevision, installRelayedServiceActivationRevision, "
            <> "withInstalledServiceActivation, ServiceRuntimeError (..), serviceRuntimeErrorMessage, "
            <> "runInstalledServiceProgram,"
        )
    ,
        ( "HostBootstrap.Substrate"
        , "SubstrateName (..), Arch (..), Substrate (..), renderSubstrateName, renderArch, HostFrame (..), "
            <> "allHostFrames, substrateFrame, renderHostFrame, isAppleSilicon, isLinux, isWindows, hasGpu, "
            <> "parseDockerArch, parseSubstrateName, classify, detect, detectHere, substrateEnvVar, archEnvVar, "
            <> "parseStatedHost, nvidiaMarkerPaths, nvidiaDeviceMarker, hasNvidiaGpu, NvidiaProbePlan (..), "
            <> "nvidiaProbePlan, nvidiaProbeAnswer, nvidiaMarkerPathsFor,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider"
        , "ProviderKind (..), providerKindForSubstrate, providerTopologyKind, module "
            <> "HostBootstrap.Effect.Vocabulary, Membership (..), ExistsProbe (..), WaitProbe (..), FileTransfer "
            <> "(..), StagedFile (..), ShareReconcile (..), HostPathShare (..), VMHandles (..), SubstrateProvider, "
            <> "providerVmId, providerKind, providerLiftContext, providerExistsProbe, providerWaitProbe, "
            <> "providerFileTransfer, selectProviderKind, selectSubstrateProvider, ProviderOperation (..), "
            <> "ProviderError (..), ProviderObservation (..), GuestProviderDiscovery (..), DirectProviderDiscovery "
            <> "(..), ProviderDiscovery (..), ProviderProbeRequest, ProviderProbeRequestView (..), DirectProbe (..), "
            <> "RawProviderOutcome (..), providerProbeRequestView, classifyProviderProbe, providerConflictMarker, validConflictToken, ProviderCapability, "
            <> "discoverProvider, providerCapabilityKind, providerCapabilityDiscovery, providerCapabilityGeneration, "
            <> "providerCapabilityLiftContext, RebootReadyPlan (..), ProviderWallDimension (..), "
            <> "ProviderWallDecision (..), ProviderProvisionPlan (..), planProviderProvision, planProviderRebootReady, planProviderStop, planProviderDelete, "
            <> "planProviderShare, foldExistsProbe, foldWaitProbe, membersOf, "
            <> "shareReconcileEffects, stageFileEffects, vmShellArgs, windowsPathToWslMount,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Alias"
        , "GuestAliasSpec, mkGuestAliasSpec, guestAliasPath, guestAliasTarget, guestAliasLinkTarget, guestAliasOwnershipTransaction, shippedAliasFailureRecovery, "
            <> "PreparedGuestAliasCall, guestAliasCallDigest, withPreparedGuestAliasCall, AliasCallObservation, AliasCallResult, "
            <> "AliasCallResultView (..), aliasCallResultView, ManagedGuestAliasHandle, managedGuestAliasKey, "
            <> "managedGuestAliasGeneration, managedGuestAliasObservationVersion, managedGuestAliasOperationKey, GuestAliasCallSettlement, "
            <> "withGuestAliasCallSettlement, settlePreparedGuestAliasCall, StrongAliasBackend, "
            <> "discoverStrongAliasBackend, runPreparedGuestAliasCall, PreparedGuestAliasRelease, "
            <> "withPreparedGuestAliasRelease, runPreparedGuestAliasRelease, RootedAliasObservation, observeRootedAlias, recheckRootedAlias, GuestAliasSettlement (..), "
            <> "reconcileNodeGuestAlias,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Backend"
        , "ProviderBackendSpec, mkIncusBackendSpec, mkLimaBackendSpec, mkWsl2BackendSpec, "
            <> "mkDirectHostBackendSpec, DirectRootObservation (..), observeDirectRoot, directRootCanonicalFact, admitDirectRoot, "
            <> "directEgressCommand, RawProviderOutcome (..), classifyProviderProvisionCall, "
            <> "classifyProviderReadyCall, classifyProviderStopCall, classifyProviderShareCall, "
            <> "classifyProviderDeleteCall, guestOutcome, StrongProviderBackend, discoverStrongProviderBackend, withResolvedProviderBinding, "
            <> "providerBackendBinding, RootedProviderObservation, observeRootedProvider, recheckRootedProvider, "
            <> "RootedShareObservation, observeRootedShare, observePlannedRootShare, RootedAliasTarget, rootedAliasTarget, rootedAliasTargetIdentity, rootedAliasTargetContext, rootedAliasTargetPaths, checkRootedAliasTargetRecords, RootedDockerObservation, observeRootedDocker, recheckRootedDocker, recheckRootedShare, "
            <> "runProviderProvisionCall, runWsl2ProviderProvisionCall, runProviderReadyCall, RunningProviderDependency, "
            <> "withRunningProviderDependency, runningProviderDependencyProbe, registerRunningProviderDependencyPackage, "
            <> "registerProviderShareDependencyPackage, withProviderShareDependency, providerShareDependencyProbe, runProviderStopCall, runProviderShareCall, "
            <> "runProviderDeleteCall, runRetainedProviderStop, runRetainedProviderReady, runRetainedProviderDelete, RetainedProviderGeneration (..), runRetainedGenerationProviderStop, runRetainedGenerationProviderDelete, runRetainedWsl2ProviderReach, runRetainedWsl2ProviderStop, runRetainedWsl2ProviderDelete, rootedProviderBackendSpec, "
            <> "withProviderBoundExec,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.GuestVm"
        , "OwnedGuestVm (..), ownedGuestVmClaim, ownedGuestVmNamespace, ownedGuestVmRecordDirectory, "
            <> "ownedGuestVmInstallLocation, provisionOwnedGuestVm, provisionOwnedWsl2GuestVm, reachOwnedWsl2GuestVm, stopOwnedWsl2GuestVm, deleteOwnedWsl2GuestVm, observeOwnedGuestVm, readyOwnedGuestVm, probeRunningOwnedGuestVm, execInOwnedGuestVm, probeExistingRunningOwnedGuestVm, execInExistingOwnedGuestVm, observeExistingOwnedGuestShare, observeGuestShareFact, classifyDrvFsCorrespondence,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Ownership"
        , "OwnedProviderInstance (..), ownedInstanceClaim, ownedInstanceRecordKey, OwnedProviderShare (..), "
            <> "ownedShareRecordKey, ProviderProvisionOutcome (..), ProviderReadyOutcome (..), ProviderStopOutcome "
            <> "(..), ProviderDeleteOutcome (..), ProviderShareOutcome (..), ProviderOwnershipFault (..), "
            <> "providerOwnershipFaultMessage, provisionOwnedInstance, readyOwnedInstance, probeRunningOwnedInstance, stopOwnedInstance, "
            <> "deleteOwnedInstance, deleteRetainedOwnedInstance, deleteRecoveredOwnedInstance, stopRecoveredOwnedInstance, attachOwnedShare, execInOwnedInstance, "
            <> "observeOwnedInstanceOrigin, observeOwnedShare,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Reconcile"
        , "ProviderBackendBinding, ManagedProviderHandle, managedProviderKey, managedProviderGeneration, "
            <> "managedProviderObservationVersion, PreparedProviderBinding, preparedProviderBindingOwner, "
            <> "preparedProviderBindingPlanDigest, preparedProviderBindingResourceKey, "
            <> "preparedProviderBindingGeneration, preparedProviderBindingOperationKey, "
            <> "preparedProviderBindingCallDigest, ProviderProvisionCallResult, PreparedProviderProvision, "
            <> "providerProvisionCallDigest, withPreparedProviderProvision, preparedProviderProvisionBinding, preparedProviderProvisionHandle, withPreparedProviderProvisionParts, "
            <> "ProviderProvisionSettlement, withProviderProvisionSettlement, settleProviderProvision, "
            <> "ProviderShareSpec, mkProviderShareSpec, providerShareHostPath, providerShareGuestPath, providerShareCallDigest, "
            <> "ManagedProviderShareHandle, managedProviderShareKey, managedProviderShareGeneration, "
            <> "managedProviderShareObservationVersion, managedProviderShareCallDigest, ProviderShareCallResult, PreparedProviderShare, "
            <> "withPreparedProviderShare, preparedProviderShareBinding, preparedProviderShareSpec, "
            <> "preparedProviderShareHandle, ProviderShareSettlement, withProviderShareSettlement, "
            <> "settleProviderShare, carryProviderShareSettlement, ProviderStartable, "
            <> "providerStartableAfterProvision, providerStartableAfterStop, ProviderReadyCallResult, "
            <> "PreparedProviderReady, providerBootCallDigest, describeProviderReadyEffect, withPreparedProviderReady, withPreparedProviderReadinessSuccessor, preparedProviderReadyBinding, "
            <> "preparedProviderReadyHandle, ProviderPhaseAdvance, withProviderPhaseAdvance, settleProviderReady, "
            <> "carryRunningProviderSettlement, carryCreatedRunningProviderSettlement, "
            <> "withFreshRunningProviderDependency, withFreshCarriedRunningProviderDependency, "
            <> "ProviderShareDependency, withFreshCarriedProviderShareDependency, withFreshRunningProviderHandle, "
            <> "ProviderStopCallResult, PreparedProviderStop, describeProviderStopEffect, withPreparedProviderStop, preparedProviderStopBinding, "
            <> "preparedProviderStopHandle, settleProviderStop, ProviderDeleteCallResult, PreparedProviderDelete, "
            <> "describeProviderDeleteEffect, withPreparedProviderDelete, preparedProviderDeleteBinding, preparedProviderDeleteHandle, "
            <> "settleProviderDelete,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Report"
        , "ProviderRunState (..), allProviderRunStates, ProviderListing (..), ProviderConfigValue (ProviderConfigUnset), providerConfigValueText, "
            <> "ProviderReportFault (..), providerReportFaultMessage, classifyProviderReport, "
            <> "classifyProviderListing, classifyProviderConfigValue, classifyProviderIdentity, "
            <> "providerObservedOrigin, encodeProviderNativeObservation, classifyProviderNativeObservation, encodeProviderNativeRefusal, classifyProviderNativeRefusal, identityObservationVersion, ProviderSizingObservation (..), providerSizingBudget, incusQuantityBytes, incusSizingBudget, classifyIncusSizing, "
            <> "providerSizingMatches, declaredSizingText, observedSizingText, sizingConflictRemedy, "
            <> "LimaInstanceReport, limaInstanceListing, limaInstanceDirectory, limaInstanceClaim, limaInstanceSizing, limaInstanceMounts, LimaMount (..), "
            <> "classifyLimaInstanceReport, wslLocationClaim, classifyWslRunningReport, providerReportLineBound, providerConfigValueBound,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Resume"
        , "ProviderStanding (..), standingClaim, standingIdentity, ProviderStandingConflict (..), "
            <> "providerStandingConflictMessage, providerStanding,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.WslDisk"
        , "WslDiskAdmission (..), encodeWslDiskCap, classifyWslDiskCap, reconcileWslDiskCap,"
        )
    ,
        ( "HostBootstrap.Wsl2.Registration"
        , "RawWslRegistration (..), WslRegistration, wslRegistrationIdentity, wslRegistrationInstallPath, "
            <> "classifyWslRegistration, observeWslRegistration, readWslRegistrationKey,"
        )
    ,
        ( "HostBootstrap.Wsl2.GlobalWall"
        , "WallOwner, withWallOwner, WallSpec, withWallSpec, WallFence, withWallFence, wallFenceValue, "
            <> "WallReservation, withWallReservation, WslConfigOrigin (..), WallObservation (..), ApplyObservation "
            <> "(..), RestoreObservation (..), WallJournalPhase (..), PersistedWallRecord (..), WallConflict (..), "
            <> "WallModelError (..), StageCreateClassification (..), ApplyClassification (..), RestoreClassification "
            <> "(..), WallReceipt, WallAuthority, claimOrResumeWall, wallReceiptRecord, wallReceiptFence, "
            <> "wallAuthorityFence, recordWallOrigin, beginWallStageCreation, classifyWallStageCreation, "
            <> "bindWallStage, beginWallApply, classifyWallApply, settleWallApply, withWallAuthority, "
            <> "beginWallRestore, classifyWallRestore, settleWallRestore, releaseWall, verifyWallReleased,"
        )
    ,
        ( "HostBootstrap.Wsl2.GlobalWall.Host"
        , "HostWallLocation, hostWallTargetPath, hostWallOwnershipPresent, CurrentUserWallRequest, mkCurrentUserWallRequest, "
            <> "requestManagedSpecIdentity, AppliedWslConfigFile, appliedWslConfigRecord, HostWallError (..), "
            <> "maximumWallBytes, applyGlobalWall, applyGlobalWallWithStatus, observeGlobalWallEpoch, "
            <> "restoreGlobalWall, restoreGlobalWallAtEpoch, encodeWallRecord, decodeWallRecord,"
        )
    ,
        ( "HostBootstrap.Wsl2.GlobalWall.Windows"
        , "windowsGlobalWallSupported, applyCurrentUserGlobalWall, restoreCurrentUserGlobalWall, "
            <> "applyCurrentUserGlobalWallObserved, reacquireCurrentUserWslProviderWall, withWslProviderWallSettlement, restoreCurrentUserWslProviderWall, restoreWslProviderWallAt,"
        )
    ,
        ( "HostBootstrap.Build"
        , "BuildProjectName, buildProjectNameFromText, buildProjectNameText, BuildSpecDigest, buildSpecDigestFromText, buildSpecDigestText, BuildConfigDigest, buildConfigDigestFromText, buildConfigDigestText, BuildIdentifier, buildIdentifierFromText, buildIdentifierText, BuildSourceDigest, buildSourceDigestFromText, buildSourceDigestText, CoordinatorDigest, coordinatorDigestFromText, coordinatorDigestText, BuilderDigest, builderDigestFromText, builderDigestText, BuildFrameName, buildFrameNameFromText, buildFrameNameText, BuildSourceRoot, buildSourceRootFromFilePath, buildSourceRootFilePath, BuilderPath, builderPathFromFilePath, builderPathFilePath, BuildBinding (..), renderBuildBinding, BuildSigningKey, buildSigningKeyFromBytes, "
            <> "installedBuildSigningKey, BuildVerificationKey, buildSigningVerificationKey, "
            <> "buildVerificationKeyBytes, installedBuildVerificationKey, BuildCoordinator, withBuildCoordinator, "
            <> "BuildGrant, buildGrantSignature, signBuildGrant, measureSourceDigest, measureBinaryDigest, "
            <> "BuildChannel (..), renderBuildChannel, readBuildChannel, ImageBuildFrame, imageBuildFrameName, "
            <> "BuildInvocationAuthority, buildAuthorityBuildId, buildAuthoritySourceDigest, verifyBuildInvocation, "
            <> "BuildPhaseKind (..), BuildCommandAuthority, buildCommandAuthorityPhase, authorizeCheckCode, "
            <> "authorizeBuildPhase, BuildError (..), buildErrorMessage,"
        )
    ,
        ( "HostBootstrap.Cluster.Command"
        , "ClusterDriver (..), listClustersCommand, readKubeconfigCommand, createClusterCommand, "
            <> "deleteClusterCommand, listClusterNodeNamesCommand, listNodeContainerCommand, readNodeContainerIdCommand, "
            <> "readNodeContainerRunningCommand, removeNodeContainerCommand, updateNodeContainerCommand, readApiReadyzCommand, "
            <> "listApiNodesCommand, clusterCommandTools, clusterDriverTools, clusterDriverCommands,"
        )
    ,
        ( "HostBootstrap.Cluster.Cordon"
        , "ResourceBudget, BudgetDimension (..), QuantityError (..), renderQuantityError, mkResourceBudget, "
            <> "budgetCpu, budgetMemoryBytes, budgetStorageBytes, HostCapacity (..), CpuSource (..), MemorySource "
            <> "(..), StorageSource (..), CapacityReadPlan (..), StorageCordonTarget (..), StorageCordonMechanism "
            <> "(..), StorageCordonUnsupportedReason (..), StorageCordonResult (..), capacityReadPlan, "
            <> "storageCordonPolicy, Overflow (..), parseQuantity, budgetFromResources, budgetFromVocabResources, "
            <> "verifyBudget, verifyHostBudget, hostMemoryReserveBytes, preflightBudget, preflightHostBudget, "
            <> "fitsBudget, colimaSizingArgs, limaSizingArgs, wsl2SizingArgs, managedWslIdleTimeoutHours, "
            <> "managedWslIdleTimeoutMillis, clusterNodeBudgetShare, kindNodeCordonArgsFor, kindNodeCordonLimits, "
            <> "incusSizingArgs, resolveHostCapacity, parseCpuinfoProcessors, parseMemAvailableBytes, "
            <> "parsePositiveInteger, parseDfAvailableKBytes, gibibytes,"
        )
    ,
        ( "HostBootstrap.Context"
        , "BinaryContext (..), Capability (..), CommandClass (..), ContextFrame (..), ContextKind (..), "
            <> "ContextPlacement (..), ContextRequirement (..), ProviderKind (..), ResourceEnvelope (..), "
            <> "RuntimeWitness (..), TopologyFrame (..), WitnessKind (..), BinaryContextError (..), defaultRoleName, "
            <> "allContextKinds, contextForKind, addRole, roleAdditionAllowed, validateTopology, placementFor, "
            <> "contextPlacement, placementAllowsCommand, isOrchestrationPlacement, isRootFrame, requiredWitnesses, "
            <> "contextRequiredWitnesses, hostOrchestratorContext, deriveVMContextWithProvider, deriveVMContext, "
            <> "deriveContainerContext, deriveLinuxGpuContainerContext, isExplicitLinuxGpuContainer, "
            <> "deriveServiceContext, deriveDaemonContext, deriveHostDaemonContext, deriveClusterDaemonContext, "
            <> "deriveOneShotContext, deriveTestHarnessContext, imageBuildContainerContext, "
            <> "standaloneContainerContext, contextRequirement, renderComposition, validateContext, "
            <> "validateRuntimeContext, validateLifecycleContext, commandAllowed, contextErrorMessage, vocabUnions,"
        )
    ,
        ( "HostBootstrap.Detached"
        , "DetachedLaunch, detachedLaunch, detachedLaunchExecutable, detachedLaunchArguments, "
            <> "detachedLaunchCommandLine, DetachedWorkingDirectory, mkDetachedWorkingDirectory, "
            <> "detachedWorkingDirectoryPath, DetachedOutputSink, mkDetachedOutputSink, detachedOutputSinkPath, "
            <> "DetachedChild, DetachedIO, liftDetachedIO, tryDetachedIO, onDetachedException, withDetachedChild, "
            <> "detachedChildPid, detachedChildOutput, terminateDetachedChild, awaitDetachedChild, "
            <> "DetachedLaunchError (..), renderDetachedLaunchError,"
        )
    ,
        ( "HostBootstrap.Dhall.Gen"
        , "CodecWitness, CodecWitnessError (..), mkCodecWitness, autoCodecWitness, requireCodecWitness, "
            <> "codecSchemaText, decodeText, decodeFile, decodeWithSettings, renderValue, renderHoistedValue, "
            <> "ConfigArtifact, artifactName, schemaText, renderText, artifactOf, coreArtifacts, schemaUnion, "
            <> "deployConfigText,"
        )
    ,
        ( "HostBootstrap.Effect.Vocabulary"
        , "HostCommand (..), hostCommand, withCommandStdin, inFrame, EffectTarget (..), EffectStdio (..), "
            <> "EffectFrame (..), FrameCrossing (..), PathGrammar (..), framePathGrammar, frameCrossings, HostEffect "
            <> "(..), DirectHostAction (..), hostToolEffect,"
        )
    ,
        ( "HostBootstrap.Ensure.Cuda"
        , "reconciler, installSteps, repositoryToolSteps, repositoryFetchSteps, repositoryPublishSteps, "
            <> "signedByListText, setupRepositoryWith, nvkindRuntimeProbeArgs,"
        )
    ,
        ( "HostBootstrap.Ensure.CudaWin"
        , "reconciler, installSteps, clangVersionArgs, vswhereVCToolsArgs, cudaSmokeCompileArgs, "
            <> "cudaSmokeSource,"
        )
    ,
        ( "HostBootstrap.Ensure.Docker"
        , "reconciler, installSteps, verifyDockerGroupWith"
        )
    ,
        ( "HostBootstrap.Ensure.Ghc"
        , "reconciler, installSteps"
        )
    ,
        ( "HostBootstrap.Ensure.Homebrew"
        , "reconciler, installSteps"
        )
    ,
        ( "HostBootstrap.Ensure.Incus"
        , "reconciler, installSteps, appleIncusProfile, IncusProviderStatus ( IncusClientMissing, "
            <> "IncusDaemonAbsent, IncusPermissionDenied, IncusDaemonUnreachable, IncusVMIncapable, IncusNoEgress ), "
            <> "IncusProviderCapability, classifyIncusProviderStatus, incusProviderStatusResult, "
            <> "virtiofsdCandidatePaths, LinuxIncusObservation (..), linuxVmPackages, linuxVmCapabilityProbes, "
            <> "linuxVmCapabilitySatisfied, linuxIncusDaemonProbeArgs, linuxIncusConvergence, "
            <> "incusBridgeForwardingArgs, kvmModuleLoadArgs, withIncusProviderCapability, probeIncusProviderStatus, "
            <> "ensureKvmAccess,"
        )
    ,
        ( "HostBootstrap.Ensure.Lima"
        , "reconciler, installSteps"
        )
    ,
        ( "HostBootstrap.Ensure.Wsl2"
        , "reconciler, installSteps, WslPlatformStatus (..), classifyWslStatus, WslAction (..), wslNextAction, "
            <> "wsl2Ready, bcdeditHypervisorLaunchArgs, normalizeWslText, wslReportsNoInstalledDistributions, "
            <> "wslReportsVirtualizationDisabled,"
        )
    ,
        ( "HostBootstrap.HostConfig"
        , "HostConfig (..), HostToolError (..), buildHostConfig, resolve, resolveMaybe, resolveInstalled,"
        )
    ,
        ( "HostBootstrap.Incus"
        , "IncusVM (..), execVMArgs, pushFileArgs,"
        )
    ,
        ( "HostBootstrap.Lima"
        , "LimaVM (..), startVMArgs, writableMountArgs, stopVMArgs, shellVMArgs, copyToVMArgs, statusVMArgs, "
            <> "deleteVMArgs,"
        )
    ,
        ( "HostBootstrap.Registry"
        , "RegistryAuth, registryConfigPayload, discoverHostRegistryAuth, dockerHubAuthFromConfig, "
            <> "registryAuthEnvVar, RegistryDockerOperation (RegistryDockerBuild, RegistryDockerPull), "
            <> "registryDockerInVM, runRegistryDockerEntry, registryDockerForwardEnvironment, "
            <> "registryHandoffArgument, writeRegistryHandoffAuth, withRegistryHandoffAuth, "
            <> "withForwardedRegistryAuth, registryAuthLiftPlan, liftSubcommandWithAuth, liftSubcommandWithAuthWith,"
        )
    ,
        ( "HostBootstrap.Service.Program"
        , "ServicePayloads (..), AcquiredResource, acquiredResourceName, ReadyServiceHandles, "
            <> "readyServiceHandleNames, lookupAcquiredResource, ServiceDurableRoot, withServiceDurableRoot, DurablePath, durablePathValue, "
            <> "durablePathSegments, serviceDurablePath, ServiceProgram, withReadyServiceHandles, serve, call, "
            <> "readDurable, writeDurable, work, ServiceBackend (..), ServiceProgramError (..), EffectFailure (..), "
            <> "serviceProgramErrorMessage, ServiceCallJournal, serviceCallJournal, serviceCallJournalFenced, settleServiceCallJournal, interpretServiceProgramWithReady,"
        )
    ,
        ( "HostBootstrap.Step"
        , "StepFrame (..), CoreStepId (..), ProjectStepId, projectStepId, StepIdentity (..), ReversePolicy "
            <> "(..), StepImplementationRevision, mkStepImplementationRevision, stepImplementationRevisionNumber, "
            <> "initialStepImplementationRevision, implementedAt, stepImplementationRevision, "
            <> "StepReverseAdapterRevision, mkStepReverseAdapterRevision, stepReverseAdapterRevisionNumber, "
            <> "initialStepReverseAdapterRevision, reverseAdapterAt, stepReverseAdapterRevision, OperationKey, "
            <> "operationKeyText, projectsOperation, stepProjectedOperations, ProviderResourceDeclaration, "
            <> "providerResourceAtCurrentFrame, providerResourceAtImmediateChild, declaresProviderResource, "
            <> "stepProviderResourceDeclarations, providerResourceDeclarationTargetsChild, "
            <> "ProviderProbeDescription (..), declaresProviderProbe, stepProviderProbeDescriptions, ShareProbeDescription (..), declaresShareProbe, stepShareProbeDescriptions, AliasProbeDescription (..), declaresAliasProbe, stepAliasProbeDescriptions, ClusterObjectProbeDescription (..), declaresClusterObjectProbe, stepClusterObjectProbeDescriptions, declaresEmptyChildFrame, stepEmptyChildFrames, DelayedEffectGuarantee (..), RecoveryObservation (..), RecoveryObserver, mkRecoveryObserver, recoveryObserverIdentity, recoveryObserverRevision, observesRecoveryWith, stepRecoveryObserver, BoundRecoveryObservation, boundRecoveryObservationResult, observeStepRecovery, admitRecoveryObservation, "
            <> "ChartArtifactDigest (..), ChartRelease (..), ChartNamespace (..), ChartValuesDigest (..), ImageIdentity (..), "
            <> "WorkloadKey (..), WorkloadDigest (..), ActivationFrame (..), ServiceRole (..), ChartWorkloadDeclaration, "
            <> "mkChartWorkloadDeclaration, chartDeclarationArtifact, chartDeclarationRelease, chartDeclarationNamespace, "
            <> "chartDeclarationValuesDigest, chartDeclarationImage, chartDeclarationWorkloadKey, "
            <> "chartDeclarationWorkloadDigest, chartDeclarationActivationFrame, chartDeclarationServiceRole, "
            <> "chartDeclarationEffects, "
            <> "declaresChartWorkloadResource, stepChartWorkloadResourceDeclarations, declaresServiceActivation, "
            <> "stepServiceActivationDeclarations, Step, StepAction, EffectPreflight, declaresEffectPreflight, stepEffectPreflight, StepObservation (..), observationSucceeded, "
            <> "observationDetail, conflictObservationMarker, unsupportedObservationMarker, "
            <> "refusedObservationMarker, StepKind, stepLabel, stepFrame, stepKind, stepKindName, stepIdentity, "
            <> "stepReversePolicy, withoutOwnResourceRecord, stepHasOwnResourceRecord, "
            <> "stepOperationKey, runStep, isDeployKindStep, isDeployVMStep, isPostHandoffStep, "
            <> "renderStep, descendsVia, descendsTo, stepDescents, stepPlanDescentTargets, frameDescent, frameDescents, TeardownAction (..), TeardownOutcome (..), "
            <> "reversedBy, reversedByAt, withNativeProviderReverse, stepUsesNativeProviderReverse, "
            <> "stepReverses, stepReverse, StepPlan, StepPlanError (..), mkStepPlan, "
            <> "stepPlanSteps, renderChainPlan, stepsForFrame, preHandoffStepsForFrame, postHandoffStepsForFrame, "
            <> "chainFrames, stepDependencies, deployVMStep, ensureStep, copySourceStep, buildPbStep, "
            <> "buildImageStep, contextInitStep, deployKindStep, deployChartStep, exposePortStep, postHandoffStep, "
            <> "projectStep,"
        )
    ,
        ( "HostBootstrap.Substrate.Frame"
        , "FrameNoun (..), allFrameNouns, renderFrameNoun, guardedDeleteArgs, FrameOwnershipRow (..), frameOwnershipRow,"
        )
    ,
        ( "HostBootstrap.Substrate.Provider.Command"
        , "ProviderSizing (..), providerOwnerConfigKey, providerIdentityConfigKey, listInstanceCommand, "
            <> "readInstanceConfigCommand, listShareDevicesCommand, readShareDeviceCommand, launchInstanceCommand, "
            <> "startInstanceCommand, stopInstanceCommand, restartInstanceCommand, deleteInstanceCommand, "
            <> "attachShareDeviceCommand, limaOwnerEnvironmentKey, listLimaInstanceCommand, "
            <> "createLimaInstanceCommand, startLimaInstanceCommand, installWslInstanceCommand, listRunningWslCommand,"
        )
    ,
        ( "HostBootstrap.Teardown"
        , "TeardownAction (..), TeardownPlan, teardownPlan, failedUpTeardownPlanKernel, teardownPlanVerbName, "
            <> "teardownPlanFrameId, TeardownForest, openTeardownForest, teardownForestOutstanding, "
            <> "teardownForestFailures, teardownForestForeign, TeardownProgress, nextTeardownWork, "
            <> "eliminateTeardownProgress, CompletedTeardownForest, completedForestTerminalObservations, "
            <> "TeardownAuthorizationPoint, PreDescentStep, preDescentStepKey, preDescentStepJournalKey, preDescentStepFrame, "
            <> "preDescentStepRun, runPreDescentReachability, nestedPreDescentRefusal, SettledChildren, settledChildrenKeys, TeardownWork, LocalWork, localWorkAction, "
            <> "localWorkKey, localWorkOperationKey, localWorkPolicy, localWorkRun, DescentWork, "
            <> "descentWorkParentFrame, descentWorkChildFrame, withDescentWorkSubtree, eliminateTeardownWork, "
            <> "withTeardownAuthorization, TeardownOutcome (..), renderTeardownObservations, "
            <> "teardownObservationsFromWire, attemptPreDescentStep, attemptLocalWork, settleDescentWork, "
            <> "failDescentWork, driveTeardownForest, SubtreeSettled, subtreeSettledPlanDigest, "
            <> "subtreeSettledOpeningFrame, subtreeSettledVerbName, subtreeSettledTerminalObservations, "
            <> "verifySubtreeSettled, validateRootSubtreeSettled, "
            <> "DestroySettled, destroySettledPlanDigest, destroySettledTerminalObservations, "
            <> "destroySettledReleasedOperationKeys, verifyDestroySettled, settledDestroyEvidence, TeardownError "
            <> "(..), teardownErrorMessage,"
        )
    ,
        ( "HostBootstrap.Wsl2"
        , "Wsl2VM (..), bcdeditHypervisorLaunchArgs, normalizeWslText, wslListDistros, "
            <> "wslReportsNoInstalledDistributions, wslReportsVirtualizationDisabled, "
            <> "wslInstallArgs, wslExecArgs, wslUnregisterArgs, wslShutdownArgs,"
        )
    ]

-- Reviewed private compositions are not main-library reexports.
pinnedPrivateExportLists :: [(String, String)]
pinnedPrivateExportLists =
    [ ("HostBootstrap.Ownership.Remainder", "releaseManifestRemainder")
    ,
        ( "HostBootstrap.Cluster.Ownership"
        , "OwnedCluster (..), ownedClusterClaim, ownedClusterRecordKey, clusterExposureRecordKey, ownedNodeRecordKey, "
            <> "ownedClusterNodeNames, ClusterReconcileOutcome (..), ClusterReadinessOutcome (..), "
            <> "ClusterReleaseOutcome (..), ClusterOwnershipFault (..), clusterOwnershipFaultMessage, "
            <> "observeOwnedNode, observeOwnedClusterPresence, ownedClusterStanding, ownedClusterNodes, "
            <> "ownedClusterRunning, reconcileOwnedCluster, observeOwnedClusterReadiness, cordonOwnedCluster, "
            <> "releaseOwnedCluster, releaseRetainedOwnedCluster, releaseRecoveredOwnedCluster, verifyRecoveredOwnedCluster, clusterCommandBounds, interpretClusterCommand,"
        )
    ,
        ( "HostBootstrap.Ensure.Colima.Backend.Resolver.Testing"
        , "ResolverToolView (..), ResolverProtocolView (..), ResolverExecutionFixture (..), "
            <> "ResolverSettlementView (..), ResolverInstallOutcomeView (..), ResolverInstallScenarioView (..), "
            <> "ResolverFixtureLayout (..), resolverFixtureLayout, resolverOwnerModePolicyView, "
            <> "executeNativeResolverFixture, executeNativeResolverFixtureWithSettlement, "
            <> "parseResolverProtocolView, parseResolverFixtureProtocolView, settleResolverExecutionView, "
            <> "settleResolverFixtureExecutionView, runResolverInstallScenario, revalidateResolverFixtureView, settlementView,"
        )
    , ("HostBootstrap.Ensure.Colima.Backend.Identity", "colimaOwnerToken, originRecordName, colimaAcquireCallDigest, colimaInvocationDigest, bindColimaOwner, colimaCleanupInvocationDigest,")
    , ("HostBootstrap.Ensure.Colima.Settlement.Internal", "ColimaWallSettlementObservation (..), withColimaWallSettlement,")
    , ("HostBootstrap.Ensure.Colima.Observation", "ColimaWallObservation (..), ColimaOwnedObservation (..), ExpectedColimaWall (..), ColimaWallSettlementObservation (..),")
    , ("HostBootstrap.Reconcile.ProviderStart.Internal", "ProviderStartBackendResult (..), ProviderStartProjectionAuthority (..), FreshManagedPhaseAuthority (..),")
    , ("HostBootstrap.Cluster.Budget.Observation", "WallAcquireObservation (..),")
    ,
        ( "HostBootstrap.Ensure.Colima.Ownership"
        , "ColimaOwnershipKeys, colimaStageKey, colimaHomeKey, colimaContextKey, colimaDiskKey, "
            <> "colimaProfileKey, colimaManifestKey, withColimaOwnershipEntry, "
            <> "ColimaNativeOwnershipFault (..), prepareColimaNamespaces, "
            <> "ColimaStartedObservation (..), ColimaArtifactObservation (..), ColimaManagedObservation (..), "
            <> "ColimaManagedOutcome (..), ColimaProfileMutationFault (..), colimaMutationAcquireObservation, "
            <> "colimaContextAcquisitionNeedsProbe, admitColimaContextAcquisition, "
            <> "colimaContextRemovalNeeded, admitColimaContextFingerprint, admitColimaContextRemovalAbsence, "
            <> "startPreparedColimaProfileWith, observeColimaArtifactsWith, "
            <> "publishPreparedColimaManifest, acquireManagedColimaProfileWith, "
            <> "bindColimaCreationIdentities, settleManagedColimaProfile, refreshManagedColimaManifest, "
            <> "cleanupManagedColimaProfileWith, admitColimaCleanupLineage, ColimaCleanupResume (..), admitColimaCleanupResume, ColimaCleanupProfileObservation (..), classifyColimaCleanupProfile, admitColimaCleanupMachine, colimaCleanupDeleteResult, admitColimaCleanupProfileAbsence, admitColimaReleaseManifest, runManagedColimaDockerWith, admitColimaManagedDockerRoute, colimaDockerCommandResult, "
            <> "readColimaStage, writeColimaStage, acquireColimaDirectory, ensureColimaDirectory, "
            <> "releaseColimaDirectory, colimaDirectoryBinding, admitStoredColimaDockerRoute, releaseColimaContextNamespace, releaseColimaReleasedNamespaces, colimaCacheKey, colimaTemporaryKey,"
        )
    , ("HostBootstrap.Ensure.Colima.Backend.Names", "deriveColimaNames, validColimaProjectProfileName, colimaHomePath,")
    , ("HostBootstrap.Reconcile.Error", "ReconcileError (..), ConflictDetail (..), SafetyDetail (..), UnsupportedDetail (..), FailureDetail (..), RecoveryDisposition (..),")
    ]
