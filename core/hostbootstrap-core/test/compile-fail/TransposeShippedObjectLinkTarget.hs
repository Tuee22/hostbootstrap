module TransposeShippedObjectLinkTarget (forge) where

import HostBootstrap.Ownership.Shipped (ShippedAct (ShipTakeSymbolicLink), ShippedLinkTargetPath, ShippedTargetPath)

forge :: ShippedLinkTargetPath -> ShippedTargetPath -> ShippedAct
forge _link target = ShipTakeSymbolicLink target
