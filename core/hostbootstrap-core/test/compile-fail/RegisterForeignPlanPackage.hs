{-# LANGUAGE OverloadedStrings #-}

module RegisterForeignPlanPackage where

import Data.Text (Text)
import TestDependency (PlanBinding, mkProviderRuntimeDependencyPackage)
import TestExecutionInternal (StepRuntime, registerStepRuntimeDependencyPackage)

-- A package minted from one plan's binding is registered in another plan's runtime.
registerForeign :: StepRuntime scope planId -> PlanBinding scope foreignPlanId -> IO (Either Text ())
registerForeign runtime binding =
    case mkProviderRuntimeDependencyPackage binding "resource" "frame" "origin" 7 "journal" "receipt" "runtime://provider/foreign" 100 of
        Left refusal -> pure (Left refusal)
        Right package -> registerStepRuntimeDependencyPackage runtime package
