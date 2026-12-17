module Main (main) where

import RoutedServiceContractSpec (droppedEngineResultRefused, uncoveredRouteRefused)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [ testGroup
                "RoutedServiceSpec"
                [ testGroup "admission" [uncoveredRouteRefused]
                , testGroup "closure" [droppedEngineResultRefused]
                ]
            ]
