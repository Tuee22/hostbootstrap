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
import RootSelection (consumerPath, requireConsumerRoot)
import SourceGuard (countHaskellIdentifier, countHaskellTokenSequence, listHaskellSources, readHaskellSources)
import System.FilePath (dropExtension, makeRelative, splitDirectories, takeFileName)
import System.IO (readFile')
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, assertBool, testCase, (@?=))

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
            concat
                [ componentDefects "the executable" component
                , [ "the executable's main-is is not Main.hs"
                  | fieldWords "main-is" component /= ["Main.hs"]
                  ]
                , [ "the executable's source directories are not app and src"
                  | sort (fieldWords "hs-source-dirs" component) /= ["app", "src"]
                  ]
                , moduleDefects "the executable" sourceModules component
                ]

    suiteDefects = case stanzaNamed "test-suite hostbootstrap-demo-test" stanzas of
        Nothing -> ["the package declares no hostbootstrap-demo-test suite"]
        Just component ->
            concat
                [ componentDefects "the test suite" component
                , [ "the suite is not exitcode-stdio-1.0"
                  | fieldWords "type" component /= ["exitcode-stdio-1.0"]
                  ]
                , [ "the suite's main-is is not Spec.hs"
                  | fieldWords "main-is" component /= ["Spec.hs"]
                  ]
                , [ "the suite's source directories are not test and src"
                  | sort (fieldWords "hs-source-dirs" component) /= ["src", "test"]
                  ]
                , moduleDefects "the test suite" (sort (sourceModules ++ testModules)) component
                ]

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
        concat
            [ [ "the package declares a library; the demo is an executable and its suite"
              | any (("library" `isPrefixOf`) . stanzaHeader) stanzas
              ]
            , [ "the package does not declare exactly one executable and one test suite"
              | length (stanzasHeaded "executable ") /= 1 || length (stanzasHeaded "test-suite ") /= 1
              ]
            , [ "the package names no tested-with compiler"
              | null (fieldWords "tested-with" header)
              ]
            ]

    stanzasHeaded prefix = filter ((prefix `isPrefixOf`) . stanzaHeader) stanzas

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
        [ testCase "the demo's Cabal sources, components, warning policy, and suite conventions conform" liveFactsConform
        , testCase "no demo source carries a compiler-options pragma" noOptionsPragma
        , testCase "the demo's sources on disk are exactly the modules its components declare" sourcesAreTheDeclaredModules
        , refusedByName
        ]

liveFactsConform :: Assertion
liveFactsConform = do
    facts <- liveFacts
    packageDefects facts @?= []

noOptionsPragma :: Assertion
noOptionsPragma = do
    root <- requireConsumerRoot
    sources <- concat <$> traverse (\segment -> readHaskellSources (consumerPath root [segment])) ["app", "src", "test"]
    assertBool "no demo sources were found" (length sources > 2)
    optionsPragmaSources sources @?= []
    optionsPragmaSources [("Fixture.hs", "{-# OPTIONS_GHC -Wno-unused-imports #-}\nmodule Fixture where\n"), ("Clean.hs", "-- OPTIONS_GHC is only a comment here\nmodule Clean where\n")]
        @?= ["Fixture.hs"]

sourcesAreTheDeclaredModules :: Assertion
sourcesAreTheDeclaredModules = do
    facts <- liveFacts
    assertBool "no source modules were found" (not (null (factSourceModules facts)))
    assertBool "no test modules were found" (not (null (factTestModules facts)))

refusedByName :: TestTree
refusedByName =
    testGroup
        "a deliberately invalid consumer is refused by name"
        [ testCase "a package with a conforming shape is accepted" conformingShapeIsAccepted
        , refusedCase "dropping -Werror from the warning policy is refused" "the warning policy lacks -Werror" withoutWerror
        , refusedCase "a warning-disabling flag is refused" "the warning policy disables a warning: -Wno-unused-imports" withDisabledWarning
        , refusedCase "a component that weakens the policy through its own ghc-options is refused" "the executable weakens the warning policy with -Wno-all" withWeakenedExecutable
        , refusedCase "a source module missing from the executable is refused" "the executable does not declare Demo.Extra" withUndeclaredSourceModule
        , refusedCase "a test module missing from the suite is refused" "the test suite does not declare ExtraSpec" withUndeclaredTestModule
        , refusedCase "a declared module with no source file is refused" "the test suite declares Demo.Gone, which has no source file" withDeclaredModuleGone
        , refusedCase "a component that does not import the warning policy is refused" "the executable does not import the warning policy" withoutWarningsImport
        , refusedCase "a suite module never run by the entry is refused" "the suite entry never runs CoreSpec.tests" withUnrunSuiteModule
        ]

conformingShapeIsAccepted :: Assertion
conformingShapeIsAccepted = packageDefects conforming @?= []

-- | A case that expects the guards to name one defect for a package.
refusedCase :: String -> String -> PackageFacts -> TestTree
refusedCase label expected facts = testCase label (assertDefect expected facts)

assertDefect :: String -> PackageFacts -> Assertion
assertDefect expected facts =
    let defects = packageDefects facts
     in assertBool ("expected the defect " ++ show expected ++ " among " ++ show defects) (expected `elem` defects)

-- | The conforming package with the warning policy's @-Werror@ dropped.
withoutWerror :: PackageFacts
withoutWerror = conforming{factCabal = replaceText " -Werror" "" (factCabal conforming)}

-- | The conforming package whose warning policy disables a warning.
withDisabledWarning :: PackageFacts
withDisabledWarning = conforming{factCabal = replaceText "-Wall" "-Wall -Wno-unused-imports" (factCabal conforming)}

-- | The conforming package whose executable weakens the policy through its own @ghc-options@.
withWeakenedExecutable :: PackageFacts
withWeakenedExecutable = conforming{factCabal = replaceText "  main-is: Main.hs\n" "  main-is: Main.hs\n  ghc-options: -Wno-all\n" (factCabal conforming)}

-- | The conforming package with a source module the executable does not declare.
withUndeclaredSourceModule :: PackageFacts
withUndeclaredSourceModule = conforming{factSourceModules = "Demo.Extra" : factSourceModules conforming}

-- | The conforming package with a test module the suite does not declare.
withUndeclaredTestModule :: PackageFacts
withUndeclaredTestModule = conforming{factTestModules = "ExtraSpec" : factTestModules conforming}

-- | The conforming package whose suite declares a module that has no source file.
withDeclaredModuleGone :: PackageFacts
withDeclaredModuleGone = conforming{factCabal = replaceText "      Demo.Core\n  build-depends" "      Demo.Core\n      Demo.Gone\n  build-depends" (factCabal conforming)}

-- | The conforming package whose executable does not import the warning policy.
withoutWarningsImport :: PackageFacts
withoutWarningsImport = conforming{factCabal = replaceText "executable hostbootstrap-demo\n  import: warnings\n" "executable hostbootstrap-demo\n" (factCabal conforming)}

-- | The conforming package whose suite entry never runs one of its test modules.
withUnrunSuiteModule :: PackageFacts
withUnrunSuiteModule = conforming{factSuiteEntry = "import qualified CoreSpec\nmain = pure ()\n"}

replaceText :: String -> String -> String -> String
replaceText needle replacement haystack = go haystack
  where
    go [] = []
    go text@(character : rest)
        | needle `isPrefixOf` text = replacement ++ go (drop (length needle) text)
        | otherwise = character : go rest

liveFacts :: IO PackageFacts
liveFacts = do
    root <- requireConsumerRoot
    cabal <- readFile' (consumerPath root ["hostbootstrap-demo.cabal"])
    sourceModules <- moduleNamesUnder (consumerPath root ["src"])
    testSources <- listTopLevelTestModules (consumerPath root ["test"])
    entry <- readFile' (consumerPath root ["test", "Spec.hs"])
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
