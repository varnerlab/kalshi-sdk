# =============================================================================
# Kalshi MCP server: the tools that read the account
# =============================================================================
# The handlers of the tools that read the balance, the positions, the orders,
# the fills, and the settlements, followed by _add_account_tools!(...), which
# lists each tool's name, description, input schema, and handler.
# =============================================================================

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# The balance on each exchange instance: one row for each subaccount and each instance, with the balance in dollars -
function _instance_balances(configuration::AbstractDict)::Array{Dict{String,Any},1}

    df = KalshiSDK.api(_client(configuration), KalshiSDK.MyKalshiGetSubaccountBalancesEndpointModel());
    return _rows(df);
end

# get_balance: the balance of the account, and the balance on each exchange instance -
function _get_balance(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    # the balance of the account. The arguments are the fields of the GetBalance endpoint -
    entry = _find_endpoint(configuration, "GetBalance");
    model = _endpoint_model(entry, arguments);
    rows = _rows(KalshiSDK.api(_client(configuration), model));
    result = Dict{String,Any}();
    result["balance"] = nothing;
    if (isempty(rows) == false)
        result["balance"] = rows[1];
    end

    # the balance on each exchange instance. An account that cannot read it still gets its balance -
    try
        result["by_instance"] = _instance_balances(configuration);
    catch exception
        result["by_instance_error"] = sprint(showerror, exception);
    end
    return result;
end

# get_positions: the positions of the account, one row for each market -
function _get_positions(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetPositions", "positions");
end

# get_orders: the orders of the account -
function _get_orders(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetOrders", "orders");
end

# get_order: one order, by its identifier -
function _get_order(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetOrder", "orders");
end

# get_fills: the fills of the account, one row for each trade of one of its orders -
function _get_fills(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetFills", "fills");
end

# get_settlements: the settlements of the account, one row for each market that resolved -
function _get_settlements(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetSettlements", "settlements");
end

# Add the account tools to the list of tools. The input schema of each tool comes from its endpoint -
function _add_account_tools!(tools::Array{MyMCPToolModel,1}, endpoints::AbstractDict)::Nothing

    (properties, required) = _endpoint_properties(endpoints["GetBalance"]);
    push!(tools, build(MyMCPToolModel, (name = "get_balance",
        description = "Read the balance of the account in dollars, and the balance on each exchange instance. Kalshi " *
            "runs its markets on several exchange instances, numbered from 0. A market trades on one instance, and " *
            "an order on that market needs funds on that instance. The by_instance rows show the balance of each " *
            "subaccount on each instance.",
        inputschema = _input_schema(properties, required), handler = _get_balance)));

    push!(tools, _endpoint_tool(endpoints, "get_positions",
        "Read the positions of the account: one row for each market, with position, the number of contracts held " *
        "(positive for YES, negative for NO), the exposure, the realized profit and loss, and the total traded, in " *
        "dollars, and the number of resting orders.", "GetPositions", _get_positions));

    push!(tools, _endpoint_tool(endpoints, "get_orders",
        "Read the orders of the account: one row for each order, with its identifier, market, side, status, price " *
        "in dollars, and its filled and remaining contracts. Filter by status: resting, canceled, or executed.",
        "GetOrders", _get_orders));

    push!(tools, _endpoint_tool(endpoints, "get_order",
        "Read one order by its identifier: its market, side, status, price in dollars, and its filled and remaining " *
        "contracts.", "GetOrder", _get_order));

    push!(tools, _endpoint_tool(endpoints, "get_fills",
        "Read the fills of the account: one row for each trade of one of its orders, with the order, the market, " *
        "buy or sell, yes or no, the YES and NO price in dollars, the number of contracts, and whether the order " *
        "took or made the trade.", "GetFills", _get_fills));

    push!(tools, _endpoint_tool(endpoints, "get_settlements",
        "Read the settlements of the account: one row for each market that resolved while the account held a " *
        "position in it. The columns are the fields that Kalshi sends, in the units of Kalshi: a field whose name " *
        "ends in _dollars is in dollars, and a cost or a revenue without that ending is in cents.",
        "GetSettlements", _get_settlements));

    return nothing;
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
