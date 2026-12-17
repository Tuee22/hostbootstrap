{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module Main (main) where

import qualified Data.ByteString as ByteString
import HandoffPayloadAdmissionSpec (BrokerProvider, payloadSwapRefused)
import HostBootstrap.Authority (ProjectVerb (ProjectUp), verifyOsPrincipal)
import HostBootstrap.Authority.Kernel (
    RootScopeWitness (ProductionRootScope),
    withFreshBrokerEpochKernel,
    withInstalledProjectKernel,
    withVerifiedRootInvocationKernel,
 )
import HostBootstrap.Handoff (productionHandoffScope, projectSigningKeyFromBytes, withRootBroker)
import HostBootstrap.Protected (openProtectedStore, withProtectedEntry)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertFailure)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "HandoffSpec" [testGroup "the signed handoff protocol" [payloadSwapRefused withBroker]]]

{- | A genuine root broker for one production project: a real signing key, a real protected
store, and the root authority minted from a freshly allocated broker epoch. The case needs
only that broker, so the isolated prefix does not stage the lifecycle layer that composes
the same authority in the full suite. The broker action is built inside the store entry and
run after it, because a broker enters the same store itself and an entry is not re-entrant.
-}
withBroker :: BrokerProvider
withBroker use =
    withSystemTempDirectory "hostbootstrap-handoff-admission" $ \directory -> do
        signing <- expect (projectSigningKeyFromBytes (ByteString.replicate 32 7))
        store <- openProtectedStore (directory </> "authority") >>= expect
        prepared <-
            expect $
                withInstalledProjectKernel "handoff-admission" $ \project ->
                    withProtectedEntry store $ \session -> do
                        principal <- verifyOsPrincipal session >>= expect
                        fmap Right $
                            withFreshBrokerEpochKernel session project $ \epoch ->
                                withVerifiedRootInvocationKernel
                                    ProductionRootScope
                                    session
                                    project
                                    principal
                                    epoch
                                    ProjectUp
                                    (\root -> pure (Right (withRootBroker (productionHandoffScope project) store signing root use)))
        action <- prepared >>= expect >>= expect
        action >>= expect

expect :: (Show failure) => Either failure value -> IO value
expect = either (assertFailure . show) pure
