module ForgeRecoveredReleaseAuthority where

import HostBootstrap.Lifecycle.Mode (RecoveredResourceExecutor, RecoveredResourceRelease)

executor :: RecoveredResourceExecutor
executor = RecoveredResourceExecutor

proof :: RecoveredResourceRelease scope planId resource brokerGeneration
proof = RecoveredResourceRelease
