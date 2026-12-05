{-# LANGUAGE EmptyDataDecls #-}
{-# LANGUAGE OverloadedStrings #-}

module LifecycleDependencySpec (tests) where

import qualified Data.ByteString.Char8 as ByteString
import Data.Either (isLeft)
import Data.List (isInfixOf, isPrefixOf)
import qualified Data.Text as Text
import Data.Word (Word64)
import Expect (expectRight)
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Lifecycle.Dependency.Internal
import HostBootstrap.Network.Port (Port, mkPort)
import qualified SourceGuard
import System.Directory (getCurrentDirectory)
import System.FilePath ((</>))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

data Scope
data Plan

tests :: TestTree
tests =
    testGroup
        "runtime dependency package"
        [ testCase "dependency probes retain a supplied kind and leave the compatibility bridge untagged" $ do
            let tagged = dependencyProbeWithKind ("provider" :: String) (pure (Right 17)) :: DependencyProbe String String () Scope Plan () ()
                untagged = dependencyProbe (pure (Right 19)) :: DependencyProbe String String () Scope Plan () ()
            dependencyProbeKind tagged @?= Just "provider"
            dependencyProbeKind untagged @?= Nothing
            case tagged of
                DependencyProbe _ run -> run >>= (@?= Right 17)
            case untagged of
                DependencyProbe _ run -> run >>= (@?= Right 19)
        , testCase "ordinary observation metadata opens only for the provider domain" $ do
            provider <- expectRight providerPackage
            providerShare <- expectRight providerSharePackage
            cluster <- expectRight clusterPackage
            providerRuntimeObservationMetadata provider @?= Just "receipt"
            providerRuntimeObservationMetadata providerShare @?= Nothing
            providerRuntimeObservationMetadata cluster @?= Nothing
            decoded <- expectRight (runtimeDependencyPackageFromWire (runtimeDependencyPackageWire provider))
            decoded @?= provider
            providerRuntimeObservationMetadata decoded @?= Just "receipt"
        , testCase "provider, provider-share, and cluster domains render separately and open exactly" $ do
            provider <- expectRight providerPackage
            providerShare <- expectRight providerSharePackage
            cluster <- expectRight clusterPackage
            assertBool "domains rendered identically" (length (unique [renderRuntimeDependencyPackage provider, renderRuntimeDependencyPackage providerShare, renderRuntimeDependencyPackage cluster]) == 3)
            withProviderRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" providerRoute 99 provider id
                @?= Right providerRoute
            withClusterRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" clusterRoute 99 cluster id
                @?= Right clusterRoute
            assertBool
                "a cluster package opened through the provider domain"
                (isLeft (withProviderRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" clusterRoute 99 cluster id))
            withCarriedProviderShareRuntimeDependencyCoordinates "scope" "resource" "frame" 7 providerShareRoute 99 providerShare (\origin route -> (origin, route))
                @?= Right ("origin", providerShareRoute)
            assertBool
                "a provider package opened through the provider-share domain"
                (isLeft (withCarriedProviderShareRuntimeDependencyCoordinates "scope" "resource" "frame" 7 providerShareRoute 99 provider (\_ _ -> ())))
            bundle <- expectRight (runtimeDependencyPackageBundleWire [provider, providerShare])
            decodedBundle <- expectRight (runtimeDependencyPackagesFromBundleWire bundle)
            map renderRuntimeDependencyPackage decodedBundle @?= map renderRuntimeDependencyPackage [provider, providerShare]
            assertBool "a duplicate package key entered a bundle" (isLeft (runtimeDependencyPackageBundleWire [provider, provider]))
            request <- expectRight (runtimeDependencyProbeRequest provider "nonce-1")
            withRuntimeDependencyProbeRequest provider request id @?= Right "nonce-1"
            let response = renderRuntimeDependencyProbeResponse provider "nonce-1" 7
            verifyRuntimeDependencyProbeResponse provider "nonce-1" response @?= Right 7
            assertBool "another nonce accepted the response" (isLeft (verifyRuntimeDependencyProbeResponse provider "nonce-2" response))
            assertBool "another commitment accepted the response" (isLeft (verifyRuntimeDependencyProbeResponse cluster "nonce-1" response))
            assertBool "a malformed request was accepted" (isLeft (withRuntimeDependencyProbeRequest provider (ByteString.pack "3:bad") id))
        , testCase "provider package and probe outcomes have canonical golden bytes" $ do
            package <- expectRight providerPackage
            let packageGolden = ByteString.pack "35:hostbootstrap/runtime-dependency/v18:provider4:plan5:scope8:resource5:frame6:origin1:77:journal7:receipt26:runtime://provider/reprobe3:100"
                requestGolden = ByteString.pack "41:hostbootstrap/runtime-dependency-probe/v1141:35:hostbootstrap/runtime-dependency/v18:provider4:plan5:scope8:resource5:frame6:origin1:77:journal7:receipt26:runtime://provider/reprobe3:1007:nonce-1"
                responseGolden = ByteString.pack "50:hostbootstrap/runtime-dependency-probe-response/v1141:35:hostbootstrap/runtime-dependency/v18:provider4:plan5:scope8:resource5:frame6:origin1:77:journal7:receipt26:runtime://provider/reprobe3:1007:nonce-11:7"
                refusalGolden = ByteString.pack "49:hostbootstrap/runtime-dependency-probe-refused/v1141:35:hostbootstrap/runtime-dependency/v18:provider4:plan5:scope8:resource5:frame6:origin1:77:journal7:receipt26:runtime://provider/reprobe3:1007:nonce-111:unavailable"
            runtimeDependencyPackageWire package @?= packageGolden
            decoded <- expectRight (runtimeDependencyPackageFromWire packageGolden)
            renderRuntimeDependencyPackage decoded @?= renderRuntimeDependencyPackage package
            request <- expectRight (runtimeDependencyProbeRequest package "nonce-1")
            request @?= requestGolden
            renderRuntimeDependencyProbeResponse package "nonce-1" 7 @?= responseGolden
            refusal <- expectRight (renderRuntimeDependencyProbeRefusal package "nonce-1" "unavailable")
            refusal @?= refusalGolden
            verifyRuntimeDependencyProbeOutcome package "nonce-1" responseGolden @?= Right (Right 7)
            verifyRuntimeDependencyProbeOutcome package "nonce-1" refusalGolden @?= Right (Left "unavailable")
        , testCase "package and probe decoders refuse noncanonical, substituted, and oversized bytes" $ do
            package <- expectRight providerPackage
            cluster <- expectRight clusterPackage
            let wire = runtimeDependencyPackageWire package
            mapM_
                (assertBool "a malformed package was accepted" . isLeft . runtimeDependencyPackageFromWire)
                [ wire <> "0:"
                , ByteString.pack "035:" <> ByteString.drop 3 wire
                , ByteString.replicate (64 * 1024 + 1) 'x'
                ]
            request <- expectRight (runtimeDependencyProbeRequest package "nonce-1")
            assertBool "a changed package accepted the request" (isLeft (withRuntimeDependencyProbeRequest cluster request id))
            refusal <- expectRight (renderRuntimeDependencyProbeRefusal package "nonce-1" "unavailable")
            assertBool "a replayed nonce accepted the refusal" (isLeft (verifyRuntimeDependencyProbeOutcome package "nonce-2" refusal))
            assertBool "an empty refusal was encoded" (isLeft (renderRuntimeDependencyProbeRefusal package "nonce-1" ""))
            assertBool "an oversized nonce was encoded" (isLeft (runtimeDependencyProbeRequest package (Text.replicate 129 "n")))
        , testCase "bundle and package decoders name each canonical refusal" $ do
            package <- expectRight providerPackage
            let frame :: String -> String
                frame value = show (length value) ++ ":" ++ value
                framed = ByteString.pack . concatMap frame
                bundleDomain = "hostbootstrap/runtime-dependency-bundle/v1"
                packageText = ByteString.unpack (runtimeDependencyPackageWire package)
                refusedWith wire reason decode =
                    case decode wire of
                        Left message ->
                            assertBool ("expected " ++ reason ++ ", got " ++ Text.unpack message) (reason `isInfixOf` Text.unpack message)
                        Right _ -> assertFailure ("accepted a refused wire: " ++ reason)
                bundleOf = runtimeDependencyPackagesFromBundleWire :: ByteString.ByteString -> Either Text.Text [RuntimeDependencyPackage Scope Plan]
                packageOf = runtimeDependencyPackageFromWire :: ByteString.ByteString -> Either Text.Text (RuntimeDependencyPackage Scope Plan)
                twelve version domain =
                    framed [version, domain, "plan", "scope", "resource", "frame", "origin", "7", "journal", "receipt", "runtime://provider/reprobe", "100"]
            refusedWith (framed [bundleDomain]) "runtime dependency package bundle is empty" bundleOf
            refusedWith (framed (bundleDomain : replicate 17 "x")) "runtime dependency package bundle has too many packages" bundleOf
            refusedWith (framed ["hostbootstrap/runtime-dependency-bundle/v2", packageText]) "runtime dependency package bundle domain mismatch" bundleOf
            refusedWith
                (ByteString.pack "0" <> framed [bundleDomain, packageText])
                "runtime dependency package bundle is not canonical"
                bundleOf
            refusedWith
                (framed [bundleDomain, replicate (512 * 1024 + 1) 'x'])
                "runtime dependency package bundle exceeds its canonical bound"
                bundleOf
            refusedWith (twelve "hostbootstrap/runtime-dependency/v2" "provider") "runtime dependency package version mismatch" packageOf
            refusedWith (twelve "hostbootstrap/runtime-dependency/v1" "other") "runtime dependency package domain is unknown" packageOf
            refusedWith (framed [replicate (64 * 1024 + 1) 'x']) "runtime dependency package exceeds its canonical bound" packageOf
            refusedWith (ByteString.pack "abc") "frame lacks a delimiter" packageOf
            refusedWith (ByteString.pack "35:short") "frame is truncated" packageOf
            refusedWith (ByteString.pack "1:\255") "field is not UTF-8" packageOf
            assertBool "an empty bundle was encoded" (isLeft (runtimeDependencyPackageBundleWire ([] :: [RuntimeDependencyPackage Scope Plan])))
            assertBool "a bundle with too many packages was encoded" (isLeft (runtimeDependencyPackageBundleWire (replicate 17 package)))
            other <- expectRight clusterPackage
            let commitmentOf = Text.unpack . runtimeDependencyPackageCommitment
                chartResponse = framed ["hostbootstrap/runtime-dependency-chart-response/v1", commitmentOf package, "call-1", "created"]
                chartResponseOf = verifyRuntimeDependencyChartResponse package "call-1"
                chartRequestFields domain commitment = framed [domain, commitment, "call-1", "artifact", "release", "ns", "image", "deployment", "", "values"]
                chartRequestOf raw = withRuntimeDependencyChartRequest package raw (\_ _ _ _ _ _ _ _ -> ())
            rendered <- expectRight (renderRuntimeDependencyChartResponse package "call-1" "created")
            rendered @?= chartResponse
            verifyRuntimeDependencyChartResponse package "call-1" rendered @?= Right "created"
            refusedWith rendered "runtime dependency chart response call digest mismatch" (verifyRuntimeDependencyChartResponse package "call-2")
            refusedWith rendered "runtime dependency chart response commitment mismatch" (verifyRuntimeDependencyChartResponse other "call-1")
            refusedWith (framed ["hostbootstrap/runtime-dependency-chart-response/v1", commitmentOf package, "call-1", "deleted"]) "runtime dependency chart response outcome is not closed" chartResponseOf
            refusedWith (ByteString.pack "0" <> rendered) "runtime dependency chart response is not canonical" chartResponseOf
            refusedWith (framed ["hostbootstrap/runtime-dependency-chart-response/v1", commitmentOf package, "call-1"]) "runtime dependency chart response field count differs" chartResponseOf
            refusedWith (framed ["hostbootstrap/runtime-dependency-chart-response/v2", commitmentOf package, "call-1", "created"]) "runtime dependency chart response domain mismatch" chartResponseOf
            refusedWith (chartRequestFields "hostbootstrap/runtime-dependency-chart/v1" (commitmentOf package)) "runtime dependency chart request domain mismatch" chartRequestOf
            refusedWith (chartRequestFields "hostbootstrap/runtime-dependency-chart/v2" (commitmentOf other)) "runtime dependency chart request commitment mismatch" chartRequestOf
            refusedWith (framed [replicate (256 * 1024 + 1) 'x']) "runtime dependency chart request exceeds its canonical bound" (\raw -> withRuntimeDependencyChartRequest package raw (\_ _ _ _ _ _ _ _ -> ()))
        , testCase "carried openers check every coordinate and the exclusive expiry" $ do
            provider <- expectRight providerPackage
            providerShare <- expectRight providerSharePackage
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
        , testCase "every commitment and the exclusive expiry are checked before opening" $ do
            package <- expectRight providerPackage
            let opens plan scope resource frame origin generation journal receipt route now =
                    withProviderRuntimeDependencyPackage plan scope resource frame origin generation journal receipt route now package id
            mapM_
                (assertBool "a mismatched dependency coordinate opened" . isLeft)
                [ opens "wrong" "scope" "resource" "frame" "origin" 7 "journal" "receipt" providerRoute 99
                , opens "plan" "wrong" "resource" "frame" "origin" 7 "journal" "receipt" providerRoute 99
                , opens "plan" "scope" "wrong" "frame" "origin" 7 "journal" "receipt" providerRoute 99
                , opens "plan" "scope" "resource" "wrong" "origin" 7 "journal" "receipt" providerRoute 99
                , opens "plan" "scope" "resource" "frame" "wrong" 7 "journal" "receipt" providerRoute 99
                , opens "plan" "scope" "resource" "frame" "origin" 8 "journal" "receipt" providerRoute 99
                , opens "plan" "scope" "resource" "frame" "origin" 7 "wrong" "receipt" providerRoute 99
                , opens "plan" "scope" "resource" "frame" "origin" 7 "journal" "wrong" providerRoute 99
                , opens "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" "runtime://provider/wrong" 99
                , opens "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" providerRoute 100
                ]
        , testCase "cluster successor coordinates check domain, identity, generation, route, and expiry" $ do
            package <- expectRight clusterPackage
            let opens plan scope resource frame origin generation route now =
                    withClusterRuntimeDependencyCoordinates plan scope resource frame origin generation route now package id
            opens "plan" "scope" "resource" "frame" "origin" 7 clusterRoute 99 @?= Right clusterRoute
            mapM_
                (assertBool "a mismatched cluster coordinate opened" . isLeft)
                [ opens "wrong" "scope" "resource" "frame" "origin" 7 clusterRoute 99
                , opens "plan" "wrong" "resource" "frame" "origin" 7 clusterRoute 99
                , opens "plan" "scope" "wrong" "frame" "origin" 7 clusterRoute 99
                , opens "plan" "scope" "resource" "wrong" "origin" 7 clusterRoute 99
                , opens "plan" "scope" "resource" "frame" "wrong" 7 clusterRoute 99
                , opens "plan" "scope" "resource" "frame" "origin" 8 clusterRoute 99
                , opens "plan" "scope" "resource" "frame" "origin" 7 "runtime://cluster/wrong" 99
                , opens "plan" "scope" "resource" "frame" "origin" 7 clusterRoute 100
                ]
        , testCase "cluster exposure responses bind nonce, package, service, relay, and generation" $ do
            package <- expectRight clusterPackage
            request <- expectRight (runtimeDependencyExposureRequest package "exposure-nonce")
            withRuntimeDependencyExposureRequest package request id @?= Right "exposure-nonce"
            let mappings = [("registry", "127.0.0.1", admittedPort 41001, "demo-control-plane", admittedPort 30500, "relay-id", 7, "operation-id")]
            response <- expectRight (renderRuntimeDependencyExposureResponse package "exposure-nonce" mappings)
            verifyRuntimeDependencyExposureResponse package "exposure-nonce" response @?= Right mappings
            assertBool "another nonce accepted exposure authority" (isLeft (verifyRuntimeDependencyExposureResponse package "other" response))
            provider <- expectRight providerPackage
            assertBool "another package accepted exposure authority" (isLeft (verifyRuntimeDependencyExposureResponse provider "exposure-nonce" response))
            assertBool
                "a duplicated service was encoded"
                (isLeft (renderRuntimeDependencyExposureResponse package "exposure-nonce" (mappings <> mappings)))
            assertBool
                "a wildcard address was encoded"
                (isLeft (renderRuntimeDependencyExposureResponse package "exposure-nonce" [("registry", "0.0.0.0", admittedPort 41001, "demo-control-plane", admittedPort 30500, "relay-id", 7, "operation-id")]))
        , testCase "chart requests admit bounded document values and refuse oversized fields and frames" $ do
            package <- expectRight clusterPackage
            let valuesAtBound = Text.replicate (64 * 1024) "v"
                revision = Text.replicate 64 "a"
                open request = withRuntimeDependencyChartRequest package request (,,,,,,,)
            request <- expectRight (runtimeDependencyChartRequest package "call" "chart" "release" "namespace" "image" "deployment" revision valuesAtBound)
            open request @?= Right ("call", "chart", "release", "namespace", "image", "deployment", revision, valuesAtBound)
            assertBool
                "oversized chart values were encoded"
                (isLeft (runtimeDependencyChartRequest package "call" "chart" "release" "namespace" "image" "deployment" revision (valuesAtBound <> "v")))
            assertBool
                "an oversized chart coordinate was encoded"
                (isLeft (runtimeDependencyChartRequest package (Text.replicate 4097 "c") "chart" "release" "namespace" "image" "deployment" revision "values"))
            assertBool
                "an oversized chart frame reached field parsing"
                (isLeft (open (ByteString.replicate (256 * 1024 + 1) 'x')))
        , testCase "construction refuses malformed domains, generations, expiry, and routes" $ do
            assertBool "zero generation was accepted" (isLeft (mkProvider 0 providerRoute 100))
            assertBool "zero expiry was accepted" (isLeft (mkProvider 7 providerRoute 0))
            assertBool "wrong-domain route was accepted" (isLeft (mkProvider 7 clusterRoute 100))
            assertBool
                "oversized route was accepted"
                (isLeft (mkProvider 7 ("runtime://provider/" <> Text.replicate 600 "x") 100))
        , testCase "each domain's coordinate check is an application of one implementation" $ do
            cwd <- getCurrentDirectory
            root <- findRepoRoot cwd >>= maybe (assertFailure "repository root not found") pure
            let packageRoot = root </> "core" </> "hostbootstrap-core"
            description <- SourceGuard.readPackageDescription
            dependencyPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Dependency.Internal"
            dependencySource <- readFile dependencyPath
            -- Each implementation is named at its signature, its definition, and
            -- once per domain that opens through it. A requirement added to one
            -- of them therefore reaches every domain rather than one of a pair.
            SourceGuard.countHaskellIdentifier "openCoordinates" dependencySource @?= 4
            SourceGuard.countHaskellIdentifier "openCarriedCoordinates" dependencySource @?= 4
        , testCase "the leaf is acyclic and execution owns distinct canonical and live registry fields" $ do
            cwd <- getCurrentDirectory
            root <- findRepoRoot cwd >>= maybe (assertFailure "repository root not found") pure
            let packageRoot = root </> "core" </> "hostbootstrap-core"
            description <- SourceGuard.readPackageDescription
            dependencyPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Dependency.Internal"
            executionPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Execution.Internal"
            handoffPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Handoff"
            dependencySource <- readFile dependencyPath
            executionSource <- readFile executionPath
            handoffSource <- readFile handoffPath
            corePath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Execution.Core"
            coreSource <- readFile corePath
            let packageDeclaration =
                    unlines
                        ( takeWhile
                            (not . isPrefixOf "type role RuntimeDependencyPackage")
                            (dropWhile (not . isPrefixOf "data RuntimeDependencyPackage") (lines dependencySource))
                        )
                providerWireSection =
                    unlines
                        ( takeWhile
                            (not . isPrefixOf "withAuthenticatedProviderDependencyProbeRequest ::")
                            (dropWhile (not . isPrefixOf "providerDependencyPackageFields ::") (lines handoffSource))
                        )
                runtimeDeclaration =
                    unlines
                        ( takeWhile
                            (not . isPrefixOf "type role StepRuntimeCore")
                            (dropWhile (not . isPrefixOf "data StepRuntimeCore") (lines coreSource))
                        )
            mapM_
                (\forbidden -> assertBool ("canonical package retains forbidden witness " ++ forbidden) (not (forbidden `isInfixOf` packageDeclaration)))
                [ "ManagedProviderHandle"
                , "ManagedProviderShareHandle"
                , "RunningProviderDependency"
                , "ClusterReadiness"
                , "PreparedGate"
                ]
            mapM_
                (\forbidden -> assertBool ("dependency leaf imports " ++ forbidden) (not (("import " ++ forbidden) `isInfixOf` dependencySource)))
                [ "HostBootstrap.Reconcile"
                , "HostBootstrap.ProjectPlan"
                , "HostBootstrap.Substrate.Provider"
                , "HostBootstrap.Cluster.Reconcile"
                , "HostBootstrap.Lifecycle.Execution.Internal"
                ]
            assertBool "runtime dependency indices are not nominal" ("type role RuntimeDependencyPackage nominal nominal" `isInfixOf` dependencySource)
            assertBool "canonical and live registries are not distinct tuple fields" ("packages, services" `Text.isInfixOf` Text.pack executionSource)
            assertBool "a live service does not check exact canonical membership before running" ("if package `notElem` canonical then pure (Left" `Text.isInfixOf` Text.unwords (Text.words (Text.pack executionSource)))
            SourceGuard.haskellTokens runtimeDeclaration
                @?= SourceGuard.haskellTokens
                    "data StepRuntimeCore scope planId gate dependencyPayload = StepRuntimeCore (IORef (Maybe gate)) (IORef [gate]) (IORef [gate]) (ResourceCarrierCore scope planId dependencyPayload)"
            SourceGuard.countHaskellTokenSequence
                (SourceGuard.haskellTokens "type StepRuntime scope planId = StepRuntimeCore scope planId PreparedGate (RuntimeDependencyPackage scope planId)")
                executionSource
                @?= 1
            mapM_
                (\forbidden -> assertBool ("provider wire serializes forbidden authority " ++ forbidden) (not (forbidden `isInfixOf` providerWireSection)))
                [ "ManagedProviderHandle"
                , "ManagedProviderShareHandle"
                , "RunningProviderDependency"
                , "ClusterReadiness"
                , "OwnershipReceipt"
                , "PreparedGate"
                , "IO ("
                , "service"
                , "closure"
                , "command"
                , "secret"
                ]
        ]

providerRoute, providerShareRoute, clusterRoute :: Text.Text
providerRoute = "runtime://provider/reprobe"
providerShareRoute = "runtime://provider-share/reprobe"
clusterRoute = "runtime://cluster/reprobe"

providerPackage :: Either Text.Text (RuntimeDependencyPackage Scope Plan)
providerPackage = mkProvider 7 providerRoute 100

-- | A fixture port, admitted through the sole producer rather than assumed.
admittedPort :: Int -> Port
admittedPort number =
    maybe (error ("the fixture named an inadmissible port: " ++ show number)) id (mkPort number)

clusterPackage :: Either Text.Text (RuntimeDependencyPackage Scope Plan)
clusterPackage =
    mkClusterRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" clusterRoute 100

providerSharePackage :: Either Text.Text (RuntimeDependencyPackage Scope Plan)
providerSharePackage =
    mkProviderShareRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" providerShareRoute 100

mkProvider :: Word64 -> Text.Text -> Word64 -> Either Text.Text (RuntimeDependencyPackage Scope Plan)
mkProvider generation route expiry =
    mkProviderRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" generation "journal" "receipt" route expiry

unique :: (Eq value) => [value] -> [value]
unique [] = []
unique (value : rest) = value : unique (filter (/= value) rest)
