module Main (main) where

import Subject (increment, pause, settleSeconds, threshold)
import System.Environment (lookupEnv)
import System.IO (hPutStrLn, stderr)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

{- | Two cases: the designated one first checks that the canary variable the executor control sets in
its own environment never reached this process, then holds two assertions with distinct messages;
the other fails on every build so a baseline that is not healthy can be observed on a real
executable. The program also prints one diagnostic line on standard error, as a real test program
may, so an executor that looked for the summary anywhere but on standard output would not find it.
-}
main :: IO ()
main = do
    hPutStrLn stderr "a diagnostic the fixture program prints on standard error"
    defaultMain $
        testGroup
            "hostbootstrap-core"
            [ testGroup
                "MutationFixture"
                [ testCase "the designated case" $ do
                    lookupEnv "HOSTBOOTSTRAP_MUTATION_CANARY" >>= (@?= Nothing)
                    pause settleSeconds
                    increment 41 @?= 42
                    threshold 10 @?= True
                , testCase "the unhealthy baseline" $
                    assertFailure "this case fails on every build"
                ]
            ]
