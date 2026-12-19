{-# LANGUAGE OverloadedStrings #-}

-- | The released governance rule catalog and its closed project profile.
module HostBootstrap.Quality.Policy (
    Rule (..),
    ruleId,
    policyVersion,
    ProjectProfile (..),
    SourceScope (..),
    loadProfile,
    safeProjectPath,
)
where

import Control.Monad (unless)
import Data.Aeson (FromJSON (..), Object, withObject, (.:))
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Aeson.Types (Parser)
import Data.Char (isAsciiLower, isDigit)
import Data.Graph (SCC (..), stronglyConnComp)
import Data.List (isPrefixOf)
import qualified Data.Set as Set
import qualified Data.Text as Text
import Data.Version (showVersion)
import qualified Data.Yaml as Yaml
import Paths_hostbootstrap_quality (version)
import System.Directory (doesFileExist)
import System.FilePath (isAbsolute, takeExtension, (</>))

data Rule
    = Profile
    | Scope
    | Metadata
    | RootMetadata
    | DoctrineSummary
    | DocumentationRequirements
    | RelativeLink
    | LinkAnchor
    | ReadmeReferences
    | FileNaming
    | Taxonomy
    | PhaseNumbering
    | PhaseHeader
    | PhaseStatus
    | DependencyOrder
    | RemainingWorkOrder
    | ConstructiveHeadings
    | SprintStructure
    | ActivePhaseWork
    | ActiveSprintOwner
    | DoneSprintWork
    | DonePhaseWork
    | SubstrateBudget
    | GateHardware
    | LegacyLedger
    | ContractOwner
    | NumberedCitation
    | TerminalAcceptance
    | ImplementationPath
    | FencedHaskell
    | GateEvidence
    | ValidationCitation
    | Utf8Encoding
    | IdentifierResolution
    | IdentifierAllowlist
    | RootStatus
    | EntryAgreement
    | HeaderFields
    | GateLegs
    | RequireValidationSection
    deriving (Eq, Ord, Show, Enum, Bounded)

ruleId :: Rule -> String
ruleId rule = case rule of
    Profile -> "policy.profile"
    Scope -> "policy.scope"
    Metadata -> "docs.metadata"
    RootMetadata -> "docs.root-metadata"
    DoctrineSummary -> "docs.doctrine-summary"
    DocumentationRequirements -> "plan.documentation-requirements"
    RelativeLink -> "docs.relative-link"
    LinkAnchor -> "docs.link-anchor"
    ReadmeReferences -> "docs.readme-references"
    FileNaming -> "docs.file-naming"
    Taxonomy -> "docs.taxonomy"
    PhaseNumbering -> "plan.phase-numbering"
    PhaseHeader -> "plan.phase-header"
    PhaseStatus -> "plan.phase-status"
    DependencyOrder -> "plan.dependency-order"
    RemainingWorkOrder -> "plan.remaining-work-order"
    ConstructiveHeadings -> "plan.constructive-headings"
    SprintStructure -> "plan.sprint-structure"
    ActivePhaseWork -> "plan.active-phase-work"
    ActiveSprintOwner -> "plan.active-sprint-owner"
    DoneSprintWork -> "plan.done-sprint-work"
    DonePhaseWork -> "plan.done-phase-work"
    SubstrateBudget -> "plan.substrate-budget"
    GateHardware -> "plan.gate-hardware"
    LegacyLedger -> "plan.legacy-ledger"
    ContractOwner -> "plan.contract-owner"
    NumberedCitation -> "docs.numbered-citation"
    TerminalAcceptance -> "plan.terminal-acceptance"
    ImplementationPath -> "source.implementation-path"
    FencedHaskell -> "docs.fenced-haskell"
    GateEvidence -> "plan.gate-evidence"
    ValidationCitation -> "source.validation-citation"
    Utf8Encoding -> "docs.utf8"
    IdentifierResolution -> "source.identifier-resolution"
    IdentifierAllowlist -> "source.identifier-allowlist"
    RootStatus -> "docs.root-status"
    EntryAgreement -> "docs.entry-agreement"
    HeaderFields -> "plan.header-fields"
    GateLegs -> "plan.gate-legs"
    RequireValidationSection -> "local.require-validation-section"

policyVersion :: String
policyVersion = showVersion version

data ProjectProfile = ProjectProfile
    { profileRelease :: String
    , profileTaxonomy :: [String]
    , profileBroadCategories :: [String]
    , profileContractHeading :: String
    , profileSource :: SourceScope
    , profileTopics :: [Topic]
    , profileLocalRules :: [Rule]
    }
    deriving (Show)

data SourceScope = SourceScope
    { scopeCorpus :: [FilePath]
    , scopeDrift :: [FilePath]
    , scopeProduction :: [FilePath]
    , scopeHaskellTests :: [FilePath]
    , scopePythonTests :: [FilePath]
    , scopeCabal :: [FilePath]
    }
    deriving (Show)

data Topic = Topic
    { topicId :: String
    , topicContract :: FilePath
    , topicOwner :: FilePath
    , topicPrerequisites :: [String]
    , topicAcceptance :: String
    }
    deriving (Show)

instance FromJSON ProjectProfile where
    parseJSON = withObject "project profile" parseProfile

parseProfile :: Object -> Parser ProjectProfile
parseProfile fields = do
    closed ["release", "taxonomy", "broad_categories", "contract_heading", "source", "topics", "local_rules"] fields
    names <- fields .: "local_rules"
    rules <- traverse localRule names
    release <- fields .: "release"
    taxonomy <- fields .: "taxonomy"
    broadCategories <- fields .: "broad_categories"
    contractHeading <- fields .: "contract_heading"
    source <- fields .: "source"
    topics <- fields .: "topics"
    pure (ProjectProfile release taxonomy broadCategories contractHeading source topics rules)
  where
    localRule name
        | name == ruleId RequireValidationSection = pure RequireValidationSection
        | otherwise = fail ("unknown or non-additive local rule " ++ name)

instance FromJSON SourceScope where
    parseJSON = withObject "source scope" parseSourceScope

parseSourceScope :: Object -> Parser SourceScope
parseSourceScope fields = do
    closed ["corpus", "drift", "production", "haskell_tests", "python_tests", "cabal"] fields
    corpus <- fields .: "corpus"
    drift <- fields .: "drift"
    production <- fields .: "production"
    haskellTests <- fields .: "haskell_tests"
    pythonTests <- fields .: "python_tests"
    cabal <- fields .: "cabal"
    pure (SourceScope corpus drift production haskellTests pythonTests cabal)

instance FromJSON Topic where
    parseJSON = withObject "governed topic" parseTopic

parseTopic :: Object -> Parser Topic
parseTopic fields = do
    closed ["id", "contract", "owner", "prerequisites", "acceptance"] fields
    identity <- fields .: "id"
    contract <- fields .: "contract"
    owner <- fields .: "owner"
    prerequisites <- fields .: "prerequisites"
    acceptance <- fields .: "acceptance"
    pure (Topic identity contract owner prerequisites acceptance)

closed :: [Key.Key] -> Object -> Parser ()
closed keys object =
    unless (null unknown) (fail ("unknown keys: " ++ show (map Key.toString unknown)))
  where
    unknown = filter (`notElem` keys) (KeyMap.keys object)

{- | The profile is authored, including the source scope. Product paths are
checked for existence by their own gates once those inputs are available.
-}
loadProfile :: FilePath -> IO (Either [String] ProjectProfile)
loadProfile root = do
    let path = root </> "quality" </> "profile.yaml"
    decoded <- Yaml.decodeFileWithWarnings path
    case decoded of
        Left problem -> pure (Left [Yaml.prettyPrintParseException problem])
        Right (warnings@(_ : _), _) -> pure (Left (map show warnings))
        Right ([], profile) -> do
            references <- concat <$> traverse (checkReferences root) (profileTopics profile)
            let errors = checkProfile profile ++ references
            pure (if null errors then Right profile else Left errors)

checkProfile :: ProjectProfile -> [String]
checkProfile profile =
    concat [releaseErrors, taxonomyErrors, profileErrors, topicErrors, concatMap checkInputs sourceInputs]
  where
    release = profileRelease profile
    taxonomy = profileTaxonomy profile
    broad = profileBroadCategories profile
    topics = profileTopics profile
    topicIds = map topicId topics
    graph = stronglyConnComp [(topicId topic, topicId topic, topicPrerequisites topic) | topic <- topics]
    source = profileSource profile
    sourceInputs = [scopeCorpus source, scopeDrift source, scopeProduction source, scopeHaskellTests source, scopePythonTests source, scopeCabal source]
    releaseErrors = [concat ["unknown policy release ", release, "; expected ", policyVersion] | release /= policyVersion]
    taxonomyErrors =
        concat
            [ ["taxonomy must contain unique, nonempty category names" | null taxonomy || not (unique taxonomy) || not (all isSlug taxonomy)]
            , ["broad categories must be unique entries from the taxonomy" | not (unique broad) || any (`notElem` taxonomy) broad]
            , ["architecture is a broad category when declared" | "architecture" `elem` taxonomy, "architecture" `notElem` broad]
            ]
    profileErrors =
        ["contract_heading must name a section" | blank (profileContractHeading profile)]
            ++ ["local_rules contains a duplicate" | not (unique (profileLocalRules profile))]
    topicErrors =
        concat
            [ ["missing governed topic " ++ name | name <- requiredTopics, name `notElem` topicIds]
            , ["governed topic IDs must be unique" | not (unique topicIds)]
            , ["topic prerequisites contain a cycle: " ++ unwords members | CyclicSCC members <- graph]
            , concatMap checkTopic topics
            ]
    checkInputs inputs =
        ["source scope contains duplicate paths" | not (unique inputs)]
            ++ ["source scope path escapes the project: " ++ path | path <- inputs, not (safeProjectPath path)]
    checkTopic topic =
        concat
            [ ["invalid governed topic ID " ++ identity | not (isSlug identity)]
            , [concat ["topic ", identity, " needs observable acceptance"] | blank (topicAcceptance topic)]
            , [concat ["topic ", identity, " has an invalid prerequisite ", name] | name <- prerequisites, name `notElem` topicIds || name == identity]
            , [concat ["topic ", identity, " has duplicate prerequisites"] | not (unique prerequisites)]
            ]
      where
        identity = topicId topic
        prerequisites = topicPrerequisites topic
    isSlug name = not (null name) && all slugCharacter name
    slugCharacter c = isAsciiLower c || isDigit c || c == '-' || c == '_'
    blank = Text.null . Text.strip . Text.pack
    unique values = length values == Set.size (Set.fromList values)

checkReferences :: FilePath -> Topic -> IO [String]
checkReferences root topic = do
    let contract = topicContract topic
        owner = topicOwner topic
        validContract = safeProjectPath contract && takeExtension contract == ".md" && any (`isPrefixOf` contract) ["documents/", "DEVELOPMENT_PLAN/"]
        validOwner = safeProjectPath owner && takeExtension owner == ".md" && "DEVELOPMENT_PLAN/phase-" `isPrefixOf` owner
    hasContract <- if validContract then doesFileExist (root </> contract) else pure False
    hasOwner <- if validOwner then doesFileExist (root </> owner) else pure False
    pure
        ( ["topic " ++ topicId topic ++ " has no governed contract at " ++ contract | not hasContract]
            ++ ["topic " ++ topicId topic ++ " has no owning phase at " ++ owner | not hasOwner]
        )

safeProjectPath :: FilePath -> Bool
safeProjectPath path =
    and [not (null path), not (isAbsolute path), portable, withinProject]
  where
    portable = all (`notElem` ("\\:\0" :: String)) path
    withinProject = all (`notElem` ["", ".", ".."]) (Text.splitOn "/" (Text.pack path))

requiredTopics :: [String]
requiredTopics =
    ["architecture", "public-behavior", "recovery", "operations", "platforms", "source-policy", "testing", "development-plan"]
