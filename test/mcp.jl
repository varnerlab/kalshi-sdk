# =============================================================================
# The tests of the Kalshi MCP server, the code in kalshi-mcp/
# =============================================================================
# test/runtests.jl includes this file. Every test runs offline: a tool that
# calls the exchange calls a server on this machine in its place. The helpers
# free_port() and local_client(...), and the table KALSHI_OPERATIONS, come from
# test/runtests.jl and test/operations.jl.
# =============================================================================

# load the server code. The module is not a package, so we include its file -
include(joinpath(@__DIR__, "..", "kalshi-mcp", "src", "KalshiMCP.jl"));
using .KalshiMCP

# --- HELPERS BELOW HERE ---------------------------------------------------------------------------------------- #
# the configuration of a server whose tools call a port on this machine -
function mcp_configuration(port::Int)::Dict{String,Any}

    configuration = KalshiMCP.server_configuration(local_client(port));
    configuration["downloads"] = mktempdir();    # the folder of the CSV files
    configuration["keys"] = mktempdir();         # the folder of a generated private key
    configuration["readback_wait"] = 0.0;        # no wait between the reads that follow a request for an order
    return configuration;
end

# a server whose tools call a port on this machine -
function mcp_server(port::Int)::MyMCPServerModel

    return build_kalshi_server(mcp_configuration(port));
end

# send one JSON-RPC request to the server, and return the response message -
function mcp_request(server::MyMCPServerModel, method::String,
    params::Dict{String,Any} = Dict{String,Any}())::Dict{String,Any}

    message = Dict{String,Any}("jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => params);
    return process_message(server, JSON.json(message));
end

# call one tool, and return whether the call failed and what the tool returned. A failed call returns the
# text of its error -
function mcp_call(server::MyMCPServerModel, name::String, arguments::Dict{String,Any} = Dict{String,Any}())

    params = Dict{String,Any}("name" => name, "arguments" => arguments);
    response = mcp_request(server, "tools/call", params);
    result = response["result"];
    if (result["isError"] == true)
        return (true, result["content"][1]["text"]);
    end
    return (false, result["structuredContent"]);
end

# a server on this machine in place of the exchange. It keeps each request as (method, target, body), and answers
# with the (status, body) that respond(method, target) returns. Returns the server and the list of requests -
function mcp_exchange(respond::Function, port::Int)

    seen = Any[];
    exchange = HTTP.serve!("127.0.0.1", port) do request
        push!(seen, (String(request.method), String(request.target), String(request.body)));
        (status, body) = respond(String(request.method), String(request.target));
        return HTTP.Response(status, body);
    end
    return (exchange, seen);
end

# the same, with one answer for every request -
function mcp_exchange(port::Int, status::Int, body::String)

    return mcp_exchange((method, target) -> (status, body), port);
end

# a server on this machine that reads a request and closes the connection without an answer, as a network that
# fails after the request left. Returns the server -
function mcp_dropping_exchange(port::Int)

    listener = HTTP.Sockets.listen(HTTP.Sockets.localhost, port);
    @async begin
        while (isopen(listener) == true)
            try
                socket = HTTP.Sockets.accept(listener);
                readavailable(socket);
                close(socket);
            catch
                break;
            end
        end
    end
    return listener;
end

# the arguments of a row of KALSHI_OPERATIONS as a tool call carries them: JSON text, parsed -
function mcp_arguments(data::NamedTuple)::Dict{String,Any}

    return JSON.parse(JSON.json(data));
end

# the part of a URL after the host -
function mcp_target(client::KalshiClient, model)::String

    return replace(url(client, model), client.base_url => "");
end

# the JSON of an order as the exchange returns it for GET /portfolio/orders/{order_id} -
function mcp_order_json(order_id::String, status::String)::String

    return """{"order":{"order_id":"$(order_id)","client_order_id":"C1","ticker":"M1","type":"limit",
        "status":"$(status)","book_side":"bid","yes_price_dollars":"0.4200","initial_count_fp":"1.00",
        "fill_count_fp":"0.00","remaining_count_fp":"1.00"}}""";
end

# --- HELPERS ABOVE HERE ---------------------------------------------------------------------------------------- #

@testset "The Kalshi MCP server" begin

    # ----------------------------------------------------------------- the protocol
    @testset "the server answers the handshake of both protocol versions" begin
        server = mcp_server(free_port());

        # the older version: initialize names the version, the tools capability, and the server
        response = mcp_request(server, "initialize");
        @test response["result"]["protocolVersion"] == "2025-06-18"
        @test haskey(response["result"]["capabilities"], "tools") == true
        @test response["result"]["serverInfo"]["name"] == "kalshi"
        @test isempty(response["result"]["instructions"]) == false

        # the newer version: server/discover lists the versions
        response = mcp_request(server, "server/discover");
        @test response["result"]["supportedVersions"] == ["2026-07-28"]
        @test response["result"]["resultType"] == "complete"

        # a request that names a version the server does not have is refused
        meta = Dict{String,Any}("io.modelcontextprotocol/protocolVersion" => "1999-01-01");
        response = mcp_request(server, "tools/list", Dict{String,Any}("_meta" => meta));
        @test response["error"]["code"] == -32022
    end

    @testset "the server answers a ping, and stays silent on a notification" begin
        server = mcp_server(free_port());
        @test mcp_request(server, "ping")["result"]["resultType"] == "complete"
        notification = """{"jsonrpc":"2.0","method":"notifications/initialized"}""";
        @test isnothing(process_message(server, notification)) == true

        # a tools/call with no id is a notification too, so the tool does not run
        (exchange, seen) = mcp_exchange(free_port(), 200, "{}");
        call = """{"jsonrpc":"2.0","method":"tools/call","params":{"name":"get_connection","arguments":{}}}""";
        @test isnothing(process_message(server, call)) == true
        @test isempty(seen) == true
        close(exchange);
    end

    @testset "a message the server cannot read gets a protocol error" begin
        server = mcp_server(free_port());
        @test process_message(server, "not json")["error"]["code"] == -32700
        @test process_message(server, "[1, 2]")["error"]["code"] == -32600
        @test process_message(server, """{"id":1,"method":"ping"}""")["error"]["code"] == -32600
        @test process_message(server, """{"jsonrpc":"2.0","id":true,"method":"ping"}""")["error"]["code"] == -32600
        @test mcp_request(server, "no/such/method")["error"]["code"] == -32601
        @test mcp_request(server, "tools/call", Dict{String,Any}("name" => "no_such_tool"))["error"]["code"] == -32602
        @test mcp_request(server, "tools/call")["error"]["code"] == -32602
    end

    @testset "tools/list names every tool with a description and an object schema" begin
        server = mcp_server(free_port());
        tools = mcp_request(server, "tools/list")["result"]["tools"];
        names = String[];
        for tool ∈ tools
            push!(names, tool["name"]);
            @test isempty(tool["description"]) == false
            @test tool["inputSchema"]["type"] == "object"
            @test occursin(r"^[a-z_]+$", tool["name"]) == true
        end
        @test issorted(names) == true
        @test names == ["amend_order", "cancel_order", "decrease_order", "describe_endpoint", "download_data",
            "get_balance", "get_candlesticks", "get_connection", "get_event", "get_fills", "get_market", "get_order",
            "get_orderbook", "get_orders", "get_positions", "get_settlements", "get_trades", "get_transfers",
            "list_endpoints", "read_endpoint", "search_events", "search_markets", "search_series", "submit_order",
            "transfer_between_instances", "write_endpoint"]
    end

    @testset "serve reads one message per line and writes one response per line" begin
        server = mcp_server(free_port());
        input = IOBuffer("""{"jsonrpc":"2.0","id":1,"method":"ping"}\n\n{"jsonrpc":"2.0","method":"notifications/initialized"}\n{"jsonrpc":"2.0","id":"b","method":"tools/list"}\n""");
        output = IOBuffer();
        serve(server; input = input, output = output);
        lines = split(strip(String(take!(output))), "\n");
        @test length(lines) == 2
        @test JSON.parse(lines[1])["id"] == 1
        @test JSON.parse(lines[2])["id"] == "b"
    end

    # ----------------------------------------------------------------- the endpoints of the SDK
    @testset "the server lists every endpoint of the SDK, with its method, path, and fields" begin
        registry = KalshiMCP.endpoint_registry();
        @test length(registry) == 147
        @test count(entry -> entry["writes"], values(registry)) == 52
        @test count(entry -> entry["paginated"], values(registry)) == 30

        # each row of test/operations.jl has an entry with the same method and path
        for (method, path, model_type, data) ∈ KALSHI_OPERATIONS
            name = replace(string(nameof(model_type)), "MyKalshi" => "", "EndpointModel" => "");
            entry = registry[name];
            @test entry["method"] == method
            @test entry["path"] == path
            @test entry["type"] == model_type
            @test isempty(entry["summary"]) == false

            # every field of the model is listed, with a JSON type and a description
            @test length(entry["fields"]) == length(fieldnames(model_type))
            for field ∈ entry["fields"]
                @test haskey(field["schema"], "type") == true
                @test length(field["description"]) > 5
                @test occursin("Optional;", field["description"]) == false
            end
        end

        # a field that can be nothing is optional
        fields = Dict(field["name"] => field for field ∈ registry["GetMarketCandlesticks"]["fields"]);
        @test fields["ticker"]["required"] == true
        @test fields["include_latest_before_start"]["required"] == false
        @test fields["period_interval"]["schema"]["type"] == "integer"
        @test registry["GetMarketOrderbooks"]["fields"][1]["schema"]["items"]["type"] == "string"
        @test registry["GetMarkets"]["area"] == "market"

        # the three functions of the SDK that the server uses and the SDK does not export
        @test KalshiSDK._fixed_point_dollars(0.42) == "0.4200"
        @test KalshiSDK._http_method(MyKalshiCancelOrderEndpointModel()) == "DELETE"
        @test KalshiSDK._is_paginated(MyKalshiGetMarketsEndpointModel()) == true
    end

    @testset "list_endpoints and describe_endpoint work without credentials" begin
        configuration = load_server_configuration(joinpath(mktempdir(), "absent.toml"));
        server = build_kalshi_server(configuration);

        (failed, result) = mcp_call(server, "list_endpoints", Dict{String,Any}("writes" => true));
        @test failed == false
        @test result["total_rows"] == 52
        (failed, result) = mcp_call(server, "list_endpoints", Dict{String,Any}("area" => "market", "search" => "candlestick"));
        @test result["total_rows"] >= 2
        for row ∈ result["endpoints"]
            @test row["area"] == "market"
        end

        # every row of the whole list is reachable in blocks
        names = String[];
        first_row = 1;
        while (true)
            (failed, result) = mcp_call(server, "list_endpoints", Dict{String,Any}("first_row" => first_row));
            for row ∈ result["endpoints"]
                push!(names, row["name"]);
            end
            if (result["truncated"] == false)
                break;
            end
            first_row = result["next_first_row"];
        end
        @test length(names) == 147
        @test allunique(names) == true

        # describe_endpoint lists every argument of every endpoint
        for (method, path, model_type, data) ∈ KALSHI_OPERATIONS
            (failed, result) = mcp_call(server, "describe_endpoint", Dict{String,Any}("endpoint" => string(nameof(model_type))));
            @test failed == false
            @test length(result["arguments"]) == length(fieldnames(model_type))
            @test result["call_with"] == (method == "GET" ? "read_endpoint" : "write_endpoint")
        end
        # the cursor of an endpoint that returns pages is described for a tool call, which reads one page
        (failed, result) = mcp_call(server, "describe_endpoint", Dict{String,Any}("endpoint" => "GetMarkets"));
        described = Dict(argument["name"] => argument["description"] for argument ∈ result["arguments"]);
        @test occursin("next_cursor", described["cursor"]) == true
        @test occursin("api", described["cursor"]) == false
        (failed, result) = mcp_call(server, "describe_endpoint", Dict{String,Any}("endpoint" => "CreateOrder"));
        @test result["payload_example"]["side"] == "bid"
        (failed, text) = mcp_call(server, "describe_endpoint", Dict{String,Any}("endpoint" => "NoSuchEndpoint"));
        @test failed == true
        @test occursin("list_endpoints", text) == true

        # a tool that calls the exchange reports why the credentials file could not be used
        (failed, text) = mcp_call(server, "get_market", Dict{String,Any}("ticker" => "M1"));
        @test failed == true
        @test occursin("there is no credentials file", text) == true
    end

    @testset "read_endpoint and write_endpoint reach every endpoint from JSON arguments" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, "{}");
        server = mcp_server(port);
        client = local_client(port);

        for (method, path, model_type, data) ∈ KALSHI_OPERATIONS
            model = build(model_type, data);
            name = string(nameof(model_type));
            call = Dict{String,Any}("endpoint" => name, "arguments" => mcp_arguments(data));
            empty!(seen);

            if (method == "GET")
                # the read tool sends the request of the model, and the write tool refuses it
                (failed, result) = mcp_call(server, "read_endpoint", merge(call, Dict{String,Any}("format" => "json")));
                @test failed == false
                @test length(seen) == 1
                @test seen[1][1] == "GET"
                @test seen[1][2] == mcp_target(client, model)
                (failed, text) = mcp_call(server, "write_endpoint", call);
                @test failed == true
                @test length(seen) == 1
            else
                # the read tool refuses a write, and sends nothing
                (failed, text) = mcp_call(server, "read_endpoint", call);
                @test failed == true
                @test occursin("write_endpoint", text) == true
                (failed, text) = mcp_call(server, "download_data", call);
                @test failed == true
                @test isempty(seen) == true

                # the write tool sends the request of the model, once, with its body
                (failed, result) = mcp_call(server, "write_endpoint", call);
                @test failed == false
                @test length(seen) == 1
                @test seen[1][1] == method
                @test seen[1][2] == mcp_target(client, model)
                expected_body = KalshiSDK._request_body(model);
                if (isnothing(expected_body) == true)
                    @test isempty(seen[1][3]) == true
                else
                    @test JSON.parse(seen[1][3]) == JSON.parse(JSON.json(expected_body))
                end
                @test result["sent"] == true
            end
        end
        close(exchange);
    end

    @testset "the table of every read endpoint comes back as rows" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, "{}");
        server = mcp_server(port);
        for (method, path, model_type, data) ∈ KALSHI_OPERATIONS
            if (method == "GET")
                call = Dict{String,Any}("endpoint" => string(nameof(model_type)), "arguments" => mcp_arguments(data));
                (failed, result) = mcp_call(server, "read_endpoint", call);
                @test failed == false
                @test isa(result["rows"], Vector) == true
                @test result["count"] == result["total_rows"]   # an empty answer has no rows, or one row of nulls
                @test result["truncated"] == false
            end
        end
        close(exchange);
    end

    @testset "the server checks the names of the arguments, and the SDK checks their values" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, "{}");
        server = mcp_server(port);

        # a name that is not a field of the endpoint
        call = Dict{String,Any}("endpoint" => "GetMarkets", "arguments" => Dict{String,Any}("statu" => "open"));
        (failed, text) = mcp_call(server, "read_endpoint", call);
        @test failed == true
        @test occursin("unknown argument: statu", text) == true
        @test occursin("series_ticker", text) == true

        # true is not a whole number, and the build method of the SDK says so
        call = Dict{String,Any}("endpoint" => "GetMarkets", "arguments" => Dict{String,Any}("limit" => true));
        (failed, text) = mcp_call(server, "read_endpoint", call);
        @test failed == true
        @test occursin("limit", text) == true

        # a value that the endpoint does not allow
        call = Dict{String,Any}("endpoint" => "GetMarkets", "arguments" => Dict{String,Any}("limit" => 5000));
        (failed, text) = mcp_call(server, "read_endpoint", call);
        @test failed == true
        @test isempty(seen) == true

        # a null value is an argument that was left out
        call = Dict{String,Any}("endpoint" => "GetMarkets", "arguments" => Dict{String,Any}("status" => nothing, "limit" => 5));
        (failed, result) = mcp_call(server, "read_endpoint", call);
        @test failed == false
        @test seen[1][2] == "/trade-api/v2/markets?limit=5"

        # a whole number for a field that takes a decimal number
        entry = server.configuration["endpoints"]["CreateWeatherPointMarket"];
        @test KalshiMCP._field_value(40, Float64, "latitude") === 40.0
        @test KalshiMCP._field_value(true, Float64, "latitude") === true
        @test KalshiMCP._field_value(Any["a", "b"], Vector{String}, "tickers") == ["a", "b"]
        @test_throws ArgumentError KalshiMCP._field_value(Any["a", 1], Vector{String}, "tickers")
        @test_throws ArgumentError KalshiMCP._field_value(Any[1, true], Vector{Int64}, "percentiles")
        close(exchange);
    end

    @testset "a long table comes back in blocks, and nothing is skipped" begin
        # 700 markets on one page, and a cursor for the next page
        records = String[];
        for i ∈ 1:700
            push!(records, """{"ticker":"M$(i)","title":"market $(i)","status":"open"}""");
        end
        body = """{"markets":[$(join(records, ","))],"cursor":"PAGE2"}""";
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, body);
        server = mcp_server(port);

        tickers = String[];
        blocks = 0;
        first_row = 1;
        cursor = nothing;
        while (true)
            (failed, result) = mcp_call(server, "search_markets", Dict{String,Any}("limit" => 1000, "first_row" => first_row));
            @test failed == false
            @test result["count"] <= 300
            @test result["total_rows"] == 700
            blocks = blocks + 1;
            for row ∈ result["markets"]
                push!(tickers, row["ticker"]);
            end
            if (result["truncated"] == false)
                cursor = result["next_cursor"];
                break;
            end
            @test haskey(result, "next_cursor") == false   # the cursor comes with the last block of the page
            first_row = result["next_first_row"];
        end
        @test blocks >= 3
        @test length(tickers) == 700
        @test tickers[1] == "M1" && tickers[700] == "M700"
        @test allunique(tickers) == true
        @test cursor == "PAGE2"

        # a block also ends before its JSON text passes the character limit
        long = [Dict{String,Any}("text" => repeat("x", 20000)) for i ∈ 1:5];
        result = KalshiMCP._block(long, "rows", 1);
        @test result["count"] == 2
        @test result["next_first_row"] == 3
        result = KalshiMCP._block(long, "rows", 5);
        @test result["count"] == 1 && result["truncated"] == false
        @test_throws ArgumentError KalshiMCP._block(long, "rows", 6)

        # the JSON format has no rows to cut at, so a long answer is an error that says what to do
        call = Dict{String,Any}("endpoint" => "GetMarkets", "format" => "json");
        (failed, text) = mcp_call(server, "read_endpoint", call);
        @test failed == false || occursin("download_data", text) == true
        close(exchange);
    end

    @testset "read_endpoint returns the whole answer in the JSON format" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, """{"markets":[{"ticker":"M1"}],"extra":{"a":1}}""");
        server = mcp_server(port);
        call = Dict{String,Any}("endpoint" => "GetMarkets", "format" => "json");
        (failed, result) = mcp_call(server, "read_endpoint", call);
        @test failed == false
        @test result["response"]["extra"]["a"] == 1
        close(exchange);

        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, """{"text":"$(repeat("x", 60000))"}""");
        server = mcp_server(port);
        (failed, text) = mcp_call(server, "read_endpoint", call);
        @test failed == true
        @test occursin("download_data", text) == true
        close(exchange);
    end

    # ----------------------------------------------------------------- the tools named for a task
    @testset "each read tool sends the request of its endpoint" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, "{}");
        server = mcp_server(port);
        prefix = "/trade-api/v2";
        cases = [
            ("search_markets", Dict{String,Any}("status" => "open"), "/markets?mve_filter=exclude&status=open"),
            ("search_markets", Dict{String,Any}("mve_filter" => "only"), "/markets?mve_filter=only"),
            ("get_market", Dict{String,Any}("ticker" => "M1"), "/markets/M1"),
            ("get_orderbook", Dict{String,Any}("ticker" => "M1", "depth" => 5), "/markets/M1/orderbook?depth=5"),
            ("get_trades", Dict{String,Any}("ticker" => "M1", "limit" => 10), "/markets/trades?limit=10&ticker=M1"),
            ("get_candlesticks", Dict{String,Any}("series_ticker" => "S1", "ticker" => "M1", "start_ts" => 1,
                "end_ts" => 2, "period_interval" => 60), "/series/S1/markets/M1/candlesticks?end_ts=2&period_interval=60&start_ts=1"),
            ("search_events", Dict{String,Any}("series_ticker" => "S1"), "/events?series_ticker=S1"),
            ("get_event", Dict{String,Any}("event_ticker" => "E1"), "/events/E1"),
            ("search_series", Dict{String,Any}("category" => "Economics"), "/series?category=Economics"),
            ("get_positions", Dict{String,Any}("ticker" => "M1"), "/portfolio/positions?ticker=M1"),
            ("get_orders", Dict{String,Any}("status" => "resting"), "/portfolio/orders?status=resting"),
            ("get_order", Dict{String,Any}("order_id" => "O1"), "/portfolio/orders/O1"),
            ("get_fills", Dict{String,Any}("ticker" => "M1"), "/portfolio/fills?ticker=M1"),
            ("get_settlements", Dict{String,Any}("limit" => 5), "/portfolio/settlements?limit=5"),
            ("get_transfers", Dict{String,Any}("limit" => 5), "/portfolio/intra_exchange_instance_transfers?limit=5"),
        ];
        for (tool, arguments, target) ∈ cases
            empty!(seen);
            (failed, result) = mcp_call(server, tool, arguments);
            @test failed == false
            @test length(seen) == 1
            @test seen[1][1] == "GET"
            @test seen[1][2] == prefix * target
        end

        # a read tool takes the fields of its endpoint and first_row, and nothing else
        (failed, text) = mcp_call(server, "get_market", Dict{String,Any}("ticker" => "M1", "depth" => 1));
        @test failed == true
        (failed, text) = mcp_call(server, "get_market");
        @test failed == true
        close(exchange);
    end

    @testset "get_event returns the event and the table of its markets" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, """{"event":{"event_ticker":"E1","series_ticker":"S1","title":"An event"},
            "markets":[{"ticker":"M1","yes_bid_dollars":"0.4000","exchange_index":3},{"ticker":"M2"}]}""");
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "get_event", Dict{String,Any}("event_ticker" => "E1"));
        @test failed == false
        @test result["event"]["title"] == "An event"
        @test result["event"]["series_ticker"] == "S1"
        @test result["count"] == 2
        @test result["markets"][1]["ticker"] == "M1"
        @test result["markets"][1]["yes_bid"] == 0.4
        @test result["markets"][1]["exchange_index"] == 3
        close(exchange);

        # with with_nested_markets = true, Kalshi puts the markets inside the event
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 200, """{"event":{"event_ticker":"E1","title":"An event",
            "markets":[{"ticker":"M1"}]}}""");
        server = mcp_server(port);
        call = Dict{String,Any}("event_ticker" => "E1", "with_nested_markets" => true);
        (failed, result) = mcp_call(server, "get_event", call);
        @test failed == false
        @test seen[1][2] == "/trade-api/v2/events/E1?with_nested_markets=true"
        @test result["event"]["title"] == "An event"
        @test haskey(result["event"], "markets") == false
        @test result["markets"][1]["ticker"] == "M1"
        close(exchange);
    end

    @testset "get_balance reads the balance and the balance on each exchange instance" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (endswith(target, "/portfolio/balance") == true)
                return (200, """{"balance":10000,"portfolio_value":0}""");
            end
            return (200, """{"subaccount_balances":[{"subaccount_number":0,"exchange_index":0,"balance":"60.0000"},
                {"subaccount_number":0,"exchange_index":3,"balance":"40.0000"}]}""");
        end
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "get_balance");
        @test failed == false
        @test result["balance"]["balance"] == 100.0
        @test length(result["by_instance"]) == 2
        @test result["by_instance"][2]["exchange_index"] == 3
        @test [request[2] for request ∈ seen] == ["/trade-api/v2/portfolio/balance", "/trade-api/v2/portfolio/subaccounts/balances"]
        close(exchange);
    end

    @testset "get_connection tells the host, and whether the exchange accepts the key" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (endswith(target, "/exchange/status") == true)
                return (200, """{"exchange_active":true,"trading_active":true}""");
            end
            return (401, """{"error":{"code":"authentication_error","message":"bad key"}}""");
        end
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "get_connection");
        @test failed == false
        @test result["host"] == "http://127.0.0.1:$(port)"
        @test result["exchange"] == "other"
        @test result["real_money"] == false
        @test result["exchange_status"]["trading_active"] == true
        @test result["key_accepted"] == false
        @test occursin("401", result["key_error"]) == true
        close(exchange);

        @test KalshiMCP._exchange_label(KALSHI_DEMO_BASE_URL) == "demo"
        @test KalshiMCP._exchange_label(KALSHI_PRODUCTION_BASE_URL) == "production"
    end

    # ----------------------------------------------------------------- orders
    @testset "submit_order sends one order, and returns the receipt and the order read back" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "POST")
                return (201, """{"order_id":"O1","client_order_id":"C1","fill_count":"0.00","remaining_count":"1.00","ts_ms":1}""");
            end
            return (200, mcp_order_json("O1", "resting"));
        end
        server = mcp_server(port);
        arguments = Dict{String,Any}("ticker" => "M1", "action" => "buy", "side" => "no", "count" => 1, "price" => 0.58);
        (failed, result) = mcp_call(server, "submit_order", arguments);
        @test failed == false

        # one POST with the order as Kalshi reads it: buying NO at 0.58 is an ask at a YES price of 0.42
        posts = [request for request ∈ seen if request[1] == "POST"];
        @test length(posts) == 1
        @test posts[1][2] == "/trade-api/v2/portfolio/events/orders"
        body = JSON.parse(posts[1][3]);
        @test body["side"] == "ask"
        @test body["price"] == "0.4200"
        @test body["count"] == "1.00"
        @test occursin(r"^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$", body["client_order_id"]) == true
        identifiers = [KalshiMCP._new_identifier() for i ∈ 1:200];
        @test allunique(identifiers) == true
        @test all(id -> occursin(r"^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$", id), identifiers)

        # the receipt holds what the answer held, and the order is the read that followed
        @test result["sent"] == true
        @test result["client_order_id"] == body["client_order_id"]
        @test result["receipt"]["order_id"] == "O1"
        @test haskey(result["receipt"], "status") == false
        @test result["order"]["status"] == "resting"
        @test result["verified"] == true
        @test seen[end][1] == "GET" && seen[end][2] == "/trade-api/v2/portfolio/orders/O1"

        # a client_order_id of the call is the one that is sent
        empty!(seen);
        (failed, result) = mcp_call(server, "submit_order", merge(arguments, Dict{String,Any}("client_order_id" => "MINE")));
        @test JSON.parse(seen[1][3])["client_order_id"] == "MINE"

        # a market order, and an order with an exit trigger
        empty!(seen);
        market = merge(arguments, Dict{String,Any}("order_type" => "market", "take_profit_price" => 0.8));
        (failed, result) = mcp_call(server, "submit_order", market);
        @test failed == false
        @test seen[1][2] == "/trade-api/v2/portfolio/events/orders/with_exit_trigger"
        body = JSON.parse(seen[1][3]);
        @test body["time_in_force"] == "immediate_or_cancel"
        @test body["exit_trigger"] == Dict{String,Any}("take_profit_price" => "0.8000")
        close(exchange);
    end

    @testset "submit_order sends nothing when an argument is wrong" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 201, "{}");
        server = mcp_server(port);
        good = Dict{String,Any}("ticker" => "M1", "action" => "buy", "side" => "yes", "count" => 1, "price" => 0.42);
        wrong = [
            Dict{String,Any}("price" => 1.5), Dict{String,Any}("price" => 0), Dict{String,Any}("count" => true),
            Dict{String,Any}("action" => "hold"), Dict{String,Any}("side" => "maybe"), Dict{String,Any}("ticker" => nothing),
            Dict{String,Any}("order_type" => "market", "post_only" => true), Dict{String,Any}("quantity" => 2),
            Dict{String,Any}("time_in_force" => "forever"), Dict{String,Any}("stop_loss_price" => 1.2),
            Dict{String,Any}("price" => 0.123456),
        ];
        for change ∈ wrong
            (failed, text) = mcp_call(server, "submit_order", merge(good, change));
            @test failed == true
            @test occursin("OUTCOME UNKNOWN", text) == false
        end
        @test isempty(seen) == true
        close(exchange);
    end

    @testset "an order that the exchange accepted is reported as sent when the read back fails" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "POST")
                return (201, """{"order_id":"O1","fill_count":"0.00","remaining_count":"1.00"}""");
            end
            return (404, """{"error":{"code":"not_found","message":"no order"}}""");
        end
        server = mcp_server(port);
        arguments = Dict{String,Any}("ticker" => "M1", "action" => "buy", "side" => "yes", "count" => 1, "price" => 0.42);
        (failed, result) = mcp_call(server, "submit_order", arguments);
        @test failed == false
        @test result["sent"] == true
        @test result["verified"] == false
        @test isnothing(result["order"]) == true
        @test occursin("do not send the request again", result["note"]) == true
        @test count(request -> request[1] == "POST", seen) == 1
        @test count(request -> request[1] == "GET", seen) == 3
        close(exchange);

        # an answer that names no order cannot be read back
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 201, "{}");
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "submit_order", arguments);
        @test failed == false
        @test result["sent"] == true && result["verified"] == false
        @test length(seen) == 1
        close(exchange);
    end

    @testset "submit_order reads the order again when the exchange does not show the new order yet" begin
        # the demo exchange answered 404 not_found to a read that came straight after it accepted an order
        port = free_port();
        reads = Ref(0);
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "POST")
                return (201, """{"order_id":"O1","fill_count":"0.00","remaining_count":"1.00"}""");
            end
            reads[] = reads[] + 1;
            if (reads[] < 2)
                return (404, """{"error":{"code":"not_found","message":"not found"}}""");
            end
            return (200, mcp_order_json("O1", "resting"));
        end
        server = mcp_server(port);
        arguments = Dict{String,Any}("ticker" => "M1", "action" => "buy", "side" => "yes", "count" => 1, "price" => 0.42);
        (failed, result) = mcp_call(server, "submit_order", arguments);
        @test failed == false
        @test result["sent"] == true
        @test result["verified"] == true
        @test result["order"]["status"] == "resting"
        @test haskey(result, "note") == false
        @test reads[] == 2
        @test count(request -> request[1] == "POST", seen) == 1
        close(exchange);

        # a read that fails for another reason is not repeated
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "POST")
                return (201, """{"order_id":"O1","fill_count":"0.00","remaining_count":"1.00"}""");
            end
            return (403, """{"error":{"code":"forbidden","message":"no"}}""");
        end
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "submit_order", arguments);
        @test failed == false
        @test result["sent"] == true && result["verified"] == false
        @test count(request -> request[1] == "GET", seen) == 1
        @test count(request -> request[1] == "POST", seen) == 1
        close(exchange);
    end

    @testset "a refusal of the exchange is an error, and a lost answer is an unknown outcome" begin
        arguments = Dict{String,Any}("ticker" => "M1", "action" => "buy", "side" => "yes", "count" => 1,
            "price" => 0.42, "client_order_id" => "MINE");

        # the exchange refuses the order: nothing was placed, and the tool says why
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 400, """{"error":{"code":"insufficient_balance","message":"no funds"}}""");
        server = mcp_server(port);
        (failed, text) = mcp_call(server, "submit_order", arguments);
        @test failed == true
        @test occursin("insufficient_balance", text) == true
        @test occursin("OUTCOME UNKNOWN", text) == false
        @test length(seen) == 1
        close(exchange);

        # the exchange fails: the order may or may not be there
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 503, "unavailable");
        server = mcp_server(port);
        (failed, text) = mcp_call(server, "submit_order", arguments);
        @test failed == true
        @test occursin("OUTCOME UNKNOWN", text) == true
        @test occursin("MINE", text) == true
        @test length(seen) == 1
        for (tool, call) ∈ [("cancel_order", Dict{String,Any}("order_id" => "O1")),
            ("decrease_order", Dict{String,Any}("order_id" => "O1", "reduce_by" => 1)),
            ("amend_order", Dict{String,Any}("order_id" => "O1", "ticker" => "M1", "action" => "buy", "side" => "yes",
                "price" => 0.4, "count" => 1)),
            ("transfer_between_instances", Dict{String,Any}("from_instance" => 0, "to_instance" => 3, "amount_dollars" => 10)),
            ("write_endpoint", Dict{String,Any}("endpoint" => "CancelAllOrders"))]
            empty!(seen);
            (failed, text) = mcp_call(server, tool, call);
            @test failed == true
            @test occursin("OUTCOME UNKNOWN", text) == true
            @test length(seen) == 1
        end
        close(exchange);

        # the connection closes after the request left
        port = free_port();
        listener = mcp_dropping_exchange(port);
        server = mcp_server(port);
        (failed, text) = mcp_call(server, "submit_order", arguments);
        @test failed == true
        @test occursin("OUTCOME UNKNOWN", text) == true
        @test occursin("MINE", text) == true
        (failed, text) = mcp_call(server, "transfer_between_instances", Dict{String,Any}("from_instance" => 0,
            "to_instance" => 3, "amount_dollars" => 10, "client_transfer_id" => "T-MINE"));
        @test failed == true
        @test occursin("OUTCOME UNKNOWN", text) == true
        @test occursin("T-MINE", text) == true
        close(listener);
    end

    @testset "cancel_order reads the order until the cancel shows" begin
        port = free_port();
        reads = Ref(0);
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "DELETE")
                return (200, """{"order_id":"O1","reduced_by":"1.00","ts_ms":1}""");
            end
            reads[] = reads[] + 1;
            if (reads[] < 3)
                return (200, mcp_order_json("O1", "resting"));
            end
            return (200, mcp_order_json("O1", "canceled"));
        end
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "cancel_order", Dict{String,Any}("order_id" => "O1", "ticker" => "M1"));
        @test failed == false
        @test seen[1][1] == "DELETE"
        @test seen[1][2] == "/trade-api/v2/portfolio/events/orders/O1?market_ticker=M1"
        @test count(request -> request[1] == "DELETE", seen) == 1
        @test reads[] == 3
        @test result["sent"] == true
        @test result["order"]["status"] == "canceled"
        @test result["verified"] == true
        close(exchange);

        # an order that still reads as resting after three reads is not verified, and the cancel is not sent again
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "DELETE")
                return (200, """{"order_id":"O1","reduced_by":"1.00"}""");
            end
            return (200, mcp_order_json("O1", "resting"));
        end
        server = mcp_server(port);
        (failed, result) = mcp_call(server, "cancel_order", Dict{String,Any}("order_id" => "O1"));
        @test failed == false
        @test result["verified"] == false
        @test occursin("still reads as resting", result["note"]) == true
        @test count(request -> request[1] == "DELETE", seen) == 1
        @test count(request -> request[1] == "GET", seen) == 3
        close(exchange);
    end

    @testset "amend_order and decrease_order send the body of the SDK verb" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "POST")
                return (200, """{"order_id":"O1","remaining_count":"5.00"}""");
            end
            return (200, mcp_order_json("O1", "resting"));
        end
        server = mcp_server(port);

        amend = Dict{String,Any}("order_id" => "O1", "ticker" => "M1", "action" => "buy", "side" => "yes",
            "price" => 0.4, "count" => 5);
        (failed, result) = mcp_call(server, "amend_order", amend);
        @test failed == false
        @test seen[1][2] == "/trade-api/v2/portfolio/events/orders/O1/amend"
        @test JSON.parse(seen[1][3]) == Dict{String,Any}("ticker" => "M1", "side" => "bid", "price" => "0.4000", "count" => "5.00")
        @test result["verified"] == true

        empty!(seen);
        (failed, result) = mcp_call(server, "decrease_order", Dict{String,Any}("order_id" => "O1", "reduce_by" => 5));
        @test failed == false
        @test seen[1][2] == "/trade-api/v2/portfolio/events/orders/O1/decrease"
        @test JSON.parse(seen[1][3]) == Dict{String,Any}("reduce_by" => "5.00")
        @test count(request -> request[1] == "POST", seen) == 1

        # both, or neither, of reduce_by and reduce_to: nothing is sent
        empty!(seen);
        (failed, text) = mcp_call(server, "decrease_order", Dict{String,Any}("order_id" => "O1"));
        @test failed == true
        (failed, text) = mcp_call(server, "decrease_order", Dict{String,Any}("order_id" => "O1", "reduce_by" => 1, "reduce_to" => 1));
        @test failed == true
        (failed, text) = mcp_call(server, "amend_order", delete!(copy(amend), "price"));
        @test failed == true
        @test isempty(seen) == true
        close(exchange);
    end

    # ----------------------------------------------------------------- money
    @testset "transfer_between_instances sends one transfer in hundredths of a cent" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (method == "POST")
                return (200, """{"transfer_id":"T1"}""");
            end
            return (200, """{"subaccount_balances":[{"subaccount_number":0,"exchange_index":0,"balance":"89.7500"},
                {"subaccount_number":0,"exchange_index":3,"balance":"10.2500"}]}""");
        end
        server = mcp_server(port);
        arguments = Dict{String,Any}("from_instance" => 0, "to_instance" => 3, "amount_dollars" => 10.25);
        (failed, result) = mcp_call(server, "transfer_between_instances", arguments);
        @test failed == false
        @test seen[1][1] == "POST"
        @test seen[1][2] == "/trade-api/v2/portfolio/intra_exchange_instance_transfer"
        body = JSON.parse(seen[1][3]);
        @test body["amount"] == 102500
        @test body["source"] == "event_contract" && body["destination"] == "event_contract"
        @test body["source_exchange_shard"] == 0 && body["destination_exchange_shard"] == 3
        @test haskey(body, "source_subaccount") == false
        @test length(body["client_transfer_id"]) == 36
        @test result["sent"] == true
        @test result["client_transfer_id"] == body["client_transfer_id"]
        @test result["response"]["transfer_id"] == "T1"
        @test result["balances"][2]["balance"] == "10.2500"
        @test count(request -> request[1] == "POST", seen) == 1

        # the subaccounts and the identifier of the call are the ones that are sent
        empty!(seen);
        (failed, result) = mcp_call(server, "transfer_between_instances", merge(arguments, Dict{String,Any}(
            "from_subaccount" => 1, "to_subaccount" => 2, "client_transfer_id" => "T-MINE")));
        body = JSON.parse(seen[1][3]);
        @test body["source_subaccount"] == 1 && body["destination_subaccount"] == 2
        @test body["client_transfer_id"] == "T-MINE"

        # a transfer that cannot be right sends nothing
        empty!(seen);
        wrong = [Dict{String,Any}("to_instance" => 0), Dict{String,Any}("amount_dollars" => 0),
            Dict{String,Any}("amount_dollars" => -5), Dict{String,Any}("amount_dollars" => 0.00001),
            Dict{String,Any}("amount_dollars" => true), Dict{String,Any}("from_instance" => 1.5),
            Dict{String,Any}("amount" => 10), Dict{String,Any}("to_instance" => nothing)];
        for change ∈ wrong
            (failed, text) = mcp_call(server, "transfer_between_instances", merge(arguments, change));
            @test failed == true
        end
        @test isempty(seen) == true
        @test KalshiMCP._transfer_units(1.0) == 10000
        @test KalshiMCP._transfer_units(0.0001) == 1
        @test KalshiMCP._transfer_units(1234.5678) == 12345678
        close(exchange);
    end

    # ----------------------------------------------------------------- writes through the general tool
    @testset "write_endpoint returns the answer of the exchange, and an empty answer is an acknowledgement" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 204, "");
        server = mcp_server(port);
        call = Dict{String,Any}("endpoint" => "DeleteApiKey", "arguments" => Dict{String,Any}("api_key" => "K1"));
        (failed, result) = mcp_call(server, "write_endpoint", call);
        @test failed == false
        @test result["sent"] == true
        @test result["method"] == "DELETE"
        @test result["response"]["acknowledged"] == true
        @test length(seen) == 1
        close(exchange);
    end

    @testset "a private key that GenerateApiKey returns goes to a file, and never into a message" begin
        port = free_port();
        key_text = "-----BEGIN RSA PRIVATE KEY-----\\nSECRETSECRET\\n-----END RSA PRIVATE KEY-----";
        (exchange, seen) = mcp_exchange(port, 201, """{"api_key_id":"K2","private_key":"$(key_text)"}""");
        configuration = mcp_configuration(port);
        server = build_kalshi_server(configuration);
        call = Dict{String,Any}("endpoint" => "GenerateApiKey", "arguments" => Dict{String,Any}("name" => "recorder"));
        response = mcp_request(server, "tools/call", Dict{String,Any}("name" => "write_endpoint", "arguments" => call));
        @test response["result"]["isError"] == false
        @test occursin("SECRETSECRET", JSON.json(response)) == false
        @test response["result"]["structuredContent"]["response"]["api_key_id"] == "K2"

        # the key is in one file that only the user can read
        files = readdir(configuration["keys"]; join = true);
        @test length(files) == 1
        @test occursin("SECRETSECRET", read(files[1], String)) == true
        @test (filemode(files[1]) & 0o777) == 0o600
        @test occursin(files[1], JSON.json(response)) == true
        close(exchange);

        # a request that the exchange refuses leaves no file behind
        port = free_port();
        (exchange, seen) = mcp_exchange(port, 403, """{"error":{"code":"permission_denied","message":"no"}}""");
        configuration = mcp_configuration(port);
        server = build_kalshi_server(configuration);
        (failed, text) = mcp_call(server, "write_endpoint", call);
        @test failed == true
        @test isempty(readdir(configuration["keys"])) == true
        close(exchange);
    end

    # ----------------------------------------------------------------- downloads
    @testset "download_data follows the pages and saves the whole table to a CSV file" begin
        port = free_port();
        (exchange, seen) = mcp_exchange(port) do method, target
            if (occursin("cursor=PAGE2", target) == true)
                return (200, """{"markets":[{"ticker":"M3","title":"plain"}]}""");
            end
            return (200, """{"markets":[{"ticker":"M1","title":"a, b"},{"ticker":"M2","title":"say \\"yes\\"\\nor no"}],"cursor":"PAGE2"}""");
        end
        configuration = mcp_configuration(port);
        server = build_kalshi_server(configuration);
        call = Dict{String,Any}("endpoint" => "GetMarkets", "arguments" => Dict{String,Any}("status" => "open"),
            "filename" => "../../outside");
        (failed, result) = mcp_call(server, "download_data", call);
        @test failed == false
        @test result["rows"] == 3
        @test result["complete"] == true
        @test length(result["preview"]) == 3
        @test result["columns"][1] == "ticker"
        @test length(seen) == 2

        # the file is in the downloads folder, whatever the name asked for
        @test dirname(result["file"]) == configuration["downloads"]
        @test endswith(result["file"], ".csv") == true
        text = read(result["file"], String);
        lines = split(text, "\n");
        @test startswith(lines[1], "ticker,event_ticker,title") == true
        @test occursin("M1,,\"a, b\"", text) == true
        @test occursin("\"say \"\"yes\"\"\nor no\"", text) == true

        # the same name again is a second file
        (failed, second) = mcp_call(server, "download_data", call);
        @test second["file"] != result["file"]
        @test length(readdir(configuration["downloads"])) == 2

        # a download that max_pages stops says so, and gives the cursor of the next page
        (failed, result) = mcp_call(server, "download_data", merge(call, Dict{String,Any}("max_pages" => 1)));
        @test result["rows"] == 2
        @test result["complete"] == false
        @test result["next_cursor"] == "PAGE2"
        close(exchange);

        @test KalshiMCP._csv_field(missing) == ""
        @test KalshiMCP._csv_field(1.5) == "1.5"
        @test KalshiMCP._csv_field("a\rb") == "\"a\rb\""
        @test KalshiMCP._safe_file_name("../a b.csv") == "___a_b_csv"
    end

    # ----------------------------------------------------------------- the credentials
    @testset "the key id and the path of the private key never go into a message" begin
        # the exchange echoes the key id and the path of the key in an answer and in an error
        port = free_port();
        leak = "key test-key-id at $(SIGNING_KEY)";
        (exchange, seen) = mcp_exchange(port) do method, target
            if (occursin("/markets/BAD", target) == true)
                return (400, """{"error":{"code":"bad_request","message":"$(leak)"}}""");
            end
            return (200, """{"market":{"ticker":"M1","title":"$(leak)"}}""");
        end
        server = mcp_server(port);
        for ticker ∈ ["M1", "BAD"]
            call = Dict{String,Any}("name" => "get_market", "arguments" => Dict{String,Any}("ticker" => ticker));
            text = JSON.json(mcp_request(server, "tools/call", call));
            @test occursin("test-key-id", text) == false
            @test occursin(SIGNING_KEY, text) == false
            @test occursin("<your Kalshi key id>", text) == true
            @test occursin("<the path of your private key>", text) == true
        end
        close(exchange);
    end

    @testset "a credentials file that cannot be used is reported without the key id or the key path" begin
        folder = mktempdir();

        # the key file that the credentials file names is not there
        path = joinpath(folder, "missing-key.toml");
        absent_key = joinpath(folder, "secret-place", "key.pem");
        write(path, """
            [Credentials]
            base_url = "$(KALSHI_DEMO_BASE_URL)"
            key_id = "test-key-id-0001"
            private_key_path = "$(absent_key)"
            """);
        configuration = load_server_configuration(path);
        @test haskey(configuration, "setup_error") == true
        @test occursin(absent_key, configuration["setup_error"]) == false
        @test occursin("test-key-id-0001", configuration["setup_error"]) == false
        @test occursin("private_key_path", configuration["setup_error"]) == true
        server = build_kalshi_server(configuration);
        (failed, text) = mcp_call(server, "get_connection");
        @test failed == true
        @test occursin("secret-place", text) == false

        # a host that is not a Kalshi host is refused, because the server signs each request
        path = joinpath(folder, "other-host.toml");
        write(path, """
            [Credentials]
            base_url = "https://example.com"
            key_id = "test-key-id-0001"
            private_key_path = "$(SIGNING_KEY)"
            """);
        configuration = load_server_configuration(path);
        @test occursin("not a Kalshi host", configuration["setup_error"]) == true
        @test haskey(configuration, "client") == false

        # a file for the demo exchange, in a table with another name
        path = joinpath(folder, "demo.toml");
        write(path, """
            [paper]
            base_url = "$(KALSHI_DEMO_BASE_URL)"
            key_id = "test-key-id-0001"
            private_key_path = "$(SIGNING_KEY)"
            """);
        @test haskey(load_server_configuration(path), "setup_error") == true
        configuration = load_server_configuration(path; section = "paper");
        @test haskey(configuration, "setup_error") == false
        @test configuration["exchange"] == "demo"
        @test configuration["client"].base_url == KALSHI_DEMO_BASE_URL
        @test KalshiMCP.hide_credentials("id test-key-id-0001", configuration) == "id <your Kalshi key id>"

        # the path of the credentials file: the environment variable, and conf/Configuration.toml otherwise
        root = joinpath(folder, "repo", "kalshi-mcp");
        withenv("KALSHI_CONFIGURATION" => nothing) do
            @test configuration_path(root) == joinpath(folder, "repo", "conf", "Configuration.toml")
        end
        withenv("KALSHI_CONFIGURATION" => path) do
            @test configuration_path(root) == path
        end
    end

    # ----------------------------------------------------------------- the program that a host starts
    @testset "server.jl speaks MCP on its standard output, and nothing else" begin
        # start the server as a host does, from another folder, with a credentials file that is not there
        script = joinpath(@__DIR__, "..", "kalshi-mcp", "server.jl");
        project = joinpath(@__DIR__, "..");
        absent = joinpath(mktempdir(), "absent.toml");
        input = """{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}
            {"jsonrpc":"2.0","method":"notifications/initialized"}
            {"jsonrpc":"2.0","id":2,"method":"tools/list"}
            {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_endpoints","arguments":{"search":"balance"}}}
            {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_balance","arguments":{}}}
            """;
        command = Cmd(`$(Base.julia_cmd()) --startup-file=no --project=$(project) $(script)`; dir = tempdir());
        command = addenv(command, "KALSHI_CONFIGURATION" => absent, "KALSHI_SECTION" => "");

        # Pkg.test() runs this file with a load path that holds the test environment only, and a child process
        # inherits it. A host starts the server with the load path of the user, so we take the two settings away -
        command = addenv(command, "JULIA_LOAD_PATH" => nothing, "JULIA_PROJECT" => nothing);
        output = IOBuffer();
        run(pipeline(command; stdin = IOBuffer(input), stdout = output, stderr = devnull));

        # one line for each request that has an id, and every line is a JSON-RPC message
        lines = split(strip(String(take!(output))), "\n");
        @test length(lines) == 4
        answers = [JSON.parse(line) for line ∈ lines];
        @test [answer["id"] for answer ∈ answers] == [1, 2, 3, 4]
        @test answers[1]["result"]["serverInfo"]["name"] == "kalshi"
        @test length(answers[2]["result"]["tools"]) == 26
        @test answers[3]["result"]["isError"] == false
        @test answers[4]["result"]["isError"] == true   # no credentials file: the tool says why
        @test occursin("there is no credentials file", answers[4]["result"]["content"][1]["text"]) == true
    end
end
