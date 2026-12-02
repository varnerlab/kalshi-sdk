# =============================================================================
# KalshiSDK | smoke test
# =============================================================================
# Walks from "does the package load" up to "does a handler shape the data", one
# rung at a time, so a failure tells you which layer broke rather than just
# that something did.
#
#   julia --project=. scripts/smoke.jl
#
# Rungs 1 to 6 make no network calls. If rung 6 passes and rung 8 returns 401,
# the code is fine and the problem is the key or the clock.
# =============================================================================
using KalshiSDK
using DataFrames
using Dates
import HTTP
import JSON

const _PATH_TO_ROOT = dirname(dirname(@__FILE__));
const RESULTS = Vector{Tuple{Int,String,Bool}}();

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
println("KalshiSDK smoke test");
println("=" ^ 78);

client = nothing;
open_ticker = nothing;

rung(1, "openssl is on the PATH") do
    path = Sys.which("openssl");
    isnothing(path) && throw(ErrorException("openssl not found; install it first"));
    return String(path);
end || exit(1);

rung(2, "the client loads") do
    global client = load_client(joinpath(_PATH_TO_ROOT, "conf", "Configuration.toml"));
    return client.base_url;
end || exit(1);

rung(3, "the private key is readable") do
    return string(KalshiSDK._detect_key_type(client.private_key_path));
end || exit(1);

rung(4, "url(...) builds a request URL") do
    request_url = url(client, MyKalshiGetExchangeStatusEndpointModel());
    endswith(request_url, "/trade-api/v2/exchange/status") ||
        throw(ErrorException("unexpected URL: $(request_url)"));
    return request_url;
end || exit(1);

rung(5, "the request signs") do
    request_url = url(client, MyKalshiGetExchangeStatusEndpointModel());
    headers = Dict(KalshiSDK._build_headers!(client, "GET", request_url));
    for key ∈ ["KALSHI-ACCESS-KEY", "KALSHI-ACCESS-SIGNATURE", "KALSHI-ACCESS-TIMESTAMP"]
        haskey(headers, key) || throw(ErrorException("the headers are missing $(key)"));
    end
    return "signature is $(length(headers["KALSHI-ACCESS-SIGNATURE"])) characters";
end || exit(1);

rung(6, "the type hierarchy is wired") do
    MyKalshiGetMarketsEndpointModel <: AbstractKalshiMarketDataEndpointModel ||
        throw(ErrorException("the market endpoints are not under the market data branch"));
    MyKalshiCreateOrderEndpointModel <: AbstractKalshiTradingEndpointModel ||
        throw(ErrorException("the order endpoints are not under the trading branch"));
    return "market data and trading branches are distinct";
end || exit(1);

rung(7, "the system clock agrees with the exchange") do

    request_url = url(client, MyKalshiGetExchangeStatusEndpointModel());
    headers = KalshiSDK._build_headers!(client, "GET", request_url);
    response = HTTP.request("GET", request_url, headers; status_exception = false);

    HTTP.hasheader(response, "Date") || return "no Date header; skipped";

    date_text = strip(replace(HTTP.header(response, "Date"), "GMT" => ""));
    server_time = DateTime(date_text, dateformat"e, d u y H:M:S");
    skew = abs((now(UTC) - server_time).value) / 1000.0;

    if (skew > 10.0)
        throw(ErrorException("your clock is $(round(skew, digits = 1)) s from the exchange; " *
            "signatures will be rejected. Enable NTP."));
    end

    return "$(round(skew, digits = 1)) s skew";
end;

rung(8, "GET /exchange/status") do
    payload = api(client, MyKalshiGetExchangeStatusEndpointModel();
        handler = (T, body) -> JSON.parse(body));
    return "keys: " * join(sort(collect(keys(payload))), ", ");
end || exit(1);

rung(9, "GET /markets, with the default handler") do

    table = api(client, MyKalshiGetMarketsEndpointModel(status = "open", limit = 5);
        max_pages = 1);

    nrow(table) == 0 && return "no open markets on this host right now";

    present = collect(skipmissing(table.ticker));
    isempty(present) && throw(ErrorException("the markets came back with no ticker field; " *
        "run rung 12 to see what the exchange sent"));
    global open_ticker = String(first(present));

    all(ismissing, table.yes_bid) && throw(ErrorException("every yes_bid is missing: the " *
        "handler is reading the wrong field. Run rung 12."));

    return "$(nrow(table)) markets, first is $(open_ticker)";
end;

rung(10, "GET /markets/{ticker}/orderbook") do

    isnothing(open_ticker) && return "skipped: rung 9 found no open market";

    book = api(client, MyKalshiGetMarketOrderbookEndpointModel(ticker = open_ticker,
        depth = 10));

    nrow(book) == 0 && return "the book is empty, which is normal for a quiet market";

    maximum(book.price) > 1.0 && throw(ErrorException("a price of $(maximum(book.price)) " *
        "is not in dollars; the handler read a cents field as dollars"));

    yes_rows = book[book.side .== "yes", :];
    no_rows = book[book.side .== "no", :];
    best_bid = nrow(yes_rows) == 0 ? missing : maximum(yes_rows.price);
    best_ask = nrow(no_rows) == 0 ? missing : 1.0 - maximum(no_rows.price);

    return "$(nrow(book)) levels, bid $(best_bid), ask $(best_ask)";
end;

rung(11, "pagination follows a cursor") do

    isnothing(open_ticker) && return "skipped: rung 9 found no open market";

    one_page = api(client, MyKalshiGetTradesEndpointModel(ticker = open_ticker, limit = 1);
        max_pages = 1);
    next_cursor = metadata(one_page, "next_cursor", nothing);

    isnothing(next_cursor) && return "only one page of trades on this market";

    two_pages = api(client, MyKalshiGetTradesEndpointModel(ticker = open_ticker, limit = 1);
        max_pages = 2);

    nrow(two_pages) > nrow(one_page) ||
        throw(ErrorException("two pages returned no more rows than one; the cursor is not " *
            "being followed"));

    return "$(nrow(one_page)) row, then $(nrow(two_pages)) across two pages";
end;

rung(12, "raw field names from the exchange") do

    isnothing(open_ticker) && return "skipped: rung 9 found no open market";

    payload = api(client, MyKalshiGetMarketEndpointModel(ticker = open_ticker);
        handler = (T, body) -> JSON.parse(body));
    market = get(payload, "market", payload);

    println();
    println("    the exchange sent these fields for $(open_ticker):");
    for key ∈ sort(collect(keys(market)))
        value = market[key];
        rendered = isa(value, Union{Dict,AbstractArray}) ? "<nested>" : repr(value);
        println("      $(rpad(key, 34)) $(first(rendered, 40))");
    end
    print("    ");

    return "$(length(keys(market))) fields";
end;

println();
println("=" ^ 78);
failed = filter(r -> r[3] == false, RESULTS);
if (isempty(failed) == true)
    println("All $(length(RESULTS)) rungs passed. The SDK talks to $(client.base_url).");
else
    println("$(length(failed)) of $(length(RESULTS)) rungs failed:");
    for (number, name, _) ∈ failed
        println("  [$(number)] $(name)");
    end
    println();
    println("Fix the lowest numbered failure first: a later rung cannot be trusted while");
    println("an earlier one is broken.");
end
println("=" ^ 78);
