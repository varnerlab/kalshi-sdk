# =============================================================================
# KalshiSDK | smoke test
# =============================================================================
# Walks from "does the package load" up to "does the exchange accept the key",
# one rung at a time, so a failure tells you which layer broke rather than just
# that something did.
#
#   julia --project=. scripts/smoke.jl
#
# Rungs 1 to 6 make no network calls. Rungs 7 to 12 read public data, which the
# exchange serves whichever key signs the request. Rung 13 reads the balance of
# the account, and is the first rung that needs the right key. A 401 on rung 13
# after twelve passes means the key belongs to the other environment: a key
# made on kalshi.com works on the production host only, and a key made on
# demo.kalshi.co works on the demo host only.
#
# The script exits with code 0 when every rung passed, and with code 1
# otherwise. It reads data only: it places no orders.
# =============================================================================
using KalshiSDK
using DataFrames
using Dates
import HTTP
import JSON

const _PATH_TO_ROOT = dirname(dirname(@__FILE__));

# one entry per rung that ran: its number, its name, and whether it passed -
const RESULTS = Vector{Tuple{Int,String,Bool}}();

# what the rungs share. Rung 2 sets the client. Rung 9 sets the ticker of an
# open market, and whether that market quotes a bid -
client = nothing;
open_ticker = nothing;
open_ticker_has_bid = false;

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

# --- the rungs. Each function is the check of one rung -----------------------

"""
    check_openssl() -> String

Rung 1: `openssl` signs every request, so it has to be on the PATH.
"""
function check_openssl()::String

    path = Sys.which("openssl");
    if (isnothing(path) == true)
        throw(ErrorException("openssl not found; install it first"));
    end

    return String(path);
end

"""
    check_client_loads() -> String

Rung 2: `conf/Configuration.toml` loads into a client. Sets the global `client`.
"""
function check_client_loads()::String

    global client = load_client(joinpath(_PATH_TO_ROOT, "conf", "Configuration.toml"));

    return client.base_url;
end

"""
    check_private_key() -> String

Rung 3: the private key file can be read, and `openssl` can tell which
algorithm the key uses.
"""
function check_private_key()::String

    return string(KalshiSDK._detect_key_type(client.private_key_path));
end

"""
    check_url() -> String

Rung 4: `url(...)` builds the request URL of an endpoint model.
"""
function check_url()::String

    request_url = url(client, build(MyKalshiGetExchangeStatusEndpointModel));
    if (endswith(request_url, "/trade-api/v2/exchange/status") == false)
        throw(ErrorException("unexpected URL: $(request_url)"));
    end

    return request_url;
end

"""
    check_signature() -> String

Rung 5: the private key signs a request, and the three headers the exchange
reads are all there. This rung proves that the key can sign. It does not prove
that the exchange accepts the signature, which is rung 13.
"""
function check_signature()::String

    request_url = url(client, build(MyKalshiGetExchangeStatusEndpointModel));
    headers = Dict(KalshiSDK._build_headers!(client, "GET", request_url));

    for key ∈ ["KALSHI-ACCESS-KEY", "KALSHI-ACCESS-SIGNATURE", "KALSHI-ACCESS-TIMESTAMP"]
        if (haskey(headers, key) == false)
            throw(ErrorException("the headers are missing $(key)"));
        end
    end

    return "signature is $(length(headers["KALSHI-ACCESS-SIGNATURE"])) characters";
end

"""
    check_hierarchy() -> String

Rung 6: the endpoint models sit under the abstract types they should, which is
what keeps a market data model from being sent as an order.
"""
function check_hierarchy()::String

    if ((MyKalshiGetMarketsEndpointModel <: AbstractKalshiMarketDataEndpointModel) == false)
        throw(ErrorException("the market endpoints are not under the market data branch"));
    end
    if ((MyKalshiCreateOrderEndpointModel <: AbstractKalshiTradingEndpointModel) == false)
        throw(ErrorException("the order endpoints are not under the trading branch"));
    end

    return "market data and trading branches are distinct";
end

"""
    check_clock() -> String

Rung 7: the clock of this machine is within ten seconds of the clock of the
exchange. The timestamp is part of every signature, and the exchange rejects a
signature whose timestamp is too far from its own time.
"""
function check_clock()::String

    request_url = url(client, build(MyKalshiGetExchangeStatusEndpointModel));
    headers = KalshiSDK._build_headers!(client, "GET", request_url);
    response = HTTP.request("GET", request_url, headers; status_exception = false);

    if (HTTP.hasheader(response, "Date") == false)
        return "no Date header; skipped";
    end

    date_text = strip(replace(HTTP.header(response, "Date"), "GMT" => ""));
    server_time = DateTime(date_text, dateformat"e, d u y H:M:S");
    skew = abs((now(UTC) - server_time).value) / 1000.0;

    if (skew > 10.0)
        throw(ErrorException("your clock is $(round(skew, digits = 1)) s from the exchange; " *
            "signatures will be rejected. Enable NTP."));
    end

    return "$(round(skew, digits = 1)) s skew";
end

"""
    parse_json_body(model_type::Type, body::String)

A response handler that returns the parsed JSON of a response, for the rungs
that look at what the exchange sent and not at a table.
"""
function parse_json_body(model_type::Type, body::String)

    return JSON.parse(body);
end

"""
    check_exchange_status() -> String

Rung 8: a request reaches the exchange and a response comes back. The exchange
status is public data, so this rung passes with any key.
"""
function check_exchange_status()::String

    payload = api(client, build(MyKalshiGetExchangeStatusEndpointModel); handler = parse_json_body);

    return "keys: " * join(sort(collect(keys(payload))), ", ");
end

"""
    check_markets() -> String

Rung 9: the default handler turns the markets response into a table. Sets the
globals `open_ticker` and `open_ticker_has_bid` for the rungs that follow: the
first open market that quotes a bid, or the first open market when none does.
"""
function check_markets()::String

    # mve_filter leaves out the multivariate markets. The exchange lists those
    # first, by the thousand, and their order books are empty -
    table = api(client, build(MyKalshiGetMarketsEndpointModel, (status = "open",
        mve_filter = "exclude", limit = 1000)); max_pages = 1);

    if (nrow(table) == 0)
        return "no open markets on this host right now";
    end

    if (all(ismissing, table.ticker) == true)
        throw(ErrorException("the markets came back with no ticker field; " *
            "run rung 12 to see what the exchange sent"));
    end
    if (all(ismissing, table.yes_bid) == true)
        throw(ErrorException("every yes_bid is missing: the handler is reading the " *
            "wrong field. Run rung 12."));
    end

    # prefer a market that quotes a bid. A bid is a resting order, so the order
    # book of such a market cannot be empty, and rung 10 can say so -
    for row ∈ eachrow(table)

        if (ismissing(row.ticker) == true)
            continue;
        end

        has_bid = false;
        if (ismissing(row.yes_bid) == false && row.yes_bid > 0.0)
            has_bid = true;
        end

        # take the first market, and replace it with the first that has a bid -
        if (isnothing(open_ticker) == true || (has_bid == true && open_ticker_has_bid == false))
            global open_ticker = String(row.ticker);
            global open_ticker_has_bid = has_bid;
        end
    end

    return "$(nrow(table)) markets, using $(open_ticker)";
end

"""
    check_orderbook() -> String

Rung 10: the order book handler returns price levels, in dollars. A market that
quotes a bid has at least one resting order, so an empty table for such a market
means the handler did not find the ladders in the response.
"""
function check_orderbook()::String

    if (isnothing(open_ticker) == true)
        return "skipped: rung 9 found no open market";
    end

    book = api(client, build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = open_ticker,
        depth = 10)));

    if (nrow(book) == 0 && open_ticker_has_bid == true)
        throw(ErrorException("$(open_ticker) quotes a bid, and its order book came back " *
            "with no price levels. The handler is not reading the ladders the exchange sent."));
    end
    if (nrow(book) == 0)
        return "the book is empty, and $(open_ticker) quotes no bid";
    end

    if (maximum(book.price) > 1.0)
        throw(ErrorException("a price of $(maximum(book.price)) is not in dollars; the " *
            "handler read a cents field as dollars"));
    end

    # a side with no resting orders has no best price -
    yes_prices = book[book.side .== "yes", :price];
    no_prices = book[book.side .== "no", :price];

    best_bid = missing;
    if (isempty(yes_prices) == false)
        best_bid = maximum(yes_prices);
    end

    best_ask = missing;
    if (isempty(no_prices) == false)
        best_ask = 1.0 - maximum(no_prices);
    end

    return "$(nrow(book)) levels, bid $(best_bid), ask $(best_ask)";
end

"""
    check_pagination() -> String

Rung 11: `api(...)` follows the cursor of a paginated endpoint. Two pages of
one trade each must hold more rows than one page.
"""
function check_pagination()::String

    if (isnothing(open_ticker) == true)
        return "skipped: rung 9 found no open market";
    end

    one_page = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = open_ticker, limit = 1));
        max_pages = 1);
    next_cursor = metadata(one_page, "next_cursor", nothing);

    if (isnothing(next_cursor) == true)
        return "only one page of trades on this market";
    end

    two_pages = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = open_ticker, limit = 1));
        max_pages = 2);

    if (nrow(two_pages) <= nrow(one_page))
        throw(ErrorException("two pages returned no more rows than one; the cursor is not " *
            "being followed"));
    end

    return "$(nrow(one_page)) row, then $(nrow(two_pages)) across two pages";
end

"""
    check_raw_fields() -> String

Rung 12: print the field names the exchange sends for one market. This is the
rung to read when a handler returns a column of `missing`: the exchange has
renamed fields before, and the names printed here are the names in force.
"""
function check_raw_fields()::String

    if (isnothing(open_ticker) == true)
        return "skipped: rung 9 found no open market";
    end

    payload = api(client, build(MyKalshiGetMarketEndpointModel, (ticker = open_ticker,));
        handler = parse_json_body);
    market = get(payload, "market", payload);

    println();
    println("    the exchange sent these fields for $(open_ticker):");
    for key ∈ sort(collect(keys(market)))

        value = market[key];
        rendered = repr(value);
        if (isa(value, Dict) == true || isa(value, AbstractArray) == true)
            rendered = "<nested>";
        end

        println("      $(rpad(key, 34)) $(first(rendered, 40))");
    end
    print("    ");

    return "$(length(keys(market))) fields";
end

"""
    check_key_accepted() -> String

Rung 13: the exchange accepts the key. The balance of the account is private
data, so this is the first request the exchange refuses when the key is wrong.
The balance itself is not printed.
"""
function check_key_accepted()::String

    try
        api(client, build(MyKalshiGetBalanceEndpointModel));
    catch exception

        if (isa(exception, KalshiError) == true && exception.status == 401)
            throw(ErrorException("the exchange refused the key (401). The client points at " *
                "$(client.base_url). A key made on kalshi.com works on the production host " *
                "only, and a key made on demo.kalshi.co works on the demo host only. Check " *
                "base_url and key_id in conf/Configuration.toml."));
        end
        rethrow();
    end

    return "the balance of the account was read";
end

# --- run the rungs -----------------------------------------------------------
println("=" ^ 78);
println("KalshiSDK smoke test");
println("=" ^ 78);

# the first six rungs make no network calls, and each needs the ones before it,
# so the first failure among them ends the run -
offline_rungs = [
    (1, "openssl is on the PATH", check_openssl),
    (2, "the client loads", check_client_loads),
    (3, "the private key is readable", check_private_key),
    (4, "url(...) builds a request URL", check_url),
    (5, "the request signs", check_signature),
    (6, "the type hierarchy is wired", check_hierarchy),
];
for (number, name, check) ∈ offline_rungs
    if (run_rung(number, name, check) == false)
        exit(1);
    end
end

# rung 8 is the first request for data. Nothing after it can pass when it fails -
run_rung(7, "the system clock agrees with the exchange", check_clock);
if (run_rung(8, "GET /exchange/status", check_exchange_status) == false)
    exit(1);
end

# the remaining rungs all run, so one report shows everything that is wrong -
run_rung(9, "GET /markets, with the default handler", check_markets);
run_rung(10, "GET /markets/{ticker}/orderbook", check_orderbook);
run_rung(11, "pagination follows a cursor", check_pagination);
run_rung(12, "raw field names from the exchange", check_raw_fields);
run_rung(13, "the exchange accepts the key", check_key_accepted);

# --- the report --------------------------------------------------------------
failed = Tuple{Int,String,Bool}[];
for result ∈ RESULTS
    if (result[3] == false)
        push!(failed, result);
    end
end

println();
println("=" ^ 78);
if (isempty(failed) == true)
    println("All $(length(RESULTS)) rungs passed. The SDK talks to $(client.base_url),");
    println("and the exchange accepts the key.");
    println("=" ^ 78);
    exit(0);
end

println("$(length(failed)) of $(length(RESULTS)) rungs failed:");
for (number, name, passed) ∈ failed
    println("  [$(number)] $(name)");
end
println();
println("Fix the lowest numbered failure first: a later rung cannot be trusted while");
println("an earlier one is broken.");
println("=" ^ 78);
exit(1);
