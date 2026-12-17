{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE TypeApplications #-}

module Main (main) where

import qualified Data.Text as Text
import Dhall (FromDhall, ToDhall)
import GHC.Generics (Generic)
import HostBootstrap.Config.Class (ProjectCfg (..), withProjectCodec)
import HostBootstrap.Config.Schema (withValidatedConfig)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Dhall.Gen (CodecWitness, autoCodecWitness, requireCodecWitness)
import HostBootstrap.Lifecycle.Plan (planDraftsFromValidatedStepPlanKernel, withProjectPlanKernel)
import HostBootstrap.ProjectPlan.Frame (withCurrentFrame)
import HostBootstrap.ProjectRoot (canonicalProjectRootPath, withCanonicalProjectRoot)
import ReverseTraversalOrderSpec (WithPlan, parentCleanupWaitsForChild)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertFailure)

-- | The one project identity this fixture admits plans for.
data FixtureProject

-- | The narrowest project configuration the production plan kernel admits: its context alone.
newtype FixtureConfig scope = FixtureConfig {fixtureContext :: Context.BinaryContext}
    deriving stock (Eq, Show, Generic)
    deriving anyclass (FromDhall, ToDhall)

instance ProjectCfg FixtureConfig where
    withProductionProjectCodec = withProjectCodec "reverse-traversal/Production" fixtureCodec
    withHarnessProjectCodec _ = withProjectCodec "reverse-traversal/Harness" fixtureCodec
    cfgContext = fixtureContext

fixtureCodec :: CodecWitness (FixtureConfig scope)
fixtureCodec = requireCodecWitness "reverse traversal fixture" autoCodecWitness

{- | Admit a plan through the production plan kernel and open it from the root frame.

The kernel is given the validated configuration, the canonical root and the step
plan, exactly the inputs the core suite's admission derives from its protected
store. No lifecycle profile, store or mode lease is created because the reverse
projection under test reads only the admitted plan and its current frame.
-}
withFixturePlan :: WithPlan FixtureConfig
withFixturePlan stepPlan use =
    withSystemTempDirectory "hostbootstrap-reverse-traversal" $ \directory -> do
        rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") "." $ \root -> do
            let value =
                    FixtureConfig
                        ( Context.contextForKind
                            "reverse-traversal"
                            "reverse-traversal"
                            (Text.pack (canonicalProjectRootPath root))
                            Context.HostOrchestrator
                        )
            validated <- withProductionProjectCodec @FixtureConfig @FixtureProject $ \codec ->
                withValidatedConfig codec value $ \_wire config ->
                    either (assertFailure . show) id $
                        withProjectPlanKernel
                            "fixture-profile"
                            1
                            "reverse-traversal"
                            "fixture-store"
                            root
                            config
                            (planDraftsFromValidatedStepPlanKernel root config stepPlan)
                            ( \plan ->
                                either (assertFailure . show) id $
                                    withCurrentFrame
                                        plan
                                        (fixtureContext value)
                                        (\current _projectFrame _validated -> use plan current)
                            )
            either assertFailure pure validated
        either (assertFailure . show) pure rooted

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "TeardownSpec" [testGroup "the forest" [parentCleanupWaitsForChild withFixturePlan]]]
