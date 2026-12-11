# =============================================================================
# KalshiSDK | websocket stream check
# =============================================================================
# Walks from "does the stream URL derive" up to "did contiguous deltas actually
# arrive over a live connection", one rung at a time, so a failure tells you
# which layer broke rather than just that something did.
#
#   julia --project=. scripts/stream_check.jl
#   julia --project=. scripts/stream_check.jl KXBTCD-26DEC31-T100000
#   OBSERVE_SECONDS=60 julia --project=. scripts/stream_check.jl
#
# Rungs 1 to 5 make no network calls. If rung 5 passes and rung 7 fails, the
# code is fine and the problem is the key, the clock, or the network.
#
# This subscribes to market data only. It places no orders and cannot: the
# trading verbs are not called here, and a read-only API key drives this script
# perfectly well. It does open an authenticated connection to whatever host
# conf/Configuration.toml names. The template of that file names the demo host.
#
# Past order books are unrecoverable, so the recorder this feeds has to run
# unattended for months. That makes two things worth watching here rather than
# in production: whether `seq` is contiguous, and whether a gap is noticed.
# =============================================================================
using KalshiSDK
using DataFrames
using Dates
import JSON

const _PATH_TO_ROOT = dirname(dirname(@__FILE__));
const RESULTS = Vector{Tuple{Int,String,Bool}}();

# how long to watch the live stream, and what to subscribe to -
const OBSERVE_SECONDS = parse(Float64, get(ENV, "OBSERVE_SECONDS", "300"));
const CHANNELS = ["orderbook_delta", "trade"];

# what the rungs share. Rung 1 sets the client, rung 6 sets the ticker when no
# ticker was given on the command line, and rung 7 sets the stream -
client = nothing;
ticker = nothing;
if (length(ARGS) >= 1)
    ticker = String(ARGS[1]);
end
stream = nothing;

# how long the live stream was watched, in seconds. Set after the watch -
observed = 0.0;

# what the callbacks collect, for the rungs after the watch -
snapshots = Vector{Dict{String,Any}}();
deltas = Vector{Dict{String,Any}}();
trades = Vector{Dict{String,Any}}();
gaps = Vector{KalshiSequenceError}();

"""
    run_rung(number::Int, name::String, check::Function) -> Bool

Run one rung, print its result on one line, and record the result in `RESULTS`.

The `check` function takes no arguments. It returns a short note to print
beside `ok`, and it throws when the rung fails. The message of the error is
printed under `FAILED`.

### Returns
- `true` when `check` returned, and `false` when `check` threw.
"""
function run_rung(number::Int, name::String, check::Function)::Bool

    print("[$(number)] $(name) ... ");
    try
        note = check();
        if (isempty(note) == true)
            println("ok");
        else
            println("ok  ($(note))");
        end
        push!(RESULTS, (number, name, true));

        return true;
    catch exception
        println("FAILED");
        println("    " * sprint(showerror, exception));
        push!(RESULTS, (number, name, false));

        return false;
    end
end

"""
    count_levels(body::Dict) -> Tuple{Int,Vector{String}}

Count the price levels of an order book snapshot, and name the keys that held
them.

The stream spells each ladder two ways, exactly as the REST order book does:
`yes` holds `[cents, count]` pairs, and `yes_dollars_fp` holds `[dollars, count]`
as decimal strings. Production sends only the second. Counting the legacy name
alone reads a full book as an empty one, which is what the first version of
this script did. The dollars spelling wins when a snapshot carries both.
"""
function count_levels(body::Dict)::Tuple{Int,Vector{String}}

    levels = 0;
    shapes = String[];
    for (cents_key, dollars_key) ∈ [("yes", "yes_dollars_fp"), ("no", "no_dollars_fp")]

        ladder = get(body, dollars_key, nothing);
        key = dollars_key;
        if (isa(ladder, AbstractArray) == false)
            ladder = get(body, cents_key, nothing);
            key = cents_key;
        end

        if (isa(ladder, AbstractArray) == true && length(ladder) > 0)
            levels += length(ladder);
            push!(shapes, key);
        end
    end

    return (levels, shapes);
end

"""
    subscriptions_note() -> String

The subscriptions of the stream as text, e.g. `orderbook_delta -> sid 1, trade -> sid 2`.
"""
function subscriptions_note()::String

    parts = String[];
    for (channel, sid) ∈ sort(collect(stream.sids))
        push!(parts, "$(channel) -> sid $(sid)");
    end

    return join(parts, ", ");
end

# --- the rungs. Each function is the check of one rung -----------------------

"""
    check_client_loads() -> String

Rung 1: `conf/Configuration.toml` loads into a client. Sets the global `client`.
"""
function check_client_loads()::String

    global client = load_client(joinpath(_PATH_TO_ROOT, "conf", "Configuration.toml"));

    return client.base_url;
end

"""
    check_stream_url() -> String

Rung 2: the websocket host derives from the REST host, and deriving it a second
time changes nothing.
"""
function check_stream_url()::String

    derived = KalshiSDK._derive_stream_url(client.base_url);
    if (startswith(derived, "wss://") == false)
        throw(ErrorException("the stream URL is not a websocket URL: $(derived)"));
    end

    # the bug this guards: a second scheme on a host that already had one
    if (occursin("wss://wss://", derived) == true)
        throw(ErrorException("the stream URL has two schemes: $(derived)"));
    end
    if (KalshiSDK._derive_stream_url(derived) != derived)
        throw(ErrorException("deriving twice changed the result, so it is not idempotent"));
    end

    return derived;
end

"""
    check_handshake_signature() -> String

Rung 3: the handshake is signed over the websocket path, and the three headers
the exchange reads are all there.
"""
function check_handshake_signature()::String

    stream_url = client.stream_url * "/trade-api/ws/v2";

    # the signature covers the path only, not the host or the scheme
    signing_path = KalshiSDK._signing_path(stream_url);
    if (signing_path != "/trade-api/ws/v2")
        throw(ErrorException("the signed path is $(signing_path), not /trade-api/ws/v2"));
    end

    headers = Dict(KalshiSDK._build_headers!(client, "GET", stream_url));
    for key ∈ ["KALSHI-ACCESS-KEY", "KALSHI-ACCESS-SIGNATURE", "KALSHI-ACCESS-TIMESTAMP"]
        if (haskey(headers, key) == false)
            throw(ErrorException("the headers are missing $(key)"));
        end
    end

    return "signed $(signing_path)";
end

"""
    ignore_event(event) -> Nothing

A callback that does nothing, for the rung that only checks that a callback
registers.
"""
function ignore_event(event)

    return nothing;
end

"""
    check_stream_builds() -> String

Rung 4: a stream builds, a callback registers, and a stream that was never
started does not report that it is running.
"""
function check_stream_builds()::String

    probe = connect_market_stream(client; channels = CHANNELS, market_tickers = ["PROBE"]);
    on_orderbook_delta(probe, ignore_event);

    if (isrunning(probe) == true)
        throw(ErrorException("a stream that was never started reports running"));
    end
    if (endswith(probe.stream_url, "/trade-api/ws/v2") == false)
        throw(ErrorException("the websocket path is wrong: $(probe.stream_url)"));
    end

    return "$(length(CHANNELS)) channels";
end

"""
    check_router() -> String

Rung 5: the message router delivers a snapshot and two deltas, and reports the
jump in the sequence numbers between the two deltas as a gap.

The messages are replayed by hand, with no socket, so this rung needs no
network. The payloads are the production shape as captured from the live
stream: `*_dollars_fp` ladders of `[price, size]` decimal-string pairs on a
snapshot, and `price_dollars` with `delta_fp` on a delta. The legacy
integer-cent spelling does not arrive from production.
"""
function check_router()::String

    probe = connect_market_stream(client; channels = CHANNELS);
    seen = Dict{String,Any}[];
    seen_gaps = KalshiSequenceError[];
    on_orderbook_snapshot(probe, event -> push!(seen, event));
    on_orderbook_delta(probe, event -> push!(seen, event));
    on_sequence_gap(probe, gap -> push!(seen_gaps, gap));

    KalshiSDK._dispatch_message!(probe, nothing, JSON.parse(
        """{"type":"orderbook_snapshot","sid":1,"seq":1,"sending_ts_ms":1,
        "msg":{"market_ticker":"M1","clock":29170238758,
        "yes_dollars_fp":[["0.0100","23059.85"]],
        "no_dollars_fp":[["0.9300","6986.44"]]}}"""));
    KalshiSDK._dispatch_message!(probe, nothing, JSON.parse(
        """{"type":"orderbook_delta","sid":1,"seq":2,"sending_ts_ms":2,
        "msg":{"market_ticker":"M1","clock":29170243470,"side":"no",
        "price_dollars":"0.6100","delta_fp":"695.00"}}"""));
    KalshiSDK._dispatch_message!(probe, nothing, JSON.parse(
        """{"type":"orderbook_delta","sid":1,"seq":9,"sending_ts_ms":3,
        "msg":{"market_ticker":"M1","clock":29170243492,"side":"no",
        "price_dollars":"0.3700","delta_fp":"-8.30"}}"""));

    if (length(seen) != 3)
        throw(ErrorException("the router delivered $(length(seen)) of 3 messages"));
    end
    if (length(seen_gaps) != 1)
        throw(ErrorException("the router reported $(length(seen_gaps)) gaps, expected 1"));
    end
    if (seen_gaps[1].expected != 3 || seen_gaps[1].received != 9)
        throw(ErrorException("the gap was reported as " *
            "$(seen_gaps[1].expected)->$(seen_gaps[1].received), expected 3->9"));
    end

    return "gap 3->9 detected on replay";
end

"""
    check_liquid_market() -> String

Rung 6: find a market that has an order book to stream, unless a ticker was
given on the command line. Sets the global `ticker`.

An illiquid market has an empty book and sends no deltas, which looks exactly
like a broken stream, so this rung has to work for its answer.

Two traps, both hit while writing this script. First, a multivariate parlay
reports volume and a bid and an ask and still quotes an empty book; the first
version of this rung picked `KXMVECROSSCATEGORY-...` and got a snapshot with
zero price levels. Second, `/markets` sorts by creation time, newest first, and
there are thousands of freshly created parlays, so the first several pages are
nothing else, and filtering on this side over a few pages never reaches a real
market. `mve_filter = "exclude"` is the fix, and the spec is explicit that the
parameter takes only `"only"` or `"exclude"`.
"""
function check_liquid_market()::String

    if (isnothing(ticker) == false)
        return "$(ticker) (given on the command line)";
    end

    markets = api(client, build(MyKalshiGetMarketsEndpointModel, (status = "open",
        mve_filter = "exclude", limit = 1000)); max_pages = 4);

    if (nrow(markets) == 0)
        throw(ErrorException("no open markets came back"));
    end
    for column ∈ ["ticker", "yes_bid", "yes_ask", "volume"]
        if (in(column, names(markets)) == false)
            throw(ErrorException("the markets table has no $(column) column"));
        end
    end

    # a two-sided quote means at least one level on each side, which is the
    # thing a delta stream needs in order to have anything to say
    candidates = dropmissing(markets, [:yes_bid, :yes_ask, :volume]);
    candidates = candidates[(candidates.yes_bid .> 0.0) .& (candidates.yes_ask .> 0.0), :];
    if (nrow(candidates) == 0)
        throw(ErrorException("no open market quoted both a bid and an ask, so none has a " *
            "book to stream. This is a market-selection problem, not a stream problem."));
    end

    sort!(candidates, :volume; rev = true);
    global ticker = candidates.ticker[1];

    return "$(ticker), volume $(Int(round(candidates.volume[1]))), " *
        "bid $(candidates.yes_bid[1]) / ask $(candidates.yes_ask[1]), " *
        "best of $(nrow(candidates)) two-sided of $(nrow(markets)) open";
end

"""
    check_connects() -> String

Rung 7: the socket connects, the exchange accepts the signature, and the
subscription is acknowledged. Sets the global `stream`, and registers the
callbacks that fill `snapshots`, `deltas`, `trades`, and `gaps`.

The acknowledgement is what proves the handshake was accepted. A key the
exchange refuses stops the stream, and the reason is then in `stream.failure`.
"""
function check_connects()::String

    global stream = connect_market_stream(client; channels = CHANNELS,
        market_tickers = [ticker], update_interval_ms = 0);

    on_orderbook_snapshot(stream, event -> push!(snapshots, event));
    on_orderbook_delta(stream, event -> push!(deltas, event));
    on_trade(stream, event -> push!(trades, event));
    on_sequence_gap(stream, gap -> push!(gaps, gap));

    start!(stream);

    deadline = time() + 20.0;
    while (time() < deadline && isempty(stream.sids) == true)

        if (isrunning(stream) == false)
            reason = "no reason was recorded";
            if (isnothing(stream.failure) == false)
                reason = sprint(showerror, stream.failure);
            end
            throw(ErrorException("the stream stopped before it subscribed: $(reason)"));
        end
        sleep(0.25);
    end

    if (isempty(stream.sids) == true)
        throw(ErrorException("no subscribed acknowledgement in 20 s. The socket opened but " *
            "the subscription was never confirmed."));
    end

    return subscriptions_note();
end

"""
    check_snapshot_arrives() -> String

Rung 8: an order book snapshot arrives, and it holds price levels.

A snapshot of an empty book is not evidence that the stream works. It arrives
just as happily for a dormant market, and no delta will ever follow it.
"""
function check_snapshot_arrives()::String

    deadline = time() + 30.0;
    while (time() < deadline && isempty(snapshots) == true)
        sleep(0.25);
    end

    if (isempty(snapshots) == true)
        throw(ErrorException("no snapshot in 30 s. A subscription to orderbook_delta " *
            "should open with one."));
    end

    body = snapshots[1]["msg"];
    levels, shapes = count_levels(body);

    if (levels == 0)
        throw(ErrorException("the snapshot carried no price levels, so $(ticker) has an " *
            "empty book and will send no deltas. Keys present: " *
            join(sort(collect(keys(body))), ", ") *
            ". Pick a market with a two-sided book (rung 6) or pass a ticker."));
    end

    return "$(levels) price levels under $(join(shapes, " + "))";
end

"""
    check_deltas_arrived() -> String

Rung 9: deltas arrived during the watch.
"""
function check_deltas_arrived()::String

    if (isempty(deltas) == true)
        throw(ErrorException("no deltas in $(round(observed)) s on $(ticker). " *
            "Either the market is dormant or the stream is not delivering. " *
            "Try a busier market, or a longer OBSERVE_SECONDS."));
    end

    rate = length(deltas) / observed;

    return "$(length(deltas)) deltas, $(round(rate; digits = 2))/s, " *
        "$(length(trades)) trades";
end

"""
    check_sequence_contiguous() -> String

Rung 10: the sequence numbers that arrived are contiguous on each subscription,
and the number of jumps in the numbering equals the number of gaps the stream
reported.

The `seq` field counts the messages of one subscription, so each `sid` is
checked on its own. A gap means the local book is silently wrong until a fresh snapshot, which
is why this is the rung that matters most for the recorder. A gap that the gap
detector missed is far worse than a gap it reported.
"""
function check_sequence_contiguous()::String

    # the sequence numbers received on each subscription -
    by_sid = Dict{Int,Vector{Int}}();
    for event ∈ vcat(snapshots, deltas, trades)

        sid = event["sid"];
        seq = event["seq"];
        if (ismissing(sid) == true || ismissing(seq) == true)
            continue;
        end

        if (haskey(by_sid, Int(sid)) == false)
            by_sid[Int(sid)] = Int[];
        end
        push!(by_sid[Int(sid)], Int(seq));
    end

    if (isempty(by_sid) == true)
        throw(ErrorException("no message carried a sid and a seq"));
    end

    # breaks counts the jumps in the numbering, because the gap callback fires
    # once for a jump however many messages the jump skipped. missed_total
    # counts the messages themselves -
    notes = String[];
    breaks = 0;
    missed_total = 0;
    for sid ∈ sort(collect(keys(by_sid)))

        ordered = sort(unique(by_sid[sid]));
        distinct = length(ordered);
        expected = (ordered[end] - ordered[1]) + 1;
        duplicates = length(by_sid[sid]) - distinct;
        missed_total += expected - distinct;

        for index ∈ 2:distinct
            if (ordered[index] - ordered[index - 1] > 1)
                breaks += 1;
            end
        end

        note = "sid $(sid): $(ordered[1])-$(ordered[end]), $(distinct) of $(expected)";
        if (duplicates > 0)
            note = note * ", $(duplicates) duplicated";
        end
        push!(notes, note);
    end

    if (breaks != length(gaps))
        throw(ErrorException("the sequence numbers show $(breaks) jump(s) but " *
            "the gap callback fired $(length(gaps)) times. The gap detector and the " *
            "stream disagree, and the detector is what the recorder trusts.\n    " *
            join(notes, "\n    ")));
    end

    if (breaks == 0)
        return join(notes, "; ") * ", no gaps";
    end

    return join(notes, "; ") * ", $(breaks) gap(s), $(missed_total) message(s) missing";
end

"""
    check_gap_recovery() -> String

Rung 11: a sequence gap is detected, and the stream recovers with a fresh
snapshot.

The gap is induced, not waited for. Rewinding the recorded sequence number
makes the next genuine delta arrive with a number that jumps, which
`_check_sequence!` cannot tell from messages having been lost. No message is
actually dropped, so this rung must run after rung 10: it adds a gap that the
received numbers do not show.
"""
function check_gap_recovery()::String

    sid = get(stream.sids, "orderbook_delta", nothing);
    if (isnothing(sid) == true)
        throw(ErrorException("no orderbook subscription to test against"));
    end
    if (haskey(stream.last_seq, sid) == false)
        throw(ErrorException("nothing has been received on sid $(sid) yet"));
    end

    snapshots_before = length(snapshots);
    gaps_before = length(gaps);

    rewind = 5;
    stream.last_seq[sid] -= rewind;

    # wait for both the gap and the snapshot that recovers from it -
    deadline = time() + 45.0;
    while (time() < deadline)

        if (length(gaps) > gaps_before && length(snapshots) > snapshots_before)
            break;
        end
        sleep(0.25);
    end

    if (length(gaps) == gaps_before)
        throw(ErrorException("the induced gap was not detected in 45 s. Either the market " *
            "went quiet, or _check_sequence! is not being reached from the router."));
    end

    # The part that is easy to get wrong and impossible to see: the recovery
    # request is a command, and a command the exchange rejects comes back only
    # as an error message on the stream. Without this check a rejected request
    # looks exactly like a working one, and the local book stays silently wrong
    # for the whole life of the connection.
    if (length(snapshots) == snapshots_before)
        throw(ErrorException("the gap was detected but no recovery snapshot arrived in 45 s. " *
            "The get_snapshot request was rejected or ignored, so the book would stay wrong " *
            "until the next reconnect. Check the error messages above for a code."));
    end

    gap = gaps[gaps_before + 1];
    levels, shapes = count_levels(snapshots[end]["msg"]);

    return "gap $(gap.expected)->$(gap.received) detected, " *
        "recovery snapshot seq $(snapshots[end]["seq"]) with $(levels) levels";
end

"""
    check_reconnects() -> String

Rung 12: a dropped connection reconnects, resubscribes, and delivers a fresh
snapshot, without reporting a gap that did not happen.

The underlying connection is killed, not closed politely. A graceful close can
let the receive loop exit cleanly, while a failure in the middle of a read is
what a real network drop looks like. The stream is left running, so it must
heal itself with no help.

A new connection means a new subscription, whose `seq` restarts near 1. The
stream clears its record of the last sequence numbers before each connection.
Without that, the restart would read as an enormous backwards jump and be
reported as a gap.
"""
function check_reconnects()::String

    snapshots_before = length(snapshots);
    gaps_before = length(gaps);

    socket = stream.ws;
    if (isnothing(socket) == true)
        throw(ErrorException("there is no live socket to drop"));
    end

    dropped_at = time();
    try
        close(socket.io);
    catch
        # already closing, which is fine -
    end

    # wait for the new connection to subscribe and to deliver its snapshot -
    deadline = time() + 90.0;
    while (time() < deadline)

        if (length(snapshots) > snapshots_before && isempty(stream.sids) == false)
            break;
        end
        sleep(0.25);
    end
    healed_at = time();

    if (isrunning(stream) == false)
        throw(ErrorException("the stream did not survive the disconnection. A dropped " *
            "socket must not end the recorder."));
    end
    if (isempty(stream.sids) == true)
        throw(ErrorException("the stream reconnected but never resubscribed, so no data " *
            "will arrive on the new connection."));
    end
    if (length(snapshots) == snapshots_before)
        throw(ErrorException("reconnected and resubscribed, but no fresh snapshot arrived " *
            "in 90 s, so the local book was never re-established."));
    end
    if (length(gaps) != gaps_before)
        throw(ErrorException("the reconnect produced $(length(gaps) - gaps_before) " *
            "spurious gap(s). The last sequence numbers were not cleared for the new " *
            "subscription, so the numbering of the new connection is being compared " *
            "against the numbering of the old one."));
    end

    return "healed in $(round(healed_at - dropped_at; digits = 1)) s, " *
        "resubscribed as $(subscriptions_note()) with a fresh snapshot, no spurious gap";
end

"""
    check_stops() -> String

Rung 13: `stop!` stops the stream.
"""
function check_stops()::String

    stop!(stream);

    deadline = time() + 10.0;
    while (time() < deadline && isrunning(stream) == true)
        sleep(0.25);
    end

    if (isrunning(stream) == true)
        throw(ErrorException("the stream still reports running 10 s after stop!"));
    end

    return "stopped";
end

# --- run the rungs -----------------------------------------------------------
println("=" ^ 78);
println("KalshiSDK websocket stream check");
println("=" ^ 78);

# every rung up to the watch needs the rungs before it, so the first failure
# among them ends the run. Rungs 1 to 5 make no network calls -
first_rungs = [
    (1, "the client loads", check_client_loads),
    (2, "the stream URL derives from the REST host", check_stream_url),
    (3, "the handshake signs the websocket path", check_handshake_signature),
    (4, "the stream builds and the callbacks register", check_stream_builds),
    (5, "the router handles a snapshot, deltas, and a gap", check_router),
    (6, "a liquid market to watch", check_liquid_market),
    (7, "the socket connects, authenticates, and subscribes", check_connects),
    (8, "an order book snapshot arrives", check_snapshot_arrives),
];
for (number, name, check) ∈ first_rungs
    if (run_rung(number, name, check) == false)
        exit(1);
    end
end

# --- the watch ---------------------------------------------------------------
# Ctrl-C ends the script without the report of the rungs after the watch. To
# watch for a shorter time and still get that report, set OBSERVE_SECONDS -
println();
println("Watching $(ticker) for $(OBSERVE_SECONDS) s.");
println("-" ^ 78);

observation_started = time();
next_report = observation_started + 30.0;
while (time() - observation_started < OBSERVE_SECONDS)

    sleep(1.0);

    if (time() >= next_report)

        stream_note = "";
        if (isrunning(stream) == false)
            stream_note = "   [STREAM STOPPED]";
        end

        elapsed = round(time() - observation_started);
        println("  $(lpad(Int(elapsed), 4)) s  " *
            "snapshots $(length(snapshots))  deltas $(length(deltas))  " *
            "trades $(length(trades))  gaps $(length(gaps))" * stream_note);
        global next_report += 30.0;
    end
end

observed = time() - observation_started;
println("-" ^ 78);
println();

# without deltas there is nothing for the later rungs to check -
if (run_rung(9, "deltas arrived while we watched", check_deltas_arrived) == false)
    exit(1);
end

# the remaining rungs all run, so one report shows everything that is wrong -
run_rung(10, "the sequence numbers are contiguous per subscription", check_sequence_contiguous);
run_rung(11, "a sequence gap is detected and recovered", check_gap_recovery);
run_rung(12, "a dropped connection reconnects and resubscribes", check_reconnects);
run_rung(13, "the stream stops cleanly", check_stops);

# --- what arrived, in the exchange's own words ------------------------------
# Printed rather than asserted. The book reconstruction work needs to know the
# exact shape of a snapshot and a delta, and this is the cheapest way to see it.
println();
println("=" ^ 78);
println("The first snapshot, as the exchange sent it:");
println("=" ^ 78);
if (isempty(snapshots) == false)
    println(JSON.json(snapshots[1]["msg"], 2));
else
    println("  none arrived");
end

println();
println("The first three deltas:");
println("-" ^ 78);
for event ∈ first(deltas, 3)
    println("  seq $(event["seq"])  ", JSON.json(event["msg"]));
end
if (isempty(deltas) == true)
    println("  none arrived");
end

if (isempty(gaps) == false)
    println();
    println("Sequence gaps seen:");
    println("-" ^ 78);
    for gap ∈ gaps
        println("  $(gap.channel) sid $(gap.sid): expected $(gap.expected), got $(gap.received)");
    end
end

# --- the summary ------------------------------------------------------------
println();
println("=" ^ 78);
failed_count = 0;
for (number, name, passed) ∈ RESULTS

    mark = "ok     ";
    if (passed == false)
        mark = "FAILED ";
        global failed_count += 1;
    end
    println("  [$(lpad(number, 2))] ", mark, name);
end
println("=" ^ 78);

if (failed_count == 0)
    println("The websocket stream works: it connected, subscribed, delivered a snapshot");
    println("and $(length(deltas)) deltas on $(ticker), the sequence numbers agree with the");
    println("gap detector, a gap was both detected and recovered with a fresh snapshot, and");
    println("a dropped connection was reconnected.");
    exit(0);
end

println("$(failed_count) rung(s) failed. Fix the lowest-numbered one first: a later rung");
println("cannot be trusted while an earlier one is broken.");
exit(1);
