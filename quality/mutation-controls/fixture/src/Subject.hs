{- | The subject of the isolated mutation executor controls.

Every line is reviewed data: a mutation definition names one of them whole, and each variant
must compile warning-free, so nothing here is imported for the sake of a single line.
-}
module Subject (increment, threshold, describe, settleSeconds, pause) where

import Control.Concurrent (threadDelay)

-- | The successor of a number.
increment :: Int -> Int
increment x = x + 1

-- | Whether a reading reaches the alarm level.
threshold :: Int -> Bool
threshold reading = reading >= 10

-- | A name for a count. No case exercises it, so a change to it survives.
describe :: Int -> String
describe count
    | count < 0 = "negative"
    | count == 0 = "none"
    | otherwise = "some"

-- | Seconds the subject waits before it answers.
settleSeconds :: Int
settleSeconds = 0

-- | Wait for the given number of seconds.
pause :: Int -> IO ()
pause seconds = threadDelay (seconds * 1000000)
