# =============================================================================
# KalshiSDK | the recorder
# =============================================================================
# Writes a websocket stream to disk, unattended, for as long as it is left
# running. Three kinds of file come out of it:
#
#   data/<ticker-set>-YYYY-MM-DDTHH.jsonl(.gz)  one line per message
#   events.jsonl                                 gaps, rotations, heartbeats
#   heartbeat.json                               overwritten; the watchdog reads it
#
# Messages are written **verbatim**, as the envelope the stream callbacks
# receive, plus a wall-clock receive time. Nothing is parsed into columns here.
# That is deliberate: past order books are unrecoverable, so the cost of
# deciding a columnar schema is measured in permanently lost days. Raw JSONL
# keeps every byte the exchange sent and converts to Arrow or Parquet later as
# a purely local transform, which is a decision that can be revisited. Writing
# a schema first is a decision that cannot.
#
# The hourly file is closed and handed to gzip on rotation. gzip is shelled out
# to rather than linked, so this adds no dependency to Project.toml -- a
# fabricated UUID has already cost this project two working sessions, and a
# compression library is not worth that risk when /usr/bin/gzip is right there.
# =============================================================================
# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
"""
    _hour_stamp(moment::DateTime) -> String

The hour a record belongs to, as `"2026-12-01T14"`. Files rotate when this
changes, so a crash costs at most the current hour and no single file grows
without bound.
"""
function _hour_stamp(moment::DateTime)::String

    return format(moment, dateformat"yyyy-mm-dd\THH");
end

"""
    _compress!(path::String; background::Bool = true)

Hand a closed data file to `gzip`.

JSON of this shape compresses by roughly twelve to one, which is the difference
between a recording that fits on this disk and one that does not.

`background = true` does not wait, which is what a mid-run rotation wants: the
next hour's messages are already arriving and must not queue behind a
compression. **`background = false` waits, and the shutdown path must use it.**
A detached `gzip` is a child of this process, so exiting immediately after
spawning it kills it before it finishes and leaves the final hour uncompressed —
which is exactly what happened the first time a recorder was stopped.

A failure to compress is logged and otherwise ignored: the uncompressed file is
still the data, and losing a recording to a gzip problem would be absurd.
"""
function _compress!(path::String; background::Bool = true)

    if (isfile(path) == false)
        return nothing;
    end

    try
        command = pipeline(`gzip -f $(path)`; stdout = devnull, stderr = devnull);
        if (background == true)
            run(command; wait = false);
        else
            run(command);
        end
    catch exception
        @warn "Could not compress $(path); leaving it uncompressed" exception = exception;
    end

    return nothing;
end

"""
    _log_event!(recorder::KalshiRecorder, level::String, event::String, details::Dict)

Append one line to the event log and flush it.

The event log is flushed on every write and the data log is not. A recorder
that dies takes its last buffered messages with it, which is a known and
acceptable loss; but the event that explains *why* it died is the one line that
must survive, so that one is never buffered.

Mutates `recorder` through the file handle and the counters.
"""
function _log_event!(recorder, level::String, event::String, details::Dict)

    record = Dict{String,Any}(
        "time" => string(now(UTC)),
        "level" => level,
        "event" => event,
    );
    for (key, value) ∈ details
        record[key] = value;
    end

    try
        println(recorder.events_io, JSON.json(record));
        flush(recorder.events_io);
    catch exception
        @warn "Could not write to the event log" exception = exception;
    end

    return nothing;
end

"""
    _open_hour!(recorder::KalshiRecorder, stamp::String)

Close the open data file, send it to gzip, and open the one for `stamp`.
Mutates `recorder`.
"""
function _open_hour!(recorder, stamp::String)

    # close and compress the hour that just ended -
    if (isnothing(recorder.data_io) == false)
        try
            close(recorder.data_io);
        catch exception
            @warn "Could not close the data file cleanly" exception = exception;
        end
        # a rotation must not stall the next hour's messages -
        _compress!(recorder.data_path; background = true);
        _log_event!(recorder, "info", "rotated", Dict{String,Any}(
            "closed" => basename(recorder.data_path),
            "messages_total" => recorder.counters["messages"],
        ));
    end

    path = joinpath(recorder.output_dir, "data", "$(recorder.label)-$(stamp).jsonl");
    recorder.data_io = open(path, "a");
    recorder.data_path = path;
    recorder.hour_stamp = stamp;
    recorder.counters["rotations"] += 1;

    return nothing;
end

"""
    _record_message!(recorder::KalshiRecorder, event::Dict)

Write one message to the data file, rotating first when the hour has turned.

The line is the callback envelope as it arrived — `type`, `sid`, `seq`,
`sending_ts_ms`, `recv_ts_ns` and the whole `msg` — plus `recv_time`, a
wall-clock UTC timestamp. `recv_ts_ns` is a monotonic counter and says nothing
about when a record was made once the process has exited, which is why the
wall clock is added rather than substituted.

Mutates `recorder`.
"""
function _record_message!(recorder, event::Dict)

    stamp = _hour_stamp(now(UTC));
    if (stamp != recorder.hour_stamp)
        _open_hour!(recorder, stamp);
    end

    record = Dict{String,Any}("recv_time" => string(now(UTC)));
    for (key, value) ∈ event
        record[key] = value;
    end

    try
        println(recorder.data_io, JSON.json(record));
    catch exception
        recorder.counters["write_errors"] += 1;
        _log_event!(recorder, "error", "write_failed", Dict{String,Any}(
            "message" => sprint(showerror, exception)));
        return nothing;
    end

    recorder.counters["messages"] += 1;

    kind = get(event, "type", "unknown");
    key = "messages_" * string(kind);
    recorder.counters[key] = get(recorder.counters, key, 0) + 1;

    return nothing;
end

"""
    _note_if_settled!(recorder::KalshiRecorder, event::Dict)

Record an event when a snapshot arrives carrying no price levels.

That is how the exchange says a market has been determined: it sends an empty
`orderbook_snapshot` and **removes the market from the subscription, with no
separate notice**. Nothing else announces it. The recorder stays connected and
healthy, the stream keeps reporting that it is running, and no message ever
arrives again.

A recording that loses a market this way looks exactly like a recording of a
quiet market, which is why it is worth a line in the event log: afterwards, the
difference between "nothing happened" and "there was nothing left to happen" is
not recoverable from the data.

Mutates `recorder` through the event log and the counters.
"""
function _note_if_settled!(recorder, event::Dict)

    body = get(event, "msg", nothing);
    if (isa(body, Dict) == false)
        return nothing;
    end

    levels = 0;
    for key ∈ ["yes_dollars_fp", "no_dollars_fp", "yes", "no"]
        ladder = get(body, key, nothing);
        isa(ladder, AbstractArray) && (levels += length(ladder));
    end

    if (levels > 0)
        return nothing;
    end

    ticker = get(body, "market_ticker", "unknown");
    recorder.counters["settled_snapshots"] =
        get(recorder.counters, "settled_snapshots", 0) + 1;

    _log_event!(recorder, "warn", "market_settled", Dict{String,Any}(
        "market_ticker" => ticker,
        "note" => "an empty snapshot means the market was determined and removed " *
            "from the subscription; no further messages will arrive for it",
    ));

    return nothing;
end

"""
    _write_heartbeat!(recorder::KalshiRecorder)

Overwrite the heartbeat file with the current counters.

Written to a temporary name and then moved, because the watchdog may read it at
any moment and a half-written file would look like a dead recorder. A move
within one directory is atomic, so the watchdog sees either the old heartbeat
or the new one and never a partial one.

Mutates `recorder` through the data file flush.
"""
function _write_heartbeat!(recorder)

    # the data file is flushed here rather than per message: once every
    # heartbeat bounds how much a crash can lose, without paying for a syscall
    # on every delta of a busy market -
    if (isnothing(recorder.data_io) == false)
        try
            flush(recorder.data_io);
        catch exception
            @warn "Could not flush the data file" exception = exception;
        end
    end

    beat = Dict{String,Any}(
        "time" => string(now(UTC)),
        "unix" => time(),
        "pid" => getpid(),
        "started" => string(recorder.started_at),
        "uptime_seconds" => round(time() - datetime2unix(recorder.started_at); digits = 1),
        "running" => recorder.running,
        "stream_running" => isnothing(recorder.stream) == false && isrunning(recorder.stream),
        "markets" => collect(recorder.market_tickers),
        "data_file" => isnothing(recorder.data_path) ? "" : basename(recorder.data_path),
        "counters" => recorder.counters,
    );

    temporary = recorder.heartbeat_path * ".tmp";
    try
        open(temporary, "w") do io
            println(io, JSON.json(beat, 2));
        end
        mv(temporary, recorder.heartbeat_path; force = true);
    catch exception
        @warn "Could not write the heartbeat" exception = exception;
    end

    return nothing;
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    mutable struct KalshiRecorder

A websocket stream being written to disk. Build one with
[`connect_recorder`](@ref) and run it with [`record!`](@ref).

### Fields
- `client::KalshiClient`: the credentials and the hosts.
- `market_tickers::Vector{String}`: the markets being recorded.
- `channels::Vector{String}`: the channels being recorded.
- `update_interval_ms::Int`: `0` records every change to the book; `100` or `1000` conflate.
- `output_dir::String`: the directory holding `data/`, `events.jsonl`, and `heartbeat.json`.
- `label::String`: the prefix on each data file, so one directory can hold several runs.
- `heartbeat_seconds::Float64`: how often the heartbeat is rewritten and the data file flushed.
- `stream::Union{Nothing,KalshiStream}`: the stream, once [`record!`](@ref) has started it.
- `counters::Dict{String,Int}`: messages by type, gaps, rotations, and write errors.
- `running::Bool`: whether the record loop is still going.
"""
mutable struct KalshiRecorder

    # what to record -
    client::KalshiClient
    market_tickers::Vector{String}
    channels::Vector{String}
    update_interval_ms::Int

    # where it goes -
    output_dir::String
    label::String
    heartbeat_seconds::Float64
    heartbeat_path::String
    events_path::String

    # open files, and the hour they belong to -
    data_io::Union{Nothing,IO}
    data_path::Union{Nothing,String}
    events_io::Union{Nothing,IO}
    hour_stamp::String

    # the stream and the running state -
    stream::Union{Nothing,KalshiStream}
    counters::Dict{String,Int}
    started_at::DateTime
    running::Bool
end

"""
    connect_recorder(client::KalshiClient; market_tickers, channels = ["orderbook_delta", "trade"],
        update_interval_ms::Int = 0, output_dir::String = "recordings",
        label::String = "kalshi", heartbeat_seconds::Real = 15) -> KalshiRecorder

Build a [`KalshiRecorder`](@ref). This creates the output directories but opens
no connection and writes no data: call [`record!`](@ref) to start.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the hosts.
- `market_tickers`: the markets to record. Required, and recording nothing is refused rather than treated as recording everything.
- `channels`: the channels to record. `"orderbook_delta"` is the book and `"trade"` the public tape.
- `update_interval_ms::Int`: `0` records every change to the book. `100` or `1000` conflate a window into one delta per price level, which is what a subscription to many markets needs.
- `output_dir::String`: where to write. `data/` and the logs are created under it.
- `label::String`: the prefix on each hourly data file.
- `heartbeat_seconds::Real`: how often to rewrite the heartbeat and flush the data file. This also bounds how much a crash can lose.

### Returns
- `KalshiRecorder`: the recorder, not yet running.

### Throws
- `ArgumentError`: when `market_tickers` is empty, or `update_interval_ms` is not one of `0`, `100`, `1000`.

### Example
```julia
client = load_client();

recorder = connect_recorder(client;
    market_tickers = ["KXBTCD-26DEC31-T100000"],
    output_dir = "recordings/btc");

record!(recorder);   # blocks until interrupted
```
"""
function connect_recorder(client::KalshiClient; market_tickers,
    channels = ["orderbook_delta", "trade"], update_interval_ms::Int = 0,
    output_dir::String = "recordings", label::String = "kalshi",
    heartbeat_seconds::Real = 15)::KalshiRecorder

    tickers = String.(collect(market_tickers));
    if (isempty(tickers) == true)
        throw(ArgumentError("connect_recorder needs at least one market ticker. " *
            "Recording no markets is not the same as recording every market, and the " *
            "exchange will not send anything for an empty subscription."));
    end

    if (in(update_interval_ms, [0, 100, 1000]) == false)
        throw(ArgumentError("update_interval_ms must be 0, 100, or 1000, got " *
            "$(update_interval_ms). 0 sends every change to the book; the others conflate."));
    end

    mkpath(joinpath(output_dir, "data"));

    counters = Dict{String,Int}(
        "messages" => 0, "gaps" => 0, "rotations" => 0, "write_errors" => 0,
    );

    return KalshiRecorder(client, tickers, String.(collect(channels)), update_interval_ms,
        output_dir, label, Float64(heartbeat_seconds),
        joinpath(output_dir, "heartbeat.json"), joinpath(output_dir, "events.jsonl"),
        nothing, nothing, nothing, "", nothing, counters, now(UTC), false);
end

"""
    record!(recorder::KalshiRecorder; duration_seconds::Union{Nothing,Real} = nothing) -> KalshiRecorder

Record until interrupted, or until `duration_seconds` has passed.

**This blocks.** It is meant to be the whole of a detached process:

```
nohup julia --project=. scripts/record.jl > recordings/stderr.log 2>&1 &
```

The library's own warnings — a disconnection and its reconnect, an exchange
error — go to stderr, so redirecting it is how those are kept. The structured
events go to `events.jsonl` regardless.

`Ctrl-C` is handled: the stream is stopped, the open hour is closed and
compressed, and a final `stopped` event is written. A gzip file whose writer
was killed outright loses its last block, so the interrupt path matters.

### Arguments
- `recorder::KalshiRecorder`: the recorder, from [`connect_recorder`](@ref).
- `duration_seconds::Union{Nothing,Real}`: stop after this long. `nothing` records until interrupted.

### Returns
- `KalshiRecorder`: the recorder, stopped, with its final counters.

### Throws
- `KalshiError`: when the exchange rejects the connection outright, e.g. a bad signature. A dropped connection is not this: it reconnects.
"""
function record!(recorder::KalshiRecorder;
    duration_seconds::Union{Nothing,Real} = nothing)::KalshiRecorder

    recorder.started_at = now(UTC);
    recorder.running = true;
    recorder.events_io = open(recorder.events_path, "a");
    _open_hour!(recorder, _hour_stamp(now(UTC)));

    _log_event!(recorder, "info", "started", Dict{String,Any}(
        "markets" => recorder.market_tickers,
        "channels" => recorder.channels,
        "update_interval_ms" => recorder.update_interval_ms,
        "pid" => getpid(),
        "output_dir" => recorder.output_dir,
    ));

    stream = connect_market_stream(recorder.client; channels = recorder.channels,
        market_tickers = recorder.market_tickers,
        update_interval_ms = recorder.update_interval_ms);
    recorder.stream = stream;

    # every data message is written verbatim. A gap is recorded as an event too,
    # because it is a fact about the recording that the data cannot state -
    on_orderbook_snapshot(stream, function (event)
        _record_message!(recorder, event);
        _note_if_settled!(recorder, event);
        return nothing;
    end);
    on_orderbook_delta(stream, event -> _record_message!(recorder, event));
    on_trade(stream, event -> _record_message!(recorder, event));
    on_ticker(stream, event -> _record_message!(recorder, event));
    on_fill(stream, event -> _record_message!(recorder, event));

    on_sequence_gap(stream, function (gap)
        recorder.counters["gaps"] += 1;
        _log_event!(recorder, "warn", "sequence_gap", Dict{String,Any}(
            "channel" => gap.channel, "sid" => gap.sid,
            "expected" => gap.expected, "received" => gap.received));
        return nothing;
    end);

    start!(stream);

    deadline = isnothing(duration_seconds) == true ? nothing :
        time() + Float64(duration_seconds);
    was_running = true;

    try
        while (recorder.running == true)

            sleep(recorder.heartbeat_seconds);
            _write_heartbeat!(recorder);

            # a stream that stopped on its own is worth an event: the loop below
            # keeps the process alive, so without this it would look healthy -
            alive = isrunning(stream);
            if (alive != was_running)
                _log_event!(recorder, alive == true ? "info" : "error",
                    alive == true ? "stream_resumed" : "stream_stopped",
                    Dict{String,Any}("stream_running" => alive));
                was_running = alive;
            end

            if (isnothing(deadline) == false && time() >= deadline)
                _log_event!(recorder, "info", "duration_reached", Dict{String,Any}(
                    "duration_seconds" => duration_seconds));
                break;
            end
        end
    catch exception
        if (isa(exception, InterruptException) == true)
            _log_event!(recorder, "info", "interrupted", Dict{String,Any}());
        else
            _log_event!(recorder, "error", "record_loop_failed", Dict{String,Any}(
                "message" => sprint(showerror, exception)));
            stop!(recorder);
            rethrow();
        end
    end

    return stop!(recorder);
end

"""
    stop!(recorder::KalshiRecorder) -> KalshiRecorder

Stop recording and close everything down in order: the stream first, then the
open hour, which is flushed, closed, and compressed.

Safe to call more than once, which matters because both the interrupt path and
the normal return path come through here.

### Arguments
- `recorder::KalshiRecorder`: the recorder to stop.

### Returns
- `KalshiRecorder`: the recorder, with its final counters.
"""
function stop!(recorder::KalshiRecorder)::KalshiRecorder

    recorder.running = false;

    if (isnothing(recorder.stream) == false)
        try
            stop!(recorder.stream);
        catch exception
            @warn "The stream did not stop cleanly" exception = exception;
        end
    end

    _write_heartbeat!(recorder);

    if (isnothing(recorder.data_io) == false)
        try
            close(recorder.data_io);
        catch exception
            @warn "Could not close the data file cleanly" exception = exception;
        end
        # and a shutdown must wait for it: the process is about to exit, and a
        # detached gzip dies with its parent -
        _compress!(recorder.data_path; background = false);
        recorder.data_io = nothing;
    end

    if (isnothing(recorder.events_io) == false)
        _log_event!(recorder, "info", "stopped", Dict{String,Any}(
            "counters" => recorder.counters,
            "uptime_seconds" => round(time() - datetime2unix(recorder.started_at); digits = 1),
        ));
        try
            close(recorder.events_io);
        catch exception
            @warn "Could not close the event log cleanly" exception = exception;
        end
        recorder.events_io = nothing;
    end

    return recorder;
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
