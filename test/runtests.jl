using KalshiSDK
using DataFrames
using Dates
using Test

import JSON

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

# a plausible value for each required field of a model, so we can build one -
function build_with_required_fields(T::Type)

    options = Dict{Symbol,Any}();
    for field ∈ fieldnames(T)

        field_type = fieldtype(T, field);
        if (Nothing <: field_type)
            continue;   # optional, leave it unset
        end

        options[field] = field_type === String ? "TEST" :
                         field_type === Int64 ? 1 :
                         field_type === Float64 ? 0.5 :
                         Dict{String,Any}("key" => "value");
    end

    return T(; options...);
end

# One method per branch of the hierarchy, to show that dispatching on a branch
# picks up every endpoint under it.
domain(model::AbstractKalshiEndpointModel) = :other;
domain(model::AbstractKalshiMarketDataEndpointModel) = :public;
domain(model::AbstractKalshiTradingEndpointModel) = :trading;

@testset "KalshiSDK.jl" begin

    # ------------------------------------------------------------- hierarchy

    @testset "coverage" begin
        @test length(ENDPOINT_TYPES) == 43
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

        # the split that matters: nothing that writes is public market data -
        @test !(MyKalshiCreateOrderEndpointModel <: AbstractKalshiMarketDataEndpointModel)
        @test !(MyKalshiGetBalanceEndpointModel <: AbstractKalshiMarketDataEndpointModel)
        @test !(MyKalshiGetMarketsEndpointModel <: AbstractKalshiTradingEndpointModel)
    end

    @testset "dispatching on a branch reaches every endpoint under it" begin
        # the point of the hierarchy: one method covers a whole domain.
        # These are defined at the top of the file, not here, because a @testset
        # is a local scope and this file's job is to prove the package loads.
        @test domain(MyKalshiGetMarketsEndpointModel()) == :public
        @test domain(MyKalshiGetEventsEndpointModel()) == :public
        @test domain(MyKalshiGetHistoricalCutoffEndpointModel()) == :public
        @test domain(MyKalshiGetExchangeStatusEndpointModel()) == :other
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

    @testset "a missing required field throws" begin
        @test_throws ArgumentError MyKalshiGetMarketEndpointModel()
        @test_throws ArgumentError MyKalshiGetMarketOrderbookEndpointModel(ticker = "")
        @test_throws ArgumentError MyKalshiGetMarketOrderbooksEndpointModel()
        @test_throws ArgumentError MyKalshiCreateOrderEndpointModel()
        @test_throws ArgumentError MyKalshiGetMarketCandlesticksEndpointModel(
            series_ticker = "KXBTCD", ticker = "M1", end_ts = 2, period_interval = 1)
    end

    @testset "an endpoint with no parameters builds a bare path" begin
        @test url(CLIENT, MyKalshiGetExchangeStatusEndpointModel()) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/exchange/status"
        @test url(CLIENT, MyKalshiGetHistoricalCutoffEndpointModel()) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/historical/cutoff"
    end

    @testset "optional fields stay out of the query, and keys are sorted" begin
        @test url(CLIENT, MyKalshiGetMarketsEndpointModel()) ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets"

        request_url = url(CLIENT, MyKalshiGetMarketsEndpointModel(limit = 200,
            status = "open", series_ticker = "KXBTCD"));
        @test request_url ==
              "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets?limit=200&series_ticker=KXBTCD&status=open"
    end

    @testset "booleans encode lowercase, and text is escaped" begin
        request_url = url(CLIENT, MyKalshiGetEventEndpointModel(event_ticker = "E1",
            with_nested_markets = true, exclude_markets = false));
        @test occursin("with_nested_markets=true", request_url)
        @test occursin("exclude_markets=false", request_url)

        @test occursin("category=World%20Events",
            url(CLIENT, MyKalshiGetSeriesListEndpointModel(category = "World Events")))
    end

    @testset "path parameters are substituted" begin
        @test url(CLIENT, MyKalshiGetMarketOrderbookEndpointModel(
            ticker = "KXBTCD-26DEC31-T100000", depth = 10)) ==
            "$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets/KXBTCD-26DEC31-T100000/orderbook?depth=10"

        request_url = url(CLIENT, MyKalshiGetMarketCandlesticksEndpointModel(
            series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31-T100000",
            start_ts = 1_700_000_000, end_ts = 1_700_003_600, period_interval = 60));
        @test occursin("/series/KXBTCD/markets/KXBTCD-26DEC31-T100000/candlesticks", request_url)
        @test occursin("period_interval=60", request_url)
    end

    @testset "the signed path drops the host and the query string" begin
        @test KalshiSDK._signing_path("$(KALSHI_DEMO_BASE_URL)/trade-api/v2/markets?limit=10") ==
              "/trade-api/v2/markets"
    end

    # --------------------------------------------------------------- traits

    @testset "the write endpoints are exactly the seven that write" begin
        writers = filter(T -> KalshiSDK._http_method(build_with_required_fields(T)) != "GET",
            ENDPOINT_TYPES);
        @test length(writers) == 7

        @test KalshiSDK._http_method(build_with_required_fields(
            MyKalshiCreateOrderEndpointModel)) == "POST"
        @test KalshiSDK._http_method(build_with_required_fields(
            MyKalshiCancelOrderEndpointModel)) == "DELETE"
        @test KalshiSDK._http_method(MyKalshiGetMarketsEndpointModel()) == "GET"

        # nothing that writes sits outside the trading branch -
        for T ∈ writers
            @test T <: AbstractKalshiTradingEndpointModel
        end
    end

    @testset "a paginated endpoint has a cursor to page with" begin
        paginated = filter(T -> KalshiSDK._is_paginated(build_with_required_fields(T)),
            ENDPOINT_TYPES);
        @test length(paginated) == 14

        for T ∈ paginated
            @test in(:cursor, fieldnames(T))
        end

        @test KalshiSDK._is_paginated(MyKalshiGetTradesEndpointModel()) == true
        @test KalshiSDK._is_paginated(MyKalshiGetMarketEndpointModel(ticker = "M1")) == false
    end

    @testset "a body endpoint carries its payload" begin
        model = MyKalshiCreateOrderEndpointModel(
            payload = Dict{String,Any}("ticker" => "M1", "action" => "buy"));
        @test KalshiSDK._request_body(model)["action"] == "buy"
        @test isnothing(KalshiSDK._request_body(MyKalshiGetMarketsEndpointModel()))
    end

    @testset "the next page URL carries the cursor and leaves the model alone" begin
        model = MyKalshiGetTradesEndpointModel(ticker = "M1", limit = 1000);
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
        @test url(client, MyKalshiGetExchangeStatusEndpointModel()) ==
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
        order = MyKalshiLimitOrderModel(ticker = "M1", action = "buy", side = "yes",
            count = 10.0, price = 0.42);
        @test order.price ≈ 0.42
        @test order.count ≈ 10.0
        @test order.time_in_force == "good_till_canceled"
        @test order.self_trade_prevention_type == "taker_at_cross"

        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "", action = "buy",
            side = "yes", count = 1.0, price = 0.5)
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "BUY",
            side = "yes", count = 1.0, price = 0.5)
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "maybe", count = 1.0, price = 0.5)
        # a price in cents is the mistake this catches
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 42.0)
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.0)
    end

    @testset "the new order validations catch what V2 rejects" begin
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.5, time_in_force = "forever")
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.5,
            self_trade_prevention_type = "whatever")

        # a count finer than a hundredth of a contract
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 2.501, price = 0.5)
        @test_throws ArgumentError MyKalshiLimitOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 0.0, price = 0.5)

        # a market order cannot rest, so it cannot be good_till_canceled
        @test_throws ArgumentError MyKalshiMarketOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 1.0, price = 0.9, time_in_force = "good_till_canceled")

        # the price is required on a market order: it is the slippage cap
        @test_throws ArgumentError MyKalshiMarketOrderModel(ticker = "M1", action = "buy",
            side = "yes", count = 1.0)

        market = MyKalshiMarketOrderModel(ticker = "M1", action = "buy", side = "yes",
            count = 1.0, price = 0.9);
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
        payload = KalshiSDK._order_payload(MyKalshiLimitOrderModel(ticker = "M1",
            action = "buy", side = "yes", count = 10.0, price = 0.42));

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
        no_payload = KalshiSDK._order_payload(MyKalshiLimitOrderModel(ticker = "M1",
            action = "buy", side = "no", count = 10.0, price = 0.58,
            client_order_id = "mine", post_only = true, expiration_time = 1767366245,
            reduce_only = true, order_group_id = "g1"));
        @test no_payload["side"] == "ask"
        @test no_payload["price"] == "0.4200"
        @test no_payload["client_order_id"] == "mine"
        @test no_payload["post_only"] == true
        @test no_payload["expiration_time"] == 1767366245
        @test no_payload["reduce_only"] == true
        @test no_payload["order_group_id"] == "g1"

        # a market order rests on nothing, so it sends neither resting field
        market_payload = KalshiSDK._order_payload(MyKalshiMarketOrderModel(ticker = "M1",
            action = "sell", side = "yes", count = 3.0, price = 0.05));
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

    @testset "the candlesticks handler flattens both shapes" begin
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

        batch = process_candlesticks_response_dataframe(
            MyKalshiBatchGetMarketCandlesticksEndpointModel,
            """{"candlesticks":[
            {"ticker":"M1","candlesticks":[{"end_period_ts":1,"price":{"close":50}},
                                           {"end_period_ts":2,"price":{"close":51}}]},
            {"ticker":"M2","candlesticks":[{"end_period_ts":1,"price":{"close":30}}]}]}""");
        @test nrow(batch) == 3
        @test batch.ticker == ["M1", "M1", "M2"]
        @test batch.close[3] ≈ 0.30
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
        stream = connect_market_stream(CLIENT; channels = ["orderbook_delta"],
            market_tickers = ["M1"]);
        on_sequence_gap(stream, gap -> nothing);

        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_delta","sid":1,"seq":500,
            "msg":{"market_ticker":"M1"}}"""));
        @test stream.last_seq[1] == 500

        # what _run_stream! does before it reconnects. A new connection restarts
        # the count, so a stale number would read as an enormous gap
        empty!(stream.last_seq);
        empty!(stream.sids);

        gaps = KalshiSequenceError[];
        on_sequence_gap(stream, gap -> push!(gaps, gap));
        KalshiSDK._dispatch_message!(stream, nothing, JSON.parse(
            """{"type":"orderbook_delta","sid":1,"seq":1,
            "msg":{"market_ticker":"M1"}}"""));

        @test isempty(gaps) == true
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

    @testset "an empty snapshot is logged as a settled market" begin
        directory = mktempdir();
        recorder = connect_recorder(CLIENT; market_tickers = ["M1"],
            output_dir = directory, label = "run1");
        recorder.events_io = open(recorder.events_path, "a");

        # a live book: nothing to report
        KalshiSDK._note_if_settled!(recorder, Dict{String,Any}("msg" =>
            Dict{String,Any}("market_ticker" => "M1",
                "yes_dollars_fp" => [["0.4200", "100.00"]])));
        @test get(recorder.counters, "settled_snapshots", 0) == 0

        # an empty snapshot is how the exchange says the market was determined
        # and silently removed from the subscription
        KalshiSDK._note_if_settled!(recorder, Dict{String,Any}("msg" =>
            Dict{String,Any}("market_ticker" => "M1", "clock" => 29170238758)));
        @test recorder.counters["settled_snapshots"] == 1

        # the legacy spelling counts as a live book too
        KalshiSDK._note_if_settled!(recorder, Dict{String,Any}("msg" =>
            Dict{String,Any}("market_ticker" => "M2", "yes" => [[42, 100]])));
        @test recorder.counters["settled_snapshots"] == 1

        close(recorder.events_io);
        recorder.events_io = nothing;

        events = [JSON.parse(l) for l ∈ eachline(recorder.events_path) if isempty(l) == false];
        settled = filter(e -> e["event"] == "market_settled", events);
        @test length(settled) == 1
        @test settled[1]["market_ticker"] == "M1"
        @test settled[1]["level"] == "warn"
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

    # ------------------------------------------------------------- fixtures
    # Responses captured from the live exchange by scripts/capture_fixtures.jl.
    # Passes when there are none.
    include("fixtures.jl")
end

rm(FAKE_KEY; force = true)
