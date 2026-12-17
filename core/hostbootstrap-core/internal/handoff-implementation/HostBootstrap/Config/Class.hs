{-# LANGUAGE AllowAmbiguousTypes #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeFamilies #-}

{- | The universal interface coupling @hostbootstrap-core@ to a project's config
type — and the @InitArgs@ record that the project's @init@ builder interprets.

The core is generic over a project's scope-indexed @<project>.dhall@ shape: it
never names a concrete config record and never pattern-matches a project cfg's
fields. Universal project operations use the read-only 'Context.BinaryContext'
projection and admitted scope-correct 'ProjectCodec'. Optional domain interfaces,
such as @BudgetCfg@, add their own pure projections of retained configuration.

A project (the demo) supplies the @ProjectCfg@ instance for its own config
family, plus the single restricted assembler that turns a closed
'AssemblyRequest' into a scoped config — the **only** place project-config
defaults live (core ships none).
-}
module HostBootstrap.Config.Class (
    ProjectCfg (..),
    TestCfg (..),
    GateId,
    gateIdText,
    mkGateId,
    FullSelection,
    fullGate,
    fullRoster,
    fullPrerequisites,
    fullCost,
    FullSelectionError (..),
    mkFullSelection,
    ExistingOutputPolicy (..),
    InitArgs (..),
    AssemblyRequest (..),
    ConfigAssembly,
    ConfigInput,
    configInput,
    configInputPath,
    pureConfigAssembly,
    failConfigAssembly,
    readConfigInput,
    runConfigAssembly,
    ProjectCodec,
    withProjectCodec,
    withMappedProjectCodec,
    withFinalizedProjectCodec,
    projectCodecLabel,
    projectCodecSchemaText,
    projectCodecSpecDigest,
    decodeProjectCodecFile,
    decodeProjectCodecWithSettings,
    renderProjectCodecValue,
    renderProjectCodecHoisted,
)
where

import Control.Monad (ap, when)
import Data.Bifunctor (first)
import Data.Bits (xor)
import qualified Data.ByteString as BS
import Data.Kind (Type)
import Data.List (nub, (\\))
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Word (Word64, Word8)
import qualified Dhall
import HostBootstrap.Config.Class.Internal (
    ProjectCodec (
        ProjectCodec,
        installedCodecDecodeFile,
        installedCodecDecodeWithSettings,
        installedCodecLabel,
        installedCodecRender,
        installedCodecRenderHoisted,
        installedCodecSchema,
        installedCodecSpecDigest
    ),
 )
import HostBootstrap.Config.Vocab (
    Harness,
    HarnessAuthority,
    HarnessConfigAuthority,
    Production,
 )
import qualified HostBootstrap.Context as Context
import HostBootstrap.Dhall.Gen (
    CodecWitness,
    codecSchemaText,
    decodeFile,
    decodeWithSettings,
    renderHoistedValue,
    renderValue,
 )
import HostBootstrap.Dhall.Hoist (NamedUnion)
import HostBootstrap.Harness (CaseId, IdentifierError, TestMatrix, TestMatrixError, VariantDraft, caseIdText, emptyTestMatrix, mkCaseId)
import Numeric (showHex)
import Numeric.Natural (Natural)
import System.IO.Error (tryIOError)

{- | A project's scope-indexed config family, coupled to the core **only**
through its admitted codec and the universal binary context it embeds. A
secrets-strict project puts 'HostBootstrap.Config.Vocab.SecretRef scope' in its
own fields; a secret-free project may use @scope@ only as a phantom index.

Universal project operations decode/encode @cfg scope@ via the installed
Production or Harness 'ProjectCodec' and otherwise use only 'cfgContext'.
Optional domain planning interfaces project their own retained data without
changing this common contract or a configuration's scope.
-}
class ProjectCfg (cfg :: Type -> Type) where
    {- | Install the production wire codec and its scope-preserving admission
    under a fresh specification identity.
    -}
    withProductionProjectCodec ::
        forall projectId result.
        ( forall specDigest.
          ProjectCodec (Production projectId) specDigest cfg ->
          result
        ) ->
        result

    {- | Install the harness wire codec for one exact run. A secrets-strict
    instance closes over the matching authority when converting untrusted wire
    into @cfg (Harness projectId runId)@.
    -}
    withHarnessProjectCodec ::
        forall projectId runId result.
        HarnessConfigAuthority projectId runId ->
        ( forall specDigest.
          ProjectCodec (Harness projectId runId) specDigest cfg ->
          result
        ) ->
        result

    {- | The one required accessor: the universal runtime context inside the config
    (validated against the derived project identity before command dispatch).
    -}
    cfgContext :: cfg scope -> Context.BinaryContext

    {- | The optional resource envelope this config retains. Core projects it
    once, from the exact admitted plan, into every 'StepExecution' it mints
    (the execution-bound budget chain reads it there), so a step that holds
    only its execution can still reach a plan-indexed 'ValidatedBudget'. A
    config family that carries no resource envelope keeps the default.
    -}
    cfgResourceEnvelope :: cfg scope -> Maybe Context.ResourceEnvelope
    cfgResourceEnvelope _ = Nothing

{- | A reviewed phase-gate identity: the case-id grammar, so a gate is typed on a command line and printed without quoting.

A gate is named after the phase it authorizes (never a number) and validated like a 'CaseId'.
-}
newtype GateId = GateId Text
    deriving (Eq, Ord)

instance Show GateId where
    show (GateId value) = show value

mkGateId :: Text -> Either IdentifierError GateId
mkGateId raw = GateId . caseIdText <$> mkCaseId raw

gateIdText :: GateId -> Text
gateIdText (GateId value) = value

{- | One reviewed full selection: the gate that authorizes the whole matrix, the roster that gate
expects in the order the registry runs it, the prerequisites an operator must have in place, and the
cost of the run. The roster is written separately, never derived from the compiled registry, so a
drifting registry is refused rather than silently re-declared. The constructor stays private.
-}
data FullSelection = FullSelection GateId (NonEmpty CaseId) [Text] Text
    deriving (Eq, Show)

-- | The gate that authorizes this selection.
fullGate :: FullSelection -> GateId
fullGate (FullSelection gate _ _ _) = gate

-- | The reviewed cases, in the order the registry runs them.
fullRoster :: FullSelection -> NonEmpty CaseId
fullRoster (FullSelection _ roster _ _) = roster

-- | What an operator must have in place before the run, as declared text.
fullPrerequisites :: FullSelection -> [Text]
fullPrerequisites (FullSelection _ _ prerequisites _) = prerequisites

-- | What the run costs, as declared text.
fullCost :: FullSelection -> Text
fullCost (FullSelection _ _ _ cost) = cost

-- | Why a declared full selection is not admissible.
data FullSelectionError
    = InvalidGate IdentifierError
    | EmptyRoster
    | InvalidRosterCase IdentifierError
    | DuplicateRosterCase CaseId
    | BlankCost
    deriving (Eq, Show)

-- | Validate one full selection: gate, roster, then cost; the first failure is reported.
mkFullSelection :: Text -> [Text] -> [Text] -> Text -> Either FullSelectionError FullSelection
mkFullSelection gate roster prerequisites cost = do
    gateId <- first InvalidGate (mkGateId gate)
    declared <- maybe (Left EmptyRoster) Right (NE.nonEmpty roster)
    cases <- traverse (first InvalidRosterCase . mkCaseId) declared
    let identities = NE.toList cases
    case identities \\ nub identities of
        repeated : _ -> Left (DuplicateRosterCase repeated)
        [] -> Right ()
    when (T.null (T.strip cost)) (Left BlankCost)
    pure (FullSelection gateId cases prerequisites cost)

{- | A project's typed test-config projection. The associated payload remains
pure data inside an opaque validated 'TestMatrix'; project-config generation is
kept in 'HostBootstrap.CLI.ProjectSpec', outside the draft.
-}
class TestCfg tcfg where
    type TestVariant tcfg
    projectTestMatrix :: [CaseId] -> tcfg -> Either TestMatrixError (TestMatrix (TestVariant tcfg))

    {- | The phase gates that authorize the whole matrix, each with a roster, prerequisites and
    cost written as literals in the project's source: a roster derived from the registered ids
    or from the test config would compare the registry with itself. The default declares none,
    so a project that says nothing authorizes no aggregate run.
    -}
    projectFullSelections :: [CaseId] -> tcfg -> Either FullSelectionError [FullSelection]
    projectFullSelections _ _ = Right []

{- | The explicit bare-core exception: it has no project cases or variants.
Real project entrypoints reject an empty 'TestSuite' before dispatch.
-}
instance TestCfg () where
    type TestVariant () = ()
    projectTestMatrix _ _ = Right emptyTestMatrix

{- | The two disjoint ways to assemble a project config. Production receives
only parsed init inputs. Harness assembly receives one generative run authority,
the decoded project-owned test config, and one already-validated pure variant
draft. The result scope is fixed by the constructor.
-}
data AssemblyRequest projectId tcfg variant scope where
    ProductionAssembly ::
        InitArgs ->
        AssemblyRequest projectId tcfg variant (Production projectId)
    HarnessAssembly ::
        HarnessAuthority projectId runId ->
        FilePath ->
        tcfg ->
        VariantDraft variant ->
        AssemblyRequest projectId tcfg variant (Harness projectId runId)

-- | One project-declared, read-only assembly input.
newtype ConfigInput = ConfigInput FilePath
    deriving (Eq, Show)

-- | Declare a path an assembler may read.
configInput :: FilePath -> ConfigInput
configInput = ConfigInput

-- | The declared path represented by an assembly input.
configInputPath :: ConfigInput -> FilePath
configInputPath (ConfigInput path) = path

{- | A restricted config-assembly program. It can return/fail and read only a
path declared on the installed project spec. It has no general 'IO', backend,
process, write, or lifecycle operation.
-}
data ConfigAssembly scope a where
    AssemblyPure :: a -> ConfigAssembly scope a
    AssemblyFail :: String -> ConfigAssembly scope a
    AssemblyRead :: ConfigInput -> (Text -> ConfigAssembly scope a) -> ConfigAssembly scope a

instance Functor (ConfigAssembly scope) where
    fmap f assembly = assembly >>= pure . f

instance Applicative (ConfigAssembly scope) where
    pure = AssemblyPure
    (<*>) = ap

instance Monad (ConfigAssembly scope) where
    AssemblyPure value >>= next = next value
    AssemblyFail err >>= _ = AssemblyFail err
    AssemblyRead input next >>= after =
        AssemblyRead input (\value -> next value >>= after)

-- | Lift a pure config into restricted assembly.
pureConfigAssembly :: a -> ConfigAssembly scope a
pureConfigAssembly = AssemblyPure

-- | Stop restricted assembly with a project-owned diagnostic.
failConfigAssembly :: String -> ConfigAssembly scope a
failConfigAssembly = AssemblyFail

-- | Read one declared text input during assembly.
readConfigInput :: ConfigInput -> ConfigAssembly scope Text
readConfigInput input = AssemblyRead input AssemblyPure

{- | Interpret restricted assembly. Undeclared paths fail before a read; inputs
are decoded as UTF-8 independently of the process locale, and read/decode errors
are returned as data. There is intentionally no interpreter hook for arbitrary
project IO.
-}
runConfigAssembly ::
    [ConfigInput] ->
    ConfigAssembly scope a ->
    IO (Either String a)
runConfigAssembly allowed = go
  where
    go (AssemblyPure value) = pure (Right value)
    go (AssemblyFail err) = pure (Left err)
    go (AssemblyRead input next)
        | input `notElem` allowed =
            pure
                ( Left
                    ( "config assembly attempted an undeclared read: "
                        ++ configInputPath input
                    )
                )
        | otherwise = do
            result <- tryIOError (BS.readFile (configInputPath input))
            case result of
                Left err ->
                    pure
                        ( Left
                            ( "config assembly could not read "
                                ++ configInputPath input
                                ++ ": "
                                ++ show err
                            )
                        )
                Right raw -> case TE.decodeUtf8' raw of
                    Left _ ->
                        pure
                            ( Left
                                ( "config assembly could not decode "
                                    ++ configInputPath input
                                    ++ " as UTF-8"
                                )
                            )
                    Right value -> go (next value)

{- | Install a codec under a fresh specification identity. The rank-2 digest
index cannot be selected or reused by the caller.
-}
withProjectCodec ::
    Text ->
    CodecWitness (cfg scope) ->
    (forall specDigest. ProjectCodec scope specDigest cfg -> result) ->
    result
withProjectCodec label codec use =
    let schema = codecSchemaText codec
        digest = canonicalSpecDigest (label <> "\n" <> schema)
     in use
            ProjectCodec
                { installedCodecLabel = label
                , installedCodecSchema = schema
                , installedCodecSpecDigest = digest
                , installedCodecDecodeFile = decodeFile codec
                , installedCodecDecodeWithSettings = decodeWithSettings codec
                , installedCodecRender = renderValue codec
                , installedCodecRenderHoisted = renderHoistedValue codec
                }

{- | Install a scoped config codec through an untrusted wire type. Rendering
projects to wire; decoding first admits the wire through its lower witness and
then performs the scope/authority-aware conversion. This is the secrets-strict
path: the scoped config itself needs no public 'Dhall.FromDhall' instance.
-}
withMappedProjectCodec ::
    Text ->
    CodecWitness wire ->
    (cfg scope -> wire) ->
    (wire -> Either String (cfg scope)) ->
    (forall specDigest. ProjectCodec scope specDigest cfg -> result) ->
    result
withMappedProjectCodec label wireCodec toWire fromWire use =
    let schema = codecSchemaText wireCodec
        digest = canonicalSpecDigest (label <> "\n" <> schema)
     in use
            ProjectCodec
                { installedCodecLabel = label
                , installedCodecSchema = schema
                , installedCodecSpecDigest = digest
                , installedCodecDecodeFile =
                    \path -> decodeFile wireCodec path >>= admit
                , installedCodecDecodeWithSettings =
                    \settings input ->
                        decodeWithSettings wireCodec settings input >>= admit
                , installedCodecRender = renderValue wireCodec . toWire
                , installedCodecRenderHoisted =
                    \unions -> renderHoistedValue wireCodec unions . toWire
                }
  where
    admit wire =
        case fromWire wire of
            Left err -> ioError (userError err)
            Right value -> pure value

{- | Re-index an installed full-config codec under a fresh final specification
identity after hashing the closed extension manifest (role codecs, service
identities, and their schemas). The caller cannot choose the phantom identity;
the runtime digest is retained on the returned codec.
-}
withFinalizedProjectCodec ::
    ProjectCodec scope initialDigest cfg ->
    Text ->
    (forall specDigest. ProjectCodec scope specDigest cfg -> result) ->
    result
withFinalizedProjectCodec codec extensionManifest use =
    use
        ProjectCodec
            { installedCodecLabel = installedCodecLabel codec
            , installedCodecSchema = installedCodecSchema codec
            , installedCodecSpecDigest =
                canonicalSpecDigest
                    ( installedCodecLabel codec
                        <> "\n"
                        <> installedCodecSchema codec
                        <> "\n"
                        <> extensionManifest
                    )
            , installedCodecDecodeFile = installedCodecDecodeFile codec
            , installedCodecDecodeWithSettings = installedCodecDecodeWithSettings codec
            , installedCodecRender = installedCodecRender codec
            , installedCodecRenderHoisted = installedCodecRenderHoisted codec
            }

-- | Descriptive installed-project label; it carries no construction authority.
projectCodecLabel :: ProjectCodec scope specDigest cfg -> Text
projectCodecLabel = installedCodecLabel

-- | Reflected schema accepted by this installed scoped codec.
projectCodecSchemaText :: ProjectCodec scope specDigest cfg -> Text
projectCodecSchemaText = installedCodecSchema

-- | Canonical digest of the jointly finalized full/role specification.
projectCodecSpecDigest :: ProjectCodec scope specDigest cfg -> Text
projectCodecSpecDigest = installedCodecSpecDigest

-- | Decode one project config file through the installed scoped codec.
decodeProjectCodecFile ::
    ProjectCodec scope specDigest cfg ->
    FilePath ->
    IO (cfg scope)
decodeProjectCodecFile = installedCodecDecodeFile

-- | Decode project config text with explicit Dhall input settings.
decodeProjectCodecWithSettings ::
    ProjectCodec scope specDigest cfg ->
    Dhall.InputSettings ->
    Text ->
    IO (cfg scope)
decodeProjectCodecWithSettings = installedCodecDecodeWithSettings

-- | Render a project config through its installed scoped codec.
renderProjectCodecValue ::
    ProjectCodec scope specDigest cfg ->
    cfg scope ->
    Text
renderProjectCodecValue = installedCodecRender

-- | Render a project config with the selected vocabulary unions hoisted.
renderProjectCodecHoisted ::
    ProjectCodec scope specDigest cfg ->
    [NamedUnion] ->
    cfg scope ->
    Text
renderProjectCodecHoisted = installedCodecRenderHoisted

canonicalSpecDigest :: Text -> Text
canonicalSpecDigest input =
    T.pack (replicate (16 - length rendered) '0' ++ rendered)
  where
    rendered = showHex digest ""
    digest = BS.foldl' step fnvOffset (TE.encodeUtf8 input)
    step :: Word64 -> Word8 -> Word64
    step acc byte = (acc `xor` fromIntegral byte) * fnvPrime
    fnvOffset = 14695981039346656037 :: Word64
    fnvPrime = 1099511628211 :: Word64

{- | The raw, parsed @init@ flags shared by @project init@, @service init@, and
the test harness' config generation. The role/context selectors are required
to shape the
context; the project-tunable knobs are **generic optionals** (core supplies no
value for any of them), so a project's @init@ builder fills the omitted ones
with the project's own defaults. 'existingOutput' says what to do when the
output is already there.
-}

{- | What @init@ does when its output is already there.

One value with a case per intended behaviour, rather than two independent
switches whose documented meanings contradict each other. The contradictory
combination — overwrite /and/ leave alone — has no spelling here, so no caller
resolves it and no two callers resolve it differently.
-}
data ExistingOutputPolicy
    = -- | refuse, and say the output is already present
      RefuseExistingOutput
    | -- | overwrite whatever is there
      OverwriteExistingOutput
    | -- | leave it exactly as it is (idempotent ensure)
      KeepExistingOutput
    deriving (Eq, Show)

data InitArgs = InitArgs
    { role :: Context.ContextKind
    -- ^ the primary role the generated config declares
    , alsoRoles :: [Context.ContextKind]
    -- ^ additional roles unioned into the context's authority (multi-role)
    , output :: Maybe FilePath
    -- ^ where to write the generated config (default: the executable sibling)
    , sourceRoot :: Maybe FilePath
    {- ^ project default when omitted; a relative root resolves against the
    config's anchor directory
    -}
    , mCpu :: Maybe Natural
    -- ^ CPU budget (project default when omitted)
    , memory :: Maybe Text
    -- ^ memory budget (project default when omitted)
    , storage :: Maybe Text
    -- ^ storage budget (project default when omitted)
    , dockerfile :: Maybe Text
    -- ^ Dockerfile path recorded in the config (project default when omitted)
    , haReplicas :: Maybe Natural
    -- ^ HA replica count (project default when omitted)
    , existingOutput :: ExistingOutputPolicy
    -- ^ what to do when OUTPUT is already present
    }
    deriving (Eq, Show)
