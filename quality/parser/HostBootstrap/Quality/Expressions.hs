-- | Source-level expressions shared by the structural rules.
module HostBootstrap.Quality.Expressions (
    SourceSpan (..),
    ParsedModule (..),
    Region (..),
    Expr (..),
    Form (..),
    PipelineOperator (..),
    pipelineClass,
    combinePipeline,
    exprChildren,
    apply,
)
where

data SourceSpan = SourceSpan
    { spanFile :: FilePath
    , spanStart :: (Int, Int)
    , spanEnd :: (Int, Int)
    }
    deriving (Eq, Ord, Show)

data ParsedModule = ParsedModule
    { parsedName :: String
    , parsedRegions :: [Region]
    }
    deriving (Eq, Show)

data Region = Region
    { regionBinding :: String
    , regionLocalHelpers :: Int
    , regionExpression :: Expr
    }
    deriving (Eq, Show)

data Expr = Expr
    { exprSpan :: SourceSpan
    , exprForm :: Form
    }
    deriving (Eq, Show)

data Form
    = Atom String
    | Apply Expr [Expr]
    | Operator String Expr Expr
    | Pipeline PipelineOperator [Expr]
    | ApplicativeFields Expr [Expr]
    | Lambda [String] (Maybe [String]) [Expr]
    | Decision [Expr]
    | Alternatives [Expr]
    | Sequence [Expr]
    | Compound String [Expr]
    | TypeApplication Expr String
    | TypeAnnotation Expr String
    deriving (Eq, Show)

data PipelineOperator = Compose | BindThen | BindThrough | KleisliThen | KleisliThrough | ArrowThen | ArrowThrough
    deriving (Eq, Ord, Show)

data PipelineFamily = Composition | Bind | Kleisli | Arrow
    deriving (Eq, Show)

data Direction = Forward | Backward
    deriving (Eq, Show)

pipelineClass :: PipelineOperator -> (PipelineFamily, Direction)
pipelineClass Compose = (Composition, Backward)
pipelineClass BindThen = (Bind, Forward)
pipelineClass BindThrough = (Bind, Backward)
pipelineClass KleisliThen = (Kleisli, Forward)
pipelineClass KleisliThrough = (Kleisli, Backward)
pipelineClass ArrowThen = (Arrow, Forward)
pipelineClass ArrowThrough = (Arrow, Backward)

combinePipeline :: SourceSpan -> PipelineOperator -> Expr -> Expr -> Expr
combinePipeline span' operator left right = Expr span' (Pipeline operator stages)
  where
    chain expression = case exprForm expression of
        Pipeline inner items | inner == operator -> items
        _ -> [expression]
    stages = case operator of
        BindThen -> chain left ++ [right]
        _ -> left : chain right

exprChildren :: Expr -> [Expr]
exprChildren expression = case exprForm expression of
    Atom _ -> []
    Apply function arguments -> function : arguments
    Operator _ left right -> [left, right]
    Pipeline _ stages -> stages
    ApplicativeFields constructor fields -> constructor : fields
    Lambda _ _ body -> body
    Decision branches -> branches
    Alternatives branches -> branches
    Sequence statements -> statements
    Compound _ children -> children
    TypeApplication function _ -> [function]
    TypeAnnotation term _ -> [term]

apply :: SourceSpan -> Expr -> Expr -> Expr
apply span' function argument = Expr span' $ case exprForm function of
    Apply head' arguments -> Apply head' (arguments ++ [argument])
    _ -> Apply function [argument]
