{-# LANGUAGE OverloadedStrings #-}

{- | The routed fixture service: a small note service the routed service proof deploys and drives.

It answers three routes, writes down what it saw, and judges nothing.  The state directory holds
the dispatch table it serves (@routes.txt@), a readiness marker (@ready@), one journal line per
request (@journal.ndjson@) and one line per stored note (@notes.ndjson@).  Both logs exist, empty,
before the marker does, so a run that stored nothing reads back as nothing and not as a missing
file.  The proof reads those files through a separate container, so the record of what reached
the service is the service's own and never the client's.  A request is journaled with the route
template it matched, or @<unmatched>@, the status it got, and the host, user agent and run token
it carried.
-}
module Main (main) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Data.Aeson (decode, encode, object, withObject, (.:), (.=))
import Data.Aeson.Types (parseMaybe)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Lazy as Lazy
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as Encoding
import Data.Text.Encoding.Error (lenientDecode)
import Network.HTTP.Types (Status, hContentType, hHost, hUserAgent, status200, status201, status404, status422, statusCode)
import Network.Wai (Application, Request, pathInfo, requestHeaders, requestMethod, responseLBS, strictRequestBody)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setBeforeMainLoop, setPort)
import System.Environment (lookupEnv)
import System.Exit (die)
import System.FilePath ((</>))

-- | The dispatch table: one @METHOD /template@ per served route.
routes :: [Text]
routes = ["GET /", "POST /api/notes", "GET /api/notes/:id"]

main :: IO ()
main = do
    deployment <- lookupEnv "HOSTNAME" >>= maybe (die "HOSTNAME is not set") (pure . Text.pack)
    state <- fromMaybe "/state" <$> lookupEnv "ROUTED_STATE"
    notes <- newIORef []
    lock <- newMVar ()
    ByteString.writeFile (state </> "routes.txt") (Encoding.encodeUtf8 (Text.unlines routes))
    mapM_ (\name -> ByteString.appendFile (state </> name) "") ["journal.ndjson", "notes.ndjson"]
    runSettings
        (setBeforeMainLoop (ByteString.writeFile (state </> "ready") "") (setPort 8080 defaultSettings))
        (application deployment state notes lock)

application :: Text -> FilePath -> IORef [(Int, Text)] -> MVar () -> Application
application deployment state notes lock request respond = do
    (route, status, body, kind) <- dispatch state notes lock request
    let header name = maybe "" (Encoding.decodeUtf8With lenientDecode) (lookup name (requestHeaders request))
        line = object ["route" .= route, "status" .= statusCode status, "host" .= header hHost, "agent" .= header hUserAgent, "token" .= header "x-routed-token", "deployment" .= deployment]
    withMVar lock (\() -> ByteString.appendFile (state </> "journal.ndjson") (Lazy.toStrict (encode line <> "\n")))
    respond (responseLBS status [(hContentType, kind), ("x-routed-deployment", Encoding.encodeUtf8 deployment)] body)

dispatch :: FilePath -> IORef [(Int, Text)] -> MVar () -> Request -> IO (Text, Status, Lazy.ByteString, ByteString.ByteString)
dispatch state notes lock request = case (requestMethod request, pathInfo request) of
    ("GET", []) -> pure ("GET /", status200, Lazy.fromStrict (Encoding.encodeUtf8 page), "text/html; charset=utf-8")
    ("POST", ["api", "notes"]) -> do
        body <- strictRequestBody request
        case decode body >>= parseMaybe (withObject "note" (.: "text")) of
            Just text | not (Text.null (Text.strip text)) -> do
                ident <- atomicModifyIORef' notes (\stored -> let next = length stored + 1 in ((next, text) : stored, next))
                let token = maybe "" (Encoding.decodeUtf8With lenientDecode) (lookup "x-routed-token" (requestHeaders request))
                withMVar lock (\() -> ByteString.appendFile (state </> "notes.ndjson") (Lazy.toStrict (encode (object ["token" .= token, "text" .= text]) <> "\n")))
                pure ("POST /api/notes", status201, encode (object ["id" .= ident]), json)
            _ -> pure ("POST /api/notes", status422, encode (object ["error" .= ("blank note" :: Text)]), json)
    ("GET", ["api", "notes", ident]) -> do
        stored <- readIORef notes
        pure $ case lookup (readNumber ident) stored of
            Just text -> ("GET /api/notes/:id", status200, encode (object ["id" .= readNumber ident, "text" .= text]), json)
            Nothing -> ("GET /api/notes/:id", status404, encode (object ["error" .= ("no such note" :: Text)]), json)
    _ -> pure ("<unmatched>", status404, encode (object ["error" .= ("not found" :: Text)]), json)
  where
    json = "application/json"
    readNumber :: Text -> Int
    readNumber ident = case reads (Text.unpack ident) of
        [(number, "")] -> number
        _ -> 0

-- | The one page: a labelled input, a Save button and the list of notes this browser stored.
page :: Text
page =
    Text.unlines
        [ "<!doctype html>"
        , "<html lang=\"en\"><head><meta charset=\"utf-8\"><title>Routed notes</title><link rel=\"icon\" href=\"data:,\"></head>"
        , "<body><h1>Routed notes</h1>"
        , "<label for=\"note\">Note</label> <input id=\"note\" type=\"text\"> <button type=\"button\" id=\"save\">Save</button>"
        , "<ul id=\"notes\"></ul>"
        , "<script>"
        , "const list = document.getElementById('notes');"
        , "const ids = () => JSON.parse(localStorage.getItem('ids') || '[]');"
        , "const show = async (id) => {"
        , "  const response = await fetch('/api/notes/' + id);"
        , "  const note = await response.json();"
        , "  const item = document.createElement('li');"
        , "  item.textContent = note.text;"
        , "  list.appendChild(item);"
        , "};"
        , "ids().forEach(show);"
        , "document.getElementById('save').addEventListener('click', async () => {"
        , "  const input = document.getElementById('note');"
        , "  const response = await fetch('/api/notes', {method: 'POST', headers: {'content-type': 'application/json'}, body: JSON.stringify({text: input.value})});"
        , "  if (response.status !== 201) return;"
        , "  const created = await response.json();"
        , "  localStorage.setItem('ids', JSON.stringify(ids().concat([created.id])));"
        , "  input.value = '';"
        , "  await show(created.id);"
        , "});"
        , "</script></body></html>"
        ]
