# =============================================================================
# KalshiSDK | the recorder
# =============================================================================
# Writes a websocket stream to disk, unattended, for as long as it is left
# running. Three kinds of file come out of it:
#
#   data/<label>-YYYY-MM-DDTHH.jsonl(.gz)  one line per message, one file per hour
#   events.jsonl                           what happened to the recording itself:
#                                          starts, stops, rotations, sequence gaps,
#                                          connects, disconnects, and failures
#   heartbeat.json                         overwritten; the watchdog reads it
#
# Each line of a data file is the envelope the stream callbacks receive, plus a
# wall-clock receive time. The message body is kept whole, in the units the
# exchange sent, and nothing is parsed into columns. The line is not the bytes
# the exchange sent: the stream parses each message and the recorder writes the
# parsed message out again, so the key order and the spacing are our own.
#
# Not parsing into columns is deliberate: past order books are unrecoverable,
# so the cost of deciding a columnar schema is measured in permanently lost
# days. JSONL converts to Arrow or Parquet later as a purely local transform,
# which is a decision that can be revisited. Writing a schema first is a
# decision that cannot.
#
# A data file is never replaced. The hourly file is closed and handed to gzip
# on rotation, gzip is run without its overwrite flag, and a run that starts in
# an hour which already has an archive writes a new file beside that archive,
# named <label>-YYYY-MM-DDTHH-part2.jsonl. See _data_path_for_hour.
#
# gzip is shelled out to, not linked, so this adds no dependency to
# Project.toml -- a fabricated UUID has already cost this project two working
# sessions, and a compression library is not worth that risk when /usr/bin/gzip
# is right there.
# =============================================================================
# --- TYPES BELOW HERE ----------------------------------------------------------------------------------------- #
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
- `label::String`: the prefix on each data file.
- `heartbeat_seconds::Float64`: how often the heartbeat is rewritten and the data file flushed.
- `heartbeat_path::String`: the path of `heartbeat.json`.
- `events_path::String`: the path of `events.jsonl`.
- `data_io::Union{Nothing,IO}`: the open data file of the current hour, or `nothing` when no hour is open.
- `data_path::Union{Nothing,String}`: the path of that data file.
- `events_io::Union{Nothing,IO}`: the open event log, or `nothing` when the recorder is stopped.
- `hour_stamp::String`: the hour of the open data file, e.g. `"2026-12-01T14"`. A message that arrives in a different hour rotates the file.
- `stream::Union{Nothing,KalshiStream}`: the stream, once [`record!`](@ref) has started it.
- `counters::Dict{String,Int}`: messages in total and by type, sequence gaps, rotations, write errors, and empty snapshots.
- `started_at::DateTime`: when [`record!`](@ref) was last called, in UTC.
- `running::Bool`: whether the record loop is still going.

### Constructors
- `KalshiRecorder(client::KalshiClient, market_tickers::Vector{String}, channels::Vector{String}, update_interval_ms::Int, output_dir::String, label::String, heartbeat_seconds::Float64)`: returns a recorder with no open files and no stream. Use [`connect_recorder`](@ref), which checks the arguments and creates the directories.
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

    function KalshiRecorder(client::KalshiClient, market_tickers::Vector{String},
        channels::Vector{String}, update_interval_ms::Int, output_dir::String,
        label::String, heartbeat_seconds::Float64)

        # build the recorder empty, then set each field by name, so that each
        # value can be checked against its field by reading one line -
        recorder = new();

        recorder.client = client;
        recorder.market_tickers = market_tickers;
        recorder.channels = channels;
        recorder.update_interval_ms = update_interval_ms;

        recorder.output_dir = output_dir;
        recorder.label = label;
        recorder.heartbeat_seconds = heartbeat_seconds;
        recorder.heartbeat_path = joinpath(output_dir, "heartbeat.json");
        recorder.events_path = joinpath(output_dir, "events.jsonl");

        # no file is open until record! opens one -
        recorder.data_io = nothing;
        recorder.data_path = nothing;
        recorder.events_io = nothing;
        recorder.hour_stamp = "";

        recorder.stream = nothing;
        recorder.counters = Dict{String,Int}(
            "messages" => 0,
            "gaps" => 0,
            "rotations" => 0,
            "write_errors" => 0,
        );
        recorder.started_at = now(UTC);
        recorder.running = false;

        return recorder;
    end
end

# --- TYPES ABOVE HERE ----------------------------------------------------------------------------------------- #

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
    _data_path_for_hour(recorder::KalshiRecorder, stamp::String) -> String

The path of the data file to write for the hour `stamp`, chosen so that no file
already on disk is replaced.

The usual name is `<label>-<stamp>.jsonl`. Two things can already be on disk
under that name when a recorder starts:

- **The plain file**, left by a run that crashed inside this hour. The plain file is opened for appending, so the old lines stay and the new lines follow them.
- **The archive** `<label>-<stamp>.jsonl.gz`, left by a run that was stopped cleanly inside this hour. A plain file of the same name would later be compressed onto the archive, so we move to `<label>-<stamp>-part2.jsonl`, then `-part3`, until a name has no archive.

The second case destroyed data before this function existed: a recorder that
was stopped and started again in one hour compressed its new file over the
archive of the first run.
"""
function _data_path_for_hour(recorder::KalshiRecorder, stamp::String)::String

    directory = joinpath(recorder.output_dir, "data");
    path = joinpath(directory, "$(recorder.label)-$(stamp).jsonl");

    # move to the next part for as long as the name already has an archive -
    part = 1;
    while (isfile(path * ".gz") == true)
        part += 1;
        path = joinpath(directory, "$(recorder.label)-$(stamp)-part$(part).jsonl");
    end

    return path;
end

"""
    _ends_mid_line(path::String) -> Bool

Whether the file at `path` ends in the middle of a line: the file holds
something, and its last byte is not a newline. A recorder that was killed while
it wrote a line leaves its data file this way. `false` for a file that does not
exist or is empty.
"""
function _ends_mid_line(path::String)::Bool

    if (isfile(path) == false || filesize(path) == 0)
        return false;
    end

    # read the last byte of the file -
    io = open(path, "r");
    seekend(io);
    skip(io, -1);
    last_byte = read(io, UInt8);
    close(io);

    return last_byte != UInt8('\n');
end

"""
    _compress!(path::String; background::Bool = true)

Hand a closed data file to `gzip`, which replaces `path` with `path.gz`.

JSON of this shape compresses by roughly twelve to one, which is the difference
between a recording that fits on this disk and one that does not.

`background = true` does not wait, which is what a mid-run rotation wants: the
next hour's messages are already arriving and must not queue behind a
compression. **`background = false` waits, and the shutdown path must use it**,
so that the final hour is an archive by the time [`stop!`](@ref) returns.

**`gzip` is run without its `-f` flag, on purpose.** With `-f`, `gzip` replaces
an archive that already exists, and an archive is recorded data. Without `-f`,
`gzip` refuses, and the plain file stays where it is. The `gzip` process also
reads its standard input from nowhere, so `gzip` cannot stop to ask a question.

A failure to compress is logged when `background = false`, and is otherwise
ignored: the uncompressed file is still the data, and losing a recording to a
gzip problem would be absurd. With `background = true` nobody waits for `gzip`,
so a failure there is not seen; the plain file it leaves behind is the sign.
"""
function _compress!(path::String; background::Bool = true)

    if (isfile(path) == false)
        return nothing;
    end

    try
        command = pipeline(`gzip $(path)`; stdin = devnull, stdout = devnull, stderr = devnull);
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

An event that arrives when the event log is closed, which a late callback can
cause after [`stop!`](@ref), is dropped.

Mutates `recorder` through the file handle.
"""
function _log_event!(recorder::KalshiRecorder, level::String, event::String, details::Dict)

    if (isnothing(recorder.events_io) == true)
        return nothing;
    end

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
[`_data_path_for_hour`](@ref) picks the name of the new file so that nothing
already on disk is replaced. Mutates `recorder`.
"""
function _open_hour!(recorder::KalshiRecorder, stamp::String)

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

    # "a" appends, so the lines of a run that crashed inside this hour are kept.
    # A run that was killed in the middle of a write left its last line without
    # an end, and our first line must not be joined onto that torn line -
    path = _data_path_for_hour(recorder, stamp);
    torn = _ends_mid_line(path);
    recorder.data_io = open(path, "a");
    if (torn == true)
        println(recorder.data_io);
    end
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
function _record_message!(recorder::KalshiRecorder, event::Dict)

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
    _note_empty_snapshot!(recorder::KalshiRecorder, event::Dict)

Record an event when an order book snapshot arrives carrying no price levels.

An empty snapshot has two causes, and the snapshot alone does not say which:

- **Nobody has an order in the market.** A thin market, or one that has just opened, sends an empty snapshot when you subscribe, and goes on to send deltas.
- **The market was determined.** The exchange sends an empty snapshot and removes the market from the subscription, with no separate notice. No message arrives for that market again.

So the event is named for what was seen, `empty_snapshot`, and not for either
cause. It is worth a line in the event log because the second cause is otherwise
invisible: the recorder stays connected and healthy, and a recording that lost a
market this way looks exactly like a recording of a quiet market. To tell the
two apart afterwards, look for messages on the same market after the event, or
read the status of the market with [`MyKalshiGetMarketEndpointModel`](@ref).

Mutates `recorder` through the event log and the counters.
"""
function _note_empty_snapshot!(recorder::KalshiRecorder, event::Dict)

    body = get(event, "msg", nothing);
    if (isa(body, Dict) == false)
        return nothing;
    end

    # count the price levels on both ladders, under the current spelling of the
    # websocket snapshot and under the older one -
    levels = 0;
    for key ∈ ["yes_dollars_fp", "no_dollars_fp", "yes", "no"]

        ladder = get(body, key, nothing);
        if (isa(ladder, AbstractArray) == true)
            levels += length(ladder);
        end
    end

    if (levels > 0)
        return nothing;
    end

    ticker = get(body, "market_ticker", "unknown");
    recorder.counters["empty_snapshots"] = get(recorder.counters, "empty_snapshots", 0) + 1;

    _log_event!(recorder, "warn", "empty_snapshot", Dict{String,Any}(
        "market_ticker" => ticker,
        "note" => "a snapshot with no price levels: either nobody has an order in the " *
            "market, or the market was determined and removed from the subscription. " *
            "Messages on this market after this event mean the first.",
    ));

    return nothing;
end

"""
    _record_snapshot!(recorder::KalshiRecorder, event::Dict)

The callback for an order book snapshot: write the snapshot to the data file,
and note it in the event log when it is empty. Mutates `recorder`.
"""
function _record_snapshot!(recorder::KalshiRecorder, event::Dict)

    _record_message!(recorder, event);
    _note_empty_snapshot!(recorder, event);

    return nothing;
end

"""
    _record_gap!(recorder::KalshiRecorder, gap::KalshiSequenceError)

The callback for a sequence gap: count the gap and write it to the event log. A
gap is a fact about the recording that the data files cannot state, which is why
the gap goes to the event log. Mutates `recorder`.
"""
function _record_gap!(recorder::KalshiRecorder, gap::KalshiSequenceError)

    recorder.counters["gaps"] += 1;
    _log_event!(recorder, "warn", "sequence_gap", Dict{String,Any}(
        "channel" => gap.channel,
        "sid" => gap.sid,
        "expected" => gap.expected,
        "received" => gap.received,
    ));

    return nothing;
end

"""
    _write_heartbeat!(recorder::KalshiRecorder)

Overwrite the heartbeat file with the current counters.

Written to a temporary name and then renamed onto the heartbeat, because the
watchdog may read the heartbeat at any moment and a half-written file would look
like a dead recorder. A rename within one directory replaces the old file in one
step, so the watchdog sees either the old heartbeat or the new one and never a
partial one.

Mutates `recorder` through the data file flush.
"""
function _write_heartbeat!(recorder::KalshiRecorder)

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

    stream_running = false;
    if (isnothing(recorder.stream) == false)
        stream_running = isrunning(recorder.stream);
    end

    data_file = "";
    if (isnothing(recorder.data_path) == false)
        data_file = basename(recorder.data_path);
    end

    beat = Dict{String,Any}(
        "time" => string(now(UTC)),
        "unix" => time(),
        "pid" => getpid(),
        "started" => string(recorder.started_at),
        "uptime_seconds" => round(time() - datetime2unix(recorder.started_at); digits = 1),
        "running" => recorder.running,
        "stream_running" => stream_running,
        "markets" => collect(recorder.market_tickers),
        "data_file" => data_file,
        "counters" => recorder.counters,
    );

    temporary = recorder.heartbeat_path * ".tmp";
    try
        write(temporary, JSON.json(beat, 2) * "\n");

        # rename replaces the heartbeat in one step. mv(...; force = true) is not
        # used here: on Julia 1.9 it removes the old file before it moves the new
        # one, and the watchdog can look in between and find no heartbeat -
        Base.Filesystem.rename(temporary, recorder.heartbeat_path);
    catch exception
        @warn "Could not write the heartbeat" exception = exception;
    end

    return nothing;
end

"""
    _close_data_file!(recorder::KalshiRecorder; background::Bool)

Close the data file of the open hour and hand the file to `gzip`. Does nothing
when no hour is open. `background` is passed to [`_compress!`](@ref): `false`
waits for `gzip` to finish. Mutates `recorder`.
"""
function _close_data_file!(recorder::KalshiRecorder; background::Bool)

    if (isnothing(recorder.data_io) == true)
        return nothing;
    end

    # clear the field first, so that a second call finds nothing to close -
    data_io = recorder.data_io;
    recorder.data_io = nothing;

    try
        close(data_io);
    catch exception
        @warn "Could not close the data file cleanly" exception = exception;
    end
    _compress!(recorder.data_path; background = background);

    return nothing;
end

"""
    _close_event_log!(recorder::KalshiRecorder)

Write the final `stopped` event, with the counters of the run, and close the
event log. Does nothing when the event log is already closed. Mutates
`recorder`.
"""
function _close_event_log!(recorder::KalshiRecorder)

    if (isnothing(recorder.events_io) == true)
        return nothing;
    end

    _log_event!(recorder, "info", "stopped", Dict{String,Any}(
        "counters" => recorder.counters,
        "uptime_seconds" => round(time() - datetime2unix(recorder.started_at); digits = 1),
    ));

    events_io = recorder.events_io;
    recorder.events_io = nothing;
    try
        close(events_io);
    catch exception
        @warn "Could not close the event log cleanly" exception = exception;
    end

    return nothing;
end

"""
    _stop_at_exit!(recorder::KalshiRecorder)

Close the files of the recorder when the Julia process exits while
[`record!`](@ref) is still running. [`record!`](@ref) registers this function
with `atexit`.

This is how `Ctrl-C` and `kill` end a recording cleanly. Julia ends a script
that receives an interrupt signal or a terminate signal, and runs the `atexit`
functions on the way out. A `try` block around the record loop cannot do this
job: in a script the interrupt never arrives as an exception.

**Nothing in this function may wait**, which is why it does not call
[`stop!`](@ref). Julia runs an `atexit` function on top of whichever task the
signal interrupted. That task cannot continue, so waiting for it, as
[`stop!`](@ref) waits for the task of the stream, never ends. A wait also lets
the other tasks run, and the record loop then wakes into a half-closed
recorder. So this function only closes files:

- The stream is not stopped. The process is exiting, and the connection ends with the process. The last heartbeat therefore still reports the stream as running, beside `running = false` for the recorder.
- The `gzip` program is started and not waited for. The `gzip` program runs as a process of its own and finishes after Julia has gone.

Does nothing when the recorder has already stopped, which is the case on every
ordinary exit after [`record!`](@ref) returned. Mutates `recorder`.
"""
function _stop_at_exit!(recorder::KalshiRecorder)

    if (recorder.running == false)
        return nothing;
    end
    recorder.running = false;

    # the last heartbeat must say that the recorder stopped. The watchdog reads
    # the heartbeat, and a last heartbeat that says "running" reads as a
    # recorder that died. Writing the heartbeat writes files and waits for nothing -
    _write_heartbeat!(recorder);

    _log_event!(recorder, "warn", "process_exiting", Dict{String,Any}(
        "note" => "the Julia process is exiting while the recorder runs, " *
            "e.g. after Ctrl-C or kill"));

    _close_data_file!(recorder; background = true);
    _close_event_log!(recorder);

    return nothing;
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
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
- `output_dir::String`: where to write. `data/` and the logs are created under it. Run one recorder at a time in a directory: two recorders that run together would write the same `heartbeat.json` and, with the same `label`, the same data file. Give each recorder that runs beside another a directory of its own.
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

    return KalshiRecorder(client, tickers, String.(collect(channels)), update_interval_ms,
        output_dir, label, Float64(heartbeat_seconds));
end

"""
    record!(recorder::KalshiRecorder; duration_seconds::Union{Nothing,Real} = nothing) -> KalshiRecorder

Record until interrupted, until `duration_seconds` has passed, or until the
stream fails.

**This blocks.** It is meant to be the whole of a detached process:

```
mkdir -p recordings
nohup julia --project=. scripts/record.jl > recordings/stderr.log 2>&1 &
```

The warnings of the library, such as an error message from the exchange, go to
stderr, so redirecting stderr to a file is how those warnings are kept. The
structured events go to `events.jsonl` regardless.

**`Ctrl-C` and `kill` stop the recording cleanly.** Julia ends a script that
receives an interrupt signal (`Ctrl-C`, `kill -INT`) or a terminate signal
(`kill`), and on the way out the recorder closes the open hour, hands it to
`gzip`, and writes a `process_exiting` event and a final `stopped` event. In the
REPL, `Ctrl-C` arrives as an `InterruptException` instead: `record!` writes an
`interrupted` event, stops the stream, closes the files, and returns. Julia
delivers that exception to whichever task is running, so in the REPL a second
`Ctrl-C` is sometimes needed.

A `kill -9` cannot be caught by any program: the lines written since the last
heartbeat are lost, and the open hour stays an uncompressed `.jsonl` file, which
the next run in the same hour appends to. A hangup signal also ends Julia with
no shutdown, which is why the recorder is started under `nohup`.

**A failure of the stream stops the recording and is thrown.** A key the
exchange refuses, or a key that cannot sign, stops the stream for good, so
`record!` writes a `stream_failed` event, closes the files, and throws the error. A
dropped connection is not a failure: the stream reconnects, and `record!` writes
a `disconnected` event and a `connected` event, which mark the span in which
nothing was recorded.

The record loop wakes once every `heartbeat_seconds`, so a failure of the
stream is noticed within one heartbeat.

### Arguments
- `recorder::KalshiRecorder`: the recorder, from [`connect_recorder`](@ref).
- `duration_seconds::Union{Nothing,Real}`: stop after this long. `nothing` records until interrupted.

### Returns
- `KalshiRecorder`: the recorder, stopped, with its final counters.

### Throws
- `KalshiError`: when the exchange refuses the key, at the handshake or in an error message on the stream.
- `ArgumentError`: when the private key cannot sign the handshake.
"""
function record!(recorder::KalshiRecorder;
    duration_seconds::Union{Nothing,Real} = nothing)::KalshiRecorder

    # close the files when the process is ended by Ctrl-C or kill. The function
    # registered here does nothing once record! has stopped the recorder itself -
    atexit(() -> _stop_at_exit!(recorder));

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

    # every data message goes to the data file -
    on_orderbook_snapshot(stream, event -> _record_snapshot!(recorder, event));
    on_orderbook_delta(stream, event -> _record_message!(recorder, event));
    on_trade(stream, event -> _record_message!(recorder, event));
    on_ticker(stream, event -> _record_message!(recorder, event));
    on_fill(stream, event -> _record_message!(recorder, event));

    # what happens to the stream itself goes to the event log. Nothing is
    # recorded between a disconnect and the connect after it, and the two events
    # are what mark that span -
    on_sequence_gap(stream, gap -> _record_gap!(recorder, gap));
    on_connect(stream, stream_url -> _log_event!(recorder, "info", "connected",
        Dict{String,Any}("stream_url" => stream_url)));
    on_disconnect(stream, reason -> _log_event!(recorder, "warn", "disconnected",
        Dict{String,Any}("reason" => reason)));

    start!(stream);

    # the moment to stop at, when a duration was given -
    deadline = nothing;
    if (isnothing(duration_seconds) == false)
        deadline = time() + Float64(duration_seconds);
    end

    try
        while (recorder.running == true)

            # sleep one heartbeat, or until the deadline when the deadline is sooner -
            pause = recorder.heartbeat_seconds;
            if (isnothing(deadline) == false)
                pause = min(pause, max(deadline - time(), 0.0));
            end
            sleep(pause);

            # stop!(recorder) was called from another task while we slept. The
            # recorder is already shutting down, so leave the loop quietly -
            if (recorder.running == false)
                break;
            end

            _write_heartbeat!(recorder);

            # the stream reconnects on its own after a dropped connection, so a
            # stream that is not running here has stopped for good. Nothing more
            # will be recorded, and a process that stayed alive would look
            # healthy. Throw the error of the stream, to be handled with every
            # other error at the end of this function -
            if (isrunning(stream) == false)

                if (isnothing(stream.failure) == true)
                    throw(ErrorException("the stream stopped without reporting an error"));
                end
                throw(stream.failure);
            end

            if (isnothing(deadline) == false && time() >= deadline)
                _log_event!(recorder, "info", "duration_reached", Dict{String,Any}(
                    "duration_seconds" => duration_seconds));
                break;
            end
        end
    catch exception

        # an interrupt is a request to stop, not an error, whether the interrupt
        # arrived in this task or in the task of the stream. Write the interrupt
        # down and return through the ordinary shutdown -
        if (isa(exception, InterruptException) == true)
            _log_event!(recorder, "info", "interrupted", Dict{String,Any}());
            return stop!(recorder);
        end

        # anything else is an error: write it down, shut down, and throw it -
        event_name = "record_loop_failed";
        if (exception === stream.failure)
            event_name = "stream_failed";
        end
        _log_event!(recorder, "error", event_name, Dict{String,Any}(
            "message" => _redact_credentials(sprint(showerror, exception))));

        stop!(recorder);
        rethrow();
    end

    return stop!(recorder);
end

"""
    stop!(recorder::KalshiRecorder) -> KalshiRecorder

Stop recording and close everything down in order: the stream first, then the
open hour, which is flushed, closed, and compressed.

Safe to call more than once: a second call finds nothing open and does nothing
but rewrite the heartbeat. The normal return, the error path, and the exit of
the process all come through here.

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

    # wait for gzip here, so that the final hour is an archive by the time this
    # function returns -
    _close_data_file!(recorder; background = false);
    _close_event_log!(recorder);

    return recorder;
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
