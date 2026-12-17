{-# LANGUAGE OverloadedStrings #-}

-- | Link destinations and generated heading IDs from the rendered Markdown.
module HostBootstrap.Quality.Markdown (
    Markdown (..),
    LocalDestination (..),
    parseMarkdown,
    localDestination,
)
where

import Commonmark (Html, commonmarkWith, defaultSyntaxSpec, renderHtml)
import Commonmark.Extensions (gfmExtensions)
import Data.Bifunctor (first)
import Data.Functor.Identity (runIdentity)
import Data.List (isPrefixOf)
import Data.Maybe (isJust)
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Lazy as LazyText
import Network.URI (parseURI, unEscapeString)
import Text.HTML.TagSoup (Tag (TagOpen), parseTags)

data Markdown = Markdown
    { linkDestinations :: [String]
    , headingIds :: Set.Set String
    }

data LocalDestination = LocalDestination
    { destinationPath :: FilePath
    , destinationFragment :: String
    }

parseMarkdown :: FilePath -> String -> Either String Markdown
parseMarkdown file source = summary <$> first show parsed
  where
    parsed = runIdentity (commonmarkWith (gfmExtensions <> defaultSyntaxSpec) file (Text.pack source))
    summary :: Html () -> Markdown
    summary html =
        let tags = parseTags (LazyText.toStrict (renderHtml html))
         in Markdown
                { linkDestinations =
                    [Text.unpack target | TagOpen name attributes <- tags, name == "a", Just target <- [lookup "href" attributes]]
                , headingIds =
                    Set.fromList
                        [ Text.unpack anchor
                        | TagOpen name attributes <- tags
                        , name `elem` ["h1", "h2", "h3", "h4", "h5", "h6"]
                        , Just anchor <- [lookup "id" attributes]
                        ]
                }

localDestination :: String -> Maybe LocalDestination
localDestination target
    | "/" `isPrefixOf` target || isJust (parseURI target) = Nothing
    | otherwise =
        let (pathWithQuery, fragment) = break (== '#') target
         in Just
                LocalDestination
                    { destinationPath = unEscapeString (takeWhile (/= '?') pathWithQuery)
                    , destinationFragment = unEscapeString (drop 1 fragment)
                    }
