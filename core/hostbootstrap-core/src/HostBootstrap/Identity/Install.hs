{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}

{- | Installation of the long-lived identities owned by one project binary.

The Python bootstrapper can build a project binary but deliberately does not
implement project cryptography.  Immediately after copying a newly built
binary to its stable path, it invokes the private entry defined here.  The
binary then installs (or validates) the five sibling artifacts its Production
root needs:

* @<executable>.handoff.key@ — the root-only handoff signing seed;
* @<executable>.handoff.pub@ — its independently installed public half; and
* @<executable>.build.key@ — the distinct image-build signing seed;
* @<executable>.activation.key@ — the distinct runtime-activation signing seed; and
* @<executable>.activation.pub@ — its independently installed public half.

Existing valid identities are retained across rebuilds.  A missing public half
is repaired from the retained handoff seed, but a public key without its secret
or a mismatched pair is refused: silently replacing either case would change
the installed project identity.
-}
module HostBootstrap.Identity.Install (
    provisionInstalledIdentity,
    validateInstalledIdentity,
    publishNoReplaceWith,
) where

import Control.Exception (IOException, SomeException, finally, try)
import Control.Monad (when)
import Crypto.Random (getRandomBytes)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import HostBootstrap.Activation (
    ActivationSigningKey,
    ActivationVerificationKey,
    activationErrorMessage,
    activationSigningKeyFromBytes,
    activationSigningVerificationKey,
    activationVerificationKeyBytes,
    activationVerificationKeyFromBytes,
 )
import HostBootstrap.Build (
    buildErrorMessage,
    buildSigningKeyFromBytes,
    installedBuildSigningKey,
 )
import HostBootstrap.Config.Install.Native (linkNoReplace)
import HostBootstrap.Handoff (
    handoffErrorMessage,
    installedProjectSigningKey,
    installedVerificationKey,
    projectSigningKeyFromBytes,
    projectSigningVerificationKey,
    verificationKeyBytes,
 )
import HostBootstrap.Protected.Publication (syncPublishedFile, syncPublishedParent)
import System.Directory (doesFileExist, removeFile)
import System.FilePath (takeDirectory, takeFileName)
import System.IO (hClose, hFlush, hIsOpen, openBinaryTempFile)
#if !defined(mingw32_HOST_OS)
import Data.Bits ((.&.))
import Numeric (showOct)
import System.Posix.Files (fileMode, getFileStatus, setFileMode)
#endif

-- | Install or validate all sibling identities for an absolute executable.
provisionInstalledIdentity :: FilePath -> IO (Either String ())
provisionInstalledIdentity executable = do
    let handoffSecretPath = executable <> ".handoff.key"
        handoffPublicPath = executable <> ".handoff.pub"
        buildSecretPath = executable <> ".build.key"
        activationSecretPath = executable <> ".activation.key"
        activationPublicPath = executable <> ".activation.pub"
    secretPresent <- doesFileExist handoffSecretPath
    publicPresent <- doesFileExist handoffPublicPath
    activationSecretPresent <- doesFileExist activationSecretPath
    activationPublicPresent <- doesFileExist activationPublicPath
    if publicPresent && not secretPresent
        then
            pure
                ( Left
                    ( "identity install: refusing an installed handoff public key without its signing key at "
                        <> handoffPublicPath
                    )
                )
        else
            if activationPublicPresent && not activationSecretPresent
                then pure (Left ("identity install: refusing an installed activation public key without its signing key at " <> activationPublicPath))
                else do
                    handoffSeed <- ensureSecret handoffSecretPath validateHandoffSeed
                    case handoffSeed of
                        Left reason -> pure (Left reason)
                        Right seed -> do
                            signing <- case projectSigningKeyFromBytes seed of
                                Left err -> pure (Left (handoffErrorMessage err))
                                Right key -> pure (Right key)
                            case signing of
                                Left reason -> pure (Left ("identity install: " <> reason))
                                Right key -> do
                                    handoffPublic <-
                                        ensurePublic
                                            handoffPublicPath
                                            (verificationKeyBytes (projectSigningVerificationKey key))
                                    case handoffPublic of
                                        Left reason -> pure (Left reason)
                                        Right () -> do
                                            buildSeed <- ensureSecret buildSecretPath validateBuildSeed
                                            case buildSeed of
                                                Left reason -> pure (Left reason)
                                                Right _ -> do
                                                    activationSeed <- ensureSecret activationSecretPath validateActivationSeed
                                                    case activationSeed of
                                                        Left reason -> pure (Left reason)
                                                        Right seedBytes ->
                                                            case activationSigningKeyFromBytes seedBytes of
                                                                Left failure -> pure (Left ("identity install: " <> activationErrorMessage failure))
                                                                Right activationSigning -> do
                                                                    activationPublic <-
                                                                        ensureActivationPublic
                                                                            activationPublicPath
                                                                            (activationVerificationKeyBytes (activationSigningVerificationKey activationSigning))
                                                                    case activationPublic of
                                                                        Left reason -> pure (Left reason)
                                                                        Right () -> validateInstalledIdentity executable

-- | Validate the complete installed identity without creating or changing it.
validateInstalledIdentity :: FilePath -> IO (Either String ())
validateInstalledIdentity executable = do
    let handoffSecretPath = executable <> ".handoff.key"
        buildSecretPath = executable <> ".build.key"
        activationSecretPath = executable <> ".activation.key"
    access <- mapM retainedSecretAccess [handoffSecretPath, buildSecretPath, activationSecretPath]
    case sequence_ access of
        Left reason -> pure (Left reason)
        Right () -> validateInstalledPairs executable

validateInstalledPairs :: FilePath -> IO (Either String ())
validateInstalledPairs executable = do
    let handoffSecretPath = executable <> ".handoff.key"
        handoffPublicPath = executable <> ".handoff.pub"
        buildSecretPath = executable <> ".build.key"
        activationSecretPath = executable <> ".activation.key"
        activationPublicPath = executable <> ".activation.pub"
    signing <- installedProjectSigningKey handoffSecretPath
    verification <- installedVerificationKey handoffPublicPath
    buildSigning <- installedBuildSigningKey buildSecretPath
    activationSigning <- loadActivationSigning activationSecretPath
    activationVerification <- loadActivationVerification activationPublicPath
    pure $ do
        handoffSigning <- either (Left . ("identity install: " <>) . handoffErrorMessage) Right signing
        handoffVerification <- either (Left . ("identity install: " <>) . handoffErrorMessage) Right verification
        _ <- either (Left . ("identity install: " <>) . buildErrorMessage) Right buildSigning
        installedActivationSigning <- activationSigning
        installedActivationVerification <- activationVerification
        if verificationKeyBytes handoffVerification /= verificationKeyBytes (projectSigningVerificationKey handoffSigning)
            then Left ("identity install: installed handoff key pair does not match at " <> handoffPublicPath)
            else
                if activationVerificationKeyBytes installedActivationVerification
                    /= activationVerificationKeyBytes (activationSigningVerificationKey installedActivationSigning)
                    then Left ("identity install: installed activation key pair does not match at " <> activationPublicPath)
                    else Right ()

validateHandoffSeed :: ByteString -> Either String ()
validateHandoffSeed bytes =
    case projectSigningKeyFromBytes bytes of
        Left err -> Left (handoffErrorMessage err)
        Right _ -> Right ()

validateBuildSeed :: ByteString -> Either String ()
validateBuildSeed bytes =
    case buildSigningKeyFromBytes bytes of
        Left err -> Left (buildErrorMessage err)
        Right _ -> Right ()

validateActivationSeed :: ByteString -> Either String ()
validateActivationSeed bytes =
    case activationSigningKeyFromBytes bytes of
        Left err -> Left (activationErrorMessage err)
        Right _ -> Right ()

loadActivationSigning :: FilePath -> IO (Either String ActivationSigningKey)
loadActivationSigning path = do
    loaded <- try (ByteString.readFile path) :: IO (Either SomeException ByteString)
    pure $ case loaded of
        Left err -> Left ("identity install: failed to read " <> path <> ": " <> firstLine (show err))
        Right bytes -> either (Left . ("identity install: " <>) . activationErrorMessage) Right (activationSigningKeyFromBytes bytes)

loadActivationVerification :: FilePath -> IO (Either String ActivationVerificationKey)
loadActivationVerification path = do
    loaded <- try (ByteString.readFile path) :: IO (Either SomeException ByteString)
    pure $ case loaded of
        Left err -> Left ("identity install: failed to read " <> path <> ": " <> firstLine (show err))
        Right bytes -> either (Left . ("identity install: " <>) . activationErrorMessage) Right (activationVerificationKeyFromBytes bytes)

ensureSecret :: FilePath -> (ByteString -> Either String ()) -> IO (Either String ByteString)
ensureSecret path validate = do
    present <- doesFileExist path
    published <-
        if present
            then pure (Right ())
            else do
                seed <- getRandomBytes 32
                publishIfAbsent path seed
    case published of
        Left reason -> pure (Left reason)
        Right () -> do
            access <- retainedSecretAccess path
            case access of
                Left reason -> pure (Left reason)
                Right () -> do
                    loaded <- try (ByteString.readFile path) :: IO (Either SomeException ByteString)
                    pure $ case loaded of
                        Left err -> Left ("identity install: failed to read " <> path <> ": " <> firstLine (show err))
                        Right bytes -> case validate bytes of
                            Left reason -> Left ("identity install: invalid installed key at " <> path <> ": " <> reason)
                            Right () -> Right bytes

ensurePublic :: FilePath -> ByteString -> IO (Either String ())
ensurePublic path expected = do
    present <- doesFileExist path
    published <- if present then pure (Right ()) else publishIfAbsent path expected
    case published of
        Left reason -> pure (Left reason)
        Right () -> do
            loaded <- installedVerificationKey path
            pure $ case loaded of
                Left err -> Left ("identity install: " <> handoffErrorMessage err)
                Right actual
                    | verificationKeyBytes actual == expected -> Right ()
                    | otherwise -> Left ("identity install: installed handoff key pair does not match at " <> path)

ensureActivationPublic :: FilePath -> ByteString -> IO (Either String ())
ensureActivationPublic path expected = do
    present <- doesFileExist path
    published <- if present then pure (Right ()) else publishIfAbsent path expected
    case published of
        Left reason -> pure (Left reason)
        Right () -> do
            loaded <- loadActivationVerification path
            pure $ case loaded of
                Left reason -> Left reason
                Right actual
                    | activationVerificationKeyBytes actual == expected -> Right ()
                    | otherwise -> Left ("identity install: installed activation key pair does not match at " <> path)

-- A failed publication that leaves the destination absent reports its own cause; a failure
-- because a competing installer published first is not an error, the loaders then judge what is there.
publishIfAbsent :: FilePath -> ByteString -> IO (Either String ())
publishIfAbsent destination bytes = do
    published <- publishNoReplace destination bytes
    case published of
        Right () -> pure (Right ())
        Left reason -> do
            nowPresent <- doesFileExist destination
            pure (if nowPresent then Right () else Left ("identity install: failed to publish " <> destination <> ": " <> reason))

-- Publish completed bytes without replacing a competing or retained identity.
-- openBinaryTempFile creates the private temporary with owner-only access on
-- POSIX; the hard-link publication retains those permissions. Restrictive
-- permissions are also safe for the public half. The temporary is synced before it is linked
-- and the directory after, so a crash cannot leave a published empty or truncated key. Only a
-- synchronous 'IOException' from the link is reported; an asynchronous exception aborts.
publishNoReplace :: FilePath -> ByteString -> IO (Either String ())
publishNoReplace = publishNoReplaceWith linkNoReplace

{- | The publisher with its link step supplied. Exported so a test can make the link throw an
'IOException' (reported as a 'Left') or an asynchronous exception (which aborts the install);
production always passes 'linkNoReplace'.
-}
publishNoReplaceWith :: (FilePath -> FilePath -> IO ()) -> FilePath -> ByteString -> IO (Either String ())
publishNoReplaceWith link destination bytes = do
    let directory = takeDirectory destination
        template = "." <> takeFileName destination <> ".install"
    (temporary, handle) <- openBinaryTempFile directory template
    let cleanup = do
            open <- hIsOpen handle
            when open (hClose handle)
            lingering <- doesFileExist temporary
            when lingering (removeFile temporary)
        publish = do
            ByteString.hPut handle bytes
            hFlush handle
            hClose handle
            restrictToOwner temporary
            syncPublishedFile temporary
            linked <- try (link temporary destination) :: IO (Either IOException ())
            case linked of
                Left err -> pure (Left (firstLine (show err)))
                Right () -> Right <$> syncPublishedParent destination
    publish `finally` cleanup

{- | Refuse a retained secret that grants any group or other access: a signing seed another account
can read is no longer a secret, so it is reported rather than kept. On Windows the owner-only
protection is the file's DACL, which this check does not read.
-}
retainedSecretAccess :: FilePath -> IO (Either String ())
#if defined(mingw32_HOST_OS)
retainedSecretAccess _ = pure (Right ())
#else
retainedSecretAccess path = do
    present <- doesFileExist path
    if not present
        then pure (Right ())
        else do
            status <- getFileStatus path
            let wide = fileMode status .&. 0o077
            pure $
                if wide == 0
                    then Right ()
                    else Left ("identity install: retained key at " <> path <> " grants group or other access (mode " <> showOct (fileMode status .&. 0o777) "" <> "); restrict it to the owner")
#endif

-- | Give a new secret's file owner-only access explicitly, rather than inherit the temporary's default.
restrictToOwner :: FilePath -> IO ()
#if defined(mingw32_HOST_OS)
restrictToOwner _ = pure ()
#else
restrictToOwner path = setFileMode path 0o600
#endif

firstLine :: String -> String
firstLine = takeWhile (/= '\n')
