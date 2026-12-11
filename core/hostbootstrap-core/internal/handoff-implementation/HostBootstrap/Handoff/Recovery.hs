{-# LANGUAGE OverloadedStrings #-}

{- | Neutral canonical bytes for one recovery child package.

This Cabal-private module owns only the bounded two-field codec. It imports no
handoff authority, cryptography, protected store, receiver, or catalog owner.
-}
module HostBootstrap.Handoff.Recovery (
    RecoveryChildPackage,
    recoveryChildPackageKernel,
    recoveryChildPackageFromWireKernel,
    renderRecoveryChildPackageKernel,
    withRecoveryChildPackageKernel,
    RecoveredFrameWork (..),
    RecoveredFrameMember (..),
    renderRecoveredFrameWorkKernel,
    readRecoveredFrameWorkKernel,
    RecoveredFrameAdapters (..),
    RecoveredMemberAdapter (..),
    isRecoveredFrameBatchWireKernel,
    renderRecoveredFrameAdaptersKernel,
    readRecoveredFrameAdaptersKernel,
)
where

import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.List (nub)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64, Word8)

-- | Exact child configuration and recovery adapter transported as one payload.
data RecoveryChildPackage = RecoveryChildPackage ByteString ByteString

recoveryPackageLimit :: Word64
recoveryPackageLimit = 8 * 1024 * 1024

-- | Package-private checked constructor for the eventual catalog producer.
recoveryChildPackageKernel ::
    ByteString ->
    ByteString ->
    Either Text RecoveryChildPackage
recoveryChildPackageKernel childConfig adapter = do
    require (not (ByteString.null childConfig)) "has an empty child config"
    require (not (ByteString.null adapter)) "has an empty recovery adapter"
    require
        ( 16
            + toInteger (ByteString.length childConfig)
            + toInteger (ByteString.length adapter)
            <= toInteger recoveryPackageLimit
        )
        "is larger than the bounded recovery payload"
    pure (RecoveryChildPackage childConfig adapter)

-- | Strictly decode exactly two canonical frames.
recoveryChildPackageFromWireKernel ::
    ByteString ->
    Either Text RecoveryChildPackage
recoveryChildPackageFromWireKernel raw = do
    require
        (fromIntegral (ByteString.length raw) <= recoveryPackageLimit)
        "is larger than the bounded recovery payload"
    (childConfig, afterConfig) <- takeRecoveryFrame raw
    (adapter, trailing) <- takeRecoveryFrame afterConfig
    require (ByteString.null trailing) "has trailing bytes"
    package <- recoveryChildPackageKernel childConfig adapter
    require
        (renderRecoveryChildPackageKernel package == raw)
        "is not canonical"
    pure package

-- | Canonical two-frame package bytes.
renderRecoveryChildPackageKernel :: RecoveryChildPackage -> ByteString
renderRecoveryChildPackageKernel (RecoveryChildPackage childConfig adapter) =
    recoveryFrame childConfig <> recoveryFrame adapter

-- | Expose package fields only to a package-internal continuation.
withRecoveryChildPackageKernel ::
    RecoveryChildPackage ->
    (ByteString -> ByteString -> result) ->
    result
withRecoveryChildPackageKernel (RecoveryChildPackage childConfig adapter) use =
    use childConfig adapter

{- | The separately tagged first field of an abandoned-frame recovery package.
The signed outer package binds this wire to the exact one-use Destroy offer.
Passing a decoded value alone grants no permission to run a release.
-}
data RecoveredFrameWork = RecoveredFrameWork
    { recoveredWorkPlan :: Text
    , recoveredWorkSpec :: Text
    , recoveredWorkConfigDigest :: Text
    , recoveredWorkFrame :: Text
    , recoveredWorkSetDigest :: Text
    , recoveredWorkSnapshot :: ByteString
    , recoveredWorkMembers :: [RecoveredFrameMember]
    }
    deriving (Eq, Show)

data RecoveredFrameMember = RecoveredFrameMember Text ByteString
    deriving (Eq, Show)

data RecoveredFrameAdapters = RecoveredFrameAdapters Text Text [RecoveredMemberAdapter]
    deriving (Eq, Show)

data RecoveredMemberAdapter = RecoveredMemberAdapter Text Text Word64
    deriving (Eq, Show)

recoveredFrameAdapterDomain :: ByteString
recoveredFrameAdapterDomain = "hostbootstrap/recovered-frame-adapter"

isRecoveredFrameBatchWireKernel :: ByteString -> Bool
isRecoveredFrameBatchWireKernel = ByteString.isPrefixOf (recoveryFrame recoveredFrameAdapterDomain <> recoveryFrame "2")

renderRecoveredFrameAdaptersKernel :: RecoveredFrameAdapters -> Either Text ByteString
renderRecoveredFrameAdaptersKernel (RecoveredFrameAdapters digest frame members) = do
    require (Text.length digest == 64 && Text.all (`elem` ("0123456789abcdef" :: String)) digest) "the recovered adapter set digest is malformed"
    require (not (Text.null frame)) "the recovered adapter frame is empty"
    require (not (null members) && length members <= recoveredFrameMemberLimit) "the recovered adapter count is outside its bounds"
    let operations = [operation | RecoveredMemberAdapter operation _ _ <- members]
    require (length operations == length (nub operations)) "the recovered adapter repeats an operation"
    require (all valid members) "the recovered adapter is outside the closed table"
    let prefix = [recoveredFrameAdapterDomain, "2", utf8 digest, utf8 frame, encodeWord (fromIntegral (length members))]
        raw = ByteString.concat (map recoveryFrame (prefix <> concatMap memberFields members))
    require (fromIntegral (ByteString.length raw) <= recoveryPackageLimit) "the recovered adapter exceeds its wire bound"
    pure raw
  where
    valid (RecoveredMemberAdapter operation kind revision) =
        not (Text.null operation) && kind `elem` ["preserve", "core-managed", "project-managed", "step-declared"] && revision == 1
    memberFields (RecoveredMemberAdapter operation kind revision) = [utf8 operation, utf8 kind, encodeWord revision]
    utf8 = TextEncoding.encodeUtf8
    encodeWord = ByteString.pack . word64BigEndian

readRecoveredFrameAdaptersKernel :: ByteString -> Either Text RecoveredFrameAdapters
readRecoveredFrameAdaptersKernel raw = do
    require (fromIntegral (ByteString.length raw) <= recoveryPackageLimit) "the recovered adapter exceeds its wire bound"
    (domain, afterDomain) <- takeRecoveryFrame raw
    (version, afterVersion) <- takeRecoveryFrame afterDomain
    require (domain == recoveredFrameAdapterDomain && version == "2") "the recovered adapter set header is unsupported"
    (digest, afterDigest) <- takeRecoveryText afterVersion
    (frame, afterFrame) <- takeRecoveryText afterDigest
    (count, entries) <- takeRecoveryWord afterFrame
    require (count > 0 && count <= fromIntegral recoveredFrameMemberLimit) "the recovered adapter count is outside its bounds"
    (members, trailing) <- readMembers count entries
    require (ByteString.null trailing) "the recovered adapter has trailing bytes"
    let admitted = RecoveredFrameAdapters digest frame members
    canonical <- renderRecoveredFrameAdaptersKernel admitted
    require (canonical == raw) "the recovered adapter is not canonical"
    pure admitted
  where
    readMembers 0 bytes = Right ([], bytes)
    readMembers remaining bytes = do
        (operation, afterOperation) <- takeRecoveryText bytes
        (kind, afterKind) <- takeRecoveryText afterOperation
        (revision, next) <- takeRecoveryWord afterKind
        (rest, trailing) <- readMembers (remaining - 1) next
        pure (RecoveredMemberAdapter operation kind revision : rest, trailing)

recoveredFrameMemberLimit :: Int
recoveredFrameMemberLimit = 128

recoveredFrameDomain :: ByteString
recoveredFrameDomain = "hostbootstrap/recovered-frame-work"

renderRecoveredFrameWorkKernel :: RecoveredFrameWork -> Either Text ByteString
renderRecoveredFrameWorkKernel work = do
    require (all (not . Text.null) [recoveredWorkPlan work, recoveredWorkSpec work, recoveredWorkConfigDigest work, recoveredWorkFrame work, recoveredWorkSetDigest work]) "has missing frame coordinates"
    require (not (ByteString.null (recoveredWorkSnapshot work))) "has no retained snapshot"
    require (not (null members) && length members <= recoveredFrameMemberLimit) "has an invalid recovered member count"
    require (length operations == length (nub operations)) "has repeated recovered operations"
    require (all valid members) "has a malformed recovered member"
    require (fromIntegral (ByteString.length rendered) <= recoveryPackageLimit) "is larger than the bounded recovery payload"
    pure rendered
  where
    members = recoveredWorkMembers work
    operations = [operation | RecoveredFrameMember operation _ <- members]
    valid (RecoveredFrameMember operation predecessor) = not (Text.null operation || ByteString.null predecessor)
    rendered =
        ByteString.concat $
            map
                recoveryFrame
                [ recoveredFrameDomain
                , "1"
                , TextEncoding.encodeUtf8 (recoveredWorkPlan work)
                , TextEncoding.encodeUtf8 (recoveredWorkSpec work)
                , TextEncoding.encodeUtf8 (recoveredWorkConfigDigest work)
                , TextEncoding.encodeUtf8 (recoveredWorkFrame work)
                , TextEncoding.encodeUtf8 (recoveredWorkSetDigest work)
                , recoveredWorkSnapshot work
                , ByteString.pack (word64BigEndian (fromIntegral (length members)))
                ]
                <> concatMap memberFrames members
    memberFrames (RecoveredFrameMember operation predecessor) =
        map recoveryFrame [TextEncoding.encodeUtf8 operation, predecessor]

readRecoveredFrameWorkKernel :: ByteString -> Either Text RecoveredFrameWork
readRecoveredFrameWorkKernel raw = do
    require (fromIntegral (ByteString.length raw) <= recoveryPackageLimit) "is larger than the bounded recovery payload"
    (domain, a) <- takeRecoveryFrame raw
    (version, b) <- takeRecoveryFrame a
    require (domain == recoveredFrameDomain && version == "1") "has an unsupported recovered frame work header"
    (plan, c) <- takeRecoveryText b
    (spec, d) <- takeRecoveryText c
    (configDigest, e) <- takeRecoveryText d
    (frame, f) <- takeRecoveryText e
    (setDigest, g) <- takeRecoveryText f
    (snapshot, h) <- takeRecoveryFrame g
    (count, entries) <- takeRecoveryWord h
    require (count > 0 && count <= fromIntegral recoveredFrameMemberLimit) "has an invalid recovered member count"
    (members, trailing) <- readMembers count entries
    require (ByteString.null trailing) "has trailing bytes"
    let result = RecoveredFrameWork plan spec configDigest frame setDigest snapshot members
    rendered <- renderRecoveredFrameWorkKernel result
    require (rendered == raw) "is not canonical"
    pure result
  where
    readMembers 0 bytes = Right ([], bytes)
    readMembers remaining bytes = do
        (operation, predecessorField) <- takeRecoveryText bytes
        (predecessor, next) <- takeRecoveryFrame predecessorField
        (rest, trailing) <- readMembers (remaining - 1) next
        Right (RecoveredFrameMember operation predecessor : rest, trailing)

takeRecoveryText :: ByteString -> Either Text (Text, ByteString)
takeRecoveryText bytes = do
    (field, trailing) <- takeRecoveryFrame bytes
    value <- either (const (Left "has a non-UTF-8 recovered frame field")) Right (TextEncoding.decodeUtf8' field)
    pure (value, trailing)

takeRecoveryWord :: ByteString -> Either Text (Word64, ByteString)
takeRecoveryWord bytes = do
    (field, trailing) <- takeRecoveryFrame bytes
    require (ByteString.length field == 8) "has an invalid recovered word field"
    pure (bigEndianWord64 (ByteString.unpack field), trailing)

require :: Bool -> Text -> Either Text ()
require True _ = Right ()
require False detail = Left detail

recoveryFrame :: ByteString -> ByteString
recoveryFrame payload =
    ByteString.pack (word64BigEndian (fromIntegral (ByteString.length payload)))
        <> payload

takeRecoveryFrame :: ByteString -> Either Text (ByteString, ByteString)
takeRecoveryFrame raw
    | ByteString.length raw < 8 = Left "is truncated before a frame header"
    | declared > recoveryPackageLimit = Left "contains an oversized field"
    | fromIntegral (ByteString.length body) < declared =
        Left "is truncated inside a field"
    | otherwise = Right (ByteString.splitAt (fromIntegral declared) body)
  where
    (header, body) = ByteString.splitAt 8 raw
    declared = bigEndianWord64 (ByteString.unpack header)

word64BigEndian :: Word64 -> [Word8]
word64BigEndian value =
    [fromIntegral ((value `shiftR` shift) .&. 0xff) | shift <- [56, 48, 40, 32, 24, 16, 8, 0]]

bigEndianWord64 :: [Word8] -> Word64
bigEndianWord64 = foldl (\value byte -> (value `shiftL` 8) .|. fromIntegral byte) 0
