# =============================================================================
# Kalshi MCP server: the tools that reach every endpoint, and the download tool
# =============================================================================
# The handlers of list_endpoints, describe_endpoint, read_endpoint,
# write_endpoint, and download_data, followed by _add_general_tools!(...), which
# lists each tool's name, description, input schema, and handler.
# =============================================================================

# the six endpoints whose JSON body is the payload field, with a note on the body and an example of it. The
# describe_endpoint tool adds the note and the example to its result -
const PAYLOAD_NOTES = Dict{String,Any}(
    "CreateOrder" => Dict{String,Any}(
        "note" => "The payload is the order as Kalshi reads it. The side is \"bid\" to buy YES or to sell NO, and \"ask\" " *
            "to sell YES or to buy NO. The price is the YES price in dollars, as text with four decimal places, and the " *
            "count is text with two decimal places. The submit_order tool builds this payload from buy or sell, yes or no, " *
            "and a price in dollars.",
        "example" => Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid", "count" => "1.00",
            "price" => "0.4200", "time_in_force" => "good_till_canceled", "self_trade_prevention_type" => "taker_at_cross")),
    "CreateOrderWithExitTrigger" => Dict{String,Any}(
        "note" => "The payload is the order of CreateOrder, with an exit_trigger object that holds take_profit_price, " *
            "stop_loss_price, or both, each a YES price in dollars as text. The submit_order tool builds this payload.",
        "example" => Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid", "count" => "1.00",
            "price" => "0.4200", "time_in_force" => "good_till_canceled", "self_trade_prevention_type" => "taker_at_cross",
            "exit_trigger" => Dict{String,Any}("take_profit_price" => "0.8000", "stop_loss_price" => "0.0200"))),
    "BatchCreateOrders" => Dict{String,Any}(
        "note" => "The payload holds a list named orders. Each entry of the list is the payload of CreateOrder.",
        "example" => Dict{String,Any}("orders" => [Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
            "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
            "self_trade_prevention_type" => "taker_at_cross")])),
    "BatchCancelOrders" => Dict{String,Any}(
        "note" => "The payload holds a list named orders. Each entry of the list names one order by its order_id.",
        "example" => Dict{String,Any}("orders" => [Dict{String,Any}("order_id" => "the-order-id")])),
    "AmendOrder" => Dict{String,Any}(
        "note" => "The payload holds the ticker, the side (\"bid\" or \"ask\", as the order was placed), the new YES price " *
            "in dollars as text, and the new count as text. The amend_order tool builds this payload.",
        "example" => Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid", "price" => "0.4000",
            "count" => "1.00")),
    "DecreaseOrder" => Dict{String,Any}(
        "note" => "The payload holds exactly one of reduce_by, the contracts to take off the order, and reduce_to, the " *
            "contracts to leave on the order, as text with two decimal places. The decrease_order tool builds this payload.",
        "example" => Dict{String,Any}("reduce_by" => "1.00")));

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# list_endpoints: the endpoints of the SDK, with an optional filter -
function _list_endpoints(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["area", "search", "writes", "first_row"]);
    area = _text_argument(arguments, "area");
    search = _text_argument(arguments, "search");
    writes = _boolean_argument(arguments, "writes");
    first_row = _first_row_argument(arguments);

    # one row for each endpoint that passes the filter, sorted by name -
    endpoints = configuration["endpoints"];
    rows = Array{Dict{String,Any},1}();
    for name ∈ sort(collect(keys(endpoints)))
        entry = endpoints[name];
        if (isnothing(area) == false && entry["area"] != lowercase(area))
            continue;
        end
        if (isnothing(writes) == false && entry["writes"] != writes)
            continue;
        end
        if (isnothing(search) == false)
            text = lowercase("$(entry["name"]) $(entry["path"]) $(entry["summary"])");
            if (occursin(lowercase(search), text) == false)
                continue;
            end
        end
        push!(rows, _endpoint_row(entry));
    end
    return _block(rows, "endpoints", first_row);
end

# describe_endpoint: one endpoint, with each of its arguments -
function _describe_endpoint(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["endpoint"]);
    entry = _find_endpoint(configuration, _text_argument(arguments, "endpoint"; required = true));

    # the endpoint, and the tool that calls it -
    result = _endpoint_row(entry);
    if (entry["writes"] == true)
        result["call_with"] = "write_endpoint";
    else
        result["call_with"] = "read_endpoint";
    end

    # each argument: its name, its JSON type, whether it is required, and what it means -
    described = Array{Dict{String,Any},1}();
    for field ∈ entry["fields"]
        argument = copy(field["schema"]);
        argument["name"] = field["name"];
        argument["required"] = field["required"];
        argument["description"] = field["description"];
        push!(described, argument);
    end
    result["arguments"] = described;

    # the endpoints whose body is the payload field get a note on the body and an example of it -
    if (haskey(PAYLOAD_NOTES, entry["name"]) == true)
        result["payload_note"] = PAYLOAD_NOTES[entry["name"]]["note"];
        result["payload_example"] = PAYLOAD_NOTES[entry["name"]]["example"];
    end
    return result;
end

# read_endpoint: call any endpoint that reads, and return one block of its table or its JSON -
function _read_endpoint(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["endpoint", "arguments", "first_row", "format"]);
    entry = _find_endpoint(configuration, _text_argument(arguments, "endpoint"; required = true));
    first_row = _first_row_argument(arguments);
    format = _choice_argument(arguments, "format", ["table", "json"]; default = "table");

    # this tool never writes -
    if (entry["writes"] == true)
        throw(ArgumentError("the endpoint $(entry["name"]) writes: it sends a $(entry["method"]) request. " *
            "Use write_endpoint for it, and only after the user asks for it."));
    end
    model = _endpoint_model(entry, _object_argument(arguments, "arguments"));

    # the table of the endpoint, in blocks -
    if (format == "table")
        result = _read_table(configuration, model, "rows", first_row);
        result["endpoint"] = entry["name"];
        return result;
    end

    # the JSON of the endpoint, as Kalshi sent it. JSON has no rows to cut at, so a long answer is an error -
    body = KalshiSDK.api(_client(configuration), model; handler = _body_handler, max_pages = 1);
    if (length(body) > MAX_RESULT_CHARACTERS)
        throw(ArgumentError("the JSON of this result has $(length(body)) characters, more than the " *
            "$(MAX_RESULT_CHARACTERS) that this tool returns. Narrow the arguments, ask for format = \"table\", which " *
            "comes in blocks, or use download_data."));
    end
    result = Dict{String,Any}();
    result["endpoint"] = entry["name"];
    result["response"] = Dict{String,Any}();
    if (isempty(strip(body)) == false)
        result["response"] = JSON.parse(body);
    end
    return result;
end

# write_endpoint: call any endpoint that writes, and return the answer of the exchange -
function _write_endpoint(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["endpoint", "arguments"]);
    entry = _find_endpoint(configuration, _text_argument(arguments, "endpoint"; required = true));

    # this tool only writes -
    if (entry["writes"] == false)
        throw(ArgumentError("the endpoint $(entry["name"]) reads. Use read_endpoint for it."));
    end
    model = _endpoint_model(entry, _object_argument(arguments, "arguments"));
    _client(configuration); # report a credentials file that could not be read before anything else happens

    # GenerateApiKey returns a new private key, once. The key must never go into a message, so the server saves
    # it to a file. We make the empty file before the request, so that a folder that cannot be written to stops
    # the call before a key exists -
    key_path = nothing;
    if (entry["name"] == "GenerateApiKey")
        key_path = _new_file_path(configuration["keys"], "kalshi-generated-key", "pem");
        touch(key_path);
        chmod(key_path, 0o600); # only the user can read the file
    end

    # send the request -
    answer = Dict{String,Any}();
    try
        answer = _send_write(configuration, model, "$(entry["method"]) request of $(entry["name"])",
            "Read the state that this endpoint changes with read_endpoint.");
    catch
        if (isnothing(key_path) == false)
            rm(key_path; force = true); # no key came back, so the empty file goes
        end
        rethrow();
    end

    # save the private key, and put the path of its file in its place -
    if (isnothing(key_path) == false)
        private_key = get(answer, "private_key", nothing);
        if (isa(private_key, AbstractString) == true)
            write(key_path, private_key);
            answer["private_key"] = "saved to the file $(key_path), which only you can read. It is not shown here.";
        else
            rm(key_path; force = true);
        end
    end

    result = Dict{String,Any}();
    result["endpoint"] = entry["name"];
    result["method"] = entry["method"];
    result["sent"] = true;
    result["response"] = answer;
    return result;
end

# download_data: call any endpoint that reads, follow its pages, and save the whole table to a CSV file -
function _download_data(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["endpoint", "arguments", "max_pages", "filename"]);
    entry = _find_endpoint(configuration, _text_argument(arguments, "endpoint"; required = true));
    max_pages = _integer_argument(arguments, "max_pages", 1, 10000; default = 100);
    filename = _text_argument(arguments, "filename"; default = lowercase(entry["name"]));

    # this tool never writes to the exchange -
    if (entry["writes"] == true)
        throw(ArgumentError("the endpoint $(entry["name"]) writes, and download_data only reads."));
    end
    model = _endpoint_model(entry, _object_argument(arguments, "arguments"));

    # read the pages, and save the table -
    df = KalshiSDK.api(_client(configuration), model; max_pages = max_pages);
    path = _new_file_path(configuration["downloads"], filename, "csv");
    _write_csv(path, df);

    # the file, and a short look at the table -
    result = Dict{String,Any}();
    result["endpoint"] = entry["name"];
    result["file"] = path;
    result["rows"] = DataFrames.nrow(df);
    result["columns"] = names(df);
    result["preview"] = _block(_rows(first(df, 5)), "rows", 1)["rows"];
    result["complete"] = true;

    # a download that max_pages stopped is not the whole table -
    cursor = DataFrames.metadata(df, "next_cursor", nothing);
    if (isnothing(cursor) == false)
        result["complete"] = false;
        result["next_cursor"] = cursor;
        result["advice"] = "The download stopped after $(max_pages) pages, and Kalshi has more. To get the rest, call " *
            "download_data again with cursor = \"$(cursor)\" in the arguments, or with a larger max_pages.";
    end
    return result;
end

# Add the general tools to the list of tools -
function _add_general_tools!(tools::Array{MyMCPToolModel,1})::Nothing

    properties = Dict{String,Any}();
    properties["area"] = _property("string", "Keep the endpoints of one area.",
        allowed = ["exchange", "market", "event", "historical", "livedata", "portfolio", "trading", "communications",
            "marketcreation", "account", "fcm"]);
    properties["search"] = _property("string", "Keep the endpoints whose name, path, or summary holds this text, e.g., candlestick.");
    properties["writes"] = _property("boolean", "true keeps the endpoints that write, and false keeps the endpoints that read.");
    properties["first_row"] = _first_row_property();
    push!(tools, build(MyMCPToolModel, (name = "list_endpoints",
        description = "List the Kalshi endpoints that this server can call: the name, HTTP method, path, and area of " *
            "each, whether it writes, whether it returns pages, and what it does. Every endpoint of the Kalshi API " *
            "is on the list. Call an endpoint that reads with read_endpoint, and one that writes with write_endpoint.",
        inputschema = _input_schema(properties, String[]), handler = _list_endpoints)));

    properties = Dict{String,Any}();
    properties["endpoint"] = _property("string", "The name of the endpoint, from list_endpoints, e.g., GetMarkets.");
    push!(tools, build(MyMCPToolModel, (name = "describe_endpoint",
        description = "Describe one Kalshi endpoint: what it does, and the name, type, and meaning of each of its " *
            "arguments, with which ones are required. Call this before read_endpoint or write_endpoint. The values " *
            "of an endpoint are in the units of Kalshi, which the description of each argument names.",
        inputschema = _input_schema(properties, ["endpoint"]), handler = _describe_endpoint)));

    properties = Dict{String,Any}();
    properties["endpoint"] = _property("string", "The name of an endpoint that reads, from list_endpoints, e.g., GetMarkets.");
    properties["arguments"] = _property("object", "The arguments of the endpoint, as describe_endpoint lists them, e.g., " *
        "{\"status\": \"open\", \"limit\": 100}.");
    properties["first_row"] = _first_row_property();
    properties["format"] = _property("string", "table, the default, returns the rows of the main table of the answer. " *
        "json returns the whole answer as Kalshi sent it, which can hold fields that the table leaves out.",
        allowed = ["table", "json"]);
    push!(tools, build(MyMCPToolModel, (name = "read_endpoint",
        description = "Call any Kalshi endpoint that reads, and return its rows. The tool reads one page. When the " *
            "result holds next_cursor, pass it as cursor in the arguments for the next page. This tool never writes: " *
            "it refuses an endpoint that changes something at the exchange.",
        inputschema = _input_schema(properties, ["endpoint"]), handler = _read_endpoint)));

    properties = Dict{String,Any}();
    properties["endpoint"] = _property("string", "The name of an endpoint that writes, from list_endpoints, e.g., CancelAllOrders.");
    properties["arguments"] = _property("object", "The arguments of the endpoint, as describe_endpoint lists them.");
    push!(tools, build(MyMCPToolModel, (name = "write_endpoint",
        description = "Call any Kalshi endpoint that writes: it changes something at the exchange, e.g., it places or " *
            "cancels orders, moves money, or changes API keys. Call this only after the user asks for exactly this " *
            "change, and tell the user the endpoint and the arguments first. To submit, cancel, amend, or decrease one " *
            "order, or to move money between exchange instances, use the tool for it in place of this one. A private " *
            "key that GenerateApiKey returns is saved to a file and is not shown.",
        inputschema = _input_schema(properties, ["endpoint"]), handler = _write_endpoint)));

    properties = Dict{String,Any}();
    properties["endpoint"] = _property("string", "The name of an endpoint that reads, from list_endpoints, e.g., GetTrades.");
    properties["arguments"] = _property("object", "The arguments of the endpoint, as describe_endpoint lists them. Set " *
        "limit to the largest value that the endpoint allows, so the download takes fewer requests.");
    properties["max_pages"] = _property("integer", "The most pages to read, from 1 to 10000. The default is 100.");
    properties["filename"] = _property("string", "The start of the name of the file, from letters, digits, hyphens, and " *
        "underscores. The server adds the time and .csv. The default is the name of the endpoint.");
    push!(tools, build(MyMCPToolModel, (name = "download_data",
        description = "Download the whole table of any Kalshi endpoint that reads, and save it to a CSV file on this " *
            "computer. The tool follows the pages of the endpoint. It returns the path of the file, the number of rows, " *
            "the column names, and the first 5 rows. Use this for a long history, e.g., every trade of a market.",
        inputschema = _input_schema(properties, ["endpoint"]), handler = _download_data)));

    return nothing;
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
