{- | Primitive snapshot representations shared by the plan kernel.

Canonical admission, encoding, decoding, and descriptive projections remain in
the main library. This Cabal-private unit owns no authority or plan producer.
-}
module HostBootstrap.Lifecycle.Snapshot.Core (
    CanonicalPlanSnapshot (..),
    StablePlanSnapshot (..),
    canonicalPlanSnapshotFormatVersion,
)
where

import Data.ByteString (ByteString)
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)

-- | The primitive fields retained by one exact canonical plan snapshot.
data CanonicalPlanSnapshot = CanonicalPlanSnapshot
    { internalSnapshotFormatVersion :: Word64
    , internalSnapshotRoot :: FilePath
    , internalSnapshotSpecDigest :: Text
    , internalSnapshotConfigDigest :: Text
    , internalSnapshotBytes :: ByteString
    , internalSnapshotDigest :: Text
    }
    deriving (Eq)

instance Show CanonicalPlanSnapshot where
    show snapshot =
        "CanonicalPlanSnapshot<v"
            <> show (internalSnapshotFormatVersion snapshot)
            <> ", "
            <> Text.unpack (internalSnapshotDigest snapshot)
            <> ">"

-- | Pure canonical bytes projected from an exact admitted plan.
newtype StablePlanSnapshot = StablePlanSnapshot CanonicalPlanSnapshot
    deriving (Eq)

instance Show StablePlanSnapshot where
    show (StablePlanSnapshot snapshot) = show snapshot

{- | The stable wire version for plans using the default membership rule.
Explicit membership uses its own encoding. Each version retains its own
interpretation of the bytes.
-}
canonicalPlanSnapshotFormatVersion :: Word64
canonicalPlanSnapshotFormatVersion = 11
