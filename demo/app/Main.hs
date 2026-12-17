{- | The hostbootstrap-demo metal-orchestrator binary.

It calls 'runHostBootstrapCLI' with the demo's project spec, so the demo binary
surfaces exactly the fixed core command tree (@project@ / @test@ / @service@ /
@context@ / @check-code@) — it adds no verbs. The demo extends the core only
through the extension streams threaded into its opaque project builder: its
ordered steps ('addSteps', each carrying its own frame descent and its own
reverse effect), typed service registry ('addServices'), test suite, schema
artifacts, required common quality selection, and @check-code@ extension. See
@documents/operations/demo_runbook.md@.
-}
module Main (main) where

import HostBootstrap.CLI (CommonQualitySelection (..), addForwardChildPlan, addServices, addSteps, finalizeProjectSpec, projectActionExtension, projectSpec, runHostBootstrapCLI)
import HostBootstrap.Registry (withForwardedRegistryAuth)
import HostBootstrap.Substrate (detect)
import HostBootstrapDemo.Commands (demoArtifacts, demoChainFor, demoForwardChildPlan, demoServices, demoTestSuite)
import HostBootstrapDemo.Config (demoAssemble, demoTestInit, testConfigCodec)
import HostBootstrapDemo.Quality (demoCheckCode)
import System.Exit (die)
import System.IO (BufferMode (LineBuffering), hSetBuffering, stderr, stdout)

{- | The common quality release the demo was written against and the source
roots that release must find in the demo project. The roots are the Haskell
components' and the two web components' (the Halogen SPA's @web/src@ and the
browser suite's @playwright/tests@), so a checkout that lacks one is refused by
the common check before the extension runs. Adopting a newer release is an edit
to this literal, never a silent default.
-}
demoCommonQuality :: CommonQualitySelection
demoCommonQuality =
    CommonQualitySelection
        { commonQualityRelease = "0.1.0.0"
        , commonQualitySourceRoots = ["app", "src", "test", "web/src", "playwright/tests"]
        }

main :: IO ()
main = do
    -- Line-buffer stdout/stderr so every step announcement (and any failure `die`)
    -- streams live through a pipe instead of sitting in the default block buffer —
    -- essential for observing a long, lifted `project up`/`test run` in real time.
    hSetBuffering stdout LineBuffering
    hSetBuffering stderr LineBuffering
    runOrdinaryCommand

runOrdinaryCommand :: IO ()
runOrdinaryCommand =
    -- Every copy of the binary, at every level, consumes a forwarded Docker Hub
    -- credential (if a parent set HOSTBOOTSTRAP_REGISTRY_AUTH) into an ephemeral
    -- DOCKER_CONFIG for the run, so its nested kind/docker pulls authenticate;
    -- a no-op on the host and when there is no host login. See
    -- "HostBootstrap.Registry".
    withForwardedRegistryAuth $ do
        -- Detect the host substrate once so the chain's declared metal→VM
        -- descent folds to the right provider shell (Incus on Linux, Lima on
        -- Apple Silicon).
        substrate <- detect >>= either die pure
        let builder =
                addForwardChildPlan
                    (demoForwardChildPlan substrate)
                    ( addSteps
                        (\root cfg -> either (error . ("hostbootstrap-demo: " <>)) id (demoChainFor substrate root cfg))
                        ( addServices
                            demoServices
                            (projectSpec demoTestSuite demoCommonQuality (projectActionExtension demoCheckCode) demoArtifacts testConfigCodec demoTestInit demoAssemble)
                        )
                    )
        spec <- either (die . show) pure (finalizeProjectSpec builder)
        runHostBootstrapCLI "hostbootstrap-demo" spec
