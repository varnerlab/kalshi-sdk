# =============================================================================
# KalshiSDK | capture response fixtures
# =============================================================================
# Saves one real response per endpoint into test/fixtures/, so the test suite
# checks the handlers against what the exchange actually sends rather than
# against our reading of its schema.
#
#   julia --project=. scripts/capture_fixtures.jl
#
# The script discovers live tickers first, then walks the read endpoints. A
# failure on one is recorded and the rest continue, so one bad call does not
# cost you the others. The script exits with code 1 when any capture failed.
#
# It never calls a write endpoint. Nothing here can place an order.
#
# Two things to know about the files it writes:
#
#   1. They are pretty printed, so a change in the API shows up as a readable
#      diff in git rather than as one reflowed line.
#   2. The fields named in REDACTED_KEYS are replaced with "<redacted>" before
#      the file is written, because these fixtures get committed and a response
#      from a portfolio endpoint can name your account. The fixtures are
#      therefore not byte identical to the responses; everything the handlers
#      read is untouched.
# =============================================================================
using KalshiSDK
using Dates
import JSON

const _PATH_TO_ROOT = dirname(dirname(@__FILE__));
const _PATH_TO_FIXTURES = joinpath(_PATH_TO_ROOT, "test", "fixtures");

# fields that can identify an account. We never commit these -
const REDACTED_KEYS = Set([
    "member_id", "user_id", "owner_id", "subaccount", "subaccount_id",
    "subtrader_id", "fcm_subtrader_id", "api_key", "api_key_id",
    "client_order_id", "email", "username",
]);

const PAUSE_SECONDS = 0.25;
const RESULTS = Vector{Tuple{String,Symbol,String}}();

# --- private helpers ---------------------------------------------------------
"""
    _redact!(value)

Walk a parsed response and replace the value of any key in `REDACTED_KEYS` with
`"<redacted>"`. Mutates the dictionaries in place.
"""
function _redact!(value)

    if (isa(value, Dict) == true)

        for key ∈ collect(keys(value))
            if (in(key, REDACTED_KEYS) == true)
                value[key] = "<redacted>";
            else
                _redact!(value[key]);
            end
        end

        return value;
    end

    if (isa(value, AbstractArray) == true)

        for element ∈ value
            _redact!(element);
        end
    end

    return value;
end

"""
    _text(record::Dict, key::String) -> Union{Nothing,String}

Read a string field out of a raw response record. Discovery reads the raw
dictionaries rather than a handler's table, because it needs fields the tables
leave out, e.g. `series_ticker`.
"""
function _text(record::Dict, key::String)::Union{Nothing,String}

    if (haskey(record, key) == false)
        return nothing;
    end

    value = record[key];
    if (isa(value, String) == false || isempty(value) == true)
        return nothing;
    end

    return value;
end

"""
    _unix_from(text) -> Union{Nothing,Int64}

An RFC 3339 timestamp from a response, as a unix timestamp in seconds.
"""
function _unix_from(text)::Union{Nothing,Int64}

    if (isa(text, String) == false || isempty(text) == true)
        return nothing;
    end

    # DateTime holds no zone and reads at most three fraction digits, so the
    # fraction and the zone are cut off before parsing. The result is in whole
    # seconds, so the fraction is not needed -
    trimmed = replace(text, r"(\.\d+)?(Z|[+-]\d{2}:?\d{2})$" => "");
    stamp = tryparse(DateTime, trimmed);
    if (isnothing(stamp) == true)
        return nothing;
    end

    return round(Int64, datetime2unix(stamp));
end

"""
    _payload(client::KalshiClient, model) -> Dict

One page of an endpoint, parsed rather than tabulated.
"""
function _payload(client::KalshiClient, model)::Dict

    return api(client, model; handler = (T, body) -> JSON.parse(body), max_pages = 1);
end

"""
    _capture(name::String, model, client::KalshiClient) -> Bool

Call one endpoint and write its response to `test/fixtures/<name>.json`. Records
the outcome and never throws.
"""
function _capture(name::String, model, client::KalshiClient)::Bool

    print("  $(rpad(name, 38)) ");

    try
        payload = _payload(client, model);
        _redact!(payload);

        open(joinpath(_PATH_TO_FIXTURES, "$(name).json"), "w") do io
            JSON.print(io, payload, 2);
        end

        # say how much came back, so an empty fixture is obvious now and not later -
        rows = 0;
        for (_, value) ∈ payload
            if (isa(value, AbstractArray) == true)
                rows = max(rows, length(value));
            end
        end

        note = "$(rows) records";
        if (rows == 0)
            note = "single object or empty";
        end
        println("ok    $(note)");
        push!(RESULTS, (name, :ok, note));

        sleep(PAUSE_SECONDS);

        return true;
    catch exception

        message = first(replace(sprint(showerror, exception), "\n" => " "), 150);
        println("FAIL  $(message)");
        push!(RESULTS, (name, :failed, message));

        sleep(PAUSE_SECONDS);

        return false;
    end
end

"""
    _skip(name::String, reason::String)

Record an endpoint we could not reach because discovery found nothing to call it
with, e.g. no settled market on the demo exchange.
"""
function _skip(name::String, reason::String)

    println("  $(rpad(name, 38)) skip  $(reason)");
    push!(RESULTS, (name, :skipped, reason));

    return nothing;
end

# --- setup -------------------------------------------------------------------
println("=" ^ 78);
println("KalshiSDK fixture capture");
println("=" ^ 78);

mkpath(_PATH_TO_FIXTURES);

client = load_client(joinpath(_PATH_TO_ROOT, "conf", "Configuration.toml"));

println("host:     $(client.base_url)");
println("fixtures: $(_PATH_TO_FIXTURES)");
println();

# --- discovery ---------------------------------------------------------------
# One call gives a series, an event, and a market: ask for open events with
# their markets nested inside them -
println("discovering live tickers ...");

series_ticker = nothing;
event_ticker = nothing;
market_ticker = nothing;
second_market_ticker = nothing;
historical_ticker = nothing;
historical_close_ts = nothing;

try
    payload = _payload(client, build(MyKalshiGetEventsEndpointModel, (status = "open",
        limit = 5, with_nested_markets = true)));

    for event ∈ get(payload, "events", [])

        if (isa(event, Dict) == false)
            continue;
        end

        candidate_event = _text(event, "event_ticker");
        candidate_series = _text(event, "series_ticker");

        tickers = String[];
        markets = get(event, "markets", []);
        if (isa(markets, AbstractArray) == true)
            for market ∈ markets
                if (isa(market, Dict) == true)
                    candidate = _text(market, "ticker");
                    if (isnothing(candidate) == false)
                        push!(tickers, candidate);
                    end
                end
            end
        end

        # we want an event that gives all three at once -
        if (isnothing(candidate_event) == false && isnothing(candidate_series) == false &&
            isempty(tickers) == false)

            global event_ticker = candidate_event;
            global series_ticker = candidate_series;
            global market_ticker = first(tickers);

            # a second market for the batch endpoints, or the first again when
            # the event has only one -
            global second_market_ticker = first(tickers);
            if (length(tickers) > 1)
                global second_market_ticker = tickers[2];
            end
            break;
        end
    end
catch exception
    println("  could not list open events: " * sprint(showerror, exception));
end

try
    payload = _payload(client, build(MyKalshiGetHistoricalMarketsEndpointModel, (limit = 5,)));

    for market ∈ get(payload, "markets", [])

        if (isa(market, Dict) == false)
            continue;
        end

        candidate = _text(market, "ticker");
        if (isnothing(candidate) == false)
            global historical_ticker = candidate;
            global historical_close_ts = _unix_from(get(market, "close_time", nothing));
            break;
        end
    end
catch exception
    println("  could not list historical markets: " * sprint(showerror, exception));
end

println("  series:     $(something(series_ticker, "not found"))");
println("  event:      $(something(event_ticker, "not found"))");
println("  market:     $(something(market_ticker, "not found"))");
println("  historical: $(something(historical_ticker, "not found"))");
println();

# the live window is the last day. The historical window ends when that settled
# market closed, so the fixture holds candlesticks rather than nothing -
now_ts = round(Int64, datetime2unix(now(UTC)));
day_ago_ts = now_ts - 86_400;
historical_end_ts = something(historical_close_ts, now_ts - 7 * 86_400);
historical_start_ts = historical_end_ts - 86_400;

# --- capture -----------------------------------------------------------------
println("capturing ...");

# ---- exchange ----
_capture("GetExchangeStatus", build(MyKalshiGetExchangeStatusEndpointModel), client);
_capture("GetExchangeSchedule", build(MyKalshiGetExchangeScheduleEndpointModel), client);
_capture("GetUserDataTimestamp", build(MyKalshiGetUserDataTimestampEndpointModel), client);
_capture("GetSeriesFeeChanges",
    build(MyKalshiGetSeriesFeeChangesEndpointModel, (show_historical = true,)), client);

# ---- market ----
_capture("GetMarkets", build(MyKalshiGetMarketsEndpointModel, (status = "open", limit = 10)), client);
_capture("GetTrades", build(MyKalshiGetTradesEndpointModel, (limit = 25,)), client);
_capture("GetSeriesList", build(MyKalshiGetSeriesListEndpointModel, (include_volume = true,)), client);

if (isnothing(market_ticker) == true)
    _skip("GetMarket", "no open market found");
    _skip("GetMarketOrderbook", "no open market found");
    _skip("GetMarketOrderbooks", "no open market found");
    _skip("BatchGetMarketCandlesticks", "no open market found");
else
    _capture("GetMarket", build(MyKalshiGetMarketEndpointModel, (ticker = market_ticker,)), client);
    _capture("GetMarketOrderbook",
        build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = market_ticker, depth = 10)), client);
    _capture("GetMarketOrderbooks",
        build(MyKalshiGetMarketOrderbooksEndpointModel, (
            tickers = [market_ticker, second_market_ticker],)), client);
    _capture("BatchGetMarketCandlesticks",
        build(MyKalshiBatchGetMarketCandlesticksEndpointModel, (
            market_tickers = "$(market_ticker),$(second_market_ticker)",
            start_ts = day_ago_ts, end_ts = now_ts, period_interval = 60)), client);
end

if (isnothing(series_ticker) == true || isnothing(market_ticker) == true)
    _skip("GetMarketCandlesticks", "no series and market pair found");
else
    _capture("GetMarketCandlesticks",
        build(MyKalshiGetMarketCandlesticksEndpointModel, (series_ticker = series_ticker,
            ticker = market_ticker, start_ts = day_ago_ts, end_ts = now_ts,
            period_interval = 60)), client);
end

if (isnothing(series_ticker) == true)
    _skip("GetSeries", "no series found");
else
    _capture("GetSeries",
        build(MyKalshiGetSeriesEndpointModel, (series_ticker = series_ticker,
            include_volume = true)), client);
end

# ---- events ----
_capture("GetEvents", build(MyKalshiGetEventsEndpointModel, (status = "open", limit = 10)), client);
_capture("GetMultivariateEvents",
    build(MyKalshiGetMultivariateEventsEndpointModel, (limit = 10,)), client);
_capture("GetEventFeeChanges", build(MyKalshiGetEventFeeChangesEndpointModel, (limit = 10,)), client);

if (isnothing(event_ticker) == true)
    _skip("GetEvent", "no open event found");
    _skip("GetEventMetadata", "no open event found");
else
    _capture("GetEvent",
        build(MyKalshiGetEventEndpointModel, (event_ticker = event_ticker,
            with_nested_markets = true)), client);
    _capture("GetEventMetadata",
        build(MyKalshiGetEventMetadataEndpointModel, (event_ticker = event_ticker,)), client);
end

if (isnothing(series_ticker) == true || isnothing(event_ticker) == true)
    _skip("GetMarketCandlesticksByEvent", "no series and event pair found");
    _skip("GetEventForecastPercentilesHistory", "no series and event pair found");
else
    _capture("GetMarketCandlesticksByEvent",
        build(MyKalshiGetMarketCandlesticksByEventEndpointModel, (series_ticker = series_ticker,
            ticker = event_ticker, start_ts = day_ago_ts, end_ts = now_ts,
            period_interval = 60)), client);
    _capture("GetEventForecastPercentilesHistory",
        build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel, (
            series_ticker = series_ticker, ticker = event_ticker,
            percentiles = [2500, 5000, 7500], start_ts = day_ago_ts, end_ts = now_ts,
            period_interval = 60)), client);
end

# ---- historical ----
_capture("GetHistoricalCutoff", build(MyKalshiGetHistoricalCutoffEndpointModel), client);
_capture("GetHistoricalMarkets", build(MyKalshiGetHistoricalMarketsEndpointModel, (limit = 10,)), client);
_capture("GetTradesHistorical", build(MyKalshiGetTradesHistoricalEndpointModel, (limit = 25,)), client);

if (isnothing(historical_ticker) == true)
    _skip("GetHistoricalMarket", "no settled market found");
    _skip("GetMarketCandlesticksHistorical", "no settled market found");
else
    _capture("GetHistoricalMarket",
        build(MyKalshiGetHistoricalMarketEndpointModel, (ticker = historical_ticker,)), client);
    _capture("GetMarketCandlesticksHistorical",
        build(MyKalshiGetMarketCandlesticksHistoricalEndpointModel, (ticker = historical_ticker,
            start_ts = historical_start_ts, end_ts = historical_end_ts,
            period_interval = 60)), client);
end

_capture("GetHistoricalOrders", build(MyKalshiGetHistoricalOrdersEndpointModel, (limit = 10,)), client);
_capture("GetFillsHistorical", build(MyKalshiGetFillsHistoricalEndpointModel, (limit = 10,)), client);
_capture("GetHistoricalPositions",
    build(MyKalshiGetHistoricalPositionsEndpointModel, (limit = 10,)), client);

# ---- portfolio ----
# On an account that has never traded these come back empty, which is still a
# useful fixture: it pins the response shape -
_capture("GetBalance", build(MyKalshiGetBalanceEndpointModel), client);
_capture("GetPositions", build(MyKalshiGetPositionsEndpointModel, (limit = 10,)), client);
_capture("GetFills", build(MyKalshiGetFillsEndpointModel, (limit = 10,)), client);
_capture("GetSettlements", build(MyKalshiGetSettlementsEndpointModel, (limit = 10,)), client);

# ---- orders (read only; nothing here places or cancels anything) ----
_capture("GetOrders", build(MyKalshiGetOrdersEndpointModel, (limit = 10,)), client);
_capture("GetOrderQueuePositions", build(MyKalshiGetOrderQueuePositionsEndpointModel), client);

# --- the manifest ------------------------------------------------------------
# What was captured, from where, and when. A fixture that stops matching the API
# is only diagnosable if you know which host and date it came from -
manifest = Dict{String,Any}(
    "captured_at" => string(now(UTC)) * "Z",
    "host" => client.base_url,
    "julia_version" => string(VERSION),
    "discovered" => Dict{String,Any}(
        "series_ticker" => something(series_ticker, ""),
        "event_ticker" => something(event_ticker, ""),
        "market_ticker" => something(market_ticker, ""),
        "historical_ticker" => something(historical_ticker, ""),
    ),
    "endpoints" => Dict{String,Any}(name => Dict{String,Any}(
        "outcome" => string(outcome), "note" => note) for (name, outcome, note) ∈ RESULTS),
);

open(joinpath(_PATH_TO_FIXTURES, "manifest.json"), "w") do io
    JSON.print(io, manifest, 2);
end

# --- the report --------------------------------------------------------------
captured = count(r -> r[2] == :ok, RESULTS);
failed = filter(r -> r[2] == :failed, RESULTS);
skipped = filter(r -> r[2] == :skipped, RESULTS);

println();
println("=" ^ 78);
println("captured $(captured) of $(length(RESULTS)) endpoints into test/fixtures/");

if (isempty(skipped) == false)
    println();
    println("skipped $(length(skipped)) (discovery found nothing to call them with):");
    for (name, _, reason) ∈ skipped
        println("  $(rpad(name, 38)) $(reason)");
    end
end

if (isempty(failed) == false)
    println();
    println("failed $(length(failed)):");
    for (name, _, message) ∈ failed
        println("  $(rpad(name, 38)) $(message)");
    end
    println();
    println("A 400 usually means a parameter this SDK sends is wrong for that endpoint,");
    println("and a 404 means the path is wrong. Both live in src/Factory.jl.");
end

println();
println("Now run the suite: the fixtures are picked up automatically.");
println("  julia --project=. -e 'using Pkg; Pkg.test()'");
println("=" ^ 78);

# exit with code 1 when a capture failed, so a script that calls this one can tell -
if (isempty(failed) == false)
    exit(1);
end
