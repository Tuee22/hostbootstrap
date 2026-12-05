module RawFilePathAsBuilderPath (verify) where

import HostBootstrap.Build (BuildChannel, BuildConfigDigest, BuildError, BuildProjectName, BuildSourceRoot, BuildSpecDigest, BuildVerificationKey, CoordinatorDigest, verifyBuildInvocation)

verify ::
    BuildVerificationKey ->
    BuildProjectName ->
    BuildSpecDigest ->
    BuildConfigDigest ->
    CoordinatorDigest ->
    BuildSourceRoot ->
    FilePath ->
    BuildChannel ->
    IO (Either BuildError ())
verify key project spec config coordinator sourceRoot builder channel =
    verifyBuildInvocation key project spec config coordinator sourceRoot builder channel (\_ _ -> pure ())
