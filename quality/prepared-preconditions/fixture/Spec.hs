module Main (main) where

import JournalCommitGraphSpec (observedSuccessCommitsOnly)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "ReconcileSpec" [observedSuccessCommitsOnly]]
