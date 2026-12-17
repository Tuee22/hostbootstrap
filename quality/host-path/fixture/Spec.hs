module Main (main) where

import HostToolAdmissionSpec (relativePathRejected)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "HostToolSpec" [testGroup "AbsExe" [relativePathRejected]]]
