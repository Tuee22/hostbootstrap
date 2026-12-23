{- | Boundary guards for the two carriers that retain a specification index.

The installed project codec and the jointly finalized service registry each
keep a nominal @specDigest@ phantom, so a value admitted under a durably
recovered index and one finalized in this invocation are distinct types even
when their digests are equal.  Relabelling either one therefore needs its
hidden constructor, and both hidden owners accept exactly one authority: the
digest-equality token minted by 'HostBootstrap.Config.Schema.Internal'.

Neither kernel has a public facade, so these are exact source and Cabal
placement guards.  `ProjectPlanSpec` exercises the recovered-inputs join, equal-digest reindex,
unequal-digest refusal, and preservation of retained terms. This module holds
placement and source-shape guards.
-}
module SpecIndexSpec (tests) where

import Control.Exception (SomeException, try)
import Data.List (isInfixOf, isPrefixOf, sort)
import SourceGuard (
    fieldModules,
    mainLibraryStanza,
 )
import qualified SourceGuard
import System.FilePath ((</>))
import System.IO (readFile')
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "specification-index carriers"
        [ testCase "source guards ignore comments and retain constructor exports" verifySourceGuardSyntax
        , testCase "the installed project codec keeps one hidden owner and one relabelling authority" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                ownerPath <- requiredModulePath packageRoot "HostBootstrap.Config.Class.Internal"
                SourceGuard.repoRelativePath packageRoot ownerPath @?= "internal/handoff-implementation/HostBootstrap/Config/Class/Internal.hs"
                ownerSource <- readFile' ownerPath
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                librarySource <- requiredMainLibraryStanza cabalSource
                sources <- readProductionSources packageRoot
                publicExports <- readPublicModuleExports packageRoot
                ownerExports <-
                    requiredModuleExports "HostBootstrap.Config.Class.Internal" ownerSource
                let owner = ownerSource
                exportedNames ownerExports
                    @?= ["ProjectCodec", "(", "..", ")", "reindexProjectCodecKernel"]
                assertHiddenModule
                    "HostBootstrap.Config.Class.Internal"
                    cabalSource
                    librarySource
                importersOf "HostBootstrap.Config.Class.Internal" sources
                    @?= [ "HostBootstrap.Config.Class"
                        , "HostBootstrap.ProjectPlan.Construct.Internal"
                        ]
                sort (SourceGuard.haskellImports ownerSource)
                    @?= sort
                        [ "Data.Text"
                        , "Dhall"
                        , "HostBootstrap.Config.Schema.Internal"
                        , "HostBootstrap.Dhall.Hoist"
                        ]
                SourceGuard.countHaskellTokenSequence ["data", "ProjectCodec"] ownerSource @?= 1
                SourceGuard.countHaskellIdentifier "data" ownerSource @?= 1
                SourceGuard.countHaskellIdentifier "newtype" ownerSource @?= 0
                assertContains
                    "the installed codec keeps three nominal authorities"
                    "type role ProjectCodec nominal nominal nominal"
                    owner
                assertContains
                    "the reindex kernel consumes the digest-equality token and relabels one index"
                    ( "reindexProjectCodecKernel :: RecoverySpecReindex targetSpecDigest"
                        <> " -> ProjectCodec scope sourceSpecDigest cfg"
                        <> " -> Either (Text, Text) (ProjectCodec scope targetSpecDigest cfg)"
                    )
                    owner
                assertFragmentsInOrder
                    "equality precedes relabelling, every retained term is preserved, and inequality refuses"
                    [ "reindexProjectCodecKernel token codec | expected == observed = Right ProjectCodec"
                    , "installedCodecLabel = installedCodecLabel codec"
                    , "installedCodecSchema = installedCodecSchema codec"
                    , "installedCodecSpecDigest = installedCodecSpecDigest codec"
                    , "installedCodecDecodeFile = installedCodecDecodeFile codec"
                    , "installedCodecDecodeWithSettings = installedCodecDecodeWithSettings codec"
                    , "installedCodecRender = installedCodecRender codec"
                    , "installedCodecRenderHoisted = installedCodecRenderHoisted codec"
                    , "| otherwise = Left (expected, observed)"
                    , "expected = recoverySpecReindexDigestKernel token"
                    , "observed = installedCodecSpecDigest codec"
                    ]
                    owner
                assertSoleTokenAuthority ownerSource
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "reindexProjectCodecKernel"
                    , "installedCodecLabel"
                    , "installedCodecSchema"
                    , "installedCodecSpecDigest"
                    , "installedCodecDecodeFile"
                    , "installedCodecDecodeWithSettings"
                    , "installedCodecRender"
                    , "installedCodecRenderHoisted"
                    ]
                assertInertOwner ownerSource
        , testCase "the finalized service registry keeps one hidden owner and one relabelling authority" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                ownerPath <- requiredModulePath packageRoot "HostBootstrap.Service.Internal"
                SourceGuard.repoRelativePath packageRoot ownerPath @?= "internal/handoff-implementation/HostBootstrap/Service/Internal.hs"
                ownerSource <- readFile' ownerPath
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                librarySource <- requiredMainLibraryStanza cabalSource
                sources <- readProductionSources packageRoot
                publicExports <- readPublicModuleExports packageRoot
                ownerExports <-
                    requiredModuleExports "HostBootstrap.Service.Internal" ownerSource
                serviceSource <- requiredModulePath packageRoot "HostBootstrap.Service" >>= readFile'
                mapM_
                    ( \identifier -> do
                        SourceGuard.countHaskellIdentifier identifier ("type " ++ identifier ++ " = IO ()") @?= 1
                        SourceGuard.countHaskellIdentifier identifier (ownerSource ++ serviceSource) @?= 0
                    )
                    ["ServiceHandler", "LegacyServiceAction", "serviceDefinition", "withSelectedServiceRequest", "selectServiceAction"]
                let owner = ownerSource
                exportedNames ownerExports
                    @?= [ "ServiceId"
                        , "("
                        , ".."
                        , ")"
                        , "ProgramServiceHandler"
                        , "ServiceResourceBackend"
                        , "("
                        , ".."
                        , ")"
                        , "ServiceBackendBuilder"
                        , "ServiceAction"
                        , "("
                        , ".."
                        , ")"
                        , "FinalizedServiceDefinition"
                        , "("
                        , ".."
                        , ")"
                        , "FinalizedServiceRegistry"
                        , "("
                        , ".."
                        , ")"
                        , "reindexFinalizedServiceRegistryKernel"
                        ]
                assertHiddenModule
                    "HostBootstrap.Service.Internal"
                    cabalSource
                    librarySource
                importersOf "HostBootstrap.Service.Internal" sources
                    @?= [ "HostBootstrap.ProjectPlan.Construct.Internal"
                        , "HostBootstrap.Service"
                        ]
                sort (SourceGuard.haskellImports ownerSource)
                    @?= sort
                        [ "Data.Text"
                        , "HostBootstrap.Config.Fields.Internal"
                        , "HostBootstrap.Config.Schema.Internal"
                        , "HostBootstrap.RoleLifecycle"
                        , "HostBootstrap.Service.Program"
                        ]
                SourceGuard.countHaskellTokenSequence
                    ["data", "FinalizedServiceRegistry"]
                    ownerSource
                    @?= 1
                SourceGuard.countHaskellTokenSequence
                    ["data", "FinalizedServiceDefinition"]
                    ownerSource
                    @?= 1
                assertContains
                    "the finalized registry keeps three nominal authorities"
                    "type role FinalizedServiceRegistry nominal nominal nominal"
                    owner
                assertContains
                    "the registry retains the exact digest its finalization stamped"
                    ( "data FinalizedServiceRegistry scope specDigest cfg"
                        <> " = FinalizedServiceRegistry Text ScopeKind"
                        <> " [FinalizedServiceDefinition scope specDigest cfg]"
                    )
                    owner
                assertContains
                    "the reindex kernel consumes the digest-equality token and relabels one index"
                    ( "reindexFinalizedServiceRegistryKernel :: RecoverySpecReindex targetSpecDigest"
                        <> " -> FinalizedServiceRegistry scope sourceSpecDigest cfg"
                        <> " -> Either (Text, Text) (FinalizedServiceRegistry scope targetSpecDigest cfg)"
                    )
                    owner
                assertFragmentsInOrder
                    "the retained digest, then every role codec, is proved equal before any relabelling"
                    [ "reindexFinalizedServiceRegistryKernel token (FinalizedServiceRegistry retained kind definitions) | expected /= retained = Left (expected, retained)"
                    , "| otherwise = FinalizedServiceRegistry retained kind <$> traverse relabel definitions"
                    , "expected = recoverySpecReindexDigestKernel token"
                    , "relabel (FinalizedServiceDefinition identity select effects run codec) | expected /= internalRoleSpecDigest codec = Left (expected, internalRoleSpecDigest codec)"
                    , "| otherwise = Right ( FinalizedServiceDefinition identity select effects run RoleCodec"
                    , "internalRoleName = internalRoleName codec"
                    , "internalRoleScopeKind = internalRoleScopeKind codec"
                    , "internalRoleSpecDigest = internalRoleSpecDigest codec"
                    , "internalRoleWireCodec = internalRoleWireCodec codec"
                    ]
                    owner
                assertSoleTokenAuthority ownerSource
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "FinalizedServiceDefinition"
                    , "reindexFinalizedServiceRegistryKernel"
                    ]
                assertInertOwner ownerSource
        , testCase "the digest-equality token is the only relabelling authority" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                tokenPath <- requiredModulePath packageRoot "HostBootstrap.Config.Schema.Internal"
                SourceGuard.repoRelativePath packageRoot tokenPath @?= "internal/handoff-implementation/HostBootstrap/Config/Schema/Internal.hs"
                tokenSource <- readFile' tokenPath
                cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
                librarySource <- requiredMainLibraryStanza cabalSource
                sources <- readProductionSources packageRoot
                publicExports <- readPublicModuleExports packageRoot
                tokenExports <- requiredModuleExports "HostBootstrap.Config.Schema.Internal" tokenSource
                let token = tokenSource
                SourceGuard.countHaskellTokenSequence ["RecoverySpecReindex", "(", "..", ")"] (unwords tokenExports) @?= 0
                length (filter (== "RecoverySpecReindex") tokenExports) @?= 1
                mapM_
                    ( \(name, _, source) -> do
                        SourceGuard.countHaskellTokenSequence ["RecoverySpecReindex", "(", "..", ")"] source @?= 0
                        SourceGuard.countHaskellIdentifier "RecoverySpecReindex" source
                            @?= if name `elem` ["HostBootstrap.Config.Class.Internal", "HostBootstrap.ProjectPlan.Construct.Internal", "HostBootstrap.Service.Internal"] then 2 else 0
                    )
                    [entry | entry@(_, _, source) <- sources, SourceGuard.importsModule "HostBootstrap.Config.Schema.Internal" source]
                assertHiddenModule
                    "HostBootstrap.Config.Schema.Internal"
                    cabalSource
                    librarySource
                importersOf "HostBootstrap.Config.Schema.Internal" sources
                    @?= [ "HostBootstrap.Config.Class.Internal"
                        , "HostBootstrap.Config.Schema"
                        , "HostBootstrap.ProjectPlan.Construct"
                        , "HostBootstrap.ProjectPlan.Construct.Internal"
                        , "HostBootstrap.Service"
                        , "HostBootstrap.Service.Internal"
                        ]
                assertContains
                    "the token is minted only from an exactly equal digest pair"
                    "withRecoverySpecReindexKernel expected observed use | expected == observed = Right (use (RecoverySpecReindex expected)) | otherwise = Left (expected, observed)"
                    token
                assertContains
                    "every carrier reads its target digest from the token itself"
                    "recoverySpecReindexDigestKernel :: RecoverySpecReindex targetSpecDigest -> Text recoverySpecReindexDigestKernel (RecoverySpecReindex expected) = expected"
                    token
                assertContains
                    "the token keeps one nominal target authority"
                    "type role RecoverySpecReindex nominal"
                    token
                mapM_
                    (\name -> modulesExporting name publicExports @?= [])
                    [ "RecoverySpecReindex"
                    , "withRecoverySpecReindexKernel"
                    , "recoverySpecReindexDigestKernel"
                    , "reindexValidatedConfigKernel"
                    , "mintValidatedConfigKernel"
                    ]
        , testCase "the public config and service facades keep their complete export lists" $
            withPackageSourceRoot $ \packageRoot _sourceRoot -> do
                classSource <-
                    requiredModulePath packageRoot "HostBootstrap.Config.Class" >>= readFile'
                serviceSource <-
                    requiredModulePath packageRoot "HostBootstrap.Service" >>= readFile'
                classExports <-
                    requiredModuleExports "HostBootstrap.Config.Class" classSource
                serviceExports <-
                    requiredModuleExports "HostBootstrap.Service" serviceSource
                exportedNames classExports
                    @?= [ "ProjectCfg"
                        , "("
                        , ".."
                        , ")"
                        , "TestCfg"
                        , "("
                        , ".."
                        , ")"
                        , "GateId"
                        , "gateIdText"
                        , "mkGateId"
                        , "FullSelection"
                        , "fullGate"
                        , "fullRoster"
                        , "fullPrerequisites"
                        , "fullCost"
                        , "FullSelectionError"
                        , "("
                        , ".."
                        , ")"
                        , "mkFullSelection"
                        , "ExistingOutputPolicy"
                        , "("
                        , ".."
                        , ")"
                        , "InitArgs"
                        , "("
                        , ".."
                        , ")"
                        , "AssemblyRequest"
                        , "("
                        , ".."
                        , ")"
                        , "ConfigAssembly"
                        , "ConfigInput"
                        , "configInput"
                        , "configInputPath"
                        , "pureConfigAssembly"
                        , "failConfigAssembly"
                        , "readConfigInput"
                        , "runConfigAssembly"
                        , "ProjectCodec"
                        , "withProjectCodec"
                        , "withMappedProjectCodec"
                        , "withFinalizedProjectCodec"
                        , "projectCodecLabel"
                        , "projectCodecSchemaText"
                        , "projectCodecSpecDigest"
                        , "decodeProjectCodecFile"
                        , "decodeProjectCodecWithSettings"
                        , "renderProjectCodecValue"
                        , "renderProjectCodecHoisted"
                        ]
                exportedNames serviceExports
                    @?= [ "ServiceId"
                        , "serviceId"
                        , "serviceIdText"
                        , "ServiceDefinition"
                        , "ProgramServiceHandler"
                        , "ServiceResourceBackend"
                        , "("
                        , ".."
                        , ")"
                        , "serviceProgramDefinition"
                        , "serviceProgramBuilderDefinition"
                        , "serviceDeclaredEffects"
                        , "ServiceRegistry"
                        , "ServiceRegistryError"
                        , "("
                        , ".."
                        , ")"
                        , "emptyServiceRegistry"
                        , "singletonServiceRegistry"
                        , "serviceRegistry"
                        , "mergeServiceRegistries"
                        , "serviceVariantNames"
                        , "FinalizedServiceRegistry"
                        , "withFinalizedServiceRegistry"
                        , "finalizedServiceVariantNames"
                        , "serviceRoleSchemaFamilies"
                        , "withSelectedServiceProgram"
                        , "withDecodedServiceProgram"
                        , "ServiceActivationRevision"
                        , "serviceActivationRevision"
                        , "serviceActivationRevisionPath"
                        , "ServiceActivationError"
                        , "("
                        , ".."
                        , ")"
                        , "serviceActivationErrorMessage"
                        , "installServiceActivationRevision"
                        , "installRelayedServiceActivationRevision"
                        , "withInstalledServiceActivation"
                        , "ServiceRuntimeError"
                        , "("
                        , ".."
                        , ")"
                        , "serviceRuntimeErrorMessage"
                        , "runInstalledServiceProgram"
                        ]
                assertBool
                    "the config facade no longer owns the codec representation"
                    (SourceGuard.countHaskellTokenSequence ["data", "ProjectCodec"] classSource == 0)
                assertBool
                    "the service facade no longer owns the finalized registry representation"
                    ( SourceGuard.countHaskellTokenSequence
                        ["data", "FinalizedServiceRegistry"]
                        serviceSource
                        == 0
                    )
        ]

{- | Every relabelling comparison in a hidden owner reads the token's digest,
and nothing else mints or forges one.
-}
assertSoleTokenAuthority :: String -> IO ()
assertSoleTokenAuthority source = do
    -- exactly the import and the one comparison that reads it
    SourceGuard.countHaskellIdentifier "recoverySpecReindexDigestKernel" source @?= 2
    -- exactly the import and the reindex signature; the owner mints no token
    SourceGuard.countHaskellIdentifier "RecoverySpecReindex" source @?= 2
    mapM_
        (\identifier -> SourceGuard.countHaskellIdentifier identifier source @?= 0)
        [ "withRecoverySpecReindexKernel"
        , "unsafeCoerce"
        , "coerce"
        ]

-- | A hidden owner performs no effect and owns no mutable or durable state.
assertInertOwner :: String -> IO ()
assertInertOwner source =
    mapM_
        (\identifier -> SourceGuard.countHaskellIdentifier identifier source @?= 0)
        [ "IORef"
        , "newIORef"
        , "unsafePerformIO"
        , "readFile"
        , "writeFile"
        , "createProcess"
        , "ProtectedStore"
        , "AcquisitionJournal"
        , "LifecycleCursor"
        , "CommandAuthority"
        ]

assertHiddenModule :: String -> String -> String -> IO ()
assertHiddenModule moduleName cabalSource librarySource = do
    owners <- either assertFailure pure (SourceGuard.mainImplementationOwners cabalSource)
    ownerHeader <- maybe (assertFailure ("no production owner for " <> moduleName)) pure (lookup moduleName owners)
    ownerHeader @?= "library handoff-implementation-internal"
    owner <-
        maybe (assertFailure ("missing production owner stanza: " <> ownerHeader)) pure $
            SourceGuard.namedStanza ownerHeader cabalSource
    let permitsOwnerExposure = moduleName == "HostBootstrap.Config.Schema.Internal"
    length (filter ((== moduleName) . fst) owners) @?= 1
    length (filter (== moduleName) (fieldModules "exposed-modules" owner <> fieldModules "other-modules" owner)) @?= 1
    length (filter (== moduleName) (fieldModules "exposed-modules" owner)) @?= if permitsOwnerExposure then 1 else 0
    length (filter (== moduleName) (fieldModules "other-modules" owner)) @?= if permitsOwnerExposure then 0 else 1
    length (filter (== moduleName) (fieldModules "exposed-modules" librarySource <> fieldModules "other-modules" librarySource))
        @?= if ownerHeader == "library" then 1 else 0
    exposed <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
    assertBool
        (moduleName <> " appears in the main library's public surface")
        (moduleName `notElem` exposed)
    assertBool
        (moduleName <> " is exposed by a component other than its exact implementation owner")
        ( all
            (\component -> moduleName `notElem` fieldModules "exposed-modules" (SourceGuard.componentBody component))
            [ component
            | component <- SourceGuard.componentStanzas cabalSource
            , not (permitsOwnerExposure && SourceGuard.componentHeader component == ownerHeader)
            ]
        )

exportedNames :: [String] -> [String]
exportedNames = filter (/= ",")

verifySourceGuardSyntax :: IO ()
verifySourceGuardSyntax = do
    contains <- try (assertContains "comment-only evidence" "critical = True" "-- critical = True\nactual = False") :: IO (Either SomeException ())
    ordered <- try (assertFragmentsInOrder "comment-only order" ["first", "second"] "first = ()\n-- second\nlast = ()") :: IO (Either SomeException ())
    case (contains, ordered) of
        (Left _, Left _) -> pure ()
        _ -> assertFailure "comment-only fragments satisfied a source guard"
    fmap exportedNames (SourceGuard.moduleExportTokens "Example" "module Example (ProjectCodec (..)) where")
        @?= Just ["ProjectCodec", "(", "..", ")"]

importersOf :: String -> [(String, FilePath, String)] -> [String]
importersOf moduleName sources =
    sort
        [ importer
        | (importer, _path, source) <- sources
        , SourceGuard.importsModule moduleName source
        ]

withPackageSourceRoot :: (FilePath -> FilePath -> IO result) -> IO result
withPackageSourceRoot = SourceGuard.withPackageSourceIn ["src"]

readProductionSources :: FilePath -> IO [(String, FilePath, String)]
readProductionSources packageRoot = do
    description <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
    sources <- SourceGuard.readLibrarySources packageRoot description
    pure
        [ entry
        | entry@(_, path, _) <- sources
        , let relative = SourceGuard.repoRelativePath packageRoot path
        , any (\directory -> (directory <> "/") `isPrefixOf` relative) implementationSourceDirectories
        ]

readPublicModuleExports :: FilePath -> IO [(String, [String])]
readPublicModuleExports packageRoot = do
    cabalSource <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
    exposed <- either assertFailure pure (SourceGuard.effectiveMainExposedModules cabalSource)
    sources <- SourceGuard.readLibrarySources packageRoot cabalSource
    let sourceByModule =
            [ (moduleName, source)
            | (moduleName, _path, source) <- sources
            ]
    traverse (readExposedModule sourceByModule) (sort exposed)
  where
    readExposedModule sourceByModule moduleName = do
        source <- maybe (assertFailure ("source missing for exposed module " <> moduleName)) pure (lookup moduleName sourceByModule)
        exports <- requiredModuleExports moduleName source
        expanded <- readReexports sourceByModule moduleName exports
        mapM_ (checkOpaque moduleName exports) opaqueTypes
        pure (moduleName, exports <> expanded)
    readReexports sourceByModule moduleName exports
        | "module" `notElem` exports = pure []
        | otherwise = do
            reviewed <- reviewedReexports moduleName
            length (filter (== "module") exports) @?= length reviewed
            let reviewedTokens = map (SourceGuard.haskellTokens . ("module " <>)) reviewed
            assertBool (moduleName <> " changed its reviewed re-exports") (all (`isInfixOf` exports) reviewedTokens)
            concat <$> traverse (readReexport sourceByModule) reviewed
    reviewedReexports "HostBootstrap.Effect" = pure ["HostBootstrap.Effect.Vocabulary", "HostBootstrap.Effect.Interpreter"]
    reviewedReexports "HostBootstrap.Substrate.Provider" = pure ["HostBootstrap.Effect.Vocabulary"]
    reviewedReexports moduleName = assertFailure (moduleName <> " uses an unreviewed module re-export")
    readReexport sourceByModule name = do
        reexported <- maybe (assertFailure ("missing re-exported module " <> name)) pure (lookup name sourceByModule)
        tokens <- requiredModuleExports name reexported
        assertBool (name <> " uses a nested module re-export") ("module" `notElem` tokens)
        pure tokens
    checkOpaque moduleName exports name =
        assertBool (moduleName <> " exposes constructor of " <> name) (not (constructorExport `isInfixOf` exports))
      where
        constructorExport = [name, "(", "..", ")"]
    opaqueTypes =
        [ "ProjectCodec"
        , "ServiceId"
        , "ServiceDefinition"
        , "ServiceRegistry"
        , "ServiceActivationRevision"
        , "FinalizedServiceRegistry"
        , "FinalizedServiceDefinition"
        , "RecoverySpecReindex"
        ]

{- | The directories the main library's @hs-source-dirs@ names.

Spelled here rather than parsed, because a guard that derived them from the same
field it is checking would agree with itself.
-}
librarySourceDirectories :: [FilePath]
librarySourceDirectories = ["src", "internal/cluster-backend"]

-- | Independently enumerated physical roots of Main and its production implementation owner.
implementationSourceDirectories :: [FilePath]
implementationSourceDirectories = librarySourceDirectories <> ["internal/handoff-implementation", "internal/handoff-completion"]

requiredModulePath :: FilePath -> String -> IO FilePath
requiredModulePath packageRoot moduleName = do
    description <- readFile' (packageRoot </> "hostbootstrap-core.cabal")
    path <- SourceGuard.libraryModulePath packageRoot description moduleName
    expected <-
        maybe (assertFailure ("no reviewed physical home for " <> moduleName)) pure $
            lookup moduleName expectedModuleHomes
    SourceGuard.repoRelativePath packageRoot path @?= expected
    pure path

-- Independent physical expectations move only with their named relocation cohort.
expectedModuleHomes :: [(String, FilePath)]
expectedModuleHomes =
    [ ("HostBootstrap.Config.Class", "internal/handoff-implementation/HostBootstrap/Config/Class.hs")
    , ("HostBootstrap.Config.Class.Internal", "internal/handoff-implementation/HostBootstrap/Config/Class/Internal.hs")
    , ("HostBootstrap.Config.Schema.Internal", "internal/handoff-implementation/HostBootstrap/Config/Schema/Internal.hs")
    , ("HostBootstrap.Service", "internal/handoff-implementation/HostBootstrap/Service.hs")
    , ("HostBootstrap.Service.Internal", "internal/handoff-implementation/HostBootstrap/Service/Internal.hs")
    ]

requiredMainLibraryStanza :: String -> IO String
requiredMainLibraryStanza cabalSource =
    maybe
        (assertFailure "hostbootstrap-core.cabal has no main library stanza")
        pure
        (mainLibraryStanza cabalSource)

requiredModuleExports :: String -> String -> IO [String]
requiredModuleExports moduleName source =
    maybe
        (assertFailure (moduleName <> " has no lexically visible explicit export list"))
        pure
        (SourceGuard.moduleExportTokens moduleName source)

modulesExporting :: String -> [(String, [String])] -> [String]
modulesExporting exported =
    sort
        . map fst
        . filter (elem exported . snd)

assertContains :: String -> String -> String -> IO ()
assertContains label expected source =
    assertBool
        (label <> " is missing source shape: " <> show expected)
        (SourceGuard.haskellTokens expected `isInfixOf` SourceGuard.haskellTokens source)

assertFragmentsInOrder :: String -> [String] -> String -> IO ()
assertFragmentsInOrder label fragments source = go (SourceGuard.haskellTokens source) fragments
  where
    go _ [] = pure ()
    go remainingSource (fragment : remaining) =
        case dropThrough (SourceGuard.haskellTokens fragment) remainingSource of
            Nothing -> assertFailure (label <> " is missing or misorders source shape: " <> show fragment)
            Just after -> go after remaining

dropThrough :: (Eq token) => [token] -> [token] -> Maybe [token]
dropThrough needle = go
  where
    go [] = Nothing
    go remaining@(_character : rest)
        | needle `isPrefixOf` remaining = Just (drop (length needle) remaining)
        | otherwise = go rest
