{- | The sibling-config directory and the @.test_data@ parent are distinct types, so a caller cannot
pass one where the other belongs.
-}
module SwapOwnershipDirectories where

import HostBootstrap.Authority (InstalledProjectIdentity)
import HostBootstrap.Harness (HarnessRunOwnership)
import HostBootstrap.Harness.Ownership (
    DataParent (DataParent),
    OwnedHarnessRoot,
    protectedProjectRunOwnership,
 )
import HostBootstrap.ProjectRoot (CanonicalProjectRoot)

swapped ::
    InstalledProjectIdentity projectId ->
    CanonicalProjectRoot scope root ->
    HarnessRunOwnership (OwnedHarnessRoot projectId)
swapped project root =
    protectedProjectRunOwnership project root (DataParent "/a") (DataParent "/b")
