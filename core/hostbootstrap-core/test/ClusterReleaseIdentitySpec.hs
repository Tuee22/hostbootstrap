{-# LANGUAGE OverloadedStrings #-}

-- | The cluster release decision's refusal of a replaced node, shared with its isolated mutation proof.
module ClusterReleaseIdentitySpec (replacementRefusedUnderEitherListing) where

import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Cluster.Report (ClusterPresence (ClusterAbsent, ClusterPresent))
import HostBootstrap.Cluster.Resume (
    ClusterStanding (ClusterOwned),
    ClusterStandingConflict (NodeReplaced),
    clusterReleaseStanding,
 )
import HostBootstrap.Ownership.Object (
    ObjectIdentity,
    ObjectKind (ReportedObject),
    Origin (OriginAbsent, OriginPresent),
    OriginRecord,
    OwnerClaim,
    bindOriginRecord,
    mkObjectIdentity,
    mkOwnerClaim,
    originRecord,
 )
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase, (@?=))

{- | A container other than the one a record bound is never admitted for release, whichever
way the driver lists the cluster.

The release decision is applied to a bound record under each listing, once with the bound
container standing at the node and once with a different one. The deletion plan is read as the
identities the decision admits, and its expected content is a literal: the bound container
once per listing and never the other one. The refusal for the different container is then
compared with the replacement conflict built here from the same two identities, so neither
answer comes from the decision it checks.
-}
replacementRefusedUnderEitherListing :: TestTree
replacementRefusedUnderEitherListing =
    testCase "release preserves replacement identity refusal under either listing" $ do
        let release = clusterReleaseStanding ourClaim (Just bound)
            listings = [ClusterAbsent, ClusterPresent]
            admitted =
                [ identity
                | listing <- listings
                , observed <- [OriginPresent ours, OriginPresent theirs]
                , Right (ClusterOwned identity) <- [release listing observed]
                ]
        admitted @?= [ours, ours]
        map (\listing -> release listing (OriginPresent theirs)) listings
            @?= replicate 2 (Left (NodeReplaced ours theirs))

identityOf :: String -> ObjectIdentity
identityOf value =
    either (error . show) id (mkObjectIdentity (TextEncoding.encodeUtf8 (Text.pack value)))

ours, theirs :: ObjectIdentity
ours = identityOf (replicate 64 'a')
theirs = identityOf (replicate 64 'b')

ourClaim :: OwnerClaim
ourClaim = mkOwnerClaim (TextEncoding.encodeUtf8 "hostbootstrap/cluster-origin/v1")

bound :: OriginRecord
bound =
    either
        (error . show)
        id
        (bindOriginRecord ours (originRecord (ReportedObject ourClaim) OriginAbsent))
