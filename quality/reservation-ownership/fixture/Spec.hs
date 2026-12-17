module Main (main) where

import ReservationReleaseSpec (foreignReleaseRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "OwnershipSpec" [testGroup "the shared record tape" [foreignReleaseRefused]]]
