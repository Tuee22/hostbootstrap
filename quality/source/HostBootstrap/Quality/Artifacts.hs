-- | Reconcile Git's index with the actual source bytes offered to a build.
module HostBootstrap.Quality.Artifacts (
    Checkout (..),
    Producer (..),
    Artifact (..),
    SourceManifest,
    checkoutFacts,
    auditArtifacts,
    sourceManifest,
    verifyCopiedInputs,
)
where

import Control.Exception (IOException, try)
import Data.Aeson (FromJSON (..), ToJSON (..))
import qualified Data.ByteString as ByteString
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Policy (safeProjectPath)
import System.Directory (canonicalizePath, doesFileExist)
import System.Exit (ExitCode (..))
import System.FilePath (normalise, (</>))
import System.Process (readProcessWithExitCode)

data Checkout = Checkout
    { trackedPaths :: Set.Set FilePath
    , newPaths :: Set.Set FilePath
    , trackedIgnoredPaths :: Set.Set FilePath
    }
    deriving (Eq, Show)

data Producer = Producer
    { producerRoot :: FilePath
    , producerHeader :: ByteString.ByteString
    }
    deriving (Eq, Show)

data Artifact
    = AuthoredText Text.Text
    | ProducedOutput
    | WorkingFileMissing
    | Refused String
    deriving (Eq, Show)

newtype SourceManifest = SourceManifest (Map.Map FilePath Text.Text)
    deriving (Eq, Show)

instance ToJSON SourceManifest where
    toJSON (SourceManifest entries) = toJSON entries

instance FromJSON SourceManifest where
    parseJSON value = do
        entries <- parseJSON value
        if Map.null entries then fail "source manifest is empty" else pure (SourceManifest entries)

checkoutFacts :: FilePath -> IO (Either String Checkout)
checkoutFacts root = do
    tracked <- gitPaths ["--cached"]
    new <- gitPaths ["--others", "--exclude-standard"]
    ignored <- gitPaths ["--cached", "--ignored", "--exclude-standard"]
    pure (Checkout <$> tracked <*> new <*> ignored)
  where
    gitPaths options = do
        outcome <- try (readProcessWithExitCode "git" (["-C", root, "ls-files", "-z"] ++ options) "")
        pure $ case outcome of
            Left err -> Left (show (err :: IOException))
            Right (ExitSuccess, output, _) -> Right (splitPaths output)
            Right (_, _, err) -> Left err
    splitPaths output = Set.fromList [Text.unpack path | path <- fields, not (Text.null path)]
      where
        fields = Text.split (== '\0') (Text.pack output)

auditArtifacts :: FilePath -> [Producer] -> Checkout -> IO (Map.Map FilePath Artifact)
auditArtifacts requestedRoot producers facts = do
    root <- canonicalizePath requestedRoot
    Map.fromAscList <$> traverse (audit root) (Set.toAscList (trackedPaths facts <> newPaths facts))
  where
    audit root path = (,) path <$> classify root path
    classify root path
        | Set.member path (trackedIgnoredPaths facts) = pure (Refused "tracked path matches a generated-output ignore rule")
        | Just _ <- owningProducer path =
            pure (if Set.member path (trackedPaths facts) then Refused "tracked generator-owned output" else ProducedOutput)
        | otherwise = do
            captured <- readCandidate root path
            pure $ case captured of
                Left problem -> Refused problem
                Right Nothing -> WorkingFileMissing
                Right (Just bytes)
                    | not (isText bytes) -> Refused "binary or non-UTF-8 artifact"
                    | any (markedBy bytes) producers -> Refused "generated text outside its producer's output root"
                    | otherwise -> AuthoredText (sha256Hex bytes)
    owningProducer path =
        case [producer | producer <- producers, Text.pack (producerRoot producer ++ "/") `Text.isPrefixOf` Text.pack path] of
            producer : _ -> Just producer
            [] -> Nothing
    markedBy bytes producer =
        not (ByteString.null marker) && any (ByteString.isPrefixOf marker) (take 5 (ByteString.split 10 bytes))
      where
        marker = producerHeader producer
    isText bytes = not (ByteString.elem 0 bytes) && either (const False) (const True) (TextEncoding.decodeUtf8' bytes)

sourceManifest :: Map.Map FilePath Artifact -> [FilePath] -> Either [String] SourceManifest
sourceManifest audit required =
    case findings of
        [] -> Right (SourceManifest accepted)
        _ -> Left findings
  where
    accepted = Map.fromList [(path, digest) | path <- required, Just (AuthoredText digest) <- [Map.lookup path audit]]
    findings =
        ["source manifest is empty" | null required]
            ++ [path ++ ": " ++ problem | (path, Refused problem) <- Map.toAscList audit]
            ++ [path ++ ": required input has no audited authored bytes" | path <- required, Map.notMember path accepted]

{- | Return the verified bytes for the builder to consume. The verification
requires no Git metadata in the destination and checks the copies themselves.
-}
verifyCopiedInputs :: FilePath -> SourceManifest -> IO (Either String (Map.Map FilePath ByteString.ByteString))
verifyCopiedInputs requestedRoot (SourceManifest expected) = do
    root <- canonicalizePath requestedRoot
    measured <- Map.traverseWithKey (verify root) expected
    pure (sequenceA measured)
  where
    verify root path digest = do
        loaded <- readCandidate root path
        pure $ case loaded of
            Right (Just bytes) | sha256Hex bytes == digest -> Right bytes
            Left problem -> Left (path ++ ": " ++ problem)
            _ -> Left (path ++ ": copied bytes disagree with the audited source manifest")

readCandidate :: FilePath -> FilePath -> IO (Either String (Maybe ByteString.ByteString))
readCandidate root path
    | not (safeProjectPath path) = pure (Left "invalid repository-relative artifact path")
    | otherwise = do
        let absolute = normalise (root </> path)
        result <- try $ do
            resolved <- canonicalizePath absolute
            if resolved /= absolute
                then pure (Left "artifact path resolves through a link or outside its spelling")
                else do
                    exists <- doesFileExist absolute
                    if exists then Right . Just <$> ByteString.readFile absolute else pure (Right Nothing)
        pure (either (Left . showIOException) id result)
  where
    showIOException :: IOException -> String
    showIOException = show
