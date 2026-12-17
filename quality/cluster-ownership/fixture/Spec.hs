module Main (main) where

import ClusterReleaseIdentitySpec (replacementRefusedUnderEitherListing)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "cluster resumption" [testGroup "release resumption" [replacementRefusedUnderEitherListing]]]
