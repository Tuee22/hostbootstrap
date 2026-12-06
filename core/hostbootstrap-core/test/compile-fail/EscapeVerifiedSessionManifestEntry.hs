{-# LANGUAGE RankNTypes #-}

module EscapeVerifiedSessionManifestEntry where

import HostBootstrap.Lifecycle.Session (VerifiedSessionManifest)
import HostBootstrap.Protected (ProtectedError, ProtectedSession, ProtectedStore, withProtectedEntry)

escapes ::
    ProtectedStore ->
    (forall entry. ProtectedSession entry -> IO (Either ProtectedError (VerifiedSessionManifest entry scope plan))) ->
    IO (Either ProtectedError (VerifiedSessionManifest session scope plan))
escapes store produce = withProtectedEntry store produce
