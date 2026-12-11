module SwapChartDeclarationRoles where

import Data.Text (Text)
import HostBootstrap.Step (
    ActivationFrame,
    ChartArtifactDigest,
    ChartNamespace,
    ChartValuesDigest,
    ChartWorkloadDeclaration,
    ImageIdentity,
    ServiceRole,
    WorkloadDigest,
    WorkloadKey,
    mkChartWorkloadDeclaration,
 )

-- The namespace is passed where the release is expected.
swapped ::
    ChartArtifactDigest ->
    ChartNamespace ->
    ChartNamespace ->
    ChartValuesDigest ->
    ImageIdentity ->
    WorkloadKey ->
    WorkloadDigest ->
    ActivationFrame ->
    ServiceRole ->
    [Text] ->
    Either Text ChartWorkloadDeclaration
swapped artifact namespace sameNamespace = mkChartWorkloadDeclaration artifact namespace sameNamespace
