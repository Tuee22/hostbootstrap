module Main (main) where

import ProviderFrameIdentitySpec (carriedOpenersCheckEveryCoordinate)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "runtime dependency package" [carriedOpenersCheckEveryCoordinate]]
