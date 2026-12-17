module Main (main) where

import BudgetCapacityLimitSpec (cpuOverCapacityRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "CordonSpec" [testGroup "verifyBudget" [cpuOverCapacityRefused]]]
