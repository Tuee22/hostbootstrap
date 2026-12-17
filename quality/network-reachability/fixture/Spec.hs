module Main (main) where

import EndpointScopeAdmissionSpec (foreignEndpointScopesRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "RegistryPlanSpec" [testGroup "the reachability relation" [foreignEndpointScopesRefused]]]
