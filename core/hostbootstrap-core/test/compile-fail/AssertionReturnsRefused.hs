module AssertionReturnsRefused where

import HostBootstrap.Harness (
    CaseResult (Refused),
    TestSuite (TestSuite),
 )

-- A project assertion can say only pass or fail: its type is AssertionVerdict, so it
-- cannot label itself a refusal, which is the engine's classification.
selfLabelledRefusal :: TestSuite
selfLabelledRefusal =
    TestSuite
        (pure (Right ()))
        (\_ _ -> pure ())
        []
        (\_ _ -> pure (Refused "self-labelled"))
        (pure ())
