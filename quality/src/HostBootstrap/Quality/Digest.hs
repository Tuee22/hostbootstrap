{-# LANGUAGE OverloadedStrings #-}

{- | Lowercase-hex SHA-256, byte framing, and source-path measurements.

'sha256Hex' hashes bytes, and 'frameWire' prefixes a payload with its length as
an eight-byte big-endian integer. 'measurePathSetDigest' measures the explicit
@**Evidence covers**@ paths used by @HostBootstrap.DocValidator@. Entries are
sorted, paths are UTF-8 with forward slashes, and both paths and file contents
are length-prefixed before hashing. An unavailable input or a cited directory
contributing no files is a typed refusal.

@Build.measureSourceDigest@ separately measures a build's source context.
-}
module HostBootstrap.Quality.Digest (
    sha256Hex,
    frameWire,
    DigestError (..),
    renderDigestError,
    measurePathSetDigest,
    measureScopedPathSetDigest,
)
where

import Control.Exception.Safe (SomeException, try)
import qualified Crypto.Hash as Hash
import Data.Bits (shiftR, (.&.))
import qualified Data.ByteArray as ByteArray
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.List (sort)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64, Word8)
import System.Directory (canonicalizePath, doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath (normalise, (</>))

-- | Lowercase hex SHA-256 of a payload.
sha256Hex :: ByteString -> Text
sha256Hex payload =
    Text.pack (concatMap hex (ByteArray.unpack (Hash.hashWith Hash.SHA256 payload)))
  where
    hex byte = [hexDigit (byte `shiftR` 4), hexDigit (byte .&. 0x0f)]
    hexDigit nibble = ByteStringChar8.index "0123456789abcdef" (fromIntegral nibble)

{- | Length-prefix a payload so a concatenation of them is unambiguous.

Without the prefix, @"ab" <> "c"@ and @"a" <> "bc"@ would digest the same, and a
path/contents pair could be rearranged into a different pair with one digest.
-}
frameWire :: ByteString -> ByteString
frameWire payload =
    ByteString.pack (word64BigEndian (fromIntegral (ByteString.length payload)))
        <> payload
  where
    word64BigEndian :: Word64 -> [Word8]
    word64BigEndian value =
        [fromIntegral (value `shiftR` shiftBy) | shiftBy <- [56, 48, 40, 32, 24, 16, 8, 0 :: Int]]

-- | Why a path set could not be measured.
newtype DigestError
    = -- | the path that could not be read, and why
      DigestPathUnavailable Text
    deriving (Eq, Show)

renderDigestError :: DigestError -> String
renderDigestError (DigestPathUnavailable detail) = Text.unpack detail

{- | Digest an explicit set of repository-relative paths.

A directory contributes every file beneath it, so a path set may name a tree the
way the plan's @**Implementation**@ fields already do. Paths are normalised to
forward slashes before framing so the same tree measures identically on a gate
host whose separator differs.
-}
measurePathSetDigest :: FilePath -> [FilePath] -> IO (Either DigestError Text)
measurePathSetDigest = measureEntries False (const Right)

{- | Measure authored scope inputs with a projection for governed progress.
The caller supplies validated repository-relative paths.
-}
measureScopedPathSetDigest ::
    (FilePath -> ByteString -> Either DigestError ByteString) ->
    FilePath ->
    [FilePath] ->
    IO (Either DigestError Text)
measureScopedPathSetDigest = measureEntries True

measureEntries ::
    Bool ->
    (FilePath -> ByteString -> Either DigestError ByteString) ->
    FilePath ->
    [FilePath] ->
    IO (Either DigestError Text)
measureEntries strict project root paths = do
    collected <- traverse (collect strict root) (sort paths)
    pure $ do
        gathered <- concat <$> sequence collected
        let files = if strict then Map.toAscList (Map.fromList gathered) else sort gathered
        entries <- traverse entry files
        pure (sha256Hex (ByteString.concat entries))
  where
    entry (path, contents) = do
        projected <- project path contents
        pure (frameWire (TextEncoding.encodeUtf8 (Text.pack path)) <> frameWire projected)

collect :: Bool -> FilePath -> FilePath -> IO (Either DigestError [(FilePath, ByteString)])
collect strict root path = do
    collected <- collectEntries strict root path
    pure $ case collected of
        Right [] -> Left (DigestPathUnavailable (Text.pack (path <> ": directory contributes no files")))
        result -> result

collectEntries :: Bool -> FilePath -> FilePath -> IO (Either DigestError [(FilePath, ByteString)])
collectEntries strict root path = do
    let absolute = root </> forwardSlashes path
    canonical <- if strict then try (canonicalizePath absolute) else pure (Right (normalise absolute))
    case canonical of
        Left err -> pure (Left (filesystemError path err))
        Right resolved
            | resolved /= normalise absolute ->
                pure (Left (DigestPathUnavailable (Text.pack (path <> ": scope path resolves through a link or outside its spelling"))))
            | otherwise -> collectNode absolute
  where
    collectNode absolute = do
        isFile <- doesFileExist absolute
        isDirectory <- doesDirectoryExist absolute
        case (isFile, isDirectory) of
            (True, _) -> fmap (fmap (\contents -> [(forwardSlashes path, contents)])) (readBytes absolute)
            (_, True) -> collectDirectory absolute
            _ -> pure (Left (DigestPathUnavailable (Text.pack (path <> ": no such file or directory"))))
    collectDirectory absolute = do
        listed <- try (listDirectory absolute) :: IO (Either SomeException [FilePath])
        case listed of
            Left err -> pure (Left (filesystemError path err))
            Right names -> do
                let children = sort (filter (`notElem` generatedNames) names)
                nested <- traverse (collectEntries strict root . (path </>)) children
                pure (fmap concat (sequence nested))

readBytes :: FilePath -> IO (Either DigestError ByteString)
readBytes absolute = do
    loaded <- try (ByteString.readFile absolute) :: IO (Either SomeException ByteString)
    pure $ case loaded of
        Left err -> Left (filesystemError absolute err)
        Right contents -> Right contents

filesystemError :: FilePath -> SomeException -> DigestError
filesystemError path problem = DigestPathUnavailable (Text.pack message)
  where
    message = concat [path, ": ", firstLine (show problem)]

{- | Directory names whose contents are generated, not source.

A covers digest answers "has the source this run measured changed since". A
build or interpreter cache changes on every run, so including one would expire a
phase's evidence the moment anything executed — the mechanism caught this on its
own second use, when running the Python suite rewrote @__pycache__@ under a path
a phase's covers set named.

The set is deliberately small and by exact name. A pattern language here would be
a second ignore syntax beside @.gitignore@, and a phase that needs to exclude
something else should name narrower paths instead.
-}
generatedNames :: [FilePath]
generatedNames =
    [ "__pycache__"
    , "dist-newstyle"
    , ".git"
    , ".mypy_cache"
    , ".pytest_cache"
    , ".ruff_cache"
    , ".venv"
    , ".stack-work"
    , "node_modules"
    ]

forwardSlashes :: FilePath -> FilePath
forwardSlashes = map (\c -> if c == '\\' then '/' else c)

firstLine :: String -> String
firstLine = takeWhile (/= '\n')
