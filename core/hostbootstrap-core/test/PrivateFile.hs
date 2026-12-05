{-# LANGUAGE CPP #-}

-- | Writing a fixture file that holds a secret, with the owner-only access the installed identity requires.
module PrivateFile (writePrivateFile, setOwnerOnly) where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
#if !defined(mingw32_HOST_OS)
import System.Posix.Files (setFileMode)
#endif

-- | Write a file and leave it owner-readable and owner-writable only (POSIX; Windows keeps its DACL).
writePrivateFile :: FilePath -> ByteString -> IO ()
writePrivateFile path bytes = ByteString.writeFile path bytes >> setOwnerOnly path

-- | Restrict an existing file to its owner on POSIX.
setOwnerOnly :: FilePath -> IO ()
#if defined(mingw32_HOST_OS)
setOwnerOnly _ = pure ()
#else
setOwnerOnly path = setFileMode path 0o600
#endif
