-- | The common command parser used by the project and bare entry points.
module HostBootstrap.CLI.CommandLine (
    commandLineInfo,
    configureUtf8Output,
    runCommandLine,
)
where

import Control.Monad (join)
import Options.Applicative
import System.IO (hSetEncoding, stderr, stdout, utf8)

-- | Parse the closed list of commands chosen by the core and run the selected action.
runCommandLine :: String -> [Mod CommandFields (IO ())] -> IO ()
runCommandLine projectName commands =
    join (customExecParser (prefs showHelpOnEmpty) (commandLineInfo projectName commands))

commandLineInfo :: String -> [Mod CommandFields action] -> ParserInfo action
commandLineInfo projectName commands =
    info
        (hsubparser (mconcat commands) <**> helper)
        (fullDesc <> header (projectName ++ " - host bootstrap") <> progDesc description)
  where
    description =
        "Host-management commands for "
            ++ projectName
            ++ ". The command surface is fixed; projects extend it through the extension streams, not new verbs."

configureUtf8Output :: IO ()
configureUtf8Output = do
    hSetEncoding stdout utf8
    hSetEncoding stderr utf8
