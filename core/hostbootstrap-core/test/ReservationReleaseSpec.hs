{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

-- | The record tape's refusal to release a reservation another owner now holds, shared with its isolated mutation proof.
module ReservationReleaseSpec (foreignReleaseRefused) where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.Text (Text)
import HostBootstrap.Ownership.Object (
    ObjectIdentity,
    ObjectKind (OwnedDirectory),
    Origin (OriginAbsent, OriginPresent),
    OriginRecord,
    mkObjectIdentity,
    originRecord,
    renderOriginRecord,
    storeFault,
 )
import HostBootstrap.Ownership.Tape (
    RecordSubject (RecordSubject, subjectBinding, subjectRecord),
    forgetRecordAtVersion,
    recordTape,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError (ProtectedVersionMismatch),
    ProtectedRecord (protectedRecordVersion),
    ProtectedSession,
    RecordKey,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    readProtectedRecord,
    recordKeyText,
    sessionStoreRoot,
    withProtectedEntry,
 )
import System.Directory (doesFileExist)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | A release that retained an earlier version of a reservation's record is refused once
another owner's write has superseded that version, and the record the other owner holds keeps
its bytes.

The expected image is the literal record file, written out here independently of the tape and
of the store's own decoder, so the designated assertion compares the file the store left on
disk with the exact bytes the intervening owner published.
-}
foreignReleaseRefused :: TestTree
foreignReleaseRefused =
    testCase "version-qualified forget refuses a real intervening write without changing it" $
        withEntry $ \session -> do
            key <- expectKey "tape-versioned-stale"
            before <- publishRawTapeRecord session key (renderOriginRecord sampleRecord)
            let version = protectedRecordVersion before
            _ <-
                expectRight
                    =<< compareAndSwapProtectedRecord session key (ExpectVersion version) (renderOriginRecord otherRecord)
            after <- expectTapeRecord session key
            let failure = ProtectedVersionMismatch (recordKeyText key) (Just version) (Just (protectedRecordVersion after))
                recordFile = sessionStoreRoot session </> "records" </> "tape-versioned-stale.rec"
            released <- forgetRecordAtVersion (recordTape session tapeSubject) key version
            recordBytes recordFile >>= (@?= Just heldEnvelope)
            released @?= Left (storeFault "forget the sample origin record" failure)
            readProtectedRecord session key >>= (@?= Right (Just after))

{- | The record file the intervening owner's write left, byte for byte: the store envelope at
the successor version, then the one-line origin record about the other object.
-}
heldEnvelope :: ByteString
heldEnvelope = "hbps1 2\nownership 1 directory 616e6f746865722d6f626a656374 - -\n"

-- | The bytes behind a record path, or its absence, read without the store or the tape.
recordBytes :: FilePath -> IO (Maybe ByteString)
recordBytes path = do
    present <- doesFileExist path
    if present then Just <$> ByteString.readFile path else pure Nothing

withEntry :: (forall session. ProtectedSession session -> IO ()) -> IO ()
withEntry use =
    withSystemTempDirectory "hostbootstrap-ownership" $ \root -> do
        opened <- openProtectedStore root
        case opened of
            Left fault -> assertFailure ("could not open the protected store: " <> show fault)
            Right store -> do
                held <- withProtectedEntry store (\session -> Right <$> use session)
                either
                    (\fault -> assertFailure ("the protected entry failed: " <> show fault))
                    pure
                    held

expectRight :: (Show failure) => Either failure value -> IO value
expectRight = either (assertFailure . show) pure

expectKey :: Text -> IO RecordKey
expectKey name =
    either (\fault -> assertFailure ("could not mint a record key: " <> show fault)) pure (mkRecordKey name)

-- | Actual protected-store writes keep envelope versions independent of tape assertions.
publishRawTapeRecord :: ProtectedSession session -> RecordKey -> ByteString -> IO ProtectedRecord
publishRawTapeRecord session key bytes = do
    written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
    _ <- expectRight written
    expectTapeRecord session key

expectTapeRecord :: ProtectedSession session -> RecordKey -> IO ProtectedRecord
expectTapeRecord session key = do
    stored <- expectRight =<< readProtectedRecord session key
    maybe (assertFailure "expected the durable tape record") pure stored

tapeSubject :: RecordSubject
tapeSubject =
    RecordSubject
        { subjectRecord = "the sample origin record"
        , subjectBinding = "bind the sample identity"
        }

sampleRecord :: OriginRecord
sampleRecord = originRecord OwnedDirectory OriginAbsent

otherRecord :: OriginRecord
otherRecord = originRecord OwnedDirectory (OriginPresent (forceIdentity "another-object"))

forceIdentity :: ByteString -> ObjectIdentity
forceIdentity raw =
    either (\fault -> error ("the fixture identity is not one: " <> show fault)) id (mkObjectIdentity raw)
