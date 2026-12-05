module RawFilePathAsBuildSourceRoot (verify) where

import HostBootstrap.Build (BuildChannel, BuildConfigDigest, BuildError, BuildProjectName, BuildSpecDigest, BuildVerificationKey, BuilderPath, CoordinatorDigest, verifyBuildInvocation)

verify ::
    BuildVerificationKey ->
    BuildProjectName ->
    BuildSpecDigest ->
    BuildConfigDigest ->
    CoordinatorDigest ->
    FilePath ->
    BuilderPath ->
    BuildChannel ->
    IO (Either BuildError ())
verify key project spec config coordinator sourceRoot builder channel =
    verifyBuildInvocation key project spec config coordinator sourceRoot builder channel (\_ _ -> pure ())
