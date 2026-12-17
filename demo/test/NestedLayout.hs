{- | Temporary directory trees that stand in for the layout the demo lives in.

Each tree is built under a canonical temporary directory, so the paths a case
compares are the paths a selector derives, and every file in it is empty: the
selectors read only whether a role's marker exists. The trees are the regression
fixture for the nested layout, a consumer that carries documentation and plan
trees of its own inside a checkout that carries them too.

Two further trees hold a copy of the consumer's own governed tree. The governed
layout puts the copy in the consumer and in the checkout around it, so a control
can break one root and watch the other, and the relocated copy stands alone in a
fresh directory, so nothing outside the consumer can satisfy a link. The text
helpers edit and write those copies as UTF-8 bytes whatever the locale, and
refuse an edit that does not find exactly the place it names.
-}
module NestedLayout (
    NestedLayout (..),
    InnerDocumentation (..),
    withRoleLayout,
    withAloneConsumer,
    governedEntries,
    copyGoverned,
    withGovernedLayout,
    withRelocated,
    changeOnce,
    truncateBefore,
    appendText,
    writeText,
) where

import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import RootSelection (ConsumerRoot, consumerMarker, consumerPath, outerMarker)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath (joinPath, takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty.HUnit (assertFailure)

{- | A checkout and the consumer package directory inside it.

The checkout holds a documentation tree, a plan tree and the foundation package
description. The consumer holds its own package description.
-}
data NestedLayout = NestedLayout
    { layoutOuter :: FilePath
    , layoutInner :: FilePath
    }

-- | Whether the consumer of a layout carries a documentation tree and a plan tree of its own.
data InnerDocumentation
    = InnerHasDocumentation
    | InnerLacksDocumentation

{- | A checkout with a consumer inside it, built under a canonical temporary directory that the action's end removes.

With 'InnerLacksDocumentation' the consumer carries neither tree, so the nearest
directory that holds both of them is the checkout. With 'InnerHasDocumentation'
the consumer carries both, so the nearest directory that holds them is the
consumer itself.
-}
withRoleLayout :: InnerDocumentation -> (NestedLayout -> IO a) -> IO a
withRoleLayout documentation action =
    withCanonicalTemporary "hostbootstrap-nested-layout" $ \fresh -> do
        layout <- createRoleLayout documentation fresh
        action layout

-- | The checkout and the consumer inside it, created under a fresh directory.
createRoleLayout :: InnerDocumentation -> FilePath -> IO NestedLayout
createRoleLayout documentation fresh = do
    let outer = fresh </> "outer"
        inner = outer </> "demo"
    createDocumentationTrees outer
    createEmptyFile (outer </> joinPath outerMarker)
    createEmptyFile (inner </> consumerMarker)
    case documentation of
        InnerHasDocumentation -> createDocumentationTrees inner
        InnerLacksDocumentation -> pure ()
    pure NestedLayout{layoutOuter = outer, layoutInner = inner}

{- | A consumer with nothing around it, built under a canonical temporary directory that the action's end removes.

The consumer carries both trees, and the directory that holds it holds nothing else.
-}
withAloneConsumer :: (FilePath -> IO a) -> IO a
withAloneConsumer action =
    withCanonicalTemporary "hostbootstrap-alone-consumer" $ \fresh -> do
        let consumer = fresh </> "consumer"
        createEmptyFile (consumer </> consumerMarker)
        createDocumentationTrees consumer
        action consumer

{- | The entries of a consumer root that carry its governed documentation: the three entry documents, the two trees and the
directory of the overlay that declares the release.
-}
governedEntries :: [FilePath]
governedEntries = ["README.md", "AGENTS.md", "CLAUDE.md", "documents", "DEVELOPMENT_PLAN", "quality"]

-- | Copy the governed entries of a consumer root into a directory, byte for byte.
copyGoverned :: ConsumerRoot -> FilePath -> IO ()
copyGoverned root destination =
    forM_ governedEntries (\entry -> copyTree (consumerPath root [entry]) (destination </> entry))

{- | The nested layout of 'withRoleLayout', with a copy of the consumer's governed tree in the consumer and in the checkout.

The checkout is a governed stand-in: it holds the same authored files, so the
controls can break the same input in either root and observe the other.
-}
withGovernedLayout :: ConsumerRoot -> (NestedLayout -> IO a) -> IO a
withGovernedLayout root action =
    withRoleLayout InnerHasDocumentation $ \layout -> do
        copyGoverned root (layoutInner layout)
        copyGoverned root (layoutOuter layout)
        action layout

{- | A copy of the consumer's governed tree at @\<fresh\>/consumer@, with nothing else in the fresh directory.

A link that leaves the consumer finds nothing to resolve to, which is what a
consumer checked out on its own looks like.
-}
withRelocated :: ConsumerRoot -> (FilePath -> IO a) -> IO a
withRelocated root action =
    withCanonicalTemporary "hostbootstrap-relocated-consumer" $ \fresh -> do
        let consumer = fresh </> "consumer"
        createDirectoryIfMissing True consumer
        copyGoverned root consumer
        action consumer

{- | Replace the one occurrence of a text in a file. The file is read and written as UTF-8 bytes whatever the locale, and a
file that holds the needle zero times or more than once fails the case instead of being edited.
-}
changeOnce :: FilePath -> String -> String -> IO ()
changeOnce path needle replacement =
    rewriteText path $ \text -> do
        (before, after) <- splitOnce path needle text
        pure (before <> Text.pack replacement <> after)

{- | Keep the text of a file that comes before the one occurrence of a needle. The same refusals as 'changeOnce' apply.

A heading needle that begins with a line break and ends with one does not match a deeper heading that contains it.
-}
truncateBefore :: FilePath -> String -> IO ()
truncateBefore path needle =
    rewriteText path $ \text -> fst <$> splitOnce path needle text

-- | Add text at the end of a file, under the same encoding rules as 'changeOnce'.
appendText :: FilePath -> String -> IO ()
appendText path added = rewriteText path (\text -> Right (text <> Text.pack added))

-- | Write a new file as UTF-8 bytes whatever the locale, creating the directories it needs.
writeText :: FilePath -> String -> IO ()
writeText path content = do
    createDirectoryIfMissing True (takeDirectory path)
    ByteString.writeFile path (TextEncoding.encodeUtf8 (Text.pack content))

withCanonicalTemporary :: String -> (FilePath -> IO a) -> IO a
withCanonicalTemporary template action =
    withSystemTempDirectory template (\directory -> canonicalizePath directory >>= action)

-- | The documentation tree and the plan tree a checkout is recognized by, both empty.
createDocumentationTrees :: FilePath -> IO ()
createDocumentationTrees directory =
    forM_ ["documents", "DEVELOPMENT_PLAN"] (\name -> createDirectoryIfMissing True (directory </> name))

createEmptyFile :: FilePath -> IO ()
createEmptyFile path = do
    createDirectoryIfMissing True (takeDirectory path)
    writeFile path ""

-- | A directory tree or a file copied to a path, creating the directories the copy needs.
copyTree :: FilePath -> FilePath -> IO ()
copyTree source target = do
    isDirectory <- doesDirectoryExist source
    if isDirectory
        then do
            createDirectoryIfMissing True target
            entries <- listDirectory source
            forM_ entries (\entry -> copyTree (source </> entry) (target </> entry))
        else do
            createDirectoryIfMissing True (takeDirectory target)
            copyFile source target

{- | Read a file as strict UTF-8 with line breaks folded to LF, as the documentation validator reads it, apply an edit, and
write the result back as UTF-8. A file that does not decode, or an edit that refuses, fails the case.
-}
rewriteText :: FilePath -> (Text.Text -> Either String Text.Text) -> IO ()
rewriteText path edit = do
    bytes <- ByteString.readFile path
    text <- case TextEncoding.decodeUtf8' bytes of
        Left problem -> assertFailure (path ++ " is not valid UTF-8: " ++ show problem)
        Right decoded -> pure (Text.replace (Text.pack "\r\n") (Text.pack "\n") decoded)
    case edit text of
        Left refusal -> assertFailure refusal
        Right edited -> ByteString.writeFile path (TextEncoding.encodeUtf8 edited)

-- | The text before and after the one occurrence of a needle, or why the file does not hold exactly one.
splitOnce :: FilePath -> String -> Text.Text -> Either String (Text.Text, Text.Text)
splitOnce path needle text
    | null needle = Left (path ++ ": the text to find is empty")
    | otherwise = case Text.splitOn (Text.pack needle) text of
        [before, after] -> Right (before, after)
        parts -> Left (path ++ " holds " ++ describeOccurrences parts ++ ", and the edit needs exactly one")
  where
    describeOccurrences parts = show (length parts - 1) ++ " occurrences of " ++ show needle
