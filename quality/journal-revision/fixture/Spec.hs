{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module Main (main) where

import HostBootstrap.Authority (BrokerEpoch)
import HostBootstrap.Authority.Kernel (withFreshBrokerEpochKernel, withInstalledProjectKernel)
import HostBootstrap.Lifecycle.Session (SessionError (SessionAuthorityFailure, SessionStoreFailure))
import HostBootstrap.Protected (ProtectedSession, openProtectedStore, sessionStoreRoot, withProtectedEntry)
import JournalRevisionAdmissionSpec (retainedOlderPermitRefused)
import System.FilePath ((</>))
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [testGroup "SessionSpec" [testGroup "the project journal" [retainedOlderPermitRefused withEpoch]]]

{- | A fresh broker epoch allocated from a protected store beside the journal's. The case
needs only the generation a session is bound to, so the isolated prefix does not stage the
production root that mints one in the full suite.
-}
withEpoch ::
    ProtectedSession session ->
    (forall brokerGeneration. BrokerEpoch brokerGeneration -> IO (Either SessionError result)) ->
    IO (Either SessionError result)
withEpoch session use = do
    opened <- openProtectedStore (sessionStoreRoot session </> "session-broker")
    case opened of
        Left failure -> pure (Left (SessionStoreFailure failure))
        Right brokerStore -> do
            outcome <-
                withProtectedEntry brokerStore $ \brokerSession ->
                    fmap Right $
                        either
                            (pure . Left)
                            id
                            ( withInstalledProjectKernel
                                "journal-revision"
                                (\project -> withFreshBrokerEpochKernel brokerSession project (\epoch -> Right <$> use epoch))
                            )
            pure $ case outcome of
                Left failure -> Left (SessionStoreFailure failure)
                Right (Left failure) -> Left (SessionAuthorityFailure failure)
                Right (Right result) -> result
