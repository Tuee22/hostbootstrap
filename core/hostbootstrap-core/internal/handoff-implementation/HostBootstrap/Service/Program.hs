{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeFamilies #-}

{- | The closed, effect-indexed program a service handler returns (§ AA).

A handler used to return @IO ()@: its input was least-authority but what it could
*do* was not, so a web role could spawn a process and an accelerator role could
reopen the sibling config.  This is the type that removes that.

Three things are unrepresentable here rather than checked:

* __an effect the role did not declare__ — every effectful constructor carries
  @'HasEffect' e effects@, and 'HostBootstrap.RoleLifecycle.HasEffect' has no
  empty-row equation, so the compiler names the effect and the row;
* __an effect outside the signed ceiling__ — the only eliminator,
  'interpretServiceProgramWithReady', demands the
  'HostBootstrap.RoleLifecycle.EffectAuthorization' whose sole producer compares
  the declared row against the placement's signed @permittedEffects@;
* __an effect that is not one of the four families__ — the constructors are
  private and there is no @IO@, @MonadIO@, @liftIO@, or file/socket constructor.
  A project builds a program only through the smart constructors below and the
  'Monad' instance, and cannot pattern-match one, so it can neither inject an
  effect nor write a second interpreter that skips the gate.

__Who performs an effect.__  @hostbootstrap-core@ has no @wai@, @warp@, or
@network@ dependency and must not acquire one: a project owns its own HTTP and
worker stack.  So the split is by what core can actually hold.

* 'DurableStore' is __core-executed__.  A 'DurablePath' is minted only from the
  admitted canonical project root through
  'HostBootstrap.ProjectRoot.canonicalHostSubPath', so a handler cannot name a
  path outside its own durable root — there is no way to spell @..@ past it.
* The three families core cannot hold reach a 'ServiceBackend', the same plain
  effect boundary 'HostBootstrap.Substrate.Provider.Alias.GuestExec' already is:
  a boundary, not authority.  Core still owns the program, the row, the
  authorization, and the interpreter loop.

__Handles are not names.__  A listener, peer, or worker argument is an
'AcquiredResource', whose sole producer is the engine's Ready phase.  A handler
therefore cannot bind, connect, or spawn — it can only act on something the
engine already acquired and probed, which is § AA's "Serve has no
handler-visible open/bind/spawn escape hatch".

__What the program bounds, and what it does not.__  The program bounds the effect
/families/ a role may use and the /handles/ it may name. It does not bound what a
project's own @ListenApp@, @CallRequest@, and @WorkRequest@ payloads do inside an
acquired listener, peer, or worker: those contents are bounded only by the
project's own types and backend.
-}
module HostBootstrap.Service.Program (
    -- * What a project's payload family is
    ServicePayloads (..),

    -- * Resources the engine acquired
    AcquiredResource,
    acquiredResourceName,
    ReadyServiceHandles,
    readyServiceHandleNames,
    lookupAcquiredResource,

    -- * The durable root a role may reach
    ServiceDurableRoot,
    withServiceDurableRoot,
    DurablePath,
    durablePathValue,
    durablePathSegments,
    serviceDurablePath,

    -- * The program
    ServiceProgram,
    withReadyServiceHandles,
    serve,
    call,
    readDurable,
    writeDurable,
    work,

    -- * The injected effect boundary
    ServiceBackend (..),

    -- * The sole eliminator
    ServiceProgramError (..),
    EffectFailure (..),
    serviceProgramErrorMessage,

    -- * The per-call journal
    ServiceCallJournal,
    serviceCallJournal,
    serviceCallJournalFenced,
    settleServiceCallJournal,
    interpretServiceProgramWithReady,
) where

import Control.Exception (IOException, catch, onException, throwIO, try)
import Control.Exception.Safe (tryAny)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Kind (Type)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.ProjectRoot (
    ProjectRootError,
    checkHostSegments,
 )
import HostBootstrap.Protected (
    Expectation (..),
    ProtectedError,
    ProtectedSession,
    ProtectedStore,
    RecordVersion,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    protectedErrorMessage,
    protectedRecordBytes,
    protectedRecordVersion,
    readProtectedRecord,
    recordKeyText,
    withProtectedEntry,
 )
import HostBootstrap.RoleLifecycle (
    EffectAuthorization,
    HasEffect,
    RoleEffect (..),
    roleEffectName,
 )
import HostBootstrap.Service.Handle.Internal (
    AcquiredResource (..),
    ReadyServiceHandles (..),
    ServiceDurableRoot,
    acquiredResourceName,
    lookupAcquiredResource,
    readyServiceHandleNames,
    serviceDurableRootPath,
 )
import System.Directory (createDirectoryIfMissing, doesFileExist, removeFile, renameFile)
import System.FilePath (isAbsolute, takeDirectory, (</>))
import System.IO (IOMode (WriteMode), hFlush, withBinaryFile)
import System.IO.Error (isDoesNotExistError)

-- ---------------------------------------------------------------------------
-- The project's payload family

{- | The payload types one project's service stack uses.

They are gathered under a __single__ @payload@ index rather than spread across
four independent type parameters, and that is the point: a program and the
backend that runs it agree by one type equality instead of four coincidences,
and a caller cannot collapse two families by instantiating them to the same
type.  A listener application from one project's stack therefore cannot be run
by another's backend.
-}
class ServicePayloads (payload :: Type) where
    -- | What runs on an acquired listener.
    type ListenApp payload

    -- | What is sent to an acquired peer, and what comes back.
    type CallRequest payload

    type CallReply payload

    -- | What is asked of an acquired worker, and what comes back.
    type WorkRequest payload

    type WorkReply payload

-- ---------------------------------------------------------------------------
-- The durable root

{- | A path inside the role's own durable root.

Its constructor is private and 'serviceDurablePath' is the sole producer. The
'ServiceDurableRoot' it joins under is minted only by the role engine from the platform's
durable-root coordinate and the selected service identity, and every segment passes the
single-ordinary-component check, so a handler cannot spell its way out of the root with
@..@, an absolute path, or an embedded separator and cannot choose a root of its own.
This is why 'DurableStore' can be core-executed: core is not trusting the handler with a
'FilePath'.
-}
data DurablePath service = DurablePath FilePath [Text]

durablePathValue :: DurablePath service -> FilePath
durablePathValue (DurablePath path _) = path

-- | The segments the path was minted from, for diagnostics.
durablePathSegments :: DurablePath service -> [Text]
durablePathSegments (DurablePath _ segments) = segments

{- | Mint a durable path under the service's engine-minted root. Refuses any segment
that is not a single ordinary component.
-}
serviceDurablePath ::
    ServiceDurableRoot service ->
    -- | the path within the root
    [Text] ->
    Either ProjectRootError (DurablePath service)
serviceDurablePath root segments = do
    checkHostSegments (map Text.unpack segments)
    pure (DurablePath (foldl (</>) (serviceDurableRootPath root) (map Text.unpack segments)) segments)

-- ---------------------------------------------------------------------------
-- The program

{- | A service handler's whole program.

The constructors are private.  A project builds one only through the smart
constructors and the 'Monad' instance, so it cannot pattern-match a program,
cannot write a second interpreter that skips the authorization gate, and cannot
add a constructor of its own.
-}
data ServiceProgram payload service (effects :: [RoleEffect]) a where
    Done :: a -> ServiceProgram payload service effects a
    Then ::
        ServiceProgram payload service effects a ->
        (a -> ServiceProgram payload service effects b) ->
        ServiceProgram payload service effects b
    WithReady ::
        (ReadyServiceHandles service -> ServiceProgram payload service effects a) ->
        ServiceProgram payload service effects a
    WithDurableRoot ::
        (ServiceDurableRoot service -> ServiceProgram payload service effects a) ->
        ServiceProgram payload service effects a
    Serve ::
        (HasEffect 'NetworkListen effects) =>
        [(AcquiredResource service, ListenApp payload)] ->
        ServiceProgram payload service effects ()
    Call ::
        (HasEffect 'NetworkConnect effects) =>
        AcquiredResource service ->
        CallRequest payload ->
        ServiceProgram payload service effects (CallReply payload)
    ReadDurable ::
        (HasEffect 'DurableStore effects) =>
        DurablePath service ->
        ServiceProgram payload service effects (Maybe ByteString)
    WriteDurable ::
        (HasEffect 'DurableStore effects) =>
        DurablePath service ->
        ByteString ->
        ServiceProgram payload service effects ()
    Work ::
        (HasEffect 'ProcessSpawn effects) =>
        AcquiredResource service ->
        WorkRequest payload ->
        ServiceProgram payload service effects (WorkReply payload)

instance Functor (ServiceProgram payload service effects) where
    fmap f program = Then program (Done . f)

instance Applicative (ServiceProgram payload service effects) where
    pure = Done
    left <*> right = Then left (\f -> Then right (Done . f))

{- | Sequencing only.  There is deliberately no 'Control.Monad.IO.Class.MonadIO'
instance: an @IO@ escape hatch would make every guarantee above vacuous.
-}
instance Monad (ServiceProgram payload service effects) where
    (>>=) = Then

{- | Continue with the exact handle set produced by Acquire and Ready.

The callback is pure and remains inside the closed program.  A handler still
receives only its 'RoleParams'; it cannot run IO or mint a handle, while the
interpreter can supply the engine-owned set at Serve.
-}
withReadyServiceHandles ::
    (ReadyServiceHandles service -> ServiceProgram payload service effects a) ->
    ServiceProgram payload service effects a
withReadyServiceHandles = WithReady

{- | Continue with the service's engine-minted durable root, the way a handler reaches its
Ready handles: inside the closed program, never as a value it can fabricate.
-}
withServiceDurableRoot ::
    (ServiceDurableRoot service -> ServiceProgram payload service effects a) ->
    ServiceProgram payload service effects a
withServiceDurableRoot = WithDurableRoot

{- | Run applications on acquired listeners, as one lifetime.

Taking the whole set at once is what lets a backend supervise them together — a
role whose private ingress dies must not keep serving its public port — without
a concurrency constructor a handler could misuse.
-}
serve ::
    (HasEffect 'NetworkListen effects) =>
    [(AcquiredResource service, ListenApp payload)] ->
    ServiceProgram payload service effects ()
serve = Serve

-- | Send one request to an acquired peer.
call ::
    (HasEffect 'NetworkConnect effects) =>
    AcquiredResource service ->
    CallRequest payload ->
    ServiceProgram payload service effects (CallReply payload)
call = Call

-- | Read one path inside the role's own durable root.
readDurable ::
    (HasEffect 'DurableStore effects) =>
    DurablePath service ->
    ServiceProgram payload service effects (Maybe ByteString)
readDurable = ReadDurable

-- | Write one path inside the role's own durable root.
writeDurable ::
    (HasEffect 'DurableStore effects) =>
    DurablePath service ->
    ByteString ->
    ServiceProgram payload service effects ()
writeDurable = WriteDurable

-- | Ask an acquired worker for one unit of work.
work ::
    (HasEffect 'ProcessSpawn effects) =>
    AcquiredResource service ->
    WorkRequest payload ->
    ServiceProgram payload service effects (WorkReply payload)
work = Work

-- ---------------------------------------------------------------------------
-- The injected effect boundary

{- | How the three families core cannot hold reach the world.

This is a plain effect handle, not authority — the same boundary
'HostBootstrap.Substrate.Provider.Alias.GuestExec' is.  Core decides *whether* an
effect may run; the backend is *how* it runs.  Its @payload@ index is the
program's, so a backend cannot execute another project's program.

There is no durable-store member: core executes that family itself against a
'DurablePath', because it can, and because doing so is what keeps a handler from
naming a path outside its own root.
-}
data ServiceBackend payload = ServiceBackend
    { backendServe :: [(Text, ListenApp payload)] -> IO (Either Text ())
    , backendCallDigest :: Text -> CallRequest payload -> Maybe Text
    -- ^ the digest of a call's request, or 'Nothing' where the payload family has no serialization
    , backendWorkDigest :: Text -> WorkRequest payload -> Maybe Text
    -- ^ the digest of a work request, or 'Nothing' where the payload family has no serialization
    , backendCall :: Text -> CallRequest payload -> IO (Either Text (CallReply payload))
    , backendWork :: Text -> WorkRequest payload -> IO (Either Text (WorkReply payload))
    }

-- ---------------------------------------------------------------------------
-- The eliminator

{- | The only way a program fails: an effect the backend could not perform.

There is deliberately no "unauthorized effect" constructor. A row a program is
indexed by and the row its authorization admits agree __by construction__ —
'HostBootstrap.RoleLifecycle.DeclaredEffects' is the term-level twin of the same
type-level list, and 'HostBootstrap.RoleLifecycle.authorizeServiceEffects' mints
the authorization from that one value — so a program demanding an unadmitted
effect is not a state the interpreter can observe. Carrying a branch for it would
claim the two can disagree.
-}
newtype ServiceProgramError
    = -- | the family, then what the backend reported
      ServiceEffectFailed EffectFailure
    deriving (Eq, Show)

-- | The family that failed and what its backend said.
data EffectFailure = EffectFailure Text Text
    deriving (Eq, Show)

serviceProgramErrorMessage :: ServiceProgramError -> String
serviceProgramErrorMessage (ServiceEffectFailed (EffectFailure family detail)) =
    "service program: the " <> Text.unpack family <> " effect failed: " <> Text.unpack detail

{- | Where the interpreter seals each mutating call: the protected store and the identity (role plan and
instance) that scopes the per-call keys, so a later run of the same plan and instance finds the same keys.
-}
data ServiceCallJournal = ServiceCallJournal ProtectedStore Text (Maybe (IO (Either Text (Maybe Integer)), Maybe Integer))

-- | The journal for one role plan and instance; the text is the scope the per-call keys derive from.
serviceCallJournal :: ProtectedStore -> Text -> ServiceCallJournal
serviceCallJournal store scope = ServiceCallJournal store scope Nothing

{- | The journal of a run that holds a fence generation. The reader observes the durable generation and the
integer is the one the run held when it began serving; a prepare that finds the durable generation has moved on
is refused before the backend runs, so a superseded instance publishes nothing.
-}
serviceCallJournalFenced :: ProtectedStore -> Text -> IO (Either Text (Maybe Integer)) -> Maybe Integer -> ServiceCallJournal
serviceCallJournalFenced store scope reader held = ServiceCallJournal store scope (Just (reader, held))

{- | Settle the per-call journal of a predecessor whose scope is given, before a successor serves.

Each @unknown@ durable write is resolved by the same observation the interpreter's reprobe makes: a file whose
bytes digest to the sealed digest is @done@, and any other state means the write never landed, so the record
becomes @failed@ and the successor's program, which keys its own scope, starts clean.  An @unknown@ call or work
record (its target is a handle name, not an absolute path) has no reprobe, so it is unsettled and refuses, naming its target.
-}
settleServiceCallJournal :: ProtectedStore -> Text -> IO (Either Text ())
settleServiceCallJournal store scope = do
    listed <- withProtectedEntry store listProtectedRecords
    case listed of
        Left failure -> pure (Left (protectedErrorMessage failure))
        Right keys -> go [key | key <- keys, prefix `Text.isPrefixOf` recordKeyText key]
  where
    prefix = "servicecall." <> sha256Hex (TextEncoding.encodeUtf8 scope) <> "."
    go [] = pure (Right ())
    go (key : rest) = do
        observed <- withProtectedEntry store (\session -> readProtectedRecord session key)
        case observed of
            Left failure -> pure (Left (protectedErrorMessage failure))
            Right Nothing -> go rest
            Right (Just stored) -> case Text.splitOn "\t" (TextEncoding.decodeUtf8Lenient (protectedRecordBytes stored)) of
                ("unknown" : target : digest : _)
                    | not (isAbsolute (Text.unpack target)) ->
                        pure (Left ("the predecessor's call " <> target <> " is unknown and cannot be reprobed"))
                    | otherwise -> do
                        landed <- landedDigest (Text.unpack target)
                        let phase = if landed == Just digest then "done" else "failed"
                            settledRecord =
                                Text.intercalate "\t" ([phase, target, digest] <> [t | phase == ("failed" :: Text), t <- ["durable-store", "the write did not land before the predecessor died"]])
                        written <-
                            withProtectedEntry store $ \session ->
                                compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion stored)) (TextEncoding.encodeUtf8 settledRecord)
                        case written of
                            Left failure -> pure (Left (protectedErrorMessage failure))
                            Right _ -> go rest
                _ -> go rest
    landedDigest file = do
        present <- doesFileExist file
        if present then (Just . sha256Hex <$> ByteString.readFile file) else pure Nothing

{- | Interpret a handler program with the exact Ready-phase handle set.

This is the __only__ way to run a program. It demands the 'EffectAuthorization',
whose sole producer compared the declared row against the signed ceiling, so a
program cannot be run without that comparison having happened. The authorization
is a capability, not a lookup table: the interpreter never consults it, because
the constraint on each constructor already proves the effect is in the row.

Each mutating call (@writeDurable@, @call@, @work@) is sealed in the protected store under a key derived from
the journal's scope and the call's ordinal in the program before it runs, and moves to @done@ or @failed@
afterwards. A call found in the unknown phase under the same key is resumed, never reissued under a fresh key:
a durable write is reprobed against its sealed digest, and a @call@ or @work@ is retried under the same key.
-}
interpretServiceProgramWithReady ::
    forall scope specDigest planId frame revision instanceId service effects payload a.
    ServiceCallJournal ->
    EffectAuthorization scope specDigest planId frame revision instanceId service effects ->
    ReadyServiceHandles service ->
    ServiceDurableRoot service ->
    ServiceBackend payload ->
    ServiceProgram payload service effects a ->
    IO (Either ServiceProgramError a)
interpretServiceProgramWithReady journal _authorization ready durableRoot backend program = do
    counter <- newIORef 0
    interpretServiceProgramWithReadyKernel counter journal ready durableRoot backend program

interpretServiceProgramWithReadyKernel ::
    forall service payload effects a.
    IORef Int ->
    ServiceCallJournal ->
    ReadyServiceHandles service ->
    ServiceDurableRoot service ->
    ServiceBackend payload ->
    ServiceProgram payload service effects a ->
    IO (Either ServiceProgramError a)
interpretServiceProgramWithReadyKernel counter journal ready durableRoot backend = go
  where
    go :: forall b. ServiceProgram payload service effects b -> IO (Either ServiceProgramError b)
    go (Done value) = pure (Right value)
    go (Then program next) = do
        stepped <- go program
        case stepped of
            Left failure -> pure (Left failure)
            Right value -> go (next value)
    go (WithReady next) = go (next ready)
    go (WithDurableRoot next) = go (next durableRoot)
    go (Serve pairs) =
        guarded
            (roleEffectName NetworkListen)
            (backendServe backend [(acquiredResourceName handle, app) | (handle, app) <- pairs])
    go (Call handle request) =
        sealed (roleEffectName NetworkConnect) (acquiredResourceName handle) (fromMaybe "-" (backendCallDigest backend (acquiredResourceName handle) request)) Nothing $
            guarded
                (roleEffectName NetworkConnect)
                (backendCall backend (acquiredResourceName handle) request)
    go (Work handle request) =
        sealed (roleEffectName ProcessSpawn) (acquiredResourceName handle) (fromMaybe "-" (backendWorkDigest backend (acquiredResourceName handle) request)) Nothing $
            guarded
                (roleEffectName ProcessSpawn)
                (backendWork backend (acquiredResourceName handle) request)
    go (ReadDurable path) = durable $ do
        let file = durablePathValue path
        present <- doesFileExist file
        if present
            then Just <$> ByteString.readFile file
            else pure Nothing
    go (WriteDurable path payload) =
        sealed "durable-store" (Text.pack (durablePathValue path)) (sha256Hex payload) (Just (reprobeWrite path payload)) $
            durable $ do
                let file = durablePathValue path
                    temporary = file <> ".tmp"
                createDirectoryIfMissing True (takeDirectory file)
                ( do
                        withBinaryFile temporary WriteMode $ \handle -> ByteString.hPut handle payload >> hFlush handle
                        renameFile temporary file
                    )
                    `onException` removeFileIfPresent temporary

    -- A killed write left the file either unwritten or complete (the rename is atomic), so equal bytes mean done.
    reprobeWrite path payload = do
        let file = durablePathValue path
        present <- doesFileExist file
        if present
            then do
                observed <- ByteString.readFile file
                pure (if observed == payload then Just () else Nothing)
            else pure Nothing

    sealed :: forall r. Text -> Text -> Text -> Maybe (IO (Maybe r)) -> IO (Either ServiceProgramError r) -> IO (Either ServiceProgramError r)
    sealed = sealCall counter journal

    -- A backend member that throws is that family's failure, not an escaping exception.
    guarded :: Text -> IO (Either Text r) -> IO (Either ServiceProgramError r)
    guarded family action = do
        outcome <- tryAny action
        pure (either (Left . ServiceEffectFailed . EffectFailure family . Text.pack . show) (report family) outcome)

    -- The durable family is core-executed: an IO failure is its typed failure.
    durable :: IO r -> IO (Either ServiceProgramError r)
    durable action = do
        outcome <- try action
        pure (either (\failure -> Left (ServiceEffectFailed (EffectFailure "durable-store" (Text.pack (show (failure :: IOException)))))) Right outcome)

    removeFileIfPresent file = removeFile file `catch` \failure -> if isDoesNotExistError failure then pure () else throwIO failure

    report :: Text -> Either Text r -> Either ServiceProgramError r
    report family = either (Left . ServiceEffectFailed . EffectFailure family) Right

{- | Seal one mutating call, run it, and complete its record.

The record's key derives from the journal scope and the call's ordinal. A call whose arguments differ from the
digest sealed under its key refuses, a completed call is not reissued because its reply is not retained, and a
call found unknown is resumed: through its reprobe when it has one, otherwise by running it again under the same
key.
-}
sealCall ::
    forall r.
    IORef Int ->
    ServiceCallJournal ->
    -- | the effect family
    Text ->
    -- | the exact target: the durable path or the acquired handle name
    Text ->
    -- | the digest of the arguments, or @-@ where the payload family has no serialization
    Text ->
    -- | whether a resumed call's effect is already in place, and its result if so
    Maybe (IO (Maybe r)) ->
    IO (Either ServiceProgramError r) ->
    IO (Either ServiceProgramError r)
sealCall counter (ServiceCallJournal store scope fence) family target digest reprobe action = do
    ordinal <- atomicModifyIORef' counter (\n -> (n + 1, n))
    superseded <- case fence of
        Nothing -> pure Nothing
        Just (reader, held) -> do
            current <- reader
            pure $ case current of
                Left failure -> Just ("the fence generation could not be read: " <> failure)
                Right observed
                    | observed /= held -> Just "the run's fence generation was superseded by a later instance"
                    | otherwise -> Nothing
    case superseded of
        Just refusal -> pure (journalFailure refusal)
        Nothing -> sealOrdinal ordinal
  where
    sealOrdinal ordinal =
        case mkRecordKey ("servicecall." <> sha256Hex (TextEncoding.encodeUtf8 scope) <> "." <> Text.pack (show ordinal)) of
            Left failure -> pure (journalFailure ("the call key is invalid: " <> Text.pack (show failure)))
            Right key -> do
                let record phase detail = TextEncoding.encodeUtf8 (Text.intercalate "\t" ([phase, target, digest] <> detail))
                    prepare :: ProtectedSession session -> IO (Either ProtectedError (Either Text (Bool, RecordVersion)))
                    prepare session = do
                        observed <- readProtectedRecord session key
                        case observed of
                            Left failure -> pure (Left failure)
                            Right Nothing -> either Left (Right . Right . (,) False) <$> compareAndSwapProtectedRecord session key ExpectAbsent (record "unknown" [])
                            Right (Just stored) ->
                                pure . Right $ case Text.splitOn "\t" (TextEncoding.decodeUtf8Lenient (protectedRecordBytes stored)) of
                                    (phase : sealedTarget : sealedDigest : _)
                                        | sealedTarget /= target || sealedDigest /= digest ->
                                            Left "the call's arguments differ from the digest sealed under its key"
                                        | phase == "done" ->
                                            Left "the call already completed under its key and its reply is not retained"
                                        | otherwise -> Right (True, protectedRecordVersion stored)
                                    _ -> Left "the call's journal record is malformed"
                prepared <- withProtectedEntry store prepare
                case prepared of
                    Left failure -> pure (journalFailure (Text.pack (show failure)))
                    Right (Left refusal) -> pure (journalFailure refusal)
                    Right (Right (resumed, version)) -> do
                        already <- case (resumed, reprobe) of
                            (True, Just probe) -> probe
                            _ -> pure Nothing
                        outcome <- maybe action (pure . Right) already
                        let completion = case outcome of
                                Right _ -> record "done" []
                                Left (ServiceEffectFailed (EffectFailure failedFamily detail)) -> record "failed" [failedFamily, detail]
                        completed <- withProtectedEntry store $ \session ->
                            compareAndSwapProtectedRecord session key (ExpectVersion version) completion
                        pure $ case completed of
                            Left failure -> journalFailure (Text.pack (show failure))
                            Right _ -> outcome
    journalFailure detail = Left (ServiceEffectFailed (EffectFailure family ("the per-call journal refused: " <> detail)))
