{-# LANGUAGE DataKinds #-}

module RelabelVmExposureAsHost where

import HostBootstrap.Cluster.Backend (ResolvedExposure)
import HostBootstrap.Network (Exposure, NetworkScope (HostLocal, VmLocal), resolvedLocalExposure)

relabelExposure ::
    ResolvedExposure 'VmLocal scope plan cluster service ->
    Exposure 'HostLocal scope plan cluster service
relabelExposure = resolvedLocalExposure
