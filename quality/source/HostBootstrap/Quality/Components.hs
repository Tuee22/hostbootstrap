-- | Cabal's effective component declarations and their authored inputs.
module HostBootstrap.Quality.Components (
    Profile (..),
    Component (..),
    Input (..),
    nativeProfile,
    readComponents,
    componentDifference,
)
where

import Control.Exception (IOException, try)
import Control.Monad (filterM)
import qualified Data.ByteString as ByteString
import Data.List (nub, sort)
import qualified Data.Set as Set
import Distribution.Compiler (AbiTag (NoAbiTag), CompilerFlavor (GHC), CompilerId (..), unknownCompilerInfo)
import qualified Distribution.ModuleName as ModuleName
import qualified Distribution.PackageDescription as Cabal
import Distribution.PackageDescription.Configuration (finalizePD)
import Distribution.PackageDescription.Parsec (parseGenericPackageDescription, runParseResult)
import Distribution.Pretty (prettyShow)
import Distribution.Simple.Glob (matchDirFileGlob)
import Distribution.System (Platform, buildPlatform)
import Distribution.Types.ComponentRequestedSpec (ComponentRequestedSpec (..))
import Distribution.Types.LibraryName (LibraryName (..))
import Distribution.Utils.Path (getSymbolicPath, unsafeMakeSymbolicPath)
import Distribution.Verbosity (silent)
import Distribution.Version (mkVersion)
import HostBootstrap.Quality.Policy (safeProjectPath)
import System.Directory (doesDirectoryExist, doesFileExist)
import System.FilePath (normalise, takeDirectory, (</>))

data Profile = Profile
    { profilePlatform :: Platform
    , profileCompiler :: CompilerId
    , profileFlags :: [(String, Bool)]
    }
    deriving (Eq, Show)

data Input
    = Authored FilePath
    | Generated String
    | Excluded String
    | Missing FilePath
    | Unanalyzable String
    deriving (Eq, Ord, Show)

data Component = Component
    { componentPackage :: FilePath
    , componentName :: String
    , componentProfile :: Profile
    , componentRoots :: [FilePath]
    , componentLanguage :: Maybe String
    , componentExtensions :: [String]
    , componentGhcOptions :: [String]
    , componentCppOptions :: [String]
    , componentIncludeDirs :: [FilePath]
    , componentInputs :: [Input]
    }
    deriving (Eq, Show)

nativeProfile :: Profile
nativeProfile = Profile buildPlatform (CompilerId GHC (mkVersion [9, 12, 4])) []

data Declaration = Declaration String Cabal.BuildInfo [ModuleName.ModuleName] [FilePath] [String]

readComponents :: FilePath -> FilePath -> Profile -> IO (Either String ([Component], [FilePath]))
readComponents root path profile
    | not (safeProjectPath path) = pure (Left ("invalid package description path: " ++ path))
    | otherwise = do
        observed <- try load
        pure (either (Left . showIOException) id observed)
  where
    packagePath = root </> path
    packageRoot = takeDirectory packagePath
    load = do
        contents <- ByteString.readFile packagePath
        case snd (runParseResult (parseGenericPackageDescription contents)) of
            Left (_, problems) -> pure (Left (unlines (map show (foldr (:) [] problems))))
            Right description -> case finalize description of
                Left mismatch -> pure (Left mismatch)
                Right (package, resolved) -> do
                    components <- traverse (resolveComponent root path resolved) (declarations package)
                    let version = Cabal.specVersion package
                        dataDirectory = getSymbolicPath (Cabal.dataDir package)
                        globAt directory = matchDirFileGlob silent version (Just (unsafeMakeSymbolicPath directory))
                    ancillary <- traverse (globAt packageRoot) (Cabal.extraSrcFiles package ++ Cabal.extraDocFiles package)
                    dataSources <- traverse (globAt (packageRoot </> dataDirectory)) (Cabal.dataFiles package)
                    let extra = map getSymbolicPath (concat ancillary ++ Cabal.licenseFiles package)
                        declaredData = map ((dataDirectory </>) . getSymbolicPath) (concat dataSources)
                        paths = map (portable . normalise . (takeDirectory path </>)) (extra ++ declaredData)
                    pure (Right (components, sort paths))
    finalize description
        | not (null unknownFlags) = Left ("unknown Cabal flags: " ++ unwords unknownFlags)
        | names /= nub names = Left "duplicate Cabal flags in source profile"
        | otherwise =
            case finalizePD flags requested (const True) platform compiler [] description of
                Left dependencies -> Left ("cannot finalize package: " ++ unwords (map prettyShow dependencies))
                Right (package, assigned) -> Right (package, resolvedProfile assigned)
      where
        flags = Cabal.mkFlagAssignment [(Cabal.mkFlagName name, enabled) | (name, enabled) <- profileFlags profile]
        names = map fst (profileFlags profile)
        declared = [prettyShow (Cabal.flagName flag) | flag <- Cabal.genPackageFlags description]
        unknownFlags = [name | (name, _) <- profileFlags profile, name `notElem` declared]
        compiler = unknownCompilerInfo (profileCompiler profile) NoAbiTag
        platform = profilePlatform profile
        requested = ComponentRequestedSpec True True
        resolvedProfile assigned = profile{profileFlags = [(prettyShow name, enabled) | (name, enabled) <- Cabal.unFlagAssignment assigned]}
    showIOException :: IOException -> String
    showIOException = show

declarations :: Cabal.PackageDescription -> [Declaration]
declarations package =
    concat
        [ map library libraries
        , map executable (Cabal.executables package)
        , map testSuite (Cabal.testSuites package)
        , map benchmark (Cabal.benchmarks package)
        , map foreignLibrary (Cabal.foreignLibs package)
        ]
  where
    libraries = maybe [] pure (Cabal.library package) ++ Cabal.subLibraries package
    library lib =
        let name = case Cabal.libName lib of
                LMainLibName -> "lib"
                LSubLibName sub -> "lib:" ++ prettyShow sub
         in Declaration name (Cabal.libBuildInfo lib) (Cabal.exposedModules lib ++ Cabal.signatures lib) [] []
    executable exe =
        Declaration ("exe:" ++ prettyShow (Cabal.exeName exe)) (Cabal.buildInfo exe) [] [getSymbolicPath (Cabal.modulePath exe)] []
    testSuite suite =
        let name = "test:" ++ prettyShow (Cabal.testName suite)
            info = Cabal.testBuildInfo suite
         in case Cabal.testInterface suite of
                Cabal.TestSuiteExeV10 _ path -> Declaration name info [] [getSymbolicPath path] []
                Cabal.TestSuiteLibV09 _ name' -> Declaration name info [name'] [] []
                Cabal.TestSuiteUnsupported interface -> Declaration name info [] [] [prettyShow interface]
    benchmark bench =
        let name = "bench:" ++ prettyShow (Cabal.benchmarkName bench)
            info = Cabal.benchmarkBuildInfo bench
         in case Cabal.benchmarkInterface bench of
                Cabal.BenchmarkExeV10 _ path -> Declaration name info [] [getSymbolicPath path] []
                Cabal.BenchmarkUnsupported interface -> Declaration name info [] [] [prettyShow interface]
    foreignLibrary lib =
        Declaration ("flib:" ++ prettyShow (Cabal.foreignLibName lib)) (Cabal.foreignLibBuildInfo lib) [] [] []

resolveComponent :: FilePath -> FilePath -> Profile -> Declaration -> IO Component
resolveComponent root package profile (Declaration name info modules mains unsupported) = do
    inputs <- if Cabal.buildable info then resolve else pure [Excluded "buildable: False"]
    pure $
        Component
            { componentPackage = package
            , componentName = name
            , componentProfile = profile
            , componentRoots = roots
            , componentLanguage = prettyShow <$> Cabal.defaultLanguage info
            , componentExtensions = map prettyShow (Cabal.defaultExtensions info)
            , componentGhcOptions = Cabal.hcOptions GHC info
            , componentCppOptions = Cabal.cppOptions info
            , componentIncludeDirs = map (beneath . getSymbolicPath) (Cabal.includeDirs info)
            , componentInputs = sort inputs
            }
  where
    beneath = portable . normalise . (takeDirectory package </>)
    roots = case map (beneath . getSymbolicPath) (Cabal.hsSourceDirs info) of
        [] -> [portable (takeDirectory package)]
        declared -> declared
    generated = Set.fromList (Cabal.autogenModules info)
    required = Set.toList (Set.fromList (modules ++ Cabal.otherModules info) Set.\\ generated)
    native = map (beneath . getSymbolicPath) (concat nativeDeclarations)
    nativeDeclarations = [Cabal.cSources info, Cabal.cxxSources info, Cabal.cmmSources info, Cabal.asmSources info, Cabal.jsSources info]
    resolve = do
        absentRoots <- filterM (fmap not . doesDirectoryExist . (root </>)) roots
        modules' <- traverse findModule required
        mains' <- traverse (findInput root . candidates . pure) mains
        native' <- traverse (findInput root . pure) native
        let missing = map Missing absentRoots
            autogen = map (Generated . prettyShow) (Set.toList generated)
            unknown = map (Unanalyzable . ("unsupported Cabal interface: " ++)) unsupported
        pure (concat [concat modules', mains', native', missing, autogen, unknown])
    candidates names = nub [portable (normalise (directory </> relative)) | directory <- roots, relative <- names]
    findModule name' = do
        let stem = ModuleName.toFilePath name'
        entry <- findInput root (candidates [stem ++ suffix | suffix <- [".hs", ".lhs", ".hsc", ".chs", ".hsig"]])
        companion <- filterM (doesFileExist . (root </>)) (candidates [stem ++ ".hs-boot", stem ++ ".lhs-boot"])
        pure (entry : map Authored companion)

findInput :: FilePath -> [FilePath] -> IO Input
findInput root candidates
    | any (not . safeProjectPath) candidates = pure (Unanalyzable ("input escapes scope: " ++ unwords candidates))
    | otherwise = do
        existing <- filterM (doesFileExist . (root </>)) candidates
        pure $ case existing of
            [] -> Missing (unwords candidates)
            [path] -> Authored path
            paths -> Unanalyzable ("multiple source files: " ++ unwords paths)

componentDifference :: [String] -> [Component] -> ([String], [String])
componentDifference expected components =
    (Set.toAscList (declared Set.\\ observed), Set.toAscList (observed Set.\\ declared))
  where
    declared = Set.fromList expected
    observed = Set.fromList (map componentName components)

portable :: FilePath -> FilePath
portable = map (\character -> if character == '\\' then '/' else character)
