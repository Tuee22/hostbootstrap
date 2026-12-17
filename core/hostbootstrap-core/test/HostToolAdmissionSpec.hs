-- | The host executable path contract, shared with its isolated mutation proof.
module HostToolAdmissionSpec (relativePathRejected) where

import HostBootstrap.HostTool (mkAbsExe)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase, (@?=))

relativePathRejected :: TestTree
relativePathRejected =
    testCase "relative path rejected" $
        mkAbsExe "./bin/docker" @?= Left "not an absolute path: ./bin/docker"
