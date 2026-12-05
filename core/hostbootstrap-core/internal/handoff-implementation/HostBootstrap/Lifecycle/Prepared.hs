{-# LANGUAGE OverloadedStrings #-}

{- | The durable half of a prepare, owned below both the session machinery that
records it and the reconcile machinery that consumes it.

'HostBootstrap.Lifecycle.Session' runs the prepare compare-and-swap and
'HostBootstrap.Reconcile' mints the prepared operation/preconditions pair, but
the module dependency runs @Session -> Authority -> Reconcile@, so neither can
name a type the other owns.  The evidence therefore lives here, in the one
module both can import (§ EE).

'PreparedGate' hides its constructor and exposes ordinary coordinate readers.
The local production producer, @Lifecycle.Session.withPreparedGate@, checks the
open journal permit, open session, operation registration, broker generation,
live fence and recorded phase. It publishes the unknown phase transactionally,
re-reads the committed operation record and only then mints the gate. The journal
version comes from that record. For a routed child, @gateFor@ inside
@Lifecycle.FrameExecutor.admitFrameNodeGate@ reconstructs the gate after verifying
the signed package, plan, frame, session, operation and bound effect.

'HostBootstrap.Reconcile.withPreparedOperation' checks the gate's coordinates
against the plan-derived operation descriptor before probing dependencies.
-}
module HostBootstrap.Lifecycle.Prepared (
    -- * The gate
    PreparedGate,
    preparedGatePlan,
    preparedGateOperation,
    preparedGateSession,
    preparedGateFence,
    preparedGateAttempt,
    preparedGateJournalVersion,
    preparedGateFields,
    preparedGateCommitment,

    -- * Record encoding
    encodeFields,
    decodeFields,
) where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Digest (frameWire, sha256Hex)
import HostBootstrap.Lifecycle.Prepared.Internal (
    PreparedGate,
    preparedGateAttempt,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
 )

-- ---------------------------------------------------------------------------
-- Record encoding

{- | The six fields a gate commits to, in the one order every committer uses.

Two backends projected these fields independently and then hashed them
differently — one length-framed and digested, the other joined with a colon —
so one question had two answers, differing where nobody compared them. The
projection lives beside the gate because the gate is what it is about.
-}
preparedGateFields :: PreparedGate -> [Text]
preparedGateFields gate =
    [ preparedGatePlan gate
    , preparedGateOperation gate
    , preparedGateSession gate
    , Text.pack (show (preparedGateFence gate))
    , Text.pack (show (preparedGateAttempt gate))
    , Text.pack (show (preparedGateJournalVersion gate))
    ]

{- | The one commitment to a prepared gate.

Length-framed and digested rather than joined with a separator: a separator that
can appear inside a field admits two different gates with the same commitment,
and the fields here include an operation key and a session name that this
library does not constrain to exclude one. Framing removes the question rather
than answering it per-field.
-}
preparedGateCommitment :: PreparedGate -> Text
preparedGateCommitment gate =
    sha256Hex
        ( ByteString.concat
            (map (frameWire . TextEncoding.encodeUtf8) ("hostbootstrap/prepared-gate/v1" : preparedGateFields gate))
        )

{- | Join fields with tabs and encode their exact UTF-8 spelling.

For a nonempty list of delimiter-free fields, 'decodeFields' recovers that list.
This encoder does not validate fields: admission belongs to the producer. An
empty list and a singleton empty field both encode as empty bytes.
-}
encodeFields :: [Text] -> ByteString
encodeFields = TextEncoding.encodeUtf8 . Text.intercalate "\t"

{- | Decode UTF-8 strictly and split on tabs without trimming.

Invalid UTF-8 yields the record readers' existing empty-list failure sentinel.
-}
decodeFields :: ByteString -> [Text]
decodeFields = either (const []) (Text.splitOn "\t") . TextEncoding.decodeUtf8'
