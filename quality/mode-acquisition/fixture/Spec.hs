{-# LANGUAGE CPP #-}

module Main (main) where

import GHC.IO.Encoding (setLocaleEncoding, utf8)
import ModeAcquisitionSpec (heldModeRefusesContender)
import Test.Tasty (defaultMain, testGroup)
#if !defined(mingw32_HOST_OS)
import System.Posix.Files (setFileCreationMask)
#endif

-- | The core suite fixes the text encoding and the file-creation mask before any case runs; so does this entry point.
main :: IO ()
main = do
    setLocaleEncoding utf8
    fixFileCreationMask
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "AuthoritySpec" [testGroup "project mode and run leases" [heldModeRefusesContender]]]

fixFileCreationMask :: IO ()
#if defined(mingw32_HOST_OS)
fixFileCreationMask = pure ()
#else
fixFileCreationMask = do
    _ <- setFileCreationMask 0o022
    pure ()
#endif
