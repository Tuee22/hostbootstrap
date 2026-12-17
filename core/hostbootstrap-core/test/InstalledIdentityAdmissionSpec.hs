{-# LANGUAGE OverloadedStrings #-}

-- | The installed identity's executable match, shared with its isolated mutation proof.
module InstalledIdentityAdmissionSpec (foreignDeclarationRefused) where

import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Authority (
    AuthorityError (AuthorityInvalidIdentity),
    installedProjectName,
    normalizeExecutableIdentity,
    withInstalledProjectIdentity,
 )
import System.Environment (getExecutablePath)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | A project name the invoked executable does not carry is refused and no installed
identity is admitted for it.

The continuation records every identity it is handed, so the designated assertion reads
what the verifier admitted rather than what it reported. A foreign declaration must leave
that record empty.
-}
foreignDeclarationRefused :: TestTree
foreignDeclarationRefused =
    testCase "installed identity refuses a different declared project" $ do
        executable <- getExecutablePath
        let invoked = normalizeExecutableIdentity executable
        admitted <- newIORef ([] :: [Text])
        outcome <-
            withInstalledProjectIdentity
                "declared-project"
                (\project -> modifyIORef' admitted (installedProjectName project :) >> pure (installedProjectName project))
        readIORef admitted >>= (@?= [])
        case outcome of
            Left (AuthorityInvalidIdentity reason) ->
                assertBool "the refusal names both identities" $
                    "declared-project" `Text.isInfixOf` reason
                        && invoked `Text.isInfixOf` reason
            other -> assertFailure ("expected an executable-identity refusal, got " <> show other)
