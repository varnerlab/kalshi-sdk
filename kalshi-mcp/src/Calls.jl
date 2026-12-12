# =============================================================================
# Kalshi MCP server: how every tool calls Kalshi
# =============================================================================
# A tool that reads calls _read_table(...), which returns one block of the table
# of an endpoint. A tool that reads one endpoint and takes the fields of the
# endpoint as its arguments calls _endpoint_read(...), and gets its input schema
# from _endpoint_tool(...). A tool that writes calls _send_write(...), which
# tells a refusal of the exchange from a request whose outcome is unknown.
# =============================================================================

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# A handler for api(...) that returns the body of the response as it is, in place of a table -
function _body_handler(model::Type, response::String)::String

    return response;
end

# Call a read endpoint for one page, and return one block of its table. Without max_pages = 1, the SDK would
# download every page. When Kalshi has another page, the SDK keeps its cursor in the metadata of the table -
function _read_table(configuration::AbstractDict, model::KalshiSDK.AbstractKalshiEndpointModel, key::String,
    first_row::Int64)::Dict{String,Any}

    df = KalshiSDK.api(_client(configuration), model; max_pages = 1);
    cursor = DataFrames.metadata(df, "next_cursor", nothing);
    return _block(_rows(df), key, first_row; cursor = cursor);
end

# After a write fails: do we know that the exchange did not act on the request? We know it when the exchange
# answered with a refusal, a status from 400 to 499, and when the SDK refused the request before sending it. We
# do not know it when the connection failed or the exchange answered with a status of 500 or more: the request
# may have arrived -
function _is_outcome_unknown(exception)::Bool

    if (isa(exception, KalshiSDK.KalshiError) == true)
        return (exception.status >= 500);
    end
    if (isa(exception, ArgumentError) == true)
        return occursin("we could not reach the exchange", exception.msg);
    end
    return true; # any other failure happened after the request was sent
end

# The error of a write whose outcome is unknown. The message tells the language model not to send the request
# again before it has checked, and how to check -
function _outcome_unknown_error(exception, what::String, check::String)::ArgumentError

    reason = sprint(showerror, exception);
    return ArgumentError("OUTCOME UNKNOWN. The $(what) was sent, and no answer came back, so the exchange may or may " *
        "not have acted on it. Do not send it again before you check. $(check) The reason: $(reason)");
end

# Send the request of a write endpoint, and return the answer of the exchange as a dictionary. A write whose
# answer has no body returns acknowledged = true. A write that fails with an unknown outcome throws the error of
# _outcome_unknown_error(...) -
function _send_write(configuration::AbstractDict, model::KalshiSDK.AbstractKalshiEndpointModel, what::String,
    check::String)::Dict{String,Any}

    client = _client(configuration);
    body = "";
    try
        body = KalshiSDK.api(client, model; handler = _body_handler);
    catch exception
        if (_is_outcome_unknown(exception) == true)
            throw(_outcome_unknown_error(exception, what, check));
        end
        rethrow();
    end

    # the exchange accepted the request. An answer with no body, or with a body that is not a JSON object, is
    # still an acceptance -
    answer = Dict{String,Any}();
    if (isempty(strip(body)) == true)
        answer["acknowledged"] = true;
        return answer;
    end
    parsed = nothing;
    try
        parsed = JSON.parse(body);
    catch
        answer["acknowledged"] = true;
        answer["body"] = body;
        return answer;
    end
    if (isa(parsed, AbstractDict) == true)
        return Dict{String,Any}(parsed);
    end
    answer["response"] = parsed;
    return answer;
end

# Run a tool that reads one endpoint. The arguments of the tool are the fields of the endpoint, and first_row,
# the row where the block starts. An argument that the call leaves out takes its value from the defaults -
function _endpoint_read(arguments::AbstractDict, configuration::AbstractDict, endpoint::String, key::String;
    defaults::Dict{String,Any} = Dict{String,Any}())::Dict{String,Any}

    entry = _find_endpoint(configuration, endpoint);

    # first_row is an argument of the server. Every other argument is a field of the endpoint -
    first_row = _first_row_argument(arguments);
    fields = Dict{String,Any}();
    for (name, value) ∈ arguments
        if (name != "first_row")
            fields[name] = value;
        end
    end
    for (name, value) ∈ defaults
        if (_is_given(fields, name) == false)
            fields[name] = value;
        end
    end

    model = _endpoint_model(entry, fields);
    return _read_table(configuration, model, key, first_row);
end

# Build a tool that reads one endpoint. The input schema of the tool lists the fields of the endpoint, with the
# descriptions from the SDK, and first_row -
function _endpoint_tool(endpoints::AbstractDict, name::String, description::String, endpoint::String,
    handler::Function)::MyMCPToolModel

    (properties, required) = _endpoint_properties(endpoints[endpoint]);
    properties["first_row"] = _first_row_property();
    return build(MyMCPToolModel, (name = name, description = description,
        inputschema = _input_schema(properties, required), handler = handler));
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
