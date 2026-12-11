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

# how a reconnect backs off: the first wait is one second, each wait after a
# failed attempt is twice the one before, and no wait is longer than thirty -
const _RECONNECT_BASE_SECONDS = 1.0;
const _RECONNECT_MAX_SECONDS = 30.0;
const _RECONNECT_MULTIPLIER = 2.0;

# the longest stop! waits for the background task to end, in seconds -
const _STOP_WAIT_SECONDS = 5.0;

# the code of the "Authentication required" error message on the websocket.
# This number is our reading of Kalshi's table of websocket error codes. It has
# NOT been seen on a live connection, unlike codes 12 and 14, which
# _request_snapshot! documents. _dispatch_message! therefore also looks for the
# word "auth" in the code and in the sentence of an error message -
const _STREAM_AUTHENTICATION_ERROR_CODE = "9";

# --- CONSTANTS ABOVE HERE ------------------------------------------------------------------------------------- #

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
"""
    KalshiStream

A websocket connection to the Kalshi real-time feed. Build one with
[`connect_market_stream`](@ref), register callbacks with
[`on_orderbook_snapshot`](@ref), [`on_orderbook_delta`](@ref),
[`on_trade`](@ref), [`on_ticker`](@ref), [`on_fill`](@ref),
[`on_sequence_gap`](@ref), [`on_connect`](@ref), and [`on_disconnect`](@ref),
add markets with [`subscribe!`](@ref), then call [`start!`](@ref) to stream in
the background.

The stream reconnects after a network failure, and after the exchange closes
the connection, with an increasing wait. A key that the exchange refuses, or a
key that cannot sign, stops the stream: the same key fails the same way on the
next attempt, so retrying is not a recovery. The error that stopped the stream
is kept in the `failure` field, and `wait(stream)` throws it.

### Fields
- `client::KalshiClient`: the credentials and the hosts.
- `stream_url::String`: the websocket URL, host plus `/trade-api/ws/v2`.
- `channels::Set{String}`: the channels subscribed to, e.g. `"orderbook_delta"`.
- `market_tickers::Set{String}`: the markets subscribed to.
- `update_interval_ms::Int`: the value `0` sends every change; `100` or `1000` conflates changes into windows.
- `orderbook_snapshot_callbacks`, `orderbook_delta_callbacks`, `trade_callbacks`, `ticker_callbacks`, `fill_callbacks`: the functions called with each data message of that type.
- `sequence_gap_callbacks`, `connect_callbacks`, `disconnect_callbacks`: the functions called when a sequence gap is found, when a connection opens, and when a connection ends.
- `last_seq::Dict{Int,Int}`: the last sequence number seen on each subscription.
- `sids::Dict{String,Int}`: the subscription identifier of each channel, which [`unsubscribe!`](@ref) needs.
- `command_id::Int`: the identifier of the last command sent. The exchange echoes the identifier on its reply.
- `message_count::Int`: the number of messages received since the stream was built. The reconnect loop reads `message_count` to tell a connection that delivered data from one that did not.
- `failure::Union{Nothing,Exception}`: the error that stopped the stream, when an error stopped it. `nothing` while the stream runs, and after [`stop!`](@ref) stopped it.
- `task::Union{Task,Nothing}`: the background task, once [`start!`](@ref) has made one.
- `running::Bool`: `true` from [`start!`](@ref) until [`stop!`](@ref) or a failure.
- `ws::Any`: the open websocket, or `nothing` between connections.

### Constructors
- `KalshiStream(client::KalshiClient, stream_url::String, update_interval_ms::Int)`: returns a stream with no channels, no markets, and no callbacks. Use [`connect_market_stream`](@ref), which fills those in.
"""
mutable struct KalshiStream

    # the connection -
    client::KalshiClient
    stream_url::String

    # what we are subscribed to. These are mutable: they can change while running -
    channels::Set{String}
    market_tickers::Set{String}
    update_interval_ms::Int

    # the callbacks for the data messages -
    orderbook_snapshot_callbacks::Vector{Any}
    orderbook_delta_callbacks::Vector{Any}
    trade_callbacks::Vector{Any}
    ticker_callbacks::Vector{Any}
    fill_callbacks::Vector{Any}

    # the callbacks for what happens to the stream itself -
    sequence_gap_callbacks::Vector{Any}
    connect_callbacks::Vector{Any}
    disconnect_callbacks::Vector{Any}

    # the sequence state, which is how we know the book is still correct -
    last_seq::Dict{Int,Int}
    sids::Dict{String,Int}
    command_id::Int
    message_count::Int

    # the state of the background task -
    failure::Union{Nothing,Exception}
    task::Union{Task,Nothing}
    running::Bool
    ws::Any

    function KalshiStream(client::KalshiClient, stream_url::String, update_interval_ms::Int)

        # build the stream empty, then set each field by name. A stream has
        # twenty fields, and twenty unnamed arguments to new(...) cannot be
        # checked by reading them -
        stream = new();

        stream.client = client;
        stream.stream_url = stream_url;

        stream.channels = Set{String}();
        stream.market_tickers = Set{String}();
        stream.update_interval_ms = update_interval_ms;

        stream.orderbook_snapshot_callbacks = Any[];
        stream.orderbook_delta_callbacks = Any[];
        stream.trade_callbacks = Any[];
        stream.ticker_callbacks = Any[];
        stream.fill_callbacks = Any[];

        stream.sequence_gap_callbacks = Any[];
        stream.connect_callbacks = Any[];
        stream.disconnect_callbacks = Any[];

        stream.last_seq = Dict{Int,Int}();
        stream.sids = Dict{String,Int}();
        stream.command_id = 0;
        stream.message_count = 0;

        stream.failure = nothing;
        stream.task = nothing;
        stream.running = false;
        stream.ws = nothing;

        return stream;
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

        # the exchange sends the code as a number, e.g. 12, and a sentence
        # beside it. A missing code or sentence is read as empty text, so the
        # checks that follow need no missing branch -
        code = _as_string(_field(body, "code", ""));
        text = _as_string(_field(body, "msg", ""));
        @error "Kalshi stream error" code = code message = text;

        # an authentication error will not fix itself, so it stops the stream.
        # We recognise it by its code, and also by the word in the code or in
        # the sentence, in case the exchange renumbers its codes -
        is_authentication_error = false;
        if (code == _STREAM_AUTHENTICATION_ERROR_CODE)
            is_authentication_error = true;
        end
        if (occursin("auth", lowercase(code)) == true || occursin("auth", lowercase(text)) == true)
            is_authentication_error = true;
        end

        if (is_authentication_error == true)
            throw(KalshiError(401, code, text, JSON.json(message)));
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
    _handshake_status(failure) -> Union{Nothing,Int}

The HTTP status with which the exchange answered the websocket handshake, when
`failure` is a handshake that the exchange refused. Returns `nothing` for every
other failure.

HTTP.jl reports a refused handshake as an `HTTP.Exceptions.RequestError`, and
the response of the exchange is on the `request` field of that error. HTTP.jl
does not put the status on the error itself, which is why we look for it here.
"""
function _handshake_status(failure)::Union{Nothing,Int}

    if (isa(failure, HTTP.Exceptions.RequestError) == false)
        return nothing;
    end

    # a connection that never reached the exchange has no response, and HTTP.jl
    # then reports a status of 0 -
    status = failure.request.response.status;
    if (status == 0)
        return nothing;
    end

    return Int(status);
end

"""
    _fatal_stream_error(failure) -> Union{Nothing,Exception}

Decide whether the failure that ended a connection should stop the stream.
Returns the error to stop with, or `nothing` when the stream should reconnect.

Three failures are fatal. The first two would fail the same way on the next
attempt, and the third is a request to stop:

- The router threw a [`KalshiError`](@ref), which it does for an authentication error message. HTTP.jl wraps an error thrown inside the websocket callback in an `HTTP.Exceptions.RequestError`, so we look inside the wrapper for the `KalshiError`.
- The exchange refused the handshake with status `401` or `403`, which is what a wrong key, or a key made for the other environment, gets.
- An `InterruptException` ended the connection, which happens when `Ctrl-C` arrives while the stream task is the task that is running.

Everything else, such as a dropped connection or a timeout, is a reason to
reconnect.
"""
function _fatal_stream_error(failure)::Union{Nothing,Exception}

    if (isnothing(failure) == true)
        return nothing;
    end

    # look inside the wrappers of HTTP.jl for the error that was thrown first -
    cause = _root_cause(failure);

    if (isa(cause, KalshiError) == true)
        return cause;
    end

    # an interrupt (Ctrl-C) is delivered to whichever task is running at that
    # moment, and that can be this one. An interrupt is a request to stop, so it
    # must not be treated as a dropped connection and reconnected -
    if (isa(cause, InterruptException) == true)
        return cause;
    end

    status = _handshake_status(failure);
    if (status == 401 || status == 403)
        return KalshiError(status, nothing, "the exchange refused the websocket handshake. " *
            "Check that the key belongs to this environment: a demo key is refused by " *
            "production, and a production key by demo.", "");
    end

    return nothing;
end

"""
    _stop_on_failure!(stream::KalshiStream, failure::Exception)

Record the error that stops the stream, and mark the stream as not running.
[`_run_stream!`](@ref) calls this function for every error that ends the
background task, and throws the error afterwards, so that `wait(stream)` reports
the error. Mutates `stream`.
"""
function _stop_on_failure!(stream::KalshiStream, failure::Exception)

    stream.failure = failure;
    stream.running = false;

    # an interrupt is a request to stop, so it is not reported as an error -
    if (isa(failure, InterruptException) == true)
        @info "The stream was interrupted";
        return nothing;
    end

    # rendered and redacted, because an error of HTTP.jl can print the headers
    # of the request, and the headers hold the access key and the signature -
    @error "The stream stopped and will not reconnect\n" *
        _redact_credentials(sprint(showerror, failure));

    return nothing;
end

"""
    _wait_before_reconnect(stream::KalshiStream, seconds::Float64)

Wait `seconds` before the next connection attempt, and return early when
[`stop!`](@ref) is called. The wait is made of short sleeps so that `stop!` is
noticed within a tenth of a second, where one long sleep would hold `stop!` for
up to thirty seconds.
"""
function _wait_before_reconnect(stream::KalshiStream, seconds::Float64)

    deadline = time() + seconds;
    while (stream.running == true && time() < deadline)
        sleep(0.1);
    end

    return nothing;
end

"""
    _receive_messages!(stream::KalshiStream, ws)

Subscribe on an open websocket, then receive and route messages until the
connection ends or [`stop!`](@ref) is called. This is the body of one
connection. Mutates `stream`.
"""
function _receive_messages!(stream::KalshiStream, ws)

    stream.ws = ws;
    try
        _send_subscribe!(stream, ws, stream.channels, stream.market_tickers);
        _fire(stream.connect_callbacks, stream.stream_url);

        while (stream.running == true)

            raw = ws_receive(ws);
            stream.message_count += 1;

            message = JSON.parse(String(raw));
            if (isa(message, Dict) == true)
                _dispatch_message!(stream, ws, message);
            end
        end
    finally
        # whatever ended the connection, the socket is no longer usable -
        stream.ws = nothing;
    end

    return nothing;
end

"""
    _connection_loop!(stream::KalshiStream)

Sign, connect, receive, and reconnect with an increasing wait, until
[`stop!`](@ref) is called or an error ends the stream. Mutates `stream`.

Each pass of the loop is one connection, and a connection can end four ways:

1. [`stop!`](@ref) was called. The loop returns.
2. The key could not sign the handshake, the exchange refused the key, or the task was interrupted. The loop throws the error, because the next attempt would fail the same way.
3. The connection failed, e.g. the network dropped. The loop waits and reconnects.
4. The exchange closed the connection normally. HTTP.jl reports a normal close by returning, with no error, so this case reaches the same wait as case 3. Without the wait, an exchange that closes each new connection is reconnected to hundreds of times a second.

### Throws
- `ArgumentError`: when the private key cannot sign the handshake.
- `KalshiError`: when the exchange refuses the key.
- `InterruptException`: when an interrupt arrives in this task.
"""
function _connection_loop!(stream::KalshiStream)

    backoff = _RECONNECT_BASE_SECONDS;

    while (stream.running == true)

        # the sequence numbers belong to a subscription, and a reconnect makes new
        # ones, so the old numbers cannot be compared against the new -
        empty!(stream.last_seq);
        empty!(stream.sids);

        # sign the handshake. The handshake is signed like any other request, and
        # the timestamp is inside the signature, so the headers are built for each
        # connection. A key that cannot sign now cannot sign on the next attempt
        # either, so an error here is not caught: it ends the loop -
        request_headers = _build_headers!(stream.client, "GET", stream.stream_url);

        # run one connection until it ends. failure holds the error that ended
        # the connection, and stays nothing when the exchange closed it normally -
        messages_before = stream.message_count;
        failure = nothing;
        try
            @info "Connecting to $(stream.stream_url)";

            # suppress_close_error stops HTTP.jl from logging the error itself.
            # We log the error after redacting it, a few lines down -
            ws_open(stream.stream_url; headers = request_headers,
                suppress_close_error = true) do ws
                _receive_messages!(stream, ws);
            end
        catch exception
            failure = exception;
        end

        # case 1: stop! closed the socket, which is what ended the connection -
        if (stream.running == false)
            @info "Stream stopped";
            return nothing;
        end

        # case 2: the exchange refused the key, or the task was interrupted -
        fatal = _fatal_stream_error(failure);
        if (isnothing(fatal) == false)
            throw(fatal);
        end

        # cases 3 and 4: say why the connection ended. The error is rendered and
        # redacted, never handed to the logger whole: an HTTP.RequestError prints
        # the request that failed, headers included, so logging the error raw
        # writes the access key and the signature into the log on every disconnect -
        reason = "the exchange closed the connection";
        if (isnothing(failure) == false)
            reason = _redact_credentials(sprint(showerror, failure));
        end
        _fire(stream.disconnect_callbacks, reason);

        # a connection that delivered a message was a working connection, so the
        # next wait starts short again. A connection that delivered nothing was
        # not, so the wait keeps growing -
        if (stream.message_count > messages_before)
            backoff = _RECONNECT_BASE_SECONDS;
        end

        @warn "Stream disconnected, reconnecting in $(backoff)s\n" * reason;
        _wait_before_reconnect(stream, backoff);
        backoff = min(backoff * _RECONNECT_MULTIPLIER, _RECONNECT_MAX_SECONDS);
    end

    return nothing;
end

"""
    _run_stream!(stream::KalshiStream)

The body of the background task that [`start!`](@ref) makes: run
[`_connection_loop!`](@ref), and when an error ends the loop, record the error
in `stream.failure` before the error ends the task. Mutates `stream`.

Every error that can end the task passes through here, so `stream.failure` is
set whenever the task failed, whatever the error was.
"""
function _run_stream!(stream::KalshiStream)

    try
        _connection_loop!(stream);
    catch exception
        _stop_on_failure!(stream, exception);
        rethrow();
    end

    return nothing;
end

"""
    _subscription_plan(existing_channels, existing_tickers, channels, market_tickers)
        -> Vector{Tuple{Vector{String},Vector{String}}}

List the subscribe commands that add `channels` and `market_tickers` to a
subscription that already covers `existing_channels` on `existing_tickers`.
Each entry is the channels and the markets of one command.

After the commands, every channel must cover every market, which takes two
commands when both a channel and a market are new:

1. The new channels, on every market: the existing markets and the new markets.
2. The existing channels, on the new markets only. The existing channels cover the existing markets already.

Sending only the new channels on the new markets, which is what an earlier
version did, leaves the existing channels without the new markets and the new
channels without the existing markets until the next reconnect.

### Returns
- The commands to send, in order. Empty when nothing is new. The names inside each command are sorted, so the same request always gives the same commands.
"""
function _subscription_plan(existing_channels, existing_tickers, channels,
    market_tickers)::Vector{Tuple{Vector{String},Vector{String}}}

    new_channels = sort(setdiff(String.(channels), existing_channels));
    new_tickers = sort(setdiff(String.(market_tickers), existing_tickers));
    all_tickers = sort(union(String.(collect(existing_tickers)), new_tickers));
    old_channels = sort(String.(collect(existing_channels)));

    plan = Tuple{Vector{String},Vector{String}}[];

    # command 1: the new channels, on every market -
    if (isempty(new_channels) == false && isempty(all_tickers) == false)
        push!(plan, (new_channels, all_tickers));
    end

    # command 2: the existing channels, on the new markets -
    if (isempty(old_channels) == false && isempty(new_tickers) == false)
        push!(plan, (old_channels, new_tickers));
    end

    return plan;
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
- `update_interval_ms::Int`: the value `0` sends every change to the book. A value of `100` or `1000` conflates the changes of a window into one delta per price level, which is the sane choice across hundreds of markets: a real-time subscription to too many markets ends in a dropped connection.
- `stream_url::Union{Nothing,AbstractString}`: the whole websocket URL, path included, e.g. `"wss://external-api-ws.demo.kalshi.co/trade-api/ws/v2"`. `nothing` uses the websocket host of the client plus `/trade-api/ws/v2`. The `stream_url` field of a [`KalshiClient`](@ref) is the host alone; this argument is the host and the path.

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

    # the client holds the websocket host, and the path is the same on every
    # host. A stream_url passed here is used whole, path included -
    resolved_url = client.stream_url * _KALSHI_WS_PATH;
    if (isnothing(stream_url) == false)
        resolved_url = String(rstrip(String(stream_url), '/'));
    end

    stream = KalshiStream(client, resolved_url, update_interval_ms);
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
function on_orderbook_snapshot(stream::KalshiStream, callback)::KalshiStream

    push!(stream.orderbook_snapshot_callbacks, callback);

    return stream;
end

"""
    on_orderbook_delta(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each order book change. The callback receives the same
`Dict` shape as [`on_orderbook_snapshot`](@ref).

A delta says that at one price, on one side, the resting size changed by a
signed amount. It is meaningless on its own: it is a change relative to a state
you must already hold from a snapshot and the deltas since.
"""
function on_orderbook_delta(stream::KalshiStream, callback)::KalshiStream

    push!(stream.orderbook_delta_callbacks, callback);

    return stream;
end

"""
    on_trade(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each trade on the public tape.
"""
function on_trade(stream::KalshiStream, callback)::KalshiStream

    push!(stream.trade_callbacks, callback);

    return stream;
end

"""
    on_ticker(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each top of book update.
"""
function on_ticker(stream::KalshiStream, callback)::KalshiStream

    push!(stream.ticker_callbacks, callback);

    return stream;
end

"""
    on_fill(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each of your own executions.
"""
function on_fill(stream::KalshiStream, callback)::KalshiStream

    push!(stream.fill_callbacks, callback);

    return stream;
end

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
function on_sequence_gap(stream::KalshiStream, callback)::KalshiStream

    push!(stream.sequence_gap_callbacks, callback);

    return stream;
end

"""
    on_connect(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each connection the stream opens. The callback receives
the websocket URL as a `String`, after the subscribe command has been sent.

The first call is the first connection, and every later call is a reconnect. A
recorder writes each one down, together with [`on_disconnect`](@ref), because
nothing was recorded between a disconnect and the connect after it.
"""
function on_connect(stream::KalshiStream, callback)::KalshiStream

    push!(stream.connect_callbacks, callback);

    return stream;
end

"""
    on_disconnect(stream::KalshiStream, callback) -> KalshiStream

Register a callback for each connection that ends before [`stop!`](@ref) was
called. The callback receives a `String` that says why the connection ended,
with the access key and the signature already removed.

The stream reconnects after the callback returns. The callback is not called
for a failure that stops the stream; that error is in the `failure` field of
the stream.
"""
function on_disconnect(stream::KalshiStream, callback)::KalshiStream

    push!(stream.disconnect_callbacks, callback);

    return stream;
end

"""
    subscribe!(stream::KalshiStream; channels = String[], market_tickers = String[]) -> KalshiStream

Add channels or markets to the subscription. Can be called before or after
[`start!`](@ref); on a running stream the new subscription is sent immediately,
and otherwise it goes out on the next connect.

Every channel covers every market. Adding a channel subscribes the channel on
all the markets of the stream, and adding a market subscribes the market on all
the channels of the stream.

Mutates `stream`.
"""
function subscribe!(stream::KalshiStream; channels = String[],
    market_tickers = String[])::KalshiStream

    # work out the commands before the sets change, because the commands
    # depend on what was subscribed before this call -
    plan = _subscription_plan(stream.channels, stream.market_tickers, channels,
        market_tickers);

    union!(stream.channels, String.(channels));
    union!(stream.market_tickers, String.(market_tickers));

    # not connected? Then there is nothing to send: the next connect subscribes
    # to everything in the two sets -
    if (stream.ws === nothing)
        return stream;
    end

    # we are live, so send the new subscriptions now, so that the exchange and
    # our idea of what we are subscribed to do not drift apart -
    for (channels_of_command, tickers_of_command) ∈ plan
        try
            _send_subscribe!(stream, stream.ws, channels_of_command, tickers_of_command);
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
been added, and dispatches each message to its callbacks. A network failure,
or a connection the exchange closes, is followed by a reconnect after an
increasing wait, from one second to thirty. A key that the exchange refuses, or
that cannot sign, stops the stream, because the same key fails the same way on
every attempt. The error is then in `stream.failure`, and `wait(stream)` throws
it as a `TaskFailedException`.

Mutates `stream`.

See also [`stop!`](@ref), [`isrunning`](@ref), and `wait(stream)`.
"""
function start!(stream::KalshiStream)::KalshiStream

    if (stream.running == true)
        @warn "The stream is already running";
        return stream;
    end

    # the task of an earlier start! is still ending, e.g. after a stop! from
    # inside a callback. A second connection loop beside it would double every
    # message, so this call does nothing -
    if (stream.task !== nothing && istaskdone(stream.task) == false)
        @warn "The stream is still stopping. Call start! again once it has stopped.";
        return stream;
    end

    # a stream that failed earlier starts clean -
    stream.failure = nothing;
    stream.running = true;
    stream.task = @async _run_stream!(stream);

    return stream;
end

"""
    stop!(stream::KalshiStream) -> KalshiStream

Close the connection and stop the background task. Blocks until the task
finishes, which takes a fraction of a second: the receive loop ends when the
socket closes, and the wait between reconnects checks for a stop every tenth of
a second.

The one case that takes longer is a connection attempt that the server never
answers. `stop!` then returns after five seconds with a warning, and the task
ends when the attempt does. Until the task has ended, [`start!`](@ref) does
nothing but warn.

`stop!` can be called from inside a callback of the same stream. The stream
stops when the callback returns.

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

    # wait for the background task to end. Two cases have nothing to wait for
    # here: no task, and a call from inside a callback, where the task that
    # runs this function is the background task itself -
    task = stream.task;
    if (task !== nothing && task !== current_task() && istaskdone(task) == false)

        @info "Stopping the stream ...";

        # the wait has a limit. A task that is inside a connection attempt the
        # server never answers cannot be ended from here, and a stop! that
        # never returned would keep a recorder from closing its files -
        deadline = time() + _STOP_WAIT_SECONDS;
        while (istaskdone(task) == false && time() < deadline)
            sleep(0.05);
        end

        if (istaskdone(task) == false)
            @warn "The stream task has not ended after $(_STOP_WAIT_SECONDS) s. It is inside " *
                "a connection attempt, and ends when that attempt does.";
        end
    end

    # keep the handle of a task that has not ended, so that start! can refuse
    # to run a second connection loop beside it -
    if (task !== nothing && istaskdone(task) == true)
        stream.task = nothing;
    end

    empty!(stream.last_seq);
    empty!(stream.sids);
    @info "Stream stopped";

    return stream;
end

"""
    Base.wait(stream::KalshiStream)

Block until the background task of the stream finishes, either through
[`stop!`](@ref) or through an error it cannot recover from. This is what a
script calls after `start!`, when the stream is the whole job.

### Returns
- `nothing` when the stream was never started, or [`stop!`](@ref) has already cleared the task. Otherwise the result of the task.

### Throws
- `TaskFailedException`: when an error stopped the stream. The error is also in `stream.failure`.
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
function isrunning(stream::KalshiStream)::Bool

    if (stream.running == false || stream.task === nothing)
        return false;
    end

    return istaskdone(stream.task) == false;
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
