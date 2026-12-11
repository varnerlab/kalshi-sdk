# =============================================================================
# KalshiSDK | the build(...) methods for the models, and the url(...) methods
# =============================================================================
# Every model is made with a build(...) method:
#
#     model = build(MyKalshiGetMarketEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",));
#
# The build method makes an empty model, fills in its fields from the
# NamedTuple, and checks every value. The checks of an endpoint model are in its
# _assert_endpoint method, and the checks of an order model are in its
# _assert_order method. Both are in the private section of this file.
#
# Each endpoint model also has a url(...) method, which returns the complete URL
# of the request: the host of the client, the API path, and the query string.
# The url method runs the checks of the model again, because a field of a model
# can be changed after the model was built.
#
# Unlike an API that carries a key in the query string, Kalshi signs each
# request, which happens in src/Network.jl. The URLs built here hold nothing
# secret and are safe to print or log.
# =============================================================================
# --- PRIVATE METHODS BELOW HERE ----------------------------------------------------------------------------- #
# the version prefix that every path of the Kalshi trade API carries -
const _KALSHI_API_PATH = "/trade-api/v2";

# === READING THE DATA OF A build(...) CALL BELOW HERE ======================= #
"""
    _assert_keys(data::NamedTuple, model::Type, name::String) -> NamedTuple

Return `data` when every key of `data` is a field of `model`.

A `NamedTuple` takes any key. Without this check a misspelled key, such as
`limt` for `limit`, would be dropped, and the request would go out without the
filter that the caller asked for.

### Throws
- `ArgumentError`: when `data` holds a key that is not a field of `model`. The message lists the keys that `model` takes.
"""
function _assert_keys(data::NamedTuple, model::Type, name::String)::NamedTuple

    known = fieldnames(model);
    for key ∈ keys(data)

        if (in(key, known) == true)
            continue;
        end

        # say what the model does take, so the typo is easy to see -
        takes = "It takes no keys.";
        if (isempty(known) == false)
            takes = "It takes: " * join(known, ", ") * ".";
        end
        throw(ArgumentError("$(name) does not have the key $(key). $(takes)"));
    end

    return data;
end

"""
    _typed_value(value, kind::Type, key::Symbol, name::String)

Return `value` as a `kind`, where `kind` is the type of the field that `value`
is for: `String`, `Int64`, `Float64`, `Bool`, or `Dict{String,Any}`.

Any text is taken for a `String` field, and any whole number for an `Int64`
field. A `Float64` field takes a floating point number only, so a count of
contracts is written `1.0` and not `1`: the field holds a `Float64`, and a
whole number for a count or a price is refused with a message, not converted
in silence. A `Bool` is not taken for a number: `true` for a `limit` is a
mistake, and Julia would otherwise read it as `1`.

### Throws
- `ArgumentError`: when `value` is not of the kind that the field takes. The message names the key, the value, and the kind.
"""
function _typed_value(value, kind::Type, key::Symbol, name::String)

    if (kind === String && isa(value, AbstractString) == true)
        return String(value);
    end

    if (kind === Bool && isa(value, Bool) == true)
        return value;
    end

    if (kind === Int64 && isa(value, Integer) == true && isa(value, Bool) == false)
        return Int64(value);
    end

    if (kind === Float64 && isa(value, AbstractFloat) == true)
        return Float64(value);
    end

    # a request body: a dictionary whose keys are all text -
    if (kind === Dict{String,Any} && isa(value, AbstractDict) == true)

        body = Dict{String,Any}();
        for (body_key, body_value) ∈ value
            if (isa(body_key, AbstractString) == false)
                throw(ArgumentError("$(name) got a $(key) with the key $(repr(body_key)), " *
                    "which is not text. Every key of a request body is a String."));
            end
            body[String(body_key)] = body_value;
        end

        return body;
    end

    # the plain word for each kind, for the message -
    word = "a dictionary, Dict{String,Any}";
    if (kind === String)
        word = "text, a String";
    elseif (kind === Bool)
        word = "true or false";
    elseif (kind === Int64)
        word = "a whole number, an Int64";
    elseif (kind === Float64)
        word = "a number with a decimal point, a Float64, e.g. 1.0";
    end

    throw(ArgumentError("$(name) got $(key) = $(repr(value)), of type $(typeof(value)). " *
        "The $(key) key takes $(word)."));
end

"""
    _required_value(data::NamedTuple, key::Symbol, kind::Type, name::String)

Return the value that `data` holds under the required key `key`, as a `kind`.

### Throws
- `ArgumentError`: when `data` does not have `key`, when the value is `nothing`, or when the value is not of the kind that the field takes.
"""
function _required_value(data::NamedTuple, key::Symbol, kind::Type, name::String)

    if (haskey(data, key) == false || isnothing(data[key]) == true)
        throw(ArgumentError("$(name) needs the $(key) key: it is required, and the data does " *
            "not have it. Add $(key) = ... to the NamedTuple that you pass to build(...)."));
    end

    return _typed_value(data[key], kind, key, name);
end

"""
    _optional_value(data::NamedTuple, key::Symbol, kind::Type, name::String)

Return the value that `data` holds under the optional key `key`, as a `kind`, or
`nothing` when `data` does not have the key. A key whose value is `nothing`
reads the same as a key that was left out.

### Throws
- `ArgumentError`: when the value is not of the kind that the field takes.
"""
function _optional_value(data::NamedTuple, key::Symbol, kind::Type, name::String)

    if (haskey(data, key) == false || isnothing(data[key]) == true)
        return nothing;
    end

    return _typed_value(data[key], kind, key, name);
end

# === READING THE DATA OF A build(...) CALL ABOVE HERE ======================= #

# === THE CHECKS ON ONE VALUE BELOW HERE ===================================== #
# Each check takes the value, the name of its field, and the name of its model,
# and throws an ArgumentError that names all three. A check on an optional
# field returns at once when the value is nothing, because a field that was
# left out has nothing to check.

"""
    _assert_built(model, name::String)

Return `model` when every field of `model` was set, which is what the `build`
method of its type does.

A model made with the empty constructor, e.g. `MyKalshiGetMarketEndpointModel()`,
has fields that were never set. Julia can tell this for a field that holds text
or a dictionary, and those are the fields this function checks. A number that
was never set holds whatever was in memory, so the checks on the value of each
number are the only guard for a number.

### Throws
- `ArgumentError`: when a field of `model` was never set.
"""
function _assert_built(model, name::String)

    for field ∈ fieldnames(typeof(model))
        if (isdefined(model, field) == false)
            throw(ArgumentError("this $(name) was never built: its $(field) field is not set. " *
                "Make the model with build($(name), data), not with $(name)()."));
        end
    end

    return model;
end

"""
    _assert_text(value::Union{Nothing,String}, field::String, name::String)

Return `value` when it holds text that is not blank.

### Throws
- `ArgumentError`: when `value` is empty, or holds only spaces.
"""
function _assert_text(value::Union{Nothing,String}, field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (isempty(strip(value)) == true)
        throw(ArgumentError("$(name) got a blank $(field). Give $(field) some text, or leave " *
            "the key out of the data."));
    end

    return value;
end

"""
    _assert_path_value(value::String, field::String, name::String) -> String

Return `value` when it can go into the path of a URL as one piece.

A ticker or an order id becomes a piece of the path, e.g. `/markets/<ticker>`.
A blank value gives `/markets/`, which is the path of a different endpoint, and
a value that holds `/`, `?`, or `#` would add a piece to the path, start the
query string, or cut the URL short. The `url` methods escape every other
character.

### Throws
- `ArgumentError`: when `value` is blank, or holds a space, a control character, `/`, `?`, or `#`.
"""
function _assert_path_value(value::String, field::String, name::String)::String

    if (isempty(strip(value)) == true)
        throw(ArgumentError("$(name) needs the $(field) field: it is required, and it is blank."));
    end

    for character ∈ value
        if (isspace(character) == true || iscntrl(character) == true || in(character, "/?#") == true)
            throw(ArgumentError("$(name) got $(field) = $(repr(value)). The $(field) goes into " *
                "the path of the URL, so it cannot hold a space, /, ?, or #."));
        end
    end

    return value;
end

"""
    _assert_one_of(value::Union{Nothing,String,Int64}, allowed::Vector, field::String, name::String)

Return `value` when it is one of `allowed`. The exchange rejects a value that is
not in its list with a message that does not name the field, and for some
fields the exchange ignores the value, so we catch the typo here, where we can
name the field and list what the field takes.

### Throws
- `ArgumentError`: when `value` is not in `allowed`.
"""
function _assert_one_of(value::Union{Nothing,String,Int64}, allowed::Vector, field::String,
    name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (in(value, allowed) == false)

        # write each allowed value the way it is typed in Julia -
        listed = Array{String,1}();
        for item ∈ allowed
            push!(listed, repr(item));
        end
        throw(ArgumentError("$(name) got $(field) = $(repr(value)), which is not one of " *
            join(listed, ", ") * "."));
    end

    return value;
end

"""
    _assert_between(value::Union{Nothing,Int64}, low::Int64, high::Int64, field::String, name::String)

Return `value` when it lies between `low` and `high`, both included.

### Throws
- `ArgumentError`: when `value` is less than `low` or greater than `high`.
"""
function _assert_between(value::Union{Nothing,Int64}, low::Int64, high::Int64, field::String,
    name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (value < low || value > high)
        throw(ArgumentError("$(name) got $(field) = $(value). The exchange takes a $(field) " *
            "between $(low) and $(high)."));
    end

    return value;
end

"""
    _assert_at_least(value::Union{Nothing,Int64}, low::Int64, field::String, name::String)

Return `value` when it is `low` or greater.

### Throws
- `ArgumentError`: when `value` is less than `low`.
"""
function _assert_at_least(value::Union{Nothing,Int64}, low::Int64, field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (value < low)
        throw(ArgumentError("$(name) got $(field) = $(value). The exchange takes a $(field) " *
            "of $(low) or greater."));
    end

    return value;
end

"""
    _assert_ordered(earliest::Union{Nothing,Int64}, latest::Union{Nothing,Int64},
        earliest_field::String, latest_field::String, name::String)

Check the two ends of a range of time: `earliest` cannot be after `latest`. The
check passes when either end was left out. Returns `nothing`.

The exchange answers a range that ends before it starts with no rows, or with a
`400` that does not name the fields, so the mistake is easy to read as "there is
no data".

### Throws
- `ArgumentError`: when both ends are set and `earliest` is greater than `latest`.
"""
function _assert_ordered(earliest::Union{Nothing,Int64}, latest::Union{Nothing,Int64},
    earliest_field::String, latest_field::String, name::String)

    if (isnothing(earliest) == true || isnothing(latest) == true)
        return nothing;
    end

    if (earliest > latest)
        throw(ArgumentError("$(name) got $(earliest_field) = $(earliest) and " *
            "$(latest_field) = $(latest). The range ends before it starts: $(earliest_field) " *
            "cannot be after $(latest_field)."));
    end

    return nothing;
end

"""
    _assert_body_keys(body, required::Vector{String}, what::String, name::String)

Return `body` when it is a dictionary that holds every key in `required`. The
`what` argument says what the body is in the message, e.g. `"the payload"` or
`"order 2 of the payload"`.

### Throws
- `ArgumentError`: when `body` is not a dictionary, or a required key is missing from `body`.
"""
function _assert_body_keys(body, required::Vector{String}, what::String, name::String)

    if (isa(body, AbstractDict) == false)
        throw(ArgumentError("$(name): $(what) is a $(typeof(body)), and it must be a dictionary."));
    end

    for key ∈ required
        if (haskey(body, key) == false)
            throw(ArgumentError("$(name): $(what) does not have the \"$(key)\" key. " *
                "The exchange requires: " * join(required, ", ") * "."));
        end
    end

    return body;
end

"""
    _assert_orders_list(payload::Dict{String,Any}, name::String) -> Vector

Return the list that `payload` holds under `"orders"`, when that list holds at
least one entry. The two batch endpoints send such a list.

### Throws
- `ArgumentError`: when `payload` has no `"orders"` key, or the value under `"orders"` is not a list, or the list is empty.
"""
function _assert_orders_list(payload::Dict{String,Any}, name::String)::Vector

    if (haskey(payload, "orders") == false || isa(payload["orders"], Vector) == false)
        throw(ArgumentError("$(name): the payload needs an \"orders\" key that holds a list."));
    end

    if (isempty(payload["orders"]) == true)
        throw(ArgumentError("$(name): the \"orders\" list of the payload is empty."));
    end

    return payload["orders"];
end

"""
    _assert_price(value::Float64, field::String, model::String) -> Float64

Return `value` when it is a price in dollars strictly between zero and one. A
contract on this exchange pays one dollar or nothing, so every price lies in
that range, and a price of `42` is a number of cents that was never converted.

The exchange takes a price to four decimal places, so the smallest price is
`0.0001` and the largest is `0.9999`. A price such as `1.0e-11` is greater than
zero and would still be sent as `0.0000`, so the check is made on the price as
the exchange will read it.

### Throws
- `ArgumentError`: when `value` is outside the open interval from zero to one, or rounds to `0.0000` or to `1.0000`.
"""
function _assert_price(value::Float64, field::String, model::String)::Float64

    if (value <= 0.0 || value >= 1.0)
        throw(ArgumentError("$(model) got $(field) = $(value). A price is in dollars, " *
            "strictly between 0.0 and 1.0: a contract at 42 cents is 0.42, not 42."));
    end

    # the price in ten-thousandths of a dollar, which is the unit the exchange reads -
    ten_thousandths = round(value * 10_000.0);
    if (ten_thousandths < 1.0 || ten_thousandths > 9_999.0)
        throw(ArgumentError("$(model) got $(field) = $(value). The exchange takes a price " *
            "to four decimal places, so the smallest price is 0.0001 and the largest is 0.9999."));
    end

    return value;
end

"""
    _assert_count(value::Float64, field::String, model::String) -> Float64

Return `value` when it is a number of contracts the exchange will take: positive,
and a multiple of `0.01`. Kalshi supports fractional contracts down to a
hundredth, and rejects anything finer.

A count is a `Float64` rather than an `Int64` for that reason.

### Throws
- `ArgumentError`: when `value` is not positive, or is finer than a hundredth of a contract.
"""
function _assert_count(value::Float64, field::String, model::String)::Float64

    if (value <= 0.0)
        throw(ArgumentError("$(model) got $(field) = $(value). A count is the number of " *
            "contracts and is positive: it is required, and it is not set."));
    end

    # the exchange takes hundredths of a contract, and nothing finer. The second
    # test catches a count such as 1.0e-9, which is within the tolerance of zero
    # hundredths and would be sent as 0.00 -
    hundredths = value * 100.0;
    if (isapprox(hundredths, round(hundredths); atol = 1.0e-6) == false || round(hundredths) < 1.0)
        throw(ArgumentError("$(model) got $(field) = $(value). The smallest piece of a " *
            "contract the exchange takes is 0.01, so a count is a multiple of 0.01."));
    end

    return value;
end

# === THE CHECKS ON ONE VALUE ABOVE HERE ===================================== #

# === THE CHECKS ON ONE ORDER MODEL BELOW HERE =============================== #
"""
    _assert_order(order::MyKalshiLimitOrderModel) -> MyKalshiLimitOrderModel

Return `order` when every required field holds a value the exchange will take.

The `build` method of the order calls this function, and so does the code that
sends the order. The second call matters because the order models are mutable:
a field can be changed after the `build` method checked it, and an order with
`price = 42.0` on the NO side would otherwise be sent with a price of `-41.0000`.

### Throws
- `ArgumentError`: when a field was never set, when `ticker` is blank, when `action` or `side` is not one of its two values, when `price` is not a price in dollars, when `count` is not a positive multiple of `0.01`, or when `time_in_force` or `self_trade_prevention_type` is not one of its allowed values.
"""
function _assert_order(order::MyKalshiLimitOrderModel)::MyKalshiLimitOrderModel

    model = "MyKalshiLimitOrderModel";

    _assert_built(order, model);
    _assert_text(order.ticker, "ticker", model);
    _assert_count(order.count, "count", model);
    _assert_one_of(order.action, ["buy", "sell"], "action", model);
    _assert_one_of(order.side, ["yes", "no"], "side", model);
    _assert_price(order.price, "price", model);
    _assert_one_of(order.time_in_force, KALSHI_TIME_IN_FORCE, "time_in_force", model);
    _assert_one_of(order.self_trade_prevention_type, KALSHI_SELF_TRADE_PREVENTION,
        "self_trade_prevention_type", model);

    return order;
end

"""
    _assert_order(order::MyKalshiMarketOrderModel) -> MyKalshiMarketOrderModel

Return `order` when every required field holds a value the exchange will take.
The `build` method of the order calls this function, and so does the code that sends the order,
for the reason given on the [`MyKalshiLimitOrderModel`](@ref) method.

### Throws
- `ArgumentError`: when a field was never set, when `ticker` is blank, when `action` or `side` is not one of its two values, when `price` is not a price in dollars, when `count` is not a positive multiple of `0.01`, when `time_in_force` is not `"fill_or_kill"` or `"immediate_or_cancel"`, or when `self_trade_prevention_type` is not one of its allowed values.
"""
function _assert_order(order::MyKalshiMarketOrderModel)::MyKalshiMarketOrderModel

    model = "MyKalshiMarketOrderModel";

    _assert_built(order, model);
    _assert_text(order.ticker, "ticker", model);
    _assert_count(order.count, "count", model);
    _assert_one_of(order.action, ["buy", "sell"], "action", model);
    _assert_one_of(order.side, ["yes", "no"], "side", model);
    _assert_price(order.price, "price", model);

    # only the two that cannot rest: an order that rests is a limit order -
    _assert_one_of(order.time_in_force, ["fill_or_kill", "immediate_or_cancel"],
        "time_in_force", model);
    _assert_one_of(order.self_trade_prevention_type, KALSHI_SELF_TRADE_PREVENTION,
        "self_trade_prevention_type", model);

    return order;
end

# === THE CHECKS ON ONE ORDER MODEL ABOVE HERE =============================== #

# === THE CHECKS ON ONE ENDPOINT MODEL BELOW HERE ============================ #
# One _assert_endpoint method per endpoint model, in the order of src/Types.jl.
#
# The ranges and the lists of allowed values in these methods come from the
# OpenAPI document of Kalshi, https://docs.kalshi.com/openapi.yaml, version
# 3.40.0, read on 2026-12-11. When the exchange adds a value or widens a range,
# change the method of that endpoint, and the description of the field in
# src/Types.jl and in the docstring of its build method.

# the keys that the exchange requires in the body of one new order -
const _KALSHI_ORDER_BODY_KEYS = ["ticker", "side", "count", "price", "time_in_force",
    "self_trade_prevention_type"];

"""
    _assert_endpoint(model::AbstractKalshiEndpointModel)

Return `model` when every field holds a value that its endpoint takes. There is
one method for each endpoint model, and this method is the one that runs for a
model that has none.

Two functions call `_assert_endpoint`: the `build` method of the model, and the
`url` method of the model. The second call matters because the endpoint models
are mutable, so a field can be changed after the `build` method checked it.

Each method makes the same kinds of check, in the same order:
- every field was set, see [`_assert_built`](@ref);
- a value that goes into the path of the URL cannot change the path, see [`_assert_path_value`](@ref);
- text is not blank, and is from the list of the exchange when the exchange publishes one;
- a number is not negative, is inside the range of the exchange when there is one, and the start of a range of time is not after its end;
- a request body holds the keys that the exchange requires.

### Throws
- `ArgumentError`: when a field was never set, or holds a value that the endpoint does not take. This method throws for every model, because a model with no method of its own has no checks.
"""
function _assert_endpoint(model::AbstractKalshiEndpointModel)

    throw(ArgumentError("$(typeof(model)) has no _assert_endpoint method. Add one to " *
        "src/Factory.jl, next to the build method of the model."));
end

# GET /exchange/status -
function _assert_endpoint(model::MyKalshiGetExchangeStatusEndpointModel)::MyKalshiGetExchangeStatusEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /exchange/schedule -
function _assert_endpoint(model::MyKalshiGetExchangeScheduleEndpointModel)::MyKalshiGetExchangeScheduleEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /exchange/user_data_timestamp -
function _assert_endpoint(model::MyKalshiGetUserDataTimestampEndpointModel)::MyKalshiGetUserDataTimestampEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /series/fee_changes -
function _assert_endpoint(model::MyKalshiGetSeriesFeeChangesEndpointModel)::MyKalshiGetSeriesFeeChangesEndpointModel

    name = "MyKalshiGetSeriesFeeChangesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.series_ticker, "series_ticker", name);

    return model;
end

# GET /markets -
function _assert_endpoint(model::MyKalshiGetMarketsEndpointModel)::MyKalshiGetMarketsEndpointModel

    name = "MyKalshiGetMarketsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.series_ticker, "series_ticker", name);
    _assert_one_of(model.status, ["unopened", "open", "paused", "closed", "settled"], "status", name);
    _assert_text(model.tickers, "tickers", name);
    _assert_one_of(model.mve_filter, ["only", "exclude"], "mve_filter", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 0, 1000, "limit", name);
    _assert_at_least(model.min_created_ts, 0, "min_created_ts", name);
    _assert_at_least(model.max_created_ts, 0, "max_created_ts", name);
    _assert_at_least(model.min_updated_ts, 0, "min_updated_ts", name);
    _assert_at_least(model.max_updated_ts, 0, "max_updated_ts", name);
    _assert_at_least(model.min_close_ts, 0, "min_close_ts", name);
    _assert_at_least(model.max_close_ts, 0, "max_close_ts", name);
    _assert_at_least(model.min_settled_ts, 0, "min_settled_ts", name);
    _assert_at_least(model.max_settled_ts, 0, "max_settled_ts", name);
    _assert_ordered(model.min_created_ts, model.max_created_ts, "min_created_ts", "max_created_ts", name);
    _assert_ordered(model.min_updated_ts, model.max_updated_ts, "min_updated_ts", "max_updated_ts", name);
    _assert_ordered(model.min_close_ts, model.max_close_ts, "min_close_ts", "max_close_ts", name);
    _assert_ordered(model.min_settled_ts, model.max_settled_ts, "min_settled_ts", "max_settled_ts", name);

    return model;
end

# GET /markets/{ticker} -
function _assert_endpoint(model::MyKalshiGetMarketEndpointModel)::MyKalshiGetMarketEndpointModel

    name = "MyKalshiGetMarketEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    return model;
end

# GET /markets/{ticker}/orderbook -
function _assert_endpoint(model::MyKalshiGetMarketOrderbookEndpointModel)::MyKalshiGetMarketOrderbookEndpointModel

    name = "MyKalshiGetMarketOrderbookEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.depth, 0, 100, "depth", name);

    return model;
end

# GET /markets/orderbooks -
function _assert_endpoint(model::MyKalshiGetMarketOrderbooksEndpointModel)::MyKalshiGetMarketOrderbooksEndpointModel

    name = "MyKalshiGetMarketOrderbooksEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.tickers, "tickers", name);

    return model;
end

# GET /markets/trades -
function _assert_endpoint(model::MyKalshiGetTradesEndpointModel)::MyKalshiGetTradesEndpointModel

    name = "MyKalshiGetTradesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.ticker, "ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 0, 1000, "limit", name);
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /series/{series_ticker}/markets/{ticker}/candlesticks -
function _assert_endpoint(model::MyKalshiGetMarketCandlesticksEndpointModel)::MyKalshiGetMarketCandlesticksEndpointModel

    name = "MyKalshiGetMarketCandlesticksEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.series_ticker, "series_ticker", name);
    _assert_path_value(model.ticker, "ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.start_ts, 0, "start_ts", name);
    _assert_at_least(model.end_ts, 0, "end_ts", name);
    _assert_one_of(model.period_interval, [1, 60, 1440], "period_interval", name);
    _assert_ordered(model.start_ts, model.end_ts, "start_ts", "end_ts", name);

    return model;
end

# GET /markets/candlesticks -
function _assert_endpoint(model::MyKalshiBatchGetMarketCandlesticksEndpointModel)::MyKalshiBatchGetMarketCandlesticksEndpointModel

    name = "MyKalshiBatchGetMarketCandlesticksEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.market_tickers, "market_tickers", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.start_ts, 0, "start_ts", name);
    _assert_at_least(model.end_ts, 0, "end_ts", name);
    _assert_at_least(model.period_interval, 1, "period_interval", name);
    _assert_ordered(model.start_ts, model.end_ts, "start_ts", "end_ts", name);

    return model;
end

# GET /series -
function _assert_endpoint(model::MyKalshiGetSeriesListEndpointModel)::MyKalshiGetSeriesListEndpointModel

    name = "MyKalshiGetSeriesListEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.category, "category", name);
    _assert_text(model.tags, "tags", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_updated_ts, 0, "min_updated_ts", name);

    return model;
end

# GET /series/{series_ticker} -
function _assert_endpoint(model::MyKalshiGetSeriesEndpointModel)::MyKalshiGetSeriesEndpointModel

    name = "MyKalshiGetSeriesEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.series_ticker, "series_ticker", name);

    return model;
end

# GET /events -
function _assert_endpoint(model::MyKalshiGetEventsEndpointModel)::MyKalshiGetEventsEndpointModel

    name = "MyKalshiGetEventsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_one_of(model.status, ["unopened", "open", "closed", "settled"], "status", name);
    _assert_text(model.series_ticker, "series_ticker", name);
    _assert_text(model.tickers, "tickers", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 200, "limit", name);
    _assert_at_least(model.min_close_ts, 0, "min_close_ts", name);
    _assert_at_least(model.min_updated_ts, 0, "min_updated_ts", name);

    return model;
end

# GET /events/{event_ticker} -
function _assert_endpoint(model::MyKalshiGetEventEndpointModel)::MyKalshiGetEventEndpointModel

    name = "MyKalshiGetEventEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.event_ticker, "event_ticker", name);

    return model;
end

# GET /events/{event_ticker}/metadata -
function _assert_endpoint(model::MyKalshiGetEventMetadataEndpointModel)::MyKalshiGetEventMetadataEndpointModel

    name = "MyKalshiGetEventMetadataEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.event_ticker, "event_ticker", name);

    return model;
end

# GET /events/fee_changes -
function _assert_endpoint(model::MyKalshiGetEventFeeChangesEndpointModel)::MyKalshiGetEventFeeChangesEndpointModel

    name = "MyKalshiGetEventFeeChangesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);

    return model;
end

# GET /events/multivariate -
function _assert_endpoint(model::MyKalshiGetMultivariateEventsEndpointModel)::MyKalshiGetMultivariateEventsEndpointModel

    name = "MyKalshiGetMultivariateEventsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.series_ticker, "series_ticker", name);
    _assert_text(model.collection_ticker, "collection_ticker", name);
    _assert_text(model.tickers, "tickers", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 200, "limit", name);

    return model;
end

# GET /series/{series_ticker}/events/{ticker}/candlesticks -
function _assert_endpoint(model::MyKalshiGetMarketCandlesticksByEventEndpointModel)::MyKalshiGetMarketCandlesticksByEventEndpointModel

    name = "MyKalshiGetMarketCandlesticksByEventEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.series_ticker, "series_ticker", name);
    _assert_path_value(model.ticker, "ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.start_ts, 0, "start_ts", name);
    _assert_at_least(model.end_ts, 0, "end_ts", name);
    _assert_one_of(model.period_interval, [1, 60, 1440], "period_interval", name);
    _assert_ordered(model.start_ts, model.end_ts, "start_ts", "end_ts", name);

    return model;
end

# GET /series/{series_ticker}/events/{ticker}/forecast_percentile_history -
function _assert_endpoint(model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel)::MyKalshiGetEventForecastPercentilesHistoryEndpointModel

    name = "MyKalshiGetEventForecastPercentilesHistoryEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.series_ticker, "series_ticker", name);
    _assert_path_value(model.ticker, "ticker", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.percentiles, "percentiles", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.start_ts, 0, "start_ts", name);
    _assert_at_least(model.end_ts, 0, "end_ts", name);
    _assert_one_of(model.period_interval, [0, 1, 60, 1440], "period_interval", name);
    _assert_ordered(model.start_ts, model.end_ts, "start_ts", "end_ts", name);

    return model;
end

# GET /historical/cutoff -
function _assert_endpoint(model::MyKalshiGetHistoricalCutoffEndpointModel)::MyKalshiGetHistoricalCutoffEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /historical/markets -
function _assert_endpoint(model::MyKalshiGetHistoricalMarketsEndpointModel)::MyKalshiGetHistoricalMarketsEndpointModel

    name = "MyKalshiGetHistoricalMarketsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.tickers, "tickers", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.series_ticker, "series_ticker", name);
    _assert_one_of(model.mve_filter, ["exclude"], "mve_filter", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 0, 1000, "limit", name);

    return model;
end

# GET /historical/markets/{ticker} -
function _assert_endpoint(model::MyKalshiGetHistoricalMarketEndpointModel)::MyKalshiGetHistoricalMarketEndpointModel

    name = "MyKalshiGetHistoricalMarketEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    return model;
end

# GET /historical/markets/{ticker}/candlesticks -
function _assert_endpoint(model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel)::MyKalshiGetMarketCandlesticksHistoricalEndpointModel

    name = "MyKalshiGetMarketCandlesticksHistoricalEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.start_ts, 0, "start_ts", name);
    _assert_at_least(model.end_ts, 0, "end_ts", name);
    _assert_one_of(model.period_interval, [1, 60, 1440], "period_interval", name);
    _assert_ordered(model.start_ts, model.end_ts, "start_ts", "end_ts", name);

    return model;
end

# GET /historical/trades -
function _assert_endpoint(model::MyKalshiGetTradesHistoricalEndpointModel)::MyKalshiGetTradesHistoricalEndpointModel

    name = "MyKalshiGetTradesHistoricalEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 0, 1000, "limit", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /historical/orders -
function _assert_endpoint(model::MyKalshiGetHistoricalOrdersEndpointModel)::MyKalshiGetHistoricalOrdersEndpointModel

    name = "MyKalshiGetHistoricalOrdersEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /historical/fills -
function _assert_endpoint(model::MyKalshiGetFillsHistoricalEndpointModel)::MyKalshiGetFillsHistoricalEndpointModel

    name = "MyKalshiGetFillsHistoricalEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /historical/positions -
function _assert_endpoint(model::MyKalshiGetHistoricalPositionsEndpointModel)::MyKalshiGetHistoricalPositionsEndpointModel

    name = "MyKalshiGetHistoricalPositionsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# GET /portfolio/balance -
function _assert_endpoint(model::MyKalshiGetBalanceEndpointModel)::MyKalshiGetBalanceEndpointModel

    name = "MyKalshiGetBalanceEndpointModel";
    _assert_built(model, name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# GET /portfolio/positions -
function _assert_endpoint(model::MyKalshiGetPositionsEndpointModel)::MyKalshiGetPositionsEndpointModel

    name = "MyKalshiGetPositionsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.count_filter, "count_filter", name);
    _assert_one_of(model.settlement_status, ["unsettled", "settled", "all"], "settlement_status", name);
    _assert_one_of(model.sort_by, ["event_ticker"], "sort_by", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# GET /portfolio/fills -
function _assert_endpoint(model::MyKalshiGetFillsEndpointModel)::MyKalshiGetFillsEndpointModel

    name = "MyKalshiGetFillsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.order_id, "order_id", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /portfolio/settlements -
function _assert_endpoint(model::MyKalshiGetSettlementsEndpointModel)::MyKalshiGetSettlementsEndpointModel

    name = "MyKalshiGetSettlementsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.event_ticker, "event_ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /portfolio/orders -
function _assert_endpoint(model::MyKalshiGetOrdersEndpointModel)::MyKalshiGetOrdersEndpointModel

    name = "MyKalshiGetOrdersEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.status, "status", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /portfolio/orders/{order_id} -
function _assert_endpoint(model::MyKalshiGetOrderEndpointModel)::MyKalshiGetOrderEndpointModel

    name = "MyKalshiGetOrderEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_id, "order_id", name);

    return model;
end

# GET /portfolio/orders/queue_positions -
function _assert_endpoint(model::MyKalshiGetOrderQueuePositionsEndpointModel)::MyKalshiGetOrderQueuePositionsEndpointModel

    name = "MyKalshiGetOrderQueuePositionsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.market_tickers, "market_tickers", name);
    _assert_text(model.event_ticker, "event_ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# GET /portfolio/orders/{order_id}/queue_position -
function _assert_endpoint(model::MyKalshiGetOrderQueuePositionEndpointModel)::MyKalshiGetOrderQueuePositionEndpointModel

    name = "MyKalshiGetOrderQueuePositionEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_id, "order_id", name);

    return model;
end

# POST /portfolio/events/orders -
function _assert_endpoint(model::MyKalshiCreateOrderEndpointModel)::MyKalshiCreateOrderEndpointModel

    name = "MyKalshiCreateOrderEndpointModel";
    _assert_built(model, name);

    # the request body holds the keys that the exchange requires -
    _assert_body_keys(model.payload, _KALSHI_ORDER_BODY_KEYS, "the payload", name);

    return model;
end

# POST /portfolio/events/orders/batched -
function _assert_endpoint(model::MyKalshiBatchCreateOrdersEndpointModel)::MyKalshiBatchCreateOrdersEndpointModel

    name = "MyKalshiBatchCreateOrdersEndpointModel";
    _assert_built(model, name);

    # the request body holds the keys that the exchange requires -
    orders = _assert_orders_list(model.payload, name);
    for (index, order) ∈ enumerate(orders)
        _assert_body_keys(order, _KALSHI_ORDER_BODY_KEYS, "order $(index) of the payload", name);
    end

    return model;
end

# DELETE /portfolio/events/orders/{order_id} -
function _assert_endpoint(model::MyKalshiCancelOrderEndpointModel)::MyKalshiCancelOrderEndpointModel

    name = "MyKalshiCancelOrderEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_id, "order_id", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.market_ticker, "market_ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# DELETE /portfolio/events/orders/batched -
function _assert_endpoint(model::MyKalshiBatchCancelOrdersEndpointModel)::MyKalshiBatchCancelOrdersEndpointModel

    name = "MyKalshiBatchCancelOrdersEndpointModel";
    _assert_built(model, name);

    # the request body holds the keys that the exchange requires -
    entries = _assert_orders_list(model.payload, name);
    for (index, entry) ∈ enumerate(entries)
        _assert_body_keys(entry, ["order_id"], "entry $(index) of the payload", name);
    end

    return model;
end

# DELETE /portfolio/events/orders -
function _assert_endpoint(model::MyKalshiCancelAllOrdersEndpointModel)::MyKalshiCancelAllOrdersEndpointModel

    name = "MyKalshiCancelAllOrdersEndpointModel";
    _assert_built(model, name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# POST /portfolio/events/orders/{order_id}/amend -
function _assert_endpoint(model::MyKalshiAmendOrderEndpointModel)::MyKalshiAmendOrderEndpointModel

    name = "MyKalshiAmendOrderEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_id, "order_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    # the request body holds the keys that the exchange requires -
    _assert_body_keys(model.payload, ["ticker", "side", "count"], "the payload", name);

    return model;
end

# POST /portfolio/events/orders/{order_id}/decrease -
function _assert_endpoint(model::MyKalshiDecreaseOrderEndpointModel)::MyKalshiDecreaseOrderEndpointModel

    name = "MyKalshiDecreaseOrderEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_id, "order_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    # the request body holds the keys that the exchange requires -
    has_reduce_by = haskey(model.payload, "reduce_by");
    has_reduce_to = haskey(model.payload, "reduce_to");
    if (has_reduce_by == has_reduce_to)
        throw(ArgumentError("$(name): the payload needs exactly one of the \"reduce_by\" " *
            "and \"reduce_to\" keys."));
    end

    return model;
end

# === THE CHECKS ON ONE ENDPOINT MODEL ABOVE HERE ============================ #

# === BUILDING THE QUERY STRING BELOW HERE =================================== #
"""
    _add_query_parameter!(options::Dict{String,Any}, key::String, value) -> Dict{String,Any}

Record one query parameter, and skip a parameter that was never set. Mutates
`options`, which is why the name ends in `!`.
"""
function _add_query_parameter!(options::Dict{String,Any}, key::String, value)::Dict{String,Any}

    if (isnothing(value) == true)
        return options;
    end

    options[key] = value;

    return options;
end

"""
    _encode_query_value(value) -> String

Render one Julia value the way the Kalshi API reads it in a query string. A
`Bool` becomes `true` or `false` in lowercase, and text is percent encoded, so
a tag or a category that holds a space cannot break the URL.
"""
function _encode_query_value(value)::String

    if (isa(value, Bool) == true && value == true)
        return "true";
    end
    if (isa(value, Bool) == true)
        return "false";
    end

    return HTTP.escapeuri(string(value));
end

"""
    _query_string(options::Dict{String,Any}) -> String

Join the parameters that were set into a query string, with the keys sorted so
that the same model always builds the same URL. Returns an empty string when
nothing was set.
"""
function _query_string(options::Dict{String,Any})::String

    if (isempty(options) == true)
        return "";
    end

    parameters = Array{String,1}();
    for key ∈ sort(collect(keys(options)))
        push!(parameters, "$(key)=$(_encode_query_value(options[key]))");
    end

    return "?" * join(parameters, "&");
end

# === BUILDING THE QUERY STRING ABOVE HERE =================================== #

# --- PRIVATE METHODS ABOVE HERE ----------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE ----------------------------------------------------------------------------- #

# === THE build(...) METHODS THAT EVERY MODEL SHARES BELOW HERE ============== #
"""
    build(model::Type{<:Union{AbstractKalshiEndpointModel,AbstractKalshiOrderModel}})

Build a model of type `model` from no data. This method is
`build(model, (;))`: the model is built from an empty `NamedTuple`.

Use it for an endpoint that takes no parameters, and for an endpoint whose
keys are all optional. An endpoint that has a required key throws, because the
empty `NamedTuple` does not hold that key.

### Arguments
- `model`: the type of the model to build, e.g. `MyKalshiGetExchangeStatusEndpointModel`.

### Returns
- the model, of type `model`.

### Throws
- `ArgumentError`: when the model has a required key.

### Example
```julia
status_model = build(MyKalshiGetExchangeStatusEndpointModel);
markets_model = build(MyKalshiGetMarketsEndpointModel);     # every market, no filter
```
"""
function build(model::Type{<:Union{AbstractKalshiEndpointModel,AbstractKalshiOrderModel}})

    return build(model, NamedTuple());
end

"""
    build(model::Type{<:Union{AbstractKalshiEndpointModel,AbstractKalshiOrderModel}}, data)

Refuse `data` that is not a `NamedTuple`. Every model has its own
`build(model, data::NamedTuple)` method, so this method runs only when `data`
is something else, and it throws an error that says how to write the data.

The mistake this method is for: a `NamedTuple` with one key needs a comma
after the value. Julia reads `(ticker = "M1")` as the text `"M1"` in
parentheses, and `(ticker = "M1",)` as a `NamedTuple`.

### Throws
- `ArgumentError`: always. The message names the type of `data`.

### Example
```julia
model = build(MyKalshiGetMarketEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",));   # the comma
model = build(MyKalshiGetMarketEndpointModel, (; ticker = "KXBTCD-26DEC31-T100000"));  # or a leading semicolon
```
"""
function build(model::Type{<:Union{AbstractKalshiEndpointModel,AbstractKalshiOrderModel}}, data)

    name = string(nameof(model));

    # a NamedTuple reaches this method only when the model has no build method of its own -
    if (isa(data, NamedTuple) == true)
        throw(ArgumentError("$(name) has no build method. Add one to src/Factory.jl."));
    end

    throw(ArgumentError("build($(name), data) takes the data as a NamedTuple, and it got a " *
        "$(typeof(data)). Write the data as (key = value, key = value). With one key, put " *
        "a comma after the value: (key = value,)."));
end

# === THE build(...) METHODS THAT EVERY MODEL SHARES ABOVE HERE ============== #

# === THE build(...) METHODS OF THE ORDER MODELS BELOW HERE ================== #
"""
    build(model::Type{MyKalshiLimitOrderModel}, data::NamedTuple) -> MyKalshiLimitOrderModel

Build a limit order from `data`, and check every value. A limit order names its
price, and rests on the book until it fills, you cancel it, or the market closes.
See [`MyKalshiLimitOrderModel`](@ref) for what each field means, and
[`submit`](@ref) to place the order.

### Arguments
- `model::Type{MyKalshiLimitOrderModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the order, with the keys:
    - `ticker::String` (required): the market, e.g. `"KXBTCD-26DEC31-T100000"`.
    - `action::String` (required): `"buy"` or `"sell"`.
    - `side::String` (required): `"yes"` or `"no"`, which of the two contracts of the market.
    - `count::Float64` (required): the number of contracts, a positive multiple of `0.01`. Write one contract as `1.0`: the key takes a `Float64`, and `1` is refused.
    - `price::Float64` (required): the limit price in dollars, from `0.0001` to `0.9999`, for the contract named by `side`.
    - `time_in_force::String` (optional): how long the order lives, one of [`KALSHI_TIME_IN_FORCE`](@ref). The default is `"good_till_canceled"`.
    - `self_trade_prevention_type::String` (optional): what happens when this order would trade against your own, one of [`KALSHI_SELF_TRADE_PREVENTION`](@ref). The default is `"taker_at_cross"`.
    - `client_order_id::String` (optional): your own identifier for the order.
    - `expiration_time::Int64` (optional): when the order expires, as a unix timestamp in seconds.
    - `post_only::Bool` (optional): whether to cancel the order instead of letting it cross the spread.
    - `reduce_only::Bool` (optional): whether the order may only reduce a position you already hold.
    - `order_group_id::String` (optional): the group the order belongs to.

  An optional key without a default is left out of the request when `data` leaves it out.

### Returns
- `MyKalshiLimitOrderModel`: the order, ready to pass to [`submit`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, when `ticker` is blank, when `action`, `side`, `time_in_force`, or `self_trade_prevention_type` is not one of its allowed values, when `price` is not a price in dollars, or when `count` is not a positive multiple of `0.01`.

### Example
```julia
order = build(MyKalshiLimitOrderModel, (ticker = "KXBTCD-26DEC31-T100000", action = "buy",
    side = "yes", count = 1.0, price = 0.42));
```
"""
function build(model::Type{MyKalshiLimitOrderModel}, data::NamedTuple)::MyKalshiLimitOrderModel

    name = "MyKalshiLimitOrderModel";

    # refuse a key that a limit order does not have -
    _assert_keys(data, model, name);

    # build an empty order, and fill in its required fields from the data -
    order = model();
    order.ticker = _required_value(data, :ticker, String, name);
    order.action = _required_value(data, :action, String, name);
    order.side = _required_value(data, :side, String, name);
    order.count = _required_value(data, :count, Float64, name);
    order.price = _required_value(data, :price, Float64, name);

    # the two fields that have a default: rest on the book, and let the resting order stand -
    time_in_force = _optional_value(data, :time_in_force, String, name);
    if (isnothing(time_in_force) == true)
        time_in_force = "good_till_canceled";
    end
    order.time_in_force = time_in_force;

    self_trade_prevention_type = _optional_value(data, :self_trade_prevention_type, String, name);
    if (isnothing(self_trade_prevention_type) == true)
        self_trade_prevention_type = "taker_at_cross";
    end
    order.self_trade_prevention_type = self_trade_prevention_type;

    # the optional fields, which stay nothing when the data leaves them out -
    order.client_order_id = _optional_value(data, :client_order_id, String, name);
    order.expiration_time = _optional_value(data, :expiration_time, Int64, name);
    order.post_only = _optional_value(data, :post_only, Bool, name);
    order.reduce_only = _optional_value(data, :reduce_only, Bool, name);
    order.order_group_id = _optional_value(data, :order_group_id, String, name);

    # check the values, and return the order -
    return _assert_order(order);
end

"""
    build(model::Type{MyKalshiMarketOrderModel}, data::NamedTuple) -> MyKalshiMarketOrderModel

Build a market order from `data`, and check every value. A market order takes
what the book offers now, up to the price it names, and never rests. See
[`MyKalshiMarketOrderModel`](@ref) for what each field means, and
[`submit`](@ref) to place the order.

### Arguments
- `model::Type{MyKalshiMarketOrderModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the order, with the keys:
    - `ticker::String` (required): the market, e.g. `"KXBTCD-26DEC31-T100000"`.
    - `action::String` (required): `"buy"` or `"sell"`.
    - `side::String` (required): `"yes"` or `"no"`, which of the two contracts of the market.
    - `count::Float64` (required): the number of contracts, a positive multiple of `0.01`. Write one contract as `1.0`: the key takes a `Float64`, and `1` is refused.
    - `price::Float64` (required): the worst acceptable price in dollars, from `0.0001` to `0.9999`, for the contract named by `side`.
    - `time_in_force::String` (optional): `"immediate_or_cancel"` or `"fill_or_kill"`. The default is `"immediate_or_cancel"`, which allows a partial fill.
    - `self_trade_prevention_type::String` (optional): what happens when this order would trade against your own, one of [`KALSHI_SELF_TRADE_PREVENTION`](@ref). The default is `"taker_at_cross"`.
    - `client_order_id::String` (optional): your own identifier for the order.
    - `reduce_only::Bool` (optional): whether the order may only reduce a position you already hold.
    - `order_group_id::String` (optional): the group the order belongs to.

  An optional key without a default is left out of the request when `data` leaves it out.

### Returns
- `MyKalshiMarketOrderModel`: the order, ready to pass to [`submit`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, when `ticker` is blank, when `action`, `side`, or `self_trade_prevention_type` is not one of its allowed values, when `time_in_force` is one that would rest the order, when `price` is not a price in dollars, or when `count` is not a positive multiple of `0.01`.

### Example
```julia
order = build(MyKalshiMarketOrderModel, (ticker = "KXBTCD-26DEC31-T100000", action = "buy",
    side = "yes", count = 1.0, price = 0.60));
```
"""
function build(model::Type{MyKalshiMarketOrderModel}, data::NamedTuple)::MyKalshiMarketOrderModel

    name = "MyKalshiMarketOrderModel";

    # refuse a key that a market order does not have -
    _assert_keys(data, model, name);

    # build an empty order, and fill in its required fields from the data -
    order = model();
    order.ticker = _required_value(data, :ticker, String, name);
    order.action = _required_value(data, :action, String, name);
    order.side = _required_value(data, :side, String, name);
    order.count = _required_value(data, :count, Float64, name);
    order.price = _required_value(data, :price, Float64, name);

    # the two fields that have a default: fill what the book offers now, and cancel the rest -
    time_in_force = _optional_value(data, :time_in_force, String, name);
    if (isnothing(time_in_force) == true)
        time_in_force = "immediate_or_cancel";
    end
    order.time_in_force = time_in_force;

    self_trade_prevention_type = _optional_value(data, :self_trade_prevention_type, String, name);
    if (isnothing(self_trade_prevention_type) == true)
        self_trade_prevention_type = "taker_at_cross";
    end
    order.self_trade_prevention_type = self_trade_prevention_type;

    # the optional fields, which stay nothing when the data leaves them out -
    order.client_order_id = _optional_value(data, :client_order_id, String, name);
    order.reduce_only = _optional_value(data, :reduce_only, Bool, name);
    order.order_group_id = _optional_value(data, :order_group_id, String, name);

    # check the values, and return the order -
    return _assert_order(order);
end

# === THE build(...) METHODS OF THE ORDER MODELS ABOVE HERE ================== #

# === THE build(...) AND url(...) METHODS OF THE ENDPOINT MODELS BELOW HERE == #
"""
    build(model::Type{MyKalshiGetExchangeStatusEndpointModel}, data::NamedTuple) -> MyKalshiGetExchangeStatusEndpointModel

Build the endpoint model for the Kalshi `GET /exchange/status` endpoint.
This endpoint returns whether the exchange and the trading engine are currently active.

### Arguments
- `model::Type{MyKalshiGetExchangeStatusEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetExchangeStatusEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetExchangeStatusEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetExchangeStatusEndpointModel);
```
"""
function build(model::Type{MyKalshiGetExchangeStatusEndpointModel}, data::NamedTuple)::MyKalshiGetExchangeStatusEndpointModel

    name = "MyKalshiGetExchangeStatusEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetExchangeStatusEndpointModel) -> String

Build the URL string for the `/exchange/status` endpoint of the Kalshi API.
An HTTP GET call to this URL returns whether the exchange and the trading engine are currently active.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetExchangeStatusEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/exchange/status"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetExchangeStatusEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetExchangeStatusEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/exchange/status";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetExchangeScheduleEndpointModel}, data::NamedTuple) -> MyKalshiGetExchangeScheduleEndpointModel

Build the endpoint model for the Kalshi `GET /exchange/schedule` endpoint.
This endpoint returns the standard trading hours of the exchange, and any maintenance windows.

### Arguments
- `model::Type{MyKalshiGetExchangeScheduleEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetExchangeScheduleEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetExchangeScheduleEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetExchangeScheduleEndpointModel);
```
"""
function build(model::Type{MyKalshiGetExchangeScheduleEndpointModel}, data::NamedTuple)::MyKalshiGetExchangeScheduleEndpointModel

    name = "MyKalshiGetExchangeScheduleEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetExchangeScheduleEndpointModel) -> String

Build the URL string for the `/exchange/schedule` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the standard trading hours of the exchange, and any maintenance windows.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetExchangeScheduleEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/exchange/schedule"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetExchangeScheduleEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetExchangeScheduleEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/exchange/schedule";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetUserDataTimestampEndpointModel}, data::NamedTuple) -> MyKalshiGetUserDataTimestampEndpointModel

Build the endpoint model for the Kalshi `GET /exchange/user_data_timestamp` endpoint.
This endpoint returns the timestamp of the most recent change to your account data.

### Arguments
- `model::Type{MyKalshiGetUserDataTimestampEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetUserDataTimestampEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetUserDataTimestampEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetUserDataTimestampEndpointModel);
```
"""
function build(model::Type{MyKalshiGetUserDataTimestampEndpointModel}, data::NamedTuple)::MyKalshiGetUserDataTimestampEndpointModel

    name = "MyKalshiGetUserDataTimestampEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetUserDataTimestampEndpointModel) -> String

Build the URL string for the `/exchange/user_data_timestamp` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the timestamp of the most recent change to your account data.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetUserDataTimestampEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/exchange/user_data_timestamp"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetUserDataTimestampEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetUserDataTimestampEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/exchange/user_data_timestamp";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetSeriesFeeChangesEndpointModel}, data::NamedTuple) -> MyKalshiGetSeriesFeeChangesEndpointModel

Build the endpoint model for the Kalshi `GET /series/fee_changes` endpoint from `data`, and check every value.
This endpoint returns announced and historical fee changes, by series.

### Arguments
- `model::Type{MyKalshiGetSeriesFeeChangesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `series_ticker::String` (optional): restrict the result to one series, e.g. `"KXBTCD"`.
    - `show_historical::Bool` (optional): whether to include fee changes that have already taken effect.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetSeriesFeeChangesEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetSeriesFeeChangesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiGetSeriesFeeChangesEndpointModel, (series_ticker = "KXBTCD",));
```
"""
function build(model::Type{MyKalshiGetSeriesFeeChangesEndpointModel}, data::NamedTuple)::MyKalshiGetSeriesFeeChangesEndpointModel

    name = "MyKalshiGetSeriesFeeChangesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.show_historical = _optional_value(data, :show_historical, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSeriesFeeChangesEndpointModel) -> String

Build the URL string for the `/series/fee_changes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns announced and historical fee changes, by series.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSeriesFeeChangesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/fee_changes"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSeriesFeeChangesEndpointModel, (series_ticker = "KXBTCD",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSeriesFeeChangesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/fee_changes";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "show_historical", model.show_historical);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetMarketsEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketsEndpointModel

Build the endpoint model for the Kalshi `GET /markets` endpoint from `data`, and check every value.
This endpoint returns the markets that match a filter, one row per market.

### Arguments
- `model::Type{MyKalshiGetMarketsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of markets on one page, between `0` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `event_ticker::String` (optional): restrict the result to the markets of one event.
    - `series_ticker::String` (optional): restrict the result to the markets of one series.
    - `status::String` (optional): restrict by status: `"unopened"`, `"open"`, `"paused"`, `"closed"`, or `"settled"`.
    - `tickers::String` (optional): a comma separated list of market tickers.
    - `min_created_ts::Int64` (optional): the earliest creation time, as a unix timestamp in seconds.
    - `max_created_ts::Int64` (optional): the latest creation time, as a unix timestamp in seconds.
    - `min_updated_ts::Int64` (optional): the earliest update time, as a unix timestamp in seconds.
    - `max_updated_ts::Int64` (optional): the latest update time, as a unix timestamp in seconds.
    - `min_close_ts::Int64` (optional): the earliest close time, as a unix timestamp in seconds.
    - `max_close_ts::Int64` (optional): the latest close time, as a unix timestamp in seconds.
    - `min_settled_ts::Int64` (optional): the earliest settlement time, as a unix timestamp in seconds.
    - `max_settled_ts::Int64` (optional): the latest settlement time, as a unix timestamp in seconds.
    - `mve_filter::String` (optional): restrict by multivariate event (combo) markets: `"only"` returns only those markets, and `"exclude"` leaves them out.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetMarketsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetMarketsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetMarketsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetMarketsEndpointModel}, data::NamedTuple)::MyKalshiGetMarketsEndpointModel

    name = "MyKalshiGetMarketsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.tickers = _optional_value(data, :tickers, String, name);
    endpoint.min_created_ts = _optional_value(data, :min_created_ts, Int64, name);
    endpoint.max_created_ts = _optional_value(data, :max_created_ts, Int64, name);
    endpoint.min_updated_ts = _optional_value(data, :min_updated_ts, Int64, name);
    endpoint.max_updated_ts = _optional_value(data, :max_updated_ts, Int64, name);
    endpoint.min_close_ts = _optional_value(data, :min_close_ts, Int64, name);
    endpoint.max_close_ts = _optional_value(data, :max_close_ts, Int64, name);
    endpoint.min_settled_ts = _optional_value(data, :min_settled_ts, Int64, name);
    endpoint.max_settled_ts = _optional_value(data, :max_settled_ts, Int64, name);
    endpoint.mve_filter = _optional_value(data, :mve_filter, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketsEndpointModel) -> String

Build the URL string for the `/markets` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the markets that match a filter, one row per market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketsEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_markets_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "min_created_ts", model.min_created_ts);
    _add_query_parameter!(options, "max_created_ts", model.max_created_ts);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);
    _add_query_parameter!(options, "max_updated_ts", model.max_updated_ts);
    _add_query_parameter!(options, "min_close_ts", model.min_close_ts);
    _add_query_parameter!(options, "max_close_ts", model.max_close_ts);
    _add_query_parameter!(options, "min_settled_ts", model.min_settled_ts);
    _add_query_parameter!(options, "max_settled_ts", model.max_settled_ts);
    _add_query_parameter!(options, "mve_filter", model.mve_filter);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetMarketEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketEndpointModel

Build the endpoint model for the Kalshi `GET /markets/{ticker}` endpoint from `data`, and check every value.
This endpoint returns the description of one market: its title, status, prices, and volume.

### Arguments
- `model::Type{MyKalshiGetMarketEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker, e.g. `"KXBTCD-26DEC31-T100000"`.

### Returns
- `MyKalshiGetMarketEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMarketEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",));
```
"""
function build(model::Type{MyKalshiGetMarketEndpointModel}, data::NamedTuple)::MyKalshiGetMarketEndpointModel

    name = "MyKalshiGetMarketEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketEndpointModel) -> String

Build the URL string for the `/markets/{ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the description of one market: its title, status, prices, and volume.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/<ticker>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",));
request_url = url(client, model);
table = api(client, model; handler = process_market_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/$(ticker)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetMarketOrderbookEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketOrderbookEndpointModel

Build the endpoint model for the Kalshi `GET /markets/{ticker}/orderbook` endpoint from `data`, and check every value.
This endpoint returns the resting orders of one market, by price level, as they stand now.

### Arguments
- `model::Type{MyKalshiGetMarketOrderbookEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker, e.g. `"KXBTCD-26DEC31-T100000"`.
    - `depth::Int64` (optional): the number of price levels on each side, between `0` and `100`. A depth of `0`, or leaving the key out, returns all levels.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetMarketOrderbookEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a value outside the range or the list given for its key, or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMarketOrderbookEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000", depth = 10));
```
"""
function build(model::Type{MyKalshiGetMarketOrderbookEndpointModel}, data::NamedTuple)::MyKalshiGetMarketOrderbookEndpointModel

    name = "MyKalshiGetMarketOrderbookEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.depth = _optional_value(data, :depth, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketOrderbookEndpointModel) -> String

Build the URL string for the `/markets/{ticker}/orderbook` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the resting orders of one market, by price level, as they stand now.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketOrderbookEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/<ticker>/orderbook"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketOrderbookEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000", depth = 10));
request_url = url(client, model);
table = api(client, model; handler = process_orderbook_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketOrderbookEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/$(ticker)/orderbook";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "depth", model.depth);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetMarketOrderbooksEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketOrderbooksEndpointModel

Build the endpoint model for the Kalshi `GET /markets/orderbooks` endpoint from `data`, and check every value.
This endpoint returns the order books of several markets in one call.

### Arguments
- `model::Type{MyKalshiGetMarketOrderbooksEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `tickers::String` (required): a comma separated list of market tickers.

### Returns
- `MyKalshiGetMarketOrderbooksEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiGetMarketOrderbooksEndpointModel, (
    tickers = "KXBTCD-26DEC31-T100000,KXBTCD-26DEC31-T110000",));
```
"""
function build(model::Type{MyKalshiGetMarketOrderbooksEndpointModel}, data::NamedTuple)::MyKalshiGetMarketOrderbooksEndpointModel

    name = "MyKalshiGetMarketOrderbooksEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.tickers = _required_value(data, :tickers, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketOrderbooksEndpointModel) -> String

Build the URL string for the `/markets/orderbooks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the order books of several markets in one call.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketOrderbooksEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/orderbooks"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketOrderbooksEndpointModel, (
    tickers = "KXBTCD-26DEC31-T100000,KXBTCD-26DEC31-T110000",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketOrderbooksEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/orderbooks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "tickers", model.tickers);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetTradesEndpointModel}, data::NamedTuple) -> MyKalshiGetTradesEndpointModel

Build the endpoint model for the Kalshi `GET /markets/trades` endpoint from `data`, and check every value.
This endpoint returns the public trade tape: every trade the exchange has printed.

### Arguments
- `model::Type{MyKalshiGetTradesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of trades on one page, between `0` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `ticker::String` (optional): restrict the result to one market.
    - `min_ts::Int64` (optional): the earliest trade time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest trade time, as a unix timestamp in seconds.
    - `is_block_trade::Bool` (optional): set to `true` for only block trades, and to `false` for only ordinary trades.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetTradesEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetTradesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetTradesEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetTradesEndpointModel}, data::NamedTuple)::MyKalshiGetTradesEndpointModel

    name = "MyKalshiGetTradesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.is_block_trade = _optional_value(data, :is_block_trade, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetTradesEndpointModel) -> String

Build the URL string for the `/markets/trades` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the public trade tape: every trade the exchange has printed.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetTradesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/trades"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetTradesEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_trades_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetTradesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/trades";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "is_block_trade", model.is_block_trade);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetMarketCandlesticksEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketCandlesticksEndpointModel

Build the endpoint model for the Kalshi `GET /series/{series_ticker}/markets/{ticker}/candlesticks` endpoint from `data`, and check every value.
This endpoint returns the price history of one market, aggregated into fixed intervals.

### Arguments
- `model::Type{MyKalshiGetMarketCandlesticksEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `series_ticker::String` (required): the series ticker of the market, e.g. `"KXBTCD"`.
    - `ticker::String` (required): the market ticker, e.g. `"KXBTCD-26DEC31-T100000"`.
    - `start_ts::Int64` (required): the first interval to return, as a unix timestamp in seconds.
    - `end_ts::Int64` (required): the last interval to return, as a unix timestamp in seconds.
    - `period_interval::Int64` (required): the length of one interval in minutes: `1`, `60`, or `1440`.
    - `include_latest_before_start::Bool` (optional): whether to prepend the last interval before `start_ts`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetMarketCandlesticksEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a value outside the range or the list given for its key, a range of time that ends before it starts, or a `series_ticker` or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMarketCandlesticksEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31-T100000", start_ts = 1_790_000_000,
    end_ts = 1_790_086_400, period_interval = 60));
```
"""
function build(model::Type{MyKalshiGetMarketCandlesticksEndpointModel}, data::NamedTuple)::MyKalshiGetMarketCandlesticksEndpointModel

    name = "MyKalshiGetMarketCandlesticksEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.series_ticker = _required_value(data, :series_ticker, String, name);
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.start_ts = _required_value(data, :start_ts, Int64, name);
    endpoint.end_ts = _required_value(data, :end_ts, Int64, name);
    endpoint.period_interval = _required_value(data, :period_interval, Int64, name);
    endpoint.include_latest_before_start = _optional_value(data, :include_latest_before_start, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}/markets/{ticker}/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the price history of one market, aggregated into fixed intervals.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketCandlesticksEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>/markets/<ticker>/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketCandlesticksEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31-T100000", start_ts = 1_790_000_000,
    end_ts = 1_790_086_400, period_interval = 60));
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    series_ticker = HTTP.escapeuri(model.series_ticker);
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)/markets/$(ticker)/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);
    _add_query_parameter!(options, "include_latest_before_start", model.include_latest_before_start);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiBatchGetMarketCandlesticksEndpointModel}, data::NamedTuple) -> MyKalshiBatchGetMarketCandlesticksEndpointModel

Build the endpoint model for the Kalshi `GET /markets/candlesticks` endpoint from `data`, and check every value.
This endpoint returns the price history of several markets in one call.

### Arguments
- `model::Type{MyKalshiBatchGetMarketCandlesticksEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `market_tickers::String` (required): a comma separated list of market tickers.
    - `start_ts::Int64` (required): the first interval to return, as a unix timestamp in seconds.
    - `end_ts::Int64` (required): the last interval to return, as a unix timestamp in seconds.
    - `period_interval::Int64` (required): the length of one interval in minutes, at least `1`.
    - `include_latest_before_start::Bool` (optional): whether to prepend the last interval before `start_ts`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiBatchGetMarketCandlesticksEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiBatchGetMarketCandlesticksEndpointModel, (
    market_tickers = "KXBTCD-26DEC31-T100000,KXBTCD-26DEC31-T110000",
    start_ts = 1_790_000_000, end_ts = 1_790_086_400, period_interval = 60));
```
"""
function build(model::Type{MyKalshiBatchGetMarketCandlesticksEndpointModel}, data::NamedTuple)::MyKalshiBatchGetMarketCandlesticksEndpointModel

    name = "MyKalshiBatchGetMarketCandlesticksEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.market_tickers = _required_value(data, :market_tickers, String, name);
    endpoint.start_ts = _required_value(data, :start_ts, Int64, name);
    endpoint.end_ts = _required_value(data, :end_ts, Int64, name);
    endpoint.period_interval = _required_value(data, :period_interval, Int64, name);
    endpoint.include_latest_before_start = _optional_value(data, :include_latest_before_start, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiBatchGetMarketCandlesticksEndpointModel) -> String

Build the URL string for the `/markets/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the price history of several markets in one call.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiBatchGetMarketCandlesticksEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiBatchGetMarketCandlesticksEndpointModel, (
    market_tickers = "KXBTCD-26DEC31-T100000,KXBTCD-26DEC31-T110000",
    start_ts = 1_790_000_000, end_ts = 1_790_086_400, period_interval = 60));
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiBatchGetMarketCandlesticksEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "market_tickers", model.market_tickers);
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);
    _add_query_parameter!(options, "include_latest_before_start", model.include_latest_before_start);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetSeriesListEndpointModel}, data::NamedTuple) -> MyKalshiGetSeriesListEndpointModel

Build the endpoint model for the Kalshi `GET /series` endpoint from `data`, and check every value.
This endpoint returns the series that match a filter, one row per series.

### Arguments
- `model::Type{MyKalshiGetSeriesListEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `category::String` (optional): restrict the result to one category, e.g. `"Economics"`.
    - `tags::String` (optional): a comma separated list of tags.
    - `include_product_metadata::Bool` (optional): whether to add the product metadata of each series.
    - `include_volume::Bool` (optional): whether to add the traded volume of each series.
    - `min_updated_ts::Int64` (optional): the earliest update time, as a unix timestamp in seconds.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetSeriesListEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetSeriesListEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text or a negative number.

### Example
```julia
model = build(MyKalshiGetSeriesListEndpointModel, (category = "Economics",));
```
"""
function build(model::Type{MyKalshiGetSeriesListEndpointModel}, data::NamedTuple)::MyKalshiGetSeriesListEndpointModel

    name = "MyKalshiGetSeriesListEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.category = _optional_value(data, :category, String, name);
    endpoint.tags = _optional_value(data, :tags, String, name);
    endpoint.include_product_metadata = _optional_value(data, :include_product_metadata, Bool, name);
    endpoint.include_volume = _optional_value(data, :include_volume, Bool, name);
    endpoint.min_updated_ts = _optional_value(data, :min_updated_ts, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSeriesListEndpointModel) -> String

Build the URL string for the `/series` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the series that match a filter, one row per series.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSeriesListEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSeriesListEndpointModel, (category = "Economics",));
request_url = url(client, model);
table = api(client, model; handler = process_series_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSeriesListEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "category", model.category);
    _add_query_parameter!(options, "tags", model.tags);
    _add_query_parameter!(options, "include_product_metadata", model.include_product_metadata);
    _add_query_parameter!(options, "include_volume", model.include_volume);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetSeriesEndpointModel}, data::NamedTuple) -> MyKalshiGetSeriesEndpointModel

Build the endpoint model for the Kalshi `GET /series/{series_ticker}` endpoint from `data`, and check every value.
This endpoint returns the description of one series: its title, category, and settlement rules.

### Arguments
- `model::Type{MyKalshiGetSeriesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `series_ticker::String` (required): the series ticker, e.g. `"KXBTCD"`.
    - `include_volume::Bool` (optional): whether to add the traded volume of the series.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetSeriesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `series_ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetSeriesEndpointModel, (series_ticker = "KXBTCD",));
```
"""
function build(model::Type{MyKalshiGetSeriesEndpointModel}, data::NamedTuple)::MyKalshiGetSeriesEndpointModel

    name = "MyKalshiGetSeriesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.series_ticker = _required_value(data, :series_ticker, String, name);
    endpoint.include_volume = _optional_value(data, :include_volume, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSeriesEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the description of one series: its title, category, and settlement rules.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSeriesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSeriesEndpointModel, (series_ticker = "KXBTCD",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSeriesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    series_ticker = HTTP.escapeuri(model.series_ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "include_volume", model.include_volume);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetEventsEndpointModel}, data::NamedTuple) -> MyKalshiGetEventsEndpointModel

Build the endpoint model for the Kalshi `GET /events` endpoint from `data`, and check every value.
This endpoint returns the events that match a filter, one row per event.

### Arguments
- `model::Type{MyKalshiGetEventsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of events on one page, between `1` and `200`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `status::String` (optional): restrict by status: `"unopened"`, `"open"`, `"closed"`, or `"settled"`.
    - `series_ticker::String` (optional): restrict the result to the events of one series.
    - `tickers::String` (optional): a comma separated list of event tickers.
    - `with_nested_markets::Bool` (optional): whether to nest each event's markets inside the event.
    - `with_milestones::Bool` (optional): whether to add the milestones related to each event.
    - `min_close_ts::Int64` (optional): the earliest close time, as a unix timestamp in seconds.
    - `min_updated_ts::Int64` (optional): the earliest update time, as a unix timestamp in seconds.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetEventsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetEventsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetEventsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetEventsEndpointModel}, data::NamedTuple)::MyKalshiGetEventsEndpointModel

    name = "MyKalshiGetEventsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.tickers = _optional_value(data, :tickers, String, name);
    endpoint.with_nested_markets = _optional_value(data, :with_nested_markets, Bool, name);
    endpoint.with_milestones = _optional_value(data, :with_milestones, Bool, name);
    endpoint.min_close_ts = _optional_value(data, :min_close_ts, Int64, name);
    endpoint.min_updated_ts = _optional_value(data, :min_updated_ts, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventsEndpointModel) -> String

Build the URL string for the `/events` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the events that match a filter, one row per event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventsEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_events_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "with_nested_markets", model.with_nested_markets);
    _add_query_parameter!(options, "with_milestones", model.with_milestones);
    _add_query_parameter!(options, "min_close_ts", model.min_close_ts);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetEventEndpointModel}, data::NamedTuple) -> MyKalshiGetEventEndpointModel

Build the endpoint model for the Kalshi `GET /events/{event_ticker}` endpoint from `data`, and check every value.
This endpoint returns the description of one event, and optionally its markets.

### Arguments
- `model::Type{MyKalshiGetEventEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `event_ticker::String` (required): the event ticker, e.g. `"KXBTCD-26DEC31"`.
    - `with_nested_markets::Bool` (optional): whether to nest the event's markets inside the event.
    - `exclude_markets::Bool` (optional): whether to omit the markets entirely.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetEventEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `event_ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetEventEndpointModel, (event_ticker = "KXBTCD-26DEC31",));
```
"""
function build(model::Type{MyKalshiGetEventEndpointModel}, data::NamedTuple)::MyKalshiGetEventEndpointModel

    name = "MyKalshiGetEventEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.event_ticker = _required_value(data, :event_ticker, String, name);
    endpoint.with_nested_markets = _optional_value(data, :with_nested_markets, Bool, name);
    endpoint.exclude_markets = _optional_value(data, :exclude_markets, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventEndpointModel) -> String

Build the URL string for the `/events/{event_ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the description of one event, and optionally its markets.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/<event_ticker>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventEndpointModel, (event_ticker = "KXBTCD-26DEC31",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    event_ticker = HTTP.escapeuri(model.event_ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/$(event_ticker)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "with_nested_markets", model.with_nested_markets);
    _add_query_parameter!(options, "exclude_markets", model.exclude_markets);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetEventMetadataEndpointModel}, data::NamedTuple) -> MyKalshiGetEventMetadataEndpointModel

Build the endpoint model for the Kalshi `GET /events/{event_ticker}/metadata` endpoint from `data`, and check every value.
This endpoint returns the metadata of one event, such as its image and settlement sources.

### Arguments
- `model::Type{MyKalshiGetEventMetadataEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `event_ticker::String` (required): the event ticker, e.g. `"KXBTCD-26DEC31"`.

### Returns
- `MyKalshiGetEventMetadataEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `event_ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetEventMetadataEndpointModel, (event_ticker = "KXBTCD-26DEC31",));
```
"""
function build(model::Type{MyKalshiGetEventMetadataEndpointModel}, data::NamedTuple)::MyKalshiGetEventMetadataEndpointModel

    name = "MyKalshiGetEventMetadataEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.event_ticker = _required_value(data, :event_ticker, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventMetadataEndpointModel) -> String

Build the URL string for the `/events/{event_ticker}/metadata` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the metadata of one event, such as its image and settlement sources.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventMetadataEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/<event_ticker>/metadata"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventMetadataEndpointModel, (event_ticker = "KXBTCD-26DEC31",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventMetadataEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    event_ticker = HTTP.escapeuri(model.event_ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/$(event_ticker)/metadata";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetEventFeeChangesEndpointModel}, data::NamedTuple) -> MyKalshiGetEventFeeChangesEndpointModel

Build the endpoint model for the Kalshi `GET /events/fee_changes` endpoint from `data`, and check every value.
This endpoint returns announced and historical fee changes, by event.

### Arguments
- `model::Type{MyKalshiGetEventFeeChangesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `event_ticker::String` (optional): restrict the result to one event.
    - `limit::Int64` (optional): the largest number of fee changes on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetEventFeeChangesEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetEventFeeChangesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetEventFeeChangesEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetEventFeeChangesEndpointModel}, data::NamedTuple)::MyKalshiGetEventFeeChangesEndpointModel

    name = "MyKalshiGetEventFeeChangesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventFeeChangesEndpointModel) -> String

Build the URL string for the `/events/fee_changes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns announced and historical fee changes, by event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventFeeChangesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/fee_changes"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventFeeChangesEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventFeeChangesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/fee_changes";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetMultivariateEventsEndpointModel}, data::NamedTuple) -> MyKalshiGetMultivariateEventsEndpointModel

Build the endpoint model for the Kalshi `GET /events/multivariate` endpoint from `data`, and check every value.
This endpoint returns the multivariate events that match a filter.

### Arguments
- `model::Type{MyKalshiGetMultivariateEventsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of events on one page, between `1` and `200`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `series_ticker::String` (optional): restrict the result to the events of one series.
    - `collection_ticker::String` (optional): restrict the result to one multivariate collection.
    - `tickers::String` (optional): a comma separated list of event tickers.
    - `with_nested_markets::Bool` (optional): whether to nest each event's markets inside the event.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetMultivariateEventsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetMultivariateEventsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetMultivariateEventsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetMultivariateEventsEndpointModel}, data::NamedTuple)::MyKalshiGetMultivariateEventsEndpointModel

    name = "MyKalshiGetMultivariateEventsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.collection_ticker = _optional_value(data, :collection_ticker, String, name);
    endpoint.tickers = _optional_value(data, :tickers, String, name);
    endpoint.with_nested_markets = _optional_value(data, :with_nested_markets, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMultivariateEventsEndpointModel) -> String

Build the URL string for the `/events/multivariate` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the multivariate events that match a filter.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMultivariateEventsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/multivariate"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMultivariateEventsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMultivariateEventsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/multivariate";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "collection_ticker", model.collection_ticker);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "with_nested_markets", model.with_nested_markets);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetMarketCandlesticksByEventEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketCandlesticksByEventEndpointModel

Build the endpoint model for the Kalshi `GET /series/{series_ticker}/events/{ticker}/candlesticks` endpoint from `data`, and check every value.
This endpoint returns the price history of every market in one event.

### Arguments
- `model::Type{MyKalshiGetMarketCandlesticksByEventEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `series_ticker::String` (required): the series ticker of the event, e.g. `"KXBTCD"`.
    - `ticker::String` (required): the event ticker, e.g. `"KXBTCD-26DEC31"`.
    - `start_ts::Int64` (required): the first interval to return, as a unix timestamp in seconds.
    - `end_ts::Int64` (required): the last interval to return, as a unix timestamp in seconds.
    - `period_interval::Int64` (required): the length of one interval in minutes: `1`, `60`, or `1440`.

### Returns
- `MyKalshiGetMarketCandlesticksByEventEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a value outside the range or the list given for its key, a range of time that ends before it starts, or a `series_ticker` or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMarketCandlesticksByEventEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31", start_ts = 1_790_000_000,
    end_ts = 1_790_086_400, period_interval = 60));
```
"""
function build(model::Type{MyKalshiGetMarketCandlesticksByEventEndpointModel}, data::NamedTuple)::MyKalshiGetMarketCandlesticksByEventEndpointModel

    name = "MyKalshiGetMarketCandlesticksByEventEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.series_ticker = _required_value(data, :series_ticker, String, name);
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.start_ts = _required_value(data, :start_ts, Int64, name);
    endpoint.end_ts = _required_value(data, :end_ts, Int64, name);
    endpoint.period_interval = _required_value(data, :period_interval, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksByEventEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}/events/{ticker}/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the price history of every market in one event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketCandlesticksByEventEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>/events/<ticker>/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketCandlesticksByEventEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31", start_ts = 1_790_000_000,
    end_ts = 1_790_086_400, period_interval = 60));
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksByEventEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    series_ticker = HTTP.escapeuri(model.series_ticker);
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)/events/$(ticker)/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetEventForecastPercentilesHistoryEndpointModel}, data::NamedTuple) -> MyKalshiGetEventForecastPercentilesHistoryEndpointModel

Build the endpoint model for the Kalshi `GET /series/{series_ticker}/events/{ticker}/forecast_percentile_history` endpoint from `data`, and check every value.
This endpoint returns the history of the forecast percentiles of one event.

### Arguments
- `model::Type{MyKalshiGetEventForecastPercentilesHistoryEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `series_ticker::String` (required): the series ticker of the event, e.g. `"KXBTCD"`.
    - `ticker::String` (required): the event ticker, e.g. `"KXBTCD-26DEC31"`.
    - `percentiles::String` (required): a comma separated list of percentiles, e.g. `"10,50,90"`.
    - `start_ts::Int64` (required): the first interval to return, as a unix timestamp in seconds.
    - `end_ts::Int64` (required): the last interval to return, as a unix timestamp in seconds.
    - `period_interval::Int64` (required): the length of one interval in minutes: `0`, `1`, `60`, or `1440`.

### Returns
- `MyKalshiGetEventForecastPercentilesHistoryEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, a range of time that ends before it starts, or a `series_ticker` or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31", percentiles = "10,50,90",
    start_ts = 1_790_000_000, end_ts = 1_790_086_400, period_interval = 60));
```
"""
function build(model::Type{MyKalshiGetEventForecastPercentilesHistoryEndpointModel}, data::NamedTuple)::MyKalshiGetEventForecastPercentilesHistoryEndpointModel

    name = "MyKalshiGetEventForecastPercentilesHistoryEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.series_ticker = _required_value(data, :series_ticker, String, name);
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.percentiles = _required_value(data, :percentiles, String, name);
    endpoint.start_ts = _required_value(data, :start_ts, Int64, name);
    endpoint.end_ts = _required_value(data, :end_ts, Int64, name);
    endpoint.period_interval = _required_value(data, :period_interval, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}/events/{ticker}/forecast_percentile_history` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the history of the forecast percentiles of one event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>/events/<ticker>/forecast_percentile_history"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31", percentiles = "10,50,90",
    start_ts = 1_790_000_000, end_ts = 1_790_086_400, period_interval = 60));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    series_ticker = HTTP.escapeuri(model.series_ticker);
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)/events/$(ticker)/forecast_percentile_history";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "percentiles", model.percentiles);
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetHistoricalCutoffEndpointModel}, data::NamedTuple) -> MyKalshiGetHistoricalCutoffEndpointModel

Build the endpoint model for the Kalshi `GET /historical/cutoff` endpoint.
This endpoint returns the timestamp before which the historical endpoints are authoritative.

### Arguments
- `model::Type{MyKalshiGetHistoricalCutoffEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetHistoricalCutoffEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetHistoricalCutoffEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetHistoricalCutoffEndpointModel);
```
"""
function build(model::Type{MyKalshiGetHistoricalCutoffEndpointModel}, data::NamedTuple)::MyKalshiGetHistoricalCutoffEndpointModel

    name = "MyKalshiGetHistoricalCutoffEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalCutoffEndpointModel) -> String

Build the URL string for the `/historical/cutoff` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the timestamp before which the historical endpoints are authoritative.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalCutoffEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/cutoff"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetHistoricalCutoffEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalCutoffEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/cutoff";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetHistoricalMarketsEndpointModel}, data::NamedTuple) -> MyKalshiGetHistoricalMarketsEndpointModel

Build the endpoint model for the Kalshi `GET /historical/markets` endpoint from `data`, and check every value.
This endpoint returns settled markets from the historical archive.

### Arguments
- `model::Type{MyKalshiGetHistoricalMarketsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of markets on one page, between `0` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `tickers::String` (optional): a comma separated list of market tickers.
    - `event_ticker::String` (optional): restrict the result to the markets of one event.
    - `series_ticker::String` (optional): restrict the result to the markets of one series.
    - `mve_filter::String` (optional): leave the multivariate event (combo) markets out of the result. The only value is `"exclude"`.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetHistoricalMarketsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetHistoricalMarketsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetHistoricalMarketsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetHistoricalMarketsEndpointModel}, data::NamedTuple)::MyKalshiGetHistoricalMarketsEndpointModel

    name = "MyKalshiGetHistoricalMarketsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.tickers = _optional_value(data, :tickers, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.mve_filter = _optional_value(data, :mve_filter, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalMarketsEndpointModel) -> String

Build the URL string for the `/historical/markets` endpoint of the Kalshi API.
An HTTP GET call to this URL returns settled markets from the historical archive.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalMarketsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/markets"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetHistoricalMarketsEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_markets_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalMarketsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/markets";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "mve_filter", model.mve_filter);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetHistoricalMarketEndpointModel}, data::NamedTuple) -> MyKalshiGetHistoricalMarketEndpointModel

Build the endpoint model for the Kalshi `GET /historical/markets/{ticker}` endpoint from `data`, and check every value.
This endpoint returns one settled market from the historical archive.

### Arguments
- `model::Type{MyKalshiGetHistoricalMarketEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker, e.g. `"KXBTCD-25DEC31-T100000"`.

### Returns
- `MyKalshiGetHistoricalMarketEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetHistoricalMarketEndpointModel, (
    ticker = "KXBTCD-25DEC31-T100000",));
```
"""
function build(model::Type{MyKalshiGetHistoricalMarketEndpointModel}, data::NamedTuple)::MyKalshiGetHistoricalMarketEndpointModel

    name = "MyKalshiGetHistoricalMarketEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalMarketEndpointModel) -> String

Build the URL string for the `/historical/markets/{ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one settled market from the historical archive.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/markets/<ticker>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetHistoricalMarketEndpointModel, (
    ticker = "KXBTCD-25DEC31-T100000",));
request_url = url(client, model);
table = api(client, model; handler = process_market_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalMarketEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/markets/$(ticker)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetMarketCandlesticksHistoricalEndpointModel}, data::NamedTuple) -> MyKalshiGetMarketCandlesticksHistoricalEndpointModel

Build the endpoint model for the Kalshi `GET /historical/markets/{ticker}/candlesticks` endpoint from `data`, and check every value.
This endpoint returns the archived price history of one settled market.

### Arguments
- `model::Type{MyKalshiGetMarketCandlesticksHistoricalEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker, e.g. `"KXBTCD-25DEC31-T100000"`.
    - `start_ts::Int64` (required): the first interval to return, as a unix timestamp in seconds.
    - `end_ts::Int64` (required): the last interval to return, as a unix timestamp in seconds.
    - `period_interval::Int64` (required): the length of one interval in minutes: `1`, `60`, or `1440`.

### Returns
- `MyKalshiGetMarketCandlesticksHistoricalEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a value outside the range or the list given for its key, a range of time that ends before it starts, or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMarketCandlesticksHistoricalEndpointModel, (
    ticker = "KXBTCD-25DEC31-T100000", start_ts = 1_790_000_000, end_ts = 1_790_086_400,
    period_interval = 60));
```
"""
function build(model::Type{MyKalshiGetMarketCandlesticksHistoricalEndpointModel}, data::NamedTuple)::MyKalshiGetMarketCandlesticksHistoricalEndpointModel

    name = "MyKalshiGetMarketCandlesticksHistoricalEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.start_ts = _required_value(data, :start_ts, Int64, name);
    endpoint.end_ts = _required_value(data, :end_ts, Int64, name);
    endpoint.period_interval = _required_value(data, :period_interval, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel) -> String

Build the URL string for the `/historical/markets/{ticker}/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the archived price history of one settled market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/markets/<ticker>/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMarketCandlesticksHistoricalEndpointModel, (
    ticker = "KXBTCD-25DEC31-T100000", start_ts = 1_790_000_000, end_ts = 1_790_086_400,
    period_interval = 60));
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/markets/$(ticker)/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetTradesHistoricalEndpointModel}, data::NamedTuple) -> MyKalshiGetTradesHistoricalEndpointModel

Build the endpoint model for the Kalshi `GET /historical/trades` endpoint from `data`, and check every value.
This endpoint returns the archived public trade tape.

### Arguments
- `model::Type{MyKalshiGetTradesHistoricalEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (optional): restrict the result to one market.
    - `min_ts::Int64` (optional): the earliest trade time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest trade time, as a unix timestamp in seconds.
    - `limit::Int64` (optional): the largest number of trades on one page, between `0` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `is_block_trade::Bool` (optional): set to `true` for only block trades, and to `false` for only ordinary trades.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetTradesHistoricalEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetTradesHistoricalEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetTradesHistoricalEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetTradesHistoricalEndpointModel}, data::NamedTuple)::MyKalshiGetTradesHistoricalEndpointModel

    name = "MyKalshiGetTradesHistoricalEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.is_block_trade = _optional_value(data, :is_block_trade, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetTradesHistoricalEndpointModel) -> String

Build the URL string for the `/historical/trades` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the archived public trade tape.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetTradesHistoricalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/trades"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetTradesHistoricalEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_trades_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetTradesHistoricalEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/trades";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "is_block_trade", model.is_block_trade);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetHistoricalOrdersEndpointModel}, data::NamedTuple) -> MyKalshiGetHistoricalOrdersEndpointModel

Build the endpoint model for the Kalshi `GET /historical/orders` endpoint from `data`, and check every value.
This endpoint returns your archived orders.

### Arguments
- `model::Type{MyKalshiGetHistoricalOrdersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (optional): restrict the result to one market.
    - `min_ts::Int64` (optional): the earliest order time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest order time, as a unix timestamp in seconds.
    - `limit::Int64` (optional): the largest number of orders on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetHistoricalOrdersEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetHistoricalOrdersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetHistoricalOrdersEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetHistoricalOrdersEndpointModel}, data::NamedTuple)::MyKalshiGetHistoricalOrdersEndpointModel

    name = "MyKalshiGetHistoricalOrdersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalOrdersEndpointModel) -> String

Build the URL string for the `/historical/orders` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your archived orders.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetHistoricalOrdersEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_orders_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalOrdersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetFillsHistoricalEndpointModel}, data::NamedTuple) -> MyKalshiGetFillsHistoricalEndpointModel

Build the endpoint model for the Kalshi `GET /historical/fills` endpoint from `data`, and check every value.
This endpoint returns your archived fills.

### Arguments
- `model::Type{MyKalshiGetFillsHistoricalEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (optional): restrict the result to one market.
    - `min_ts::Int64` (optional): the earliest fill time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest fill time, as a unix timestamp in seconds.
    - `limit::Int64` (optional): the largest number of fills on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetFillsHistoricalEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetFillsHistoricalEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetFillsHistoricalEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetFillsHistoricalEndpointModel}, data::NamedTuple)::MyKalshiGetFillsHistoricalEndpointModel

    name = "MyKalshiGetFillsHistoricalEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFillsHistoricalEndpointModel) -> String

Build the URL string for the `/historical/fills` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your archived fills.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFillsHistoricalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/fills"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFillsHistoricalEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_fills_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFillsHistoricalEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/fills";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetHistoricalPositionsEndpointModel}, data::NamedTuple) -> MyKalshiGetHistoricalPositionsEndpointModel

Build the endpoint model for the Kalshi `GET /historical/positions` endpoint from `data`, and check every value.
This endpoint returns your archived positions.

### Arguments
- `model::Type{MyKalshiGetHistoricalPositionsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (optional): restrict the result to one market.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `limit::Int64` (optional): the largest number of positions on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetHistoricalPositionsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetHistoricalPositionsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetHistoricalPositionsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetHistoricalPositionsEndpointModel}, data::NamedTuple)::MyKalshiGetHistoricalPositionsEndpointModel

    name = "MyKalshiGetHistoricalPositionsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalPositionsEndpointModel) -> String

Build the URL string for the `/historical/positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your archived positions.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalPositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/positions"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetHistoricalPositionsEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_positions_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalPositionsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetBalanceEndpointModel}, data::NamedTuple) -> MyKalshiGetBalanceEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/balance` endpoint from `data`, and check every value.
This endpoint returns the cash balance of your account, in dollars.

### Arguments
- `model::Type{MyKalshiGetBalanceEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance to read.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetBalanceEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetBalanceEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds a negative number.

### Example
```julia
model = build(MyKalshiGetBalanceEndpointModel);
```
"""
function build(model::Type{MyKalshiGetBalanceEndpointModel}, data::NamedTuple)::MyKalshiGetBalanceEndpointModel

    name = "MyKalshiGetBalanceEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetBalanceEndpointModel) -> String

Build the URL string for the `/portfolio/balance` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the cash balance of your account, in dollars.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetBalanceEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/balance"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetBalanceEndpointModel);
request_url = url(client, model);
table = api(client, model; handler = process_balance_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetBalanceEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/balance";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetPositionsEndpointModel}, data::NamedTuple) -> MyKalshiGetPositionsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/positions` endpoint from `data`, and check every value.
This endpoint returns your positions, one row per market.

### Arguments
- `model::Type{MyKalshiGetPositionsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of positions on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `ticker::String` (optional): restrict the result to one market.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `count_filter::String` (optional): restrict by what is non zero, e.g. `"position"`.
    - `settlement_status::String` (optional): restrict by settlement status: `"unsettled"`, `"settled"`, or `"all"`.
    - `sort_by::String` (optional): sort the positions by event ticker. The only value is `"event_ticker"`.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance to read.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetPositionsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetPositionsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetPositionsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetPositionsEndpointModel}, data::NamedTuple)::MyKalshiGetPositionsEndpointModel

    name = "MyKalshiGetPositionsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.count_filter = _optional_value(data, :count_filter, String, name);
    endpoint.settlement_status = _optional_value(data, :settlement_status, String, name);
    endpoint.sort_by = _optional_value(data, :sort_by, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetPositionsEndpointModel) -> String

Build the URL string for the `/portfolio/positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your positions, one row per market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetPositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/positions"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetPositionsEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_positions_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetPositionsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "count_filter", model.count_filter);
    _add_query_parameter!(options, "settlement_status", model.settlement_status);
    _add_query_parameter!(options, "sort_by", model.sort_by);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetFillsEndpointModel}, data::NamedTuple) -> MyKalshiGetFillsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/fills` endpoint from `data`, and check every value.
This endpoint returns your fills, one row per fill.

### Arguments
- `model::Type{MyKalshiGetFillsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (optional): restrict the result to one market.
    - `order_id::String` (optional): restrict the result to the fills of one order.
    - `min_ts::Int64` (optional): the earliest fill time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest fill time, as a unix timestamp in seconds.
    - `limit::Int64` (optional): the largest number of fills on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance to read.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetFillsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetFillsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetFillsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetFillsEndpointModel}, data::NamedTuple)::MyKalshiGetFillsEndpointModel

    name = "MyKalshiGetFillsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.order_id = _optional_value(data, :order_id, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFillsEndpointModel) -> String

Build the URL string for the `/portfolio/fills` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your fills, one row per fill.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFillsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/fills"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFillsEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_fills_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFillsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/fills";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "order_id", model.order_id);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetSettlementsEndpointModel}, data::NamedTuple) -> MyKalshiGetSettlementsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/settlements` endpoint from `data`, and check every value.
This endpoint returns your settlements, one row per settled market.

### Arguments
- `model::Type{MyKalshiGetSettlementsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of settlements on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `ticker::String` (optional): restrict the result to one market.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `min_ts::Int64` (optional): the earliest settlement time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest settlement time, as a unix timestamp in seconds.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetSettlementsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetSettlementsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetSettlementsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetSettlementsEndpointModel}, data::NamedTuple)::MyKalshiGetSettlementsEndpointModel

    name = "MyKalshiGetSettlementsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSettlementsEndpointModel) -> String

Build the URL string for the `/portfolio/settlements` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your settlements, one row per settled market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSettlementsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/settlements"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSettlementsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSettlementsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/settlements";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetOrdersEndpointModel}, data::NamedTuple) -> MyKalshiGetOrdersEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/orders` endpoint from `data`, and check every value.
This endpoint returns your orders, one row per order.

### Arguments
- `model::Type{MyKalshiGetOrdersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (optional): restrict the result to one market.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `status::String` (optional): restrict by status, e.g. `"resting"`, `"canceled"`, `"executed"`.
    - `min_ts::Int64` (optional): the earliest order time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest order time, as a unix timestamp in seconds.
    - `limit::Int64` (optional): the largest number of orders on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance to read.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetOrdersEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetOrdersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetOrdersEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetOrdersEndpointModel}, data::NamedTuple)::MyKalshiGetOrdersEndpointModel

    name = "MyKalshiGetOrdersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/orders` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your orders, one row per order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetOrdersEndpointModel, (limit = 100,));
request_url = url(client, model);
table = api(client, model; handler = process_orders_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrdersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetOrderEndpointModel}, data::NamedTuple) -> MyKalshiGetOrderEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/orders/{order_id}` endpoint from `data`, and check every value.
This endpoint returns one of your orders.

### Arguments
- `model::Type{MyKalshiGetOrderEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_id::String` (required): the identifier the exchange gave the order.

### Returns
- `MyKalshiGetOrderEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `order_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetOrderEndpointModel}, data::NamedTuple)::MyKalshiGetOrderEndpointModel

    name = "MyKalshiGetOrderEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_id = _required_value(data, :order_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderEndpointModel) -> String

Build the URL string for the `/portfolio/orders/{order_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one of your orders.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders/<order_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
table = api(client, model; handler = process_orders_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_id = HTTP.escapeuri(model.order_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders/$(order_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetOrderQueuePositionsEndpointModel}, data::NamedTuple) -> MyKalshiGetOrderQueuePositionsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/orders/queue_positions` endpoint from `data`, and check every value.
This endpoint returns where each of your resting orders sits in its price queue.

### Arguments
- `model::Type{MyKalshiGetOrderQueuePositionsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `market_tickers::String` (optional): a comma separated list of market tickers.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `subaccount::Int64` (optional): the subaccount to read, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetOrderQueuePositionsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetOrderQueuePositionsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text or a negative number.

### Example
```julia
model = build(MyKalshiGetOrderQueuePositionsEndpointModel, (
    market_tickers = "KXBTCD-26DEC31-T100000,KXBTCD-26DEC31-T110000",));
```
"""
function build(model::Type{MyKalshiGetOrderQueuePositionsEndpointModel}, data::NamedTuple)::MyKalshiGetOrderQueuePositionsEndpointModel

    name = "MyKalshiGetOrderQueuePositionsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.market_tickers = _optional_value(data, :market_tickers, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionsEndpointModel) -> String

Build the URL string for the `/portfolio/orders/queue_positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns where each of your resting orders sits in its price queue.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderQueuePositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders/queue_positions"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetOrderQueuePositionsEndpointModel, (
    market_tickers = "KXBTCD-26DEC31-T100000,KXBTCD-26DEC31-T110000",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders/queue_positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "market_tickers", model.market_tickers);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetOrderQueuePositionEndpointModel}, data::NamedTuple) -> MyKalshiGetOrderQueuePositionEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/orders/{order_id}/queue_position` endpoint from `data`, and check every value.
This endpoint returns where one resting order sits in its price queue.

### Arguments
- `model::Type{MyKalshiGetOrderQueuePositionEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_id::String` (required): the identifier the exchange gave the order.

### Returns
- `MyKalshiGetOrderQueuePositionEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `order_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetOrderQueuePositionEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetOrderQueuePositionEndpointModel}, data::NamedTuple)::MyKalshiGetOrderQueuePositionEndpointModel

    name = "MyKalshiGetOrderQueuePositionEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_id = _required_value(data, :order_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionEndpointModel) -> String

Build the URL string for the `/portfolio/orders/{order_id}/queue_position` endpoint of the Kalshi API.
An HTTP GET call to this URL returns where one resting order sits in its price queue.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderQueuePositionEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders/<order_id>/queue_position"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetOrderQueuePositionEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_id = HTTP.escapeuri(model.order_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders/$(order_id)/queue_position";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCreateOrderEndpointModel}, data::NamedTuple) -> MyKalshiCreateOrderEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/events/orders` endpoint from `data`, and check every value.
This endpoint places one order and returns it.

The [`submit`](@ref) function builds this model for you, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiCreateOrderEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `payload::Dict{String,Any}` (required): the JSON body of the request, as a dictionary. The dictionary must hold the keys `"ticker"`, `"side"`, `"count"`, `"price"`, `"time_in_force"`, and `"self_trade_prevention_type"`.

### Returns
- `MyKalshiCreateOrderEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a payload without the keys it must hold.

### Example
```julia
payload = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross");
model = build(MyKalshiCreateOrderEndpointModel, (payload = payload,));
```
"""
function build(model::Type{MyKalshiCreateOrderEndpointModel}, data::NamedTuple)::MyKalshiCreateOrderEndpointModel

    name = "MyKalshiCreateOrderEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.payload = _required_value(data, :payload, Dict{String,Any}, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders` endpoint of the Kalshi API.
An HTTP POST call to this URL returns places one order and returns it.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
payload = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross");
model = build(MyKalshiCreateOrderEndpointModel, (payload = payload,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateOrderEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiBatchCreateOrdersEndpointModel}, data::NamedTuple) -> MyKalshiBatchCreateOrdersEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/events/orders/batched` endpoint from `data`, and check every value.
This endpoint places several orders in one request.

The [`submit`](@ref) function builds this model for you, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiBatchCreateOrdersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `payload::Dict{String,Any}` (required): the JSON body of the request, as a dictionary. The dictionary must hold an `"orders"` list of at least one order, and each order must hold the keys `"ticker"`, `"side"`, `"count"`, `"price"`, `"time_in_force"`, and `"self_trade_prevention_type"`.

### Returns
- `MyKalshiBatchCreateOrdersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a payload without the keys it must hold.

### Example
```julia
order = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross");
payload = Dict{String,Any}("orders" => [order]);
model = build(MyKalshiBatchCreateOrdersEndpointModel, (payload = payload,));
```
"""
function build(model::Type{MyKalshiBatchCreateOrdersEndpointModel}, data::NamedTuple)::MyKalshiBatchCreateOrdersEndpointModel

    name = "MyKalshiBatchCreateOrdersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.payload = _required_value(data, :payload, Dict{String,Any}, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiBatchCreateOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/batched` endpoint of the Kalshi API.
An HTTP POST call to this URL returns places several orders in one request.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiBatchCreateOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/batched"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
order = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross");
payload = Dict{String,Any}("orders" => [order]);
model = build(MyKalshiBatchCreateOrdersEndpointModel, (payload = payload,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiBatchCreateOrdersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/batched";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCancelOrderEndpointModel}, data::NamedTuple) -> MyKalshiCancelOrderEndpointModel

Build the endpoint model for the Kalshi `DELETE /portfolio/events/orders/{order_id}` endpoint from `data`, and check every value.
This endpoint cancels one resting order.

The [`cancel`](@ref) function builds this model for you, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiCancelOrderEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_id::String` (required): the identifier the exchange gave the order.
    - `market_ticker::String` (optional): the market of the order, which speeds up the cancel.
    - `subaccount::Int64` (optional): the subaccount of the order, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance of the order.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCancelOrderEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or an `order_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiCancelOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiCancelOrderEndpointModel}, data::NamedTuple)::MyKalshiCancelOrderEndpointModel

    name = "MyKalshiCancelOrderEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_id = _required_value(data, :order_id, String, name);
    endpoint.market_ticker = _optional_value(data, :market_ticker, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCancelOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/{order_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL returns cancels one resting order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCancelOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/<order_id>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCancelOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCancelOrderEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_id = HTTP.escapeuri(model.order_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/$(order_id)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "market_ticker", model.market_ticker);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiBatchCancelOrdersEndpointModel}, data::NamedTuple) -> MyKalshiBatchCancelOrdersEndpointModel

Build the endpoint model for the Kalshi `DELETE /portfolio/events/orders/batched` endpoint from `data`, and check every value.
This endpoint cancels several resting orders in one request.

### Arguments
- `model::Type{MyKalshiBatchCancelOrdersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `payload::Dict{String,Any}` (required): the JSON body of the request, as a dictionary. The dictionary must hold an `"orders"` list of at least one entry, and each entry must hold the key `"order_id"`.

### Returns
- `MyKalshiBatchCancelOrdersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a payload without the keys it must hold.

### Example
```julia
entry = Dict{String,Any}("order_id" => "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d");
payload = Dict{String,Any}("orders" => [entry]);
model = build(MyKalshiBatchCancelOrdersEndpointModel, (payload = payload,));
```
"""
function build(model::Type{MyKalshiBatchCancelOrdersEndpointModel}, data::NamedTuple)::MyKalshiBatchCancelOrdersEndpointModel

    name = "MyKalshiBatchCancelOrdersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.payload = _required_value(data, :payload, Dict{String,Any}, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiBatchCancelOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/batched` endpoint of the Kalshi API.
An HTTP DELETE call to this URL returns cancels several resting orders in one request.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiBatchCancelOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/batched"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
entry = Dict{String,Any}("order_id" => "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d");
payload = Dict{String,Any}("orders" => [entry]);
model = build(MyKalshiBatchCancelOrdersEndpointModel, (payload = payload,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiBatchCancelOrdersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/batched";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCancelAllOrdersEndpointModel}, data::NamedTuple) -> MyKalshiCancelAllOrdersEndpointModel

Build the endpoint model for the Kalshi `DELETE /portfolio/events/orders` endpoint from `data`, and check every value.
This endpoint cancels every resting order of the account.

The [`cancelall`](@ref) function builds this model for you, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiCancelAllOrdersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subaccount::Int64` (optional): the subaccount to clear, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiCancelAllOrdersEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiCancelAllOrdersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds a negative number.

### Example
```julia
model = build(MyKalshiCancelAllOrdersEndpointModel);
```
"""
function build(model::Type{MyKalshiCancelAllOrdersEndpointModel}, data::NamedTuple)::MyKalshiCancelAllOrdersEndpointModel

    name = "MyKalshiCancelAllOrdersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCancelAllOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders` endpoint of the Kalshi API.
An HTTP DELETE call to this URL returns cancels every resting order of the account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCancelAllOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCancelAllOrdersEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCancelAllOrdersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiAmendOrderEndpointModel}, data::NamedTuple) -> MyKalshiAmendOrderEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/events/orders/{order_id}/amend` endpoint from `data`, and check every value.
This endpoint changes the price or the size of a resting order.

The [`amend`](@ref) function builds this model for you, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiAmendOrderEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_id::String` (required): the identifier the exchange gave the order.
    - `subaccount::Int64` (optional): the subaccount of the order, when your account has more than one.
    - `payload::Dict{String,Any}` (required): the JSON body of the request, as a dictionary. The dictionary must hold the keys `"ticker"`, `"side"`, and `"count"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiAmendOrderEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a payload without the keys it must hold, or an `order_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
payload = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "price" => "0.4300", "count" => "1.00");
model = build(MyKalshiAmendOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", payload = payload));
```
"""
function build(model::Type{MyKalshiAmendOrderEndpointModel}, data::NamedTuple)::MyKalshiAmendOrderEndpointModel

    name = "MyKalshiAmendOrderEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_id = _required_value(data, :order_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.payload = _required_value(data, :payload, Dict{String,Any}, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiAmendOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/{order_id}/amend` endpoint of the Kalshi API.
An HTTP POST call to this URL returns changes the price or the size of a resting order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiAmendOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/<order_id>/amend"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
payload = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "price" => "0.4300", "count" => "1.00");
model = build(MyKalshiAmendOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", payload = payload));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiAmendOrderEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_id = HTTP.escapeuri(model.order_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/$(order_id)/amend";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiDecreaseOrderEndpointModel}, data::NamedTuple) -> MyKalshiDecreaseOrderEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/events/orders/{order_id}/decrease` endpoint from `data`, and check every value.
This endpoint reduces the remaining size of a resting order.

The [`decrease`](@ref) function builds this model for you, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiDecreaseOrderEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_id::String` (required): the identifier the exchange gave the order.
    - `subaccount::Int64` (optional): the subaccount of the order, when your account has more than one.
    - `payload::Dict{String,Any}` (required): the JSON body of the request, as a dictionary. The dictionary must hold exactly one of the keys `"reduce_by"` and `"reduce_to"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiDecreaseOrderEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a payload without the keys it must hold, or an `order_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
payload = Dict{String,Any}("reduce_by" => "1.00");
model = build(MyKalshiDecreaseOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", payload = payload));
```
"""
function build(model::Type{MyKalshiDecreaseOrderEndpointModel}, data::NamedTuple)::MyKalshiDecreaseOrderEndpointModel

    name = "MyKalshiDecreaseOrderEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_id = _required_value(data, :order_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.payload = _required_value(data, :payload, Dict{String,Any}, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDecreaseOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/{order_id}/decrease` endpoint of the Kalshi API.
An HTTP POST call to this URL returns reduces the remaining size of a resting order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDecreaseOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/<order_id>/decrease"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
payload = Dict{String,Any}("reduce_by" => "1.00");
model = build(MyKalshiDecreaseOrderEndpointModel, (
    order_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", payload = payload));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDecreaseOrderEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_id = HTTP.escapeuri(model.order_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/$(order_id)/decrease";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

# === THE build(...) AND url(...) METHODS OF THE ENDPOINT MODELS ABOVE HERE == #

# --- PUBLIC METHODS ABOVE HERE ----------------------------------------------------------------------------- #
