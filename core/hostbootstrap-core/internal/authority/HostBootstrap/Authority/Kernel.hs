{-# LANGUAGE ExistentialQuantification #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

{- | Package-private authority representations and protected-store kernels.

This module is deliberately not exposed by the Cabal library.  Public callers
receive only the abstract facade in "HostBootstrap.Authority"; higher lifecycle
modules combine their own typed evidence before invoking these kernels.
-}
module HostBootstrap.Authority.Kernel (
    VerbUp,
    VerbDown,
    VerbDestroy,
    ProjectVerb (..),
    projectVerbName,
    SomeProjectVerb (..),
    parseProjectVerb,
    PreparePhase,
    ExecutePhase,
    TeardownPhase,
    LifecyclePhase (..),
    lifecyclePhaseName,
    InstalledProjectIdentity,
    withInstalledProjectKernel,
    installedProjectName,
    VerifiedOsPrincipal,
    verifyOsPrincipal,
    BrokerEpoch,
    brokerEpochWord,
    validateReverseTargetEpochs,
    validateReverseTargetPlanEpoch,
    withFreshBrokerEpochKernel,
    withReifiedAllocatedBrokerEpochKernel,
    validateAllocatedBrokerEpochKernel,
    RootScopeWitness (..),
    RootInvocationAuthority,
    RootScopeAuthority,
    withVerifiedRootInvocationKernel,
    withExistingVerifiedRootInvocationKernel,
    rootScopeAuthority,
    rootScopeProjectName,
    rootScopeStoreIdentity,
    rootScopeEpochWord,
    rootAuthorityVerb,
    rootAuthorityEpoch,
    rootAuthorityProjectName,
    rootAuthorityStoreIdentity,
    CommandAuthority,
    commandAuthorityVerb,
    commandAuthorityPhase,
    commandAuthorityFrame,
    commandAuthorityEpoch,
    commandAuthorityInvocation,
    commandAuthorityMatchesStore,
    commandAuthorityOriginMatchesKernel,
    InvocationId,
    invocationIdText,
    CommandPlanDigest (..),
    CommandFrameName (..),
    CommandProjectName (..),
    CommandStoreIdentity (..),
    CommandReservation,
    commandReservationKernel,
    reserveCommandInvocationKernel,
    reservationIdentity,
    invocationKey,
    AuthorityError (..),
    authorityErrorMessage,
) where

import Data.ByteString (ByteString)
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.Char (isAlphaNum, isAscii)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.ProjectScope (Harness, Production)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    mkRecordName,
    protectedErrorMessage,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordVersionWord,
    sessionStoreIdentity,
    verifyProtectedStoreWritable,
 )

data VerbUp

data VerbDown

data VerbDestroy

data ProjectVerb verb where
    ProjectUp :: ProjectVerb VerbUp
    ProjectDown :: ProjectVerb VerbDown
    ProjectDestroy :: ProjectVerb VerbDestroy

instance Show (ProjectVerb verb) where
    show = Text.unpack . projectVerbName

instance Eq (ProjectVerb verb) where
    _ == _ = True

projectVerbName :: ProjectVerb verb -> Text
projectVerbName ProjectUp = "up"
projectVerbName ProjectDown = "down"
projectVerbName ProjectDestroy = "destroy"

data SomeProjectVerb = forall verb. SomeProjectVerb (ProjectVerb verb)

instance Show SomeProjectVerb where
    show (SomeProjectVerb verb) = show verb

parseProjectVerb :: Text -> Either AuthorityError SomeProjectVerb
parseProjectVerb raw = case raw of
    "up" -> Right (SomeProjectVerb ProjectUp)
    "down" -> Right (SomeProjectVerb ProjectDown)
    "destroy" -> Right (SomeProjectVerb ProjectDestroy)
    _ -> Left (AuthorityUnknownVerb raw)

data PreparePhase

data ExecutePhase

data TeardownPhase

data LifecyclePhase phase where
    Prepare :: LifecyclePhase PreparePhase
    Execute :: LifecyclePhase ExecutePhase
    Teardown :: LifecyclePhase TeardownPhase

instance Show (LifecyclePhase phase) where
    show = Text.unpack . lifecyclePhaseName

lifecyclePhaseName :: LifecyclePhase phase -> Text
lifecyclePhaseName Prepare = "prepare"
lifecyclePhaseName Execute = "execute"
lifecyclePhaseName Teardown = "teardown"

type role InstalledProjectIdentity nominal
newtype InstalledProjectIdentity projectId = InstalledProjectIdentity Text

instance Show (InstalledProjectIdentity projectId) where
    show (InstalledProjectIdentity name) = "InstalledProjectIdentity " <> show name

installedProjectName :: InstalledProjectIdentity projectId -> Text
installedProjectName (InstalledProjectIdentity name) = name

withInstalledProjectKernel ::
    Text ->
    (forall projectId. InstalledProjectIdentity projectId -> result) ->
    Either AuthorityError result
withInstalledProjectKernel raw use
    | Text.null raw = Left (AuthorityInvalidIdentity "the installed project name must not be empty")
    | Text.length raw > 64 =
        Left (AuthorityInvalidIdentity "the installed project name must be at most 64 characters")
    | not (Text.all legal raw) =
        Left
            ( AuthorityInvalidIdentity
                ("the installed project name may contain only alphanumerics, '-', and '_': " <> raw)
            )
    | otherwise = Right (use (InstalledProjectIdentity raw))
  where
    legal character =
        isAscii character
            && (isAlphaNum character || character `elem` ("-_" :: String))

newtype VerifiedOsPrincipal = VerifiedOsPrincipal Text

instance Show VerifiedOsPrincipal where
    show (VerifiedOsPrincipal store) = "VerifiedOsPrincipal " <> show store

verifyOsPrincipal ::
    ProtectedSession session ->
    IO (Either AuthorityError VerifiedOsPrincipal)
verifyOsPrincipal session = do
    outcome <- verifyProtectedStoreWritable session
    pure $ case outcome of
        Left failure -> Left (AuthorityOperatorRefused (protectedErrorMessage failure))
        Right () ->
            Right
                ( VerifiedOsPrincipal
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                )

type role BrokerEpoch nominal
data BrokerEpoch brokerGeneration = BrokerEpoch Text Text Word64
    deriving (Eq, Ord)

instance Show (BrokerEpoch brokerGeneration) where
    show (BrokerEpoch _project _store value) = "BrokerEpoch " <> show value

brokerEpochWord :: BrokerEpoch brokerGeneration -> Word64
brokerEpochWord (BrokerEpoch _project _store value) = value

-- | Compare the independently retained epoch projections before reverse admission.
validateReverseTargetEpochs :: Word64 -> Word64 -> Word64 -> Either String Word64
validateReverseTargetEpochs rootEpoch modeEpoch profileEpoch
    | rootEpoch /= modeEpoch = Left "lifecycle entry: target root and mode broker epochs differ"
    | rootEpoch /= profileEpoch = Left "lifecycle entry: target root and recovered-profile broker epochs differ"
    | otherwise = Right rootEpoch

-- | Compare the rebuilt target plan with the admitted reverse epoch.
validateReverseTargetPlanEpoch :: Word64 -> Word64 -> Either String ()
validateReverseTargetPlanEpoch targetEpoch planEpoch
    | planEpoch /= targetEpoch = Left "lifecycle entry: target plan broker epoch differs"
    | otherwise = Right ()

withFreshBrokerEpochKernel ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ( forall brokerGeneration.
      BrokerEpoch brokerGeneration ->
      IO (Either AuthorityError result)
    ) ->
    IO (Either AuthorityError result)
withFreshBrokerEpochKernel session project use = do
    observed <- readBrokerCounterRecord session (installedProjectName project)
    case observed of
        Left failure -> pure (Left failure)
        Right (recordKey, current) ->
            case nextCounter current of
                Left failure -> pure (Left failure)
                Right next -> do
                    let expectation =
                            maybe ExpectAbsent (ExpectVersion . protectedRecordVersion) current
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            recordKey
                            expectation
                            (encodeCounter next)
                    case written of
                        Left failure -> pure (Left (AuthorityStoreFailure failure))
                        Right _ ->
                            use
                                ( BrokerEpoch
                                    (installedProjectName project)
                                    (protectedStoreIdentityText (sessionStoreIdentity session))
                                    next
                                )

{- | Reify one already-recorded, nonzero broker generation without advancing
the protected allocation counter.

Recovery may reopen only the exact currently allocated generation; either an
older or a future recorded value is durable broker drift.  The fresh phantom
exists only inside the continuation and retains the exact project/store origin
observed from this protected session.
-}
withReifiedAllocatedBrokerEpochKernel ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Word64 ->
    ( forall brokerGeneration.
      BrokerEpoch brokerGeneration ->
      IO (Either AuthorityError result)
    ) ->
    IO (Either AuthorityError result)
withReifiedAllocatedBrokerEpochKernel session project recorded use = do
    checked <- checkRecordedBrokerEpoch session (installedProjectName project) recorded
    case checked of
        Left failure -> pure (Left failure)
        Right () ->
            use
                ( BrokerEpoch
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                    recorded
                )

{- | Validate a held epoch against its actual store and live allocation.

This reads the counter without advancing it or producing another epoch.
-}
validateAllocatedBrokerEpochKernel ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    IO (Either AuthorityError ())
validateAllocatedBrokerEpochKernel session (BrokerEpoch project store recorded)
    | store /= currentStore = pure (Left (AuthorityWrongStore store currentStore))
    | otherwise = checkRecordedBrokerEpoch session project recorded
  where
    currentStore = protectedStoreIdentityText (sessionStoreIdentity session)

readBrokerCounterRecord ::
    ProtectedSession session ->
    Text ->
    IO (Either AuthorityError (RecordKey, Maybe ProtectedRecord))
readBrokerCounterRecord session project =
    case brokerCounterKey project of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (AuthorityStoreFailure failure)
                Right record -> Right (key, record)

checkRecordedBrokerEpoch ::
    ProtectedSession session ->
    Text ->
    Word64 ->
    IO (Either AuthorityError ())
checkRecordedBrokerEpoch session project recorded
    | recorded == 0 =
        pure (Left (AuthorityInvalidIdentity "a recorded broker generation must be positive"))
    | otherwise = do
        observed <- readBrokerCounterRecord session project
        pure $ case observed of
            Left failure -> Left failure
            Right (_, Nothing) ->
                Left (AuthorityInvalidIdentity "the recorded broker generation has no allocation counter")
            Right (_, Just record) -> do
                allocated <- decodeCounter (protectedRecordBytes record)
                if recorded == allocated
                    then Right ()
                    else Left (AuthorityInvalidIdentity "the recorded broker generation does not match the allocated counter")

nextCounter :: Maybe ProtectedRecord -> Either AuthorityError Word64
nextCounter Nothing = Right 1
nextCounter (Just record) = do
    current <- decodeCounter (protectedRecordBytes record)
    if current == maxBound
        then Left (AuthorityInvalidIdentity "the broker generation counter is exhausted")
        else Right (current + 1)

decodeCounter :: ByteString -> Either AuthorityError Word64
decodeCounter raw =
    case ByteStringChar8.readInteger raw of
        Just (value, remainder)
            | (ByteStringChar8.null remainder || remainder == "\n")
                && value > 0
                && value <= toInteger (maxBound :: Word64) ->
                Right (fromInteger value)
        _ -> Left (AuthorityInvalidIdentity "the broker generation counter is malformed")

encodeCounter :: Word64 -> ByteString
encodeCounter = ByteStringChar8.pack . show

data RootScopeWitness projectId scope where
    ProductionRootScope :: RootScopeWitness projectId (Production projectId)
    HarnessRootScope :: RootScopeWitness projectId (Harness projectId runId)

type role RootInvocationAuthority nominal nominal nominal
data RootInvocationAuthority scope brokerGeneration verb
    = RootInvocationAuthority
        Text
        Text
        (BrokerEpoch brokerGeneration)
        (ProjectVerb verb)

instance Show (RootInvocationAuthority scope brokerGeneration verb) where
    show (RootInvocationAuthority project _store epoch verb) =
        "RootInvocationAuthority "
            <> show project
            <> " "
            <> show epoch
            <> " "
            <> show verb

type role RootScopeAuthority nominal
data RootScopeAuthority scope = RootScopeAuthority Text Text Word64

rootScopeAuthority ::
    RootInvocationAuthority scope brokerGeneration verb ->
    RootScopeAuthority scope
rootScopeAuthority (RootInvocationAuthority project storeIdentity epoch _) =
    RootScopeAuthority project storeIdentity (brokerEpochWord epoch)

{- | Package-private runtime projection used by the lifecycle-mode kernel.
Public callers receive only the opaque scope authority through the facade.
-}
rootScopeProjectName :: RootScopeAuthority scope -> Text
rootScopeProjectName (RootScopeAuthority project _ _) = project

-- | The exact durable protected-store identity that minted this scope.
rootScopeStoreIdentity :: RootScopeAuthority scope -> Text
rootScopeStoreIdentity (RootScopeAuthority _ storeIdentity _) = storeIdentity

-- | The broker epoch observed by the originating root invocation.
rootScopeEpochWord :: RootScopeAuthority scope -> Word64
rootScopeEpochWord (RootScopeAuthority _ _ epoch) = epoch

rootAuthorityVerb :: RootInvocationAuthority scope brokerGeneration verb -> ProjectVerb verb
rootAuthorityVerb (RootInvocationAuthority _ _ _ verb) = verb

rootAuthorityEpoch ::
    RootInvocationAuthority scope brokerGeneration verb ->
    BrokerEpoch brokerGeneration
rootAuthorityEpoch (RootInvocationAuthority _ _ epoch _) = epoch

rootAuthorityProjectName :: RootInvocationAuthority scope brokerGeneration verb -> Text
rootAuthorityProjectName (RootInvocationAuthority project _ _ _) = project

rootAuthorityStoreIdentity :: RootInvocationAuthority scope brokerGeneration verb -> Text
rootAuthorityStoreIdentity (RootInvocationAuthority _ storeIdentity _ _) = storeIdentity

withVerifiedRootInvocationKernel ::
    RootScopeWitness projectId scope ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    VerifiedOsPrincipal ->
    BrokerEpoch brokerGeneration ->
    ProjectVerb verb ->
    ( RootInvocationAuthority scope brokerGeneration verb ->
      IO (Either AuthorityError result)
    ) ->
    IO (Either AuthorityError result)
withVerifiedRootInvocationKernel _ session project principal epoch verb use
    | not (principalMatchesStore session principal) =
        pure
            ( Left
                ( AuthorityOperatorRefused
                    "the operator authorization was issued for a different protected store"
                )
            )
    | not (epochMatches session project epoch) =
        pure
            ( Left
                ( AuthorityEpochOriginMismatch
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                )
            )
    | otherwise = case authorityBindingKey of
        Left failure -> pure (Left failure)
        Right recordKey -> do
            observed <- readProtectedRecord session recordKey
            case observed of
                Left failure -> pure (Left (AuthorityStoreFailure failure))
                Right (Just record) ->
                    case decodeText (protectedRecordBytes record) of
                        Left failure -> pure (Left failure)
                        Right recordedProject
                            | recordedProject /= installedProjectName project ->
                                pure
                                    ( Left
                                        ( AuthorityStoreNotOurs
                                            (installedProjectName project)
                                            recordedProject
                                        )
                                    )
                            | otherwise -> mint
                Right Nothing -> do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            recordKey
                            ExpectAbsent
                            (encodeText (installedProjectName project))
                    case written of
                        Left failure -> pure (Left (AuthorityStoreFailure failure))
                        Right _ -> mint
  where
    mint =
        use
            ( RootInvocationAuthority
                (installedProjectName project)
                (protectedStoreIdentityText (sessionStoreIdentity session))
                epoch
                verb
            )

{- | Read-only counterpart to 'withVerifiedRootInvocationKernel' for recovery.

The durable authority binding must already exist and match the installed
project.  Unlike fresh admission, this helper never creates a missing binding.
-}
withExistingVerifiedRootInvocationKernel ::
    RootScopeWitness projectId scope ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    VerifiedOsPrincipal ->
    BrokerEpoch brokerGeneration ->
    ProjectVerb verb ->
    ( RootInvocationAuthority scope brokerGeneration verb ->
      IO (Either AuthorityError result)
    ) ->
    IO (Either AuthorityError result)
withExistingVerifiedRootInvocationKernel _ session project principal epoch verb use
    | not (principalMatchesStore session principal) =
        pure
            ( Left
                ( AuthorityOperatorRefused
                    "the operator authorization was issued for a different protected store"
                )
            )
    | not (epochMatches session project epoch) =
        pure
            ( Left
                ( AuthorityEpochOriginMismatch
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                )
            )
    | otherwise = case authorityBindingKey of
        Left failure -> pure (Left failure)
        Right recordKey -> do
            observed <- readProtectedRecord session recordKey
            case observed of
                Left failure -> pure (Left (AuthorityStoreFailure failure))
                Right Nothing ->
                    pure
                        ( Left
                            ( AuthorityMalformedBinding
                                "the existing protected authority binding is missing"
                            )
                        )
                Right (Just record) ->
                    case decodeText (protectedRecordBytes record) of
                        Left failure -> pure (Left failure)
                        Right recordedProject
                            | recordedProject /= installedProjectName project ->
                                pure
                                    ( Left
                                        ( AuthorityStoreNotOurs
                                            (installedProjectName project)
                                            recordedProject
                                        )
                                    )
                            | otherwise ->
                                use
                                    ( RootInvocationAuthority
                                        (installedProjectName project)
                                        (protectedStoreIdentityText (sessionStoreIdentity session))
                                        epoch
                                        verb
                                    )

principalMatchesStore :: ProtectedSession session -> VerifiedOsPrincipal -> Bool
principalMatchesStore session (VerifiedOsPrincipal storeIdentity) =
    storeIdentity == protectedStoreIdentityText (sessionStoreIdentity session)

epochMatches ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BrokerEpoch brokerGeneration ->
    Bool
epochMatches session project (BrokerEpoch epochProject epochStore _value) =
    epochProject == installedProjectName project
        && epochStore == protectedStoreIdentityText (sessionStoreIdentity session)

newtype InvocationId = InvocationId Text
    deriving (Eq, Ord)

instance Show InvocationId where
    show (InvocationId value) = "InvocationId " <> show value

invocationIdText :: InvocationId -> Text
invocationIdText (InvocationId value) = value

type role CommandAuthority nominal nominal nominal nominal nominal nominal
data CommandAuthority scope planId frame brokerGeneration verb phase
    = CommandAuthority
        InvocationId
        Text
        (BrokerEpoch brokerGeneration)
        (ProjectVerb verb)
        (LifecyclePhase phase)

instance Show (CommandAuthority scope planId frame brokerGeneration verb phase) where
    show (CommandAuthority invocation frameName epoch verb phase) =
        "CommandAuthority "
            <> show invocation
            <> " "
            <> show frameName
            <> " "
            <> show epoch
            <> " "
            <> show verb
            <> " "
            <> show phase

commandAuthorityInvocation ::
    CommandAuthority scope planId frame brokerGeneration verb phase -> InvocationId
commandAuthorityInvocation (CommandAuthority invocation _ _ _ _) = invocation

commandAuthorityFrame ::
    CommandAuthority scope planId frame brokerGeneration verb phase -> Text
commandAuthorityFrame (CommandAuthority _ frameName _ _ _) = frameName

commandAuthorityEpoch ::
    CommandAuthority scope planId frame brokerGeneration verb phase ->
    BrokerEpoch brokerGeneration
commandAuthorityEpoch (CommandAuthority _ _ epoch _ _) = epoch

{- | Check that a command authority's retained broker epoch originated in the
supplied protected store.

The broker-generation phantom relates authority and cursor evidence, but a
'ProtectedStore' is intentionally not indexed.  An effectful boundary that
accepts a store separately must therefore perform this retained-origin check
before opening any record in it.
-}
commandAuthorityMatchesStore ::
    CommandAuthority scope planId frame brokerGeneration verb phase ->
    ProtectedStore ->
    Bool
commandAuthorityMatchesStore
    (CommandAuthority _ _ (BrokerEpoch _ epochStore _) _ _)
    store =
        epochStore
            == protectedStoreIdentityText (protectedStoreIdentity store)

-- | Descriptive coordinates retained at the command-reservation boundary.
newtype CommandPlanDigest = CommandPlanDigest Text deriving (Eq, Show)

newtype CommandFrameName = CommandFrameName Text deriving (Eq, Show)
newtype CommandProjectName = CommandProjectName Text deriving (Eq, Show)
newtype CommandStoreIdentity = CommandStoreIdentity Text deriving (Eq, Show)

-- | Package-private complete retained-origin comparison for composite gates.
commandAuthorityOriginMatchesKernel ::
    CommandAuthority scope planId frame brokerGeneration verb phase ->
    CommandProjectName ->
    CommandStoreIdentity ->
    Word64 ->
    Bool
commandAuthorityOriginMatchesKernel
    (CommandAuthority _ _ (BrokerEpoch epochProject epochStore epochWord) _ _)
    (CommandProjectName project)
    (CommandStoreIdentity store)
    generation =
        epochProject == project
            && epochStore == store
            && epochWord == generation

commandAuthorityVerb ::
    CommandAuthority scope planId frame brokerGeneration verb phase -> ProjectVerb verb
commandAuthorityVerb (CommandAuthority _ _ _ verb _) = verb

commandAuthorityPhase ::
    CommandAuthority scope planId frame brokerGeneration verb phase -> LifecyclePhase phase
commandAuthorityPhase (CommandAuthority _ _ _ _ phase) = phase

type role CommandReservation nominal nominal nominal nominal nominal nominal
data CommandReservation scope planId frame brokerGeneration verb phase
    = CommandReservation
        CommandProjectName
        CommandStoreIdentity
        CommandPlanDigest
        CommandFrameName
        (BrokerEpoch brokerGeneration)
        (ProjectVerb verb)
        (LifecyclePhase phase)
        Bool

commandReservationKernel ::
    RootInvocationAuthority scope brokerGeneration verb ->
    CommandPlanDigest ->
    LifecyclePhase phase ->
    CommandFrameName ->
    CommandReservation scope planId frame brokerGeneration verb phase
commandReservationKernel root planDigest phase frameName =
    CommandReservation
        (CommandProjectName (rootAuthorityProjectName root))
        (CommandStoreIdentity (rootAuthorityStoreIdentity root))
        planDigest
        frameName
        (rootAuthorityEpoch root)
        (rootAuthorityVerb root)
        phase
        (reverseRootReplayEligible (rootAuthorityVerb root) phase)

reserveCommandInvocationKernel ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    CommandReservation scope planId frame brokerGeneration verb phase ->
    ( CommandAuthority scope planId frame brokerGeneration verb phase ->
      IO (Either AuthorityError result)
    ) ->
    IO (Either AuthorityError result)
reserveCommandInvocationKernel
    session
    project
    ( CommandReservation
            projectName@(CommandProjectName rootProject)
            storeIdentity@(CommandStoreIdentity rootStore)
            planDigest
            frameCoordinate@(CommandFrameName frameName)
            epoch
            verb
            phase
            replayEligible
        )
    use
        | rootProject /= installedProjectName project =
            pure
                ( Left
                    ( AuthorityStoreNotOurs
                        (installedProjectName project)
                        rootProject
                    )
                )
        | rootStore /= currentStore =
            pure (Left (AuthorityWrongStore rootStore currentStore))
        | otherwise = case invocationKey identity of
            Left failure -> pure (Left failure)
            Right recordKey -> do
                observed <- readProtectedRecord session recordKey
                case observed of
                    Left failure -> pure (Left (AuthorityStoreFailure failure))
                    Right (Just record)
                        | protectedRecordBytes record == identity
                        , replayEligible ->
                            deliver (protectedRecordVersion record)
                        | protectedRecordBytes record == identity ->
                            pure (Left (AuthorityInvocationConsumed invocation))
                        | otherwise ->
                            pure (Left (AuthorityReservationConflict invocation))
                    Right Nothing -> do
                        written <-
                            compareAndSwapProtectedRecord
                                session
                                recordKey
                                ExpectAbsent
                                identity
                        case written of
                            Left failure -> pure (Left (AuthorityStoreFailure failure))
                            Right version -> do
                                readback <- readProtectedRecord session recordKey
                                case readback of
                                    Left failure -> pure (Left (AuthorityStoreFailure failure))
                                    Right (Just record)
                                        | protectedRecordVersion record == version
                                        , protectedRecordBytes record == identity ->
                                            deliver (protectedRecordVersion record)
                                    Right _ ->
                                        pure (Left (AuthorityReservationConflict invocation))
      where
        currentStore = protectedStoreIdentityText (sessionStoreIdentity session)
        identity =
            reservationIdentity
                projectName
                storeIdentity
                planDigest
                frameCoordinate
                epoch
                verb
                phase
        invocation = "command-" <> sha256Hex identity
        deliver version =
            use
                ( CommandAuthority
                    ( InvocationId
                        ( invocation
                            <> "#"
                            <> Text.pack (show (recordVersionWord version))
                        )
                    )
                    frameName
                    epoch
                    verb
                    phase
                )

reverseRootReplayEligible :: ProjectVerb verb -> LifecyclePhase phase -> Bool
reverseRootReplayEligible ProjectUp Prepare = False
reverseRootReplayEligible ProjectUp Execute = False
reverseRootReplayEligible ProjectUp Teardown = False
reverseRootReplayEligible ProjectDown Prepare = False
reverseRootReplayEligible ProjectDown Execute = False
reverseRootReplayEligible ProjectDown Teardown = True
reverseRootReplayEligible ProjectDestroy Prepare = False
reverseRootReplayEligible ProjectDestroy Execute = False
reverseRootReplayEligible ProjectDestroy Teardown = True

reservationIdentity ::
    CommandProjectName ->
    CommandStoreIdentity ->
    CommandPlanDigest ->
    CommandFrameName ->
    BrokerEpoch brokerGeneration ->
    ProjectVerb verb ->
    LifecyclePhase phase ->
    ByteString
reservationIdentity
    (CommandProjectName project)
    (CommandStoreIdentity storeIdentity)
    (CommandPlanDigest planDigest)
    (CommandFrameName frameName)
    epoch
    verb
    phase =
        ByteStringChar8.concat
            [ field (TextEncoding.encodeUtf8 project)
            , field (TextEncoding.encodeUtf8 storeIdentity)
            , field (TextEncoding.encodeUtf8 planDigest)
            , field (TextEncoding.encodeUtf8 frameName)
            , field (ByteStringChar8.pack (show (brokerEpochWord epoch)))
            , field (TextEncoding.encodeUtf8 (projectVerbName verb))
            , field (TextEncoding.encodeUtf8 (lifecyclePhaseName phase))
            ]
      where
        field bytes =
            ByteStringChar8.pack (show (ByteStringChar8.length bytes))
                <> ":"
                <> bytes

brokerCounterKey :: Text -> Either AuthorityError RecordKey
brokerCounterKey project = do
    name <- either (Left . AuthorityStoreFailure) Right (mkRecordName project)
    storeKey ("broker." <> name <> ".generation")

authorityBindingKey :: Either AuthorityError RecordKey
authorityBindingKey = storeKey "authority.binding"

invocationKey ::
    ByteString ->
    Either AuthorityError RecordKey
invocationKey identity = storeKey ("invocation." <> sha256Hex identity)

storeKey :: Text -> Either AuthorityError RecordKey
storeKey raw = case mkRecordKey raw of
    Left failure -> Left (AuthorityStoreFailure failure)
    Right key -> Right key

encodeText :: Text -> ByteString
encodeText = TextEncoding.encodeUtf8

decodeText :: ByteString -> Either AuthorityError Text
decodeText raw = case TextEncoding.decodeUtf8' raw of
    Left failure -> Left (AuthorityMalformedBinding (Text.pack (show failure)))
    Right value -> Right value

data AuthorityError
    = AuthorityInvalidIdentity Text
    | AuthorityOperatorRefused Text
    | AuthorityStoreNotOurs Text Text
    | AuthorityWrongStore Text Text
    | AuthorityEpochOriginMismatch Text Text
    | AuthorityMalformedBinding Text
    | -- | Retained root evidence presented to the root project gate disagrees.
      AuthorityEvidenceMismatch Text
    | AuthorityInvocationConsumed Text
    | AuthorityReservationConflict Text
    | AuthorityUnknownVerb Text
    | AuthorityStoreFailure ProtectedError
    deriving (Eq, Show)

authorityErrorMessage :: AuthorityError -> Text
authorityErrorMessage failure = case failure of
    AuthorityInvalidIdentity reason -> reason
    AuthorityOperatorRefused reason -> "operator authorization refused: " <> reason
    AuthorityStoreNotOurs expected observed ->
        "the protected authority store belongs to "
            <> observed
            <> ", not "
            <> expected
    AuthorityWrongStore expected observed ->
        "authority belongs to protected store "
            <> expected
            <> ", not "
            <> observed
    AuthorityEpochOriginMismatch project storeIdentity ->
        "the broker epoch does not belong to project "
            <> project
            <> " in protected store "
            <> storeIdentity
    AuthorityMalformedBinding reason ->
        "the protected authority binding is malformed: " <> reason
    AuthorityEvidenceMismatch subject ->
        "the retained root evidence does not match: " <> subject
    AuthorityInvocationConsumed invocation ->
        "invocation " <> invocation <> " has already been consumed"
    AuthorityReservationConflict invocation ->
        "invocation " <> invocation <> " conflicts with an existing reservation"
    AuthorityUnknownVerb raw -> "unknown project verb: " <> raw
    AuthorityStoreFailure inner -> protectedErrorMessage inner
