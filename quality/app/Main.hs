module Main (main) where

import Control.Monad (unless)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Documentation (measureDeclaredPhase, renderFinding, validateGovernance)
import System.Directory (makeAbsolute)
import System.Environment (getArgs)
import System.Exit (die, exitFailure)
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

main :: IO ()
main = do
    setLocaleEncoding utf8
    arguments <- getArgs
    case arguments of
        ["docs", "--root", root] | not (null root) -> do
            absolute <- makeAbsolute root
            violations <- validateGovernance absolute
            mapM_ (hPutStrLn stderr . renderFinding) violations
            unless (null violations) exitFailure
            putStrLn ("Documentation gate passed for " <> absolute)
        ["digest", "--root", root, "--phase", number]
            | not (null root), Just phase <- readMaybe number, phase > 0 ->
                measureDeclaredPhase root phase >>= either die putStrLn
        _ -> die "Usage: hostbootstrap-quality docs --root <checkout-root> | digest --root <checkout-root> --phase <number>"
