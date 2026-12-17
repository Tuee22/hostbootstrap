{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | The supervisor's own store of attempt journals, claims and liveness.

Every record is one immutable entry or claim published through the protected store: written to a
temporary, synced and renamed, and only against an absent key. A second writer of one key therefore
loses and nothing is ever rewritten, so one attempt can never overwrite another's result. The store
lives outside every directory a child can write, and a child is never told where it is. Readers list
only complete records. A record that does not decode, or that sits under a key its own fields do not
name, is unreadable and is never skipped, so damage can refuse an attempt and cannot admit one.

An attempt holds a run-liveness lock for its whole life. The kernel releases it when the owning
process dies, which is what lets a peer tell a live attempt from an abandoned one.
-}
module HostBootstrap.Harness.Evidence.Store (
    EvidenceStore,
    openEvidenceStore,
    evidenceStoreTag,
    evidenceProtectedStore,
    StoreFault (..),
    publishEntry,
    readAttempt,
    listAttempts,
    claimCase,
    ClaimOutcome (..),
    holdAttempt,
    attemptLiveness,
) where

import Control.Monad (void)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (..), except, runExceptT, throwE, withExceptT)
import Data.Aeson (FromJSON, ToJSON, decodeStrict', encode)
import Data.Bifunctor (first)
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (isAsciiLower, isDigit, toLower)
import Data.List (isPrefixOf, nub, sortOn)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.Harness.Evidence
import HostBootstrap.Protected
import System.Directory (canonicalizePath)
import System.FilePath (splitDirectories)

-- | A protected store that holds journals and claims; the constructor is private.
newtype EvidenceStore = EvidenceStore ProtectedStore

-- | Why a store operation was refused. Every case is a value; none carries free text.
data StoreFault = StoreRootOverlaps | StoreProtected ProtectedError | StoreUnreadable Unreadable
    deriving (Eq, Show)

-- | The store's identity, which every journal is bound to as its host.
evidenceStoreTag :: EvidenceStore -> Text
evidenceStoreTag (EvidenceStore store) = protectedStoreIdentityText (protectedStoreIdentity store)

-- | The same store, for the ownership records of the workspaces a supervisor opens.
evidenceProtectedStore :: EvidenceStore -> ProtectedStore
evidenceProtectedStore (EvidenceStore store) = store

{- | Open the store at a root that equals, contains and lies inside none of the directories a child
may write, so the product under test is never given authority over its own evidence.
-}
openEvidenceStore :: [FilePath] -> FilePath -> IO (Either StoreFault EvidenceStore)
openEvidenceStore writeRoots root = do
    here <- components root
    others <- traverse components writeRoots
    if any (\other -> here `isPrefixOf` other || other `isPrefixOf` here) others
        then pure (Left StoreRootOverlaps)
        else first StoreProtected . fmap EvidenceStore <$> openProtectedStore root
  where
    components path = map (map toLower) . splitDirectories <$> canonicalizePath path

-- | Publish one entry, only if its key is absent: a second writer of the same event loses.
publishEntry :: EvidenceStore -> Entry -> IO (Either StoreFault ())
publishEntry store entry = inStore store [sweepId key, attemptId key] $ \session -> publish session (entryKeyText entry) entry
  where
    key = entryAttempt entry

-- | Every event and claim of one attempt, folded into its view; a damaged record is a fault.
readAttempt :: EvidenceStore -> AttemptKey -> IO (Either StoreFault AttemptView)
readAttempt store key = inStore store [sweepId key, attemptId key] $ \session -> do
    entries <- entriesOf session key
    claims <- claimsOf session (sweepId key)
    let held = [(claimedCase claim, claimGeneration claim) | claim <- claims, claimAttempt claim == attemptId key]
    either (throwE . StoreUnreadable . UnreadableOrder) pure (foldAttempt key [(entryOrdinal entry, entryEvent entry) | entry <- entries] held)

-- | The attempts of one sweep that have written anything.
listAttempts :: EvidenceStore -> Text -> IO (Either StoreFault [AttemptKey])
listAttempts store sweep = inStore store [sweep] $ \session -> do
    keys <- keysUnder session ("att." <> sweep <> ".")
    pure (nub [AttemptKey sweep attempt | key <- keys, _ : _ : attempt : _ <- [Text.splitOn "." (recordKeyText key)]])

-- | Who may run a case: the attempt that asked, or the live peer that holds it.
data ClaimOutcome = ClaimGranted Claim | ClaimContended Text
    deriving (Eq, Show)

{- | Claim a case for an attempt in one exclusive entry. A case whose latest claim belongs to another
attempt that has not finished it and is not known to be dead stays with that attempt; any other case
is granted at the next generation.
-}
claimCase :: EvidenceStore -> AttemptKey -> CaseKey -> IO (Either StoreFault ClaimOutcome)
claimCase store attempt name = inStore store [sweepId attempt, attemptId attempt] $ \session -> do
    claims <- claimsOf session (sweepId attempt)
    let latest = listToMaybe (reverse (sortOn claimGeneration [claim | claim <- claims, claimedCase claim == name]))
        granted = Claim (sweepId attempt) (maybe 1 ((+ 1) . claimGeneration) latest) name (attemptId attempt)
    holder <- case latest of
        Just peer | claimAttempt peer /= attemptId attempt -> holding session (claimAttempt peer)
        _ -> pure Nothing
    case holder of
        Just peer -> pure (ClaimContended peer)
        Nothing -> publish session (claimKeyText granted) granted >> pure (ClaimGranted granted)
  where
    holding session peer = do
        events <- map entryEvent <$> entriesOf session (AttemptKey (sweepId attempt) peer)
        liveness <- lift (attemptLiveness store peer)
        pure (if or [finished == name | Finished finished _ <- events] || liveness == Dead then Nothing else Just peer)

-- | Run a body while this process holds the attempt's liveness; 'Nothing' means another process holds it.
holdAttempt :: EvidenceStore -> Text -> IO a -> IO (Either StoreFault (Maybe a))
holdAttempt (EvidenceStore store) attempt body = first StoreProtected <$> withRunLiveness store ("attempt." <> attempt) body

-- | Probe an attempt's liveness without waiting: taking its lock means its owner is gone.
attemptLiveness :: EvidenceStore -> Text -> IO Liveness
attemptLiveness (EvidenceStore store) attempt = either (const Unknown) (maybe Alive (const Dead)) <$> withRunLiveness store ("attempt." <> attempt) (pure ())

-- Records ---------------------------------------------------------------------------------------

{- | One exclusive entry for an operation on the named identifiers. They become parts of record keys
and prefixes, so each must be non-empty lowercase letters and digits and can never alias another's key.
-}
inStore :: EvidenceStore -> [Text] -> (forall session. ProtectedSession session -> ExceptT StoreFault IO result) -> IO (Either StoreFault result)
inStore (EvidenceStore store) names action = runExceptT $ do
    except (if all plain names then Right () else Left (StoreProtected (ProtectedInvalid "an identifier must be lowercase letters and digits")))
    ExceptT (either (Left . StoreProtected) id <$> withProtectedEntry store (fmap Right . runExceptT . action))
  where
    plain name = not (Text.null name) && Text.all (\character -> isAsciiLower character || isDigit character) name

claimKeyText :: Claim -> Text
claimKeyText claim = Text.intercalate "." ["claim", claimSweep claim, sha256Hex (TextEncoding.encodeUtf8 (caseKeyText (claimedCase claim))), Text.justifyRight 6 '0' (Text.pack (show (claimGeneration claim)))]

publish :: (ToJSON record) => ProtectedSession session -> Text -> record -> ExceptT StoreFault IO ()
publish session keyText record = do
    key <- except (first StoreProtected (mkRecordKey keyText))
    void (protected (compareAndSwapProtectedRecord session key ExpectAbsent (LazyByteString.toStrict (encode record))))

protected :: IO (Either ProtectedError value) -> ExceptT StoreFault IO value
protected = withExceptT StoreProtected . ExceptT

keysUnder :: ProtectedSession session -> Text -> ExceptT StoreFault IO [RecordKey]
keysUnder session prefix = filter ((prefix `Text.isPrefixOf`) . recordKeyText) <$> protected (listProtectedRecords session)

decoded :: (FromJSON value) => ProtectedSession session -> (value -> Text) -> RecordKey -> ExceptT StoreFault IO value
decoded session keyOf key = do
    found <- protected (readProtectedRecord session key)
    value <- maybe (throwE (StoreUnreadable UnreadableRecord)) pure (found >>= decodeStrict' . protectedRecordBytes)
    if keyOf value == recordKeyText key then pure value else throwE (StoreUnreadable UnreadableKey)

entriesOf :: ProtectedSession session -> AttemptKey -> ExceptT StoreFault IO [Entry]
entriesOf session key = keysUnder session (Text.intercalate "." ["att", sweepId key, attemptId key, ""]) >>= traverse (decoded session entryKeyText)

claimsOf :: ProtectedSession session -> Text -> ExceptT StoreFault IO [Claim]
claimsOf session sweep = keysUnder session ("claim." <> sweep <> ".") >>= traverse (decoded session claimKeyText)
