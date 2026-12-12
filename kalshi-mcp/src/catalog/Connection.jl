# =============================================================================
# Kalshi MCP server: the tool that tells which exchange the server is on
# =============================================================================
# The handler of get_connection, followed by _add_connection_tools!(...), which
# lists the tool's name, description, input schema, and handler.
# =============================================================================

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# get_connection: the host of the server, whether the exchange is open, and whether the exchange accepts the key -
function _get_connection(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, String[]);
    client = _client(configuration);

    # the host, from the credentials file -
    result = Dict{String,Any}();
    result["host"] = configuration["host"];
    result["exchange"] = configuration["exchange"];
    result["real_money"] = (configuration["exchange"] == "production");

    # is the exchange open? Any Kalshi key can read the status of the exchange -
    try
        df = KalshiSDK.api(client, KalshiSDK.MyKalshiGetExchangeStatusEndpointModel());
        result["exchange_status"] = _rows(df)[1];
    catch exception
        result["exchange_status_error"] = sprint(showerror, exception);
    end

    # does the exchange accept the key? A read of the balance needs a key that the exchange knows -
    try
        df = KalshiSDK.api(client, KalshiSDK.build(KalshiSDK.MyKalshiGetBalanceEndpointModel, (;)));
        result["key_accepted"] = true;
        result["balance"] = _rows(df)[1];
    catch exception
        result["key_accepted"] = false;
        result["key_error"] = sprint(showerror, exception);
    end
    return result;
end

# Add the connection tool to the list of tools -
function _add_connection_tools!(tools::Array{MyMCPToolModel,1})::Nothing

    none = Dict{String,Any}(); # the properties of a tool that takes no arguments
    push!(tools, build(MyMCPToolModel, (name = "get_connection",
        description = "Which exchange is this server connected to? Returns the host, whether the exchange is the demo " *
            "exchange (mock funds) or the production exchange (real money), whether the exchange is open, whether " *
            "the exchange accepts the API key, and the balance in dollars. Call this before the first order or " *
            "transfer of a conversation, and tell the user which exchange the order goes to.",
        inputschema = _input_schema(none, String[]), handler = _get_connection)));
    return nothing;
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
