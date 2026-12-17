module SwapCheckExtensionForCommonQuality where

import HostBootstrap.CLI (CheckExtension, CommonQualitySelection, ProjectSpecBuilder, projectSpec)

-- The extension slot cannot hold the common selection, nor the selection slot the extension.
swapped :: CheckExtension -> CommonQualitySelection -> ProjectSpecBuilder cfg tcfg
swapped extension selection =
    projectSpec undefined extension selection undefined undefined undefined undefined
