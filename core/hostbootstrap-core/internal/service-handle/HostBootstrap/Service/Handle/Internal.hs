{-# LANGUAGE OverloadedStrings #-}

{- | The sole producer of the resources a service handler may name.

This module lives in a private sublibrary, so a project that depends on the
public package cannot import 'readyServiceHandles' and cannot mint an
'AcquiredResource'. Only the role engine, which acquires and probes the
resources, and the engine's own tests depend on this sublibrary.
-}
module HostBootstrap.Service.Handle.Internal (
    AcquiredResource (..),
    acquiredResourceName,
    ReadyServiceHandles (..),
    readyServiceHandles,
    readyServiceHandleNames,
    lookupAcquiredResource,
    ServiceDurableRoot,
    mintServiceDurableRoot,
    serviceDurableRootPath,
) where

import Data.Text (Text)
import System.FilePath ((</>))

{- | One resource the engine acquired and Ready probed. The @service@ index is
shared with the program, so one role's handles cannot be used by another's.
-}
newtype AcquiredResource service = AcquiredResource Text
    deriving (Eq)

instance Show (AcquiredResource service) where
    show (AcquiredResource name) = "AcquiredResource " <> show name

acquiredResourceName :: AcquiredResource service -> Text
acquiredResourceName (AcquiredResource name) = name

{- | The exact set of resources Serve may use. Read-only: there is no insert, so
the set a handler sees is the one Acquire created and Ready probed.
-}
newtype ReadyServiceHandles service = ReadyServiceHandles [AcquiredResource service]

-- | The sole producer, called by the role engine with the names its Ready phase probed.
readyServiceHandles :: [Text] -> ReadyServiceHandles service
readyServiceHandles names = ReadyServiceHandles (map AcquiredResource names)

readyServiceHandleNames :: ReadyServiceHandles service -> [Text]
readyServiceHandleNames (ReadyServiceHandles handles) = map acquiredResourceName handles

{- | Look one acquired resource up by the name the role plan declared. 'Nothing'
means the engine did not acquire it, which a handler must treat as a refusal.
-}
lookupAcquiredResource ::
    ReadyServiceHandles service ->
    Text ->
    Maybe (AcquiredResource service)
lookupAcquiredResource (ReadyServiceHandles handles) name =
    case filter ((== name) . acquiredResourceName) handles of
        (handle : _) -> Just handle
        [] -> Nothing

{- | The durable root of one selected service: the platform's durable-root coordinate
joined with the service identity. Its constructor is private to this sublibrary and
'mintServiceDurableRoot' is the sole producer, called by the role engine, so a
project cannot name a durable root of its own choosing.
-}
newtype ServiceDurableRoot service = ServiceDurableRoot FilePath
    deriving (Eq, Show)

-- | Join the platform durable-root coordinate with the service identity's text.
mintServiceDurableRoot :: FilePath -> FilePath -> ServiceDurableRoot service
mintServiceDurableRoot coordinate serviceName = ServiceDurableRoot (coordinate </> serviceName)

serviceDurableRootPath :: ServiceDurableRoot service -> FilePath
serviceDurableRootPath (ServiceDurableRoot path) = path
