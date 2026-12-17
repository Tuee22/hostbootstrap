{-# LANGUAGE OverloadedStrings #-}

-- | The protected store's stale-write refusal, shared with its isolated mutation proof.
module ProtectedStoreWriteSpec (staleWriteRefused) where

import qualified Data.ByteString as ByteString
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError (ProtectedVersionMismatch),
    ProtectedRecord (protectedRecordBytes),
    ProtectedStore,
    RecordKey,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    protectedStoreRoot,
    readProtectedRecord,
    withProtectedEntry,
 )
import System.Directory (listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | A write against a version another writer already superseded is refused and the
durable record keeps its bytes.

The expected image is the literal record encoding, written here independently of the
store's own decoder, so the designated assertion compares the file the store left on
disk with the exact bytes the current version published.
-}
staleWriteRefused :: TestTree
staleWriteRefused =
    testCase "a write against a stale version is refused and changes nothing" $
        withStore $ \store -> do
            key <- expectKey "beta"
            first <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "one"
            stale <- either (assertFailure . show) pure first
            _ <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key (ExpectVersion stale) "two"
            let recordFile = protectedStoreRoot store </> "records" </> "beta.rec"
            ByteString.readFile recordFile >>= (@?= "hbps1 2\ntwo")
            racing <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key (ExpectVersion stale) "three"
            ByteString.readFile recordFile >>= (@?= "hbps1 2\ntwo")
            case racing of
                Right version ->
                    assertFailure ("expected a version mismatch, wrote " <> show version)
                Left failure -> case failure of
                    ProtectedVersionMismatch{} -> pure ()
                    other -> assertFailure ("expected a version mismatch, got " <> show other)
            observed <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            fmap (fmap protectedRecordBytes) observed @?= Right (Just "two")
            assertNoRecordTemporaries store

withStore :: (ProtectedStore -> IO ()) -> IO ()
withStore use =
    withSystemTempDirectory "hostbootstrap-authority" $ \directory -> do
        opened <- openProtectedStore (directory </> "authority")
        case opened of
            Left failure -> assertFailure (show failure)
            Right store -> use store

expectKey :: Text -> IO RecordKey
expectKey raw = case mkRecordKey raw of
    Left failure -> assertFailure (show failure)
    Right key -> pure key

assertNoRecordTemporaries :: ProtectedStore -> IO ()
assertNoRecordTemporaries store = do
    entries <- listDirectory (protectedStoreRoot store </> "records")
    filter (Text.isInfixOf ".rec.tmp-" . Text.pack) entries @?= []
