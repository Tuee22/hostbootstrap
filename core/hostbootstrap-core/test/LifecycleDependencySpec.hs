{-# LANGUAGE EmptyDataDecls #-}
{-# LANGUAGE OverloadedStrings #-}

module LifecycleDependencySpec (tests) where

import qualified Data.ByteString.Char8 as ByteString
import Data.Either (isLeft)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.List (isInfixOf, isPrefixOf)
import qualified Data.Text as Text
import Data.Word (Word64)
import Expect (expectRight)
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Lifecycle.Dependency.Internal
import HostBootstrap.Lifecycle.Execution.Core (newResourceCarrierCore, newStepRuntimeCore)
import HostBootstrap.Network.Port (Port, mkPort)
import qualified SourceGuard
import System.Directory (getCurrentDirectory)
import System.FilePath ((</>))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import qualified TestDependency
import TestExecutionInternal (
    StepRuntime,
    invokeStepRuntimeDependencyService,
    registerStepRuntimeDependencyPackage,
    replaceStepRuntimeDependencyService,
 )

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
            carriedRuntimeDependencyPackageWire decoded @?= runtimeDependencyPackageWire provider
            rebound <- expectRight (rebindCarriedRuntimeDependencyPackage testBinding decoded)
            rebound @?= provider
            providerRuntimeObservationMetadata rebound @?= Just "receipt"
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
            map carriedRuntimeDependencyPackageWire decodedBundle @?= map runtimeDependencyPackageWire [provider, providerShare]
            carriedRuntimeDependencyPackageBundleWire decodedBundle @?= Right bundle
            assertBool "a duplicate package key entered a bundle" (isLeft (runtimeDependencyPackageBundleWire [provider, provider]))
            request <- expectRight (runtimeDependencyProbeRequest provider "nonce-1")
            withRuntimeDependencyProbeRequest provider request id @?= Right "nonce-1"
            response <- expectRight (renderRuntimeDependencyProbeResponse provider "nonce-1" 7)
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
            carriedRuntimeDependencyPackageWire decoded @?= runtimeDependencyPackageWire package
            request <- expectRight (runtimeDependencyProbeRequest package "nonce-1")
            request @?= requestGolden
            renderRuntimeDependencyProbeResponse package "nonce-1" 7 @?= Right responseGolden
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
                bundleOf = runtimeDependencyPackagesFromBundleWire :: ByteString.ByteString -> Either Text.Text [CarriedRuntimeDependencyPackage]
                packageOf = runtimeDependencyPackageFromWire :: ByteString.ByteString -> Either Text.Text CarriedRuntimeDependencyPackage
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
                chartResponseOf = verifyRuntimeDependencyChartResponse package (ChartCallDigest "call-1")
                chartRequestFields domain commitment = framed [domain, commitment, "call-1", "artifact", "release", "ns", "image", "deployment", "", "values"]
                chartRequestOf raw = withRuntimeDependencyChartRequest package raw (const ())
            rendered <- expectRight (renderRuntimeDependencyChartResponse package (ChartCallDigest "call-1") "created")
            rendered @?= chartResponse
            verifyRuntimeDependencyChartResponse package (ChartCallDigest "call-1") rendered @?= Right "created"
            refusedWith rendered "runtime dependency chart response call digest mismatch" (verifyRuntimeDependencyChartResponse package (ChartCallDigest "call-2"))
            refusedWith rendered "runtime dependency chart response commitment mismatch" (verifyRuntimeDependencyChartResponse other (ChartCallDigest "call-1"))
            refusedWith (framed ["hostbootstrap/runtime-dependency-chart-response/v1", commitmentOf package, "call-1", "deleted"]) "runtime dependency chart response outcome is not closed" chartResponseOf
            refusedWith (ByteString.pack "0" <> rendered) "runtime dependency chart response is not canonical" chartResponseOf
            refusedWith (framed ["hostbootstrap/runtime-dependency-chart-response/v1", commitmentOf package, "call-1"]) "runtime dependency chart response field count differs" chartResponseOf
            refusedWith (framed ["hostbootstrap/runtime-dependency-chart-response/v2", commitmentOf package, "call-1", "created"]) "runtime dependency chart response domain mismatch" chartResponseOf
            refusedWith (chartRequestFields "hostbootstrap/runtime-dependency-chart/v1" (commitmentOf package)) "runtime dependency chart request domain mismatch" chartRequestOf
            refusedWith (chartRequestFields "hostbootstrap/runtime-dependency-chart/v2" (commitmentOf other)) "runtime dependency chart request commitment mismatch" chartRequestOf
            refusedWith (framed [replicate (256 * 1024 + 1) 'x']) "runtime dependency chart request exceeds its canonical bound" (\raw -> withRuntimeDependencyChartRequest package raw (const ()))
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
            provider <- expectRight providerPackage
            withClusterRuntimeDependencyCoordinates "plan" "scope" "resource" "frame" "origin" 7 providerRoute 99 provider id
                @?= Left "runtime dependency domain mismatch"
            withProviderRuntimeDependencyCoordinates "plan" "scope" "resource" "frame" "origin" 7 clusterRoute 99 package id
                @?= Left "runtime dependency domain mismatch"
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
        , testCase "exposure requests refuse another domain and another package commitment" $ do
            package <- expectRight clusterPackage
            provider <- expectRight providerPackage
            probe <- expectRight (runtimeDependencyProbeRequest package "exposure-nonce")
            withRuntimeDependencyExposureRequest package probe id
                @?= Left "runtime dependency exposure request domain mismatch"
            other <- expectRight (runtimeDependencyExposureRequest provider "exposure-nonce")
            withRuntimeDependencyExposureRequest package other id
                @?= Left "runtime dependency exposure request commitment mismatch"
        , testCase "probe and exposure response renderers refuse what their verifiers refuse" $ do
            package <- expectRight clusterPackage
            renderRuntimeDependencyProbeResponse package "nonce-1" 0
                @?= Left "runtime dependency probe generation is not positive"
            assertBool "an empty nonce was rendered" (isLeft (renderRuntimeDependencyProbeResponse package "" 7))
            assertBool
                "an oversized nonce was rendered"
                (isLeft (renderRuntimeDependencyProbeResponse package (Text.replicate 129 "n") 7))
            let service index = Text.pack ("service-" <> show (index :: Int))
                heavy index = (service index, "127.0.0.1", admittedPort 41001, Text.replicate 4096 "t", admittedPort 30500, Text.replicate 4096 "r", 7, Text.replicate 4096 "o")
                atBound = [heavy index | index <- [1 .. 9]]
                overBound = [heavy index | index <- [1 .. 11]]
            assertBool "an exposure set within the bound was refused" (either (const False) (const True) (renderRuntimeDependencyExposureResponse package "exposure-nonce" atBound))
            renderRuntimeDependencyExposureResponse package "exposure-nonce" overBound
                @?= Left "runtime dependency exposure response exceeds its canonical bound"
        , testCase "chart requests admit bounded document values and refuse oversized fields and frames" $ do
            package <- expectRight clusterPackage
            let valuesAtBound = Text.replicate (64 * 1024) "v"
                revision = Text.replicate 64 "a"
                chartRequest call = ChartRequest (ChartCallDigest call) (ChartArtifactDigest "chart") (ChartRelease "release") (ChartNamespace "namespace") (ImageIdentity "image") "deployment" revision
                open request = withRuntimeDependencyChartRequest package request id
            request <- expectRight (runtimeDependencyChartRequest package (chartRequest "call" valuesAtBound))
            open request @?= Right (chartRequest "call" valuesAtBound)
            assertBool
                "oversized chart values were encoded"
                (isLeft (runtimeDependencyChartRequest package (chartRequest "call" (valuesAtBound <> "v"))))
            assertBool
                "an oversized chart coordinate was encoded"
                (isLeft (runtimeDependencyChartRequest package (chartRequest (Text.replicate 4097 "c") "values")))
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
        , testCase "a live service for an unregistered package is refused and the probe never reaches a closure" $ do
            package <- expectRight executionProviderPackage
            runtime <- newRuntime
            calls <- newIORef (0 :: Int)
            replaceStepRuntimeDependencyService runtime package (countingService calls)
                >>= (@?= Left "runtime dependency live service has no exact canonical package")
            invokeStepRuntimeDependencyService runtime package "request"
                >>= (@?= Left "runtime dependency probe has no exact canonical package")
            readIORef calls >>= (@?= 0)
        , testCase "a registered package without an installed service reports the absent service" $ do
            package <- expectRight executionProviderPackage
            runtime <- newRuntime
            registerStepRuntimeDependencyPackage runtime package >>= (@?= Right ())
            invokeStepRuntimeDependencyService runtime package "request"
                >>= (@?= Left "runtime dependency live service is absent")
        , testCase "one live route is bound to one registered package and the first closure survives a second install" $ do
            first <- expectRight executionProviderPackage
            second <- expectRight (mkExecutionProvider "other-resource" 7)
            runtime <- newRuntime
            firstCalls <- newIORef (0 :: Int)
            secondCalls <- newIORef (0 :: Int)
            registerStepRuntimeDependencyPackage runtime first >>= (@?= Right ())
            registerStepRuntimeDependencyPackage runtime second >>= (@?= Right ())
            replaceStepRuntimeDependencyService runtime first (countingService firstCalls) >>= (@?= Right ())
            replaceStepRuntimeDependencyService runtime second (countingService secondCalls)
                >>= (@?= Left "runtime dependency live route is bound to another package")
            invokeStepRuntimeDependencyService runtime first "request" >>= (@?= Right "response")
            readIORef firstCalls >>= (@?= 1)
            readIORef secondCalls >>= (@?= 0)
            invokeStepRuntimeDependencyService runtime second "request"
                >>= (@?= Left "runtime dependency live commitment mismatch")
            replaceStepRuntimeDependencyService runtime first (countingService firstCalls) >>= (@?= Right ())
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
            -- openPackage applies openCoordinates once, so that opener's count is one higher.
            SourceGuard.countHaskellIdentifier "openCoordinates" dependencySource @?= 5
            SourceGuard.countHaskellIdentifier "openCarriedCoordinates" dependencySource @?= 4
            SourceGuard.countHaskellIdentifier "openPackage" dependencySource @?= 4
            packageBody <- either assertFailure pure (SourceGuard.haskellDefinitionTokens "openPackage" dependencySource)
            assertBool "openPackage restates the coordinate checks instead of calling openCoordinates" ("openCoordinates" `elem` packageBody)
            assertBool "openPackage restates the domain check" ("domainOf" `notElem` packageBody)
        , testCase "a decoded package is rebound only under the binding of its own plan and scope" $ do
            provider <- expectRight providerPackage
            cluster <- expectRight clusterPackage
            decoded <- expectRight (runtimeDependencyPackageFromWire (runtimeDependencyPackageWire provider))
            decodedCluster <- expectRight (runtimeDependencyPackageFromWire (runtimeDependencyPackageWire cluster))
            rebindCarriedRuntimeDependencyPackage testBinding decoded @?= Right provider
            rebindCarriedRuntimeDependencyPackage testBinding decodedCluster @?= Right cluster
            rebindCarriedRuntimeDependencyPackage (MintedPlanBinding "plan-other" "scope" :: PlanBinding Scope Plan) decoded
                @?= Left "runtime dependency plan mismatch"
            rebindCarriedRuntimeDependencyPackage (MintedPlanBinding "plan" "scope-other" :: PlanBinding Scope Plan) decoded
                @?= Left "runtime dependency scope mismatch"
            rebindCarriedRuntimeDependencyPackage (MintedPlanBinding "plan-other" "scope-other" :: PlanBinding Scope Plan) decoded
                @?= Left "runtime dependency plan mismatch"
            -- The rebound package opens exactly as the minted one does; the carried view has no opener.
            rebound <- expectRight (rebindCarriedRuntimeDependencyPackage testBinding decoded)
            withProviderRuntimeDependencyPackage "plan" "scope" "resource" "frame" "origin" 7 "journal" "receipt" providerRoute 99 rebound id
                @?= Right providerRoute
            carriedRuntimeDependencyPackageDomain decoded @?= "provider"
            carriedRuntimeDependencyPackageFrame decoded @?= "frame"
            carriedRuntimeDependencyPackagePlan decoded @?= "plan"
            carriedRuntimeDependencyPackageScope decoded @?= "scope"
            carriedRuntimeDependencyPackageResource decoded @?= "resource"
        , testCase "only the execution kernel names the plan binding constructor" $ do
            cwd <- getCurrentDirectory
            root <- findRepoRoot cwd >>= maybe (assertFailure "repository root not found") pure
            let packageRoot = root </> "core" </> "hostbootstrap-core"
            description <- SourceGuard.readPackageDescription
            library <- SourceGuard.readLibrarySources packageRoot description
            demo <- SourceGuard.readHaskellSources (root </> "demo" </> "src")
            let constructor = "MintedPlanBinding"
                owners = ["HostBootstrap.Lifecycle.Dependency.Internal", "HostBootstrap.Lifecycle.Execution.Internal"]
                namers =
                    [name | (name, _, source) <- library, SourceGuard.countHaskellIdentifier constructor source > 0]
                        <> [path | (path, source) <- demo, SourceGuard.countHaskellIdentifier constructor source > 0]
            assertBool "the library enumeration is empty, so the guard proves nothing" (length library > 10)
            assertBool "the demo enumeration is empty, so the guard proves nothing" (not (null demo))
            namers @?= owners
            case [source | (name, _, source) <- library, name == "HostBootstrap.Lifecycle.Execution.Internal"] of
                [executionSource] -> SourceGuard.countHaskellIdentifier constructor executionSource @?= 3
                _ -> assertFailure "the execution kernel source was not enumerated once"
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
            -- An empty slice would satisfy every absence check below, so each must hold its anchor first.
            assertBool "the package declaration slice lost its constructor" ("ClusterRuntimeDependencyPackage" `isInfixOf` packageDeclaration)
            assertBool "the provider wire slice lost its field projection" ("Dependency.carriedRuntimeDependencyPackageWire" `isInfixOf` providerWireSection)
            mapM_
                (\forbidden -> assertBool ("canonical package retains forbidden witness " ++ forbidden) (not (forbidden `isInfixOf` packageDeclaration)))
                [ "ManagedProviderHandle"
                , "ManagedProviderShareHandle"
                , "RunningProviderDependency"
                , "ClusterReadiness"
                , "PreparedGate"
                ]
            -- Compare the parsed import set, so a qualified import is caught as well.
            let leafImports = SourceGuard.haskellImports dependencySource
            mapM_
                (\forbidden -> assertBool ("dependency leaf imports " ++ forbidden) (forbidden `notElem` leafImports))
                [ "HostBootstrap.Reconcile"
                , "HostBootstrap.ProjectPlan"
                , "HostBootstrap.Substrate.Provider"
                , "HostBootstrap.Cluster.Reconcile"
                , "HostBootstrap.Lifecycle.Execution.Internal"
                ]
            assertBool "the dependency leaf's import set is empty, so the guard proves nothing" (not (null leafImports))
            assertBool "runtime dependency indices are not nominal" ("type role RuntimeDependencyPackage nominal nominal" `isInfixOf` dependencySource)
            assertBool "canonical and live registries are not distinct tuple fields" ("packages, services" `Text.isInfixOf` Text.pack executionSource)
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

{- | The execution registries are typed over the handoff unit's own copy of the
package type, so the registry cases build their packages through that copy.
-}
executionProviderPackage :: Either Text.Text (TestDependency.RuntimeDependencyPackage Scope Plan)
executionProviderPackage = mkExecutionProvider "resource" 7

-- | A second package under the same route differs by resource, so it has its own registry key and commitment.
mkExecutionProvider :: Text.Text -> Word64 -> Either Text.Text (TestDependency.RuntimeDependencyPackage Scope Plan)
mkExecutionProvider resource generation =
    TestDependency.mkProviderRuntimeDependencyPackage (TestDependency.MintedPlanBinding "plan" "scope") resource "frame" "origin" generation "journal" "receipt" providerRoute 100

newRuntime :: IO (StepRuntime Scope Plan)
newRuntime = newResourceCarrierCore >>= newStepRuntimeCore

-- | A live closure that counts its own invocations, so a refusal can prove it never ran.
countingService :: IORef Int -> ByteString.ByteString -> IO (Either Text.Text ByteString.ByteString)
countingService calls _ = modifyIORef' calls (+ 1) >> pure (Right "response")

-- | The binding every fixture package is minted from: one plan digest and scope commitment.
testBinding :: PlanBinding Scope Plan
testBinding = MintedPlanBinding "plan" "scope"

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
    mkClusterRuntimeDependencyPackage testBinding "resource" "frame" "origin" 7 "journal" "receipt" clusterRoute 100

providerSharePackage :: Either Text.Text (RuntimeDependencyPackage Scope Plan)
providerSharePackage =
    mkProviderShareRuntimeDependencyPackage testBinding "resource" "frame" "origin" 7 "journal" "receipt" providerShareRoute 100

mkProvider :: Word64 -> Text.Text -> Word64 -> Either Text.Text (RuntimeDependencyPackage Scope Plan)
mkProvider generation route expiry =
    mkProviderRuntimeDependencyPackage testBinding "resource" "frame" "origin" generation "journal" "receipt" route expiry

unique :: (Eq value) => [value] -> [value]
unique [] = []
unique (value : rest) = value : unique (filter (/= value) rest)
