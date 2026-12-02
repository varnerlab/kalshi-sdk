# Streaming

The websocket feed, and the reason this package exists.

Kalshi serves the price history of a market long after it settles, and serves the
order book only as it stands now. A book that was not recorded at the time cannot
be recovered afterwards, from this API or any other. The REST endpoints under
**Endpoints** read the book as a snapshot; this is how you record it as it
changes.

## Snapshot, then deltas

On subscribing you get one `orderbook_snapshot` per market, holding every price
level. After that you get a stream of `orderbook_delta` messages, each saying
that at one price, on one side, the resting size changed by a signed amount. Add
them in order and you have the book at any moment in between.

A delta is therefore meaningless on its own: it is a change relative to a state
you must already hold.

## Sequence numbers are load bearing

Every message carries a `seq` that counts the messages of one subscription. A
gap means a message was lost, and the local book is wrong from that point on —
and stays wrong **silently**, because each later delta assumes a state you no
longer have.

[`KalshiStream`](@ref) detects the gap, hands it to your
[`on_sequence_gap`](@ref) callbacks as a [`KalshiSequenceError`](@ref), and asks
the exchange for a fresh snapshot. It does not throw: a recorder that stopped on
every gap would record less than one that marked them.

Register `on_sequence_gap` on anything that records. The span between a gap and
the snapshot that follows it is a hole in your data, and writing it down is what
separates a dataset you can publish from one whose gaps are unknown.

## Building a stream

```julia
client = load_client();

stream = connect_market_stream(client;
    channels = ["orderbook_delta", "trade"],
    market_tickers = ["KXBTCD-26DEC31-T100000"],
    update_interval_ms = 0);

on_orderbook_snapshot(stream, event -> write_snapshot(event));
on_orderbook_delta(stream, event -> write_delta(event));
on_trade(stream, event -> write_trade(event));
on_sequence_gap(stream, gap -> write_gap(gap));

start!(stream);
wait(stream);          # a recorder script ends here
```

Each callback receives one `Dict` holding `type`, `sid`, `seq`,
`sending_ts_ms`, `recv_ts_ns`, and the message body under `msg`. The envelope
comes with it on purpose: the sequence number and the two timestamps belong in
the record as much as the prices do. `sending_ts_ms` is when Kalshi put the
message on the wire and `recv_ts_ns` is when it reached you, and the difference
between them is the only latency measurement you will get.

## Conflation

`update_interval_ms = 0` sends every change. `100` or `1000` conflates the
changes of a window into one delta per price level.

Real-time is right for a handful of markets. Across hundreds, conflate: a
real-time subscription to more markets than you can read ends in a dropped
connection. The semantics shift when you do — a conflated delta carries the net
change over the window, so the clock can move differently and the message count
no longer matches the number of individual book changes.

```@docs
KalshiStream
connect_market_stream
```

## Callbacks

```@docs
on_orderbook_snapshot
on_orderbook_delta
on_trade
on_ticker
on_fill
on_sequence_gap
```

## Subscriptions and control

```@docs
subscribe!
unsubscribe!
start!
stop!
isrunning
```

[`isrunning`](@ref) reports the background task, not the data. A websocket can
die without closing, leaving the task alive and nothing arriving, which looks
exactly like a quiet market. A recorder that must not miss anything watches the
time since the last message instead.

## Recording a stream to disk

[`connect_recorder`](@ref) and [`record!`](@ref) write a stream to disk for as
long as they are left running. `scripts/record.jl` is the entry point meant to
be run detached, and `scripts/watchdog.jl` reports on a run in progress.

```@docs
KalshiRecorder
connect_recorder
record!
```

Messages are written **verbatim**, one JSON object per line, into hourly files
that are gzipped on rotation. Nothing is parsed into columns. That is a
deliberate choice rather than an unfinished one: past order books are
unrecoverable, so the cost of settling a columnar schema first is measured in
permanently lost days, while converting raw JSONL to Arrow later is an ordinary
local transform. Raw capture is the decision that can be revisited.

Three files come out of a run:

| path | what |
| --- | --- |
| `data/<label>-YYYY-MM-DDTHH.jsonl.gz` | one line per message, the callback envelope plus a wall-clock `recv_time` |
| `events.jsonl` | sequence gaps, rotations, lifecycle, and heartbeats — the facts the data cannot state |
| `heartbeat.json` | overwritten every few seconds; what the watchdog reads |

The library's own warnings — a dropped connection and its reconnect, an
exchange error — go to `stderr` rather than to `events.jsonl`, so a detached
run should redirect it:

```sh
nohup julia --project=. scripts/record.jl > recordings/stderr.log 2>&1 &
```

Stop it with `kill -INT`, not `kill -9`: an interrupt closes and compresses the
open hour, while a hard kill loses the final gzip block.
