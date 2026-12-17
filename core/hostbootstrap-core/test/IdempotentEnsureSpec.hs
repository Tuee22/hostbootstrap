-- | The install-and-verify driver's second invocation, shared with its isolated mutation proof.
module IdempotentEnsureSpec (secondInvocationIsNoOp) where

import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as Bytes
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict as Map
import HostBootstrap.Ensure (InstallStep (..), installAndVerifyWith)
import HostBootstrap.HostConfig (HostConfig (..))
import HostBootstrap.HostTool (HostTool (..))
import HostBootstrap.Substrate (Arch (..), Substrate (..), SubstrateName (..))
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase, (@?=))

data InstallDriverEvent
    = Probed Substrate Bool
    | RanStep Substrate HostTool [String]
    | Refreshed Substrate
    deriving (Eq, Show)

cpu, gpu :: Substrate
cpu = Substrate LinuxCpu Amd64
gpu = Substrate LinuxGpu Amd64

cpuConfig :: HostConfig
cpuConfig = HostConfig{hcSubstrate = cpu, hcToolPaths = Map.empty}

{- | A dependency the first reconciliation installed is already satisfied for the second, so the
second reconciliation probes it and schedules no installation.

The stand-in installer also keeps a ledger file of every step it ran. The designated assertion
compares that file's raw bytes with the literal lines one installation writes, written here
independently of the driver, so the observation passes neither through the driver's own report
nor through the order the effects were recorded in.
-}
secondInvocationIsNoOp :: TestTree
secondInvocationIsNoOp =
    testCase "absent dependency runs every step, verifies, then a second invocation is a no-op" $
        withSystemTempDirectory "hostbootstrap-ensure-ledger" $ \directory -> do
            let ledger = directory </> "installs"
            ByteString.writeFile ledger ByteString.empty
            installed <- newIORef False
            events <- newIORef []
            let note event = modifyIORef' events (++ [event])
                probe cfg = do
                    present <- readIORef installed
                    note (Probed (hcSubstrate cfg) present)
                    pure present
                runner cfg tool args = do
                    note (RanStep (hcSubstrate cfg) tool args)
                    ByteString.appendFile ledger (Bytes.pack (unwords (show tool : args) ++ "\n"))
                    if tool == Ghcup
                        then writeIORef installed True
                        else pure ()
                    pure (Right (ExitSuccess, "", ""))
                refresh cfg = note (Refreshed (hcSubstrate cfg)) >> pure cfg{hcSubstrate = gpu}
                steps = [InstallStep Brew ["install", "demo"], InstallStep Ghcup ["install", "demo"]]
            installAndVerifyWith runner refresh "test" probe (const (Right steps)) cpuConfig
            installAndVerifyWith runner refresh "test" probe (const (Right steps)) cpuConfig
            ByteString.readFile ledger >>= (@?= Bytes.pack "Brew install demo\nGhcup install demo\n")
            readIORef events
                >>= ( @?=
                        [ Probed cpu False
                        , RanStep cpu Brew ["install", "demo"]
                        , Refreshed cpu
                        , RanStep gpu Ghcup ["install", "demo"]
                        , Refreshed gpu
                        , Probed gpu True
                        , Probed cpu True
                        ]
                    )
