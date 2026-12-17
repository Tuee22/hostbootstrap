module Main (main) where

import InstalledIdentityAdmissionSpec (foreignDeclarationRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "AuthoritySpec" [testGroup "root and command authority" [foreignDeclarationRefused]]]
