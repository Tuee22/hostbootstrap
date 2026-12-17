module Main (main) where

import ProjectNodeIdentitySpec (duplicateIdentitiesRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "StepSpec" [testGroup "plan validation" [duplicateIdentitiesRefused]]]
