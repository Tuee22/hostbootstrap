{- | A registry's scope kind has one source, the codec's own scope index. Passing a
'ScopeKind' term to finalization no longer type checks, so a Production codec cannot be
finalized as Harness or the reverse.
-}
module FinalizeWithScopeKind where

import HostBootstrap.Config.Fields (ScopeKind (ProductionScope))
import HostBootstrap.Service (ServiceRegistry, withFinalizedServiceRegistry)

finalizeAs :: ServiceRegistry cfg -> ()
finalizeAs registry = withFinalizedServiceRegistry ProductionScope undefined registry (\_ _ -> ())
