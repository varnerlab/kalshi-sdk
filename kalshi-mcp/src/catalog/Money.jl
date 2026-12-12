# =============================================================================
# Kalshi MCP server: the tools that move money between exchange instances
# =============================================================================
# Kalshi runs its markets on several exchange instances, numbered from 0. A
# market trades on one instance, and an order on that market needs funds on that
# instance. This file holds the handlers of transfer_between_instances and
# get_transfers, followed by _add_money_tools!(...), which lists each tool's
# name, description, input schema, and handler.
# =============================================================================

# Kalshi counts the amount of a transfer in hundredths of a cent: 10000 units are one dollar -
const TRANSFER_UNITS_PER_DOLLAR = 10000;

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# Turn an amount in dollars into the whole number of hundredths of a cent that Kalshi reads. An amount with more
# than four decimal places has no such number, and it is an error -
function _transfer_units(amount_dollars::Float64)::Int64

    if (amount_dollars > 1.0e12)
        throw(ArgumentError("the amount_dollars is too large"));
    end
    scaled = amount_dollars * TRANSFER_UNITS_PER_DOLLAR;
    units = round(Int64, scaled);
    if (abs(scaled - units) > 1.0e-6)
        throw(ArgumentError("the amount_dollars can have at most four decimal places, e.g., 10.25"));
    end
    if (units < 1)
        throw(ArgumentError("the amount_dollars must be at least 0.0001"));
    end
    return units;
end

# transfer_between_instances: move money of the Predictions account from one exchange instance to another -
function _transfer_between_instances(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["from_instance", "to_instance", "amount_dollars", "from_subaccount",
        "to_subaccount", "client_transfer_id"]);

    # read the arguments -
    from_instance = _integer_argument(arguments, "from_instance", 0, 100; required = true);
    to_instance = _integer_argument(arguments, "to_instance", 0, 100; required = true);
    amount_dollars = _number_argument(arguments, "amount_dollars"; required = true);
    from_subaccount = _integer_argument(arguments, "from_subaccount", 0, typemax(Int64));
    to_subaccount = _integer_argument(arguments, "to_subaccount", 0, typemax(Int64));
    client_transfer_id = _text_argument(arguments, "client_transfer_id");
    if (from_instance == to_instance)
        throw(ArgumentError("from_instance and to_instance are both $(from_instance). This tool moves money between " *
            "two different exchange instances."));
    end
    amount = _transfer_units(amount_dollars);

    # the transfer gets its identifier before it is sent, so the same transfer sent twice moves the money once -
    if (isnothing(client_transfer_id) == true)
        client_transfer_id = _new_identifier();
    end

    # build the transfer. Both ends are the Predictions account, which Kalshi names event_contract. The build
    # method of the SDK checks every value, so an error here means that nothing was sent -
    model = KalshiSDK.build(KalshiSDK.MyKalshiIntraExchangeInstanceTransferEndpointModel, (
        client_transfer_id = client_transfer_id, source = "event_contract", destination = "event_contract",
        amount = amount, source_exchange_shard = from_instance, destination_exchange_shard = to_instance,
        source_subaccount = from_subaccount, destination_subaccount = to_subaccount));

    # send the transfer -
    answer = _send_write(configuration, model, "transfer", "Call get_transfers, and look for the client_transfer_id " *
        "\"$(client_transfer_id)\". Call get_balance for the balance on each exchange instance. If you send the " *
        "transfer again, pass the same client_transfer_id, so that the money moves once.");

    # the answer of the exchange, and the balance on each instance after the transfer -
    result = Dict{String,Any}();
    result["sent"] = true;
    result["exchange"] = configuration["exchange"];
    result["client_transfer_id"] = client_transfer_id;
    result["amount_dollars"] = amount_dollars;
    result["from_instance"] = from_instance;
    result["to_instance"] = to_instance;
    result["response"] = answer;
    try
        result["balances"] = _instance_balances(configuration);
    catch exception
        result["balances_note"] = "The exchange accepted the transfer. The read of the balances that followed failed. " *
            "Call get_balance, and do not send the transfer again. The reason: $(sprint(showerror, exception))";
    end
    return result;
end

# get_transfers: the transfers between exchange instances that the account has made -
function _get_transfers(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetIntraExchangeInstanceTransfers", "transfers");
end

# Add the money tools to the list of tools -
function _add_money_tools!(tools::Array{MyMCPToolModel,1}, endpoints::AbstractDict)::Nothing

    properties = Dict{String,Any}();
    properties["from_instance"] = _property("integer", "The number of the exchange instance that the money leaves, e.g., 0.");
    properties["to_instance"] = _property("integer", "The number of the exchange instance that the money goes to, e.g., 3. " *
        "The exchange_index of a market is the instance that the market trades on.");
    properties["amount_dollars"] = _property("number", "The amount to move, in dollars, e.g., 10 or 10.25.");
    properties["from_subaccount"] = _property("integer", "The subaccount that the money leaves. 0 is the primary account. " *
        "Leave it out for an account with no subaccounts.");
    properties["to_subaccount"] = _property("integer", "The subaccount that the money goes to. 0 is the primary account. " *
        "Leave it out for an account with no subaccounts.");
    properties["client_transfer_id"] = _property("string", "Your own identifier for the transfer, a UUID. Leave it out, " *
        "and the server makes one. Pass the client_transfer_id of an earlier call only to send that same transfer " *
        "again after an unknown outcome.");
    push!(tools, build(MyMCPToolModel, (name = "transfer_between_instances",
        description = "Move money of the account from one exchange instance to another. THIS MOVES MONEY. Call it " *
            "only after the user asks for this transfer, and say the amount and the two instances first. An order " *
            "that fails with insufficient_shard_balance needs funds on the instance of its market: tell the user, and " *
            "let the user decide whether to move money. Returns the answer of the exchange and the balance on each " *
            "instance after the transfer.",
        inputschema = _input_schema(properties, ["from_instance", "to_instance", "amount_dollars"]),
        handler = _transfer_between_instances)));

    push!(tools, _endpoint_tool(endpoints, "get_transfers",
        "Read the transfers between exchange instances that the account has made, one row for each transfer. The " *
        "columns are the fields that Kalshi sends. Kalshi counts the amount of a transfer in hundredths of a cent: " *
        "10000 is one dollar.",
        "GetIntraExchangeInstanceTransfers", _get_transfers));

    return nothing;
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
