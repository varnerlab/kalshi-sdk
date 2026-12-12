using KalshiSDK
using DataFrames
using Dates
using Test

import JSON
import HTTP

# Every endpoint model in the package, found by reflection so a newly written
# endpoint is covered without touching this file.
const ENDPOINT_TYPES = begin
    types = Any[];
    for name ∈ names(KalshiSDK; all = false)
        value = getfield(KalshiSDK, name);
        if (isa(value, Type) == true && isabstracttype(value) == false &&
            value <: KalshiSDK.AbstractKalshiEndpointModel)
            push!(types, value);
        end
    end
    types
end

# A client we can build a URL with, without credentials or a network. The
# constructor checks that the private key file exists, so we make an empty one.
const FAKE_KEY = tempname() * ".pem";
write(FAKE_KEY, "not a key");
const CLIENT = KalshiClient(KALSHI_DEMO_BASE_URL, KALSHI_DEMO_STREAM_URL,
    "test-key-id", FAKE_KEY, :ed25519);

# A key that can sign, for the tests that run the stream against a server on
# this machine. It is made here and thrown away at the end: it has never been
# near an exchange. RSA, because every openssl build can make one.
const SIGNING_KEY = tempname() * ".pem";
run(pipeline(`openssl genrsa -out $(SIGNING_KEY) 2048`; stdout = devnull, stderr = devnull));

# a port on this machine that nothing is listening on -
function free_port()::Int

    port, probe = HTTP.Sockets.listenany(HTTP.Sockets.localhost, 18700);
    close(probe);

    return Int(port);
end

# a client whose REST host and websocket host are both a port on this machine -
function local_client(port::Int)::KalshiClient

    return KalshiClient("http://127.0.0.1:$(port)", "ws://127.0.0.1:$(port)",
        "test-key-id", SIGNING_KEY, :rsa);
end

# poll until `condition()` is true. Returns false when `seconds` pass first -
function wait_until(condition::Function; seconds::Float64 = 10.0)::Bool

    deadline = time() + seconds;
    while (time() < deadline)

        if (condition() == true)
            return true;
        end
        sleep(0.05);
    end

    return false;
end

# run `body` with logging switched off. The stream logs each connect, disconnect
# and refusal, which is right for a recorder and noise in a test run -
function quietly(body::Function)

    return Base.CoreLogging.with_logger(body, Base.CoreLogging.NullLogger());
end

# read every recorded line under <directory>/data, compressed or not -
function recorded_lines(directory::String)::Vector{Any}

    records = Any[];
    for name ∈ sort(readdir(joinpath(directory, "data")))

        path = joinpath(directory, "data", name);
        text = "";
        if (endswith(name, ".gz") == true)
            text = read(`gzip -dc $(path)`, String);
        else
            text = read(path, String);
        end

        for line ∈ eachline(IOBuffer(text))
            push!(records, JSON.parse(line));
        end
    end

    return records;
end

# read the event log of a recorder -
function logged_events(directory::String)::Vector{Any}

    events = Any[];
    for line ∈ eachline(joinpath(directory, "events.jsonl"))
        push!(events, JSON.parse(line));
    end

    return events;
end

# every operation of the Kalshi trade API: its method, its path, its model, and
# a value for each required key of the model. See test/operations.jl -
include(joinpath(@__DIR__, "operations.jl"));

# the required keys of each model, from the table of operations -
const REQUIRED_DATA = Dict{Any,NamedTuple}();
for (method, path, model, data) ∈ KALSHI_OPERATIONS
    REQUIRED_DATA[model] = data;
end

# build a model of type T from the value that the table of operations holds for
# each of its required keys -
function build_with_required_fields(T::Type)
    return build(T, REQUIRED_DATA[T]);
end

# the message of the error that `body` throws, or "" when it throws nothing -
function error_message(body::Function)::String

    try
        body();
    catch exception
        return sprint(showerror, exception);
    end

    return "";
end

# One method per branch of the hierarchy, to show that dispatching on a branch
# picks up every endpoint under it.
domain(model::AbstractKalshiEndpointModel) = :other;
domain(model::AbstractKalshiMarketDataEndpointModel) = :public;
domain(model::AbstractKalshiTradingEndpointModel) = :trading;

@testset "KalshiSDK.jl" begin

    # ------------------------------------------------------------- hierarchy

    @testset "coverage" begin
        @test length(ENDPOINT_TYPES) == 147
    end

    @testset "the table of operations holds every model once" begin

        # 147 operations in Kalshi's OpenAPI document, version 3.40.0
        @test length(KALSHI_OPERATIONS) == 147

        models = [row[3] for row ∈ KALSHI_OPERATIONS];
        @test length(unique(models)) == 147
        @test Set(models) == Set(ENDPOINT_TYPES)

        # no two operations share a method and a path
        @test length(unique([(row[1], row[2]) for row ∈ KALSHI_OPERATIONS])) == 147
    end

    @testset "every model sends the method and the path of its operation" begin
        for (method, path, T, data) ∈ KALSHI_OPERATIONS

            model = build(T, data);
            @test KalshiSDK._http_method(model) == method

            # the path of the operation, with any text but a slash where the
            # document writes a parameter such as {ticker}
            pieces = String[];
            for piece ∈ split(path, "/")
                if (startswith(piece, "{") == true)
                    push!(pieces, "[^/?]+");
                else
                    push!(pieces, piece);
                end
            end
            pattern = Regex("^" * KALSHI_DEMO_BASE_URL * "/trade-api/v2" * join(pieces, "/") * "(\\?.*)?\$");

            matched = (isnothing(match(pattern, url(CLIENT, model))) == false);
            if (matched == false)
                @info "the URL does not match the path of the operation" T path url(CLIENT, model)
            end
            @test matched == true
        end
    end

    @testset "every endpoint sits under the right branch" begin
        for T ∈ ENDPOINT_TYPES
            @test T <: AbstractKalshiEndpointModel
        end

        # the market data branch holds exactly the public endpoints -
        @test MyKalshiGetMarketsEndpointModel <: AbstractKalshiMarketEndpointModel
        @test MyKalshiGetMarketsEndpointModel <: AbstractKalshiMarketDataEndpointModel
        @test MyKalshiGetEventsEndpointModel <: AbstractKalshiEventEndpointModel
        @test MyKalshiGetHistoricalCutoffEndpointModel <: AbstractKalshiHistoricalEndpointModel
        @test MyKalshiGetExchangeStatusEndpointModel <: AbstractKalshiExchangeEndpointModel
        @test MyKalshiGetBalanceEndpointModel <: AbstractKalshiPortfolioEndpointModel
        @test MyKalshiCreateOrderEndpointModel <: AbstractKalshiTradingEndpointModel
        @test MyKalshiCreateOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel
        @test MyKalshiCreateRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel
        @test MyKalshiGetApiKeysEndpointModel <: AbstractKalshiAccountEndpointModel
        @test MyKalshiGetMilestonesEndpointModel <: AbstractKalshiLiveDataEndpointModel
        @test MyKalshiGetMilestonesEndpointModel <: AbstractKalshiMarketDataEndpointModel
        @test MyKalshiCreateWeatherPointMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel
        @test MyKalshiGetFCMOrdersEndpointModel <: AbstractKalshiFCMEndpointModel
        @test MyKalshiGetIncentiveProgramsEndpointModel <: AbstractKalshiExchangeEndpointModel
        @test MyKalshiGetSubaccountBalancesEndpointModel <: AbstractKalshiPortfolioEndpointModel

        # the split that matters: nothing that writes is public market data -
        @test !(MyKalshiCreateOrderEndpointModel <: AbstractKalshiMarketDataEndpointModel)
        @test !(MyKalshiGetBalanceEndpointModel <: AbstractKalshiMarketDataEndpointModel)
        @test !(MyKalshiGetMarketsEndpointModel <: AbstractKalshiTradingEndpointModel)
    end

    @testset "dispatching on a branch reaches every endpoint under it" begin
        # the point of the hierarchy: one method covers a whole domain.
        # These are defined at the top of the file, not here, because a @testset
        # is a local scope and this file's job is to prove the package loads.
        @test domain(build(MyKalshiGetMarketsEndpointModel)) == :public
        @test domain(build(MyKalshiGetEventsEndpointModel)) == :public
        @test domain(build(MyKalshiGetHistoricalCutoffEndpointModel)) == :public
        @test domain(build(MyKalshiGetExchangeStatusEndpointModel)) == :other
        @test domain(build_with_required_fields(MyKalshiCreateOrderEndpointModel)) == :trading
    end

    @testset "order models sit on their own root" begin
        @test MyKalshiLimitOrderModel <: AbstractKalshiOrderModel
        @test MyKalshiMarketOrderModel <: AbstractKalshiOrderModel
        @test !(MyKalshiLimitOrderModel <: AbstractKalshiEndpointModel)
    end

    # ------------------------------------------------------------------ urls

    @testset "every endpoint builds a URL from its required fields" begin
        for T ∈ ENDPOINT_TYPES

            @test hasmethod(url, Tuple{KalshiClient,T})

            request_url = url(CLIENT, build_with_required_fields(T));

            @test startswith(request_url, KALSHI_DEMO_BASE_URL)
            @test occursin("/trade-api/v2/", request_url)
            @test occursin("{", request_url) == false   # no unsubstituted template
            @test endswith(request_url, "?") == false
            @test endswith(request_url, "&") == false
            @test occursin("v2//", request_url) == false # no empty path parameter
        end
    end

    # ----------------------------------------------------------------- build

    @testset "every model has an empty constructor, and build(...) fills it in" begin
        for T ∈ vcat(ENDPOINT_TYPES, [MyKalshiLimitOrderModel, MyKalshiMarketOrderModel])
            @test length(methods(T)) == 1      # the empty constructor, and no other
            @test isa(T(), T) == true
        end

        for T ∈ ENDPOINT_TYPES
            @test isa(build_with_required_fields(T), T) == true
        end
    end

    @testset "build(...) copies the data into the fields" begin
        model = build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = "M1", depth = 10));
        @test model.ticker == "M1"
        @test model.depth == 10

        # a key that is left out, and a key that is given as nothing, are the same
        @test isnothing(build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = "M1",)).depth)
        @test isnothing(build(MyKalshiGetMarketOrderbookEndpointModel,
            (ticker = "M1", depth = nothing)).depth)

        # with no data at all: fine when the endpoint has no required key
        @test isnothing(build(MyKalshiGetMarketsEndpointModel).limit)
        @test isa(build(MyKalshiGetExchangeStatusEndpointModel),
            MyKalshiGetExchangeStatusEndpointModel) == true
    end

    @testset "a missing required key is refused, and the message names the key" begin
        @test_throws ArgumentError build(MyKalshiGetMarketEndpointModel)
        @test_throws ArgumentError build(MyKalshiGetMarketOrderbooksEndpointModel)
        @test_throws ArgumentError build(MyKalshiCreateOrderEndpointModel)

        message = error_message(() -> build(MyKalshiGetMarketCandlesticksEndpointModel, (
            series_ticker = "KXBTCD", ticker = "M1", end_ts = 2, period_interval = 1)));
        @test occursin("start_ts", message) == true
        @test occursin("MyKalshiGetMarketCandlesticksEndpointModel", message) == true
    end

    @testset "a key that the endpoint does not have is refused" begin

        # a NamedTuple takes any key, so a misspelled key would be dropped in silence
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (limt = 5,))

        message = error_message(() -> build(MyKalshiGetMarketsEndpointModel, (limt = 5,)));
        @test occursin("limt", message) == true
        @test occursin("limit", message) == true     # the keys that the endpoint has
    end

    @testset "a value of the wrong type is refused" begin
        @test_throws ArgumentError build(MyKalshiGetMarketEndpointModel, (ticker = 42,))
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (limit = 100.0,))
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (limit = "100",))
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (limit = true,))
        @test_throws ArgumentError build(MyKalshiGetEventEndpointModel,
            (event_ticker = "E1", with_nested_markets = "yes"))
        @test_throws ArgumentError build(MyKalshiCreateOrderEndpointModel, (payload = "{}",))

        # any integer is a number, and any text is text
        @test build(MyKalshiGetMarketsEndpointModel, (limit = Int32(5),)).limit === 5
        piece = SubString("M1-and-more", 1, 2);
        @test build(MyKalshiGetMarketEndpointModel, (ticker = piece,)).ticker == "M1"
    end

    @testset "data that is not a NamedTuple is refused with a hint" begin

        # (ticker = "M1") without the comma is the text "M1", not a NamedTuple
        message = error_message(() -> build(MyKalshiGetMarketEndpointModel, "M1"));
        @test occursin("NamedTuple", message) == true
        @test occursin("comma", message) == true
        @test_throws ArgumentError build(MyKalshiGetMarketEndpointModel, "M1")
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, Dict("ticker" => "M1"))
    end

    @testset "a value outside the limits of the exchange is refused" begin

        # the page size: 1 to 200 for events, 0 to 1000 for markets
        @test_throws ArgumentError build(MyKalshiGetEventsEndpointModel, (limit = 0,))
        @test_throws ArgumentError build(MyKalshiGetEventsEndpointModel, (limit = 201,))
        @test build(MyKalshiGetEventsEndpointModel, (limit = 200,)).limit == 200
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (limit = 1001,))
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (limit = -3,))
        @test build(MyKalshiGetMarketsEndpointModel, (limit = 1000,)).limit == 1000

        # a value from a list
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (status = "opne",))
        @test build(MyKalshiGetMarketsEndpointModel, (status = "open",)).status == "open"
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (mve_filter = "none",))
        @test_throws ArgumentError build(MyKalshiGetPositionsEndpointModel,
            (settlement_status = "x",))
        @test_throws ArgumentError build(MyKalshiGetMarketCandlesticksEndpointModel, (
            series_ticker = "S", ticker = "M1", start_ts = 1, end_ts = 2, period_interval = 7))
        message = error_message(() -> build(MyKalshiGetMarketsEndpointModel, (status = "opne",)));
        @test occursin("settled", message) == true   # the message lists what the key takes

        # numbers that cannot be negative
        @test_throws ArgumentError build(MyKalshiGetMarketOrderbookEndpointModel,
            (ticker = "M1", depth = 500))
        @test_throws ArgumentError build(MyKalshiGetOrdersEndpointModel, (subaccount = -2,))
        @test_throws ArgumentError build(MyKalshiGetTradesEndpointModel, (min_ts = -1,))

        # a range of time that ends before it starts
        @test_throws ArgumentError build(MyKalshiGetMarketCandlesticksEndpointModel, (
            series_ticker = "S", ticker = "M1", start_ts = 9, end_ts = 1, period_interval = 60))
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel,
            (min_close_ts = 9, max_close_ts = 1))
        @test_throws ArgumentError build(MyKalshiGetTradesEndpointModel, (min_ts = 9, max_ts = 1))

        # text that is blank filters nothing, and is a mistake
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (event_ticker = " ",))
        @test_throws ArgumentError build(MyKalshiGetMarketsEndpointModel, (cursor = "",))
    end

    @testset "a value that goes into the path cannot change the path" begin
        for ticker ∈ ["", " ", "A B", "A/B", "A?x=1", "A#b", "../portfolio/balance"]
            @test_throws ArgumentError build(MyKalshiGetMarketEndpointModel, (ticker = ticker,))
        end

        # any other character is escaped
        @test url(CLIENT, build(MyKalshiGetMarketEndpointModel, (ticker = "A%B",))) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets/A%25B"
    end

    @testset "url(...) checks the model again, because a field can be changed" begin
        model = build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = "M1", depth = 10));
        model.ticker = "";
        @test_throws ArgumentError url(CLIENT, model)

        model = build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = "M1", depth = 10));
        model.depth = 500;
        @test_throws ArgumentError url(CLIENT, model)
    end

    @testset "a model that was never built is refused by url(...)" begin
        message = error_message(() -> url(CLIENT, MyKalshiGetMarketEndpointModel()));
        @test occursin("build", message) == true
        @test_throws ArgumentError url(CLIENT, MyKalshiGetMarketEndpointModel())
        @test_throws ArgumentError url(CLIENT, MyKalshiGetMarketsEndpointModel())
    end

    @testset "a request body is checked for the keys the exchange requires" begin

        # an order needs its six required keys
        @test_throws ArgumentError build(MyKalshiCreateOrderEndpointModel,
            (payload = Dict{String,Any}("ticker" => "M1", "action" => "buy"),))
        message = error_message(() -> build(MyKalshiCreateOrderEndpointModel,
            (payload = Dict{String,Any}("ticker" => "M1"),)));
        @test occursin("price", message) == true

        # a batch needs at least one order, and each order needs its keys
        @test_throws ArgumentError build(MyKalshiBatchCreateOrdersEndpointModel,
            (payload = Dict{String,Any}("orders" => Any[]),))
        @test_throws ArgumentError build(MyKalshiBatchCreateOrdersEndpointModel,
            (payload = Dict{String,Any}("orders" => [Dict{String,Any}("ticker" => "M1")]),))
        @test_throws ArgumentError build(MyKalshiBatchCancelOrdersEndpointModel,
            (payload = Dict{String,Any}("orders" => Any[]),))

        # an amend needs the market, the side, and the count
        @test_throws ArgumentError build(MyKalshiAmendOrderEndpointModel,
            (order_id = "O1", payload = Dict{String,Any}("price" => "0.4200"),))

        # a decrease takes exactly one of reduce_by and reduce_to
        @test_throws ArgumentError build(MyKalshiDecreaseOrderEndpointModel,
            (order_id = "O1", payload = Dict{String,Any}("market_ticker" => "M1"),))
        @test_throws ArgumentError build(MyKalshiDecreaseOrderEndpointModel, (order_id = "O1",
            payload = Dict{String,Any}("reduce_by" => "1.00", "reduce_to" => "1.00")))
    end

    @testset "the positions endpoint takes sort_by" begin
        request_url = url(CLIENT, build(MyKalshiGetPositionsEndpointModel,
            (sort_by = "event_ticker",)));
        @test occursin("sort_by=event_ticker", request_url) == true
        @test_throws ArgumentError build(MyKalshiGetPositionsEndpointModel, (sort_by = "ticker",))
    end

    @testset "build(...) makes an order, with the two defaults" begin
        order = build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy", side = "yes",
            count = 1.0, price = 0.42));

        @test order.count === 1.0
        @test order.price === 0.42
        @test order.time_in_force == "good_till_canceled"
        @test order.self_trade_prevention_type == "taker_at_cross"
        @test isnothing(order.client_order_id) == true

        market_order = build(MyKalshiMarketOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 2.0, price = 0.99));
        @test market_order.time_in_force == "immediate_or_cancel"

        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0))                                  # no price
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.42, post_ony = true))   # a misspelled key
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = "0.42"))                  # text is not a price

        # a count is a Float64. A whole number is refused, and the message says what to write
        message = error_message(() -> build(MyKalshiLimitOrderModel, (ticker = "M1",
            action = "buy", side = "yes", count = 1, price = 0.42)));
        @test occursin("count", message) == true
        @test occursin("1.0", message) == true
    end

    @testset "an order that was never built is refused when it is sent" begin
        @test_throws ArgumentError KalshiSDK._order_payload(MyKalshiLimitOrderModel())
    end

    @testset "an endpoint with no parameters builds a bare path" begin
        @test url(CLIENT, build(MyKalshiGetExchangeStatusEndpointModel)) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/exchange/status"
        @test url(CLIENT, build(MyKalshiGetHistoricalCutoffEndpointModel)) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/historical/cutoff"
    end

    @testset "optional fields stay out of the query, and keys are sorted" begin
        @test url(CLIENT, build(MyKalshiGetMarketsEndpointModel)) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets"

        request_url = url(CLIENT, build(MyKalshiGetMarketsEndpointModel, (limit = 200,
            status = "open", series_ticker = "KXBTCD")));
        @test request_url ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets?limit=200&series_ticker=KXBTCD&status=open"
    end

    @testset "booleans encode lowercase, and text is escaped" begin
        request_url = url(CLIENT, build(MyKalshiGetEventEndpointModel, (event_ticker = "E1",
            with_nested_markets = true, exclude_markets = false)));
        @test occursin("with_nested_markets=true", request_url)
        @test occursin("exclude_markets=false", request_url)

        @test occursin("category=World%20Events",
            url(CLIENT, build(MyKalshiGetSeriesListEndpointModel, (category = "World Events",))))
    end

    @testset "path parameters are substituted" begin
        @test url(CLIENT, build(MyKalshiGetMarketOrderbookEndpointModel, (
            ticker = "KXBTCD-26DEC31-T100000", depth = 10))) ==
            "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets/KXBTCD-26DEC31-T100000/orderbook?depth=10"

        request_url = url(CLIENT, build(MyKalshiGetMarketCandlesticksEndpointModel, (
            series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31-T100000",
            start_ts = 1_700_000_000, end_ts = 1_700_003_600, period_interval = 60)));
        @test occursin("/series/KXBTCD/markets/KXBTCD-26DEC31-T100000/candlesticks", request_url)
        @test occursin("period_interval=60", request_url)
    end

    @testset "the signed path drops the host and the query string" begin
        @test KalshiSDK._signing_path("$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets?limit=10") ==
              "/trade-api/v2/markets"
    end

    # --------------------------------------------------------------- traits

    @testset "the write endpoints are the 52 that the document lists, and none is market data" begin
        writers = filter(T -> KalshiSDK._http_method(build_with_required_fields(T)) != "GET",
            ENDPOINT_TYPES);
        @test length(writers) == 52
        @test length(writers) == count(row -> row[1] != "GET", KALSHI_OPERATIONS)

        @test KalshiSDK._http_method(build_with_required_fields(
            MyKalshiCreateOrderEndpointModel)) == "POST"
        @test KalshiSDK._http_method(build_with_required_fields(
            MyKalshiCancelOrderEndpointModel)) == "DELETE"
        @test KalshiSDK._http_method(build(MyKalshiGetMarketsEndpointModel)) == "GET"

        # nothing that writes is public market data. A function that takes an
        # AbstractKalshiMarketDataEndpointModel can never change anything -
        for T ∈ writers
            @test (T <: AbstractKalshiMarketDataEndpointModel) == false
        end

        @test KalshiSDK._http_method(build_with_required_fields(
            MyKalshiUpdateOrderGroupLimitEndpointModel)) == "PUT"
    end

    @testset "a paginated endpoint has a cursor to page with" begin
        paginated = filter(T -> KalshiSDK._is_paginated(build_with_required_fields(T)),
            ENDPOINT_TYPES);
        @test length(paginated) == 30

        for T ∈ paginated
            @test in(:cursor, fieldnames(T))
        end

        @test KalshiSDK._is_paginated(build(MyKalshiGetTradesEndpointModel)) == true
        @test KalshiSDK._is_paginated(build(MyKalshiGetMarketEndpointModel, (ticker = "M1",))) == false
    end

    @testset "a body endpoint carries its payload" begin
        model = build(MyKalshiCreateOrderEndpointModel, (payload = ORDER_BODY,));
        @test KalshiSDK._request_body(model)["side"] == "bid"
        @test isnothing(KalshiSDK._request_body(build(MyKalshiGetMarketsEndpointModel)))
    end

    @testset "a request body is built from the fields, and a field left out is left out" begin

        model = build(MyKalshiCreateRFQEndpointModel, (market_ticker = "M1", contracts = 10,
            rest_remainder = false));
        @test KalshiSDK._request_body(model) == Dict{String,Any}("market_ticker" => "M1",
            "contracts" => 10, "rest_remainder" => false)

        # the body fields are not part of the URL
        @test url(CLIENT, model) == KALSHI_DEMO_BASE_URL * "/trade-api/v2/communications/rfqs"

        # a path field, two query fields, and one body field, each in its place
        model = build(MyKalshiUpdateOrderGroupLimitEndpointModel, (order_group_id = "G1",
            subaccount = 2, contracts_limit = 25));
        @test url(CLIENT, model) == KALSHI_DEMO_BASE_URL *
            "/trade-api/v2/portfolio/order_groups/G1/limit?subaccount=2"
        @test KalshiSDK._request_body(model) == Dict{String,Any}("contracts_limit" => 25)

        # a write with no body fields sends no body
        model = build(MyKalshiResetOrderGroupEndpointModel, (order_group_id = "G1",));
        @test isnothing(KalshiSDK._request_body(model)) == true

        # a list of dictionaries goes into the body as a list of dictionaries
        model = build(MyKalshiSetTargetBalanceAllocationEndpointModel, (allocations = [
            Dict("exchange_index" => 0, "percent" => 60), Dict("exchange_index" => 1, "percent" => 40)],));
        body = KalshiSDK._request_body(model);
        @test length(body["allocations"]) == 2
        @test body["allocations"][2]["percent"] == 40
        @test JSON.parse(JSON.json(body))["allocations"][1]["exchange_index"] == 0
    end

    @testset "a list in the query string repeats its key" begin

        model = build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = ["a", "b c"],));
        @test url(CLIENT, model) == KALSHI_DEMO_BASE_URL *
            "/trade-api/v2/live_data/batch?milestone_ids=a&milestone_ids=b%20c"

        model = build(MyKalshiGetStructuredTargetsEndpointModel, (ids = ["x", "y"], page_size = 50));
        @test endswith(url(CLIENT, model), "/structured_targets?ids=x&ids=y&page_size=50") == true

        # a list that was left out adds nothing
        @test endswith(url(CLIENT, build(MyKalshiGetStructuredTargetsEndpointModel)),
            "/structured_targets") == true
    end

    @testset "the order books and the forecast percentiles take a list, and send it as a repeated key" begin

        # the exchange reads tickers=A,B as one ticker, and returns one book
        model = build(MyKalshiGetMarketOrderbooksEndpointModel, (tickers = ["M1", "M2"],));
        @test model.tickers == ["M1", "M2"]
        @test url(CLIENT, model) == KALSHI_DEMO_BASE_URL *
            "/trade-api/v2/markets/orderbooks?tickers=M1&tickers=M2"
        @test_throws ArgumentError build(MyKalshiGetMarketOrderbooksEndpointModel, (tickers = "M1,M2",))
        @test_throws ArgumentError build(MyKalshiGetMarketOrderbooksEndpointModel, (tickers = String[],))
        too_many = ["M$(index)" for index ∈ 1:101];
        @test_throws ArgumentError build(MyKalshiGetMarketOrderbooksEndpointModel, (tickers = too_many,))

        # the exchange refuses percentiles=2500,5000: each value is a whole number of its own
        forecast = (series_ticker = "S1", ticker = "E1", percentiles = [2500, 5000, 7500],
            start_ts = 100, end_ts = 200, period_interval = 60);
        model = build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel, forecast);
        @test model.percentiles == [2500, 5000, 7500]
        @test occursin("percentiles=2500&percentiles=5000&percentiles=7500", url(CLIENT, model)) == true
        @test_throws ArgumentError build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel,
            merge(forecast, (percentiles = "2500,5000",)))
        @test_throws ArgumentError build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel,
            merge(forecast, (percentiles = [2500.0],)))
        @test_throws ArgumentError build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel,
            merge(forecast, (percentiles = Int64[],)))
        @test_throws ArgumentError build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel,
            merge(forecast, (percentiles = collect(1:11),)))

        # a percentile runs from 0 to 9999, and the message names the entry
        message = error_message(() -> build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel,
            merge(forecast, (percentiles = [5000, 10000],))));
        @test occursin("entry 2", message) == true
        @test occursin("9999", message) == true
    end

    @testset "a list is checked: its type, its length, and the keys of each entry" begin

        # text where a list goes, and a list that holds the wrong thing
        @test_throws ArgumentError build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = "a",))
        @test_throws ArgumentError build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = [1, 2],))
        @test_throws ArgumentError build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = ["a", " "],))

        # the exchange takes at most 100 milestones in one request
        too_many = ["m$(index)" for index ∈ 1:101];
        message = error_message(() -> build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = too_many,)));
        @test occursin("milestone_ids", message) == true
        @test occursin("100", message) == true

        # a batch needs at least two children
        one_child = [Dict("market_ticker" => "M1")];
        @test_throws ArgumentError build(MyKalshiCreateRFQBatchEndpointModel, (children = one_child,))
        @test_throws ArgumentError build(MyKalshiCreateRFQBatchEndpointModel, (children = ["M1", "M2"],))

        # each entry of min_bids needs both of its keys, and the message names the key
        bids = [Dict("rfq_id" => "R1", "bid_dollars" => "0.50"), Dict("rfq_id" => "R2")];
        message = error_message(() -> build(MyKalshiAcceptRFQBatchEndpointModel, (rfq_batch_id = "B1",
            accepted_side = "yes", min_bids = bids)));
        @test occursin("bid_dollars", message) == true
        @test occursin("entry 2", message) == true

        # a scope that the exchange does not have
        @test_throws ArgumentError build(MyKalshiGenerateApiKeyEndpointModel, (name = "k", scopes = ["admin"]))
        @test build(MyKalshiGenerateApiKeyEndpointModel, (name = "k", scopes = ["read"])).scopes == ["read"]

        # a dictionary field needs the keys that the exchange requires
        @test_throws ArgumentError build(MyKalshiSetEventContractExitTriggerEndpointModel, (ticker = "M1",
            take_profit_price = "0.80", slippage = Dict("unit" => "bps")))
    end

    @testset "an amount written as text must be a number, and a date must be a date" begin

        quote_data = (rfq_id = "R1", yes_bid = "0.56", no_bid = "0.42", rest_remainder = false);
        @test build(MyKalshiCreateQuoteEndpointModel, quote_data).yes_bid == "0.56"
        @test_throws ArgumentError build(MyKalshiCreateQuoteEndpointModel, merge(quote_data, (yes_bid = "fifty",)))
        @test_throws ArgumentError build(MyKalshiCreateQuoteEndpointModel, merge(quote_data, (no_bid = "-0.42",)))
        @test_throws ArgumentError build(MyKalshiCreateQuoteEndpointModel, merge(quote_data, (no_bid = "0.4.2",)))

        # a price given as a number is refused: the key takes text
        @test_throws ArgumentError build(MyKalshiCreateQuoteEndpointModel, merge(quote_data, (yes_bid = 0.56,)))

        flight = (carrier = "AA", flight_number = "100", date = "2026-12-31");
        @test build(MyKalshiGetFlightsEndpointModel, flight).date == "2026-12-31"
        @test_throws ArgumentError build(MyKalshiGetFlightsEndpointModel, merge(flight, (date = "12/31/2026",)))
        @test_throws ArgumentError build(MyKalshiGetFlightsEndpointModel, merge(flight, (date = "2026-02-30",)))

        # text that is longer than the exchange takes
        @test_throws ArgumentError build(MyKalshiGetFlightsEndpointModel, merge(flight, (carrier = "AAL",)))
        @test_throws ArgumentError build(MyKalshiSearchConcertsEndpointModel, (q = repeat("a", 81),))
    end

    @testset "the limits of the new endpoints" begin

        # a transfer of nothing is refused, and a transfer between unknown accounts
        transfer = (source = "event_contract", destination = "margined", amount = 10000);
        @test build(MyKalshiIntraExchangeInstanceTransferEndpointModel, transfer).amount == 10000
        @test_throws ArgumentError build(MyKalshiIntraExchangeInstanceTransferEndpointModel,
            merge(transfer, (amount = 0,)))
        @test_throws ArgumentError build(MyKalshiIntraExchangeInstanceTransferEndpointModel,
            merge(transfer, (source = "savings",)))

        # the batches endpoint takes at most 20 batches on a page
        @test_throws ArgumentError build(MyKalshiGetRFQBatchesEndpointModel, (limit = 21,))

        # a position transfer moves NO with a negative number, so a negative number is taken
        move = (source_subtrader_id = "u_a", target_subtrader_id = "e_b", market_ticker = "M1",
            position_centicount = -500, price_centicents = 4500);
        @test build(MyKalshiCreateFCMPositionTransferEndpointModel, move).position_centicount == -500
        @test_throws ArgumentError build(MyKalshiCreateFCMPositionTransferEndpointModel,
            merge(move, (price_centicents = 10001,)))

        # the weather window: the hours, and a range of time that ends before it starts
        @test_throws ArgumentError build(MyKalshiGetWeatherIndexEndpointModel, (city = "miami", from = 20, to = 10))

        # an identifier that goes into the path cannot change the path
        @test_throws ArgumentError build(MyKalshiDeleteApiKeyEndpointModel, (api_key = "a/b",))
        @test_throws ArgumentError build(MyKalshiGetRFQQuoteEndpointModel, (rfq_id = "R1", quote_id = "",))

        # the limit of the milestones endpoint is required
        message = error_message(() -> build(MyKalshiGetMilestonesEndpointModel));
        @test occursin("limit", message) == true
    end

    @testset "an order with an exit trigger needs the order keys and the trigger" begin

        @test_throws ArgumentError build(MyKalshiCreateOrderWithExitTriggerEndpointModel,
            (payload = ORDER_BODY,))
        model = build(MyKalshiCreateOrderWithExitTriggerEndpointModel,
            (payload = ORDER_WITH_EXIT_TRIGGER_BODY,));
        @test KalshiSDK._request_body(model)["exit_trigger"]["take_profit_price"] == "0.8000"
        @test endswith(url(CLIENT, model), "/portfolio/events/orders/with_exit_trigger") == true
    end

    @testset "submit sends an order with an exit trigger to the endpoint for it" begin
        port = free_port();
        seen = Any[];
        server = HTTP.serve!("127.0.0.1", port) do request
            push!(seen, (request.method, request.target, String(request.body)));
            return HTTP.Response(201, """{"order_id":"O1","fill_count":"0.00",
                "remaining_count":"1.00","ts_ms":1}""");
        end

        order = build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy", side = "yes",
            count = 1.0, price = 0.42));

        # with the keyword, the order goes to the endpoint that attaches the bracket
        placed = submit(local_client(port), order;
            exit_trigger = Dict("take_profit_price" => "0.8000"));
        @test placed.order_id == "O1"
        @test seen[1][1] == "POST"
        @test seen[1][2] == "/trade-api/v2/portfolio/events/orders/with_exit_trigger"
        body = JSON.parse(seen[1][3]);
        @test body["exit_trigger"] == Dict{String,Any}("take_profit_price" => "0.8000")
        @test body["price"] == "0.4200"

        # without the keyword, nothing changes: the plain order endpoint, and no trigger
        submit(local_client(port), order);
        @test seen[2][2] == "/trade-api/v2/portfolio/events/orders"
        @test haskey(JSON.parse(seen[2][3]), "exit_trigger") == false

        close(server);
    end

    @testset "a write is sent with its method, its path, and its JSON body" begin
        port = free_port();
        seen = Any[];
        server = HTTP.serve!("127.0.0.1", port) do request
            push!(seen, (request.method, request.target, String(request.body)));

            # the exchange answers a delete with no body at all
            if (request.method == "DELETE")
                return HTTP.Response(204, "");
            end
            return HTTP.Response(200, """{"order_group_id":"G1","subaccount":0}""");
        end

        client = local_client(port);

        # PUT, with one body field
        api(client, build(MyKalshiUpdateOrderGroupLimitEndpointModel, (order_group_id = "G1",
            contracts_limit = 25)));
        @test seen[1][1] == "PUT"
        @test seen[1][2] == "/trade-api/v2/portfolio/order_groups/G1/limit"
        @test JSON.parse(seen[1][3]) == Dict{String,Any}("contracts_limit" => 25)

        # PUT, with no body
        api(client, build(MyKalshiResetOrderGroupEndpointModel, (order_group_id = "G1",)));
        @test seen[2][1] == "PUT"
        @test seen[2][3] == ""

        # POST, and the response is read into a table
        table = api(client, build(MyKalshiCreateOrderGroupEndpointModel, (contracts_limit = 25,)));
        @test seen[3][1] == "POST"
        @test seen[3][2] == "/trade-api/v2/portfolio/order_groups/create"
        @test table.order_group_id == ["G1"]

        # DELETE, and a response with no body is an empty table, not an error
        table = api(client, build(MyKalshiDeleteRFQEndpointModel, (rfq_id = "R1",)));
        @test seen[4][1] == "DELETE"
        @test seen[4][2] == "/trade-api/v2/communications/rfqs/R1"
        @test isa(table, DataFrame) == true
        @test size(table) == (0, 0)

        close(server);
    end

    @testset "a response with no body is an empty table" begin
        @test size(process_generic_response_dataframe(MyKalshiDeleteRFQEndpointModel, "")) == (0, 0)
        @test size(process_generic_response_dataframe(MyKalshiDeleteRFQEndpointModel, " \n")) == (0, 0)
    end

    @testset "the cursor of the incentive programs is read from next_cursor" begin
        @test KalshiSDK._next_cursor("""{"incentive_programs":[],"next_cursor":"abc"}""") == "abc"
        @test isnothing(KalshiSDK._next_cursor("""{"incentive_programs":[],"next_cursor":""}""")) == true
        @test KalshiSDK._next_cursor("""{"cursor":"first","next_cursor":"second"}""") == "first"

        # and api follows it
        port = free_port();
        requests = Ref(0);
        server = HTTP.serve!("127.0.0.1", port) do request
            requests[] += 1;
            if (occursin("cursor=abc", request.target) == true)
                return HTTP.Response(200, """{"incentive_programs":[{"id":"p2"}],"next_cursor":""}""");
            end
            return HTTP.Response(200, """{"incentive_programs":[{"id":"p1"}],"next_cursor":"abc"}""");
        end

        table = api(local_client(port), build(MyKalshiGetIncentiveProgramsEndpointModel));
        @test requests[] == 2
        @test table.id == ["p1", "p2"]

        close(server);
    end

    @testset "the FCM endpoints read orders, fills, and positions with the typed handlers" begin
        orders = KalshiSDK._default_handler(MyKalshiGetFCMOrdersEndpointModel, """{"orders":[]}""");
        @test names(orders) == names(process_orders_response_dataframe(
            MyKalshiGetOrdersEndpointModel, """{"orders":[]}"""))

        fills = KalshiSDK._default_handler(MyKalshiGetFCMFillsEndpointModel, """{"fills":[]}""");
        @test names(fills) == names(process_fills_response_dataframe(
            MyKalshiGetFillsEndpointModel, """{"fills":[]}"""))

        positions = KalshiSDK._default_handler(MyKalshiGetFCMPositionsEndpointModel,
            """{"market_positions":[],"event_positions":[]}""");
        @test names(positions) == names(process_positions_response_dataframe(
            MyKalshiGetPositionsEndpointModel, """{"market_positions":[],"event_positions":[]}"""))
    end

    @testset "the next page URL carries the cursor and leaves the model alone" begin
        model = build(MyKalshiGetTradesEndpointModel, (ticker = "M1", limit = 1000));
        next_url = KalshiSDK._url_with_cursor(CLIENT, model, "CURSOR123");

        @test occursin("cursor=CURSOR123", next_url)
        @test isnothing(model.cursor)   # the caller's model is unchanged
    end

    @testset "the cursor of a page" begin
        @test KalshiSDK._next_cursor("""{"cursor":"abc"}""") == "abc"
        @test isnothing(KalshiSDK._next_cursor("""{"cursor":""}"""))
        @test isnothing(KalshiSDK._next_cursor("""{"cursor":null}"""))
        @test isnothing(KalshiSDK._next_cursor("""{}"""))
        @test isnothing(KalshiSDK._next_cursor("not json"))

        @test cursor(Dict{String,Any}("cursor" => "abc")) == "abc"
        @test isnothing(cursor(Dict{String,Any}()))
    end

    # ------------------------------------------------------------ page merge

    @testset "pages of tables are stacked in order" begin
        a = DataFrame(ticker = ["A"], volume = [1]);
        b = DataFrame(ticker = ["B"], volume = [2]);
        merged = KalshiSDK._merge_pages(a, Any[a, b]);

        @test nrow(merged) == 2
        @test merged.ticker == ["A", "B"]
    end

    @testset "a page with an extra column does not lose it" begin
        a = DataFrame(ticker = ["A"]);
        b = DataFrame(ticker = ["B"], extra = [9]);
        merged = KalshiSDK._merge_pages(a, Any[a, b]);

        @test nrow(merged) == 2
        @test in(:extra, propertynames(merged))
        @test ismissing(merged.extra[1])
    end

    # ------------------------------------------- requests, against a server
    #
    # These send real requests through api(...) to a server on this machine.

    @testset "a cursor that the exchange repeats ends the download with an error" begin
        port = free_port();
        requests = Ref(0);
        server = HTTP.serve!("127.0.0.1", port) do request
            requests[] += 1;

            # the same cursor on every page. The limit of twenty is for this
            # test only: without the guard under test, the download never ends
            if (requests[] >= 20)
                return HTTP.Response(200, """{"trades":[]}""");
            end
            return HTTP.Response(200, """{"trades":[{"trade_id":"t1"}],"cursor":"same"}""");
        end

        @test_throws ErrorException api(local_client(port),
            build(MyKalshiGetTradesEndpointModel, (ticker = "M1",)))
        @test requests[] == 2        # the page, and the page that repeated its cursor

        # the page cap must not hide the repeat: a caller who resumed from the
        # cursor that max_pages hands back would read the same page again
        @test_throws ErrorException api(local_client(port),
            build(MyKalshiGetTradesEndpointModel, (ticker = "M1",)); max_pages = 2)

        # and a page that hands back the cursor it was asked for is a repeat too
        @test_throws ErrorException api(local_client(port),
            build(MyKalshiGetTradesEndpointModel, (ticker = "M1", cursor = "same")); max_pages = 1)

        close(server);
    end

    @testset "a redirect is refused, so the signature is not sent on" begin
        port = free_port();
        followed = Ref(0);
        server = HTTP.serve!("127.0.0.1", port) do request
            if (startswith(request.target, "/elsewhere") == true)
                followed[] += 1;
                return HTTP.Response(200, """{"trades":[]}""");
            end
            return HTTP.Response(302, ["Location" => "http://127.0.0.1:$(port)/elsewhere"], "");
        end

        @test_throws KalshiError api(local_client(port),
            build(MyKalshiGetTradesEndpointModel, (ticker = "M1",)))
        @test followed[] == 0

        close(server);
    end

    @testset "a handler result that cannot be merged is refused after one page" begin
        port = free_port();
        requests = Ref(0);
        server = HTTP.serve!("127.0.0.1", port) do request
            requests[] += 1;
            if (requests[] >= 3)
                return HTTP.Response(200, """{"trades":[]}""");
            end
            return HTTP.Response(200, """{"trades":[],"cursor":"page$(requests[] + 1)"}""");
        end

        # a handler that returns the body as text. Two texts cannot be merged
        raw = (model_type, body) -> body;
        model = build(MyKalshiGetTradesEndpointModel, (ticker = "M1",));

        @test_throws ArgumentError api(local_client(port), model; handler = raw)
        @test requests[] == 1        # refused before the second page was requested

        # one page at a time is how such a handler is used
        @test occursin("cursor", api(local_client(port), model; handler = raw, max_pages = 1))

        close(server);
    end

    @testset "merged dictionaries do not keep the cursor of a page already read" begin
        port = free_port();
        requests = Ref(0);
        server = HTTP.serve!("127.0.0.1", port) do request
            requests[] += 1;
            if (requests[] == 1)
                return HTTP.Response(200, """{"trades":[{"trade_id":"t1"}],"cursor":"page2"}""");
            end
            return HTTP.Response(200, """{"trades":[{"trade_id":"t2"}]}""");   # last page: no cursor
        end

        as_dictionary = (model_type, body) -> JSON.parse(body);
        merged = api(local_client(port), build(MyKalshiGetTradesEndpointModel, (ticker = "M1",));
            handler = as_dictionary);

        @test length(merged["trades"]) == 2
        @test isnothing(cursor(merged)) == true      # every page was read

        close(server);
    end

    @testset "an interrupt during a request is not reported as a network failure" begin
        port = free_port();
        server = HTTP.serve!("127.0.0.1", port) do request
            sleep(3.0);                                  # hold the request open
            return HTTP.Response(200, """{"trades":[]}""");
        end

        caught = Ref{Any}(nothing);
        task = @async try
            api(local_client(port), build(MyKalshiGetTradesEndpointModel, (ticker = "M1",)));
        catch exception
            caught[] = exception;
        end

        sleep(1.0);
        schedule(task, InterruptException(); error = true);
        wait(task);

        @test isa(caught[], InterruptException) == true

        close(server);
    end

    # --------------------------------------------------------------- client

    @testset "the client needs a key that exists" begin
        @test_throws ArgumentError KalshiClient(KALSHI_DEMO_BASE_URL,
            KALSHI_DEMO_STREAM_URL, "id", "/no/such/key.pem", :ed25519)
        @test_throws ArgumentError KalshiClient(KALSHI_DEMO_BASE_URL,
            KALSHI_DEMO_STREAM_URL, "", FAKE_KEY, :ed25519)
    end

    @testset "printing a client does not print its key" begin
        # the default show for a struct prints every field, so @show client, a
        # client interpolated into a log line, or a stack frame carrying its
        # arguments would each write the key id out
        client = KalshiClient(KALSHI_DEMO_BASE_URL, KALSHI_DEMO_STREAM_URL,
            "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", FAKE_KEY, :ed25519);

        for rendered ∈ (repr(client), sprint(show, client),
            sprint(show, MIME"text/plain"(), client), string(client),
            "the client is $(client)")

            @test occursin("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", rendered) == false
            @test occursin("<key>", rendered) == true

            # what makes the printed client worth printing must survive
            @test occursin(KALSHI_DEMO_BASE_URL, rendered) == true
            @test occursin("ed25519", rendered) == true
        end

        # the key is still reachable for the code that needs to send it
        @test client.key_id == "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    end

    @testset "a trailing slash on the host is dropped" begin
        client = KalshiClient(KALSHI_DEMO_BASE_URL * "/", KALSHI_DEMO_STREAM_URL,
            "id", FAKE_KEY, :ed25519);
        @test url(client, build(MyKalshiGetExchangeStatusEndpointModel)) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/exchange/status"
    end

    @testset "the stream host is derived from the REST host" begin
        @test KalshiSDK._derive_stream_url("https://external-api.demo.kalshi.co") ==
              "wss://external-api-ws.demo.kalshi.co"
        @test KalshiSDK._derive_stream_url("https://external-api.kalshi.com") ==
              "wss://external-api-ws.kalshi.com"
        # already a websocket host, so it is left alone
        @test KalshiSDK._derive_stream_url("wss://external-api-ws.kalshi.com") ==
              "wss://external-api-ws.kalshi.com"
        @test KalshiSDK._derive_stream_url("wss://external-api-ws.demo.kalshi.co") ==
              "wss://external-api-ws.demo.kalshi.co"

        # a trailing slash, and a host that is not Kalshi at all
        @test KalshiSDK._derive_stream_url("https://external-api.kalshi.com/") ==
              "wss://external-api-ws.kalshi.com"
        @test KalshiSDK._derive_stream_url("http://localhost:8080") ==
              "wss://localhost:8080"

        # idempotent: deriving from its own output must change nothing. This is
        # what caught wss://wss://... — any scheme is stripped, not just http(s)
        for host ∈ [KALSHI_PRODUCTION_BASE_URL, KALSHI_DEMO_BASE_URL,
            KALSHI_PRODUCTION_STREAM_URL, KALSHI_DEMO_STREAM_URL,
            "http://localhost:8080"]
            once = KalshiSDK._derive_stream_url(host);
            @test KalshiSDK._derive_stream_url(once) == once
            @test startswith(once, "wss://") == true
            @test occursin("wss://wss://", once) == false
        end

        # and the exported stream constants are already their own derivation
        @test KalshiSDK._derive_stream_url(KALSHI_PRODUCTION_BASE_URL) ==
              KALSHI_PRODUCTION_STREAM_URL
        @test KalshiSDK._derive_stream_url(KALSHI_DEMO_BASE_URL) ==
              KALSHI_DEMO_STREAM_URL
    end

    @testset "load_client reads a file and reports what is wrong" begin
        directory = mktempdir();
        path = joinpath(directory, "Configuration.toml");

        write(path, """
        [Credentials]
        base_url = "https://external-api.demo.kalshi.co"
        key_id = "test-id"
        private_key_path = "$(FAKE_KEY)"
        """);

        client = load_client(path);
        @test client.key_id == "test-id"
        @test client.base_url == "https://external-api.demo.kalshi.co"
        @test client.stream_url == "wss://external-api-ws.demo.kalshi.co"
        @test client.keytype == :detect

        @test_throws ArgumentError load_client(joinpath(directory, "absent.toml"))
        @test_throws ArgumentError load_client(path; section = "NotThere")

        # a key the file names but which is not there
        write(path, """
        [Credentials]
        base_url = "https://external-api.demo.kalshi.co"
        key_id = "test-id"
        private_key_path = "/no/such/key.pem"
        """);
        @test_throws ArgumentError load_client(path)
    end

    @testset "a rendered exception does not carry credentials into the log" begin
        # what an HTTP.RequestError looks like when rendered: the whole failed
        # request, headers and all. A recorder disconnects routinely, so logging
        # this raw would fill a log file with the access key
        rendered = """
        HTTP.RequestError:
        GET /trade-api/ws/v2 HTTP/1.1
        Upgrade: websocket
        KALSHI-ACCESS-KEY: aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
        KALSHI-ACCESS-SIGNATURE: EXAMPLEc2lnbmF0dXJlIHBsYWNlaG9sZGVyIG5vdCByZWFsAAA==
        KALSHI-ACCESS-TIMESTAMP: 1796087287877
        Host: external-api-ws.kalshi.com
        Underlying error: EOFError: read end of file""";

        safe = KalshiSDK._redact_credentials(rendered);

        @test occursin("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", safe) == false
        @test occursin("EXAMPLEc2lnbmF0dXJl", safe) == false
        @test occursin("KALSHI-ACCESS-KEY: <key>", safe) == true
        @test occursin("KALSHI-ACCESS-SIGNATURE: <signature>", safe) == true

        # the diagnostics that make the log worth keeping must survive
        @test occursin("EOFError", safe) == true
        @test occursin("external-api-ws.kalshi.com", safe) == true
        @test occursin("/trade-api/ws/v2", safe) == true

        # the timestamp is not a secret, and it is useful for diagnosing skew
        @test occursin("1796087287877", safe) == true

        # text with nothing to redact comes back unchanged
        @test KalshiSDK._redact_credentials("EOFError: read end of file") ==
              "EOFError: read end of file"
    end

    @testset "the key is redacted in every spelling it can appear in" begin
        # a header list renders as pairs, not as header lines, so the colon
        # patterns do not see it
        pairs = """["KALSHI-ACCESS-KEY" => "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", """ *
                """"KALSHI-ACCESS-SIGNATURE" => "EXAMPLEc2lnbmF0dXJl", """ *
                """"Accept" => "application/json"]""";
        safe = KalshiSDK._redact_credentials(pairs);

        @test occursin("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", safe) == false
        @test occursin("EXAMPLEc2lnbmF0dXJl", safe) == false
        @test occursin("\"<key>\"", safe) == true
        @test occursin("\"<signature>\"", safe) == true
        @test occursin("application/json", safe) == true

        # a quoted TOML line or a logged settings dict carries the key under
        # its field name
        toml = """[Credentials]\nkey_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"\n""" *
               """private_key_path = "~/.kalshi/demo_private_key.pem"\n""";
        safe = KalshiSDK._redact_credentials(toml);

        @test occursin("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", safe) == false
        @test occursin("key_id = \"<key>\"", safe) == true

        # the path to the key is not the key, and it is what makes a
        # misconfiguration diagnosable
        @test occursin("~/.kalshi/demo_private_key.pem", safe) == true

        dict = """Dict("key_id" => "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")""";
        @test occursin("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            KalshiSDK._redact_credentials(dict)) == false
    end

    @testset "hidesignature hides only the signature" begin
        headers = ["KALSHI-ACCESS-KEY" => "id", "KALSHI-ACCESS-SIGNATURE" => "secret",
            "Accept" => "application/json"];
        hidden = Dict(hidesignature(headers));

        @test hidden["KALSHI-ACCESS-SIGNATURE"] == "<signature>"
        @test hidden["KALSHI-ACCESS-KEY"] == "id"
        @test hidden["Accept"] == "application/json"
    end

    # ---------------------------------------------------------- order models

    @testset "an order model checks what the exchange would reject" begin
        order = build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy", side = "yes",
            count = 10.0, price = 0.42));
        @test order.price ≈ 0.42
        @test order.count ≈ 10.0
        @test order.time_in_force == "good_till_canceled"
        @test order.self_trade_prevention_type == "taker_at_cross"

        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "", action = "buy",
            side = "yes", count = 1.0, price = 0.5))
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "BUY",
            side = "yes", count = 1.0, price = 0.5))
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "maybe", count = 1.0, price = 0.5))
        # a price in cents is the mistake this catches
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 42.0))
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.0))
    end

    @testset "the new order validations catch what V2 rejects" begin
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.5, time_in_force = "forever"))
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.5,
            self_trade_prevention_type = "whatever"))

        # a count finer than a hundredth of a contract
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 2.501, price = 0.5))
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 0.0, price = 0.5))

        # a market order cannot rest, so it cannot be good_till_canceled
        @test_throws ArgumentError build(MyKalshiMarketOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.9, time_in_force = "good_till_canceled"))

        # the price is required on a market order: it is the slippage cap
        @test_throws ArgumentError build(MyKalshiMarketOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0))

        market = build(MyKalshiMarketOrderModel, (ticker = "M1", action = "buy", side = "yes",
            count = 1.0, price = 0.9));
        @test market.time_in_force == "immediate_or_cancel"
    end

    @testset "the YES-side restatement, row by row" begin
        # the table that _book_side_and_price implements, written out literally
        table = [
            ("buy",  "yes", 0.42, "bid", 0.42),
            ("sell", "yes", 0.42, "ask", 0.42),
            ("buy",  "no",  0.42, "ask", 0.58),
            ("sell", "no",  0.42, "bid", 0.58),
        ];

        for (action, side, price, expected_side, expected_price) ∈ table
            book_side, wire_price = KalshiSDK._book_side_and_price(action, side, price);
            @test book_side == expected_side
            @test wire_price ≈ expected_price
        end
    end

    @testset "buying NO and selling YES are the same order" begin
        buy_no = KalshiSDK._book_side_and_price("buy", "no", 0.58);
        sell_yes = KalshiSDK._book_side_and_price("sell", "yes", 0.42);

        @test buy_no[1] == sell_yes[1]
        @test buy_no[2] ≈ sell_yes[2]

        # and the float residue of 1.0 - 0.58 does not survive to the wire
        @test KalshiSDK._fixed_point_dollars(buy_no[2]) ==
              KalshiSDK._fixed_point_dollars(sell_yes[2])
    end

    @testset "a price and a count become fixed point strings" begin
        @test KalshiSDK._fixed_point_dollars(0.42) == "0.4200"
        @test KalshiSDK._fixed_point_dollars(0.07) == "0.0700"
        @test KalshiSDK._fixed_point_dollars(0.425) == "0.4250"     # tenths of a cent are real
        @test KalshiSDK._fixed_point_dollars(0.4251) == "0.4251"
        @test KalshiSDK._fixed_point_dollars(0.9999) == "0.9999"
        @test_throws ArgumentError KalshiSDK._fixed_point_dollars(0.42515)

        # float residue formats as the price that was meant
        @test KalshiSDK._fixed_point_dollars(1.0 - 0.58) == "0.4200"

        @test KalshiSDK._fixed_point_count(10.0) == "10.00"
        @test KalshiSDK._fixed_point_count(2.5) == "2.50"
        @test KalshiSDK._fixed_point_count(0.01) == "0.01"
        @test_throws ArgumentError KalshiSDK._fixed_point_count(2.501)
        @test_throws ArgumentError KalshiSDK._fixed_point_count(0.0)
    end

    @testset "the order payload is a CreateOrderV2Request" begin
        payload = KalshiSDK._order_payload(build(MyKalshiLimitOrderModel, (ticker = "M1",
            action = "buy", side = "yes", count = 10.0, price = 0.42)));

        # exactly the six required fields, and nothing optional that was not set
        @test length(payload) == 6
        @test Set(keys(payload)) == Set(["ticker", "side", "count", "price",
            "time_in_force", "self_trade_prevention_type"])

        @test payload["side"] == "bid"
        @test payload["price"] == "0.4200"
        @test payload["count"] == "10.00"
        @test payload["price"] isa String
        @test payload["count"] isa String
        @test payload["time_in_force"] == "good_till_canceled"
        @test payload["self_trade_prevention_type"] == "taker_at_cross"

        # the V1 dialect is gone
        @test haskey(payload, "action") == false
        @test haskey(payload, "type") == false
        @test haskey(payload, "yes_price") == false
        @test haskey(payload, "no_price") == false
        @test haskey(payload, "expiration_ts") == false

        # a NO order is restated onto the YES book
        no_payload = KalshiSDK._order_payload(build(MyKalshiLimitOrderModel, (ticker = "M1",
            action = "buy", side = "no", count = 10.0, price = 0.58,
            client_order_id = "mine", post_only = true, expiration_time = 1767366245,
            reduce_only = true, order_group_id = "g1")));
        @test no_payload["side"] == "ask"
        @test no_payload["price"] == "0.4200"
        @test no_payload["client_order_id"] == "mine"
        @test no_payload["post_only"] == true
        @test no_payload["expiration_time"] == 1767366245
        @test no_payload["reduce_only"] == true
        @test no_payload["order_group_id"] == "g1"

        # a market order rests on nothing, so it sends neither resting field
        market_payload = KalshiSDK._order_payload(build(MyKalshiMarketOrderModel, (ticker = "M1",
            action = "sell", side = "yes", count = 3.0, price = 0.05)));
        @test market_payload["side"] == "ask"
        @test market_payload["price"] == "0.0500"
        @test market_payload["time_in_force"] == "immediate_or_cancel"
        @test haskey(market_payload, "post_only") == false
        @test haskey(market_payload, "expiration_time") == false
        @test haskey(market_payload, "type") == false
    end

    @testset "amend and decrease check their arguments before sending" begin
        # a missing required keyword is an UndefKeywordError, not a MethodError
        @test_throws UndefKeywordError amend(CLIENT, "order-1")
        @test_throws UndefKeywordError amend(CLIENT, "order-1"; ticker = "M1",
            action = "buy", side = "yes", price = 0.5)          # no count
        @test_throws ArgumentError amend(CLIENT, "order-1"; ticker = "M1",
            action = "buy", side = "maybe", price = 0.5, count = 1.0)
        @test_throws ArgumentError amend(CLIENT, "order-1"; ticker = "M1",
            action = "buy", side = "yes", price = 0.5, count = 2.501)

        # an Order with no ticker cannot be amended off its own fields
        bare = KalshiSDK._order_from(Dict{String,Any}("order_id" => "o1"));
        @test_throws ArgumentError amend(CLIENT, bare; price = 0.5, count = 1.0)

        @test_throws ArgumentError decrease(CLIENT, "order-1")   # neither
        @test_throws ArgumentError decrease(CLIENT, "order-1";
            reduce_by = 1.0, reduce_to = 1.0)                    # both
        @test_throws ArgumentError decrease(CLIENT, "order-1"; reduce_by = 0.0)
        @test_throws ArgumentError decrease(CLIENT, "order-1"; reduce_by = 2.501)

        @test_throws ArgumentError submit(CLIENT, MyKalshiLimitOrderModel[])
    end

    @testset "an order is read out of a V2 response" begin
        order = KalshiSDK._order_handler(MyKalshiCreateOrderEndpointModel,
            """{"order":{"order_id":"o1","client_order_id":"mine","ticker":"M1",
            "outcome_side":"no","book_side":"ask","type":"limit","status":"resting",
            "yes_price_dollars":"0.4200","no_price_dollars":"0.5800",
            "initial_count_fp":"10.00","fill_count_fp":"4.00",
            "remaining_count_fp":"6.00","taker_fill_cost_dollars":"2.3200",
            "maker_fill_cost_dollars":"0.0000","taker_fees_dollars":"0.0400",
            "maker_fees_dollars":"0.0000","created_time":"2026-01-02T15:04:05Z",
            "last_update_time":"2026-01-02T15:06:07Z"}}""");

        @test order isa Order
        @test order.order_id == "o1"
        @test order.client_order_id == "mine"
        @test order.outcome_side == "no"
        @test order.book_side == "ask"
        @test order.order_type == "limit"

        @test order.yes_price ≈ 0.42
        @test order.no_price ≈ 0.58
        @test order.price ≈ 0.58            # derived: the NO price, which is what was named

        @test order.initial_count ≈ 10.0
        @test order.fill_count ≈ 4.0
        @test order.remaining_count ≈ 6.0

        @test order.taker_fill_cost ≈ 2.32
        @test order.taker_fees ≈ 0.04
        @test order.created_time == DateTime(2026, 1, 2, 15, 4, 5)
        @test order.last_update_time == DateTime(2026, 1, 2, 15, 6, 7)
        @test ismissing(order.expiration_time) == true
    end

    @testset "a legacy order response still parses through the fallbacks" begin
        order = KalshiSDK._order_handler(MyKalshiCreateOrderEndpointModel,
            """{"order":{"order_id":"o2","ticker":"M1","action":"buy","side":"no",
            "type":"limit","status":"resting","no_price":58,"count":5,
            "remaining_count":2,"created_time":"2026-01-02T15:04:05Z"}}""");

        @test order.outcome_side == "no"    # from the deprecated side
        @test order.book_side == "ask"      # derived, since the record carries none
        @test order.no_price ≈ 0.58         # integer cents became dollars
        @test order.yes_price ≈ 0.42        # one minus the only price given
        @test order.price ≈ 0.58
        @test order.initial_count ≈ 5.0
        @test order.remaining_count ≈ 2.0
        @test order.created_time == DateTime(2026, 1, 2, 15, 4, 5)
    end

    @testset "a legacy order keeps its side of the book, for a buy and for a sell" begin

        # the four orders a legacy record can describe, and where each one sits.
        # Selling a contract is buying the other one, so a sell sits on the side
        # of the YES book that the other contract buys from
        cases = [
            ("buy", "yes", "bid", "yes"),
            ("sell", "no", "bid", "yes"),
            ("sell", "yes", "ask", "no"),
            ("buy", "no", "ask", "no"),
        ];

        for (action, side, book_side, outcome_side) ∈ cases

            order = KalshiSDK._order_from(Dict{String,Any}("order_id" => "o1",
                "ticker" => "M1", "action" => action, "side" => side,
                "yes_price" => 42, "no_price" => 58, "count" => 5));

            @test order.book_side == book_side
            @test order.outcome_side == outcome_side

            # amending the order at its own price must leave the order where it
            # is: the same side of the YES book, at the same YES price
            payload = KalshiSDK._amend_payload(order.ticker, "buy", order.outcome_side,
                order.price, 5.0);
            @test payload["side"] == book_side
            @test payload["price"] == "0.4200"
        end
    end

    @testset "an order edited after it was built is checked again before it is sent" begin

        # the order models are mutable, so a field can be changed after the
        # build method has checked it
        limit_order = build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy", side = "no",
            count = 1.0, price = 0.58));
        limit_order.price = 42.0;               # cents, where dollars are meant
        @test_throws ArgumentError KalshiSDK._order_payload(limit_order)

        limit_order.price = 0.58;
        limit_order.action = "hold";
        @test_throws ArgumentError KalshiSDK._order_payload(limit_order)

        market_order = build(MyKalshiMarketOrderModel, (ticker = "M1", action = "buy", side = "yes",
            count = 1.0, price = 0.60));
        market_order.count = -1.0;
        @test_throws ArgumentError KalshiSDK._order_payload(market_order)

        market_order.count = 1.0;
        market_order.time_in_force = "good_till_canceled";     # a market order cannot rest
        @test_throws ArgumentError KalshiSDK._order_payload(market_order)
    end

    @testset "a price or a count that rounds to nothing is refused" begin

        # each of these passes a test of "greater than zero" and would be sent
        # as 0.0000, 1.0000, or 0.00
        @test_throws ArgumentError KalshiSDK._fixed_point_dollars(1.0e-11)
        @test_throws ArgumentError KalshiSDK._fixed_point_dollars(1.0 - 1.0e-11)
        @test_throws ArgumentError KalshiSDK._fixed_point_count(1.0e-9)

        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 1.0e-11))
        @test_throws ArgumentError build(MyKalshiLimitOrderModel, (ticker = "M1", action = "buy",
            side = "yes", count = 1.0e-9, price = 0.42))

        # the smallest and the largest price the exchange takes still pass
        @test KalshiSDK._fixed_point_dollars(0.0001) == "0.0001"
        @test KalshiSDK._fixed_point_dollars(0.9999) == "0.9999"
        @test KalshiSDK._fixed_point_count(0.01) == "0.01"
    end

    # -------------------------------------------------------------- handlers

    @testset "the orderbook handler stacks both ladders, in dollars" begin
        body = """{"orderbook":{"yes":[[8,300],[22,333]],"no":[[54,20],[56,146]]}}""";
        table = process_orderbook_response_dataframe(
            MyKalshiGetMarketOrderbookEndpointModel, body);

        @test nrow(table) == 4
        @test propertynames(table) == [:side, :price, :count]
        @test maximum(table[table.side .== "yes", :price]) ≈ 0.22
        @test 1.0 - maximum(table[table.side .== "no", :price]) ≈ 0.44
        @test sum(table.count) ≈ 799.0
    end

    @testset "the orderbook handler reads the dollars shape too" begin
        body = """{"orderbook":{"yes_dollars_fp":[["0.0800","300.00"]],
            "no_dollars_fp":[["0.5600","146.00"]]}}""";
        table = process_orderbook_response_dataframe(
            MyKalshiGetMarketOrderbookEndpointModel, body);

        @test nrow(table) == 2
        @test table[table.side .== "yes", :price][1] ≈ 0.08
        @test table[table.side .== "no", :count][1] ≈ 146.0
    end

    @testset "an empty orderbook gives an empty table" begin
        table = process_orderbook_response_dataframe(
            MyKalshiGetMarketOrderbookEndpointModel,
            """{"orderbook":{"yes":null,"no":null}}""");
        @test isa(table, DataFrame)
        @test nrow(table) == 0
    end

    @testset "the trades handler types its columns" begin
        body = """{"trades":[
            {"trade_id":"a1","ticker":"M1","created_time":"2026-01-02T15:04:05Z",
             "yes_price":42,"no_price":58,"count":7,"taker_side":"yes","is_block_trade":false},
            {"trade_id":"a2","ticker":"M1","created_time":"2026-01-02T15:05:05Z",
             "yes_price_dollars":"0.4300","no_price_dollars":"0.5700","count_fp":"2.50",
             "taker_side":"no","is_block_trade":true}],"cursor":"next"}""";
        table = process_trades_response_dataframe(MyKalshiGetTradesEndpointModel, body);

        @test nrow(table) == 2
        @test table.yes_price[1] ≈ 0.42        # cents converted
        @test table.yes_price[2] ≈ 0.43        # dollars read directly
        @test table.count[2] ≈ 2.5             # fractional contracts survive
        @test table.created_time[1] == DateTime(2026, 1, 2, 15, 4, 5)
        @test table.is_block_trade == [false, true]
    end

    @testset "a missing field becomes missing, not an error" begin
        table = process_trades_response_dataframe(MyKalshiGetTradesEndpointModel,
            """{"trades":[{"trade_id":"a1"}]}""");
        @test nrow(table) == 1
        @test ismissing(table.yes_price[1])
        @test ismissing(table.created_time[1])
    end

    @testset "the candlesticks handler flattens the nested prices" begin
        single = process_candlesticks_response_dataframe(
            MyKalshiGetMarketCandlesticksEndpointModel,
            """{"candlesticks":[{"end_period_ts":1700000060,
            "price":{"open":40,"high":45,"low":38,"close":43},
            "yes_bid":{"close":42},"yes_ask":{"close":44},
            "volume":120,"open_interest":900}]}""");
        @test nrow(single) == 1
        @test single.open[1] ≈ 0.40
        @test single.yes_ask_close[1] ≈ 0.44
        @test single.end_period[1] == unix2datetime(1700000060)
    end

    @testset "candlesticks nested one level down are read as one group per market" begin

        # an older spelling of the batch response: a list under "candlesticks"
        # whose entries each hold the ticker and the candlesticks of one market.
        # Read as the candlesticks of one market, it gives rows of missing
        batch = process_candlesticks_response_dataframe(
            MyKalshiBatchGetMarketCandlesticksEndpointModel,
            """{"candlesticks":[
            {"ticker":"M1","candlesticks":[{"end_period_ts":1700000060,
                "price":{"open":40,"close":43},"volume":10}]},
            {"ticker":"M2","candlesticks":[{"end_period_ts":1700000060,
                "price":{"open":60,"close":61},"volume":20},
                {"end_period_ts":1700000120,"price":{"open":61,"close":62},"volume":5}]}]}""");

        @test nrow(batch) == 3
        @test batch.ticker == ["M1", "M2", "M2"]
        @test batch.open ≈ [0.40, 0.60, 0.61]
    end

    @testset "the markets handlers type their columns" begin
        table = process_markets_response_dataframe(MyKalshiGetMarketsEndpointModel,
            """{"markets":[{"ticker":"M1","event_ticker":"E1","title":"A market",
            "status":"open","yes_bid":42,"yes_ask":44,"last_price":43,"volume":1000,
            "open_interest":500,"open_time":"2026-01-01T00:00:00Z",
            "close_time":"2026-12-31T23:59:59Z"}]}""");
        @test nrow(table) == 1
        @test table.yes_bid[1] ≈ 0.42
        @test table.open_time[1] == DateTime(2026, 1, 1)

        one = process_market_response_dataframe(MyKalshiGetMarketEndpointModel,
            """{"market":{"ticker":"M1","status":"open","yes_bid":42}}""");
        @test nrow(one) == 1
        @test one.ticker[1] == "M1"
    end

    @testset "the markets table shows the exchange instance of each market" begin
        # a market trades on one exchange instance, and an order on the market needs funds on that instance
        table = process_markets_response_dataframe(MyKalshiGetMarketsEndpointModel,
            """{"markets":[{"ticker":"M1","exchange_index":3},{"ticker":"M2","exchange_index":0},
            {"ticker":"M3"}]}""");
        @test names(table)[end] == "exchange_index"
        @test table.exchange_index[1] == 3
        @test table.exchange_index[2] == 0
        @test ismissing(table.exchange_index[3]) == true   # a market that does not name its instance stays unknown

        one = process_market_response_dataframe(MyKalshiGetMarketEndpointModel,
            """{"market":{"ticker":"M1","exchange_index":2}}""");
        @test one.exchange_index[1] == 2
    end

    @testset "the events and series handlers type their columns" begin
        events = process_events_response_dataframe(MyKalshiGetEventsEndpointModel,
            """{"events":[{"event_ticker":"E1","series_ticker":"S1","title":"T",
            "category":"Economics","mutually_exclusive":true}]}""");
        @test nrow(events) == 1
        @test events.mutually_exclusive[1] == true

        series = process_series_response_dataframe(MyKalshiGetSeriesListEndpointModel,
            """{"series":[{"ticker":"S1","title":"T","category":"Economics",
            "frequency":"daily"}]}""");
        @test series.frequency[1] == "daily"
    end

    @testset "the account handlers type their columns" begin
        orders = process_orders_response_dataframe(MyKalshiGetOrdersEndpointModel,
            """{"orders":[{"order_id":"o1","ticker":"M1","action":"buy","side":"no",
            "no_price":58,"count":5,"remaining_count":2,"status":"resting"}]}""");
        @test nrow(orders) == 1
        @test orders.price[1] ≈ 0.58         # taken from the NO side
        @test orders.remaining_count[1] ≈ 2.0
        # the table is built from Order, so it carries both readings of the side
        @test orders.outcome_side[1] == "no"
        @test orders.book_side[1] == "ask"
        @test orders.yes_price[1] ≈ 0.42
        @test orders.initial_count[1] ≈ 5.0
        @test ("count" ∈ names(orders)) == false

        fills = process_fills_response_dataframe(MyKalshiGetFillsEndpointModel,
            """{"fills":[{"trade_id":"t1","order_id":"o1","ticker":"M1","side":"yes",
            "action":"buy","count":3,"yes_price":42,"is_taker":true}]}""");
        @test fills.yes_price[1] ≈ 0.42
        @test fills.is_taker[1] == true

        positions = process_positions_response_dataframe(MyKalshiGetPositionsEndpointModel,
            """{"market_positions":[{"ticker":"M1","position":-7,
            "market_exposure":350,"realized_pnl":-25}]}""");
        @test positions.position[1] ≈ -7.0   # negative is a NO holding
        @test positions.market_exposure[1] ≈ 3.5

        balance = process_balance_response_dataframe(MyKalshiGetBalanceEndpointModel,
            """{"balance":123456}""");
        @test nrow(balance) == 1
        @test balance.balance[1] ≈ 1234.56
    end

    @testset "the generic handler puts its columns in the order of their names" begin
        body = """{"things":[{"zeta":1,"volume":2,"alpha":3,"ticker":"M1","mid":4,"status":"open"},
            {"beta":5,"yes_bid":6}]}""";
        table = process_generic_response_dataframe(MyKalshiGetExchangeScheduleEndpointModel, body);

        @test nrow(table) == 2
        @test propertynames(table) == [:alpha, :beta, :mid, :status, :ticker, :volume, :yes_bid, :zeta]
        @test ismissing(table.beta[1]) == true      # a key the first record lacks
        @test table.beta[2] == 5
    end

    @testset "the generic handler keeps a list of plain values" begin

        # the longest list here holds text, not records, so there are no rows
        # to make from it. The response is then read as one record
        body = """{"tags":["crypto","rates","sports"],"total":3}""";
        table = process_generic_response_dataframe(MyKalshiGetExchangeScheduleEndpointModel, body);

        @test nrow(table) == 1
        @test table.total[1] == 3
        @test JSON.parse(table.tags[1]) == ["crypto", "rates", "sports"]
    end

    @testset "the generic handler returns no rows when the list of the response is empty" begin

        # an account with no settlements: the list is empty, and so is the cursor
        table = process_generic_response_dataframe(MyKalshiGetSettlementsEndpointModel,
            """{"settlements":[],"cursor":""}""");
        @test size(table) == (0, 0)
        table = process_generic_response_dataframe(MyKalshiGetIntraExchangeInstanceTransfersEndpointModel,
            """{"transfers":[],"next_cursor":null}""");
        @test size(table) == (0, 0)

        # a response that holds a value beside its empty list is still one record
        table = process_generic_response_dataframe(MyKalshiGetExchangeScheduleEndpointModel,
            """{"tags":[],"total":0}""");
        @test nrow(table) == 1
        @test table.total[1] == 0
    end

    @testset "the generic handler keeps every key" begin
        table = process_generic_response_dataframe(MyKalshiGetExchangeScheduleEndpointModel,
            """{"things":[{"id":"t1","type":"a"},{"id":"t2","type":"b","extra":1}]}""");
        @test nrow(table) == 2
        @test in(:extra, propertynames(table))
        @test ismissing(table.extra[1])

        nested = process_generic_response_dataframe(MyKalshiGetExchangeScheduleEndpointModel,
            """{"things":[{"id":"t1","nested":{"a":1}}]}""");
        @test isa(nested.nested[1], String)   # kept as JSON text
    end

    @testset "the default handler picks the right one per endpoint" begin
        book = KalshiSDK._default_handler(MyKalshiGetMarketOrderbookEndpointModel,
            """{"orderbook":{"yes":[[8,300]],"no":[]}}""");
        @test propertynames(book) == [:side, :price, :count]

        trades = KalshiSDK._default_handler(MyKalshiGetTradesEndpointModel,
            """{"trades":[{"trade_id":"a1"}]}""");
        @test in(:taker_side, propertynames(trades))

        # an endpoint with no method of its own falls back to the generic table
        other = KalshiSDK._default_handler(MyKalshiGetExchangeScheduleEndpointModel,
            """{"schedule":[{"day":"monday"}]}""");
        @test nrow(other) == 1
    end

    # ------------------------------------- handlers, against the live shapes
    #
    # The bodies in this section copy the key names of responses read from the
    # demo exchange on 2026-12-11. The handler tests before this section were
    # written from the documentation, and three of them described a shape the
    # exchange does not send, which is how a handler that returned an empty
    # table for every market passed its tests.

    @testset "the orderbook handler reads the orderbook_fp shape the exchange sends" begin
        body = """{"orderbook_fp":{
            "yes_dollars":[["0.0100","440.00"],["0.0800","300.00"]],
            "no_dollars":[["0.5600","146.00"]]}}""";
        table = process_orderbook_response_dataframe(
            MyKalshiGetMarketOrderbookEndpointModel, body);

        @test nrow(table) == 3
        @test table.side == ["yes", "yes", "no"]
        @test maximum(table[table.side .== "yes", :price]) ≈ 0.08
        @test 1.0 - maximum(table[table.side .== "no", :price]) ≈ 0.44
        @test sum(table.count) ≈ 886.0
    end

    @testset "a null dollars ladder falls back to the cents ladder" begin
        table = process_orderbook_response_dataframe(
            MyKalshiGetMarketOrderbookEndpointModel,
            """{"orderbook":{"yes_dollars_fp":null,"yes":[[42,3]],"no":[]}}""");

        @test nrow(table) == 1
        @test table.price[1] ≈ 0.42
        @test table.count[1] ≈ 3.0
    end

    @testset "the candlesticks of one market carry the ticker of the response" begin
        table = process_candlesticks_response_dataframe(
            MyKalshiGetMarketCandlesticksEndpointModel,
            """{"ticker":"M1","candlesticks":[{"end_period_ts":1700000060,
            "price":{"open_dollars":"0.0030","high_dollars":"0.0050",
                     "low_dollars":"0.0010","close_dollars":"0.0030"},
            "yes_bid":{"close_dollars":"0.0010"},"yes_ask":{"close_dollars":"0.0040"},
            "volume_fp":"12.00","open_interest_fp":"90.00"}]}""");

        @test nrow(table) == 1
        @test table.ticker[1] == "M1"
        @test table.close[1] ≈ 0.003
        @test table.yes_ask_close[1] ≈ 0.004
        @test table.volume[1] ≈ 12.0
    end

    @testset "the batch candlesticks sit under markets, one group per market" begin
        table = process_candlesticks_response_dataframe(
            MyKalshiBatchGetMarketCandlesticksEndpointModel,
            """{"markets":[
            {"market_ticker":"M1","candlesticks":[
                {"end_period_ts":1,"price":{"close_dollars":"0.5000"}},
                {"end_period_ts":2,"price":{"close_dollars":"0.5100"}}]},
            {"market_ticker":"M2","candlesticks":[]},
            {"market_ticker":"M3","candlesticks":[
                {"end_period_ts":1,"price":{"close_dollars":"0.3000"}}]}]}""");

        # a market with no candlesticks adds no row
        @test nrow(table) == 3
        @test table.ticker == ["M1", "M1", "M3"]
        @test table.close[3] ≈ 0.30
    end

    @testset "the candlesticks of an event pair each list with its market" begin
        table = process_candlesticks_response_dataframe(
            MyKalshiGetMarketCandlesticksByEventEndpointModel,
            """{"market_tickers":["M1","M2"],"adjusted_end_ts":5,
            "market_candlesticks":[
                [{"end_period_ts":1,"price":{"close_dollars":"0.2000"}}],
                [{"end_period_ts":1,"price":{"close_dollars":"0.7000"}},
                 {"end_period_ts":2,"price":{"close_dollars":"0.7100"}}]]}""");

        @test nrow(table) == 3
        @test table.ticker == ["M1", "M2", "M2"]
        @test table.close ≈ [0.20, 0.70, 0.71]
    end

    @testset "the balance handler reports what the exchange sends" begin
        table = process_balance_response_dataframe(MyKalshiGetBalanceEndpointModel,
            """{"balance":10000,"balance_dollars":"100.0000","portfolio_value":2500,
            "portfolio_value_dollars":"25.0000","updated_ts":1796990000}""");

        @test propertynames(table) == [:balance, :portfolio_value]
        @test table.balance[1] ≈ 100.0
        @test table.portfolio_value[1] ≈ 25.0
    end

    @testset "a timestamp keeps its milliseconds and is moved to UTC" begin
        # the exchange writes microseconds; a DateTime holds milliseconds
        @test KalshiSDK._as_datetime("2026-12-11T12:52:29.618388Z") ==
            DateTime(2026, 12, 11, 12, 52, 29, 618)
        @test KalshiSDK._as_datetime("2026-01-02T15:04:05.999Z") ==
            DateTime(2026, 1, 2, 15, 4, 5, 999)
        @test KalshiSDK._as_datetime("2026-01-02T15:04:05.5Z") ==
            DateTime(2026, 1, 2, 15, 4, 5, 500)

        # an offset is applied, not dropped
        @test KalshiSDK._as_datetime("2026-01-02T15:04:05+02:00") ==
            DateTime(2026, 1, 2, 13, 4, 5)
        @test KalshiSDK._as_datetime("2026-01-02T15:04:05-0500") ==
            DateTime(2026, 1, 2, 20, 4, 5)

        # whole seconds and a bare date still read as they did
        @test KalshiSDK._as_datetime("2026-01-02T15:04:05Z") == DateTime(2026, 1, 2, 15, 4, 5)
        @test KalshiSDK._as_datetime("2026-01-02") == DateTime(2026, 1, 2)
    end

    @testset "a timestamp that does not parse becomes missing, not an error" begin
        @test ismissing(KalshiSDK._as_datetime("not a time"))
        @test ismissing(KalshiSDK._as_datetime(""))
        @test ismissing(KalshiSDK._as_datetime(missing))

        # one bad timestamp costs one cell, not the page
        table = process_trades_response_dataframe(MyKalshiGetTradesEndpointModel,
            """{"trades":[{"trade_id":"a1","created_time":"soon"},
                          {"trade_id":"a2","created_time":"2026-01-02T15:04:05Z"}]}""");
        @test nrow(table) == 2
        @test ismissing(table.created_time[1])
        @test table.created_time[2] == DateTime(2026, 1, 2, 15, 4, 5)
    end

    # ---------------------------------------------------------------- errors

    @testset "KalshiError prints its status and message" begin
        e = KalshiError(400, "missing_parameters", "ticker is required", "{}");
        text = sprint(showerror, e);

        @test occursin("400", text)
        @test occursin("missing_parameters", text)
        @test occursin("ticker is required", text)
    end

    @testset "KalshiSequenceError names the gap" begin
        e = KalshiSequenceError("orderbook_delta", 7, 42, 44);
        text = sprint(showerror, e);

        @test e.expected == 42
        @test e.received == 44
        @test occursin("orderbook_delta", text)
        @test occursin("42", text)
    end

    # ---------------------------------------------------------------- stream

    @testset "a stream is built but not connected" begin
        stream = connect_market_stream(CLIENT;
            channels = ["orderbook_delta", "trade"], market_tickers = ["M1", "M2"]);

        @test stream isa KalshiStream
        @test endswith(stream.stream_url, "/trade-api/ws/v2")
        @test stream.channels == Set(["orderbook_delta", "trade"])
        @test stream.market_tickers == Set(["M1", "M2"])
        @test stream.update_interval_ms == 0
        @test isrunning(stream) == false
    end

    @testset "callbacks register and return the stream for chaining" begin
        stream = connect_market_stream(CLIENT);

        @test on_orderbook_snapshot(stream, x -> nothing) === stream
        @test on_orderbook_delta(stream, x -> nothing) === stream
        @test on_trade(stream, x -> nothing) === stream
        @test on_ticker(stream, x -> nothing) === stream
        @test on_fill(stream, x -> nothing) === stream
        @test on_sequence_gap(stream, x -> nothing) === stream

        @test length(stream.orderbook_delta_callbacks) == 1
        @test length(stream.sequence_gap_callbacks) == 1
    end

    @testset "subscribe! adds, unsubscribe! removes" begin
        stream = connect_market_stream(CLIENT; channels = ["orderbook_delta"]);

        subscribe!(stream; channels = ["trade"], market_tickers = ["M1"]);
        @test stream.channels == Set(["orderbook_delta", "trade"])
        @test stream.market_tickers == Set(["M1"])

        unsubscribe!(stream; channels = ["trade"]);
        @test stream.channels == Set(["orderbook_delta"])
    end

    @testset "a sequence gap is reported and does not throw" begin
        stream = connect_market_stream(CLIENT);

        gaps = KalshiSequenceError[];
        on_sequence_gap(stream, gap -> push!(gaps, gap));

        # nothing is connected, so the snapshot request fails quietly; what we
        # are testing is that the gap is detected and handed to the callback
        @test KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 1) == true
        @test KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 2) == true
        @test KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 5) == false

        @test length(gaps) == 1
        @test gaps[1].expected == 3
        @test gaps[1].received == 5
        @test gaps[1].channel == "orderbook_delta"

        # the sequence resumes from what actually arrived
        @test KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 6) == true
        @test length(gaps) == 1
    end

    @testset "sequence numbers are tracked per subscription" begin
        stream = connect_market_stream(CLIENT);
        on_sequence_gap(stream, gap -> nothing);

        @test KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 10) == true
        @test KalshiSDK._check_sequence!(stream, nothing, "trade", 2, 100) == true
        # each subscription counts on its own, so neither disturbs the other
        @test KalshiSDK._check_sequence!(stream, nothing, "orderbook_delta", 1, 11) == true
        @test KalshiSDK._check_sequence!(stream, nothing, "trade", 2, 101) == true
    end

    # The commands the client sends. A command the exchange rejects comes back
    # only as an error message on the stream, so a malformed one is invisible
    # until the thing it was meant to do silently fails to happen. These assert
    # the wire shape the Kalshi websocket documentation specifies.
    @testset "the snapshot request puts the sid where the exchange wants it" begin
        command = KalshiSDK._snapshot_command(7, ["M1", "M2"], 4);

        @test command["cmd"] == "update_subscription"
        @test command["id"] == 4

        # the bug this guards: a top-level sid is rejected with
        # code 12, "Exactly one subscription ID is required", and the snapshot
        # then never arrives, so a gapped book stays wrong for the whole
        # connection. The id belongs in params, as an array of exactly one
        @test haskey(command, "sid") == false
        @test command["params"]["sids"] == [7]
        @test length(command["params"]["sids"]) == 1

        @test command["params"]["action"] == "get_snapshot"

        # market_tickers is required: get_snapshot with only a market_id is
        # rejected with code 14
        @test command["params"]["market_tickers"] == ["M1", "M2"]

        # and it survives the trip through JSON as the same shape
        round_tripped = JSON.parse(JSON.json(command));
        @test round_tripped["params"]["sids"] == [7]
        @test haskey(round_tripped, "sid") == false
    end

    @testset "the subscribe and unsubscribe commands carry their parameters" begin
        subscribe_command = KalshiSDK._subscribe_command(["orderbook_delta", "trade"],
            ["M1"], 100, 1);

        @test subscribe_command["cmd"] == "subscribe"
        @test subscribe_command["params"]["channels"] == ["orderbook_delta", "trade"]
        @test subscribe_command["params"]["market_tickers"] == ["M1"]
        # the conflation window rides along only when the book is subscribed
        @test subscribe_command["params"]["update_interval_ms"] == 100

        without_book = KalshiSDK._subscribe_command(["trade"], ["M1"], 100, 2);
        @test haskey(without_book["params"], "update_interval_ms") == false

        # unsubscribe takes an array of sids, even for one
        unsubscribe_command = KalshiSDK._unsubscribe_command(3, 5);
        @test unsubscribe_command["cmd"] == "unsubscribe"
        @test unsubscribe_command["params"]["sids"] == [3]
        @test haskey(unsubscribe_command, "sid") == false
    end

    @testset "each command gets its own id, so a reply can be matched to it" begin
        stream = connect_market_stream(CLIENT; channels = ["orderbook_delta"],
            market_tickers = ["M1"]);

        first_id = KalshiSDK._next_command_id!(stream);
        second_id = KalshiSDK._next_command_id!(stream);

        @test second_id == first_id + 1
        @test KalshiSDK._snapshot_command(1, ["M1"], first_id)["id"] !=
              KalshiSDK._snapshot_command(1, ["M1"], second_id)["id"]
    end

    # The message router, driven by hand with ws = nothing. This is the part a
    # live connection exercises constantly and that a recorder depends on being
    # right: a bug here corrupts a book silently, for months.
    @testset "the router stores the sid from a subscribed ack" begin
        stream = connect_market_stream(CLIENT; channels = ["orderbook_delta"],
            market_tickers = ["M1"]);

        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"subscribed","id":1,"sid":7,
            "msg":{"channel":"orderbook_delta","sid":7}}"""));

        @test stream.sids["orderbook_delta"] == 7
    end

    @testset "the router sends each message type to its own callbacks" begin
        stream = connect_market_stream(CLIENT);

        snapshots = Dict{String,Any}[];
        deltas = Dict{String,Any}[];
        trades = Dict{String,Any}[];
        tickers = Dict{String,Any}[];
        fills = Dict{String,Any}[];

        on_orderbook_snapshot(stream, event -> push!(snapshots, event));
        on_orderbook_delta(stream, event -> push!(deltas, event));
        on_trade(stream, event -> push!(trades, event));
        on_ticker(stream, event -> push!(tickers, event));
        on_fill(stream, event -> push!(fills, event));

        # the production shape, captured from the live stream: the ladders are
        # [price, size] pairs of decimal strings under the *_dollars_fp names
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_snapshot","sid":1,"seq":1,
            "sending_ts_ms":1767366245000,
            "msg":{"market_ticker":"M1","market_id":"01a22e17-1b2a-7abb",
            "clock":29170238758,
            "yes_dollars_fp":[["0.0100","23059.85"],["0.0200","8902.00"]],
            "no_dollars_fp":[["0.9300","6986.44"]]}}"""));

        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_delta","sid":1,"seq":2,
            "sending_ts_ms":1767366245100,
            "msg":{"market_ticker":"M1","market_id":"01a22e17-1b2a-7abb",
            "clock":29170243470,"side":"no","price_dollars":"0.6100",
            "delta_fp":"695.00","ts_ms":1796078107977,
            "ts":"2026-11-30T22:35:07.977Z"}}"""));

        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"trade","sid":2,"seq":1,
            "msg":{"market_ticker":"M1","yes_price":42,"count":7,"taker_side":"yes"}}"""));

        # both ticker spellings land on the same callbacks
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"ticker","sid":3,"seq":1,"msg":{"market_ticker":"M1"}}"""));
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"ticker_v2","sid":3,"seq":2,"msg":{"market_ticker":"M1"}}"""));

        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"fill","sid":4,"seq":1,"msg":{"order_id":"o1","count":1}}"""));

        @test length(snapshots) == 1
        @test length(deltas) == 1
        @test length(trades) == 1
        @test length(tickers) == 2
        @test length(fills) == 1

        # nothing leaked across channels
        @test snapshots[1]["type"] == "orderbook_snapshot"
        @test deltas[1]["type"] == "orderbook_delta"
        @test trades[1]["type"] == "trade"
        @test fills[1]["type"] == "fill"
    end

    @testset "the event a callback receives carries what a recorder needs" begin
        stream = connect_market_stream(CLIENT);

        events = Dict{String,Any}[];
        on_orderbook_delta(stream, event -> push!(events, event));

        before = time_ns();
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_delta","sid":9,"seq":41,
            "sending_ts_ms":1767366245100,
            "msg":{"market_ticker":"M1","market_id":"01a22e17-1b2a-7abb",
            "clock":29170243492,"side":"no","price_dollars":"0.3700",
            "delta_fp":"-8.30","ts_ms":1796078107982,
            "ts":"2026-11-30T22:35:07.982Z"}}"""));
        after = time_ns();

        event = only(events);

        # the envelope, because seq and the timestamps are part of the record
        @test event["type"] == "orderbook_delta"
        @test event["sid"] == 9
        @test event["seq"] == 41
        @test event["sending_ts_ms"] == 1767366245100
        @test before <= event["recv_ts_ns"] <= after

        # and the body survives intact, in the exchange's own words. The router
        # does not parse the ladder, so a recorder sees exactly what arrived
        @test event["msg"]["market_ticker"] == "M1"
        @test event["msg"]["side"] == "no"
        @test event["msg"]["price_dollars"] == "0.3700"
        @test event["msg"]["delta_fp"] == "-8.30"

        # clock is the exchange clock, identical across connections, which is
        # what makes dedup across several recorders possible
        @test event["msg"]["clock"] == 29170243492

        # a size can be fractional and negative, so a delta is not an integer
        @test parse(Float64, event["msg"]["delta_fp"]) ≈ -8.3
    end

    @testset "the router checks the sequence of the messages it routes" begin
        stream = connect_market_stream(CLIENT);

        gaps = KalshiSequenceError[];
        deltas = Dict{String,Any}[];
        on_sequence_gap(stream, gap -> push!(gaps, gap));
        on_orderbook_delta(stream, event -> push!(deltas, event));

        for seq ∈ [1, 2, 3]
            KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
                """{"type":"orderbook_delta","sid":1,"seq":$(seq),
                "msg":{"market_ticker":"M1"}}"""));
        end
        @test isempty(gaps) == true

        # a gap: 4 and 5 never arrived
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_delta","sid":1,"seq":6,
            "msg":{"market_ticker":"M1"}}"""));

        @test length(gaps) == 1
        @test gaps[1].expected == 4
        @test gaps[1].received == 6
        @test gaps[1].channel == "orderbook_delta"

        # the gapped message is still delivered. The callback must see it, since
        # the recorder's job is to write down what arrived, gap and all
        @test length(deltas) == 4
        @test deltas[end]["seq"] == 6
    end

    @testset "the router handles the messages that are not data" begin
        stream = connect_market_stream(CLIENT);

        deltas = Dict{String,Any}[];
        on_orderbook_delta(stream, event -> push!(deltas, event));

        # a command acknowledgement, and an unknown type, are both harmless
        KalshiSDK._dispatch_message!(stream, nothing,
            JSON.parse("""{"type":"ok","id":3}"""));
        KalshiSDK._dispatch_message!(stream, nothing,
            JSON.parse("""{"type":"unsubscribed","id":4,"msg":{"sid":1}}"""));
        KalshiSDK._dispatch_message!(stream, nothing,
            JSON.parse("""{"type":"something_new","sid":1,"seq":1,"msg":{}}"""));

        # a message with no type at all is ignored rather than throwing
        KalshiSDK._dispatch_message!(stream, nothing,
            JSON.parse("""{"id":5,"msg":{}}"""));

        @test isempty(deltas) == true

        # a non-auth error is logged and the stream carries on
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"error","id":6,
            "msg":{"code":"invalid_ticker","msg":"no such market"}}"""));

        # an auth error will not fix itself, so it stops the stream
        @test_throws KalshiError KalshiSDK._dispatch_message!(stream, nothing,
            JSON.parse("""{"type":"error","id":7,
            "msg":{"code":"auth_failed","msg":"bad signature"}}"""))
    end

    @testset "a callback that throws does not take the stream down" begin
        stream = connect_market_stream(CLIENT);

        survived = Dict{String,Any}[];
        on_orderbook_delta(stream, event -> error("this callback is broken"));
        on_orderbook_delta(stream, event -> push!(survived, event));

        # the broken callback is registered first, so the second only runs if the
        # first one's failure was contained
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_delta","sid":1,"seq":1,
            "msg":{"market_ticker":"M1"}}"""));

        @test length(survived) == 1
    end

    @testset "a reconnect forgets the sequence numbers of the old connection" begin
        quietly() do

            # a server on this machine that drops its first connection. The
            # first connection is far into its count, and the second starts
            # over at 1, which is what a new subscription on the exchange does
            port = free_port();
            connections = Ref(0);
            server = HTTP.WebSockets.listen!("127.0.0.1", port) do ws
                connections[] += 1;
                HTTP.WebSockets.receive(ws);       # the subscribe command

                seq = 500;
                if (connections[] > 1)
                    seq = 1;
                end
                HTTP.WebSockets.send(ws, """{"type":"orderbook_delta","sid":1,"seq":$(seq),
                    "msg":{"market_ticker":"M1"}}""");

                if (connections[] == 1)
                    close(ws);
                else
                    for message ∈ ws
                    end
                end
            end

            stream = connect_market_stream(local_client(port); channels = ["orderbook_delta"],
                market_tickers = ["M1"]);
            received = Any[];
            gaps = KalshiSequenceError[];
            on_orderbook_delta(stream, event -> push!(received, event));
            on_sequence_gap(stream, gap -> push!(gaps, gap));
            start!(stream);

            @test wait_until(() -> length(received) >= 2) == true
            @test connections[] == 2

            # a count kept from the old connection would read the restart as a
            # gap from 501 back to 1
            @test isempty(gaps) == true

            stop!(stream);
            close(server);
        end
    end

    # ---------------------------------------------------------- the recorder

    @testset "a recorder refuses a configuration that records nothing" begin
        directory = mktempdir();

        # recording no markets is not recording every market: the exchange
        # sends nothing for an empty subscription, so this must not look like
        # a working recorder that happens to be quiet
        @test_throws ArgumentError connect_recorder(CLIENT; market_tickers = String[],
            output_dir = directory)

        # the conflation window is an enum on the wire, not a free number
        @test_throws ArgumentError connect_recorder(CLIENT; market_tickers = ["M1"],
            update_interval_ms = 250, output_dir = directory)

        for interval ∈ [0, 100, 1000]
            recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
                update_interval_ms = interval, output_dir = directory);
            @test recorder.update_interval_ms == interval
        end
    end

    @testset "a recorder lays out its directory before recording" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1", "M2"],
            output_dir = directory, label = "run1");

        @test recorder isa KalshiRecorder
        @test recorder.market_tickers == ["M1", "M2"]
        @test isdir(joinpath(directory, "data")) == true

        # built but not started: nothing is open and nothing is recorded
        @test recorder.running == false
        @test isnothing(recorder.stream) == true
        @test isnothing(recorder.data_io) == true
        @test recorder.counters["messages"] == 0
        @test recorder.counters["gaps"] == 0
    end

    @testset "the hour stamp names the file a record belongs to" begin
        @test KalshiSDK._hour_stamp(DateTime(2026, 12, 1, 14, 30, 0)) == "2026-12-01T14"
        @test KalshiSDK._hour_stamp(DateTime(2026, 12, 1, 0, 0, 0)) == "2026-12-01T00"
        @test KalshiSDK._hour_stamp(DateTime(2026, 1, 2, 9, 59, 59)) == "2026-01-02T09"

        # the stamp must change exactly on the hour, since that is what drives
        # rotation: a stamp that did not change would grow one file for ever
        @test KalshiSDK._hour_stamp(DateTime(2026, 12, 1, 14, 59, 59)) !=
              KalshiSDK._hour_stamp(DateTime(2026, 12, 1, 15, 0, 0))
    end

    @testset "a recorded message keeps the envelope and gains a wall clock" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run1");

        # drive the write path directly, with no socket
        recorder.events_io = open(recorder.events_path, "a");
        KalshiSDK._open_hour!(recorder, KalshiSDK._hour_stamp(now(UTC)));

        event = Dict{String,Any}(
            "type" => "orderbook_delta", "sid" => 2, "seq" => 41,
            "sending_ts_ms" => 1767366245100, "recv_ts_ns" => UInt64(123456789),
            "msg" => Dict{String,Any}("market_ticker" => "M1", "side" => "no",
                "price_dollars" => "0.3700", "delta_fp" => "-8.30",
                "clock" => 29170243492));

        KalshiSDK._record_message!(recorder, event);
        KalshiSDK._record_message!(recorder, event);
        @test recorder.counters["messages"] == 2
        @test recorder.counters["messages_orderbook_delta"] == 2

        KalshiSDK.stop!(recorder);

        # stop! compresses synchronously, so by the time it returns the final
        # hour is a .gz and not a plain file. A detached gzip would have died
        # with the exiting process and left the last hour uncompressed
        written = joinpath(directory, "data",
            filter(f -> startswith(f, "run1"), readdir(joinpath(directory, "data")))[1]);
        @test endswith(written, ".gz") == true
        text = read(pipeline(`gzip -dc $(written)`), String);

        records = [JSON.parse(l) for l ∈ split(strip(text), '\n') if isempty(l) == false];
        @test length(records) == 2

        first_record = records[1];
        # the envelope survives whole
        @test first_record["type"] == "orderbook_delta"
        @test first_record["sid"] == 2
        @test first_record["seq"] == 41
        @test first_record["sending_ts_ms"] == 1767366245100

        # the body survives verbatim, in the exchange's own units
        @test first_record["msg"]["price_dollars"] == "0.3700"
        @test first_record["msg"]["delta_fp"] == "-8.30"
        @test first_record["msg"]["clock"] == 29170243492

        # and a wall clock is added, because recv_ts_ns is monotonic and means
        # nothing once the process has exited
        @test haskey(first_record, "recv_time") == true
        @test isnothing(tryparse(DateTime, first_record["recv_time"])) == false
    end

    @testset "the event log records what the data cannot say" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run1");

        recorder.events_io = open(recorder.events_path, "a");
        KalshiSDK._log_event!(recorder, "warn", "sequence_gap",
            Dict{String,Any}("channel" => "orderbook_delta", "sid" => 2,
                "expected" => 45, "received" => 50));
        KalshiSDK._write_heartbeat!(recorder);
        close(recorder.events_io);
        recorder.events_io = nothing;

        events = [JSON.parse(l) for l ∈ eachline(recorder.events_path) if isempty(l) == false];
        @test length(events) == 1
        @test events[1]["level"] == "warn"
        @test events[1]["event"] == "sequence_gap"
        @test events[1]["expected"] == 45
        @test events[1]["received"] == 50
        @test haskey(events[1], "time") == true

        # the heartbeat is what the watchdog reads, so it must be valid JSON
        # holding a timestamp the watchdog can age
        @test isfile(recorder.heartbeat_path) == true
        beat = JSON.parse(read(recorder.heartbeat_path, String));
        @test haskey(beat, "unix") == true
        @test beat["unix"] <= time()
        @test beat["markets"] == ["M1"]
        @test haskey(beat, "counters") == true

        # and no half-written temporary is left behind for it to trip over
        @test isfile(recorder.heartbeat_path * ".tmp") == false
    end

    @testset "an empty snapshot is logged as an empty snapshot" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run1");
        recorder.events_io = open(recorder.events_path, "a");

        # a live book: nothing to report
        KalshiSDK._note_empty_snapshot!(recorder, Dict{String,Any}("msg" =>
            Dict{String,Any}("market_ticker" => "M1",
                "yes_dollars_fp" => [["0.4200", "100.00"]])));
        @test get(recorder.counters, "empty_snapshots", 0) == 0

        # no price levels. That is a market nobody has an order in, and it is
        # also what the exchange sends when a market was determined
        KalshiSDK._note_empty_snapshot!(recorder, Dict{String,Any}("msg" =>
            Dict{String,Any}("market_ticker" => "M1", "clock" => 29170238758)));
        @test recorder.counters["empty_snapshots"] == 1

        # the legacy spelling counts as a live book too
        KalshiSDK._note_empty_snapshot!(recorder, Dict{String,Any}("msg" =>
            Dict{String,Any}("market_ticker" => "M2", "yes" => [[42, 100]])));
        @test recorder.counters["empty_snapshots"] == 1

        close(recorder.events_io);
        recorder.events_io = nothing;

        # the event says what was seen, and does not claim the market settled
        events = logged_events(directory);
        empty_events = filter(e -> e["event"] == "empty_snapshot", events);
        @test length(empty_events) == 1
        @test empty_events[1]["market_ticker"] == "M1"
        @test any(e -> e["event"] == "market_settled", events) == false
    end

    @testset "a recorder rotates when the hour turns" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run1");
        recorder.events_io = open(recorder.events_path, "a");

        KalshiSDK._open_hour!(recorder, "2026-12-01T14");
        first_path = recorder.data_path;
        @test occursin("2026-12-01T14", first_path) == true
        @test recorder.counters["rotations"] == 1

        KalshiSDK._open_hour!(recorder, "2026-12-01T15");
        @test recorder.data_path != first_path
        @test occursin("2026-12-01T15", recorder.data_path) == true
        @test recorder.counters["rotations"] == 2

        KalshiSDK.stop!(recorder);

        # a rotation is logged, so a gap in the data can be matched to a file
        events = [JSON.parse(l) for l ∈ eachline(recorder.events_path) if isempty(l) == false];
        @test any(e -> e["event"] == "rotated", events) == true
    end

    # ------------------------------------------- the recorder keeps its data

    @testset "a recorder restarted inside one hour keeps both recordings" begin
        directory = mktempdir();

        # two runs into one directory with one label, minutes apart
        for run_number ∈ [1, 2]

            recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
                output_dir = directory, label = "run");
            recorder.events_io = open(recorder.events_path, "a");
            KalshiSDK._open_hour!(recorder, "2026-12-01T14");
            println(recorder.data_io, JSON.json(Dict("run" => run_number)));
            KalshiSDK.stop!(recorder);
        end

        # the second run must not have replaced the archive of the first
        runs = [record["run"] for record ∈ recorded_lines(directory)];
        @test sort(runs) == [1, 2]
    end

    @testset "a run that crashed is appended to, not replaced" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run");

        # a crash leaves the hour as a plain file, never compressed
        leftover = joinpath(directory, "data", "run-2026-12-01T14.jsonl");
        write(leftover, JSON.json(Dict("run" => 1)) * "\n");

        recorder.events_io = open(recorder.events_path, "a");
        KalshiSDK._open_hour!(recorder, "2026-12-01T14");
        @test recorder.data_path == leftover
        println(recorder.data_io, JSON.json(Dict("run" => 2)));
        KalshiSDK.stop!(recorder);

        runs = [record["run"] for record ∈ recorded_lines(directory)];
        @test runs == [1, 2]
    end

    @testset "a torn last line does not spoil the first line of the next run" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run");

        # a process killed in the middle of a write leaves a line with no end
        leftover = joinpath(directory, "data", "run-2026-12-01T14.jsonl");
        write(leftover, "{\"run\":1}\n{\"run\":");

        recorder.events_io = open(recorder.events_path, "a");
        KalshiSDK._open_hour!(recorder, "2026-12-01T14");
        println(recorder.data_io, JSON.json(Dict("run" => 2)));
        close(recorder.data_io);
        recorder.data_io = nothing;
        KalshiSDK.stop!(recorder);

        # the torn line is lost, and it stays on a line of its own
        lines = readlines(leftover);
        @test length(lines) == 3
        @test JSON.parse(lines[1])["run"] == 1
        @test JSON.parse(lines[3])["run"] == 2
    end

    @testset "compressing never replaces an archive that is already there" begin
        directory = mktempdir();
        plain = joinpath(directory, "hour.jsonl");

        write(plain, "first\n");
        KalshiSDK._compress!(plain; background = false);
        @test isfile(plain * ".gz") == true

        # the same name again, with different contents
        write(plain, "second\n");
        quietly(() -> KalshiSDK._compress!(plain; background = false));

        @test read(`gzip -dc $(plain * ".gz")`, String) == "first\n"
        @test read(plain, String) == "second\n"     # left in place, not lost
    end

    # ------------------------------------------ the stream, against a server
    #
    # These run the real connection loop against a server on this machine, so
    # they test what the stream does and not what a stand-in for it does.

    @testset "a key that cannot sign stops the stream" begin
        quietly() do

            # CLIENT points at a file that is not a key
            stream = connect_market_stream(CLIENT; market_tickers = ["M1"]);
            start!(stream);

            @test wait_until(() -> istaskdone(stream.task)) == true
            @test isrunning(stream) == false
            @test isa(stream.failure, ArgumentError) == true
            stop!(stream);
        end
    end

    @testset "a key refused at the handshake stops the stream" begin
        quietly() do

            port = free_port();
            attempts = Ref(0);
            server = HTTP.serve!("127.0.0.1", port) do request
                attempts[] += 1;
                return HTTP.Response(401, """{"error":{"code":"authentication_error"}}""");
            end

            stream = connect_market_stream(local_client(port); market_tickers = ["M1"]);
            start!(stream);

            @test wait_until(() -> istaskdone(stream.task)) == true
            @test isrunning(stream) == false
            @test isa(stream.failure, KalshiError) == true
            @test stream.failure.status == 401
            @test attempts[] == 1                  # the same key was not tried again
            @test_throws TaskFailedException wait(stream)

            stop!(stream);
            close(server);
        end
    end

    @testset "an authentication error message stops the stream" begin
        quietly() do

            port = free_port();
            connections = Ref(0);
            server = HTTP.WebSockets.listen!("127.0.0.1", port) do ws
                connections[] += 1;
                HTTP.WebSockets.receive(ws);       # the subscribe command
                HTTP.WebSockets.send(ws, """{"id":1,"type":"error",
                    "msg":{"code":9,"msg":"Authentication required"}}""");
                for message ∈ ws
                end
            end

            stream = connect_market_stream(local_client(port); market_tickers = ["M1"]);
            start!(stream);

            @test wait_until(() -> istaskdone(stream.task)) == true
            @test isa(stream.failure, KalshiError) == true
            @test connections[] == 1

            stop!(stream);
            close(server);
        end
    end

    @testset "a connection the exchange closes is retried after a wait" begin
        quietly() do

            port = free_port();
            connections = Ref(0);
            server = HTTP.WebSockets.listen!("127.0.0.1", port) do ws
                connections[] += 1;
                HTTP.WebSockets.receive(ws);       # the subscribe command
                close(ws);                          # a normal close, code 1000
            end

            stream = connect_market_stream(local_client(port); market_tickers = ["M1"]);
            start!(stream);

            # the second connection comes one second after the first, and the
            # third two seconds after the second. So in the second that follows
            # the second connection there is no other. Without the wait, that
            # second holds dozens of connections
            @test wait_until(() -> connections[] >= 2) == true
            sleep(1.0);
            @test connections[] == 2
            @test isrunning(stream) == true

            stop!(stream);
            close(server);
        end
    end

    @testset "stop! does not wait out a reconnect delay" begin
        quietly() do

            # nothing listens on this port, so every attempt fails at once and
            # the stream spends its time between attempts
            stream = connect_market_stream(local_client(free_port()); market_tickers = ["M1"]);
            start!(stream);
            sleep(1.5);

            elapsed = @elapsed stop!(stream);
            @test elapsed < 1.0
            @test isrunning(stream) == false
        end
    end

    @testset "stop! returns when the server never answers the handshake" begin
        quietly() do

            # a server that accepts the connection and then says nothing, so the
            # connection attempt of the stream never finishes
            port = free_port();
            listener = HTTP.Sockets.listen(HTTP.Sockets.localhost, port);
            held = Any[];
            @async while (isopen(listener) == true)
                try
                    push!(held, HTTP.Sockets.accept(listener));
                catch
                    break;
                end
            end

            stream = connect_market_stream(local_client(port); market_tickers = ["M1"]);
            start!(stream);
            sleep(1.0);

            stopper = @async stop!(stream);
            @test wait_until(() -> istaskdone(stopper); seconds = 15.0) == true
            @test isrunning(stream) == false

            close(listener);
            for socket ∈ held
                close(socket);
            end
        end
    end

    @testset "start! inside a callback of a stopping stream does not run a second loop" begin
        quietly() do

            # a server that closes every connection as soon as it opens
            port = free_port();
            connections = Ref(0);
            server = HTTP.WebSockets.listen!("127.0.0.1", port) do ws
                connections[] += 1;
                close(ws);
            end

            # the callback stops the stream and starts it again, while the task
            # that runs the callback is still the connection loop of the stream
            stream = connect_market_stream(local_client(port); market_tickers = ["M1"]);
            restarts = Ref(0);
            on_disconnect(stream, reason -> begin
                restarts[] += 1;
                stop!(stream);
                start!(stream);
            end);
            start!(stream);

            @test wait_until(() -> restarts[] >= 1) == true
            sleep(2.5);

            # the stream stopped, and no second loop went on connecting
            @test connections[] == 1
            @test restarts[] == 1
            @test isrunning(stream) == false

            close(server);
        end
    end

    @testset "an interrupt while the key signs is not reported as a bad key" begin

        # sign in a loop, so that the task is waiting on openssl when the
        # interrupt arrives
        caught = Ref{Any}(nothing);
        task = @async try
            while (true)
                KalshiSDK._sign_text(SIGNING_KEY, "text to sign", :rsa);
            end
        catch exception
            caught[] = exception;
        end

        sleep(0.5);
        schedule(task, InterruptException(); error = true);
        wait(task);

        @test isa(caught[], InterruptException) == true
    end

    @testset "a live subscribe! covers every pairing of channel and market" begin
        plan = KalshiSDK._subscription_plan(Set(["orderbook_delta"]), Set(["A"]),
            ["trade"], ["B"]);

        # the new channel on every market, and the old channel on the new market
        @test plan == [(["trade"], ["A", "B"]), (["orderbook_delta"], ["B"])]

        # a new market alone goes to the channels already subscribed
        @test KalshiSDK._subscription_plan(Set(["orderbook_delta"]), Set(["A"]),
            String[], ["B"]) == [(["orderbook_delta"], ["B"])]

        # a new channel alone goes to the markets already subscribed
        @test KalshiSDK._subscription_plan(Set(["orderbook_delta"]), Set(["A"]),
            ["trade"], String[]) == [(["trade"], ["A"])]

        # nothing new sends nothing
        @test isempty(KalshiSDK._subscription_plan(Set(["orderbook_delta"]), Set(["A"]),
            ["orderbook_delta"], ["A"])) == true
    end

    # ------------------------------------------- the recorder and the stream

    @testset "record! throws when the exchange refuses the key" begin
        quietly() do

            port = free_port();
            server = HTTP.serve!("127.0.0.1", port) do request
                return HTTP.Response(401, """{"error":{"code":"authentication_error"}}""");
            end

            directory = mktempdir();
            recorder = connect_recorder(local_client(port); market_tickers = ["M1"],
                output_dir = directory, heartbeat_seconds = 0.2);

            # the duration is a limit for this test: should a refused key ever
            # be retried again, record! returns after it and the test fails,
            # where without it the test would never end
            @test_throws KalshiError record!(recorder; duration_seconds = 20.0)
            @test recorder.running == false

            # the reason is in the event log, and the files were closed
            names = [event["event"] for event ∈ logged_events(directory)];
            @test in("stream_failed", names) == true
            @test names[end] == "stopped"
            @test isnothing(recorder.data_io) == true

            close(server);
        end
    end

    @testset "a dropped connection is written to the event log" begin
        quietly() do

            port = free_port();
            server = HTTP.WebSockets.listen!("127.0.0.1", port) do ws
                HTTP.WebSockets.receive(ws);       # the subscribe command
                HTTP.WebSockets.send(ws, """{"type":"trade","sid":1,
                    "msg":{"market_ticker":"M1","yes_price_dollars":"0.4200"}}""");
                close(ws);
            end

            directory = mktempdir();
            recorder = connect_recorder(local_client(port); market_tickers = ["M1"],
                channels = ["trade"], output_dir = directory, heartbeat_seconds = 0.2);
            record!(recorder; duration_seconds = 2.5);

            # the span between a disconnect and the next connect is a hole in the
            # data, and the event log is where the hole is written down
            names = [event["event"] for event ∈ logged_events(directory)];
            @test count(==("connected"), names) >= 2
            @test count(==("disconnected"), names) >= 1
            @test length(recorded_lines(directory)) >= 2

            close(server);
        end
    end

    @testset "record! stops when its duration has passed, not a heartbeat later" begin
        quietly() do

            directory = mktempdir();
            recorder = connect_recorder(local_client(free_port()); market_tickers = ["M1"],
                output_dir = directory, heartbeat_seconds = 30.0);

            elapsed = @elapsed record!(recorder; duration_seconds = 0.5);
            @test elapsed < 5.0
        end
    end

    if (Sys.iswindows() == false)
        @testset "Ctrl-C and kill close the recording cleanly" begin

            # run record! the way scripts/record.jl does: as a script in its own
            # process, which is then sent a signal. An interrupt signal is what
            # Ctrl-C sends, and a terminate signal is what a plain kill sends
            for signal ∈ [Base.SIGINT, Base.SIGTERM]

                directory = mktempdir();
                script = joinpath(directory, "record_script.jl");
                write(script, """
                    using KalshiSDK
                    client = KalshiClient("http://127.0.0.1:1", "ws://127.0.0.1:1",
                        "test-key-id", raw"$(SIGNING_KEY)", :rsa);
                    recorder = connect_recorder(client; market_tickers = ["M1"],
                        output_dir = raw"$(joinpath(directory, "out"))", heartbeat_seconds = 0.2);
                    record!(recorder);
                    """);

                command = `$(Base.julia_cmd()) --startup-file=no --project=$(Base.active_project()) $(script)`;
                process = run(pipeline(command; stdout = devnull, stderr = devnull); wait = false);

                # the heartbeat file appears once the record loop is running
                output = joinpath(directory, "out");
                started = wait_until(() -> isfile(joinpath(output, "heartbeat.json"));
                    seconds = 120.0);
                @test started == true

                # send the signal to a recorder that has settled, the way a
                # recorder that has run for a while is stopped. In its first
                # seconds the process is still compiling its code, and Julia
                # runs the exit hook on the thread that the signal interrupted.
                # A signal that lands in the middle of a compile can leave that
                # thread waiting for the compile it interrupted (see
                # TROUBLESHOOTING.md, section 5.13). The second failed
                # connection is followed by a two second wait before the next
                # attempt, so half a second into that wait nothing is compiling
                settled = wait_until(() -> count(==("disconnected"),
                    [event["event"] for event ∈ logged_events(output)]) >= 2; seconds = 120.0);
                @test settled == true
                sleep(0.5);

                kill(process, signal);
                exited = wait_until(() -> process_exited(process); seconds = 30.0);
                @test exited == true
                if (exited == false)
                    kill(process, Base.SIGKILL);    # do not leave a recorder behind
                end

                names = [event["event"] for event ∈ logged_events(output)];
                @test in("process_exiting", names) == true
                @test names[end] == "stopped"

                # the last heartbeat says the recorder stopped. The watchdog
                # reads it, and would otherwise report a recorder that died
                beat = JSON.parse(read(joinpath(output, "heartbeat.json"), String));
                @test beat["running"] == false

                # the open hour was closed and handed to gzip on the way out.
                # gzip is not waited for on this path, so give it a moment
                data_directory = joinpath(output, "data");
                compressed = wait_until(() -> all(endswith(".gz"), readdir(data_directory)));
                @test compressed == true
                @test length(readdir(data_directory)) == 1
            end
        end
    end

    @testset "an interrupt delivered as an exception stops the recorder and returns" begin
        quietly() do

            # in the REPL an interrupt arrives as an InterruptException. Throw one
            # into the task of the stream, which is the harder case: the record
            # loop then has to learn of the interrupt from the stream
            directory = mktempdir();
            recorder = connect_recorder(local_client(free_port()); market_tickers = ["M1"],
                output_dir = directory, heartbeat_seconds = 0.2);

            @async begin
                # wait for the first connection attempt to fail, which leaves
                # the task of the stream waiting to reconnect
                wait_until(() -> isfile(recorder.events_path) == true &&
                    occursin("disconnected", read(recorder.events_path, String)));
                schedule(recorder.stream.task, InterruptException(); error = true);
            end

            # returns, does not throw. The duration is a limit for this test
            @test record!(recorder; duration_seconds = 20.0) === recorder
            names = [event["event"] for event ∈ logged_events(directory)];
            @test in("interrupted", names) == true
            @test names[end] == "stopped"
        end
    end

    @testset "stop!(recorder) from another task ends record! without an error" begin
        quietly() do

            directory = mktempdir();
            recorder = connect_recorder(local_client(free_port()); market_tickers = ["M1"],
                output_dir = directory, heartbeat_seconds = 0.2);

            outcome = Ref{Any}(nothing);
            task = @async try
                outcome[] = record!(recorder; duration_seconds = 20.0);
            catch exception
                outcome[] = exception;
            end

            @test wait_until(() -> isfile(recorder.heartbeat_path)) == true
            KalshiSDK.stop!(recorder);
            wait(task);

            @test outcome[] === recorder
            names = [event["event"] for event ∈ logged_events(directory)];
            @test in("stream_failed", names) == false
            @test in("record_loop_failed", names) == false
            @test count(==("stopped"), names) == 1
        end
    end

    # ------------------------------------------------------------- the MCP server
    # The tests of the server in kalshi-mcp/, which lets an AI assistant call the
    # SDK. They run offline, against servers on this machine.
    include("mcp.jl")

    # ------------------------------------------------------------- fixtures
    # Responses captured from the live exchange by scripts/capture_fixtures.jl.
    # Passes when there are none.
    include("fixtures.jl")
end

rm(FAKE_KEY; force = true)
rm(SIGNING_KEY; force = true)
