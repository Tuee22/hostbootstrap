{- | The lexical helpers the demo suite's source guards share.

A guard that searched raw text would be fooled by a commented-out occurrence or
by a forbidden word inside a larger string literal. These helpers split a source
into Haskell lexemes first, with comments removed and each string literal one
token (the rule the core suite's own source guard applies, through Prelude
'lex'), so a guard states a shape over tokens rather than over characters.
-}
module SourceGuard (
    haskellTokens,
    countHaskellIdentifier,
    countHaskellTokenSequence,
    listHaskellSources,
    readHaskellSources,
    readUtf8,
) where

import qualified Data.ByteString as ByteString
import Data.Char (isSpace)
import Data.List (sort)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (takeExtension, (</>))
import System.IO (readFile')
import Test.Tasty.HUnit (assertFailure)

{- | The Haskell lexemes of a source, comments removed.

A string literal is one token that keeps its quotes, so @"bash"@ is the token
@\"bash\"@ with the quotation marks, and an identifier mentioned only in a
comment is not a token at all.
-}
haskellTokens :: String -> [String]
haskellTokens source =
    case dropWhile isSpace source of
        "" -> []
        '-' : '-' : remaining -> haskellTokens (dropLineComment remaining)
        '{' : '-' : '#' : remaining -> "{" : "-#" : haskellTokens remaining
        '{' : '-' : remaining -> haskellTokens (dropBlockComment 1 remaining)
        significant ->
            case lex significant of
                [(token, remaining)]
                    | not (null token) && remaining /= significant -> token : haskellTokens remaining
                _ -> haskellTokens (drop 1 significant)

dropLineComment :: String -> String
dropLineComment source =
    case dropWhile (/= '\n') source of
        _newline : remaining -> remaining
        [] -> []

dropBlockComment :: Int -> String -> String
dropBlockComment _depth [] = []
dropBlockComment depth ('{' : '-' : remaining) = dropBlockComment (depth + 1) remaining
dropBlockComment depth ('-' : '}' : remaining)
    | depth == 1 = remaining
    | otherwise = dropBlockComment (depth - 1) remaining
dropBlockComment depth (_ : remaining) = dropBlockComment depth remaining

-- | How many tokens of the source are exactly this identifier.
countHaskellIdentifier :: String -> String -> Int
countHaskellIdentifier identifier = length . filter (== identifier) . haskellTokens

-- | How many times the token sequence occurs, non-overlapping.
countHaskellTokenSequence :: [String] -> String -> Int
countHaskellTokenSequence [] _source = 0
countHaskellTokenSequence expected source = count (haskellTokens source)
  where
    count [] = 0
    count remaining@(_ : rest)
        | take (length expected) remaining == expected = 1 + count (drop (length expected) remaining)
        | otherwise = count rest

-- | Every @.hs@ file under the directory, depth-first in sorted order.
listHaskellSources :: FilePath -> IO [FilePath]
listHaskellSources directory = do
    entries <- sort <$> listDirectory directory
    concat <$> traverse descend entries
  where
    descend entry = do
        let path = directory </> entry
        nested <- doesDirectoryExist path
        if nested
            then listHaskellSources path
            else pure [path | takeExtension path == ".hs"]

-- | 'listHaskellSources', paired with each file's contents.
readHaskellSources :: FilePath -> IO [(FilePath, String)]
readHaskellSources directory = do
    paths <- listHaskellSources directory
    traverse (\path -> (,) path <$> readFile' path) paths

{- | The contents of one file, read as bytes and decoded as UTF-8 whatever the process locale is.

A file that is not valid UTF-8 fails the case and names its path, so a guard never judges
text that a locale decoder replaced or refused on its own terms.
-}
readUtf8 :: FilePath -> IO String
readUtf8 path = do
    bytes <- ByteString.readFile path
    either (assertFailure . invalidUtf8) (pure . T.unpack) (TextEncoding.decodeUtf8' bytes)
  where
    invalidUtf8 decodeFailure = path ++ " is not valid UTF-8: " ++ show decodeFailure
