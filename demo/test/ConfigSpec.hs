{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

{- | Unit coverage for the demo's own project-config shape — the types and
helpers that used to live in @hostbootstrap-core@'s @Config.Schema@ and now
live in 'HostBootstrapDemo.Config' (the project owns its @<project>.dhall@
record now that the core is generic over a project's config type). Mirrors the
round-trip / projection / schema / docker-build coverage that moved out of the
core test suite, retargeted onto the real demo config.
-}
module ConfigSpec (tests) where

import Control.Exception (SomeException, try)
import Data.Bifunctor (first)
import Data.Either (isLeft)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import Data.Void (Void)
import qualified Dhall
import Dhall.Src (Src)
import Dhall.TypeCheck (TypeError)
import HostBootstrap.Cluster.Lifecycle (ClusterProfile (Production), mkTestCaseProfile)
import HostBootstrap.Config.Class (AssemblyRequest (ProductionAssembly), ExistingOutputPolicy (..), InitArgs (..), ProjectCfg (withProductionProjectCodec), TestCfg (projectTestMatrix), runConfigAssembly)
import qualified HostBootstrap.Config.Class as Config
import HostBootstrap.Config.Schema (renderScopedProjectConfigBytes)
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Context (
    BinaryContext (..),
    Capability (..),
    CommandClass (..),
    ContextFrame (..),
    ContextKind (..),
    ProviderKind (..),
    ResourceEnvelope (..),
    TopologyFrame (..),
    commandAllowed,
 )
import HostBootstrap.Dhall.Gen (decodeText)
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.Harness (
    Case (caseId),
    CaseId,
    CaseSelector,
    IdentifierError (EmptyVariantId, InvalidVariantId),
    TestMatrixError (DuplicateVariantIds, EmptyVariantRegistry, InvalidVariantDeclaration),
    VariantId,
    allCasesSelector,
    mkCaseId,
    mkVariantId,
    parseCaseSelector,
    selectTestMatrix,
    selectedVariantCaseIds,
    selectedVariantDraft,
    testMatrixCaseIds,
    testMatrixVariantIds,
    variantDraftValue,
 )
import HostBootstrapDemo.Commands (demoCases)
import HostBootstrapDemo.Config (
    AcceleratorPort (..),
    AcceleratorServiceConfig (..),
    DeployConfig (..),
    HaReplicas,
    HarnessRunKey,
    Port,
    ProjectConfig (..),
    PublicPort (..),
    Resources,
    RunProfile (HarnessRun, ProductionRun),
    TestConfig (..),
    TestVariantConfig (..),
    TimeoutSeconds,
    WebServiceConfig (..),
    canonicalDemoConfigProjection,
    clusterProfileOf,
    configuredServiceVariant,
    decodeProjectConfigText,
    decodeTestConfigText,
    defaultTestConfig,
    demoAssemble,
    demoDefaultAcceleratorServiceConfig,
    demoDefaultDeployConfig,
    demoDefaultDockerfile,
    demoDefaultMessage,
    demoDefaultResources,
    demoDefaultWebServiceConfig,
    demoHarnessConfig,
    demoInit,
    deriveProjectConfigForKind,
    envelopeOfResources,
    harnessProjectCodec,
    mkHaReplicas,
    mkHarnessRunKey,
    mkResources,
    mkTimeoutSeconds,
    portFromNatural,
    productionProjectCodec,
    projectConfigForRole,
    renderDhallText,
    renderProjectConfig,
    renderProjectConfigSummary,
    renderTestConfig,
 )
import HostBootstrapDemo.Container (dockerBuildArgs, projectImageTag)
import Numeric.Natural (Natural)
import System.Directory (findExecutable)
import System.Exit (ExitCode (ExitSuccess))
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

-- | A host-orchestrator demo config built from the project role builder.
hostCfg :: ProjectConfig ()
hostCfg =
    projectConfigForRole
        "hostbootstrap-demo"
        "hostbootstrap-demo"
        "/workspace/demo"
        "docker/Dockerfile"
        (validResources 6 "10GiB" "80GiB")
        (validDeployConfig 1)
        "Hello, world!"
        HostOrchestrator

-- | The same config as 'hostCfg', free in its scope so a scoped codec can render it.
scopedHostCfg :: ProjectConfig scope
scopedHostCfg =
    projectConfigForRole
        "hostbootstrap-demo"
        "hostbootstrap-demo"
        "/workspace/demo"
        "docker/Dockerfile"
        (validResources 6 "10GiB" "80GiB")
        (validDeployConfig 1)
        "Hello, world!"
        HostOrchestrator

tests :: TestTree
tests =
    testGroup
        "ConfigSpec (demo)"
        [ testCase "rendered project config decodes back to the same value" $ do
            decoded <- decodeProjectConfigText (renderProjectConfig hostCfg)
            decoded @?= hostCfg
        , testCase "plan config projection requires the exact canonical digest" $ do
            let digest = childConfigDigest (TextEncoding.encodeUtf8 (renderProjectConfig hostCfg <> "\n"))
            (projectedResources, projectedReplicas, projectedPublic, projectedAccelerator, projectedTargets, projectedRoot) <-
                either assertFailure pure (canonicalDemoConfigProjection digest hostCfg)
            projectedResources @?= resources hostCfg
            projectedReplicas @?= 1
            projectedPublic @?= publicPortValue (publicPort (webServiceConfig hostCfg))
            projectedAccelerator @?= acceleratorPortValue (acceleratorPort (webServiceConfig hostCfg))
            projectedTargets @?= [("registry", 30500), ("web", 30080), ("object-store", 30900), ("accelerator", 30081)]
            projectedRoot @?= "/workspace/demo/.data"
            assertBool
                "a digest-mismatched config projection was accepted"
                (isLeft (canonicalDemoConfigProjection "sha256:wrong" hostCfg))
        , testCase "plan config projection digest is the core-admitted canonical digest" $
            withProductionProjectCodec @ProjectConfig @() $ \codec -> do
                let coreDigest = childConfigDigest (renderScopedProjectConfigBytes codec scopedHostCfg)
                    projected = canonicalDemoConfigProjection coreDigest scopedHostCfg
                assertBool
                    ("the core-admitted digest was refused: " ++ show (fmap (const ()) projected))
                    (either (const False) (const True) projected)
                assertBool
                    "a digest of other bytes was accepted"
                    (isLeft (canonicalDemoConfigProjection (childConfigDigest "other") scopedHostCfg))
        , testCase "each profile codec refuses the other scope's profile" $ do
            let harnessCfg = hostCfg{runProfile = HarnessRun (either error id (mkHarnessRunKey "run-42"))}
                productionText = renderProjectConfig hostCfg
                harnessText = renderProjectConfig harnessCfg
            admitted <- decodeText productionProjectCodec productionText
            runProfile admitted @?= ProductionRun
            admittedHarness <- decodeText (harnessProjectCodec (== "run-42")) harnessText
            admittedHarness @?= harnessCfg
            refusedProduction <- try (decodeText productionProjectCodec harnessText) :: IO (Either SomeException (ProjectConfig ()))
            assertBool "the Production codec admitted a Harness profile" (isLeft refusedProduction)
            refusedHarness <- try (decodeText (harnessProjectCodec (== "run-42")) productionText) :: IO (Either SomeException (ProjectConfig ()))
            assertBool "the Harness codec admitted a Production profile" (isLeft refusedHarness)
            refusedOtherRun <- try (decodeText (harnessProjectCodec (== "run-43")) harnessText) :: IO (Either SomeException (ProjectConfig ()))
            assertBool "the Harness codec admitted another run's name" (isLeft refusedOtherRun)
        , testCase "a run name is one safe path segment" $
            mapM_
                (\name -> assertBool ("run name " ++ show name ++ " was accepted") (isLeft (mkHarnessRunKey name)))
                ["", ".", "..", "a/b", "a\\b"]
        , testCase "assembly keeps Production on ProductionRun and gives a Harness run its own profile" $ do
            produced <-
                runConfigAssembly [] (demoAssemble (ProductionAssembly (initArgsFor HostOrchestrator) :: AssemblyRequest () TestConfig T.Text (Production ())))
                    >>= expectRight
            runProfile produced @?= ProductionRun
            clusterProfileOf produced @?= Production
            let tc = defaultTestConfig demoDefaultResources
            harnessCfg <- expectRight (demoHarnessConfig "run-42" "/workspace/demo" tc "served")
            runKey <- expectRight (mkHarnessRunKey "run-42")
            runProfile harnessCfg @?= HarnessRun runKey
            Right (clusterProfileOf harnessCfg) @?= first show (mkTestCaseProfile "run-42")
            harnessCfg.resources @?= tc.testResources
            harnessCfg.message @?= "served"
            assertBool "an unsafe run name assembled a config" (isLeft (demoHarnessConfig "a/b" "/workspace/demo" tc "served"))
        , testCase "rendered config hoists each vocabulary union into a single let" $ do
            let rendered = renderProjectConfig hostCfg
            T.count "let ContextKind =" rendered @?= 1
            T.count "let ProviderKind =" rendered @?= 1
            T.count "let Capability =" rendered @?= 1
            T.count "let CommandClass =" rendered @?= 1
            assertBool
                "use sites reference the hoisted binding"
                ("ContextKind.HostOrchestrator" `T.isInfixOf` rendered)
            assertBool
                "rendered Dhall contains a host-port field"
                (not ("hostport" `T.isInfixOf` T.toLower rendered))
        , testCase "rendered test.dhall decodes back to the same TestConfig" $ do
            let tc = defaultTestConfig (validResources 6 "10GiB" "80GiB")
            decoded <- decodeTestConfigText (renderTestConfig tc)
            decoded @?= tc
        , {- The matrix is a projection of decoded configuration, not of this
          module (the worked-demo phase): the variants a run executes are the
          ones `test.dhall` declares, so adding one is a config edit. -}
          testCase "the run matrix is projected from the declared variant set" $ do
            let tc = defaultTestConfig demoDefaultResources
            matrix <- expectDecoded (projectTestMatrix demoCaseIds tc)
            testMatrixVariantIds matrix @?= map (literalVariantId . variantName) (testVariants tc)
            testMatrixCaseIds matrix @?= map caseId demoCases
            -- a third variant is an edit to the config alone
            let extended =
                    tc
                        { testVariants =
                            testVariants tc
                                ++ [TestVariantConfig{variantName = "hello-again", variantMessage = "Hello, again!"}]
                        }
            extendedMatrix <- expectDecoded (projectTestMatrix demoCaseIds extended)
            testMatrixVariantIds extendedMatrix
                @?= map (literalVariantId . variantName) (testVariants extended)
        , testCase "the compiled case set is the operator-facing five" $
            -- the production cases, not a copy of them: adding, removing, or
            -- renaming a compiled case fails here until the literal list is edited
            map caseId demoCases @?= demoCaseIds
        , testCase "each declared variant carries its own served message" $ do
            let tc = defaultTestConfig demoDefaultResources
            matrix <- expectDecoded (projectTestMatrix demoCaseIds tc)
            selected <- expectDecoded (selectTestMatrix allSelector matrix)
            map (variantDraftValue . selectedVariantDraft) selected
                @?= map variantMessage (testVariants tc)
            -- every case runs under every declared variant, so the row count is
            -- the product of the two decoded sets
            map (NE.toList . selectedVariantCaseIds) selected
                @?= replicate (length (testVariants tc)) demoCaseIds
        , {- A malformed or empty declaration is refused while the matrix is
          being built — before the run acquires anything. -}
          testCase "a malformed or empty variant declaration is refused before the run" $ do
            let tc = defaultTestConfig demoDefaultResources
                withVariants vs = tc{testVariants = vs}
                declared name = TestVariantConfig{variantName = name, variantMessage = "m"}
            projectTestMatrix demoCaseIds (withVariants [])
                @?= Left EmptyVariantRegistry
            projectTestMatrix demoCaseIds (withVariants [declared "has space"])
                @?= Left (InvalidVariantDeclaration (InvalidVariantId "has space"))
            projectTestMatrix demoCaseIds (withVariants [declared ""])
                @?= Left (InvalidVariantDeclaration EmptyVariantId)
            projectTestMatrix demoCaseIds (withVariants [declared "dup", declared "dup"])
                @?= Left (DuplicateVariantIds [literalVariantId "dup"])
        , testCase "Dhall text literal rendering escapes chart-injected strings" $
            renderDhallText "Hello, \"Dhall\"\\world"
                @?= "\"Hello, \\\"Dhall\\\"\\\\world\""
        , testCase "Harness run keys are refined at construction and Dhall decode" $ do
            mapM_
                (\key -> assertBool "invalid run key was accepted" (isLeft (mkHarnessRunKey key)))
                ["", "x/../../..", T.replicate 49 "a", "\x4e00"]
            valid <- expectRight (mkHarnessRunKey "run-42")
            let harnessCfg = hostCfg{runProfile = HarnessRun valid}
            decoded <- decodeProjectConfigText (renderProjectConfig harnessCfg)
            decoded @?= harnessCfg
            invalid <- try (Dhall.input Dhall.auto "\"x/../../..\"") :: IO (Either SomeException HarnessRunKey)
            assertBool "Dhall accepted an invalid run key" (isLeft invalid)
        , testCase "a malformed config fails with a typed error" $ do
            result <-
                try (decodeProjectConfigText "{ dockerfile = \"x\" }") ::
                    IO (Either (TypeError Src Void) (ProjectConfig ()))
            case result of
                Left failure ->
                    assertBool
                        "the schema mismatch names the missing resources field"
                        ("resources" `isInfixOfS` show failure)
                Right s -> assertFailure ("expected a decode error, got " ++ show s)
        , testGroup
            "no refined config value can be updated through a field label"
            [ testCase label $ do
                (code, _out, err) <- compileFixture ("test/compile-fail/" ++ label ++ ".hs")
                assertBool "the record-update fixture compiled" (code /= ExitSuccess)
                assertBool
                    ("the diagnostic names the missing field label " ++ field ++ ":\n" ++ err)
                    (("Not in scope: record field \8216" ++ field ++ "\8217") `isInfixOfS` err)
            | (label, field) <-
                [ ("QuantityTextUpdate", "quantityText")
                , ("HaReplicasUpdate", "haReplicasNat")
                , ("TimeoutSecondsUpdate", "timeoutSecondsNat")
                , ("ResourcesCpuUpdate", "cpu")
                ]
            ]
        , testCase "child projections preserve project settings and narrow authority" $ do
            vm <- expectRight (deriveProjectConfigForKind VMOrchestrator hostCfg "/vm/demo")
            serviceCfg <- expectRight (deriveProjectConfigForKind ClusterService vm "/srv/demo")
            vm.dockerfile @?= hostCfg.dockerfile
            serviceCfg.deploy @?= hostCfg.deploy
            vm.resources @?= hostCfg.resources
            -- The served message is forwarded down every child frame (the worked-demo phase).
            vm.message @?= hostCfg.message
            serviceCfg.message @?= hostCfg.message
            serviceCfg.webServiceConfig @?= validWebServiceConfig 8080 8081
            serviceCfg.acceleratorServiceConfig @?= validAcceleratorServiceConfig 30
            contextKind (context vm) @?= VMOrchestrator
            parentChain (context vm) @?= [ContextFrame HostOrchestrator "hostbootstrap-demo"]
            topologyFrames (context vm)
                @?= [ TopologyFrame "host-orchestrator-0" "" HostProvider HostOrchestrator "host-orchestrator"
                    , TopologyFrame "vm-orchestrator-1" "host-orchestrator-0" IncusVMProvider VMOrchestrator "vm-orchestrator"
                    ]
            contextKind (context serviceCfg) @?= ClusterService
        , testCase "child projection rejects direct host-to-runtime-container configs" $
            deriveProjectConfigForKind VMProjectContainer hostCfg "/workspace/demo"
                @?= Left "project config: child context VMProjectContainer is not allowed in HostOrchestrator"
        , testCase "demoInit fills omitted knobs with the demo defaults" $ do
            cfg <- expectRight (demoInit (initArgsFor HostOrchestrator))
            cfg.resources @?= demoDefaultResources
            cfg.deploy @?= demoDefaultDeployConfig
            cfg.dockerfile @?= demoDefaultDockerfile
            cfg.message @?= demoDefaultMessage
            contextKind cfg.context @?= HostOrchestrator
            cfg.webServiceConfig @?= validWebServiceConfig 8080 8081
            cfg.acceleratorServiceConfig @?= validAcceleratorServiceConfig 30
        , testCase "validated leaf context selects the structural service role" $ do
            let webCfg = projectConfigForRole "hostbootstrap-demo" "hostbootstrap-demo" "/srv" "docker/Dockerfile" demoDefaultResources demoDefaultDeployConfig demoDefaultMessage ClusterService
                daemonCfg = projectConfigForRole "hostbootstrap-demo" "hostbootstrap-demo" "/srv" "docker/Dockerfile" demoDefaultResources demoDefaultDeployConfig demoDefaultMessage Daemon
            configuredServiceVariant webCfg @?= Right "web"
            configuredServiceVariant daemonCfg @?= Right "accelerator"
        , testCase "an orchestrator cannot be given a service role at all (§ 15.9)" $ do
            -- This configuration used to be constructible and was refused only
            -- later, at service selection. The role addition itself is now
            -- refused, so the authority never exists to be checked.
            case demoInit (initArgsFor HostOrchestrator){alsoRoles = [ClusterService]} of
                Left refusal ->
                    assertBool
                        ("expected a role-addition refusal, got " ++ refusal)
                        ("may not acquire" `isInfixOfS` refusal)
                Right cfg ->
                    assertFailure
                        ( "an orchestrator must not acquire service authority, but got "
                            ++ show (commandAllowed cfg.context ServiceCommand)
                        )
        , testCase "a plain orchestrator still carries Web parameters and selects no service" $ do
            cfg <- expectRight (demoInit (initArgsFor HostOrchestrator))
            commandAllowed cfg.context ServiceCommand @?= False
            cfg.webServiceConfig @?= validWebServiceConfig 8080 8081
            assertBool "an orchestrator is not a service leaf" $
                case configuredServiceVariant cfg of
                    Left _ -> True
                    Right _ -> False
        , testCase "a primary service role wins over an additional daemon role" $ do
            cfg <- expectRight (demoInit (initArgsFor ClusterService){alsoRoles = [Daemon]})
            configuredServiceVariant cfg @?= Right "web"
        , testCase "child projections preserve configured service payloads" $ do
            let customWebConfig = validWebServiceConfig 9090 9091
                customAcceleratorConfig = validAcceleratorServiceConfig 20
                webHost =
                    hostCfg
                        { webServiceConfig = customWebConfig
                        }
                acceleratorHost =
                    hostCfg
                        { acceleratorServiceConfig = customAcceleratorConfig
                        }
            webVm <- expectRight (deriveProjectConfigForKind VMOrchestrator webHost "/vm/demo")
            webChild <- expectRight (deriveProjectConfigForKind ClusterService webVm "/srv/demo")
            webChild.webServiceConfig @?= validWebServiceConfig 9090 9091
            webChild.acceleratorServiceConfig @?= demoDefaultAcceleratorServiceConfig
            acceleratorVm <- expectRight (deriveProjectConfigForKind VMOrchestrator acceleratorHost "/vm/demo")
            daemonChild <- expectRight (deriveProjectConfigForKind Daemon acceleratorVm "/srv/demo")
            daemonChild.acceleratorServiceConfig @?= validAcceleratorServiceConfig 20
            daemonChild.webServiceConfig @?= demoDefaultWebServiceConfig
        , testCase "a web service rejects equal listener ports, and port and timeout constructors enforce their ranges" $ do
            let webCfg = projectConfigForRole "hostbootstrap-demo" "hostbootstrap-demo" "/srv" "docker/Dockerfile" demoDefaultResources demoDefaultDeployConfig demoDefaultMessage ClusterService
                rejects candidate =
                    assertBool "invalid service payload was rejected" $
                        case configuredServiceVariant candidate of
                            Left _ -> True
                            Right _ -> False
            let rejectsWeb candidate =
                    rejects
                        webCfg
                            { webServiceConfig = candidate
                            }
            rejectsWeb (validWebServiceConfig 8080 8080)
            configuredServiceVariant webCfg{webServiceConfig = validWebServiceConfig 8080 8080}
                @?= Left "Web publicPort and acceleratorPort must be distinct"
            assertBool "ports 1 and 65535 are admitted" (all (either (const False) (const True) . portFromNatural) [1, 65535])
            assertBool "timeout 1 and 30 are admitted" (all (either (const False) (const True) . mkTimeoutSeconds) [1, 30])
            assertBool "zero ports cannot be constructed" (either (const True) (const False) (portFromNatural 0))
            assertBool "oversized ports cannot be constructed" (either (const True) (const False) (portFromNatural 65536))
            assertBool "zero timeouts cannot be constructed" (either (const True) (const False) (mkTimeoutSeconds 0))
            assertBool "oversized timeouts cannot be constructed" (either (const True) (const False) (mkTimeoutSeconds 31))
        , testCase "demoInit honours explicit flags over defaults" $ do
            cfg <-
                expectRight $
                    demoInit
                        (initArgsFor ImageBuildContainer)
                            { mCpu = Just 2
                            , memory = Just "4GiB"
                            , storage = Just "12GiB"
                            , haReplicas = Just 1
                            , dockerfile = Just "demo/docker/Dockerfile"
                            }
            cfg.resources @?= validResources 2 "4GiB" "12GiB"
            cfg.deploy @?= validDeployConfig 1
            cfg.dockerfile @?= "demo/docker/Dockerfile"
            contextKind cfg.context @?= ImageBuildContainer
        , testCase "demoInit rejects invalid CLI refinement inputs before assembly" $ do
            assertBool
                "invalid HA input is data"
                (either (const True) (const False) (demoInit (initArgsFor HostOrchestrator){Config.haReplicas = Just 3}))
            assertBool
                "invalid quantity input is data"
                (either (const True) (const False) (demoInit (initArgsFor HostOrchestrator){Config.memory = Just "lots"}))
        , testCase "renderProjectConfigSummary surfaces identity and budget" $ do
            let summary = renderProjectConfigSummary hostCfg
            assertBool "names the project" ("project:" `isInfixOfS` summary)
            assertBool "names the dockerfile" ("docker/Dockerfile" `isInfixOfS` summary)
            assertBool "names the ha replicas" ("ha-replicas:" `isInfixOfS` summary)
            assertBool "names the served message" ("message:" `isInfixOfS` summary)
            assertBool "surfaces the message value" ("Hello, world!" `isInfixOfS` summary)
            assertBool "surfaces the project identity" ("project:      hostbootstrap-demo" `isInfixOfS` summary)
            assertBool "surfaces the resource budget" ("resources:    cpu=6 memory=10GiB storage=80GiB" `isInfixOfS` summary)
        , testCase "projectImageTag is <project>:local" $
            projectImageTag hostCfg @?= "hostbootstrap-demo:local"
        , -- @--pull@ is part of the contract, not an incidental flag: without it a
          -- host that once built the rolling tag locally would build FROM that
          -- stale image and never notice (\194\167 FF).
          testCase "dockerBuildArgs pulls, then builds the dockerfile FROM the base, tagged, from ." $
            dockerBuildArgs hostCfg "base:tag"
                @?= ["build", "--pull", "-f", "docker/Dockerfile", "--build-arg", "BASE_IMAGE=base:tag", "-t", "hostbootstrap-demo:local", "."]
        , testCase "the sole project resource value projects to a provider envelope" $
            envelopeOfResources hostCfg.resources @?= ResourceEnvelope 6 "10GiB" "80GiB"
        , testCase "command authority narrows across the host -> service projection" $ do
            vm <- expectRight (deriveProjectConfigForKind VMOrchestrator hostCfg "/vm/demo")
            serviceCfg <- expectRight (deriveProjectConfigForKind ClusterService vm "/srv/demo")
            commandAllowed (context hostCfg) HostOrchestratorCommand @?= True
            commandAllowed (context serviceCfg) ServiceCommand @?= True
            commandAllowed (context serviceCfg) HostOrchestratorCommand @?= False
            assertBool "service keeps the kubernetes capability" (KubernetesAPI `elem` capabilities (context serviceCfg))
        , -- Type-level configuration validity (development_plan_standards § BB/§ O): an
          -- unworkable field is rejected at DECODE via the typed newtypes' validating
          -- 'FromDhall' (typed 'Quantity', bounded 'HaReplicas'/'Port'/'TimeoutSeconds',
          -- resource-floor 'Resources'), not accepted-then-failed at bring-up.
          testGroup
            "invalid config fields are rejected at decode"
            [ testCase "a valid Resources still decodes to the expected value" $ do
                r <- (Dhall.input Dhall.auto "{ cpu = 4, memory = \"8GiB\", storage = \"20GiB\" }" :: IO Resources)
                r @?= validResources 4 "8GiB" "20GiB"
            , testCase "a bad resource-quantity unit fails to decode" $
                assertDecodeFails "invalid resource quantity" (Dhall.input Dhall.auto "{ cpu = 4, memory = \"lots\", storage = \"20GiB\" }" :: IO Resources)
            , testCase "a below-floor cpu (0) fails to decode" $
                assertDecodeFails "resources.cpu must be at least 1" (Dhall.input Dhall.auto "{ cpu = 0, memory = \"8GiB\", storage = \"20GiB\" }" :: IO Resources)
            , testCase "haReplicas other than 1 fails to decode" $
                assertDecodeFails "haReplicas must be exactly 1" (Dhall.input Dhall.auto "{ haReplicas = 2 }" :: IO DeployConfig)
            , testCase "a valid haReplicas = 1 still decodes" $ do
                d <- (Dhall.input Dhall.auto "{ haReplicas = 1 }" :: IO DeployConfig)
                d @?= validDeployConfig 1
            , testCase "an out-of-range service port fails to decode" $
                assertDecodeFails "service port must be between 1 and 65535" (Dhall.input Dhall.auto "{ publicPort = 70000, acceleratorPort = 8081 }" :: IO WebServiceConfig)
            , testCase "a zero service port fails to decode" $
                assertDecodeFails "service port must be between 1 and 65535" (Dhall.input Dhall.auto "{ publicPort = 0, acceleratorPort = 8081 }" :: IO WebServiceConfig)
            , testCase "a request timeout above 30 fails to decode" $
                assertDecodeFails "requestTimeoutSeconds must be between 1 and 30" (Dhall.input Dhall.auto "{ requestTimeoutSeconds = 45 }" :: IO AcceleratorServiceConfig)
            , testCase "a request timeout of 0 fails to decode" $
                assertDecodeFails "requestTimeoutSeconds must be between 1 and 30" (Dhall.input Dhall.auto "{ requestTimeoutSeconds = 0 }" :: IO AcceleratorServiceConfig)
            , testCase "a valid web service config still decodes" $ do
                web <- (Dhall.input Dhall.auto "{ publicPort = 8080, acceleratorPort = 8081 }" :: IO WebServiceConfig)
                web @?= demoDefaultWebServiceConfig
            , testCase "a valid accelerator service config still decodes" $ do
                accelerator <- (Dhall.input Dhall.auto "{ requestTimeoutSeconds = 30 }" :: IO AcceleratorServiceConfig)
                accelerator @?= AcceleratorServiceConfig (validTimeoutSeconds 30)
            ]
        ]

{- | Type-check one compile-fail fixture against the demo sources, through the project's own @cabal exec@
package environment, so only the type checker runs and no object code is produced.
-}
compileFixture :: FilePath -> IO (ExitCode, String, String)
compileFixture fixture = do
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "cabal is not on the path") pure
    readProcessWithExitCode
        cabal
        ["exec", "--", "ghc-9.12.4", "-fno-code", "-isrc", "-XOverloadedStrings", fixture]
        ""

-- | A defaultless 'InitArgs' for a chosen role.
initArgsFor :: ContextKind -> InitArgs
initArgsFor kind =
    InitArgs
        { role = kind
        , alsoRoles = []
        , output = Nothing
        , sourceRoot = Just "/workspace/demo"
        , mCpu = Nothing
        , memory = Nothing
        , storage = Nothing
        , dockerfile = Nothing
        , haReplicas = Nothing
        , existingOutput = RefuseExistingOutput
        }

validResources :: Natural -> T.Text -> T.Text -> Resources
validResources resourceCpu resourceMemory resourceStorage =
    either (error . ("invalid test resources: " ++)) id $
        mkResources resourceCpu resourceMemory resourceStorage

validHaReplicas :: Natural -> HaReplicas
validHaReplicas =
    either (error . ("invalid test HA replicas: " ++)) id . mkHaReplicas

validDeployConfig :: Natural -> DeployConfig
validDeployConfig = DeployConfig . validHaReplicas

validPort :: Natural -> Port
validPort =
    either (error . ("invalid test port: " ++)) id . portFromNatural

validWebServiceConfig :: Natural -> Natural -> WebServiceConfig
validWebServiceConfig public accelerator =
    WebServiceConfig (PublicPort (validPort public)) (AcceleratorPort (validPort accelerator))

validTimeoutSeconds :: Natural -> TimeoutSeconds
validTimeoutSeconds =
    either (error . ("invalid test timeout: " ++)) id . mkTimeoutSeconds

validAcceleratorServiceConfig :: Natural -> AcceleratorServiceConfig
validAcceleratorServiceConfig =
    AcceleratorServiceConfig . validTimeoutSeconds

isInfixOfS :: String -> String -> Bool
isInfixOfS needle hay = T.pack needle `T.isInfixOf` T.pack hay

{- | Assert a Dhall decode is rejected by the refining decoder, not silently accepted, and that the
rejection carries the refinement's own text.
-}
assertDecodeFails :: forall a. (Show a) => String -> IO a -> IO ()
assertDecodeFails expected action = do
    result <- try action :: IO (Either (Dhall.ExtractErrors Src Void) a)
    case result of
        Left failure ->
            assertBool
                ("the decode rejection names " ++ show expected ++ ", got " ++ show failure)
                (expected `isInfixOfS` show failure)
        Right v -> assertFailure ("expected a decode rejection, but it decoded to " ++ show v)

expectRight :: Either String a -> IO a
expectRight = either assertFailure pure

-- | 'expectRight' for a structured project error.
expectDecoded :: (Show failure) => Either failure a -> IO a
expectDecoded = either (assertFailure . show) pure

{- | The operator-facing list of the demo's five compiled cases, written out as
literals. The production 'demoCases' ids are asserted equal to it, so a change to
the compiled set fails the suite instead of silently moving the expectation.
-}
demoCaseIds :: [CaseId]
demoCaseIds =
    map
        literalCaseId
        [ "pristine-bootstrap"
        , "web-build"
        , "e2e-tabs"
        , "registry-persistence"
        , "durable-readback"
        ]

literalCaseId :: T.Text -> CaseId
literalCaseId = either (error . show) id . mkCaseId

literalVariantId :: T.Text -> VariantId
literalVariantId = either (error . show) id . mkVariantId

allSelector :: CaseSelector
allSelector = either (error . show) id (parseCaseSelector (T.pack allCasesSelector))
