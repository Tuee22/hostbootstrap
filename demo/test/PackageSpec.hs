{- | The demo package's own conformance to the shared Cabal rules.

The consumer is a Cabal package of its own, built from @demo/@ with its own
project file, so its declared sources, components, warning policy, and suite
conventions are held by this suite and not only by the core suite that reads the
core package. Each guard is a pure predicate over the Cabal text and the files on
disk, so a fixture that breaks one rule is refused by name.
-}
module PackageSpec (tests, packageDefects, PackageFacts (..)) where

import Data.Char (isSpace)
import Data.List (isPrefixOf, isSuffixOf, nub, sort, (\\))
import Data.Maybe (fromMaybe)
import HostBootstrap.DocValidator (findRepoRoot)
import SourceGuard (countHaskellIdentifier, countHaskellTokenSequence, listHaskellSources, readHaskellSources)
import System.Directory (getCurrentDirectory)
import System.FilePath (dropExtension, makeRelative, splitDirectories, takeFileName, (</>))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | What the guards observe: the Cabal text, the modules under @src@, the modules
under @test@ other than the suite entry, and the Spec entry module's source.
-}
data PackageFacts = PackageFacts
    { factCabal :: String
    , factSourceModules :: [String]
    , factTestModules :: [String]
    , factSuiteEntry :: String
    }

-- | One Cabal stanza: its header line and its fields in order.
data Stanza = Stanza
    { stanzaHeader :: String
    , stanzaFields :: [(String, [String])]
    }

{- | Split Cabal text into its stanzas. Text before the first stanza header is the
package header, returned as a stanza with the empty header. Comment lines are
dropped. A field is a line at the stanza's base indentation carrying a colon, and
the more deeply indented lines that follow it are its continuation.
-}
cabalStanzas :: String -> [Stanza]
cabalStanzas text = map toStanza (groupStanzas (filter (not . isCommentOrBlank) (lines text)))
  where
    isCommentOrBlank line = all isSpace line || "--" `isPrefixOf` dropWhile isSpace line
    indentOf = length . takeWhile (== ' ')
    groupStanzas [] = []
    groupStanzas (header : rest)
        | indentOf header == 0 && isStanzaHeader header =
            let (body, more) = break (\line -> indentOf line == 0 && isStanzaHeader line) rest
             in (header, body) : groupStanzas more
        | otherwise =
            let (body, more) = break (\line -> indentOf line == 0 && isStanzaHeader line) rest
             in ("", header : body) : groupStanzas more
    isStanzaHeader line = case words line of
        (keyword : _) -> keyword `elem` ["common", "executable", "test-suite", "library", "benchmark"]
        [] -> False
    toStanza (header, body) = Stanza header (fields body)
    fields [] = []
    fields body@(first : _) =
        let base = indentOf first
            go [] = []
            go (line : rest)
                | indentOf line == base && ':' `elem` line =
                    let (name, afterColon) = break (== ':') line
                        (continuation, more) = span (\next -> indentOf next > base) rest
                        inline = [dropWhile isSpace (drop 1 afterColon) | not (all isSpace (drop 1 afterColon))]
                     in (trim name, inline ++ map trim continuation) : go more
                | otherwise = go rest
         in go body
    trim = dropWhile isSpace . reverse . dropWhile isSpace . reverse

fieldValue :: String -> Stanza -> Maybe [String]
fieldValue name stanza = lookup name (stanzaFields stanza)

-- | The comma- or space-separated words a field lists, with list commas removed.
fieldWords :: String -> Stanza -> [String]
fieldWords name stanza =
    maybe [] (concatMap (words . map (\c -> if c == ',' then ' ' else c))) (fieldValue name stanza)

stanzaNamed :: String -> [Stanza] -> Maybe Stanza
stanzaNamed header = lookupHeader
  where
    lookupHeader [] = Nothing
    lookupHeader (stanza : rest)
        | stanzaHeader stanza == header = Just stanza
        | otherwise = lookupHeader rest

{- | The warning flags the package policy requires, so a plain @cabal build@ holds
exactly the policy a phase closes on.
-}
requiredWarningFlags :: [String]
requiredWarningFlags =
    [ "-Wall"
    , "-Wcompat"
    , "-Wincomplete-record-updates"
    , "-Wincomplete-uni-patterns"
    , "-Wredundant-constraints"
    , "-Wpartial-fields"
    , "-Werror"
    ]

{- | Every way the demo package departs from the shared rules; empty when it
conforms.
-}
packageDefects :: PackageFacts -> [String]
packageDefects facts =
    concat
        [ commonDefects
        , executableDefects
        , suiteDefects
        , shapeDefects
        , wiringDefects
        ]
  where
    isWeakening flag = "-Wno-" `isPrefixOf` flag || flag == "-w" || "-fno-warn" `isPrefixOf` flag || flag == "-Wwarn"
    stanzas = cabalStanzas (factCabal facts)
    header = fromMaybe (Stanza "" []) (stanzaNamed "" stanzas)
    sourceModules = sort (factSourceModules facts)
    testModules = sort (factTestModules facts)

    commonDefects = case stanzaNamed "common warnings" stanzas of
        Nothing -> ["the package declares no common warnings stanza"]
        Just common ->
            let flags = fieldWords "ghc-options" common
             in [ "the warning policy lacks " ++ flag
                | flag <- requiredWarningFlags
                , flag `notElem` flags
                ]
                    ++ [ "the warning policy disables a warning: " ++ flag
                       | flag <- flags
                       , isWeakening flag
                       ]

    executableDefects = case stanzaNamed "executable hostbootstrap-demo" stanzas of
        Nothing -> ["the package declares no hostbootstrap-demo executable"]
        Just component ->
            componentDefects "the executable" component
                ++ [ "the executable's main-is is not Main.hs"
                   | fieldWords "main-is" component /= ["Main.hs"]
                   ]
                ++ [ "the executable's source directories are not app and src"
                   | sort (fieldWords "hs-source-dirs" component) /= ["app", "src"]
                   ]
                ++ moduleDefects "the executable" sourceModules component

    suiteDefects = case stanzaNamed "test-suite hostbootstrap-demo-test" stanzas of
        Nothing -> ["the package declares no hostbootstrap-demo-test suite"]
        Just component ->
            componentDefects "the test suite" component
                ++ [ "the suite is not exitcode-stdio-1.0"
                   | fieldWords "type" component /= ["exitcode-stdio-1.0"]
                   ]
                ++ [ "the suite's main-is is not Spec.hs"
                   | fieldWords "main-is" component /= ["Spec.hs"]
                   ]
                ++ [ "the suite's source directories are not test and src"
                   | sort (fieldWords "hs-source-dirs" component) /= ["src", "test"]
                   ]
                ++ moduleDefects "the test suite" (sort (sourceModules ++ testModules)) component

    componentDefects label component =
        [ label ++ " does not import the warning policy"
        | fieldWords "import" component /= ["warnings"]
        ]
            ++ [ label ++ " weakens the warning policy with " ++ flag
               | flag <- fieldWords "ghc-options" component
               , isWeakening flag
               ]

    moduleDefects label expected component =
        let declared = fieldWords "other-modules" component
         in [label ++ " declares " ++ name ++ ", which has no source file" | name <- nub declared \\ expected]
                ++ [label ++ " does not declare " ++ name | name <- expected \\ declared]
                ++ [label ++ " declares " ++ name ++ " twice" | name <- nub (declared \\ nub declared)]

    shapeDefects =
        [ "the package declares a library; the demo is an executable and its suite"
        | any (("library" `isPrefixOf`) . stanzaHeader) stanzas
        ]
            ++ [ "the package does not declare exactly one executable and one test suite"
               | length (filter (("executable " `isPrefixOf`) . stanzaHeader) stanzas) /= 1
                    || length (filter (("test-suite " `isPrefixOf`) . stanzaHeader) stanzas) /= 1
               ]
            ++ [ "the package names no tested-with compiler"
               | null (fieldWords "tested-with" header)
               ]

    wiringDefects =
        concat
            [ [ "the suite entry does not import " ++ name
              | countHaskellTokenSequence ["import", "qualified", name] (factSuiteEntry facts) == 0
              ]
                ++ [ "the suite entry never runs " ++ name ++ ".tests"
                   | countHaskellTokenSequence [name, ".", "tests"] (factSuiteEntry facts) == 0
                   ]
            | name <- testModules
            , "Spec" `isSuffixOf` name
            ]

{- | The sources that carry a compiler-options pragma, which would override the
package's warning policy from inside one module.
-}
optionsPragmaSources :: [(FilePath, String)] -> [FilePath]
optionsPragmaSources sources =
    [ path
    | (path, text) <- sources
    , any (\name -> countHaskellIdentifier name text > 0) ["OPTIONS_GHC", "OPTIONS"]
    ]

-- | The module names of every source under a root, relative to it.
moduleNamesUnder :: FilePath -> IO [String]
moduleNamesUnder root = do
    paths <- listHaskellSources root
    pure [moduleName (makeRelative root path) | path <- paths]
  where
    moduleName = foldr1 (\a b -> a ++ "." ++ b) . splitDirectories . dropExtension

tests :: TestTree
tests =
    testGroup
        "demo package"
        [ testCase "the demo's Cabal sources, components, warning policy, and suite conventions conform" $ do
            facts <- liveFacts
            packageDefects facts @?= []
        , testCase "no demo source carries a compiler-options pragma" $ do
            cwd <- getCurrentDirectory
            root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
            sources <- concat <$> traverse (readHaskellSources . (root </>)) ["demo/app", "demo/src", "demo/test"]
            assertBool "no demo sources were found" (length sources > 2)
            optionsPragmaSources sources @?= []
            optionsPragmaSources [("Fixture.hs", "{-# OPTIONS_GHC -Wno-unused-imports #-}\nmodule Fixture where\n"), ("Clean.hs", "-- OPTIONS_GHC is only a comment here\nmodule Clean where\n")]
                @?= ["Fixture.hs"]
        , testCase "the demo's sources on disk are exactly the modules its components declare" $ do
            facts <- liveFacts
            assertBool "no source modules were found" (not (null (factSourceModules facts)))
            assertBool "no test modules were found" (not (null (factTestModules facts)))
        , testGroup
            "a deliberately invalid consumer is refused by name"
            [ testCase "a package with a conforming shape is accepted" $
                packageDefects conforming @?= []
            , testCase "dropping -Werror from the warning policy is refused" $
                assertDefect "the warning policy lacks -Werror" (conforming{factCabal = replaceText " -Werror" "" (factCabal conforming)})
            , testCase "a warning-disabling flag is refused" $
                assertDefect
                    "the warning policy disables a warning: -Wno-unused-imports"
                    (conforming{factCabal = replaceText "-Wall" "-Wall -Wno-unused-imports" (factCabal conforming)})
            , testCase "a component that weakens the policy through its own ghc-options is refused" $
                assertDefect
                    "the executable weakens the warning policy with -Wno-all"
                    (conforming{factCabal = replaceText "  main-is: Main.hs\n" "  main-is: Main.hs\n  ghc-options: -Wno-all\n" (factCabal conforming)})
            , testCase "a source module missing from the executable is refused" $
                assertDefect
                    "the executable does not declare Demo.Extra"
                    (conforming{factSourceModules = "Demo.Extra" : factSourceModules conforming})
            , testCase "a test module missing from the suite is refused" $
                assertDefect
                    "the test suite does not declare ExtraSpec"
                    (conforming{factTestModules = "ExtraSpec" : factTestModules conforming})
            , testCase "a declared module with no source file is refused" $
                assertDefect
                    "the test suite declares Demo.Gone, which has no source file"
                    (conforming{factCabal = replaceText "      Demo.Core\n  build-depends" "      Demo.Core\n      Demo.Gone\n  build-depends" (factCabal conforming)})
            , testCase "a component that does not import the warning policy is refused" $
                assertDefect
                    "the executable does not import the warning policy"
                    (conforming{factCabal = replaceText "executable hostbootstrap-demo\n  import: warnings\n" "executable hostbootstrap-demo\n" (factCabal conforming)})
            , testCase "a suite module never run by the entry is refused" $
                assertDefect
                    "the suite entry never runs CoreSpec.tests"
                    (conforming{factSuiteEntry = "import qualified CoreSpec\nmain = pure ()\n"})
            ]
        ]
  where
    assertDefect expected facts =
        let defects = packageDefects facts
         in assertBool ("expected the defect " ++ show expected ++ " among " ++ show defects) (expected `elem` defects)
    replaceText needle replacement haystack = go haystack
      where
        go [] = []
        go text@(character : rest)
            | needle `isPrefixOf` text = replacement ++ go (drop (length needle) text)
            | otherwise = character : go rest

liveFacts :: IO PackageFacts
liveFacts = do
    cwd <- getCurrentDirectory
    root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
    let demo = root </> "demo"
    cabal <- readFile (demo </> "hostbootstrap-demo.cabal")
    sourceModules <- moduleNamesUnder (demo </> "src")
    testSources <- listTopLevelTestModules (demo </> "test")
    entry <- readFile (demo </> "test" </> "Spec.hs")
    pure
        PackageFacts
            { factCabal = cabal
            , factSourceModules = sourceModules
            , factTestModules = testSources
            , factSuiteEntry = entry
            }

-- | The test modules directly under @test@, other than the suite entry.
listTopLevelTestModules :: FilePath -> IO [String]
listTopLevelTestModules testRoot = do
    paths <- listHaskellSources testRoot
    pure
        [ dropExtension name
        | path <- paths
        , let relative = makeRelative testRoot path
        , length (splitDirectories relative) == 1
        , let name = takeFileName path
        , name /= "Spec.hs"
        ]

{- | A small package that conforms, in the demo package's own layout, so each
fixture breaks exactly one rule.
-}
conforming :: PackageFacts
conforming =
    PackageFacts
        { factCabal =
            unlines
                [ "cabal-version: 3.12"
                , "name: demo"
                , "tested-with: GHC ==9.12.4"
                , ""
                , "common warnings"
                , "  default-language: Haskell2010"
                , "  ghc-options: -Wall -Wcompat -Wincomplete-record-updates -Wincomplete-uni-patterns -Wredundant-constraints -Wpartial-fields -Werror"
                , ""
                , "executable hostbootstrap-demo"
                , "  import: warnings"
                , "  hs-source-dirs: app, src"
                , "  main-is: Main.hs"
                , "  other-modules:"
                , "      Demo.Core"
                , "  build-depends:"
                , "      base"
                , ""
                , "test-suite hostbootstrap-demo-test"
                , "  import: warnings"
                , "  type: exitcode-stdio-1.0"
                , "  hs-source-dirs: test, src"
                , "  main-is: Spec.hs"
                , "  other-modules:"
                , "      CoreSpec"
                , "      Demo.Core"
                , "  build-depends:"
                , "      base"
                ]
        , factSourceModules = ["Demo.Core"]
        , factTestModules = ["CoreSpec"]
        , factSuiteEntry = "import qualified CoreSpec\nmain = CoreSpec.tests\n"
        }
