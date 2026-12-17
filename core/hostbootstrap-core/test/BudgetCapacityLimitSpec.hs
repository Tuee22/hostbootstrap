-- | The resource budget's host capacity comparison, shared with its isolated mutation proof.
module BudgetCapacityLimitSpec (cpuOverCapacityRefused) where

import Data.List (isInfixOf)
import HostBootstrap.Cluster.Cordon.Foundation (
    HostCapacity (HostCapacity),
    mkResourceBudget,
    renderQuantityError,
    verifyBudget,
 )
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | A budget that wants more cores than the host reports is refused, down to a single
core over the limit, and a host that reports exactly the budgeted cores admits it.

The refusal sentence and every capacity are literals written here, so the designated
assertion compares the comparison's answer on each side of the limit with values the
comparison did not produce.
-}
cpuOverCapacityRefused :: TestTree
cpuOverCapacityRefused =
    testCase "cpu over capacity fails naming cpu" $ do
        budget <- either (assertFailure . renderQuantityError) pure (mkResourceBudget 4 (8 * gib) (20 * gib))
        leftHas "cpu" (verifyBudget budget (HostCapacity 2 (16 * gib) (100 * gib)))
        [verifyBudget budget (HostCapacity cores (16 * gib) (100 * gib)) | cores <- [3, 4]]
            @?= [Left "resource budget exceeds host capacity: cpu wants 4 cores, host has 3 cores", Right ()]

gib :: Integer
gib = 1024 ^ (3 :: Integer)

leftHas :: String -> Either String a -> IO ()
leftHas needle e = case e of
    Left msg -> assertBool ("expected '" ++ needle ++ "' in: " ++ msg) (needle `isInfixOf` msg)
    Right _ -> assertBool ("expected Left mentioning " ++ needle) False
