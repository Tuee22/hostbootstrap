{-# LANGUAGE OverloadedStrings #-}

module OpenCarriedPackage where

import Data.Text (Text)
import HostBootstrap.Lifecycle.Dependency.Internal (CarriedRuntimeDependencyPackage, withProviderRuntimeDependencyCoordinates)

-- A decoded package has no index and no opener until it is rebound under a plan binding.
open :: CarriedRuntimeDependencyPackage -> Either Text Text
open package =
    withProviderRuntimeDependencyCoordinates "plan" "scope" "resource" "frame" "origin" 7 "runtime://provider/reprobe" 99 package id
