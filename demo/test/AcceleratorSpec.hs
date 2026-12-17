{-# LANGUAGE OverloadedStrings #-}

module AcceleratorSpec (tests) where

import Data.List (isInfixOf, nub)
import qualified Data.Text as T
import HostBootstrapDemo.Accelerator
import System.FilePath (takeDirectory, takeFileName, (</>))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "AcceleratorSpec"
        [ testGroup "backend selection" backendCases
        , testGroup "source generation" sourceCases
        , testGroup "build argv" buildArgCases
        , testGroup "artifact hash" hashCases
        ]

backendCases :: [TestTree]
backendCases =
    [ testCase "apple uses Swift/Metal" $
        backendWorkerKind AppleMetalBackend @?= SwiftMetalWorker
    , testCase "linux-cpu uses C++" $
        backendWorkerKind LinuxCpuBackend @?= CppWorker
    , testCase "linux-gpu and windows-gpu use CUDA" $ do
        backendWorkerKind LinuxGpuBackend @?= CudaWorker
        backendWorkerKind WindowsGpuBackend @?= CudaWorker
    ]

sourceCases :: [TestTree]
sourceCases =
    [ testCase "Swift/Metal source probes a Metal device" $
        assertText "MTLCreateSystemDefaultDevice" (workerSource AppleMetalBackend)
    , testCase "Swift/Metal worker reads stdin and dispatches the kernel" swiftMetalReadsAndDispatches
    , testCase "CUDA source contains the real kernel" $
        assertText "__global__ void hostbootstrap_add" (workerSource LinuxGpuBackend)
    , testCase "CUDA source includes the runtime API header" $
        assertText "#include <cuda_runtime.h>" (workerSource LinuxGpuBackend)
    , testCase "all workers implement single-precision Float semantics" everyWorkerUsesFloat
    , testCase "CUDA worker fails closed on runtime errors" cudaFailsClosed
    , testCase "C++ source performs the worker add outside the web server" $
        assertText "std::cin >> left >> right" (workerSource LinuxCpuBackend)
    ]
  where
    swiftMetalReadsAndDispatches = do
        assertText "FileHandle.standardInput" (workerSource AppleMetalBackend)
        assertText "dispatchThreads" (workerSource AppleMetalBackend)
    everyWorkerUsesFloat = do
        assertText "float left" (workerSource LinuxCpuBackend)
        assertText "float left" (workerSource LinuxGpuBackend)
        assertText "Float(parts[0])" (workerSource AppleMetalBackend)
    cudaFailsClosed = do
        assertText "CUDA_CHECK(cudaMalloc" (workerSource LinuxGpuBackend)
        assertText "CUDA_CHECK(cudaGetLastError())" (workerSource LinuxGpuBackend)
        assertText "CUDA_CHECK(cudaDeviceSynchronize())" (workerSource LinuxGpuBackend)
        assertText "if (status != cudaSuccess)" (workerSource LinuxGpuBackend)
        assertText "return 5;" (workerSource LinuxGpuBackend)

buildArgCases :: [TestTree]
buildArgCases =
    [ testCase "clang++ args compile the C++ worker" $
        cppBuildArgs "/src/add_worker.cpp" "/out/add-worker"
            @?= ["-O2", "-std=c++17", "/src/add_worker.cpp", "-o", "/out/add-worker"]
    , testCase "nvcc args compile the CUDA worker" $
        cudaBuildArgs "/src/add_worker.cu" "/out/add-worker"
            @?= ["/src/add_worker.cu", "-o", "/out/add-worker"]
    , testCase "swiftc args include explicit SDK and Metal framework" $
        swiftMetalBuildArgs "/SDK" "/src/AddWorker.swift" "/out/add-worker"
            @?= ["-O", "-sdk", "/SDK", "/src/AddWorker.swift", "-o", "/out/add-worker", "-framework", "Metal"]
    ]

hashCases :: [TestTree]
hashCases =
    [ testCase "source hashes are deterministic" $
        stableSourceHash (workerSource LinuxGpuBackend) @?= stableSourceHash (workerSource WindowsGpuBackend)
    , testCase "the C++, CUDA, and Swift sources hash apart" distinctBackendHashes
    , testCase "the source hash is the pinned FNV-1a rendering" $
        stableSourceHash "hostbootstrap" @?= "65f435d314cdd303"
    , testCase "workerSpec paths include backend and hash" pathsCarryBackendAndHash
    , testCase "workerSpec's hash is the hash of its own source and names the artifact directory" hashNamesArtifactDirectory
    ]
  where
    distinctBackendHashes = do
        let hashes = map (stableSourceHash . workerSource) [LinuxCpuBackend, LinuxGpuBackend, AppleMetalBackend]
        length (nub hashes) @?= 3
    pathsCarryBackendAndHash = do
        let spec = workerSpec "/tmp/accel" LinuxCpuBackend
            hash = T.unpack (workerArtifactHash spec)
        workerSourcePath spec @?= "/tmp/accel" </> "linux-cpu" </> hash </> "add_worker.cpp"
        workerExecutablePath spec @?= "/tmp/accel" </> "linux-cpu" </> hash </> "accelerator-worker"
        assertBool "hash is fixed-width hex" (length hash == 16 && all (`elem` (['0' .. '9'] ++ ['a' .. 'f'])) hash)
    hashNamesArtifactDirectory = do
        let spec = workerSpec "/tmp/accel" LinuxCpuBackend
            hash = workerArtifactHash spec
        hash @?= stableSourceHash (workerSourceText spec)
        takeFileName (takeDirectory (workerExecutablePath spec)) @?= T.unpack hash
        takeFileName (takeDirectory (workerSourcePath spec)) @?= T.unpack hash
        takeDirectory (takeDirectory (workerExecutablePath spec)) @?= "/tmp/accel" </> "linux-cpu"

assertText :: String -> T.Text -> IO ()
assertText needle hay =
    assertBool ("expected " ++ show needle ++ " in generated source") (needle `isInfixOf` T.unpack hay)
