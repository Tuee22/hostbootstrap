{-# LANGUAGE OverloadedStrings #-}

{- | The recovery of an interrupted run's generated config, shared with its isolated
mutation proof.

A run that died after recording its origin but before binding the identity of the file it
created left a record naming the digest of the payload it meant to install, and nothing
else that identifies the file. Bytes another owner wrote at that path are not the run's,
so recovery must refuse them and leave both the file and the record as it found them.
-}
module InterruptedConfigRecoverySpec (foreignBytesRefused) where

import Control.Monad (filterM)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.List (sort)
import HostBootstrap.Harness.GeneratedConfig (
    GeneratedConfigError (GeneratedConfigConflict),
    recoverGeneratedConfig,
 )
import HostBootstrap.Ownership.Object (
    ObjectKind (OwnedFile),
    Origin (OriginAbsent),
    mkPayload,
    originRecord,
    payloadDigest,
    renderOriginRecord,
 )
import HostBootstrap.Ownership.Row (ownershipRowForHost)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent),
    ProtectedRecord (protectedRecordBytes),
    ProtectedSession,
    RecordKey,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    readProtectedRecord,
    withProtectedEntry,
 )
import System.Directory (doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, assertFailure, testCase, (@?=))

{- | Recovery over bytes the interrupted run did not write is refused, and the file and
the durable record keep their state.

The designated assertion lists the config's directory with plain file reads and compares
it with the literal the stranger wrote. It does not go through the ownership row, the
payload comparison or the protected store, so a recovery that removes the foreign file
cannot satisfy it by agreeing with itself.
-}
foreignBytesRefused :: TestTree
foreignBytesRefused =
    testCase "a kill in that window over foreign bytes is refused, not adopted" $
        withSystemTempDirectory "hb-genconfig" $ \root -> do
            store <- openProtectedStore (root </> "authority") >>= expectRight
            key <- expectRight (mkRecordKey "config.hostbootstrap-spec.run-1")
            outcome <-
                withProtectedEntry store $ \session ->
                    Right <$> recoverOverForeignBytes session key root
            either (assertFailure . show) pure outcome

recoverOverForeignBytes :: ProtectedSession session -> RecordKey -> FilePath -> IO ()
recoverOverForeignBytes session key root = do
    let path = root </> "demo.dhall"
    _ <-
        expectRight
            =<< compareAndSwapProtectedRecord
                session
                key
                ExpectAbsent
                ( renderOriginRecord
                    ( originRecord
                        (OwnedFile (payloadDigest (mkPayload intended)))
                        OriginAbsent
                    )
                )
    ByteString.writeFile path stranger
    before <- readRecordBytes session key
    refused <- recoverGeneratedConfig ownershipRowForHost session key path
    found <- regularFiles root
    assertEqual "recovery left the stranger's config as it found it" [("demo.dhall", stranger)] found
    case refused of
        Left (GeneratedConfigConflict{}) -> pure ()
        other -> assertFailure ("recovering over foreign bytes: expected a conflict, got " <> show other)
    survived <- ByteString.readFile path
    survived @?= stranger
    after <- readRecordBytes session key
    after @?= before

-- | The payload the interrupted run recorded and meant to install.
intended :: ByteString
intended = "let cfg = { project = \"demo\" } in cfg\n"

-- | Bytes another owner left at the config's path.
stranger :: ByteString
stranger = "-- a stranger's config\n"

-- | Every regular file directly under a directory, by name, read with plain file I/O.
regularFiles :: FilePath -> IO [(FilePath, ByteString)]
regularFiles directory = do
    names <- sort <$> listDirectory directory
    present <- filterM (doesFileExist . (directory </>)) names
    traverse (\name -> (,) name <$> ByteString.readFile (directory </> name)) present

readRecordBytes :: ProtectedSession session -> RecordKey -> IO ByteString
readRecordBytes session key = do
    stored <- readProtectedRecord session key
    case stored of
        Right (Just record) -> pure (protectedRecordBytes record)
        other -> assertFailure ("expected a stored record, got " <> show other)

expectRight :: (Show failure) => Either failure value -> IO value
expectRight = either (assertFailure . show) pure
