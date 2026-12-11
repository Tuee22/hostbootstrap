{-# LANGUAGE OverloadedStrings #-}

module SwapPreparedChartRoles where

import HostBootstrap.Lifecycle.Dependency.Internal (
    ChartArtifactDigest,
    ChartCallDigest,
    ChartNamespace,
    ChartRelease,
    ChartRequest (..),
    ImageIdentity,
 )

-- The namespace is passed where the release is expected in the chart request.
swapped :: ChartCallDigest -> ChartArtifactDigest -> ChartRelease -> ChartNamespace -> ImageIdentity -> ChartRequest
swapped call artifact release namespace image =
    ChartRequest call artifact namespace release image "deployment" "" "values"
