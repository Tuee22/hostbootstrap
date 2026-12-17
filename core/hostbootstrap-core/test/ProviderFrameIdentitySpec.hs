{-# LANGUAGE EmptyDataDecls #-}
{-# LANGUAGE OverloadedStrings #-}

-- | The carried provider openers' frame refusal, shared with its isolated mutation proof.
module ProviderFrameIdentitySpec (carriedOpenersCheckEveryCoordinate) where

import qualified Data.ByteString as ByteString
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Lifecycle.Dependency.Internal (
    PlanBinding (MintedPlanBinding),
    RuntimeDependencyPackage,
    mkProviderRuntimeDependencyPackage,
    mkProviderShareRuntimeDependencyPackage,
    runtimeDependencyPackageWire,
    withCarriedProviderRuntimeDependencyCoordinates,
    withCarriedProviderShareRuntimeDependencyCoordinates,
 )
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

data Scope
data Plan

{- | A package a producer sealed for one frame opens for that frame and for no other,
and every other coordinate and the exclusive expiry refuse by their own names.

The refusal is the literal text, written here independently of the opener, and the
sealed frame is read from the package's canonical bytes rather than through the
opener under test. The opener is therefore held to a frame the package demonstrably
was not sealed for: a carried provider package whose producer frame differs from the
declaring step's frame cannot open.
-}
carriedOpenersCheckEveryCoordinate :: TestTree
carriedOpenersCheckEveryCoordinate =
    testCase "carried openers check every coordinate and the exclusive expiry" $ do
        provider <- expectPackage providerPackage
        providerShare <- expectPackage providerSharePackage
        assertBool
            "the provider package is not sealed for the frame the table opens it for"
            (sealedFrameField `ByteString.isInfixOf` runtimeDependencyPackageWire provider)
        let table opener package route =
                do
                    opener "scope" "resource" "frame" 7 route 99 package (,) @?= Right ("origin", route)
                    opener "other" "resource" "frame" 7 route 99 package (,) @?= Left "runtime dependency scope mismatch"
                    opener "scope" "other" "frame" 7 route 99 package (,) @?= Left "runtime dependency resource mismatch"
                    opener "scope" "resource" "other" 7 route 99 package (,) @?= Left "runtime dependency frame mismatch"
                    opener "scope" "resource" "frame" 8 route 99 package (,) @?= Left "runtime dependency generation mismatch"
                    opener "scope" "resource" "frame" 7 "runtime://other/route" 99 package (,) @?= Left "runtime dependency route mismatch"
                    opener "scope" "resource" "frame" 7 route 100 package (,) @?= Left "runtime dependency package is expired"
        table withCarriedProviderRuntimeDependencyCoordinates provider providerRoute
        table withCarriedProviderShareRuntimeDependencyCoordinates providerShare providerShareRoute

{- | The resource, frame and backend origin fields exactly as the canonical package
bytes carry them, each prefixed with its length.
-}
sealedFrameField :: ByteString.ByteString
sealedFrameField = "8:resource5:frame6:origin"

-- | The binding every package here is minted from: one plan digest and scope commitment.
binding :: PlanBinding Scope Plan
binding = MintedPlanBinding "plan" "scope"

providerRoute, providerShareRoute :: Text
providerRoute = "runtime://provider/reprobe"
providerShareRoute = "runtime://provider-share/reprobe"

providerPackage, providerSharePackage :: Either Text (RuntimeDependencyPackage Scope Plan)
providerPackage =
    mkProviderRuntimeDependencyPackage binding "resource" "frame" "origin" 7 "journal" "receipt" providerRoute 100
providerSharePackage =
    mkProviderShareRuntimeDependencyPackage binding "resource" "frame" "origin" 7 "journal" "receipt" providerShareRoute 100

expectPackage :: Either Text package -> IO package
expectPackage = either (assertFailure . Text.unpack) pure
