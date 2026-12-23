{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | The production WSL lane: the current user's @%UserProfile%\\.wslconfig@.

This is the only substrate on which that file exists, so this module is what
decides /where/ the one global wall is — and nothing else. The complete
recovery driver, the durable record codec, and the ownership arithmetic live in
the portable module ('HostBootstrap.Wsl2.GlobalWall.Host'), and the four
clauses beneath them are the ownership row this binary was built for
('HostBootstrap.Ownership.Row'), so there is no platform backend here to keep
in step with anything.

The wall's own state — its exclusive entry and its durable records — lives in a
protected store beside the target, under @%UserProfile%\\.hostbootstrap@. That
directory is ordinary scaffolding; what is owned is @.wslconfig@ itself.

On a host that is not Windows the wall does not exist, so both entry points
answer a total refusal rather than being absent from the package (§ JJ).
-}
module HostBootstrap.Wsl2.GlobalWall.Windows (
    windowsGlobalWallSupported,
    applyCurrentUserGlobalWall,
    restoreCurrentUserGlobalWall,
    applyCurrentUserGlobalWallObserved,
    reacquireCurrentUserWslProviderWall,
    withWslProviderWallSettlement,
    restoreCurrentUserWslProviderWall,
    restoreWslProviderWallAt,
)
where

import Control.Monad (join, unless)
import Data.Bifunctor (first)
import qualified Data.ByteString.Char8 as ByteString
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as Text
import Data.Word (Word64)
import HostBootstrap.Cluster.Budget (
    LiveProviderWall,
    PreparedProviderWallCall,
    Wsl2Provider,
    providerWallCallArgs,
    settleProviderWallCall,
 )
import HostBootstrap.Cluster.Budget.Internal (
    WallAcquireObservation (WallAlreadyExact, WallApplied),
    WslGlobalWallLease (WslGlobalWallLease),
    preparedProviderWallBudget,
    validatePreparedProviderWallGate,
    withProviderWallSettlementPermitFromObservation,
 )
import HostBootstrap.Cluster.Cordon.Foundation (ResourceBudget, wsl2SizingArgsForBudget)
import HostBootstrap.Lifecycle.Prepared (PreparedGate, preparedGateFence, preparedGateOperation)
import HostBootstrap.Ownership.Row (ownershipRowForHost)
import HostBootstrap.Reconcile (
    ConflictDetail (ConflictDetail),
    FailureDetail (FailureDetail),
    PreparedOperation,
    PreparedPreconditions,
    ProviderResource,
    ReconcileError (Conflict, Failure),
    RecoveryDisposition (DoNotRetry),
 )
import HostBootstrap.Reconcile.ProviderStart.Internal (ProviderStartProjectionAuthority (ProviderStartProjectionAuthority))
import qualified HostBootstrap.Wsl2.GlobalWall as Wall
import HostBootstrap.Wsl2.GlobalWall.Host
import HostBootstrap.Wsl2.GlobalWall.Location (openHostWallLocation)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import qualified System.FilePath.Windows as WindowsPath

-- | Whether this host is the one the per-user WSL wall exists on.
windowsGlobalWallSupported :: Bool
#if defined(mingw32_HOST_OS)
windowsGlobalWallSupported = True
#else
windowsGlobalWallSupported = False
#endif

applyCurrentUserGlobalWall ::
    CurrentUserWallRequest ->
    IO (Either HostWallError AppliedWslConfigFile)
applyCurrentUserGlobalWall request =
    withCurrentUserWall $ \location ->
        applyGlobalWall ownershipRowForHost location request

restoreCurrentUserGlobalWall ::
    CurrentUserWallRequest ->
    IO (Either HostWallError ())
restoreCurrentUserGlobalWall request =
    withCurrentUserWall $ \location ->
        restoreGlobalWall ownershipRowForHost location request

applyCurrentUserGlobalWallObserved ::
    ProviderStartProjectionAuthority ->
    CurrentUserWallRequest ->
    IO (Either HostWallError (AppliedWslConfigFile, Bool))
applyCurrentUserGlobalWallObserved ProviderStartProjectionAuthority request =
    withCurrentUserWall $ \location -> applyGlobalWallWithStatus ownershipRowForHost location request

{- | Settle a wall only from the exact provider preparation and admitted budget.
The owning backend supplies the native provider binding and applies the
returned request at its wall location after validating native ownership.
-}
withWslProviderWallSettlement ::
    ProviderStartProjectionAuthority ->
    Text ->
    ResourceBudget ->
    PreparedProviderWallCall scope planId budgetId Wsl2Provider capabilityId wallSpecId reservationId fence ->
    PreparedGate ->
    PreparedOperation scope planId providerId ProviderResource operationKey callDigest attempt journalVersion ->
    PreparedPreconditions scope planId providerId ProviderResource operationKey callDigest attempt journalVersion ->
    (CurrentUserWallRequest -> IO (Either HostWallError (AppliedWslConfigFile, Bool))) ->
    (forall epoch. LiveProviderWall scope planId Wsl2Provider wallSpecId epoch fence -> result) ->
    IO (Either ReconcileError result)
withWslProviderWallSettlement ProviderStartProjectionAuthority owner expectedBudget call gate operation preconditions apply consume =
    case request of
        Left err -> pure (Left err)
        Right wanted -> do
            observed <- apply wanted
            pure $ do
                (applied, alreadyExact) <- first wallFailure observed
                let epoch = Wall.persistedFenceValue (appliedWslConfigRecord applied)
                    observation = if alreadyExact then WallAlreadyExact epoch else WallApplied epoch
                join $
                    withProviderWallSettlementPermitFromObservation call gate operation preconditions observation $ \permit ->
                        settleProviderWallCall call permit consume
  where
    request = do
        validatePreparedProviderWallGate gate call
        expectedArgs <- first (wallFailure . HostWallUnsupported) (wsl2SizingArgsForBudget expectedBudget)
        unless (preparedProviderWallBudget call == expectedBudget && providerWallCallArgs call == expectedArgs) $
            Left
                ( Conflict
                    ( ConflictDetail
                        (preparedGateOperation gate)
                        "the complete WSL budget retained by the provider declaration"
                        "a different reserved WSL wall specification"
                        "reserve the wall from this provider's admitted resource envelope"
                    )
                )
        first wallFailure (wslProviderWallRequest owner expectedArgs)

wslProviderWallRequest :: Text -> [String] -> Either HostWallError CurrentUserWallRequest
wslProviderWallRequest owner args =
    mkCurrentUserWallRequest
        (Text.encodeUtf8 owner)
        "hostbootstrap/wsl-provider-wall/v1"
        "hostbootstrap/wsl-provider-wall/reservation/v1"
        "hostbootstrap/wsl-provider-wall/receipt/v1"
        (map ByteString.pack args)

-- | Apply the retained provider's exact wall under its prepared reachability call.
reacquireCurrentUserWslProviderWall ::
    ProviderStartProjectionAuthority ->
    Text ->
    ResourceBudget ->
    IO (Either ReconcileError Word64)
reacquireCurrentUserWslProviderWall authority owner budget =
    case first HostWallUnsupported (wsl2SizingArgsForBudget budget) >>= wslProviderWallRequest owner of
        Left failure -> pure (Left (wallFailure failure))
        Right request -> do
            applied <- applyCurrentUserGlobalWallObserved authority request
            pure (first wallFailure (Wall.persistedFenceValue . appliedWslConfigRecord . fst <$> applied))

{- | Re-enter the native provider owner's wall in a later invocation. The
durable record supplies the epoch only after verifying the whole request.
-}
restoreCurrentUserWslProviderWall ::
    ProviderStartProjectionAuthority ->
    Text ->
    ResourceBudget ->
    PreparedGate ->
    IO (Either ReconcileError ())
restoreCurrentUserWslProviderWall authority owner budget gate =
    fmap (either (Left . wallFailure) id) $
        withCurrentUserWall (fmap Right . restoreWslProviderWallAt authority owner budget gate)

restoreWslProviderWallAt ::
    ProviderStartProjectionAuthority ->
    Text ->
    ResourceBudget ->
    PreparedGate ->
    HostWallLocation ->
    IO (Either ReconcileError ())
restoreWslProviderWallAt ProviderStartProjectionAuthority owner budget gate location =
    fmap (first wallFailure) $
        case first HostWallUnsupported (wsl2SizingArgsForBudget budget) >>= wslProviderWallRequest owner of
            Left failure -> pure (Left failure)
            Right request -> do
                observed <- observeGlobalWallEpoch ownershipRowForHost location request
                let restore (WslGlobalWallLease epoch _) = restoreGlobalWallAtEpoch ownershipRowForHost location request epoch
                case observed of
                    Left failure -> pure (Left failure)
                    Right Nothing -> pure (Right ())
                    Right (Just epoch) -> restore (WslGlobalWallLease epoch (preparedGateFence gate))

wallFailure :: HostWallError -> ReconcileError
wallFailure reason = Failure (FailureDetail "settle WSL provider wall" (Text.pack (show reason)) DoNotRetry)

{- | Locate the one wall this user has, or refuse.

No caller input reaches either path: the target is the literal @.wslconfig@
beside the profile the environment names, and the state directory is its fixed
sibling.
-}
withCurrentUserWall ::
    (HostWallLocation -> IO (Either HostWallError result)) ->
    IO (Either HostWallError result)
withCurrentUserWall use
    | not windowsGlobalWallSupported =
        pure (Left (HostWallUnsupported "the WSL global wall requires Windows"))
    | otherwise = do
        profile <- lookupEnv "USERPROFILE"
        case profile of
            Nothing ->
                pure
                    ( Left
                        ( HostWallUnsupported
                            "USERPROFILE is not set, so this user has no .wslconfig target"
                        )
                    )
            Just home
                | null home || not (WindowsPath.isAbsolute home) ->
                    pure
                        ( Left
                            ( HostWallUnsupported
                                "USERPROFILE must be a non-empty absolute Windows path"
                            )
                        )
                | otherwise -> do
                    opened <-
                        openHostWallLocation
                            HostWallJournalFailure
                            (home </> ".wslconfig")
                            (home </> ".hostbootstrap" </> "global-wall")
                    case opened of
                        Left err -> pure (Left err)
                        Right location -> use location
