module Main (main) where

import ProtectedStoreWriteSpec (staleWriteRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "AuthoritySpec" [testGroup "the protected store" [staleWriteRefused]]]
