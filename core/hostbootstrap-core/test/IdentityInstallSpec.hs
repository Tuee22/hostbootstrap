{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}

module IdentityInstallSpec (tests) where

import Control.Exception (AsyncException (UserInterrupt), throwIO, try)
import Control.Monad (forM_, when)
import qualified Data.ByteString as ByteString
import Data.List (isInfixOf, isPrefixOf)
import HostBootstrap.Activation (activationSigningKeyFromBytes, activationSigningVerificationKey, activationVerificationKeyBytes, activationVerificationKeyFromBytes)
import HostBootstrap.Build (installedBuildSigningKey)
import HostBootstrap.Handoff (
    installedProjectSigningKey,
    installedVerificationKey,
    projectSigningVerificationKey,
    verificationKeyBytes,
 )
import HostBootstrap.Identity.Install (provisionInstalledIdentity, publishNoReplaceWith, validateInstalledIdentity)
import PrivateFile (writePrivateFile)
import System.Directory (createDirectory, doesFileExist, listDirectory, removeFile)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
#if !defined(mingw32_HOST_OS)
import Data.Bits ((.&.))
import System.Posix.Files (fileMode, getFileStatus, setFileMode)
#endif
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "installed project identity"
        [ testCase "installs valid handoff, build, and activation identities idempotently" $
            withSystemTempDirectory "hostbootstrap-identity" $ \root -> do
                let executable = root </> "demo"
                    handoffSecret = executable <> ".handoff.key"
                    handoffPublic = executable <> ".handoff.pub"
                    buildSecret = executable <> ".build.key"
                    activationSecret = executable <> ".activation.key"
                    activationPublic = executable <> ".activation.pub"
                expectRight =<< provisionInstalledIdentity executable
                firstHandoff <- ByteString.readFile handoffSecret
                firstPublic <- ByteString.readFile handoffPublic
                firstBuild <- ByteString.readFile buildSecret
                firstActivation <- ByteString.readFile activationSecret
                firstActivationPublic <- ByteString.readFile activationPublic
                ByteString.length firstHandoff @?= 32
                ByteString.length firstPublic @?= 32
                ByteString.length firstBuild @?= 32
                ByteString.length firstActivation @?= 32
                ByteString.length firstActivationPublic @?= 32
                assertBool "the three signing identities are distinct" (length (unique [firstHandoff, firstBuild, firstActivation]) == 3)
                signing <- installedProjectSigningKey handoffSecret >>= either (assertFailure . show) pure
                verification <- installedVerificationKey handoffPublic >>= either (assertFailure . show) pure
                verificationKeyBytes verification
                    @?= verificationKeyBytes (projectSigningVerificationKey signing)
                _ <- installedBuildSigningKey buildSecret >>= either (assertFailure . show) pure
                activationSigning <- either (assertFailure . show) pure (activationSigningKeyFromBytes firstActivation)
                activationVerification <- either (assertFailure . show) pure (activationVerificationKeyFromBytes firstActivationPublic)
                activationVerificationKeyBytes activationVerification
                    @?= activationVerificationKeyBytes (activationSigningVerificationKey activationSigning)
                expectRight =<< validateInstalledIdentity executable
                expectRight =<< provisionInstalledIdentity executable
                ByteString.readFile handoffSecret >>= (@?= firstHandoff)
                ByteString.readFile handoffPublic >>= (@?= firstPublic)
                ByteString.readFile buildSecret >>= (@?= firstBuild)
                ByteString.readFile activationSecret >>= (@?= firstActivation)
                ByteString.readFile activationPublic >>= (@?= firstActivationPublic)
        , testCase "repairs only a missing public half from the retained secret" $
            withSystemTempDirectory "hostbootstrap-identity-repair" $ \root -> do
                let executable = root </> "demo"
                    handoffSecret = executable <> ".handoff.key"
                    handoffPublic = executable <> ".handoff.pub"
                expectRight =<< provisionInstalledIdentity executable
                secret <- ByteString.readFile handoffSecret
                expectedPublic <- ByteString.readFile handoffPublic
                removeFile handoffPublic
                expectRight =<< provisionInstalledIdentity executable
                ByteString.readFile handoffSecret >>= (@?= secret)
                ByteString.readFile handoffPublic >>= (@?= expectedPublic)
        , testCase "refuses a public half whose signing identity is absent" $
            withSystemTempDirectory "hostbootstrap-identity-orphan" $ \root -> do
                let executable = root </> "demo"
                ByteString.writeFile (executable <> ".handoff.pub") (ByteString.replicate 32 7)
                result <- provisionInstalledIdentity executable
                assertLeftContains "without its signing key" result
        , testCase "refuses a mismatched retained handoff pair" $
            withSystemTempDirectory "hostbootstrap-identity-mismatch" $ \root -> do
                let executable = root </> "demo"
                    publicPath = executable <> ".handoff.pub"
                expectRight =<< provisionInstalledIdentity executable
                ByteString.writeFile publicPath (ByteString.replicate 32 7)
                result <- provisionInstalledIdentity executable
                assertLeftContains "handoff key pair does not match" result
        , testCase "repairs a missing activation public half from its retained secret" $
            withSystemTempDirectory "hostbootstrap-activation-identity-repair" $ \root -> do
                let executable = root </> "demo"
                    secretPath = executable <> ".activation.key"
                    publicPath = executable <> ".activation.pub"
                expectRight =<< provisionInstalledIdentity executable
                secret <- ByteString.readFile secretPath
                expectedPublic <- ByteString.readFile publicPath
                removeFile publicPath
                expectRight =<< provisionInstalledIdentity executable
                ByteString.readFile secretPath >>= (@?= secret)
                ByteString.readFile publicPath >>= (@?= expectedPublic)
        , testCase "refuses an activation public half whose signing identity is absent" $
            withSystemTempDirectory "hostbootstrap-activation-identity-orphan" $ \root -> do
                let executable = root </> "demo"
                ByteString.writeFile (executable <> ".activation.pub") (ByteString.replicate 32 7)
                result <- provisionInstalledIdentity executable
                assertLeftContains "activation public key without its signing key" result
        , testCase "refuses a mismatched retained activation pair" $
            withSystemTempDirectory "hostbootstrap-activation-identity-mismatch" $ \root -> do
                let executable = root </> "demo"
                    publicPath = executable <> ".activation.pub"
                expectRight =<< provisionInstalledIdentity executable
                ByteString.writeFile publicPath (ByteString.replicate 32 7)
                result <- provisionInstalledIdentity executable
                assertLeftContains "activation key pair does not match" result
        , testCase "refuses malformed retained signing material" $
            withSystemTempDirectory "hostbootstrap-identity-malformed" $ \root -> do
                let executable = root </> "demo"
                ByteString.writeFile (executable <> ".handoff.key") "short"
                setMode (executable <> ".handoff.key") 0o600
                result <- provisionInstalledIdentity executable
                assertLeftContains "invalid installed key" result
        , testCase "a publication that fails while the destination stays absent reports its own cause" $
            withSystemTempDirectory "hostbootstrap-identity-publish-failure" $ \root -> do
                let executable = root </> "demo"
                -- A directory squats on the secret's name: the link cannot be made, and the name is still not a file.
                createDirectory (executable <> ".handoff.key")
                result <- provisionInstalledIdentity executable
                assertLeftContains "failed to publish" result
        , testCase "new secrets are owner-only and a retained seed with group or other access is refused" $
            withSystemTempDirectory "hostbootstrap-identity-mode" $ \root -> do
                let executable = root </> "demo"
                provisioned <- provisionInstalledIdentity executable
                provisioned @?= Right ()
                -- POSIX modes only: a Windows seed is owner-only through its DACL, which has no mode to read.
                let secrets = map (executable <>) [".handoff.key", ".build.key", ".activation.key"]
                modes <- mapM permissionBits secrets
                modes @?= replicate 3 (Just 0o600)
                setMode (executable <> ".build.key") 0o640
                when posix $ do
                    provisionInstalledIdentity executable >>= assertLeftContains "grants group or other access"
                    validateInstalledIdentity executable >>= assertLeftContains "grants group or other access"
                setMode (executable <> ".build.key") 0o600
                validateInstalledIdentity executable >>= (@?= Right ())
        , testCase "read-only validation refuses each malformed or unreadable identity file and writes nothing" $
            mapM_
                ( \suffix ->
                    withSystemTempDirectory "hostbootstrap-identity-malformed-file" $ \root -> do
                        let executable = root </> "demo"
                        provisionInstalledIdentity executable >>= (@?= Right ())
                        writePrivateFile (executable <> suffix) "short"
                        before <- mapM (ByteString.readFile . (executable <>)) allSuffixes
                        result <- validateInstalledIdentity executable
                        assertBool (suffix ++ " was not refused: " ++ show result) (either (const True) (const False) result)
                        after <- mapM (ByteString.readFile . (executable <>)) allSuffixes
                        assertBool ("validation rewrote an identity file after " ++ suffix) (before == after)
                        removeFile (executable <> suffix)
                        missing <- validateInstalledIdentity executable
                        assertBool (suffix ++ " missing was not refused") (either (const True) (const False) missing)
                )
                allSuffixes
        , testCase "validation names a handoff pair mismatch and an activation pair mismatch exactly and writes nothing" $
            withSystemTempDirectory "hostbootstrap-identity-pair-mismatch" $ \root -> do
                let executable = root </> "demo"
                    handoffPublic = executable <> ".handoff.pub"
                    activationPublic = executable <> ".activation.pub"
                provisionInstalledIdentity executable >>= (@?= Right ())
                (otherHandoff, otherActivation) <- anotherValidPublicKeys
                originalHandoff <- ByteString.readFile handoffPublic
                ByteString.writeFile handoffPublic otherHandoff
                validateInstalledIdentity executable
                    >>= (@?= Left ("identity install: installed handoff key pair does not match at " <> handoffPublic))
                ByteString.readFile handoffPublic >>= (@?= otherHandoff)
                ByteString.writeFile handoffPublic originalHandoff
                ByteString.writeFile activationPublic otherActivation
                validateInstalledIdentity executable
                    >>= (@?= Left ("identity install: installed activation key pair does not match at " <> activationPublic))
                ByteString.readFile activationPublic >>= (@?= otherActivation)
        , testCase "validation names each truncated or deleted handoff and activation file exactly" $
            withSystemTempDirectory "hostbootstrap-identity-exact-refusals" $ \root -> do
                let executable = root </> "demo"
                    path suffix = executable <> suffix
                provisionInstalledIdentity executable >>= (@?= Right ())
                let refusals =
                        [ (".handoff.key", "identity install: handoff: the installed signing key is malformed", Exact ("identity install: handoff: no usable signing key: no installed signing key at " <> path ".handoff.key"))
                        , (".handoff.pub", "identity install: handoff: no usable verification key: malformed key at " <> path ".handoff.pub" <> ": CryptoError_PublicKeySizeInvalid", Exact ("identity install: handoff: no usable verification key: no installed key at " <> path ".handoff.pub"))
                        , (".activation.key", "identity install: activation: the provisioned signing key is invalid: CryptoError_SecretKeyStructureInvalid", Prefixed ("identity install: failed to read " <> path ".activation.key: "))
                        , (".activation.pub", "identity install: activation: the provisioned verification key is invalid: CryptoError_PublicKeySizeInvalid", Prefixed ("identity install: failed to read " <> path ".activation.pub: "))
                        ]
                forM_ refusals $ \(suffix, truncatedMessage, deletedMessage) -> do
                    original <- ByteString.readFile (path suffix)
                    writePrivateFile (path suffix) (ByteString.take 5 original)
                    validateInstalledIdentity executable >>= (@?= Left truncatedMessage)
                    removeFile (path suffix)
                    deleted <- validateInstalledIdentity executable
                    case (deleted, deletedMessage) of
                        (Left reason, Exact expected) -> reason @?= expected
                        (Left reason, Prefixed prefix) -> assertBool ("expected prefix " <> show prefix <> " in " <> show reason) (prefix `isPrefixOf` reason)
                        (Right (), _) -> assertFailure (suffix <> " deleted was admitted")
                    writePrivateFile (path suffix) original
                validateInstalledIdentity executable >>= (@?= Right ())
        , testCase "provisioning refuses a malformed retained build seed and a malformed retained activation seed" $
            forM_ [".build.key", ".activation.key"] $ \suffix ->
                withSystemTempDirectory "hostbootstrap-identity-malformed-seed" $ \root -> do
                    let executable = root </> "demo"
                    provisionInstalledIdentity executable >>= (@?= Right ())
                    writePrivateFile (executable <> suffix) "short"
                    result <- provisionInstalledIdentity executable
                    assertLeftContains ("invalid installed key at " <> executable <> suffix) result
        , testCase "a link step that throws an IOException reports its text and leaves the destination absent" $
            withSystemTempDirectory "hostbootstrap-identity-link-failure" $ \root -> do
                let destination = root </> "demo.handoff.key"
                    failingLink _ _ = ioError (userError "link refused for the test")
                result <- publishNoReplaceWith failingLink destination (ByteString.replicate 32 3)
                case result of
                    Left reason -> assertBool ("the link error is not carried: " <> reason) ("link refused for the test" `isInfixOf` reason)
                    Right () -> assertFailure "a failed link was reported as published"
                doesFileExist destination >>= (@?= False)
                listDirectory root >>= (@?= [])
        , testCase "an asynchronous exception from the link step aborts the install and leaves nothing behind" $
            withSystemTempDirectory "hostbootstrap-identity-link-interrupt" $ \root -> do
                let destination = root </> "demo.handoff.key"
                    interruptedLink _ _ = throwIO UserInterrupt
                outcome <- try (publishNoReplaceWith interruptedLink destination (ByteString.replicate 32 3))
                case outcome of
                    Left UserInterrupt -> pure ()
                    Left other -> assertFailure ("a different asynchronous exception escaped: " <> show other)
                    Right result -> assertFailure ("an interrupted link was swallowed: " <> show result)
                doesFileExist destination >>= (@?= False)
                listDirectory root >>= (@?= [])
        , testCase "read-only validation refuses a missing build identity" $
            withSystemTempDirectory "hostbootstrap-identity-validation" $ \root -> do
                let executable = root </> "demo"
                    buildSecret = executable <> ".build.key"
                expectRight =<< provisionInstalledIdentity executable
                removeFile buildSecret
                result <- validateInstalledIdentity executable
                assertLeftContains "build authority" result
                doesFileExist buildSecret >>= (@?= False)
        ]

expectRight :: Either String () -> IO ()
expectRight (Right ()) = pure ()
expectRight (Left reason) = assertFailure reason

assertLeftContains :: String -> Either String () -> IO ()
assertLeftContains needle result = case result of
    Left reason -> assertBool ("expected " <> show needle <> " in " <> show reason) (needle `isInfixOf` reason)
    Right () -> assertFailure ("expected refusal containing " <> show needle)

unique :: (Eq value) => [value] -> [value]
unique [] = []
unique (value : rest) = value : unique (filter (/= value) rest)

#if defined(mingw32_HOST_OS)
posix :: Bool
posix = False

permissionBits :: FilePath -> IO (Maybe Int)
permissionBits _ = pure (Just 0o600)

setMode :: FilePath -> Int -> IO ()
setMode _ _ = pure ()
#else
posix :: Bool
posix = True

permissionBits :: FilePath -> IO (Maybe Int)
permissionBits path = (\status -> Just (fromIntegral (fileMode status .&. 0o777))) <$> getFileStatus path

setMode :: FilePath -> Int -> IO ()
setMode path = setFileMode path . fromIntegral
#endif

-- | How a deleted file's refusal is matched: the whole text, or its prefix where the platform words the cause.
data Expected = Exact String | Prefixed String

-- | The public halves of a second, valid handoff and activation identity.
anotherValidPublicKeys :: IO (ByteString.ByteString, ByteString.ByteString)
anotherValidPublicKeys =
    withSystemTempDirectory "hostbootstrap-identity-other" $ \root -> do
        let other = root </> "other"
        provisionInstalledIdentity other >>= (@?= Right ())
        (,) <$> ByteString.readFile (other <> ".handoff.pub") <*> ByteString.readFile (other <> ".activation.pub")

allSuffixes :: [FilePath]
allSuffixes = [".handoff.key", ".handoff.pub", ".build.key", ".activation.key", ".activation.pub"]
