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

on_orderbook_snapshot(stream, event -> println("snapshot  ", event["msg"]["market_ticker"]));
on_orderbook_delta(stream, event -> println("delta     ", event["msg"]));
on_trade(stream, event -> println("trade     ", event["msg"]));
on_sequence_gap(stream, gap -> println("gap on ", gap.channel, ": expected ",
    gap.expected, ", received ", gap.received));

start!(stream);
wait(stream);          # blocks until stop!(stream), or until the stream fails
```

Each callback receives one `Dict` holding `type`, `sid`, `seq`,
`sending_ts_ms`, `recv_ts_ns`, and the message body under `msg`. The envelope
comes with it on purpose: the sequence number and the two timestamps belong in
the record as much as the prices do. The `sending_ts_ms` field is when Kalshi put the
message on the wire and `recv_ts_ns` is when it reached you, and the difference
between them is the only latency measurement you will get.

## Reconnects and failures

The stream reconnects on its own after a dropped connection, and after the
exchange closes a connection. The wait before each attempt starts at one second
and doubles to a ceiling of thirty, and goes back to one second once a
connection has delivered a message. Register [`on_connect`](@ref) and
[`on_disconnect`](@ref) to learn of each one: nothing arrives between a
disconnect and the connect after it, so that span is a hole in the data.

One kind of failure stops the stream for good: a key the exchange refuses, or a
private key that cannot sign. The same key fails the same way on every attempt,
so the stream does not retry. The error is kept in `stream.failure`,
[`isrunning`](@ref) returns `false`, and `wait(stream)` throws.

## Conflation

The setting `update_interval_ms = 0` sends every change. A setting of `100` or `1000` conflates the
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
on_connect
on_disconnect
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
long as they are left running. The `scripts/record.jl` script is the entry point meant to
be run detached, and `scripts/watchdog.jl` reports on a run in progress.

```@docs
KalshiRecorder
connect_recorder
record!
```

Each message is written as one JSON object per line, into hourly files that
are gzipped on rotation. The message body is kept whole, in the units the
exchange sent, and nothing is parsed into columns. That is a deliberate choice
rather than an unfinished one: past order books are unrecoverable, so the cost
of settling a columnar schema first is measured in permanently lost days, while
converting raw JSONL to Arrow later is an ordinary local transform. Raw capture
is the decision that can be revisited.

Three kinds of file come out of a run:

| path | what |
| --- | --- |
| `data/<label>-YYYY-MM-DDTHH.jsonl.gz` | one line per message, the callback envelope plus a wall-clock `recv_time` |
| `events.jsonl` | what happened to the recording itself: starts and stops, rotations, sequence gaps, connects and disconnects, empty snapshots, and failures |
| `heartbeat.json` | overwritten every few seconds; what the watchdog reads |

A data file is never replaced. A recorder that is stopped and started again
inside one hour writes `data/<label>-YYYY-MM-DDTHH-part2.jsonl` beside the
archive of the first run, then `-part3`, and so on. A recorder that starts after
a `kill -9` appends to the uncompressed `.jsonl` file the killed run left for
that hour. The killed run can leave a last line that is cut short, so skip a
line that does not parse when you read the file back.

Run one recorder at a time in an output directory. Two recorders that run
together need a directory each, because both write `heartbeat.json` and
`events.jsonl` there.

An `empty_snapshot` event marks an order book snapshot with no price levels.
Either nobody has an order in that market, or the market was determined and the
exchange removed it from the subscription. Messages on the same market after the
event mean the first.

The warnings of the library, such as an error message from the exchange, go to
`stderr` and not to `events.jsonl`, so a detached run should redirect `stderr`
to a file:

```sh
nohup julia --project=. scripts/record.jl > recordings/stderr.log 2>&1 &
```

Stop the recorder with `kill` or `kill -INT`, not `kill -9`. A plain kill or an
interrupt closes the open hour and hands it to `gzip`. After `kill -9`, the
lines written since the last heartbeat are lost, and the open hour stays an
uncompressed `.jsonl` file, which the next run in the same hour appends to.
