{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}

{- | The hostbootstrap-demo's own project-config shape and its in-process
decoder/renderer.

These types used to live in @hostbootstrap-core@'s @Config.Schema@. The core is
now generic over a project's config type (the 'ProjectCfg' class, coupled to the
core only through the embedded 'Context.BinaryContext'), so the **project** owns
its actual @<project>.dhall@ record. This module is the demo's instance: the
@ProjectConfig@ / @Resources@ / @DeployConfig@ / @TestConfig@ records, the
project-specific render/decode helpers, the child-projection logic, and — the one
place defaults live — the @InitArgs@ builders ('demoInit' / 'demoTestInit' /
'demoAssemble') the demo's 'HostBootstrap.CLI.ProjectSpec' threads in.
-}
module HostBootstrapDemo.Config (
    ProjectConfig (..),
    DeployConfig (..),
    Resources,
    cpu,
    memory,
    storage,
    mkResources,
    Quantity,
    quantityText,
    mkQuantity,
    HaReplicas,
    haReplicasNat,
    mkHaReplicas,
    Port,
    portNumber,
    portFromNatural,
    PublicPort (..),
    AcceleratorPort (..),
    TimeoutSeconds,
    timeoutSecondsNat,
    mkTimeoutSeconds,
    RunProfile (..),
    HarnessRunKey,
    mkHarnessRunKey,
    clusterProfileOf,
    demoHostDurableRoot,
    acceleratorPlacementForContext,
    objectStoreNodePort,
    registryNodePort,
    TestConfig (..),
    TestVariantConfig (..),
    demoDefaultTestVariants,
    demoFullSelections,
    ServiceType (..),
    WebServiceConfig (..),
    AcceleratorServiceConfig (..),
    configuredServiceVariant,
    maxAcceleratorRequestTimeoutSeconds,

    -- * Render / decode
    projectConfigCodec,
    productionProjectCodec,
    harnessProjectCodec,
    testConfigCodec,
    renderDhallText,
    renderProjectConfig,
    decodeProjectConfigText,
    decodeProjectConfigFile,
    projectConfigSchemaText,
    renderProjectConfigSummary,
    canonicalDemoConfigProjection,
    renderTestConfig,
    decodeTestConfigText,
    decodeTestConfigFile,
    testConfigSchemaText,

    -- * Resource conversions
    envelopeOfResources,

    -- * Construction
    projectConfigForRole,
    projectConfigFromContext,
    projectLeafConfigFromContext,
    deriveProjectConfigForKind,
    defaultTestConfig,

    -- * Defaults (the one place defaults live)
    demoDefaultResources,
    demoDefaultDeployConfig,
    demoDefaultDockerfile,
    demoDefaultMessage,
    demoDefaultWebServiceConfig,
    demoDefaultAcceleratorServiceConfig,
    demoDefaultProjectConfig,

    -- * InitArgs builders (threaded into the demo's ProjectSpec)
    demoInit,
    demoTestInit,
    demoAssemble,
    demoHarnessConfig,
)
where

import Control.Monad (foldM)
import Data.Bifunctor (first)
import Data.Char (toLower)
import Data.Either (fromRight)
import Data.Functor.Contravariant (contramap)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import Dhall (Encoder, FromDhall (autoWith), InputNormalizer, ToDhall (injectWith))
import qualified Dhall
import Dhall.Marshal.Decode (Decoder (Decoder, expected, extract), extractError, fromMonadic, toMonadic)
import GHC.Generics (Generic)
import HostBootstrap.Cluster.Budget (BudgetCfg (budgetResourceEnvelope))
import HostBootstrap.Cluster.Cordon (parseQuantity, renderQuantityError)
import HostBootstrap.Cluster.Lifecycle (AcceleratorDaemonPlacement (HostResidentDaemon, InClusterDaemon), ClusterProfile (Production), mkTestCaseProfile, profileDataSegments)
import HostBootstrap.Config.Class (
    AssemblyRequest (..),
    ConfigAssembly,
    FullSelection,
    FullSelectionError,
    ProjectCfg (..),
    TestCfg (..),
    failConfigAssembly,
    mkFullSelection,
    pureConfigAssembly,
    withProjectCodec,
 )
import qualified HostBootstrap.Config.Class as Config
import HostBootstrap.Config.Vocab (harnessConfigAuthorityNamesRun, harnessRunName)
import HostBootstrap.Context (BinaryContext)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Dhall.Gen (
    CodecWitness,
    autoCodecWitness,
    codecSchemaText,
    decodeFile,
    decodeText,
    mkCodecWitness,
    renderHoistedValue,
    renderValue,
    requireCodecWitness,
 )
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.Harness (
    CaseId,
    TestMatrix,
    TestMatrixError (InvalidVariantDeclaration),
    mkTestMatrix,
    mkVariantId,
    variantDraft,
    variantDraftId,
    variantDraftValue,
 )
import HostBootstrap.Network (Port, mkPort, portNumber)
import HostBootstrap.Substrate (Substrate, SubstrateName (WindowsCpu), substrateName)
import Numeric.Natural (Natural)
import qualified System.FilePath.Posix as Posix

{- | Refine a base 'Decoder' at DECODE time (development_plan_standards § BB/§ O):
decode the underlying value, then validate it, failing the Dhall **extract** (not a
runtime @die@) when it violates the contract — so an unworkable @<project>.dhall@ /
@test.dhall@ is rejected at decode rather than accepted-then-failed at bring-up. The
matching 'ToDhall' stays transparent (each newtype encodes its underlying
@Text@/@Natural@ via @deriving newtype ToDhall@), so the reflected @service schema@
and the golden are **unchanged**: these types are decode-time refinements only.
-}
refiningDecoder :: Decoder a -> (a -> Either String b) -> Decoder b
refiningDecoder base refine =
    Decoder
        { extract = \expr -> fromMonadic $ do
            a <- toMonadic (extract base expr)
            either (toMonadic . extractError . T.pack) Right (refine a)
        , expected = expected base
        }

{- | A typed Kubernetes-style resource quantity (memory / storage). Its hidden
constructor and 'mkQuantity' validate through the one canonical
'parseQuantity', so neither decoded nor programmatically assembled config can
carry a bad unit. The transparent 'ToDhall' encodes the underlying 'Text', so
the schema is unchanged.
-}
newtype Quantity = Quantity Text
    deriving stock (Eq)
    deriving newtype (Show, ToDhall)

-- | The validated quantity's text. A function rather than a field label, so record update cannot bypass 'mkQuantity'.
quantityText :: Quantity -> Text
quantityText (Quantity text) = text

mkQuantity :: Text -> Either String Quantity
mkQuantity value =
    case parseQuantity value of
        Right _ -> Right (Quantity value)
        Left err ->
            Left
                ( "invalid resource quantity "
                    ++ show (T.unpack value)
                    ++ ": "
                    ++ renderQuantityError err
                )

instance FromDhall Quantity where
    autoWith n = refiningDecoder (autoWith n) mkQuantity

{- | @haReplicas@ bounded to the demo's single-HA invariant (**exactly 1**): the
'FromDhall' and public smart constructor reject every other value. There is no
'Num' instance: callers cannot bypass the refinement with an overloaded
literal.
-}
newtype HaReplicas = HaReplicas Natural
    deriving stock (Eq)
    deriving newtype (Show, Ord, ToDhall)

-- | The validated replica count (always 1); a function so record update cannot bypass 'mkHaReplicas'.
haReplicasNat :: HaReplicas -> Natural
haReplicasNat (HaReplicas replicas) = replicas

mkHaReplicas :: Natural -> Either String HaReplicas
mkHaReplicas replicas
    | replicas == 1 = Right (HaReplicas replicas)
    | otherwise = Left ("haReplicas must be exactly 1 (the demo runs a single HA replica), got " ++ show replicas)

instance FromDhall HaReplicas where
    autoWith n = refiningDecoder (autoWith n) mkHaReplicas

{- | Admit a decoded or literal 'Natural' as a core 'Port', the one definition of the TCP port range.
The bound is checked before the narrowing so an enormous literal cannot wrap into range.
-}
portFromNatural :: Natural -> Either String Port
portFromNatural port
    | port <= 65535, Just admitted <- mkPort (fromIntegral port) = Right admitted
    | otherwise = Left ("service port must be between 1 and 65535, got " ++ show port)

-- | Decode a port through 'portFromNatural', so 1..65535 is refused at decode.
portDecoder :: InputNormalizer -> Decoder Port
portDecoder n = refiningDecoder (autoWith n) portFromNatural

-- | Encode a port as its 'Natural', leaving the Dhall schema unchanged.
portEncoder :: InputNormalizer -> Encoder Port
portEncoder n = contramap (fromIntegral . portNumber :: Port -> Natural) (injectWith n)

{- | The port the public HTTP listener binds, a distinct role type over the bounded 'Port' so the
two listeners cannot be swapped without a type error. Decoded through 'Port', so 1..65535 is
enforced at decode.
-}
newtype PublicPort = PublicPort {publicPortValue :: Port}
    deriving stock (Eq, Show)

instance FromDhall PublicPort where
    autoWith n = PublicPort <$> portDecoder n

instance ToDhall PublicPort where
    injectWith n = contramap publicPortValue (portEncoder n)

-- | The port the private daemon-ingress listener binds; see 'PublicPort'.
newtype AcceleratorPort = AcceleratorPort {acceleratorPortValue :: Port}
    deriving stock (Eq, Show)

instance FromDhall AcceleratorPort where
    autoWith n = AcceleratorPort <$> portDecoder n

instance ToDhall AcceleratorPort where
    injectWith n = contramap acceleratorPortValue (portEncoder n)

-- | The accelerator request timeout bounded to @1..30@ seconds.
newtype TimeoutSeconds = TimeoutSeconds Natural
    deriving stock (Eq)
    deriving newtype (Show, Ord, ToDhall)

-- | The validated timeout; a function so record update cannot bypass 'mkTimeoutSeconds'.
timeoutSecondsNat :: TimeoutSeconds -> Natural
timeoutSecondsNat (TimeoutSeconds seconds) = seconds

mkTimeoutSeconds :: Natural -> Either String TimeoutSeconds
mkTimeoutSeconds timeoutSeconds
    | timeoutSeconds >= 1 && timeoutSeconds <= maxAcceleratorRequestTimeoutSeconds =
        Right (TimeoutSeconds timeoutSeconds)
    | otherwise = Left ("requestTimeoutSeconds must be between 1 and 30, got " ++ show timeoutSeconds)

instance FromDhall TimeoutSeconds where
    autoWith n = refiningDecoder (autoWith n) mkTimeoutSeconds

{- | The per-project resource budget. @memory@/@storage@ are typed 'Quantity's
(unit-validated at decode). A custom 'FromDhall' additionally enforces the resource
floor (@cpu ≥ 1@) so a below-floor budget is rejected at decode, not accepted then
failed at bring-up (§ BB). 'ToDhall' is the transparent generic derivation (the Dhall
type stays @{ cpu : Natural, memory : Text, storage : Text }@).
-}
data Resources = Resources
    { resourcesCpu :: Natural
    , resourcesMemory :: Quantity
    , resourcesStorage :: Quantity
    }
    deriving stock (Eq, Show, Generic)

-- | The CPU count; a function so record update cannot bypass 'mkResources'.
cpu :: Resources -> Natural
cpu = resourcesCpu

-- | The memory quantity; see 'cpu'.
memory :: Resources -> Quantity
memory = resourcesMemory

-- | The storage quantity; see 'cpu'.
storage :: Resources -> Quantity
storage = resourcesStorage

instance ToDhall Resources where
    injectWith _ =
        Dhall.genericToDhallWith
            Dhall.defaultInterpretOptions
                { Dhall.fieldModifier = \label -> case T.stripPrefix "resources" label >>= T.uncons of
                    Just (initial, rest) -> T.cons (toLower initial) rest
                    Nothing -> label
                }

mkResources :: Natural -> Text -> Text -> Either String Resources
mkResources resourceCpu resourceMemory resourceStorage
    | resourceCpu < 1 = Left "resources.cpu must be at least 1 (the lifecycle resource floor)"
    | otherwise =
        Resources resourceCpu
            <$> mkQuantity resourceMemory
            <*> mkQuantity resourceStorage

instance FromDhall Resources where
    autoWith n = refiningDecoder base validate
      where
        base =
            Dhall.record
                ( Resources
                    <$> Dhall.field "cpu" (autoWith n)
                    <*> Dhall.field "memory" (autoWith n)
                    <*> Dhall.field "storage" (autoWith n)
                )
        validate r
            | cpu r >= 1 = Right r
            | otherwise = Left "resources.cpu must be at least 1 (the lifecycle resource floor)"

{- | Project deployment knobs that are authored at the host level and projected
into narrower child configs when a boundary is crossed.
-}
newtype DeployConfig = DeployConfig
    { haReplicas :: HaReplicas
    }
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

{- | One declared configuration variant of the demo's test matrix.

The name is the variant's reporting identity and the message is what the served
config carries, so a passing run proves the rendered page is config-driven: two
variants that differ only in this field must render two different pages. Both
are ordinary Dhall fields, which is what makes the variant set editable without
a Haskell change.
-}
data TestVariantConfig = TestVariantConfig
    { variantName :: Text
    , variantMessage :: Text
    }
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

{- | The per-project @test.dhall@ shape (development_plan_standards § Z): the
**test-config resource overrides** (@testResources@) projected into the test stack's config, and the
declared variant set (@testVariants@). The file is generated by @test init@ and read by @test run@
(which builds the run config from it).

@testVariants@ is what makes the matrix a projection of configuration rather
than of Haskell source (the worked-demo phase): adding a third variant is an
edit to the generated @\<project\>.test.dhall@, and every declaration is
validated before the run mutates anything.
-}
data TestConfig = TestConfig
    { testResources :: Resources
    , testVariants :: [TestVariantConfig]
    }
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

instance TestCfg TestConfig where
    type TestVariant TestConfig = Text
    projectTestMatrix = demoTestMatrix
    projectFullSelections _ _ = demoFullSelections

{- | Parameters owned by the demo's web service variant. They are deliberately
part of the Dhall ADT payload rather than hidden in the handler registry. The
ports are bounded 'Port's (1..65535 at decode).
-}
data WebServiceConfig = WebServiceConfig
    { publicPort :: PublicPort
    , acceleratorPort :: AcceleratorPort
    }
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

-- | Parameters owned by the accelerator daemon variant.
newtype AcceleratorServiceConfig = AcceleratorServiceConfig
    { requestTimeoutSeconds :: TimeoutSeconds
    }
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

-- | Maximum worker deadline; the web dispatch deadline adds a ten-second cleanup/transport margin.
maxAcceleratorRequestTimeoutSeconds :: Natural
maxAcceleratorRequestTimeoutSeconds = 30

-- | The closed service family used by role-wire/schema projections.
data ServiceType
    = Web WebServiceConfig
    | Accelerator AcceleratorServiceConfig
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

-- The retained profile makes projection total after construction or decoding.
data HarnessRunKey = HarnessRunKey Text ClusterProfile
    deriving stock (Eq, Show)

mkHarnessRunKey :: Text -> Either String HarnessRunKey
mkHarnessRunKey value = HarnessRunKey value <$> first show (mkTestCaseProfile value)

instance FromDhall HarnessRunKey where
    autoWith n = refiningDecoder (autoWith n) mkHarnessRunKey

instance ToDhall HarnessRunKey where
    injectWith n = contramap (\(HarnessRunKey value _) -> value) (injectWith n)

{- | Which lifecycle profile the stack this config describes belongs to.

This field carries a run's config-level identity: production assembly writes
'ProductionRun', harness assembly writes 'HarnessRun' carrying that run's name,
and 'clusterProfileOf' turns it into the core's 'ClusterProfile'. Because it is
an ordinary field of the config the parent streams to each child frame, the
container frame resolves the same profile the host frame did rather than
re-deciding. The demo's digest-checked exact-plan projection joins this
descriptive profile/root input to the retained plan slices before lifecycle
consumer adoption.
-}
data RunProfile
    = ProductionRun
    | HarnessRun HarnessRunKey
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

{- | The supported project-local config shape.

Project identity is deliberately not a top-level field; it is derived by the
bootstrapper from the Cabal file. Runtime identity is part of the nested
context and is validated against the derived project/binary name before
normal command dispatch.
-}
data ProjectConfig scope = ProjectConfig
    { dockerfile :: Text
    , resources :: Resources
    , context :: BinaryContext
    , deploy :: DeployConfig
    , message :: Text
    , runProfile :: RunProfile
    , webServiceConfig :: WebServiceConfig
    , acceleratorServiceConfig :: AcceleratorServiceConfig
    }
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

{- | The cluster profile this config's stack resolves under.

A harness run's cluster name and removable state derive from its own run
identity, so two runs never collide and neither touches the production cluster
or the durable root. Local publication is a later runtime-owned result and is
not part of this configuration.
-}
clusterProfileOf :: ProjectConfig scope -> ClusterProfile
clusterProfileOf cfg = case runProfile cfg of
    ProductionRun -> Production
    HarnessRun (HarnessRunKey _ profile) -> profile

{- | The stable cluster-internal S3 NodePort. The runtime exposure operation
maps this target to an independently assigned loopback endpoint before the
container-frame client creates the registry bucket.
-}
objectStoreNodePort :: Int
objectStoreNodePort = 30900

{- | The registry's stable cluster-internal NodePort. The Service and the semantic
exposure intent both read it from here; only the runtime-owned relay supplies the
loopback endpoint.
-}
registryNodePort :: Int
registryNodePort = 30500

{- | Where the accelerator daemon runs on this lane, or 'Nothing' when the lane runs none.

'Nothing' exactly when 'HostBootstrapDemo.Accelerator.Daemon.acceleratorBackendForSubstrate'
refuses the substrate (@windows-cpu@, whose chain carries no accelerator step), so a lane with
no daemon publishes no accelerator ingress. Otherwise the placement is the one the context
selects: in the cluster for the explicit Linux GPU container and beneath an Incus VM, and on the
host for the rest. The substrate is the lane's own, as the bootstrapper stated it, and is never
re-derived from the context.
-}
acceleratorPlacementForContext :: Substrate -> Context.BinaryContext -> Maybe AcceleratorDaemonPlacement
acceleratorPlacementForContext sub ctx
    | substrateName sub == WindowsCpu = Nothing
    | Context.isExplicitLinuxGpuContainer ctx = Just InClusterDaemon
    | Context.IncusVMProvider `elem` providers = Just InClusterDaemon
    | otherwise = Just HostResidentDaemon
  where
    providers = map Context.topologyProvider (Context.topologyFrames ctx)

{- | The demo's 'ProjectCfg' instance: the core reaches the embedded context
through one read-only projection and otherwise never touches the demo's fields.
-}
instance ProjectCfg ProjectConfig where
    withProductionProjectCodec =
        withProjectCodec
            "HostBootstrapDemo.ProjectConfig/Production"
            productionProjectCodec
    withHarnessProjectCodec authority =
        withProjectCodec
            "HostBootstrapDemo.ProjectConfig/Harness"
            (harnessProjectCodec (harnessConfigAuthorityNamesRun authority))
    cfgContext = context
    cfgResourceEnvelope = Just . envelopeOfResources . resources

{- | The plan-level budget reads the envelope 'cfgResourceEnvelope' projects into
every step execution.
-}
instance BudgetCfg ProjectConfig where
    budgetResourceEnvelope = envelopeOfResources . resources

configuredServiceVariant :: ProjectConfig scope -> Either String String
configuredServiceVariant cfg =
    case Context.contextKind (context cfg) of
        Context.ClusterService ->
            validateServiceType (Web (webServiceConfig cfg))
        Context.Daemon ->
            validateServiceType (Accelerator (acceleratorServiceConfig cfg))
        _ -> Left "service selection requires a ClusterService or Daemon leaf context"

validateServiceType :: ServiceType -> Either String String
validateServiceType (Web (WebServiceConfig public accelerator))
    -- The ranges are enforced where the ports are decoded; only the cross-field distinctness remains.
    | publicPortValue public == acceleratorPortValue accelerator = Left "Web publicPort and acceleratorPort must be distinct"
    | otherwise = Right "web"
validateServiceType (Accelerator (AcceleratorServiceConfig timeoutSeconds))
    | timeoutSecondsNat timeoutSeconds < 1 = Left "Accelerator requestTimeoutSeconds must be positive"
    | timeoutSecondsNat timeoutSeconds > maxAcceleratorRequestTimeoutSeconds = Left "Accelerator requestTimeoutSeconds must not exceed 30"
    | otherwise = Right "accelerator"

{- | Render a project-local config to Dhall source text, hoisting the repeated
vocabulary unions into top-level @let@ bindings.
-}
renderProjectConfig :: ProjectConfig scope -> Text
renderProjectConfig = renderHoistedValue projectConfigCodec Context.vocabUnions

{- | The canonical host durable root of the run this configuration describes: its
source root under the cluster profile's own data segments. The one place the
fold lives, read by the exact-plan projection and its authoring-time counterpart.
-}
demoHostDurableRoot :: ProjectConfig scope -> FilePath
demoHostDurableRoot cfg =
    foldl (Posix.</>) (T.unpack (Context.sourceRoot (context cfg))) (profileDataSegments (clusterProfileOf cfg))

{- | Project only the demo fields consumed by cluster/workload planning, after
proving that this value re-renders to the exact configuration digest retained
by the admitted plan.  The tuple deliberately introduces no second config
contract: its members remain the project's existing refined values.
-}
canonicalDemoConfigProjection ::
    Text ->
    ProjectConfig scope ->
    Either String (Resources, Natural, Port, Port, [(Text, Int)], FilePath)
canonicalDemoConfigProjection retainedDigest cfg
    | observedDigest /= retainedDigest =
        Left
            ( "demo plan slices: canonical config digest mismatch; retained "
                ++ T.unpack retainedDigest
                ++ ", rendered "
                ++ T.unpack observedDigest
            )
    | otherwise =
        Right
            ( resources cfg
            , haReplicasNat (haReplicas (deploy cfg))
            , publicPortValue (publicPort (webServiceConfig cfg))
            , acceleratorPortValue (acceleratorPort (webServiceConfig cfg))
            , [("registry", registryNodePort), ("web", 30080), ("object-store", objectStoreNodePort), ("accelerator", 30081)]
            , demoHostDurableRoot cfg
            )
  where
    observedDigest =
        childConfigDigest
            (TextEncoding.encodeUtf8 (renderProjectConfig cfg <> "\n"))

-- | The one admitted decoder/encoder pair for the project-local config.
projectConfigCodec :: CodecWitness (ProjectConfig scope)
projectConfigCodec =
    requireCodecWitness "HostBootstrapDemo.ProjectConfig" autoCodecWitness

{- | The Production wire codec: the base codec refined to admit only 'ProductionRun'.
The refinement is the same decode-time check the other refined values use, so a
Harness-profiled config cannot be admitted as Production authority.
-}
productionProjectCodec :: CodecWitness (ProjectConfig scope)
productionProjectCodec =
    profileCodec "HostBootstrapDemo.ProjectConfig/Production" $ \case
        ProductionRun -> Right ()
        HarnessRun _ -> Left "the Production codec admits only ProductionRun"

{- | The Harness wire codec: the base codec refined to admit only a 'HarnessRun'
naming the run its authority was minted for.  The instance supplies the verdict
from 'HostBootstrap.Config.Vocab.harnessConfigAuthorityNamesRun', so the
authority never yields its name.
-}
harnessProjectCodec :: (Text -> Bool) -> CodecWitness (ProjectConfig scope)
harnessProjectCodec namesRun =
    profileCodec "HostBootstrapDemo.ProjectConfig/Harness" $ \case
        ProductionRun -> Left "the Harness codec admits only HarnessRun"
        HarnessRun (HarnessRunKey name _)
            | namesRun name -> Right ()
            | otherwise -> Left "the Harness codec admits only the run its authority names"

profileCodec :: String -> (RunProfile -> Either String ()) -> CodecWitness (ProjectConfig scope)
profileCodec label admit =
    requireCodecWitness label $
        mkCodecWitness (refiningDecoder Dhall.auto keepIfAdmitted) Dhall.inject
  where
    keepIfAdmitted cfg = cfg <$ admit (runProfile cfg)

-- | The one admitted decoder/encoder pair for @test.dhall@.
testConfigCodec :: CodecWitness TestConfig
testConfigCodec =
    requireCodecWitness "HostBootstrapDemo.TestConfig" (autoCodecWitness @TestConfig)

textCodec :: CodecWitness Text
textCodec =
    requireCodecWitness "Text" (autoCodecWitness @Text)

-- | Render a Dhall @Text@ literal using Dhall's own encoder.
renderDhallText :: Text -> Text
renderDhallText = renderValue textCodec

-- | Decode a project-local config from Dhall source text.
decodeProjectConfigText :: Text -> IO (ProjectConfig scope)
decodeProjectConfigText = decodeText projectConfigCodec

-- | Decode a project-local config from a @<project>.dhall@ file.
decodeProjectConfigFile :: FilePath -> IO (ProjectConfig scope)
decodeProjectConfigFile = decodeFile projectConfigCodec

-- | The reflected Dhall type accepted by the project-local config decoder.
projectConfigSchemaText :: Text
projectConfigSchemaText = codecSchemaText projectConfigCodec

-- | The reflected Dhall type the @test.dhall@ decoder accepts.
testConfigSchemaText :: Text
testConfigSchemaText = codecSchemaText testConfigCodec

-- | Render a @test.dhall@ to deterministic Dhall source via its @ToDhall@ embedding.
renderTestConfig :: TestConfig -> Text
renderTestConfig = renderValue testConfigCodec

-- | Decode a @test.dhall@.
decodeTestConfigFile :: FilePath -> IO TestConfig
decodeTestConfigFile = decodeFile testConfigCodec

-- | Decode a @test.dhall@ from Dhall source text.
decodeTestConfigText :: Text -> IO TestConfig
decodeTestConfigText = decodeText testConfigCodec

{- | The variant set @test init@ writes. Two variants that differ only in the
served message, so a passing run proves the page really is config-driven; an
operator adds a third by editing the generated file.
-}
demoDefaultTestVariants :: [TestVariantConfig]
demoDefaultTestVariants =
    [ TestVariantConfig{variantName = "hello-world", variantMessage = demoDefaultMessage}
    , TestVariantConfig{variantName = "hello-universe", variantMessage = "Hello, Universe!"}
    ]

{- | The default @test.dhall@: the resource override @testResources@ (seeded from the given resources)
plus the demo's two default variants.
-}
defaultTestConfig :: Resources -> TestConfig
defaultTestConfig res =
    TestConfig{testResources = res, testVariants = demoDefaultTestVariants}

-- | Convert user-facing resources into the runtime authority envelope.
envelopeOfResources :: Resources -> Context.ResourceEnvelope
envelopeOfResources (Resources resourceCpu resourceMemory resourceStorage) =
    Context.ResourceEnvelope
        { Context.cpu = resourceCpu
        , Context.memory = quantityText resourceMemory
        , Context.storage = quantityText resourceStorage
        }

{- | Build a project-local config for a selected local role. The @message@ is
the config-driven worked example the webservice serves (the worked-demo phase).
-}
projectConfigForRole ::
    Text ->
    Text ->
    Text ->
    Text ->
    Resources ->
    DeployConfig ->
    Text ->
    Context.ContextKind ->
    ProjectConfig scope
projectConfigForRole projectName binaryName root cfgDockerfile cfgResources cfgDeploy cfgMessage kind =
    ProjectConfig
        { dockerfile = cfgDockerfile
        , resources = cfgResources
        , context =
            Context.contextForKind
                projectName
                binaryName
                root
                kind
        , deploy = cfgDeploy
        , message = cfgMessage
        , runProfile = ProductionRun
        , webServiceConfig = demoDefaultWebServiceConfig
        , acceleratorServiceConfig = demoDefaultAcceleratorServiceConfig
        }

{- | Wrap an already-derived context in the project-local config shape. This is the one
projection that decides which parent fields a derived frame keeps; the leaf projection
('projectLeafConfigFromContext') is this projection with one field replaced.

Kept verbatim from the parent: @dockerfile@, @resources@ (the parent's whole resource
envelope; a frame that is not a leaf is not sized below its parent), @deploy@, @message@
(so every child frame carries the same served message), @runProfile@ (so a child
resolves the same cluster plan), and the @webServiceConfig@ and
@acceleratorServiceConfig@ values. Replaced: the @context@.

The delivered file is a frame's configuration, not its authority: @service run@ takes its
authority only from the narrowed role wire it decodes, never from the fields kept here.
-}
projectConfigFromContext :: ProjectConfig parentScope -> Context.BinaryContext -> ProjectConfig scope
projectConfigFromContext
    ProjectConfig
        { dockerfile = parentDockerfile
        , resources = parentResources
        , deploy = parentDeploy
        , message = parentMessage
        , runProfile = parentRunProfile
        , webServiceConfig = parentWebServiceConfig
        , acceleratorServiceConfig = parentAcceleratorServiceConfig
        }
    cfgContext' =
        ProjectConfig
            { dockerfile = parentDockerfile
            , resources = parentResources
            , context = cfgContext'
            , deploy = parentDeploy
            , message = parentMessage
            , -- The run's profile crosses every boundary with it, so a child frame
              -- resolves the same cluster plan the parent did.
              runProfile = parentRunProfile
            , webServiceConfig = parentWebServiceConfig
            , acceleratorServiceConfig = parentAcceleratorServiceConfig
            }

{- | The configuration delivered to a service or daemon leaf: 'projectConfigFromContext'
with the leaf's own sized @resources@ in place of the parent's envelope.

A leaf keeps what 'projectConfigFromContext' lists except the run profile
(@dockerfile@, @deploy@, @message@, and the two service configs) and replaces the
@context@, @runProfile@ with 'ProductionRun', and @resources@ with the quantity the caller derived for that leaf from the
cluster partition ('HostBootstrapDemo.ClusterConfig.demoWebReplicaResources' for the
web service, 'HostBootstrapDemo.ClusterConfig.demoDaemonLeafResources' for the
accelerator daemon).  The parent must be the frame's own configuration, never an
already-sized leaf, so a quantity is never narrowed twice.  @service run@ authority comes
only from the narrowed role wire, never from this file.

A service plans no cluster and reads this file with the Production codec, so a
Harness run's profile does not travel into it.
-}
projectLeafConfigFromContext :: Resources -> ProjectConfig parentScope -> Context.BinaryContext -> ProjectConfig scope
projectLeafConfigFromContext leafResources parent leafContext =
    (projectConfigFromContext parent leafContext){resources = leafResources, runProfile = ProductionRun}

-- | Project a parent config into a narrower child config for a boundary crossing.
deriveProjectConfigForKind ::
    Context.ContextKind ->
    ProjectConfig scope ->
    Text ->
    Either String (ProjectConfig scope)
deriveProjectConfigForKind kind parent root
    | kind `notElem` Context.childContextKinds parentContext = Left notAllowedMessage
    | otherwise =
        case kind of
            Context.HostOrchestrator ->
                Left "project config: host-orchestrator is not a child context"
            Context.VMOrchestrator ->
                projected (Context.deriveVMContext parentContext root)
            Context.VMProjectContainer ->
                projected (Context.deriveContainerContext parentContext root)
            Context.ImageBuildContainer ->
                Left "project config: image-build-container is not a child context"
            Context.ClusterService ->
                projected (Context.deriveServiceContext parentContext root)
            Context.Daemon ->
                projected (Context.deriveDaemonContext parentContext root)
            Context.OneShotJob ->
                projected (Context.deriveOneShotContext parentContext root)
            Context.TestHarness ->
                projected (Context.deriveTestHarnessContext parentContext root)
  where
    parentContext = context parent
    projected = Right . projectConfigFromContext parent
    notAllowedMessage =
        "project config: child context "
            <> show kind
            <> " is not allowed in "
            <> show (Context.contextKind parentContext)

-- | A short human-readable summary of a decoded project-local config.
renderProjectConfigSummary :: ProjectConfig scope -> String
renderProjectConfigSummary
    cfg@ProjectConfig
        { dockerfile = cfgDockerfile
        , resources = cfgResources
        , context = cfgContext'
        , deploy = cfgDeploy
        , message = cfgMessage
        } =
        T.unpack (T.unlines summaryLines)
      where
        summaryLines =
            [ "project:      " <> Context.project cfgContext'
            , "binary:       " <> Context.binary cfgContext'
            , "dockerfile:   " <> cfgDockerfile
            , "context-kind: " <> T.pack (show (Context.contextKind cfgContext'))
            , "role:         " <> Context.roleName cfgContext'
            , "resources:    " <> resourcesSummary
            , "ha-replicas:  " <> T.pack (show cfgDeploy.haReplicas)
            , "message:      " <> cfgMessage
            , "service:      " <> T.pack (fromRight "none" (configuredServiceVariant cfg))
            ]
        resourcesSummary =
            T.concat
                [ "cpu="
                , T.pack (show (cpu cfgResources))
                , " memory="
                , quantityText (memory cfgResources)
                , " storage="
                , quantityText (storage cfgResources)
                ]

-- ---------------------------------------------------------------------------
-- Defaults + InitArgs builders (the one place config defaults live).
-- ---------------------------------------------------------------------------

-- | The demo project name, derived from the Cabal file.
demoProjectName :: Text
demoProjectName = "hostbootstrap-demo"

{- | The demo's resource defaults (the full-lifecycle ceiling: cpu 6 / 10GiB /
80GiB). Core ships **no** resource defaults; this is the demo's.
-}
demoDefaultResources :: Resources
demoDefaultResources = builtIn "default resources" (mkResources 6 "10GiB" "80GiB")

-- | The demo's deploy defaults (one HA replica). Core ships no deploy defaults.
demoDefaultDeployConfig :: DeployConfig
demoDefaultDeployConfig = DeployConfig{haReplicas = builtIn "default HA replicas" (mkHaReplicas 1)}

-- | The demo's default Dockerfile path. Core ships no Dockerfile default.
demoDefaultDockerfile :: Text
demoDefaultDockerfile = "docker/Dockerfile"

{- | The demo's default served @message@ (the config-driven worked example, the worked-demo phase): @project init@ seeds it, the webservice reads it from its mounted config and
serves it, and the SPA renders it in the @#message@ element. Core ships none.
-}
demoDefaultMessage :: Text
demoDefaultMessage = "Hello, world!"

demoDefaultWebServiceConfig :: WebServiceConfig
demoDefaultWebServiceConfig =
    WebServiceConfig
        (builtIn "default public port" (PublicPort <$> portFromNatural 8080))
        (builtIn "default accelerator port" (AcceleratorPort <$> portFromNatural 8081))

demoDefaultAcceleratorServiceConfig :: AcceleratorServiceConfig
demoDefaultAcceleratorServiceConfig =
    AcceleratorServiceConfig
        (builtIn "default accelerator timeout" (mkTimeoutSeconds 30))

builtIn :: String -> Either String a -> a
builtIn label =
    either (error . (("invalid " ++ label ++ ": ") ++)) id

{- | Canonical secret-free value used only for the separately named full-schema
Production/Harness artifacts. Runtime config still comes from assembly.
-}
demoDefaultProjectConfig :: ProjectConfig scope
demoDefaultProjectConfig =
    projectConfigForRole
        demoProjectName
        demoProjectName
        "."
        demoDefaultDockerfile
        demoDefaultResources
        demoDefaultDeployConfig
        demoDefaultMessage
        Context.HostOrchestrator

{- | The demo's @init@ builder: interpret the parsed 'InitArgs' into a concrete
'ProjectConfig', supplying the demo's defaults for every omitted knob. This is
the **only** default-bearing function (core ships none). Reused by @project init@
/ @service init@ and by 'demoAssemble' (so the harness generates its run config
through the same builder production uses).
-}
demoInit :: Config.InitArgs -> Either String (ProjectConfig scope)
demoInit = demoInitWithMessage demoDefaultMessage

{- | The message-parameterized 'demoInit': interpret the parsed 'InitArgs' with an
explicit served @message@ (the default-bearing 'demoInit' supplies
'demoDefaultMessage'; the harness's second variant supplies its own, the worked-demo phase).
-}
demoInitWithMessage :: Text -> Config.InitArgs -> Either String (ProjectConfig scope)
demoInitWithMessage cfgMessage args = do
    cfgResources <-
        mkResources
            (fromMaybe (cpu demoDefaultResources) args.mCpu)
            (fromMaybe (quantityText (memory demoDefaultResources)) args.memory)
            (fromMaybe (quantityText (storage demoDefaultResources)) args.storage)
    replicas <-
        maybe
            (Right demoDefaultDeployConfig.haReplicas)
            mkHaReplicas
            args.haReplicas
    let cfgDeploy = DeployConfig{haReplicas = replicas}
        cfgDockerfile = fromMaybe demoDefaultDockerfile args.dockerfile
        root = fromMaybe "." args.sourceRoot
        baseCfg =
            projectConfigForRole
                demoProjectName
                demoProjectName
                (T.pack root)
                cfgDockerfile
                cfgResources
                cfgDeploy
                cfgMessage
                args.role
    -- A refused extra role stops assembly (§ 15.9): `--also-role` is operator
    -- input, so a placement that cannot hold a role must fail rather than
    -- silently produce a config that reads as authorized.
    finalContext <-
        first Context.contextErrorMessage $
            foldM (flip Context.addRole) baseCfg.context args.alsoRoles
    pure baseCfg{context = finalContext}

{- | The demo's @test init@ builder: a 'TestConfig' seeded from the demo's default
resources and the demo's two default variants. Needs **no** pre-existing project
config (the variants and the resources are the demo's defaults).
-}
demoTestInit :: Config.InitArgs -> TestConfig
demoTestInit _ = defaultTestConfig demoDefaultResources

{- | The demo's @test run@ config generator: build one labeled 'ProjectConfig' per declared
'HarnessAssembly' variant draft, each carrying that draft's message and identified by its
@variantName@, sized to the 'TestConfig' resources with the demo's defaults. The harness then drives
the **same** chain interpreter production uses against the configs it generated, once per variant.
Reuses 'demoInitWithMessage' so production and test share one builder.

With the two default variants the run has TWO configs (the worked-demo phase) whose labels are their
served @message@ — the harness threads each label into the per-variant assertion env as the expected
message, and the polymorphic Playwright asserts the SPA renders it. The first variant uses the demo
default; the second a distinct message — so a passing run proves the served message really is
config-driven (changing the config changes the served value), not hard-coded.
-}
demoAssemble ::
    forall projectId scope.
    AssemblyRequest projectId TestConfig Text scope ->
    ConfigAssembly scope (ProjectConfig scope)
demoAssemble request =
    case request of
        ProductionAssembly args ->
            either failConfigAssembly pureConfigAssembly (demoInit args)
        HarnessAssembly authority root tc draft ->
            either failConfigAssembly pureConfigAssembly $
                demoHarnessConfig (harnessRunName authority) root tc (variantDraftValue draft)

{- | One Harness run's config: the run's own identity becomes the config's
profile, so its cluster, removable state, and ports derive from the run rather
than from production (the worked-demo phase). The name is refined into a
'HarnessRunKey' here, so an unsafe run name is refused before any path derives
from it.
-}
demoHarnessConfig ::
    -- | the run name carried by the Harness authority
    Text ->
    FilePath ->
    TestConfig ->
    -- | the variant's served message
    Text ->
    Either String (ProjectConfig scope)
demoHarnessConfig runName root tc msg = do
    runKey <- mkHarnessRunKey runName
    withRunProfile (HarnessRun runKey) <$> configFor
  where
    withRunProfile profile cfg = cfg{runProfile = profile}
    configFor =
        demoInitWithMessage
            msg
            Config.InitArgs
                { Config.role = Context.HostOrchestrator
                , Config.alsoRoles = []
                , Config.output = Nothing
                , Config.sourceRoot = Just root
                , Config.mCpu = Just (cpu tc.testResources)
                , Config.memory = Just (quantityText (memory tc.testResources))
                , Config.storage = Just (quantityText (storage tc.testResources))
                , Config.dockerfile = Just demoDefaultDockerfile
                , Config.haReplicas = Just (haReplicasNat demoDefaultDeployConfig.haReplicas)
                , Config.existingOutput = Config.OverwriteExistingOutput
                }

{- | Project the run matrix out of __decoded configuration__ (the worked-demo
phase).

Every variant the run executes comes from @testVariants@, so adding, renaming, or
removing one is an edit to the generated @\<project\>.test.dhall@ rather than to
this module. Each declared name is validated into a 'VariantId' here, before the
matrix exists and therefore before the run mutates anything; an empty set is the
core's own 'EmptyVariantRegistry', and duplicate names are its
'DuplicateVariantIds'. Every case runs under every declared variant, which is
what makes the report card's row count the product of the two decoded sets.
-}
demoTestMatrix :: [CaseId] -> TestConfig -> Either TestMatrixError (TestMatrix Text)
demoTestMatrix caseIds tc = do
    drafts <- traverse declaredVariant (testVariants tc)
    mkTestMatrix
        caseIds
        drafts
        [(cid, map variantDraftId drafts) | cid <- caseIds]
  where
    declaredVariant declaration =
        case mkVariantId (variantName declaration) of
            Left invalid -> Left (InvalidVariantDeclaration invalid)
            Right ident -> Right (variantDraft ident (variantMessage declaration))

{- | The phase gates the demo declares for @test run --gate GATE-ID all@: one for each phase
that runs the whole matrix, named after that phase and never a number.

The roster, the prerequisites and the cost are literals of this module and never read from
the compiled registry or the test config. A roster derived from either would compare the
registry with itself, so a case added, removed or reordered there is refused by the public
admission until 'demoGateRoster' is edited by hand.
-}
demoFullSelections :: Either FullSelectionError [FullSelection]
demoFullSelections =
    traverse
        (\(gate, host) -> mkFullSelection gate demoGateRoster [host, demoGateConfig] demoGateCost)
        demoGateHosts

-- | The compiled cases every gate expects, in the order the registry runs them.
demoGateRoster :: [Text]
demoGateRoster =
    [ "pristine-bootstrap"
    , "web-build"
    , "e2e-tabs"
    , "registry-persistence"
    , "durable-readback"
    ]

-- | Each declared gate with the host its phase needs.
demoGateHosts :: [(Text, Text)]
demoGateHosts =
    [ ("worked-demo", "any supported outer host, through the universal linux-cpu realization")
    , ("apple-silicon", "a native Apple Silicon host")
    , ("nvidia-gpu", "a native Linux host with an NVIDIA GPU")
    , ("windows-wsl2", "a native Windows host with WSL2")
    ]

-- | The prerequisite every gate shares beyond its host.
demoGateConfig :: Text
demoGateConfig = "the operator test configuration written by `test init`"

{- | The cost every gate states. A measured duration is dated evidence, so the text
points at the phase that records it instead of repeating a number that goes stale.
-}
demoGateCost :: Text
demoGateCost = "hours: five cases under every declared variant, each variant on fresh live infrastructure; the phase that owns the gate records the dated durations"
