-- | The reachability relation's refusal of every foreign endpoint scope, shared with its isolated mutation proof.
module EndpointScopeAdmissionSpec (foreignEndpointScopesRefused) where

import HostBootstrap.Network.Reachability (reachableFrom)
import HostBootstrap.Network.Scope (NetworkScope (..))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase, (@?=))

{- | A client reaches an endpoint only through one of the four legal pairs: its own scope, or
the cluster from a VM guest. An endpoint of any other scope is not admitted, and in particular a
host-local client cannot resolve a cluster-only name.

The permitted pairs are literals written here, so the designated assertion compares the
relation's answer on all nine client and endpoint scopes with values the relation did not
produce.
-}
foreignEndpointScopesRefused :: TestTree
foreignEndpointScopesRefused =
    testCase "every supported pair is reachable and every other pair is not" $ do
        let scopes = [HostLocal, VmLocal, ClusterOnly]
            permitted =
                [ (client, endpoint)
                | client <- scopes
                , endpoint <- scopes
                , reachableFrom client endpoint
                ]
        permitted
            @?= [ (HostLocal, HostLocal)
                , (VmLocal, VmLocal)
                , (VmLocal, ClusterOnly)
                , (ClusterOnly, ClusterOnly)
                ]
