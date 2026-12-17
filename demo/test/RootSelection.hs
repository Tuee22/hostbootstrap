{- | The two roots the demo suite reads, each selected by the file that names its role.

The suite runs inside the consumer package, and the consumer sits inside the
checkout that holds the foundation. Inspecting the consumer's own sources and
inspecting the foundation's are two different questions. Asking both of the
nearest directory that holds a documentation tree and a plan tree answers them
with the consumer itself the moment the consumer carries trees of its own, and
every foundation read then lands inside the consumer. A role is therefore
selected only by the file that names it, never by a walk toward documentation
markers, and each selector yields a type of its own, so a root of one kind
cannot be handed to the path builder of the other.

The newtype constructors are not exported. A root is held only through its
selector, and 'consumerPath' and 'outerPath' are the only ways to name a file
inside one. The types decide which root a path is built below. They do not
follow the path into a reader, which takes any 'FilePath'.
-}
module RootSelection (
    ConsumerRoot,
    OuterCheckout,
    RootRefusal (..),
    consumerMarker,
    outerMarker,
    consumerPath,
    outerPath,
    selectConsumerRoot,
    selectOuterCheckout,
    requireConsumerRoot,
    requireOuterCheckout,
    renderRootRefusal,
) where

import System.Directory (canonicalizePath, doesFileExist, getCurrentDirectory)
import System.FilePath (dropTrailingPathSeparator, joinPath, takeDirectory, (</>))
import Test.Tasty.HUnit (assertFailure)

-- | The consumer's package directory, canonical and without a trailing separator.
newtype ConsumerRoot = ConsumerRoot FilePath
    deriving (Eq, Show)

-- | The checkout the consumer sits in: the consumer's parent directory, which holds the foundation package.
newtype OuterCheckout = OuterCheckout FilePath
    deriving (Eq, Show)

-- | Why a directory is not the root a selector was asked for, with the directory the selector examined.
data RootRefusal
    = -- | The directory holds no consumer package description.
      NotConsumerRoot FilePath
    | -- | The consumer's parent directory holds no foundation package description.
      NoOuterCheckout FilePath
    deriving (Eq, Show)

-- | The file whose presence makes a directory the consumer's package root.
consumerMarker :: FilePath
consumerMarker = "hostbootstrap-demo.cabal"

-- | The segments, below the outer checkout, of the foundation package description whose presence makes a directory the outer checkout.
outerMarker :: [FilePath]
outerMarker = ["core", "hostbootstrap-core", "hostbootstrap-core.cabal"]

-- | A path below the consumer root, one segment at a time. No segment names the root itself.
consumerPath :: ConsumerRoot -> [FilePath] -> FilePath
consumerPath (ConsumerRoot root) segments = joinPath (root : segments)

-- | A path below the outer checkout, one segment at a time. No segment names the checkout itself.
outerPath :: OuterCheckout -> [FilePath] -> FilePath
outerPath (OuterCheckout root) segments = joinPath (root : segments)

{- | The consumer root a directory is: the directory itself, canonicalized, when it holds 'consumerMarker'.

It never looks above the directory and never looks at a documentation or plan tree.
-}
selectConsumerRoot :: FilePath -> IO (Either RootRefusal ConsumerRoot)
selectConsumerRoot directory = do
    root <- dropTrailingPathSeparator <$> canonicalizePath directory
    marked <- doesFileExist (root </> consumerMarker)
    pure (if marked then Right (ConsumerRoot root) else Left (NotConsumerRoot root))

{- | The outer checkout a consumer sits in: its parent directory, when that directory holds the foundation package.

A consumer with no checkout around it, or one at the filesystem root, has none.
-}
selectOuterCheckout :: ConsumerRoot -> IO (Either RootRefusal OuterCheckout)
selectOuterCheckout (ConsumerRoot root) = do
    let parent = takeDirectory root
    marked <- doesFileExist (parent </> joinPath outerMarker)
    pure (if marked then Right (OuterCheckout parent) else Left (NoOuterCheckout parent))

-- | The consumer root of the directory the suite runs in. A refusal fails the case with its message.
requireConsumerRoot :: IO ConsumerRoot
requireConsumerRoot = getCurrentDirectory >>= selectConsumerRoot >>= admit

-- | The outer checkout of the consumer the suite runs in. A refusal fails the case with its message.
requireOuterCheckout :: IO OuterCheckout
requireOuterCheckout = requireConsumerRoot >>= selectOuterCheckout >>= admit

admit :: Either RootRefusal root -> IO root
admit = either (assertFailure . renderRootRefusal) pure

-- | The directory a refusal examined and the file whose absence refused it.
renderRootRefusal :: RootRefusal -> String
renderRootRefusal refusal = case refusal of
    NotConsumerRoot directory ->
        directory ++ " is not the consumer root: it holds no " ++ consumerMarker ++ ", and the suite runs from the demo package directory"
    NoOuterCheckout directory ->
        directory ++ " is not the outer checkout: it holds no " ++ joinPath outerMarker ++ ", and the demo sits inside the checkout that holds the foundation"
