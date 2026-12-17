{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

-- | Parse one Cabal source file using its selected component configuration.
module HostBootstrap.Quality.SourceParser (parseComponentSource, parseSelectedComponentSource, parseModuleSource) where

import Control.Exception.Safe (tryAny)
import qualified Data.ByteString as ByteString
import Data.Char (isUpper)
import Data.Data (Data, Typeable, cast, gmapQ, gmapT, showConstr, toConstr)
import Data.List (isPrefixOf)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Distribution.Pretty (prettyShow)
import Distribution.System (OS (..), Platform (..))
import GHC.Data.FastString (unpackFS)
import GHC.Driver.Session (DynFlags, defaultDynFlags, parseDynamicFlagsCmdLine, xopt)
import GHC.Hs
import qualified GHC.LanguageExtensions.Type as Extension
import GHC.Parser.Errors.Ppr ()
import GHC.Parser.Errors.Types (PsMessage)
import GHC.Parser.Lexer (ParseResult (PFailed, POk), getPsErrorMessages)
import GHC.Types.Error (defaultDiagnosticOpts)
import GHC.Types.Fixity (defaultFixity)
import GHC.Types.Name.Occurrence (mkOccName, occNameSpace, occNameString)
import GHC.Types.Name.Reader (RdrName (..), rdrNameOcc)
import GHC.Types.SrcLoc
import GHC.Utils.Error (pprMessages)
import GHC.Utils.Outputable (Outputable, ppr, showSDocUnsafe)
import HostBootstrap.Quality.Components (Component (..), Profile (..))
import HostBootstrap.Quality.Expressions
import HostBootstrap.Quality.Policy (safeProjectPath)
import Language.Haskell.GhclibParserEx.Fixity (applyFixities, baseFixities, fixitiesFromModule)
import Language.Haskell.GhclibParserEx.GHC.Driver.Session (parsePragmasIntoDynFlags)
import qualified Language.Haskell.GhclibParserEx.GHC.Parser as Parser
import Language.Haskell.GhclibParserEx.GHC.Settings.Config (fakeSettings)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Process (CreateProcess (cwd), proc, readCreateProcessWithExitCode)

parseComponentSource :: FilePath -> Component -> FilePath -> IO (Either String ParsedModule)
parseComponentSource = parseSelectedComponentSource Nothing

parseSelectedComponentSource :: Maybe (Set.Set String) -> FilePath -> Component -> FilePath -> IO (Either String ParsedModule)
parseSelectedComponentSource requested root component file
    | not (safeProjectPath file) = pure (Left ("invalid source path: " ++ file))
    | otherwise = do
        loaded <- tryAny (TextEncoding.decodeUtf8' <$> ByteString.readFile (root </> file))
        case loaded of
            Left err -> pure (Left (file ++ ": " ++ show err))
            Right (Left err) -> pure (Left (file ++ ": " ++ show err))
            Right (Right text) -> parseInput (Text.unpack text)
  where
    parseInput contents = do
        configured <- parserFlags (componentParserOptions component) file contents
        case configured of
            Right flags | xopt Extension.Cpp flags -> do
                expanded <- preprocess root component file
                pure (expanded >>= parseWith requested flags file)
            _ -> pure (configured >>= \flags -> parseWith requested flags file contents)

componentParserOptions :: Component -> [String]
componentParserOptions component = concat [language, extensions, options]
  where
    language = foldMap (pure . ("-X" ++)) (componentLanguage component)
    extensions = map ("-X" ++) (componentExtensions component)
    options = filter ("-X" `isPrefixOf`) (componentGhcOptions component)

parseModuleSource :: [String] -> FilePath -> String -> IO (Either String ParsedModule)
parseModuleSource options file source = do
    configured <- parserFlags options file source
    pure (configured >>= \flags -> parseWith Nothing flags file source)

parserFlags :: [String] -> FilePath -> String -> IO (Either String DynFlags)
parserFlags options file source = do
    attempt <- tryAny (parseDynamicFlagsCmdLine (defaultDynFlags fakeSettings) (map noLoc options))
    case attempt of
        Left error' -> pure (Left (show error'))
        Right (flags, [], _) -> parsePragmasIntoDynFlags flags ([], []) file source
        Right (_, leftovers, _) -> pure (Left ("unknown GHC options: " ++ unwords (map unLoc leftovers)))

preprocess :: FilePath -> Component -> FilePath -> IO (Either String String)
preprocess root component file
    | any (not . supportedOption) options = pure (Left (file ++ ": unsupported CPP options " ++ unwords options))
    | any (not . safeProjectPath) includeDirs = pure (Left (file ++ ": include directory escapes the checkout"))
    | otherwise = do
        result <- tryAny (readCreateProcessWithExitCode (proc "cpp" arguments){cwd = Just root} "")
        pure $ case result of
            Left err -> Left (file ++ ": " ++ show err)
            Right (ExitSuccess, output, _) -> Right output
            Right (_, _, err) -> Left (file ++ ": " ++ err)
  where
    options = componentCppOptions component
    includeDirs = componentIncludeDirs component
    Platform architecture os = profilePlatform (componentProfile component)
    osMacro = case os of
        Windows -> "mingw32"
        OSX -> "darwin"
        _ -> prettyShow os
    arguments =
        [ "-traditional-cpp"
        , "-undef"
        , "-nostdinc"
        , "-D__GLASGOW_HASKELL__=912"
        , "-D" ++ osMacro ++ "_HOST_OS"
        , "-D" ++ prettyShow architecture ++ "_HOST_ARCH"
        ]
            ++ options
            ++ concatMap (\path -> ["-I", path]) includeDirs
            ++ [file]
    supportedOption option = any (`isPrefixOf` option) ["-D", "-U"]

parseWith :: Maybe (Set.Set String) -> DynFlags -> FilePath -> String -> Either String ParsedModule
parseWith requested flags file contents = case Parser.parseFile file flags contents of
    PFailed state -> Left (showSDocUnsafe (pprMessages (defaultDiagnosticOpts @PsMessage) (getPsErrorMessages state)))
    POk _ parsed -> normalizeModule requested flags parsed

normalizeModule :: Maybe (Set.Set String) -> DynFlags -> Located (HsModule GhcPs) -> Either String ParsedModule
normalizeModule requested flags located@(L _ parsed) = do
    selected <- selectBindings requested bindings globallyBound
    regions <- concat <$> traverse normalizeOuter selected
    pure (ParsedModule name regions)
  where
    name = maybe "Main" (moduleNameString . unLoc) (hsmodName parsed)
    bindings = concatMap (topOf @(HsBind GhcPs)) (hsmodDecls parsed)
    globallyBound = Set.fromList (concatMap bindingNames bindings)
    globalFixities = fixitiesFromModule located
    normalizeOuter outer =
        let nested = allOf @(HsBind GhcPs) outer
            locallyBound =
                Set.fromList
                    ( concatMap bindingNames (drop 1 nested)
                        ++ concatMap patternNames (allOf @(Pat GhcPs) outer)
                    )
            shadowed = globallyBound <> locallyBound
            operators = standardOperators flags shadowed (map unLoc (hsmodImports parsed))
            localFixities = concatMap declaredFixity (allOf @(FixitySig GhcPs) outer)
            defaults scope = [(name', defaultFixity) | name' <- Set.toAscList scope]
            fixities = concat [localFixities, defaults locallyBound, globalFixities, defaults globallyBound, baseFixities]
         in concat <$> traverse (normalizeBinding operators . scopedFixities operators fixities) nested
    normalizeBinding operators binding =
        let name' = case bindingNames binding of
                [] -> prettyShape binding
                names -> unwords names
            helpers = length (concat (gmapQ (topOf @(HsBind GhcPs)) binding))
         in map (Region name' helpers) <$> bindingExpressions operators binding

selectBindings :: Maybe (Set.Set String) -> [HsBind GhcPs] -> Set.Set String -> Either String [HsBind GhcPs]
selectBindings Nothing bindings _ = Right bindings
selectBindings (Just requested) bindings declared
    | Set.null missing = Right (filter coversRequested bindings)
    | otherwise = Left ("required declarations are missing: " ++ unwords (Set.toAscList missing))
  where
    missing = requested Set.\\ declared
    coversRequested binding = any (`Set.member` requested) (bindingNames binding)

bindingExpressions :: Map.Map String StandardOperator -> HsBind GhcPs -> Either String [Expr]
bindingExpressions operators binding = case binding of
    FunBind{fun_matches = matches} -> concat <$> traverse matchExpressions (unLoc (mg_alts matches))
    PatBind{pat_lhs = bindingPattern, pat_rhs = rhs} ->
        (++) <$> expressions bindingPattern <*> guardedExpressions rhs
    _ -> expressions binding
  where
    expressions :: (Data a) => a -> Either String [Expr]
    expressions = traverse (normalize operators) . concat . gmapQ directExpressions
    matchExpressions :: LMatch GhcPs (LHsExpr GhcPs) -> Either String [Expr]
    matchExpressions (L _ match) =
        (++) <$> expressions (m_pats match) <*> guardedExpressions (m_grhss match)
    guardedExpressions :: GRHSs GhcPs (LHsExpr GhcPs) -> Either String [Expr]
    guardedExpressions group = case grhssGRHSs group of
        [L _ (GRHS _ [] body)] -> pure <$> normalize operators body
        guards -> do
            children <- concat <$> traverse expressions guards
            case children of
                [] -> pure []
                first : rest -> pure [Expr (foldl extend (exprSpan first) rest) (Decision children)]
    extend span' expression = span'{spanEnd = max (spanEnd span') (spanEnd (exprSpan expression))}

declaredFixity :: FixitySig GhcPs -> [(String, Fixity)]
declaredFixity (FixitySig _ names fixity) = [(shortName (unLoc name), fixity) | name <- names]

-- The upstream re-associator looks up unqualified occurrence names. Give each
-- qualified occurrence its own temporary key so local fixities cannot leak to it.
scopedFixities :: Map.Map String StandardOperator -> [(String, Fixity)] -> HsBind GhcPs -> HsBind GhcPs
scopedFixities operators fixities binding =
    rewriteNames restore (applyFixities (aliasFixities ++ fixities) (rewriteNames encodeName binding))
  where
    keys = Map.fromList [(key name, name) | name@Qual{} <- allOf @RdrName binding]
    key name = "#qualified#" ++ displayName name
    encodeName name@Qual{} = Unqual (mkOccName (occNameSpace (rdrNameOcc name)) (key name))
    encodeName name = name
    restore name = Map.findWithDefault name (shortName name) keys
    aliasFixities =
        [ (temporaryName, fixity)
        | (temporaryName, name) <- Map.toAscList keys
        , Map.member (displayName name) operators
        , Just fixity <- [lookup (shortName name) baseFixities]
        ]

rewriteNames :: (Data a) => (RdrName -> RdrName) -> a -> a
rewriteNames transform value = case cast value >>= cast . transform of
    Just changed -> changed
    Nothing -> gmapT (rewriteNames transform) value

data StandardOperator = ApplyToRight | ApplyToLeft | PipelineOp PipelineOperator | MapConstructor | AddField

standardOperators :: DynFlags -> Set.Set String -> [ImportDecl GhcPs] -> Map.Map String StandardOperator
standardOperators flags shadowed imports
    | xopt Extension.RebindableSyntax flags = Map.empty
    | otherwise =
        Map.fromList (concatMap resolve (applications ++ pipelines))
  where
    applications =
        [ ("$", ["Prelude"], ApplyToRight)
        , ("&", ["Data.Function"], ApplyToLeft)
        , ("<$>", ["Prelude", "Control.Applicative", "Data.Functor"], MapConstructor)
        , ("<*>", ["Prelude", "Control.Applicative"], AddField)
        ]
    pipelines =
        [ (".", ["Prelude", "Data.Function"], PipelineOp Compose)
        , (">>=", ["Prelude", "Control.Monad"], PipelineOp BindThen)
        , ("=<<", ["Prelude", "Control.Monad"], PipelineOp BindThrough)
        , (">=>", ["Control.Monad"], PipelineOp KleisliThen)
        , ("<=<", ["Control.Monad"], PipelineOp KleisliThrough)
        , (">>>", ["Control.Arrow", "Control.Category"], PipelineOp ArrowThen)
        , ("<<<", ["Control.Arrow", "Control.Category"], PipelineOp ArrowThrough)
        ]
    namedPrelude = any ((== "Prelude") . comesFrom) imports
    resolve (symbol, origins, operator) =
        [(symbol, operator) | Set.notMember symbol shadowed, known unqualified]
            ++ [(qualifier ++ "." ++ symbol, operator) | (qualifier, candidates) <- Map.toList byQualifier, known candidates]
      where
        known candidates = not (null candidates) && all (`elem` origins) candidates
        available = filter (brings symbol) imports
        unqualified =
            ["Prelude" | "Prelude" `elem` origins, xopt Extension.ImplicitPrelude flags, not namedPrelude]
                ++ [comesFrom import' | import' <- available, ideclQualified import' == NotQualified]
        byQualifier = Map.fromListWith (++) [(alias import', [comesFrom import']) | import' <- available]
    comesFrom :: ImportDecl GhcPs -> String
    comesFrom = moduleNameString . unLoc . ideclName
    alias :: ImportDecl GhcPs -> String
    alias import' = maybe (comesFrom import') (moduleNameString . unLoc) (ideclAs import')
    brings :: String -> ImportDecl GhcPs -> Bool
    brings symbol import' = case ideclImportList import' of
        Nothing -> True
        Just (interpretation, entries) ->
            let occurs = symbol `elem` map shortName (allOf @RdrName entries)
             in case interpretation of
                    Exactly -> occurs
                    EverythingBut -> not occurs

normalize :: Map.Map String StandardOperator -> LHsExpr GhcPs -> Either String Expr
normalize operators (L location expression) = do
    span' <- sourceSpan (locA location)
    normalizeExpression operators span' expression

sourceSpan :: SrcSpan -> Either String SourceSpan
sourceSpan location = case location of
    RealSrcSpan real _ -> Right (SourceSpan file start end)
      where
        file = unpackFS (srcSpanFile real)
        start = (srcSpanStartLine real, srcSpanStartCol real)
        end = (srcSpanEndLine real, srcSpanEndCol real)
    UnhelpfulSpan _ -> Left "expression has no real source span"

normalizeExpression :: Map.Map String StandardOperator -> SourceSpan -> HsExpr GhcPs -> Either String Expr
normalizeExpression operators span' expression =
    case expression of
        HsPar _ child -> within child
        ExprWithTySig _ child annotation -> Expr span' . flip TypeAnnotation (shown annotation) <$> within child
        HsPragE _ _ child -> within child
        HsAppType _ function annotation -> Expr span' . flip TypeApplication (shown annotation) <$> within function
        _ -> normalizeTerm operators span' expression
  where
    within = normalize operators

normalizeTerm :: Map.Map String StandardOperator -> SourceSpan -> HsExpr GhcPs -> Either String Expr
normalizeTerm operators span' expression =
    case expression of
        HsApp _ function argument -> apply span' <$> within function <*> within argument
        OpApp _ left operator right -> normalizeOperator operators span' (unLoc operator) <$> within left <*> within right
        HsLam _ variant matches -> node (lambdaForm span' variant matches)
        HsCase{} -> node Alternatives
        HsIf{} -> node Decision
        HsMultiIf{} -> node Decision
        HsDo{} -> node Sequence
        _ -> normalizeLeaf span' expression node
  where
    within = normalize operators
    children = concat (gmapQ directExpressions expression)
    node shape = Expr span' . shape <$> traverse within children

normalizeLeaf :: SourceSpan -> HsExpr GhcPs -> (([Expr] -> Form) -> Either String Expr) -> Either String Expr
normalizeLeaf span' expression node
    | Just value <- atomic expression = Right (Expr span' (Atom value))
    | compound expression = node (Compound shape)
    | otherwise = Left (concat [spanFile span', ":", line, ": unsupported expression ", shape])
  where
    shape = prettyShape expression
    line = show (fst (spanStart span'))

atomic :: HsExpr GhcPs -> Maybe String
atomic expression = case expression of
    HsVar _ name -> Just (displayName (unLoc name))
    HsOverLit{} -> display
    HsLit{} -> display
    HsOverLabel{} -> display
    HsIPVar{} -> display
    _ -> Nothing
  where
    display = Just (shown expression)

compound :: HsExpr GhcPs -> Bool
compound expression = case expression of
    HsLet{} -> True
    ExplicitList{} -> True
    ExplicitTuple{} -> True
    ExplicitSum{} -> True
    RecordCon{} -> True
    RecordUpd{} -> True
    HsGetField{} -> True
    HsProjection{} -> True
    NegApp{} -> True
    SectionL{} -> True
    SectionR{} -> True
    ArithSeq{} -> True
    HsStatic{} -> True
    _ -> False

lambdaForm :: SourceSpan -> HsLamVariant -> MatchGroup GhcPs (LHsExpr GhcPs) -> [Expr] -> Form
lambdaForm span' variant matches branches = case variant of
    LamSingle -> Lambda binders patterns branches
    _ -> Lambda binders (Just (maybe [] id patterns)) [Expr span' (Alternatives branches)]
  where
    (binders, patterns) = lambdaParameters matches

normalizeOperator :: Map.Map String StandardOperator -> SourceSpan -> HsExpr GhcPs -> Expr -> Expr -> Expr
normalizeOperator operators span' operator lhs rhs = case Map.lookup name operators of
    Just ApplyToRight -> apply span' lhs rhs
    Just ApplyToLeft -> apply span' rhs lhs
    Just (PipelineOp operation) -> combinePipeline span' operation lhs rhs
    Just MapConstructor | dataConstructor lhs -> Expr span' (ApplicativeFields lhs [rhs])
    Just AddField | ApplicativeFields constructor fields <- exprForm lhs -> Expr span' (ApplicativeFields constructor (fields ++ [rhs]))
    _ -> Expr span' (Operator name lhs rhs)
  where
    name = case operator of
        HsVar _ identifier -> displayName (unLoc identifier)
        other -> shown other

dataConstructor :: Expr -> Bool
dataConstructor expression = case exprForm expression of
    Atom name -> case reverse (takeWhile (/= '.') (reverse name)) of
        initial : _ -> isUpper initial || initial == ':'
        [] -> False
    TypeApplication term _ -> dataConstructor term
    _ -> False

directExpressions :: forall a. (Data a) => a -> [LHsExpr GhcPs]
directExpressions value
    | Just expression <- cast value = [expression]
    | Just (_ :: HsBind GhcPs) <- cast value = []
    | otherwise = concat (gmapQ directExpressions value)

allOf :: forall target input. (Typeable target, Data input) => input -> [target]
allOf value = maybe [] pure (cast value) ++ concat (gmapQ (allOf @target) value)

topOf :: forall target input. (Typeable target, Data input) => input -> [target]
topOf value = maybe (concat (gmapQ (topOf @target) value)) pure (cast value)

patternNames :: Pat GhcPs -> [String]
patternNames pattern' = case pattern' of
    VarPat _ name -> [shortName (unLoc name)]
    AsPat _ name _ -> [shortName (unLoc name)]
    _ -> []

bindingNames :: HsBind GhcPs -> [String]
bindingNames binding = case binding of
    FunBind{fun_id = name} -> [shortName (unLoc name)]
    PatBind{pat_lhs = bindingPattern} -> concatMap patternNames (allOf @(Pat GhcPs) bindingPattern)
    _ -> []

shortName :: RdrName -> String
shortName = occNameString . rdrNameOcc

displayName :: RdrName -> String
displayName name = case name of
    Qual qualifier _ -> moduleNameString qualifier ++ "." ++ shortName name
    _ -> shortName name

lambdaParameters :: MatchGroup GhcPs (LHsExpr GhcPs) -> ([String], Maybe [String])
lambdaParameters matches =
    let patterns = concatMap (unLoc . m_pats . unLoc) (unLoc (mg_alts matches))
        names = concatMap (concatMap patternNames . allOf @(Pat GhcPs)) patterns
     in (names, if all (isVariable . unLoc) patterns then Nothing else Just (map shown patterns))
  where
    isVariable VarPat{} = True
    isVariable _ = False

shown :: (Outputable a) => a -> String
shown = showSDocUnsafe . ppr

prettyShape :: (Data a) => a -> String
prettyShape = showConstr . toConstr
