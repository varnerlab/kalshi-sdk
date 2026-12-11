# =============================================================================
# KalshiSDK | compile check
# =============================================================================
# Loads the package and reports what is wrong, one layer at a time. No
# credentials, no network. Run this before anything else:
#
#   julia --project=. scripts/compile_check.jl
#
# This exists because `Pkg.test()` on a package that does not load yet buries
# the one error that matters under a stacktrace from the test harness.
# =============================================================================
using DataFrames   # nrow, for the handler checks below

println("=" ^ 78);
println("KalshiSDK compile check");
println("julia ", VERSION);
println("=" ^ 78);

# --- 1. does the module load at all? ----------------------------------------
print("[1] the package loads ... ");
try
    @eval using KalshiSDK
    println("ok");
catch exception
    println("FAILED\n");
    showerror(stdout, exception, catch_backtrace());
    println();
    println("\nThis is a syntax or a load order error. The last line above that names a");
    println("file in src/ is where to look.");
    exit(1);
end

# --- 2. are the exports all there? ------------------------------------------
print("[2] every export resolves ... ");
missing_names = String[];
for name ∈ names(KalshiSDK)
    if (isdefined(KalshiSDK, name) == false)
        push!(missing_names, String(name));
    end
end
if (isempty(missing_names) == false)
    println("FAILED");
    println("    exported but not defined: ", join(missing_names, ", "));
    exit(1);
end
println("ok ($(length(names(KalshiSDK))) names)");

# --- 3. the hierarchy -------------------------------------------------------
print("[3] the type hierarchy ... ");
endpoint_types = Any[];
for name ∈ names(KalshiSDK)
    value = getfield(KalshiSDK, name);
    if (isa(value, Type) && isabstracttype(value) == false &&
        value <: KalshiSDK.AbstractKalshiEndpointModel)
        push!(endpoint_types, value);
    end
end
if (length(endpoint_types) != 43)
    println("FAILED");
    println("    expected 43 endpoint models, found $(length(endpoint_types))");
    exit(1);
end
println("ok (43 endpoint models under 9 abstract types)");

# --- 4. can every model be built, and every URL built from it? --------------
print("[4] every model builds a URL ... ");
key_path = tempname() * ".pem";
write(key_path, "not a key");
client = KalshiClient(KALSHI_DEMO_BASE_URL, KALSHI_DEMO_STREAM_URL, "id", key_path, :ed25519);

# a request body that passes the checks, for each endpoint that sends one -
order_body = Dict{String,Any}("ticker" => "M1", "side" => "bid", "count" => "1.00",
    "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross");
bodies = Dict{Any,Dict{String,Any}}(
    MyKalshiCreateOrderEndpointModel => order_body,
    MyKalshiBatchCreateOrdersEndpointModel => Dict{String,Any}("orders" => [order_body]),
    MyKalshiBatchCancelOrdersEndpointModel =>
        Dict{String,Any}("orders" => [Dict{String,Any}("order_id" => "O1")]),
    MyKalshiAmendOrderEndpointModel =>
        Dict{String,Any}("ticker" => "M1", "side" => "bid", "count" => "1.00"),
    MyKalshiDecreaseOrderEndpointModel => Dict{String,Any}("reduce_by" => "1.00"));

failures = String[];
for T ∈ endpoint_types
    try
        data = Dict{Symbol,Any}();
        for field ∈ fieldnames(T)
            field_type = fieldtype(T, field);
            if (Nothing <: field_type)
                continue;
            end

            # a plausible value of the type the field takes -
            if (field_type === String)
                data[field] = "TEST";
            elseif (field_type === Int64)
                data[field] = 1;
            else
                data[field] = bodies[T];
            end
        end

        # build the model from its required keys, and build its URL -
        request_url = url(client, build(T, (; data...)));
        if (occursin("{", request_url) == true)
            push!(failures, "$(T): unsubstituted path template");
        end
    catch exception
        push!(failures, "$(T): " * first(sprint(showerror, exception), 90));
    end
end
rm(key_path; force = true);

if (isempty(failures) == false)
    println("FAILED");
    for f ∈ failures
        println("    ", f);
    end
    exit(1);
end
println("ok");

# --- 5. the handlers, against a fixture response ----------------------------
print("[5] the handlers run ... ");
try
    book = process_orderbook_response_dataframe(MyKalshiGetMarketOrderbookEndpointModel,
        """{"orderbook":{"yes":[[8,300]],"no":[[56,146]]}}""");
    @assert nrow(book) == 2 "the orderbook handler returned $(nrow(book)) rows, expected 2"
    @assert maximum(book.price) <= 1.0 "a price is not in dollars"

    trades = process_trades_response_dataframe(MyKalshiGetTradesEndpointModel,
        """{"trades":[{"trade_id":"a1","yes_price":42}]}""");
    @assert trades.yes_price[1] ≈ 0.42 "cents were not converted to dollars"

    println("ok");
catch exception
    println("FAILED\n");
    showerror(stdout, exception, catch_backtrace());
    println();
    exit(1);
end

# --- 6. the trading verbs, as far as they go without a network --------------
print("[6] the order payload converts ... ");
try
    payload = KalshiSDK._order_payload(build(MyKalshiLimitOrderModel, (ticker = "M1",
        action = "buy", side = "yes", count = 1.0, price = 0.42)));
    @assert payload["side"] == "bid" "buying YES is a bid on the YES book"
    @assert payload["price"] == "0.4200" "the price is not a FixedPointDollars string"
    @assert payload["count"] == "1.00" "the count is not a FixedPointCount string"
    @assert haskey(payload, "action") == false "action is a V1 field and was sent"
    @assert haskey(payload, "type") == false "type is a response field and was sent"
    @assert haskey(payload, "yes_price") == false "yes_price is a V1 field and was sent"

    # buying NO at 0.58 is selling YES at 0.42: the same order on the wire -
    no_payload = KalshiSDK._order_payload(build(MyKalshiLimitOrderModel, (ticker = "M1",
        action = "buy", side = "no", count = 1.0, price = 0.58)));
    @assert no_payload["side"] == "ask" "buying NO is an ask on the YES book"
    @assert no_payload["price"] == "0.4200" "a NO price was not restated as a YES price"
    println("ok");
catch exception
    println("FAILED\n");
    showerror(stdout, exception, catch_backtrace());
    println();
    exit(1);
end

# --- 7. the stream, built but not connected --------------------------------
print("[7] the stream builds ... ");
try
    stream_key_path = tempname() * ".pem";
    write(stream_key_path, "not a key");
    stream_client = KalshiClient(KALSHI_DEMO_BASE_URL, KALSHI_DEMO_STREAM_URL,
        "id", stream_key_path, :ed25519);

    stream = connect_market_stream(stream_client;
        channels = ["orderbook_delta"], market_tickers = ["M1"]);
    on_orderbook_delta(stream, event -> nothing);
    on_sequence_gap(stream, gap -> nothing);

    @assert isrunning(stream) == false "a stream that was never started reports running"
    @assert endswith(stream.stream_url, "/trade-api/ws/v2") "the websocket path is wrong"

    # the gap check is the part that matters, and it needs no connection
    @assert KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 1) == true
    @assert KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 3) == false

    rm(stream_key_path; force = true);
    println("ok");
catch exception
    println("FAILED\n");
    showerror(stdout, exception, catch_backtrace());
    println();
    exit(1);
end

println();
println("=" ^ 78);
println("The package compiles and its surface works offline.");
println();
println("Next:");
println("  julia --project=. -e 'using Pkg; Pkg.test()'   # the full suite");
println("  julia --project=. scripts/smoke.jl             # needs credentials");
println("=" ^ 78);
