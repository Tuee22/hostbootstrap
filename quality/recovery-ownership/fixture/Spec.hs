module Main (main) where

import GHC.IO.Encoding (setLocaleEncoding, utf8)
import InterruptedConfigRecoverySpec (foreignBytesRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main = do
    setLocaleEncoding utf8
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [ testGroup
                "GeneratedConfigSpec"
                [testGroup "recovery — the recorded origin is the authority" [foreignBytesRefused]]
            ]
