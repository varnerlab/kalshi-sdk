# =============================================================================
# Kalshi MCP server: the tools that submit, cancel, amend, and decrease an order
# =============================================================================
# The handlers of submit_order, cancel_order, amend_order, and decrease_order,
# followed by _add_orders_tools!(...), which lists each tool's name,
# description, input schema, and handler.
#
# Each tool works in the same four steps:
#
#   1. check the arguments, and build the order with the SDK. An error in this
#      step means that nothing was sent,
#   2. send the request with the verb of the SDK: submit(...), cancel(...),
#      amend(...), or decrease(...),
#   3. keep the receipt, the few fields of the order that the answer of the
#      exchange holds, and
#   4. read the order back from the exchange, so the result holds the whole
#      order with its status.
#
# The result tells the receipt from the order that was read back. When the
# exchange accepted the request and the read of step 4 fails, the result still
# says that the request was sent, so the language model does not send it again.
# =============================================================================

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# The receipt of a write: the fields of the order that the answer of the exchange holds. The answer to a new
# order holds the order id and the counts, and no status or price, so we leave out each field that is missing -
function _receipt(order::KalshiSDK.Order)::Dict{String,Any}

    receipt = Dict{String,Any}();
    for name ∈ fieldnames(KalshiSDK.Order)
        value = getfield(order, name);
        if (ismissing(value) == false)
            receipt[string(name)] = _json_value(value);
        end
    end
    return receipt;
end

# Read an order back from the exchange after a write, and add it to the result under the key order. The result
# also gets verified, which is true when the read shows what the write asked for, and a note when it does not.
# The exchange can take a moment to show a write: a read straight after a new order can answer 404 not_found, and
# a read straight after a cancel can still show the order as resting. In both cases we read again, up to three
# reads in all -
function _add_readback!(result::Dict{String,Any}, configuration::AbstractDict, order_id::String;
    after_cancel::Bool = false)::Nothing

    result["order"] = nothing;
    result["verified"] = false;

    # an answer that named no order cannot be read back -
    if (isempty(order_id) == true)
        result["note"] = "The exchange accepted the request, and its answer named no order, so the server could not " *
            "read the order back. Check with get_orders. Do not send the request again.";
        return nothing;
    end

    # how many reads at most, and the wait between two reads. The exchange can take a moment to show a new order
    # (the read answers 404 not_found) or a cancel (the order still reads as resting), so the server reads again -
    attempts = 3;
    wait_seconds = get(configuration, "readback_wait", 0.5);

    client = _client(configuration);
    model = KalshiSDK.build(KalshiSDK.MyKalshiGetOrderEndpointModel, (order_id = order_id,));
    order = nothing;
    for attempt ∈ 1:attempts

        # read the order. A read that fails leaves the order unverified, and the write still happened -
        try
            rows = _rows(KalshiSDK.api(client, model));
            if (isempty(rows) == false)
                order = rows[1];
            end
        catch exception

            # the exchange does not show the order yet: wait, and read again -
            if (isa(exception, KalshiSDK.KalshiError) == true && exception.status == 404 && attempt < attempts)
                sleep(wait_seconds);
                continue;
            end
            result["note"] = "The exchange accepted the request. The read of the order that followed failed, so the " *
                "result of the request is not verified. Check with get_order, and do not send the request again. " *
                "The reason: $(sprint(showerror, exception))";
            return nothing;
        end

        # after a cancel, read again while the order still shows as resting -
        if (after_cancel == false || isnothing(order) == true || get(order, "status", nothing) != "resting")
            break;
        end
        if (attempt < attempts)
            sleep(wait_seconds);
        end
    end

    if (isnothing(order) == true)
        result["note"] = "The exchange accepted the request, and the read of the order that followed returned no " *
            "order. Check with get_order, and do not send the request again.";
        return nothing;
    end
    result["order"] = order;

    # what the read shows -
    if (after_cancel == false)
        result["verified"] = true;
        return nothing;
    end
    status = get(order, "status", nothing);
    if (status == "canceled")
        result["verified"] = true;
    elseif (status == "resting")
        result["note"] = "The exchange accepted the cancel, and the order still reads as resting. The exchange can " *
            "take a few seconds to show a cancel. Call get_order to read the order again.";
    else
        result["note"] = "The exchange accepted the cancel, and the order reads as $(status).";
    end
    return nothing;
end

# Format an optional price of an exit trigger as Kalshi reads it: dollars as text with four decimal places -
function _trigger_price(arguments::AbstractDict, name::String)::Union{Nothing,String}

    price = _number_argument(arguments, name);
    if (isnothing(price) == true)
        return nothing;
    end
    if (price >= 1.0)
        throw(ArgumentError("the $(name) must be a price in dollars between 0 and 1"));
    end
    return KalshiSDK._fixed_point_dollars(price);
end

# submit_order: place one limit order or one market order -
function _submit_order(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["ticker", "action", "side", "count", "price", "order_type", "time_in_force",
        "post_only", "reduce_only", "client_order_id", "subaccount", "take_profit_price", "stop_loss_price"]);

    # read the arguments -
    ticker = _text_argument(arguments, "ticker"; required = true);
    action = _choice_argument(arguments, "action", ["buy", "sell"]; required = true);
    side = _choice_argument(arguments, "side", ["yes", "no"]; required = true);
    count = _number_argument(arguments, "count"; required = true);
    price = _number_argument(arguments, "price"; required = true);
    order_type = _choice_argument(arguments, "order_type", ["limit", "market"]; default = "limit");
    time_in_force = _text_argument(arguments, "time_in_force");
    post_only = _boolean_argument(arguments, "post_only");
    reduce_only = _boolean_argument(arguments, "reduce_only");
    client_order_id = _text_argument(arguments, "client_order_id");
    subaccount = _integer_argument(arguments, "subaccount", 0, typemax(Int64));
    take_profit_price = _trigger_price(arguments, "take_profit_price");
    stop_loss_price = _trigger_price(arguments, "stop_loss_price");

    # the order gets its identifier before it is sent, so the same order sent twice is one order at the exchange -
    if (isnothing(client_order_id) == true)
        client_order_id = _new_identifier();
    end

    # the data of the order: the required fields, and each optional field that the call gave -
    keys_given = Symbol[:ticker, :action, :side, :count, :price, :client_order_id];
    values_given = Any[ticker, action, side, count, price, client_order_id];
    if (isnothing(time_in_force) == false)
        push!(keys_given, :time_in_force);
        push!(values_given, time_in_force);
    end
    if (isnothing(reduce_only) == false)
        push!(keys_given, :reduce_only);
        push!(values_given, reduce_only);
    end
    if (isnothing(post_only) == false)
        if (order_type == "market")
            throw(ArgumentError("a market order cannot be post_only: it never rests on the book. Leave out post_only, " *
                "or send a limit order."));
        end
        push!(keys_given, :post_only);
        push!(values_given, post_only);
    end
    data = NamedTuple{Tuple(keys_given)}(Tuple(values_given));

    # build the order. The build method of the SDK checks every value, so an error here means that nothing was sent -
    order = nothing;
    if (order_type == "market")
        order = KalshiSDK.build(KalshiSDK.MyKalshiMarketOrderModel, data);
    else
        order = KalshiSDK.build(KalshiSDK.MyKalshiLimitOrderModel, data);
    end

    # the exit trigger: a take-profit price, a stop-loss price, or both -
    exit_trigger = nothing;
    if (isnothing(take_profit_price) == false || isnothing(stop_loss_price) == false)
        exit_trigger = Dict{String,Any}();
        if (isnothing(take_profit_price) == false)
            exit_trigger["take_profit_price"] = take_profit_price;
        end
        if (isnothing(stop_loss_price) == false)
            exit_trigger["stop_loss_price"] = stop_loss_price;
        end
    end

    # send the order -
    client = _client(configuration);
    placed = nothing;
    try
        placed = KalshiSDK.submit(client, order; subaccount = subaccount, exit_trigger = exit_trigger);
    catch exception
        if (_is_outcome_unknown(exception) == true)
            throw(_outcome_unknown_error(exception, "order", "Call get_orders with ticker = \"$(ticker)\", and look for " *
                "the client_order_id \"$(client_order_id)\". If you send the order again, pass the same " *
                "client_order_id, so that the exchange takes the order once."));
        end
        rethrow();
    end

    # the receipt, and the order as the exchange now shows it -
    result = Dict{String,Any}();
    result["sent"] = true;
    result["exchange"] = configuration["exchange"];
    result["client_order_id"] = client_order_id;
    result["receipt"] = _receipt(placed);
    _add_readback!(result, configuration, placed.order_id);
    return result;
end

# cancel_order: cancel one resting order -
function _cancel_order(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["order_id", "ticker", "subaccount"]);
    order_id = _text_argument(arguments, "order_id"; required = true);
    ticker = _text_argument(arguments, "ticker");
    subaccount = _integer_argument(arguments, "subaccount", 0, typemax(Int64));

    # send the cancel -
    client = _client(configuration);
    canceled = nothing;
    try
        canceled = KalshiSDK.cancel(client, order_id; market_ticker = ticker, subaccount = subaccount);
    catch exception
        if (_is_outcome_unknown(exception) == true)
            throw(_outcome_unknown_error(exception, "cancel", "Call get_order with order_id = \"$(order_id)\", and " *
                "read its status."));
        end
        rethrow();
    end

    # the receipt, and the order as the exchange now shows it -
    result = Dict{String,Any}();
    result["sent"] = true;
    result["exchange"] = configuration["exchange"];
    result["receipt"] = _receipt(canceled);
    _add_readback!(result, configuration, order_id; after_cancel = true);
    return result;
end

# amend_order: change the price and the size of one resting order -
function _amend_order(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["order_id", "ticker", "action", "side", "price", "count", "subaccount"]);
    order_id = _text_argument(arguments, "order_id"; required = true);
    ticker = _text_argument(arguments, "ticker"; required = true);
    action = _choice_argument(arguments, "action", ["buy", "sell"]; required = true);
    side = _choice_argument(arguments, "side", ["yes", "no"]; required = true);
    price = _number_argument(arguments, "price"; required = true);
    count = _number_argument(arguments, "count"; required = true);
    subaccount = _integer_argument(arguments, "subaccount", 0, typemax(Int64));

    # send the amend. The SDK checks the price and the count before it sends anything -
    client = _client(configuration);
    amended = nothing;
    try
        amended = KalshiSDK.amend(client, order_id; ticker = ticker, action = action, side = side, price = price,
            count = count, subaccount = subaccount);
    catch exception
        if (_is_outcome_unknown(exception) == true)
            throw(_outcome_unknown_error(exception, "amend", "Call get_order with order_id = \"$(order_id)\", and " *
                "read its price and its remaining count."));
        end
        rethrow();
    end

    # the receipt, and the order as the exchange now shows it. An answer that names an order names the amended one -
    result = Dict{String,Any}();
    result["sent"] = true;
    result["exchange"] = configuration["exchange"];
    result["receipt"] = _receipt(amended);
    read_id = order_id;
    if (isempty(amended.order_id) == false)
        read_id = amended.order_id;
    end
    _add_readback!(result, configuration, read_id);
    return result;
end

# decrease_order: reduce the remaining size of one resting order -
function _decrease_order(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    _check_argument_names(arguments, ["order_id", "reduce_by", "reduce_to", "ticker", "subaccount"]);
    order_id = _text_argument(arguments, "order_id"; required = true);
    reduce_by = _number_argument(arguments, "reduce_by");
    reduce_to = _number_argument(arguments, "reduce_to");
    ticker = _text_argument(arguments, "ticker");
    subaccount = _integer_argument(arguments, "subaccount", 0, typemax(Int64));

    # send the decrease. The SDK refuses a call with both or neither of reduce_by and reduce_to before it sends anything -
    client = _client(configuration);
    decreased = nothing;
    try
        decreased = KalshiSDK.decrease(client, order_id; reduce_by = reduce_by, reduce_to = reduce_to,
            market_ticker = ticker, subaccount = subaccount);
    catch exception
        if (_is_outcome_unknown(exception) == true)
            throw(_outcome_unknown_error(exception, "decrease", "Call get_order with order_id = \"$(order_id)\", and " *
                "read its remaining count. A decrease by reduce_by that is sent twice takes the contracts off twice."));
        end
        rethrow();
    end

    # the receipt, and the order as the exchange now shows it -
    result = Dict{String,Any}();
    result["sent"] = true;
    result["exchange"] = configuration["exchange"];
    result["receipt"] = _receipt(decreased);
    _add_readback!(result, configuration, order_id);
    return result;
end

# Add the order tools to the list of tools -
function _add_orders_tools!(tools::Array{MyMCPToolModel,1})::Nothing

    subaccount = "The subaccount of the order, when the account has more than one. 0 is the primary account.";

    properties = Dict{String,Any}();
    properties["ticker"] = _property("string", "The ticker of the market, e.g., KXBTCD-26DEC31-T100000.");
    properties["action"] = _property("string", "buy or sell.", allowed = ["buy", "sell"]);
    properties["side"] = _property("string", "Which contract of the market: yes or no.", allowed = ["yes", "no"]);
    properties["count"] = _property("number", "The number of contracts, e.g., 10. Hundredths of a contract are allowed.");
    properties["price"] = _property("number", "The price in dollars for one contract of the side you named, greater " *
        "than 0 and less than 1, e.g., 0.42. For a limit order, the limit price. For a market order, the worst price " *
        "you accept.");
    properties["order_type"] = _property("string", "limit, the default, rests on the book until it fills or is canceled. " *
        "market fills against the book now, up to the price, and never rests.", allowed = ["limit", "market"]);
    properties["time_in_force"] = _property("string", "How long the order lives. A limit order takes " *
        "good_till_canceled (the default), immediate_or_cancel, or fill_or_kill. A market order takes " *
        "immediate_or_cancel (the default) or fill_or_kill.",
        allowed = ["good_till_canceled", "immediate_or_cancel", "fill_or_kill"]);
    properties["post_only"] = _property("boolean", "true refuses a limit order that would fill at once, so the order " *
        "only adds to the book.");
    properties["reduce_only"] = _property("boolean", "true lets the order only reduce a position you hold.");
    properties["client_order_id"] = _property("string", "Your own identifier for the order. Leave it out, and the " *
        "server makes one. Pass the client_order_id of an earlier call only to send that same order again after " *
        "an unknown outcome.");
    properties["subaccount"] = _property("integer", subaccount);
    properties["take_profit_price"] = _property("number", "Attach a take-profit: the YES price in dollars at which " *
        "the position is closed for a gain.");
    properties["stop_loss_price"] = _property("number", "Attach a stop-loss: the YES price in dollars at which the " *
        "position is closed for a loss.");
    push!(tools, build(MyMCPToolModel, (name = "submit_order",
        description = "Place one order on a Kalshi market. THIS SPENDS MONEY on the production exchange. Call it only " *
            "after the user asks for this order, and say the market, buy or sell, yes or no, the count, and the price " *
            "first. A YES contract pays 1 dollar when the market resolves yes, and a NO contract pays 1 dollar when " *
            "it resolves no. The order needs funds on the exchange instance of its market. Returns the receipt of " *
            "the exchange and the order as the exchange shows it after the request.",
        inputschema = _input_schema(properties, ["ticker", "action", "side", "count", "price"]), handler = _submit_order)));

    properties = Dict{String,Any}();
    properties["order_id"] = _property("string", "The identifier that the exchange gave the order, from submit_order or get_orders.");
    properties["ticker"] = _property("string", "The market of the order. Optional: the exchange finds the order faster with it.");
    properties["subaccount"] = _property("integer", subaccount);
    push!(tools, build(MyMCPToolModel, (name = "cancel_order",
        description = "Cancel one resting order. Call it only after the user asks for it. Returns the receipt of the " *
            "exchange and the order as the exchange shows it after the cancel. To cancel every order, call " *
            "write_endpoint with CancelAllOrders, and only when the user asks for exactly that.",
        inputschema = _input_schema(properties, ["order_id"]), handler = _cancel_order)));

    properties = Dict{String,Any}();
    properties["order_id"] = _property("string", "The identifier that the exchange gave the order.");
    properties["ticker"] = _property("string", "The market of the order.");
    properties["action"] = _property("string", "buy or sell, as the order was placed.", allowed = ["buy", "sell"]);
    properties["side"] = _property("string", "yes or no, as the order was placed.", allowed = ["yes", "no"]);
    properties["price"] = _property("number", "The new price in dollars for one contract of the side you named, " *
        "greater than 0 and less than 1.");
    properties["count"] = _property("number", "The new number of contracts.");
    properties["subaccount"] = _property("integer", subaccount);
    push!(tools, build(MyMCPToolModel, (name = "amend_order",
        description = "Change the price and the size of one resting order. Call it only after the user asks for it. " *
            "Both the new price and the new count are required. An amend that raises the size or improves the price " *
            "loses the order's place in the queue. To only lower the size, use decrease_order, which keeps the place.",
        inputschema = _input_schema(properties, ["order_id", "ticker", "action", "side", "price", "count"]),
        handler = _amend_order)));

    properties = Dict{String,Any}();
    properties["order_id"] = _property("string", "The identifier that the exchange gave the order.");
    properties["reduce_by"] = _property("number", "The number of contracts to take off the order. Give this or reduce_to, not both.");
    properties["reduce_to"] = _property("number", "The number of contracts to leave on the order. Give this or reduce_by, not both.");
    properties["ticker"] = _property("string", "The market of the order. Optional: the exchange finds the order faster with it.");
    properties["subaccount"] = _property("integer", subaccount);
    push!(tools, build(MyMCPToolModel, (name = "decrease_order",
        description = "Reduce the remaining size of one resting order, and keep its place in the queue. Call it only " *
            "after the user asks for it. Give exactly one of reduce_by and reduce_to. To remove the whole order, use " *
            "cancel_order.",
        inputschema = _input_schema(properties, ["order_id"]), handler = _decrease_order)));

    return nothing;
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
