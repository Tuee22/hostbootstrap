{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}

{- | The hostbootstrap-demo webservice API types.

'BudgetView' is the single response type the SPA renders and the e2e suite
asserts: the project's resource budget, the concurrent pod footprint, and
whether the pods fit. The budget is a fixed illustrative mirror (@demoBudget@) judged by
the compatibility 'fitsBudget'; it is not the bring-up cordon's admission verdict, which
the plan-indexed budget partition decides. The type is
the source the build-image bridge step reflects into PureScript (so the SPA's
types match the API by construction) and the JSON the @web@ service handler
(config-selected @service run@) returns.
-}
module HostBootstrapDemo.Web.Api (
    AcceleratorAddFailure (..),
    AcceleratorAddRequest (..),
    AcceleratorAddResult (..),
    BudgetView (..),
    addRequestId,
    acceleratorBadRequest,
    acceleratorUnavailable,
    budgetView,
    demoWebPod,
    mkAcceleratorAddRequest,
)
where

import Data.Aeson (FromJSON, ToJSON)
import Data.Text (Text)
import GHC.Generics (Generic)
import HostBootstrap.Cluster.Cordon (fitsBudget)
import qualified HostBootstrap.Config.Vocab as V

data AcceleratorAddRequest = AcceleratorAddRequest
    { requestId :: Text
    , left :: Float
    , right :: Float
    }
    deriving (Eq, Show, Generic, ToJSON, FromJSON)

data AcceleratorAddResult = AcceleratorAddResult
    { requestId :: Text
    , result :: Float
    , backend :: Text
    , artifactHash :: Text
    }
    deriving (Eq, Show, Generic, ToJSON, FromJSON)

data AcceleratorAddFailure = AcceleratorAddFailure
    { requestId :: Text
    , failureMessage :: Text
    , backend :: Text
    , artifactHash :: Text
    }
    deriving (Eq, Show, Generic, ToJSON, FromJSON)

acceleratorUnavailable :: Text -> AcceleratorAddFailure
acceleratorUnavailable rid =
    AcceleratorAddFailure
        { requestId = rid
        , failureMessage = "accelerator daemon unavailable"
        , backend = "unavailable"
        , artifactHash = ""
        }

acceleratorBadRequest :: Text -> Text -> AcceleratorAddFailure
acceleratorBadRequest rid msg =
    AcceleratorAddFailure
        { requestId = rid
        , failureMessage = msg
        , backend = "invalid-request"
        , artifactHash = ""
        }

mkAcceleratorAddRequest :: Text -> Float -> Float -> AcceleratorAddRequest
mkAcceleratorAddRequest rid leftVal rightVal =
    AcceleratorAddRequest
        { requestId = rid
        , left = leftVal
        , right = rightVal
        }

addRequestId :: AcceleratorAddRequest -> Text
addRequestId AcceleratorAddRequest{requestId = rid} = rid

{- | The webservice's one view: the config-driven served @message@ (the worked
example, the worked-demo phase), the demo budget, the concurrent web-pod footprint, and the
fits-within verdict.
-}
data BudgetView = BudgetView
    { message :: Text
    , cpu :: Int
    , memory :: Int
    , storage :: Int
    , podReplicas :: Int
    , podCpuLimit :: Int
    , podMemoryLimit :: Int
    , fits :: Bool
    }
    deriving (Eq, Show, Generic, ToJSON, FromJSON)

{- | The demo's declared budget (mirrors the host-level
@hostbootstrap-demo.dhall@: 6 cpu, 10 GiB, 80 GiB) as the vocabulary
'V.Budget'.
-}
demoBudget :: V.Budget
demoBudget = V.Budget 6 10 80

{- | The demo's single web-pod footprint (the @demoWeb@ schema-gen artifact),
shared with @Commands.demoArtifacts@ so the served 'BudgetView' and the reflected
schema cannot disagree.
-}
demoWebPod :: V.PodResources
demoWebPod = V.PodResources 2 1 1 1 2

-- | The demo's concurrent web-pod set (just the one 'demoWebPod').
demoPods :: [V.PodResources]
demoPods = [demoWebPod]

{- | The canonical budget view, parameterized by the config-driven served
@message@ (the worked-demo phase): the fits verdict is the compatibility 'fitsBudget'
result over the fixed illustrative @demoBudget@, so @GET /api/budget@ mirrors, and does not
decide, the bring-up cordon's admission.
-}
budgetView :: Text -> BudgetView
budgetView msg =
    BudgetView
        { message = msg
        , cpu = fromIntegral demoBudget.cpu
        , memory = fromIntegral demoBudget.memory
        , storage = fromIntegral demoBudget.storage
        , podReplicas = fromIntegral demoWebPod.replicas
        , podCpuLimit = fromIntegral demoWebPod.cpuLimit
        , podMemoryLimit = fromIntegral demoWebPod.memoryLimit
        , fits = either (const False) (const True) (fitsBudget demoBudget demoPods)
        }
