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
# conf/Configuration.toml names, which is production by default.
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

function rung(body::Function, number::Int, name::String)

    print("[$(number)] $(name) ... ");
    try
        note = body();
        println("ok" * (isempty(note) == true ? "" : "  ($(note))"));
        push!(RESULTS, (number, name, true));
        return true;
    catch exception
        println("FAILED");
        println("    " * sprint(showerror, exception));
        push!(RESULTS, (number, name, false));
        return false;
    end
end

println("=" ^ 78);
println("KalshiSDK websocket stream check");
println("=" ^ 78);

client = nothing;
ticker = length(ARGS) >= 1 ? String(ARGS[1]) : nothing;
stream = nothing;

# what the callbacks collect, for the rungs after the observation window -
snapshots = Vector{Dict{String,Any}}();
deltas = Vector{Dict{String,Any}}();
trades = Vector{Dict{String,Any}}();
gaps = Vector{KalshiSequenceError}();

rung(1, "the client loads") do
    global client = load_client(joinpath(_PATH_TO_ROOT, "conf", "Configuration.toml"));
    return client.base_url;
end || exit(1);

rung(2, "the stream URL derives from the REST host") do

    derived = KalshiSDK._derive_stream_url(client.base_url);
    startswith(derived, "wss://") ||
        throw(ErrorException("the stream URL is not a websocket URL: $(derived)"));

    # the bug this guards: a second scheme on a host that already had one
    occursin("wss://wss://", derived) &&
        throw(ErrorException("the stream URL has two schemes: $(derived)"));
    KalshiSDK._derive_stream_url(derived) == derived ||
        throw(ErrorException("deriving twice changed the result, so it is not idempotent"));

    return derived;
end || exit(1);

rung(3, "the handshake signs the websocket path") do

    stream_url = client.stream_url * "/trade-api/ws/v2";

    # the signature covers the path only, not the host or the scheme
    signing_path = KalshiSDK._signing_path(stream_url);
    signing_path == "/trade-api/ws/v2" ||
        throw(ErrorException("the signed path is $(signing_path), not /trade-api/ws/v2"));

    headers = Dict(KalshiSDK._build_headers!(client, "GET", stream_url));
    for key ∈ ["KALSHI-ACCESS-KEY", "KALSHI-ACCESS-SIGNATURE", "KALSHI-ACCESS-TIMESTAMP"]
        haskey(headers, key) || throw(ErrorException("the headers are missing $(key)"));
    end

    return "signed $(signing_path)";
end || exit(1);

rung(4, "the stream builds and the callbacks register") do

    probe = connect_market_stream(client; channels = CHANNELS, market_tickers = ["PROBE"]);
    on_orderbook_delta(probe, event -> nothing);
    isrunning(probe) == false ||
        throw(ErrorException("a stream that was never started reports running"));
    endswith(probe.stream_url, "/trade-api/ws/v2") ||
        throw(ErrorException("the websocket path is wrong: $(probe.stream_url)"));

    return "$(length(CHANNELS)) channels";
end || exit(1);

rung(5, "the router handles a snapshot, deltas, and a gap") do

    probe = connect_market_stream(client; channels = CHANNELS);
    seen = Dict{String,Any}[];
    seen_gaps = KalshiSequenceError[];
    on_orderbook_snapshot(probe, event -> push!(seen, event));
    on_orderbook_delta(probe, event -> push!(seen, event));
    on_sequence_gap(probe, gap -> push!(seen_gaps, gap));

    # Replayed by hand, with no socket, so this rung needs no network. The
    # payloads are the production shape as captured from the live stream:
    # *_dollars_fp ladders of [price, size] decimal-string pairs on a snapshot,
    # and price_dollars + delta_fp on a delta. The legacy integer-cent spelling
    # does not arrive from production.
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

    length(seen) == 3 ||
        throw(ErrorException("the router delivered $(length(seen)) of 3 messages"));
    length(seen_gaps) == 1 ||
        throw(ErrorException("the router reported $(length(seen_gaps)) gaps, expected 1"));
    seen_gaps[1].expected == 3 && seen_gaps[1].received == 9 ||
        throw(ErrorException("the gap was reported as " *
            "$(seen_gaps[1].expected)->$(seen_gaps[1].received), expected 3->9"));

    return "gap 3->9 detected on replay";
end || exit(1);

# --- the network starts here ------------------------------------------------

rung(6, "a liquid market to watch") do

    if (isnothing(ticker) == false)
        return "$(ticker) (given on the command line)";
    end

    # An illiquid market has an empty book and sends no deltas, which looks
    # exactly like a broken stream, so this rung has to work for its answer.
    #
    # Two traps, both hit while writing this. First, a multivariate parlay
    # reports volume and a bid and an ask and still quotes an empty book; the
    # first version of this rung picked KXMVECROSSCATEGORY-... and got a
    # snapshot with zero price levels. Second, /markets sorts by creation time
    # newest first, and there are thousands of freshly created parlays, so the
    # first several pages are nothing else -- filtering client side over a few
    # pages never reaches a real market.
    #
    # mve_filter = "exclude" is the fix, and the spec is explicit that the
    # parameter takes only "only" or "exclude".
    markets = api(client, MyKalshiGetMarketsEndpointModel(status = "open",
        mve_filter = "exclude", limit = 1000); max_pages = 4);

    nrow(markets) == 0 && throw(ErrorException("no open markets came back"));
    for column ∈ [:ticker, :yes_bid, :yes_ask, :volume]
        String(column) ∈ names(markets) ||
            throw(ErrorException("the markets table has no $(column) column"));
    end

    # a two-sided quote means at least one level on each side, which is the
    # thing a delta stream needs in order to have anything to say
    candidates = dropmissing(markets, [:yes_bid, :yes_ask, :volume]);
    candidates = candidates[(candidates.yes_bid .> 0.0) .& (candidates.yes_ask .> 0.0), :];
    nrow(candidates) == 0 &&
        throw(ErrorException("no open market quoted both a bid and an ask, so none has a " *
            "book to stream. This is a market-selection problem, not a stream problem."));

    sort!(candidates, :volume; rev = true);
    global ticker = candidates.ticker[1];

    return "$(ticker), volume $(Int(round(candidates.volume[1]))), " *
        "bid $(candidates.yes_bid[1]) / ask $(candidates.yes_ask[1]), " *
        "best of $(nrow(candidates)) two-sided of $(nrow(markets)) open";
end || exit(1);

rung(7, "the socket connects, authenticates, and subscribes") do

    global stream = connect_market_stream(client; channels = CHANNELS,
        market_tickers = [ticker], update_interval_ms = 0);

    on_orderbook_snapshot(stream, event -> push!(snapshots, event));
    on_orderbook_delta(stream, event -> push!(deltas, event));
    on_trade(stream, event -> push!(trades, event));
    on_sequence_gap(stream, gap -> push!(gaps, gap));

    start!(stream);

    # the subscribed ack is what proves the handshake was accepted. A rejected
    # signature comes back as an error message, not as a silent absence
    deadline = time() + 20.0;
    while (time() < deadline && isempty(stream.sids) == true)
        isrunning(stream) || throw(ErrorException("the stream stopped before it subscribed; " *
            "the exchange rejected the connection. Check the key and the clock."));
        sleep(0.25);
    end

    isempty(stream.sids) &&
        throw(ErrorException("no subscribed acknowledgement in 20 s. The socket opened but " *
            "the subscription was never confirmed."));

    return join(["$(c) -> sid $(s)" for (c, s) ∈ sort(collect(stream.sids))], ", ");
end || exit(1);

rung(8, "an order book snapshot arrives") do

    deadline = time() + 30.0;
    while (time() < deadline && isempty(snapshots) == true)
        sleep(0.25);
    end

    isempty(snapshots) &&
        throw(ErrorException("no snapshot in 30 s. A subscription to orderbook_delta " *
            "should open with one."));

    body = snapshots[1]["msg"];

    # The stream spells each ladder two ways, exactly as the REST orderbook
    # does: "yes" holds [cents, count] pairs and "yes_dollars_fp" holds
    # [dollars, count] as decimal strings. Production sends only the second.
    # Counting the legacy name alone reads a full book as an empty one, which
    # is what the first version of this rung did.
    levels = 0;
    shapes = String[];
    for (cents_key, dollars_key) ∈ [("yes", "yes_dollars_fp"), ("no", "no_dollars_fp")]
        for key ∈ [dollars_key, cents_key]
            ladder = get(body, key, nothing);
            if (isa(ladder, AbstractArray) == true)
                levels += length(ladder);
                length(ladder) > 0 && push!(shapes, key);
                break;      # the dollars form wins when both are present
            end
        end
    end

    # a snapshot of an empty book is not evidence the stream works. It arrives
    # just as happily for a dormant market, and no delta will ever follow it
    levels == 0 &&
        throw(ErrorException("the snapshot carried no price levels, so $(ticker) has an " *
            "empty book and will send no deltas. Keys present: " *
            join(sort(collect(keys(body))), ", ") *
            ". Pick a market with a two-sided book (rung 6) or pass a ticker."));

    return "$(levels) price levels under $(join(shapes, " + "))";
end || exit(1);

println();
println("Watching $(ticker) for $(OBSERVE_SECONDS) s. ^C stops early.");
println("-" ^ 78);

observation_started = time();
try
    next_report = observation_started + 30.0;
    while (time() - observation_started < OBSERVE_SECONDS)

        sleep(1.0);

        if (time() >= next_report)
            elapsed = round(time() - observation_started);
            println("  $(lpad(Int(elapsed), 4)) s  " *
                "snapshots $(length(snapshots))  deltas $(length(deltas))  " *
                "trades $(length(trades))  gaps $(length(gaps))" *
                (isrunning(stream) == true ? "" : "   [STREAM STOPPED]"));
            next_report += 30.0;
        end
    end
catch exception
    isa(exception, InterruptException) || rethrow();
    println("  interrupted, reporting on what arrived so far");
end

observed = time() - observation_started;
println("-" ^ 78);
println();

rung(9, "deltas arrived while we watched") do

    isempty(deltas) && throw(ErrorException("no deltas in $(round(observed)) s on $(ticker). " *
        "Either the market is dormant or the stream is not delivering. " *
        "Try a busier market, or a longer OBSERVE_SECONDS."));

    rate = length(deltas) / observed;

    return "$(length(deltas)) deltas, $(round(rate; digits = 2))/s, " *
        "$(length(trades)) trades";
end || exit(1);

rung(10, "the sequence numbers are contiguous per subscription") do

    # seq counts messages per subscription, so each sid is checked on its own.
    # A gap means the local book is silently wrong until a fresh snapshot, which
    # is why this is the rung that matters most for the recorder
    by_sid = Dict{Int,Vector{Int}}();
    for event ∈ vcat(snapshots, deltas, trades)
        sid = event["sid"];
        seq = event["seq"];
        (ismissing(sid) == true || ismissing(seq) == true) && continue;
        push!(get!(by_sid, Int(sid), Int[]), Int(seq));
    end

    isempty(by_sid) && throw(ErrorException("no message carried a sid and a seq"));

    notes = String[];
    breaks = 0;
    for sid ∈ sort(collect(keys(by_sid)))

        ordered = sort(by_sid[sid]);
        expected = (ordered[end] - ordered[1]) + 1;
        missed = expected - length(unique(ordered));
        duplicates = length(ordered) - length(unique(ordered));

        breaks += missed;
        push!(notes, "sid $(sid): $(ordered[1])-$(ordered[end]), " *
            "$(length(unique(ordered))) of $(expected)" *
            (duplicates > 0 ? ", $(duplicates) duplicated" : ""));
    end

    # a gap the checker missed is far worse than a gap it reported
    if (breaks != length(gaps))
        throw(ErrorException("the sequence numbers show $(breaks) missing messages but " *
            "the gap callback fired $(length(gaps)) times. The gap detector and the " *
            "stream disagree, and the detector is what the recorder trusts.\n    " *
            join(notes, "\n    ")));
    end

    return join(notes, "; ") * (breaks == 0 ? ", no gaps" : ", $(breaks) missing");
end;

rung(11, "a sequence gap is detected and recovered") do

    sid = get(stream.sids, "orderbook_delta", nothing);
    isnothing(sid) && throw(ErrorException("no orderbook subscription to test against"));
    haskey(stream.last_seq, sid) ||
        throw(ErrorException("nothing has been received on sid $(sid) yet"));

    snapshots_before = length(snapshots);
    gaps_before = length(gaps);

    # Induce a gap rather than wait for one. Rewinding the recorded sequence
    # number makes the next genuine delta arrive with a number that jumps,
    # which is indistinguishable to _check_sequence! from messages having been
    # lost. No message is actually dropped, so this must run after the
    # contiguity rung above -- it adds a gap the received numbers do not show.
    rewind = 5;
    stream.last_seq[sid] -= rewind;

    deadline = time() + 45.0;
    while (time() < deadline && (length(gaps) == gaps_before ||
        length(snapshots) == snapshots_before))
        sleep(0.25);
    end

    length(gaps) > gaps_before ||
        throw(ErrorException("the induced gap was not detected in 45 s. Either the market " *
            "went quiet, or _check_sequence! is not being reached from the router."));

    # The part that is easy to get wrong and impossible to see: the recovery
    # request is a command, and a command the exchange rejects comes back only
    # as an error message on the stream. Without this assertion a rejected
    # request looks exactly like a working one, and the local book stays
    # silently wrong for the whole life of the connection.
    if (length(snapshots) == snapshots_before)
        throw(ErrorException("the gap was detected but no recovery snapshot arrived in 45 s. " *
            "The get_snapshot request was rejected or ignored, so the book would stay wrong " *
            "until the next reconnect. Check the error messages above for a code."));
    end

    gap = gaps[gaps_before + 1];
    body = snapshots[end]["msg"];
    levels = 0;
    for key ∈ ["yes_dollars_fp", "no_dollars_fp", "yes", "no"]
        ladder = get(body, key, nothing);
        isa(ladder, AbstractArray) && (levels += length(ladder));
    end

    return "gap $(gap.expected)->$(gap.received) detected, " *
        "recovery snapshot seq $(snapshots[end]["seq"]) with $(levels) levels";
end;

rung(12, "a dropped connection reconnects and resubscribes") do

    snapshots_before = length(snapshots);
    gaps_before = length(gaps);

    socket = stream.ws;
    isnothing(socket) && throw(ErrorException("there is no live socket to drop"));

    # Kill the underlying io rather than closing the websocket politely. A
    # graceful close can let the receive loop exit cleanly and skip the
    # reconnect branch altogether; a failure mid-read is what a real network
    # drop looks like. `running` is left true, so the stream must heal itself
    # with no intervention.
    dropped_at = time();
    try
        close(socket.io);
    catch
        # already closing, which is fine -
    end

    deadline = time() + 90.0;
    while (time() < deadline && (length(snapshots) == snapshots_before ||
        isempty(stream.sids)))
        sleep(0.25);
    end
    healed_at = time();

    isrunning(stream) ||
        throw(ErrorException("the stream did not survive the disconnection. A dropped " *
            "socket must not end the recorder."));
    isempty(stream.sids) &&
        throw(ErrorException("the stream reconnected but never resubscribed, so no data " *
            "will arrive on the new connection."));
    length(snapshots) > snapshots_before ||
        throw(ErrorException("reconnected and resubscribed, but no fresh snapshot arrived " *
            "in 90 s, so the local book was never re-established."));

    # A new connection means a new subscription, whose seq restarts near 1. If
    # _run_stream! did not clear last_seq, that restart would read as an
    # enormous backwards jump and report a gap that did not happen.
    if (length(gaps) != gaps_before)
        throw(ErrorException("the reconnect produced $(length(gaps) - gaps_before) " *
            "spurious gap(s). last_seq was not cleared for the new subscription, so the " *
            "new connection's numbering is being compared against the old one's."));
    end

    return "healed in $(round(healed_at - dropped_at; digits = 1)) s, " *
        "resubscribed as $(join(["$(c)->$(s)" for (c, s) ∈ sort(collect(stream.sids))], ", ")) " *
        "with a fresh snapshot, no spurious gap";
end;

rung(13, "the stream stops cleanly") do

    stop!(stream);

    deadline = time() + 10.0;
    while (time() < deadline && isrunning(stream) == true)
        sleep(0.25);
    end

    isrunning(stream) && throw(ErrorException("the stream still reports running 10 s after stop!"));

    return "stopped";
end;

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
isempty(deltas) && println("  none arrived");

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
failed = [r for r ∈ RESULTS if r[3] == false];
for (number, name, passed) ∈ RESULTS
    println("  [$(lpad(number, 2))] ", passed ? "ok     " : "FAILED ", name);
end
println("=" ^ 78);

if (isempty(failed) == true)
    println("The websocket stream works: it connected, subscribed, delivered a snapshot");
    println("and $(length(deltas)) deltas on $(ticker), the sequence numbers agree with the");
    println("gap detector, and a gap was both detected and recovered with a fresh snapshot.");
    exit(0);
end

println("$(length(failed)) rung(s) failed. Fix the lowest-numbered one first: a later rung");
println("cannot be trusted while an earlier one is broken.");
exit(1);
