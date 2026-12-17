-- | Structural measurements and the versioned readability rule catalog.
module HostBootstrap.Quality.Metrics (
    Rule (..),
    Severity (..),
    Role (..),
    RuleSpec (..),
    Measurement (..),
    Finding (..),
    metricVersion,
    ruleSpec,
    measure,
    expressionNodes,
    coreFindings,
    fingerprint,
) where

import Data.Aeson (Value, encode, toJSON)
import qualified Data.ByteString.Lazy as ByteString
import Data.List (elemIndex, nub, sortOn)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import qualified Data.Text as Text
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Expressions

data Rule = READ001 | READ002 | READ003 | READ004 | READ005 | READ006 | READ007 | READ008 | READ009 | READ010
    deriving (Bounded, Enum, Eq, Ord, Show)

data Severity = Advisory | Warning | Hard
    deriving (Eq, Ord, Show)

data Role = BindingBody | Argument | Callback | Alternative | Statement | ComputedField
    deriving (Eq, Ord, Show)

data RuleSpec = RuleSpec
    { metricName :: String
    , maxima :: Maybe (Int, Int)
    , suggestion :: String
    }
    deriving (Eq, Show)

data Measurement = Measurement
    { measuredRule :: Rule
    , measuredValue :: Int
    , severity :: Severity
    }
    deriving (Eq, Show)

data Finding = Finding
    { findingBinding :: String
    , findingRole :: Role
    , findingSpan :: SourceSpan
    , findingFingerprint :: Text.Text
    , findingMetrics :: [Measurement]
    }
    deriving (Eq, Show)

metricVersion :: Int
metricVersion = 1

ruleSpec :: Rule -> RuleSpec
ruleSpec READ001 = RuleSpec "inline_expression_nodes" (Just (30, 60)) "Name an intermediate operation or value."
ruleSpec READ002 = RuleSpec "computation_depth" (Just (3, 5)) "Extract a nested argument or transformation."
ruleSpec READ003 = RuleSpec "inline_decision_depth" (Just (2, 3)) "Name a branch handler or simplify repeated failure propagation."
ruleSpec READ004 = RuleSpec "callback_body_nodes" (Just (12, 24)) "Name the element or resource operation."
ruleSpec READ005 = RuleSpec "pipeline_stages" (Just (4, 7)) "Group related stages under a domain operation name."
ruleSpec READ006 = RuleSpec "substantial_nested_callbacks" Nothing "Name the inner element or resource operation."
ruleSpec READ007 = RuleSpec "substantial_inline_arguments" Nothing "Name the inline operations with independent responsibilities."
ruleSpec READ008 = RuleSpec "nonoverlapping_clone_occurrences" Nothing "Compare the repeated operations before sharing their implementation."
ruleSpec READ009 = RuleSpec "mixed_pipeline_classes" Nothing "Use an intermediate name to clarify a change in value flow."
ruleSpec READ010 = RuleSpec "helpers_behind_small_body" Nothing "Review whether the local helper names express useful boundaries."

measure :: Rule -> Int -> Maybe Measurement
measure rule observed = case maxima (ruleSpec rule) of
    Just (working, hard)
        | observed > hard -> Just (Measurement rule observed Hard)
        | observed > working -> Just (Measurement rule observed Warning)
        | otherwise -> Nothing
    Nothing -> Just (Measurement rule observed Advisory)

data Size = Size
    { inlineNodes :: Int
    , fullNodes :: Int
    , computationDepth :: Int
    , decisionDepth :: Int
    }

data Measured = Measured Role Expr Size [Measured]

coreFindings :: ParsedModule -> [Finding]
coreFindings = concatMap reportBinding . parsedRegions
  where
    reportBinding region = reports binding helpers tree ++ cloneReports binding tree
      where
        binding = regionBinding region
        helpers = regionLocalHelpers region
        tree = inspect BindingBody (regionExpression region)

reports :: String -> Int -> Measured -> [Finding]
reports binding helpers (Measured role expression sizes children) = first ++ mapMaybe discardCovered descendants
  where
    groups = map (reports binding 0) children
    descendants = concat groups
    metrics =
        [(READ001, inlineNodes sizes), (READ002, computationDepth sizes), (READ003, decisionDepth sizes)]
            ++ [(READ004, fullNodes sizes - 1) | role == Callback]
            ++ pipelineMetrics expression
            ++ advisories
    advisories =
        [(READ006, nested) | role == Callback, callbackSize sizes > substantial, nested > 0]
            ++ [(READ007, arguments) | arguments >= 2]
            ++ [(READ010, helpers) | helpers >= 5, fullNodes sizes <= 6]
    nested = sum (map nestedCallbacks children)
    arguments = case exprForm (unwrapped expression) of
        Apply{} -> length (filter largeArgument (drop 1 children))
        _ -> 0
    findings = [observed | (rule, value) <- metrics, Just observed <- [measure rule value]]
    distinct = filter (`notElem` concatMap findingMetrics descendants) findings
    first = [Finding binding role (exprSpan expression) (fingerprint expression) distinct | not (null distinct)]
    covering =
        [ observed
        | observed <- distinct
        , measuredRule observed `elem` [READ002, READ003]
        , let contributions = filter (any (any (coveredBy observed) . findingMetrics)) groups
        , length contributions == 1
        ]
    discardCovered finding = case filter (\observed -> not (any (`coveredBy` observed) covering)) (findingMetrics finding) of
        [] -> Nothing
        retained -> Just finding{findingMetrics = retained}

coveredBy :: Measurement -> Measurement -> Bool
coveredBy parent child = measuredRule parent == measuredRule child && severity parent >= severity child

expressionNodes :: Expr -> Int
expressionNodes expression = case inspect BindingBody expression of
    Measured _ _ sizes _ -> fullNodes sizes

inspect :: Role -> Expr -> Measured
inspect role expression = case exprForm expression of
    TypeApplication term _ -> wrapped term
    TypeAnnotation term _ -> wrapped term
    form -> Measured selected expression (sizeFor form sizes) children
  where
    selected = case exprForm expression of
        Lambda{} | role /= BindingBody -> Callback
        _ -> role
    children = map (uncurry inspect) (childRoles expression)
    sizes = [size | Measured _ _ size _ <- children]
    wrapped term = case inspect role term of
        Measured selectedRole _ size descendants -> Measured selectedRole expression size descendants

childRoles :: Expr -> [(Role, Expr)]
childRoles expression = case exprForm expression of
    Apply function arguments -> (Argument, function) : tagged Argument arguments
    Operator _ left right -> tagged Argument [left, right]
    Pipeline _ stages -> tagged Argument stages
    ApplicativeFields constructor fields -> (Argument, constructor) : tagged ComputedField fields
    Decision branches -> tagged Alternative branches
    Alternatives branches -> tagged Alternative branches
    Lambda _ _ bodies -> tagged Alternative bodies
    Sequence statements -> tagged Statement statements
    _ -> tagged ComputedField (exprChildren expression)
  where
    tagged role = map (\child -> (role, child))

sizeFor :: Form -> [Size] -> Size
sizeFor form children = Size inline total computation decisions
  where
    total = 1 + sum (map fullNodes children)
    inline = case form of
        Sequence{} -> maxChild inlineNodes
        Compound kind _ | kind `elem` ["ExplicitList", "RecordCon", "RecordUpd"], all shallow children -> breadth
        ApplicativeFields{} | all shallow children -> breadth
        Alternatives{} | all shallow children -> breadth
        _ -> 1 + sum (map inlineNodes children)
    computation =
        maxChild computationDepth + case form of
            Apply{} -> 1
            Operator{} -> 1
            Pipeline{} -> 1
            ApplicativeFields{} -> 1
            _ -> 0
    decisions =
        maxChild decisionDepth + case form of
            Decision{} -> 1
            Alternatives{} -> 1
            _ -> 0
    maxChild metric = maximum (0 : map metric children)
    breadth = 1 + maxChild inlineNodes
    shallow size = computationDepth size <= 1 && inlineNodes size <= 5

pipelineMetrics :: Expr -> [(Rule, Int)]
pipelineMetrics expression = case exprForm (unwrapped expression) of
    Pipeline _ stages -> (READ005, length stages) : [(READ009, distinct) | distinct > 1]
    _ -> []
  where
    distinct = length (nub (classes expression))
    classes child = case exprForm (unwrapped child) of
        Pipeline operator stages -> pipelineClass operator : concatMap classes stages
        _ -> []

unwrapped :: Expr -> Expr
unwrapped expression = case exprForm expression of
    TypeApplication term _ -> unwrapped term
    TypeAnnotation term _ -> unwrapped term
    _ -> expression

substantial :: Int
substantial = 12

callbackSize :: Size -> Int
callbackSize sizes = fullNodes sizes - 1

largeArgument :: Measured -> Bool
largeArgument (Measured role _ sizes _) = size > substantial
  where
    size = if role == Callback then callbackSize sizes else fullNodes sizes

nestedCallbacks :: Measured -> Int
nestedCallbacks expression@(Measured role _ _ children) =
    fromEnum (role == Callback && largeArgument expression) + sum (map nestedCallbacks children)

cloneReports :: String -> Measured -> [Finding]
cloneReports binding root = concatMap reportsFor (cloneScopes root)
  where
    reportsFor group = concatMap representatives (Map.toAscList (Map.fromListWith (++) [(key, [value]) | (key, value) <- group]))
    representatives (fingerprint', occurrences) =
        let selected = chooseNonoverlapping (sortOn occurrenceOrder occurrences)
            metric = Measurement READ008 (length selected) Advisory
         in [Finding binding role span' fingerprint' [metric] | length selected >= 2, (role, span') <- take 2 selected]
    occurrenceOrder (_, span') = (spanFile span', spanEnd span', spanStart span')

chooseNonoverlapping :: [(Role, SourceSpan)] -> [(Role, SourceSpan)]
chooseNonoverlapping = reverse . foldl retain []
  where
    retain selected candidate@(_, current) = case selected of
        (_, previous) : _ | spanFile previous == spanFile current, spanEnd previous > spanStart current -> selected
        _ -> candidate : selected

type Occurrence = (Text.Text, (Role, SourceSpan))

-- Pattern and statement boundaries can introduce new free-variable identities.
-- Compare within the surrounding scope, and start fresh at an unresolved boundary.
cloneScopes :: Measured -> [[Occurrence]]
cloneScopes root = candidates : concatMap cloneScopes boundaries
  where
    (candidates, boundaries) = within root
    within (Measured role expression sizes children) = (here ++ deeper, blocked)
      where
        here = [(digest value, (role, exprSpan expression)) | fullNodes sizes >= 8, Just value <- [cloneShape [] expression]]
        (deeper, blocked) = case exprForm (unwrapped expression) of
            Lambda{} -> ([], children)
            Decision{} -> ([], children)
            Alternatives{} -> ([], children)
            Sequence{} -> ([], children)
            Compound kind _ | kind `notElem` plainCompounds -> ([], children)
            _ -> (concatMap fst descendants, concatMap snd descendants)
        descendants = map within children

plainCompounds :: [String]
plainCompounds = ["ExplicitList", "NegApp"]

cloneShape :: [String] -> Expr -> Maybe Value
cloneShape binders expression = case exprForm expression of
    Atom name -> pure (toJSON ("reference" :: String, reference name))
    Operator name left right -> branch "operator" [reference name] [left, right]
    Lambda names Nothing body -> do
        content <- traverse (cloneShape (reverse names ++ binders)) body
        pure (toJSON ("lambda" :: String, length names, content))
    form -> do
        (category, details) <- cloneLabel form
        branch category details (exprChildren expression)
  where
    reference name = maybe ("free " ++ name) (("bound " ++) . show) (elemIndex name binders)
    branch :: String -> [String] -> [Expr] -> Maybe Value
    branch name attributes expressions = do
        content <- traverse (cloneShape binders) expressions
        pure (toJSON (name, attributes, content))

cloneLabel :: Form -> Maybe (String, [String])
cloneLabel form = case form of
    Apply{} -> Just ("apply", [])
    ApplicativeFields{} -> Just ("applicative-fields", [])
    Pipeline operator _ -> Just ("pipeline", [show operator])
    Compound kind _ | kind `elem` plainCompounds -> Just (kind, [])
    TypeApplication _ ty -> Just ("type-application", [ty])
    TypeAnnotation _ ty -> Just ("type-annotation", [ty])
    _ -> Nothing

digest :: Value -> Text.Text
digest = sha256Hex . ByteString.toStrict . encode

fingerprint :: Expr -> Text.Text
fingerprint = digest . structure
  where
    structure :: Expr -> Value
    structure expression = toJSON (label (exprForm expression), map structure (exprChildren expression))
    label :: Form -> (String, [String])
    label form = case form of
        Atom name -> ("atom", [name])
        Apply{} -> ("apply", [])
        Operator name _ _ -> ("operator", [name])
        Pipeline operator _ -> ("pipeline", [show operator])
        ApplicativeFields{} -> ("applicative-fields", [])
        Lambda names patterns _ -> ("lambda", names ++ maybe [] id patterns)
        Decision{} -> ("decision", [])
        Alternatives{} -> ("alternatives", [])
        Sequence{} -> ("sequence", [])
        Compound kind _ -> ("compound", [kind])
        TypeApplication _ ty -> ("type-application", [ty])
        TypeAnnotation _ ty -> ("type-annotation", [ty])
