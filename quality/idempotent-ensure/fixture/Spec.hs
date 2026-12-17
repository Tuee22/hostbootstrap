module Main (main) where

import IdempotentEnsureSpec (secondInvocationIsNoOp)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "EnsureSpec" [testGroup "install-and-verify driver" [secondInvocationIsNoOp]]]
