# =============================================================================
# KalshiSDK | the websocket stream
# =============================================================================
# Real-time market data over the Kalshi websocket. Endpoint: /trade-api/ws/v2
#
# This is the part of the package that matters most for recording. Kalshi serves
# the price history of a market long after it settles, and serves the order book
# only as it stands now. A book that was not recorded at the time cannot be
# recovered afterwards, from this API or any other, so the book has to be
# captured as it changes.
#
# The protocol is a snapshot followed by deltas. On subscribing you get one
# orderbook_snapshot per market, with every price level, and after that a stream
# of orderbook_delta messages, each saying that at one price, on one side, the
# resting size changed by a signed amount. Add them in order and you have the
# book at any moment in between.
#
# Which makes the sequence numbers load bearing. Every message carries a `seq`
# that counts the messages of one subscription. A gap means a message was lost,
# and the local book is wrong from that point on -- and stays wrong silently,
# because each later delta assumes a state you no longer have. The stream below
# detects the gap, hands it to you as a KalshiSequenceError, and asks the
# exchange for a fresh snapshot. A recorder should write the gap down: the span
# between the gap and the snapshot is a hole in the data, and a dataset whose
# holes are documented is usable where one with unknown holes is not.
# =============================================================================
import HTTP.WebSockets: open as ws_open, send as ws_send, receive as ws_receive

# --- CONSTANTS BELOW HERE ------------------------------------------------------------------------------------- #
# the path of the websocket, which is also what the handshake signs -
const _KALSHI_WS_PATH = "/trade-api/ws/v2";

# how a reconnect backs off -
const _RECONNECT_BASE_SECONDS = 1.0;
const _RECONNECT_MAX_SECONDS = 30.0;
const _RECONNECT_MULTIPLIER = 2.0;

# --- CONSTANTS ABOVE HERE ------------------------------------------------------------------------------------- #

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
"""
    KalshiStream

A websocket connection to the Kalshi real-time feed. Build one with
[`connect_market_stream`](@ref), register callbacks with
[`on_orderbook_snapshot`](@ref), [`on_orderbook_delta`](@ref),
[`on_trade`](@ref), [`on_ticker`](@ref), [`on_fill`](@ref), and
[`on_sequence_gap`](@ref), add markets with [`subscribe!`](@ref), then call
[`start!`](@ref) to stream in the background.

The stream reconnects on a network failure with an increasing wait. A rejected
signature is a hard error and stops it, because retrying a bad key forever is
not a recovery.

### Fields
- `client::KalshiClient`: the credentials and the hosts.
- `stream_url::String`: the websocket URL, host plus `/trade-api/ws/v2`.
- `channels::Set{String}`: the channels subscribed to, e.g. `"orderbook_delta"`.
- `market_tickers::Set{String}`: the markets subscribed to.
- `update_interval_ms::Int`: `0` sends every change; `100` or `1000` conflates changes into windows.
- `last_seq::Dict{Int,Int}`: the last sequence number seen on each subscription.
- `sids::Dict{String,Int}`: the subscription identifier of each channel, used to ask for a snapshot.
- `running::Bool`, `task::Union{Task,Nothing}`, `ws::Any`: the state of the background task.
"""
mutable struct KalshiStream

    # the connection -
    client::KalshiClient
    stream_url::String

    # what we are subscribed to. These are mutable: they can change while running -
    channels::Set{String}
    market_tickers::Set{String}
    update_interval_ms::Int

    # the callbacks -
    orderbook_snapshot_callbacks::Vector{Any}
    orderbook_delta_callbacks::Vector{Any}
    trade_callbacks::Vector{Any}
    ticker_callbacks::Vector{Any}
    fill_callbacks::Vector{Any}
    sequence_gap_callbacks::Vector{Any}

    # the sequence state, which is how we know the book is still correct -
    last_seq::Dict{Int,Int}
    sids::Dict{String,Int}
    command_id::Int

    # the state of the background task -
    task::Union{Task,Nothing}
    running::Bool
    ws::Any

    function KalshiStream(client::KalshiClient, stream_url::String, update_interval_ms::Int)

        return new(client, stream_url,
            Set{String}(), Set{String}(), update_interval_ms,
            [], [], [], [], [], [],
            Dict{Int,Int}(), Dict{String,Int}(), 0,
            nothing, false, nothing);
    end
end

"""
    _next_command_id!(stream::KalshiStream) -> Int

The identifier of the next command. Kalshi echoes it back on the reply, which is
how a reply is matched to the command that asked for it. Mutates `stream`.
"""
function _next_command_id!(stream::KalshiStream)::Int

    stream.command_id += 1;

    return stream.command_id;
end

# Every command the client sends is built by one of the three functions below
# and sent by its matching _send_*! . They are split that way so the wire shape
# can be asserted without a socket: a command the exchange rejects comes back
# only as an error message on the stream, so a malformed one is invisible until
# the thing it was supposed to do silently fails to happen. That is how a
# top-level `sid` on the snapshot request survived -- see _request_snapshot!.
"""
    _subscribe_command(channels, market_tickers, update_interval_ms::Int, id::Int) -> Dict{String,Any}

The `subscribe` command. `channels` and `market_tickers` both go inside
`params`, and the conflation window goes with them when the order book is one of
the channels.
"""
function _subscribe_command(channels, market_tickers, update_interval_ms::Int,
    id::Int)::Dict{String,Any}

    parameters = Dict{String,Any}(
        "channels" => collect(channels),
        "market_tickers" => collect(market_tickers),
    );

    # the orderbook channel takes a conflation window; the others ignore it -
    if (in("orderbook_delta", channels) == true)
        parameters["update_interval_ms"] = update_interval_ms;
    end

    return Dict{String,Any}(
        "id" => id,
        "cmd" => "subscribe",
        "params" => parameters,
    );
end

"""
    _unsubscribe_command(sid::Int, id::Int) -> Dict{String,Any}

The `unsubscribe` command. The subscription ids go inside `params` as the array
`sids`, even to remove just one.
"""
function _unsubscribe_command(sid::Int, id::Int)::Dict{String,Any}

    return Dict{String,Any}(
        "id" => id,
        "cmd" => "unsubscribe",
        "params" => Dict{String,Any}("sids" => [sid]),
    );
end

"""
    _snapshot_command(sid::Int, market_tickers, id::Int) -> Dict{String,Any}

The `update_subscription` command that asks for a fresh order book snapshot
without changing which markets are subscribed.

The subscription id goes **inside `params`, as a `sids` array of exactly one**.
See [`_request_snapshot!`](@ref) for what happens when it does not.
"""
function _snapshot_command(sid::Int, market_tickers, id::Int)::Dict{String,Any}

    return Dict{String,Any}(
        "id" => id,
        "cmd" => "update_subscription",
        "params" => Dict{String,Any}(
            "sids" => [sid],
            "action" => "get_snapshot",
            "market_tickers" => collect(market_tickers),
        ),
    );
end

"""
    _send_subscribe!(stream::KalshiStream, ws, channels, market_tickers)

Send one subscribe command. Mutates `stream` through the command counter.
"""
function _send_subscribe!(stream::KalshiStream, ws, channels, market_tickers)

    if (isempty(channels) == true || isempty(market_tickers) == true)
        return nothing;
    end

    command = _subscribe_command(channels, market_tickers, stream.update_interval_ms,
        _next_command_id!(stream));

    ws_send(ws, JSON.json(command));

    return nothing;
end

"""
    _send_unsubscribe!(stream::KalshiStream, ws, sid::Int)

Send one unsubscribe command for a subscription. Mutates `stream` through the
command counter.
"""
function _send_unsubscribe!(stream::KalshiStream, ws, sid::Int)

    command = _unsubscribe_command(sid, _next_command_id!(stream));

    ws_send(ws, JSON.json(command));

    return nothing;
end

"""
    _request_snapshot!(stream::KalshiStream, ws, sid::Int)

Ask the exchange for a fresh order book snapshot on a subscription. This is the
recovery from a sequence gap: the snapshot replaces the local book, and the
deltas that follow it are correct again. Mutates `stream`.

The subscription id goes **inside `params`, as a `sids` array of exactly one**,
not at the top level beside `cmd`. A top-level `sid` is rejected with
`code 12, "Exactly one subscription ID is required"`, and the rejection is only
visible as an error message on the stream — the snapshot simply never arrives
and the local book stays wrong for as long as the connection lives.

`market_tickers` is required too: `get_snapshot` given only a `market_id` is
rejected with code 14. Asking for the whole subscription's markets is what the
recovery wants anyway, since a gap is a gap in the subscription, not in one
market.
"""
function _request_snapshot!(stream::KalshiStream, ws, sid::Int)

    command = _snapshot_command(sid, stream.market_tickers, _next_command_id!(stream));

    ws_send(ws, JSON.json(command));

    return nothing;
end

"""
    _check_sequence!(stream::KalshiStream, ws, channel::String, sid::Int, seq::Int) -> Bool

Check that `seq` follows the last sequence number seen on `sid`. Returns `true`
when it does.

On a gap this builds a [`KalshiSequenceError`](@ref), hands it to the
[`on_sequence_gap`](@ref) callbacks, and asks for a fresh snapshot. It does not
throw: a gap is a fact about the recording rather than a failure of it, and a
recorder that stopped on every gap would record less than one that marked them.
With no callback registered it warns instead, so a gap is never silent.

Mutates `stream`, which is why the name ends in `!`.
"""
function _check_sequence!(stream::KalshiStream, ws, channel::String, sid::Int,
    seq::Int)::Bool

    previous = get(stream.last_seq, sid, nothing);
    stream.last_seq[sid] = seq;

    # the first message of a subscription has nothing to follow -
    if (isnothing(previous) == true)
        return true;
    end

    if (seq == previous + 1)
        return true;
    end

    # a gap. The local book is stale from here until a snapshot arrives -
    gap = KalshiSequenceError(channel, sid, previous + 1, seq);

    if (isempty(stream.sequence_gap_callbacks) == true)
        @warn "Sequence gap on $(channel) (sid $(sid)): expected $(previous + 1), got $(seq). " *
            "Requesting a snapshot. Register on_sequence_gap to record these.";
    else
        for callback ∈ stream.sequence_gap_callbacks
            try
                callback(gap);
            catch exception
                @warn "Sequence gap callback error" exception = (exception, catch_backtrace());
            end
        end
    end

    # recover: a fresh snapshot replaces the book we can no longer trust. With no
    # live socket there is nobody to ask, which is the case when this is called
    # from a test or from a replay of recorded messages -
    if (isnothing(ws) == true)
        return false;
    end

    try
        _request_snapshot!(stream, ws, sid);
    catch exception
        @warn "Could not request a snapshot after a sequence gap" exception = (exception, catch_backtrace());
    end

    return false;
end

"""
    _fire(callbacks::Vector{Any}, argument)

Call every callback with one argument, and keep going when one of them throws. A
callback that fails should not take the stream down with it.
"""
function _fire(callbacks::Vector{Any}, argument)

    for callback ∈ callbacks
        try
            callback(argument);
        catch exception
            @warn "Stream callback error" exception = (exception, catch_backtrace());
        end
    end

    return nothing;
end

"""
    _dispatch_message!(stream::KalshiStream, ws, message::Dict)

Route one websocket message to its callbacks. Mutates `stream` through the
sequence check and the subscription bookkeeping.
"""
function _dispatch_message!(stream::KalshiStream, ws, message::Dict)

    message_type = _as_string(_field(message, "type"));
    if (ismissing(message_type) == true)
        return nothing;
    end

    sid = _as_int(_field(message, "sid"));
    seq = _as_int(_field(message, "seq"));
    body = _nested(message, "msg");

    # the reply to a subscribe command carries the subscription identifier -
    if (message_type == "subscribed")

        channel = _as_string(_field(body, "channel"));
        subscription = _as_int(_field(body, "sid"));
        if (ismissing(channel) == false && ismissing(subscription) == false)
            stream.sids[channel] = subscription;
            @info "Subscribed to $(channel) (sid $(subscription))";
        end

        return nothing;
    end

    if (message_type == "error")

        code = _as_string(_field(body, "code"));
        text = _as_string(_field(body, "msg"));
        @error "Kalshi stream error" code = code message = text;

        # a rejected signature will not fix itself, so it stops the stream -
        if (ismissing(code) == false && occursin("auth", lowercase(code)) == true)
            throw(KalshiError(401, code, ismissing(text) == true ? "" : text, JSON.json(message)));
        end

        return nothing;
    end

    # every data message carries a sequence number we check before we use it -
    if (ismissing(sid) == false && ismissing(seq) == false)
        _check_sequence!(stream, ws, message_type, Int(sid), Int(seq));
    end

    # the payload each callback receives carries the envelope too, because the
    # sequence number and the timestamps are part of the record a recorder keeps -
    event = Dict{String,Any}(
        "type" => message_type,
        "sid" => sid,
        "seq" => seq,
        "sending_ts_ms" => _as_int(_field(message, "sending_ts_ms")),
        "recv_ts_ns" => time_ns(),
        "msg" => body,
    );

    if (message_type == "orderbook_snapshot")
        _fire(stream.orderbook_snapshot_callbacks, event);
    elseif (message_type == "orderbook_delta")
        _fire(stream.orderbook_delta_callbacks, event);
    elseif (message_type == "trade")
        _fire(stream.trade_callbacks, event);
    elseif (message_type == "ticker" || message_type == "ticker_v2")
        _fire(stream.ticker_callbacks, event);
    elseif (message_type == "fill")
        _fire(stream.fill_callbacks, event);
    elseif (message_type == "ok" || message_type == "unsubscribed")
        @info "Stream command acknowledged: $(message_type)";
    else
        @debug "Unhandled message type" message_type;
    end

    return nothing;
end

"""
    _run_stream!(stream::KalshiStream)

The background loop: connect, subscribe, receive, and reconnect on a failure
with an increasing wait. Mutates `stream`.
"""
function _run_stream!(stream::KalshiStream)

    backoff = _RECONNECT_BASE_SECONDS;

    while (stream.running == true)

        # the sequence numbers belong to a subscription, and a reconnect makes new
        # ones, so the old numbers cannot be compared against the new -
        empty!(stream.last_seq);
        empty!(stream.sids);

        try
            @info "Connecting to $(stream.stream_url)";

            # the handshake is signed like any other request, and the timestamp is
            # inside the signature, so these headers are built per connect -
            request_headers = _build_headers!(stream.client, "GET", stream.stream_url);

            ws_open(stream.stream_url; headers = request_headers) do ws

                stream.ws = ws;
                try
                    _send_subscribe!(stream, ws, stream.channels, stream.market_tickers);

                    # a connection that subscribed is a good connection -
                    backoff = _RECONNECT_BASE_SECONDS;

                    while (stream.running == true)

                        raw = ws_receive(ws);
                        message = JSON.parse(String(raw));
                        if (isa(message, Dict) == true)
                            _dispatch_message!(stream, ws, message);
                        end
                    end
                finally
                    stream.ws = nothing;
                end
            end
        catch exception

            if (stream.running == false)
                @info "Stream stopped";
                return nothing;
            end

            if (isa(exception, KalshiError) == true)
                @error "The exchange rejected the stream, not reconnecting" exception = (exception, catch_backtrace());
                stream.running = false;
                rethrow();
            end

            # the exception is rendered and redacted rather than handed to the
            # logger whole. An HTTP.RequestError prints the request that failed,
            # headers included, so logging it raw writes the access key and the
            # signature into the log on every disconnect -
            @warn "Stream disconnected, reconnecting in $(backoff)s\n" *
                _redact_credentials(sprint(showerror, exception, catch_backtrace()));
            sleep(backoff);
            backoff = min(backoff * _RECONNECT_MULTIPLIER, _RECONNECT_MAX_SECONDS);
        end
    end

    return nothing;
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    connect_market_stream(client::KalshiClient; channels = ["orderbook_delta"],
        market_tickers = String[], update_interval_ms::Int = 0,
        stream_url::Union{Nothing,AbstractString} = nothing) -> KalshiStream

Build a [`KalshiStream`](@ref). This does **not** open the connection: register
your callbacks and add your markets first, then call [`start!`](@ref).

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the hosts.
- `channels`: the channels to subscribe to. `"orderbook_delta"` is the book, `"trade"` the public tape, `"ticker_v2"` the top of book, and `"fill"` your own executions.
- `market_tickers`: the markets to subscribe to. You can also add them later with [`subscribe!`](@ref).
- `update_interval_ms::Int`: `0` sends every change to the book. `100` or `1000` conflates the changes of a window into one delta per price level, which is the sane choice across hundreds of markets: a real-time subscription to too many markets ends in a dropped connection.
- `stream_url::Union{Nothing,AbstractString}`: the websocket URL. `nothing` uses the client's host plus `/trade-api/ws/v2`.

### Returns
- `KalshiStream`: the stream, not yet connected.

### Example
```julia
client = load_client();

stream = connect_market_stream(client;
    channels = ["orderbook_delta", "trade"],
    market_tickers = ["KXBTCD-26DEC31-T100000"]);

on_orderbook_delta(stream, event -> println("delta seq ", event["seq"]));
on_sequence_gap(stream, gap -> @warn "gap" gap);

start!(stream);
# ... later
stop!(stream);
```
"""
function connect_market_stream(client::KalshiClient;
    channels = ["orderbook_delta"],
    market_tickers = String[],
    update_interval_ms::Int = 0,
    stream_url::Union{Nothing,AbstractString} = nothing)::KalshiStream

    resolved_url = isnothing(stream_url) == true ?
        client.stream_url * _KALSHI_WS_PATH : rstrip(String(stream_url), '/');

    stream = KalshiStream(client, String(resolved_url), update_interval_ms);
    union!(stream.channels, String.(channels));
    union!(stream.market_tickers, String.(market_tickers));

    return stream;
end

"""
    on_orderbook_snapshot(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each order book snapshot. The callback receives one
`Dict` holding `type`, `sid`, `seq`, `sending_ts_ms`, `recv_ts_ns`, and the
message body under `msg`.

A snapshot is the full book: every price level on both sides. It arrives when you
subscribe, and again whenever a sequence gap forced a resynchronisation.
"""
on_orderbook_snapshot(stream::KalshiStream, callback) =
    (push!(stream.orderbook_snapshot_callbacks, callback); stream);

"""
    on_orderbook_delta(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each order book change. The callback receives the same
`Dict` shape as [`on_orderbook_snapshot`](@ref).

A delta says that at one price, on one side, the resting size changed by a
signed amount. It is meaningless on its own: it is a change relative to a state
you must already hold from a snapshot and the deltas since.
"""
on_orderbook_delta(stream::KalshiStream, callback) =
    (push!(stream.orderbook_delta_callbacks, callback); stream);

"""
    on_trade(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each trade on the public tape.
"""
on_trade(stream::KalshiStream, callback) =
    (push!(stream.trade_callbacks, callback); stream);

"""
    on_ticker(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each top of book update.
"""
on_ticker(stream::KalshiStream, callback) =
    (push!(stream.ticker_callbacks, callback); stream);

"""
    on_fill(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each of your own executions.
"""
on_fill(stream::KalshiStream, callback) =
    (push!(stream.fill_callbacks, callback); stream);

"""
    on_sequence_gap(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each sequence gap. The callback receives a
[`KalshiSequenceError`](@ref), which names the channel, the subscription, and
the sequence numbers that should and did arrive.

Register this on anything that records. A gap means the book you have built is
wrong until the next snapshot, and that span is a hole in the data. Writing the
gap down is what makes the dataset honest; with no callback the stream only
warns, and a warning in a log from three weeks ago is not a record.
"""
on_sequence_gap(stream::KalshiStream, callback) =
    (push!(stream.sequence_gap_callbacks, callback); stream);

"""
    subscribe!(stream::KalshiStream; channels = String[], market_tickers = String[]) -> KalshiStream

Add channels or markets to the subscription. Can be called before or after
[`start!`](@ref); on a running stream the new subscription is sent immediately,
and otherwise it goes out on the next connect.

Mutates `stream`.
"""
function subscribe!(stream::KalshiStream; channels = String[],
    market_tickers = String[])::KalshiStream

    new_channels = setdiff(String.(channels), stream.channels);
    new_tickers = setdiff(String.(market_tickers), stream.market_tickers);

    union!(stream.channels, String.(channels));
    union!(stream.market_tickers, String.(market_tickers));

    # if we are live, send the new subscription now so the exchange and our idea
    # of what we are subscribed to do not drift apart -
    if (stream.ws !== nothing && (isempty(new_channels) == false || isempty(new_tickers) == false))

        send_channels = isempty(new_channels) == true ? collect(stream.channels) : new_channels;
        send_tickers = isempty(new_tickers) == true ? collect(stream.market_tickers) : new_tickers;

        try
            _send_subscribe!(stream, stream.ws, send_channels, send_tickers);
        catch exception
            @warn "Could not send the new subscription" exception = (exception, catch_backtrace());
        end
    end

    return stream;
end

"""
    unsubscribe!(stream::KalshiStream; channels = String[]) -> KalshiStream

Remove channels from the subscription. On a running stream the unsubscribe is
sent immediately.

Mutates `stream`.
"""
function unsubscribe!(stream::KalshiStream; channels = String[])::KalshiStream

    for channel ∈ String.(channels)

        if (stream.ws !== nothing && haskey(stream.sids, channel) == true)
            try
                _send_unsubscribe!(stream, stream.ws, stream.sids[channel]);
            catch exception
                @warn "Could not send the unsubscribe" exception = (exception, catch_backtrace());
            end
        end

        delete!(stream.channels, channel);
        delete!(stream.sids, channel);
    end

    return stream;
end

"""
    start!(stream::KalshiStream) -> KalshiStream

Open the connection and begin streaming in a background `Task`. Returns
immediately.

The stream signs the handshake, subscribes to whatever channels and markets have
been added, and dispatches each message to its callbacks. A network failure
reconnects with an increasing wait, from one second to thirty. A rejected
signature stops the stream, because retrying a bad key forever is not a
recovery.

Mutates `stream`.

See also [`stop!`](@ref), [`isrunning`](@ref), and `wait(stream)`.
"""
function start!(stream::KalshiStream)::KalshiStream

    if (stream.running == true)
        @warn "The stream is already running";
        return stream;
    end

    stream.running = true;
    stream.task = @async _run_stream!(stream);

    return stream;
end

"""
    stop!(stream::KalshiStream) -> KalshiStream

Close the connection and stop the background task. Blocks briefly until the task
finishes.

The websocket is closed first on purpose. The receive loop blocks waiting for
the next frame, and on a quiet market that frame may be minutes away, so closing
the socket is what unblocks it.

Mutates `stream`.
"""
function stop!(stream::KalshiStream)::KalshiStream

    stream.running = false;

    ws = stream.ws;
    if (ws !== nothing)
        try
            HTTP.WebSockets.close(ws);
        catch
            # already closing, which is fine -
        end
    end

    if (stream.task !== nothing && istaskdone(stream.task) == false)
        @info "Stopping the stream ...";
        try
            wait(stream.task);
        catch
            # the task may throw as the socket closes, which is expected -
        end
    end

    stream.task = nothing;
    empty!(stream.last_seq);
    empty!(stream.sids);
    @info "Stream stopped";

    return stream;
end

"""
    Base.wait(stream::KalshiStream)

Block until the background task of the stream finishes, either through
[`stop!`](@ref) or through an error it cannot recover from. This is what a
recorder script calls after `start!`, when the stream is the whole job.
"""
function Base.wait(stream::KalshiStream)

    if (stream.task === nothing)
        return nothing;
    end

    return wait(stream.task);
end

"""
    isrunning(stream::KalshiStream) -> Bool

Whether the background task of the stream is alive.

Worth saying plainly: this reports the task, not the data. A websocket can die
without closing, leaving the task alive and nothing arriving, which looks
identical to a quiet market. A recorder that must not miss anything watches the
time since the last message, not this.
"""
isrunning(stream::KalshiStream) =
    stream.running && stream.task !== nothing && istaskdone(stream.task) == false;

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
