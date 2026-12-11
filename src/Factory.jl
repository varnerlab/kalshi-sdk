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
# An endpoint that sends a JSON body has a _request_body method beside its url
# method, which builds the body from the fields of the model. The order
# endpoints are the exception: they hold the whole body in a payload field,
# which the trading verbs in src/Trading.jl fill in.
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

    # a dictionary whose keys are all text, e.g. a request body -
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

    # a list of text, e.g. a list of identifiers -
    if (kind === Vector{String} && isa(value, AbstractVector) == true)

        items = String[];
        for (index, item) ∈ enumerate(value)
            if (isa(item, AbstractString) == false)
                throw(ArgumentError("$(name) got a $(key) list whose entry $(index) is " *
                    "$(repr(item)), of type $(typeof(item)). Every entry of $(key) is text."));
            end
            push!(items, String(item));
        end

        return items;
    end

    # a list of whole numbers, e.g. a list of percentiles -
    if (kind === Vector{Int64} && isa(value, AbstractVector) == true)

        items = Int64[];
        for (index, item) ∈ enumerate(value)
            if (isa(item, Integer) == false || isa(item, Bool) == true)
                throw(ArgumentError("$(name) got a $(key) list whose entry $(index) is " *
                    "$(repr(item)), of type $(typeof(item)). Every entry of $(key) is a whole number."));
            end
            push!(items, Int64(item));
        end

        return items;
    end

    # a list of dictionaries, e.g. the legs of a combo. Each entry is read the
    # way a single dictionary is read -
    if (kind === Vector{Dict{String,Any}} && isa(value, AbstractVector) == true)

        items = Dict{String,Any}[];
        for (index, item) ∈ enumerate(value)
            if (isa(item, AbstractDict) == false)
                throw(ArgumentError("$(name) got a $(key) list whose entry $(index) is " *
                    "$(repr(item)), of type $(typeof(item)). Every entry of $(key) is a dictionary."));
            end
            push!(items, _typed_value(item, Dict{String,Any}, key, name));
        end

        return items;
    end

    # the plain word for each kind, for the message -
    word = "a dictionary, Dict{String,Any}";
    if (kind === Vector{String})
        word = "a list of text, e.g. [\"a\", \"b\"]";
    elseif (kind === Vector{Int64})
        word = "a list of whole numbers, e.g. [1, 2]";
    elseif (kind === Vector{Dict{String,Any}})
        word = "a list of dictionaries";
    elseif (kind === String)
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

"""
    _assert_length(value::Union{Nothing,String}, high::Int64, field::String, name::String)

Return `value` when it holds at most `high` characters.

### Throws
- `ArgumentError`: when `value` holds more than `high` characters.
"""
function _assert_length(value::Union{Nothing,String}, high::Int64, field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (length(value) > high)
        throw(ArgumentError("$(name) got a $(field) of $(length(value)) characters. The exchange " *
            "takes a $(field) of at most $(high) characters."));
    end

    return value;
end

"""
    _assert_decimal_text(value::Union{Nothing,String}, field::String, name::String)

Return `value` when it is a number written as text, e.g. `"0.56"` or `"10"`.

The exchange takes a price, a dollar amount, and a count of contracts as text,
so that no digit is lost to floating point. The text holds digits, and at most
one decimal point with digits on both sides of it.

### Throws
- `ArgumentError`: when `value` is blank, or holds anything but digits and one decimal point.
"""
function _assert_decimal_text(value::Union{Nothing,String}, field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (isnothing(match(r"^[0-9]+(\.[0-9]+)?$", value)) == true)
        throw(ArgumentError("$(name) got $(field) = $(repr(value)). The $(field) key takes a " *
            "number written as text, e.g. \"0.56\" or \"10.00\"."));
    end

    return value;
end

"""
    _assert_date_text(value::Union{Nothing,String}, field::String, name::String)

Return `value` when it is a calendar date written as `YYYY-MM-DD`, e.g.
`"2026-12-31"`.

### Throws
- `ArgumentError`: when `value` is not written as `YYYY-MM-DD`, or names a day that does not exist, e.g. `"2026-02-30"`.
"""
function _assert_date_text(value::Union{Nothing,String}, field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    # the shape first: four digits, two digits, two digits -
    is_date = (isnothing(match(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$", value)) == false);

    # then the calendar: the month and the day must exist -
    if (is_date == true)
        is_date = (isnothing(tryparse(Date, value, dateformat"yyyy-mm-dd")) == false);
    end

    if (is_date == false)
        throw(ArgumentError("$(name) got $(field) = $(repr(value)). The $(field) key takes a " *
            "date written as YYYY-MM-DD, e.g. \"2026-12-31\"."));
    end

    return value;
end

"""
    _assert_items(value::Union{Nothing,Vector}, low::Int64, high::Int64, field::String, name::String)

Return the list `value` when it holds between `low` and `high` entries, both
included, and no entry is blank text.

### Throws
- `ArgumentError`: when `value` holds fewer than `low` or more than `high` entries, or an entry is blank text.
"""
function _assert_items(value::Union{Nothing,Vector}, low::Int64, high::Int64, field::String,
    name::String)

    if (isnothing(value) == true)
        return value;
    end

    if (length(value) < low || length(value) > high)
        throw(ArgumentError("$(name) got a $(field) list of $(length(value)) entries. The " *
            "exchange takes a $(field) list of $(low) to $(high) entries."));
    end

    for (index, item) ∈ enumerate(value)
        if (isa(item, String) == true && isempty(strip(item)) == true)
            throw(ArgumentError("$(name): entry $(index) of $(field) is blank."));
        end
    end

    return value;
end

"""
    _assert_items_between(value::Union{Nothing,Vector{Int64}}, low::Int64, high::Int64, field::String, name::String)

Return the list `value` when every entry is between `low` and `high`, both
included.

### Throws
- `ArgumentError`: when an entry is below `low` or above `high`.
"""
function _assert_items_between(value::Union{Nothing,Vector{Int64}}, low::Int64, high::Int64,
    field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    for (index, item) ∈ enumerate(value)
        if (item < low || item > high)
            throw(ArgumentError("$(name): entry $(index) of $(field) is $(item). Every entry of " *
                "$(field) is between $(low) and $(high)."));
        end
    end

    return value;
end

"""
    _assert_item_keys(value::Union{Nothing,Vector}, required::Vector{String}, field::String, name::String)

Return the list `value` when every entry is a dictionary that holds every key
in `required`.

### Throws
- `ArgumentError`: when a required key is missing from an entry of `value`.
"""
function _assert_item_keys(value::Union{Nothing,Vector}, required::Vector{String}, field::String,
    name::String)

    if (isnothing(value) == true)
        return value;
    end

    for (index, item) ∈ enumerate(value)
        _assert_body_keys(item, required, "entry $(index) of $(field)", name);
    end

    return value;
end

"""
    _assert_items_one_of(value::Union{Nothing,Vector}, allowed::Vector{String}, field::String, name::String)

Return the list `value` when every entry is one of the values in `allowed`.

### Throws
- `ArgumentError`: when an entry of `value` is not in `allowed`.
"""
function _assert_items_one_of(value::Union{Nothing,Vector}, allowed::Vector{String}, field::String,
    name::String)

    if (isnothing(value) == true)
        return value;
    end

    for (index, item) ∈ enumerate(value)
        _assert_one_of(item, allowed, "entry $(index) of $(field)", name);
    end

    return value;
end

"""
    _assert_dictionary_keys(value::Union{Nothing,Dict{String,Any}}, required::Vector{String}, field::String, name::String)

Return the dictionary `value` when it holds every key in `required`.

### Throws
- `ArgumentError`: when a required key is missing from `value`.
"""
function _assert_dictionary_keys(value::Union{Nothing,Dict{String,Any}}, required::Vector{String},
    field::String, name::String)

    if (isnothing(value) == true)
        return value;
    end

    _assert_body_keys(value, required, "the $(field) dictionary", name);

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

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.tickers, 1, 100, "tickers", name);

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

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.start_ts, 0, "start_ts", name);
    _assert_at_least(model.end_ts, 0, "end_ts", name);
    _assert_one_of(model.period_interval, [0, 1, 60, 1440], "period_interval", name);
    _assert_ordered(model.start_ts, model.end_ts, "start_ts", "end_ts", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.percentiles, 1, 10, "percentiles", name);
    _assert_items_between(model.percentiles, 0, 9999, "percentiles", name);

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

# GET /incentive_programs -
function _assert_endpoint(model::MyKalshiGetIncentiveProgramsEndpointModel)::MyKalshiGetIncentiveProgramsEndpointModel

    name = "MyKalshiGetIncentiveProgramsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.status, ["all", "active", "upcoming", "closed", "paid_out"], "status", name);
    _assert_one_of(model.type, ["all", "liquidity", "volume", "margin_maker_volume", "margin_taker_volume"], "type", name);
    _assert_text(model.incentive_description, "incentive_description", name);
    _assert_text(model.series_ticker, "series_ticker", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 10000, "limit", name);

    return model;
end

# GET /incentive_schedules -
function _assert_endpoint(model::MyKalshiGetIncentiveSchedulesEndpointModel)::MyKalshiGetIncentiveSchedulesEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /dlp_programs -
function _assert_endpoint(model::MyKalshiGetDlpProgramsEndpointModel)::MyKalshiGetDlpProgramsEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /search/tags_by_categories -
function _assert_endpoint(model::MyKalshiGetTagsForSeriesCategoriesEndpointModel)::MyKalshiGetTagsForSeriesCategoriesEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /search/filters_by_sport -
function _assert_endpoint(model::MyKalshiGetFiltersForSportsEndpointModel)::MyKalshiGetFiltersForSportsEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /multivariate_event_collections/{collection_ticker} -
function _assert_endpoint(model::MyKalshiGetMultivariateEventCollectionEndpointModel)::MyKalshiGetMultivariateEventCollectionEndpointModel

    name = "MyKalshiGetMultivariateEventCollectionEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.collection_ticker, "collection_ticker", name);

    return model;
end

# GET /multivariate_event_collections -
function _assert_endpoint(model::MyKalshiGetMultivariateEventCollectionsEndpointModel)::MyKalshiGetMultivariateEventCollectionsEndpointModel

    name = "MyKalshiGetMultivariateEventCollectionsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.status, ["unopened", "open", "closed"], "status", name);
    _assert_text(model.associated_event_ticker, "associated_event_ticker", name);
    _assert_text(model.series_ticker, "series_ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 200, "limit", name);

    return model;
end

# PUT /portfolio/positions/{ticker}/exit_trigger -
function _assert_endpoint(model::MyKalshiSetEventContractExitTriggerEndpointModel)::MyKalshiSetEventContractExitTriggerEndpointModel

    name = "MyKalshiSetEventContractExitTriggerEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.kind, ["bracket"], "kind", name);

    # text that holds a number or a date -
    _assert_decimal_text(model.stop_loss_price, "stop_loss_price", name);
    _assert_decimal_text(model.take_profit_price, "take_profit_price", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    # dictionaries: the keys that the exchange requires -
    _assert_dictionary_keys(model.slippage, ["unit", "value"], "slippage", name);

    return model;
end

# GET /portfolio/positions/{ticker}/exit_trigger -
function _assert_endpoint(model::MyKalshiGetEventContractExitTriggersEndpointModel)::MyKalshiGetEventContractExitTriggersEndpointModel

    name = "MyKalshiGetEventContractExitTriggersEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.kind, ["bracket"], "kind", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# DELETE /portfolio/positions/{ticker}/exit_trigger -
function _assert_endpoint(model::MyKalshiDeleteEventContractExitTriggerEndpointModel)::MyKalshiDeleteEventContractExitTriggerEndpointModel

    name = "MyKalshiDeleteEventContractExitTriggerEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.ticker, "ticker", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.kind, ["bracket"], "kind", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# POST /portfolio/intra_exchange_instance_transfer -
function _assert_endpoint(model::MyKalshiIntraExchangeInstanceTransferEndpointModel)::MyKalshiIntraExchangeInstanceTransferEndpointModel

    name = "MyKalshiIntraExchangeInstanceTransferEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.client_transfer_id, "client_transfer_id", name);
    _assert_one_of(model.source, ["event_contract", "margined"], "source", name);
    _assert_one_of(model.destination, ["event_contract", "margined"], "destination", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.amount, 1, "amount", name);
    _assert_between(model.source_exchange_shard, 0, 100, "source_exchange_shard", name);
    _assert_between(model.destination_exchange_shard, 0, 100, "destination_exchange_shard", name);
    _assert_at_least(model.source_subaccount, 0, "source_subaccount", name);
    _assert_at_least(model.destination_subaccount, 0, "destination_subaccount", name);

    return model;
end

# GET /portfolio/intra_exchange_instance_transfers -
function _assert_endpoint(model::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel)::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel

    name = "MyKalshiGetIntraExchangeInstanceTransfersEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 500, "limit", name);

    return model;
end

# GET /portfolio/intra_exchange_instance_transfers/{transfer_id} -
function _assert_endpoint(model::MyKalshiGetIntraExchangeInstanceTransferEndpointModel)::MyKalshiGetIntraExchangeInstanceTransferEndpointModel

    name = "MyKalshiGetIntraExchangeInstanceTransferEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.transfer_id, "transfer_id", name);

    return model;
end

# POST /portfolio/subaccounts -
function _assert_endpoint(model::MyKalshiCreateSubaccountEndpointModel)::MyKalshiCreateSubaccountEndpointModel

    name = "MyKalshiCreateSubaccountEndpointModel";
    _assert_built(model, name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# POST /portfolio/subaccounts/transfer -
function _assert_endpoint(model::MyKalshiApplySubaccountTransferEndpointModel)::MyKalshiApplySubaccountTransferEndpointModel

    name = "MyKalshiApplySubaccountTransferEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.client_transfer_id, "client_transfer_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.from_subaccount, 0, "from_subaccount", name);
    _assert_at_least(model.to_subaccount, 0, "to_subaccount", name);
    _assert_at_least(model.amount_cents, 1, "amount_cents", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# GET /portfolio/subaccounts/balances -
function _assert_endpoint(model::MyKalshiGetSubaccountBalancesEndpointModel)::MyKalshiGetSubaccountBalancesEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /portfolio/subaccounts/transfers -
function _assert_endpoint(model::MyKalshiGetSubaccountTransfersEndpointModel)::MyKalshiGetSubaccountTransfersEndpointModel

    name = "MyKalshiGetSubaccountTransfersEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);

    return model;
end

# PUT /portfolio/subaccounts/netting -
function _assert_endpoint(model::MyKalshiUpdateSubaccountNettingEndpointModel)::MyKalshiUpdateSubaccountNettingEndpointModel

    name = "MyKalshiUpdateSubaccountNettingEndpointModel";
    _assert_built(model, name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount_number, 0, "subaccount_number", name);

    return model;
end

# GET /portfolio/subaccounts/netting -
function _assert_endpoint(model::MyKalshiGetSubaccountNettingEndpointModel)::MyKalshiGetSubaccountNettingEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /portfolio/credit_history -
function _assert_endpoint(model::MyKalshiGetCreditHistoryEndpointModel)::MyKalshiGetCreditHistoryEndpointModel

    name = "MyKalshiGetCreditHistoryEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /portfolio/deposits -
function _assert_endpoint(model::MyKalshiGetDepositsEndpointModel)::MyKalshiGetDepositsEndpointModel

    name = "MyKalshiGetDepositsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 500, "limit", name);

    return model;
end

# GET /portfolio/withdrawals -
function _assert_endpoint(model::MyKalshiGetWithdrawalsEndpointModel)::MyKalshiGetWithdrawalsEndpointModel

    name = "MyKalshiGetWithdrawalsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 500, "limit", name);

    return model;
end

# GET /portfolio/summary/total_resting_order_value -
function _assert_endpoint(model::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel)::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /portfolio/target_balance_allocation -
function _assert_endpoint(model::MyKalshiGetTargetBalanceAllocationEndpointModel)::MyKalshiGetTargetBalanceAllocationEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# POST /portfolio/target_balance_allocation -
function _assert_endpoint(model::MyKalshiSetTargetBalanceAllocationEndpointModel)::MyKalshiSetTargetBalanceAllocationEndpointModel

    name = "MyKalshiSetTargetBalanceAllocationEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.resting_margin_reservation, ["none", "max", "sum"], "resting_margin_reservation", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.allocations, 0, 101, "allocations", name);
    _assert_item_keys(model.allocations, ["exchange_index", "percent"], "allocations", name);

    return model;
end

# POST /portfolio/events/orders/with_exit_trigger -
function _assert_endpoint(model::MyKalshiCreateOrderWithExitTriggerEndpointModel)::MyKalshiCreateOrderWithExitTriggerEndpointModel

    name = "MyKalshiCreateOrderWithExitTriggerEndpointModel";
    _assert_built(model, name);

    # the request body holds the keys that the exchange requires -
    _assert_body_keys(model.payload, vcat(_KALSHI_ORDER_BODY_KEYS, ["exit_trigger"]),
        "the payload", name);

    return model;
end

# GET /portfolio/order_groups -
function _assert_endpoint(model::MyKalshiGetOrderGroupsEndpointModel)::MyKalshiGetOrderGroupsEndpointModel

    name = "MyKalshiGetOrderGroupsEndpointModel";
    _assert_built(model, name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# POST /portfolio/order_groups/create -
function _assert_endpoint(model::MyKalshiCreateOrderGroupEndpointModel)::MyKalshiCreateOrderGroupEndpointModel

    name = "MyKalshiCreateOrderGroupEndpointModel";
    _assert_built(model, name);

    # text that holds a number or a date -
    _assert_decimal_text(model.contracts_limit_fp, "contracts_limit_fp", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.contracts_limit, 1, "contracts_limit", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# GET /portfolio/order_groups/{order_group_id} -
function _assert_endpoint(model::MyKalshiGetOrderGroupEndpointModel)::MyKalshiGetOrderGroupEndpointModel

    name = "MyKalshiGetOrderGroupEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_group_id, "order_group_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# DELETE /portfolio/order_groups/{order_group_id} -
function _assert_endpoint(model::MyKalshiDeleteOrderGroupEndpointModel)::MyKalshiDeleteOrderGroupEndpointModel

    name = "MyKalshiDeleteOrderGroupEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_group_id, "order_group_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# PUT /portfolio/order_groups/{order_group_id}/reset -
function _assert_endpoint(model::MyKalshiResetOrderGroupEndpointModel)::MyKalshiResetOrderGroupEndpointModel

    name = "MyKalshiResetOrderGroupEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_group_id, "order_group_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# PUT /portfolio/order_groups/{order_group_id}/trigger -
function _assert_endpoint(model::MyKalshiTriggerOrderGroupEndpointModel)::MyKalshiTriggerOrderGroupEndpointModel

    name = "MyKalshiTriggerOrderGroupEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_group_id, "order_group_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);

    return model;
end

# PUT /portfolio/order_groups/{order_group_id}/limit -
function _assert_endpoint(model::MyKalshiUpdateOrderGroupLimitEndpointModel)::MyKalshiUpdateOrderGroupLimitEndpointModel

    name = "MyKalshiUpdateOrderGroupLimitEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.order_group_id, "order_group_id", name);

    # text that holds a number or a date -
    _assert_decimal_text(model.contracts_limit_fp, "contracts_limit_fp", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.exchange_index, 0, "exchange_index", name);
    _assert_at_least(model.contracts_limit, 1, "contracts_limit", name);

    return model;
end

# GET /communications/id -
function _assert_endpoint(model::MyKalshiGetCommunicationsIDEndpointModel)::MyKalshiGetCommunicationsIDEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /communications/block-trade-proposals -
function _assert_endpoint(model::MyKalshiGetBlockTradeProposalsEndpointModel)::MyKalshiGetBlockTradeProposalsEndpointModel

    name = "MyKalshiGetBlockTradeProposalsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.market_ticker, "market_ticker", name);
    _assert_text(model.status, "status", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 100, "limit", name);

    return model;
end

# POST /communications/block-trade-proposals -
function _assert_endpoint(model::MyKalshiProposeBlockTradeEndpointModel)::MyKalshiProposeBlockTradeEndpointModel

    name = "MyKalshiProposeBlockTradeEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.buyer_user_id, "buyer_user_id", name);
    _assert_text(model.buyer_subtrader_id, "buyer_subtrader_id", name);
    _assert_text(model.seller_user_id, "seller_user_id", name);
    _assert_text(model.seller_subtrader_id, "seller_subtrader_id", name);
    _assert_text(model.market_ticker, "market_ticker", name);
    _assert_one_of(model.maker_side, ["yes", "no"], "maker_side", name);
    _assert_text(model.expiration_ts, "expiration_ts", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.buyer_subaccount, 0, 63, "buyer_subaccount", name);
    _assert_between(model.seller_subaccount, 0, 63, "seller_subaccount", name);
    _assert_at_least(model.price_centi_cents, 1, "price_centi_cents", name);
    _assert_at_least(model.centicount, 1, "centicount", name);

    return model;
end

# DELETE /communications/block-trade-proposals/{block_trade_proposal_id} -
function _assert_endpoint(model::MyKalshiCancelBlockTradeProposalEndpointModel)::MyKalshiCancelBlockTradeProposalEndpointModel

    name = "MyKalshiCancelBlockTradeProposalEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.block_trade_proposal_id, "block_trade_proposal_id", name);

    return model;
end

# POST /communications/block-trade-proposals/{block_trade_proposal_id}/accept -
function _assert_endpoint(model::MyKalshiAcceptBlockTradeProposalEndpointModel)::MyKalshiAcceptBlockTradeProposalEndpointModel

    name = "MyKalshiAcceptBlockTradeProposalEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.block_trade_proposal_id, "block_trade_proposal_id", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.subaccount, 0, 63, "subaccount", name);

    return model;
end

# POST /communications/block-trade-proposals/{block_trade_proposal_id}/reject -
function _assert_endpoint(model::MyKalshiRejectBlockTradeProposalEndpointModel)::MyKalshiRejectBlockTradeProposalEndpointModel

    name = "MyKalshiRejectBlockTradeProposalEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.block_trade_proposal_id, "block_trade_proposal_id", name);

    return model;
end

# GET /communications/rfqs -
function _assert_endpoint(model::MyKalshiGetRFQsEndpointModel)::MyKalshiGetRFQsEndpointModel

    name = "MyKalshiGetRFQsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.market_ticker, "market_ticker", name);
    _assert_text(model.status, "status", name);
    _assert_text(model.creator_user_id, "creator_user_id", name);
    _assert_one_of(model.user_filter, ["self"], "user_filter", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_between(model.limit, 1, 100, "limit", name);

    return model;
end

# POST /communications/rfqs -
function _assert_endpoint(model::MyKalshiCreateRFQEndpointModel)::MyKalshiCreateRFQEndpointModel

    name = "MyKalshiCreateRFQEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.market_ticker, "market_ticker", name);
    _assert_text(model.subtrader_id, "subtrader_id", name);

    # text that holds a number or a date -
    _assert_decimal_text(model.contracts_fp, "contracts_fp", name);
    _assert_decimal_text(model.target_cost_dollars, "target_cost_dollars", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.contracts, 0, "contracts", name);
    _assert_at_least(model.target_cost_centi_cents, 0, "target_cost_centi_cents", name);
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    return model;
end

# GET /communications/rfqs/{rfq_id} -
function _assert_endpoint(model::MyKalshiGetRFQEndpointModel)::MyKalshiGetRFQEndpointModel

    name = "MyKalshiGetRFQEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_id, "rfq_id", name);

    return model;
end

# DELETE /communications/rfqs/{rfq_id} -
function _assert_endpoint(model::MyKalshiDeleteRFQEndpointModel)::MyKalshiDeleteRFQEndpointModel

    name = "MyKalshiDeleteRFQEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_id, "rfq_id", name);

    return model;
end

# GET /communications/rfqs/{rfq_id}/quotes/{quote_id} -
function _assert_endpoint(model::MyKalshiGetRFQQuoteEndpointModel)::MyKalshiGetRFQQuoteEndpointModel

    name = "MyKalshiGetRFQQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_id, "rfq_id", name);
    _assert_path_value(model.quote_id, "quote_id", name);

    return model;
end

# DELETE /communications/rfqs/{rfq_id}/quotes/{quote_id} -
function _assert_endpoint(model::MyKalshiDeleteRFQQuoteEndpointModel)::MyKalshiDeleteRFQQuoteEndpointModel

    name = "MyKalshiDeleteRFQQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_id, "rfq_id", name);
    _assert_path_value(model.quote_id, "quote_id", name);

    return model;
end

# PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/accept -
function _assert_endpoint(model::MyKalshiAcceptRFQQuoteEndpointModel)::MyKalshiAcceptRFQQuoteEndpointModel

    name = "MyKalshiAcceptRFQQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_id, "rfq_id", name);
    _assert_path_value(model.quote_id, "quote_id", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.accepted_side, ["yes", "no"], "accepted_side", name);

    return model;
end

# PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/confirm -
function _assert_endpoint(model::MyKalshiConfirmRFQQuoteEndpointModel)::MyKalshiConfirmRFQQuoteEndpointModel

    name = "MyKalshiConfirmRFQQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_id, "rfq_id", name);
    _assert_path_value(model.quote_id, "quote_id", name);

    return model;
end

# GET /communications/rfq_batches -
function _assert_endpoint(model::MyKalshiGetRFQBatchesEndpointModel)::MyKalshiGetRFQBatchesEndpointModel

    name = "MyKalshiGetRFQBatchesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_one_of(model.status, ["open", "accepted", "closed"], "status", name);
    _assert_one_of(model.user_filter, ["self"], "user_filter", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_between(model.limit, 1, 20, "limit", name);

    return model;
end

# POST /communications/rfq_batches -
function _assert_endpoint(model::MyKalshiCreateRFQBatchEndpointModel)::MyKalshiCreateRFQBatchEndpointModel

    name = "MyKalshiCreateRFQBatchEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.mve_collection_ticker, "mve_collection_ticker", name);
    _assert_text(model.client_batch_id, "client_batch_id", name);
    _assert_length(model.client_batch_id, 64, "client_batch_id", name);
    _assert_text(model.subtrader_id, "subtrader_id", name);

    # text that holds a number or a date -
    _assert_decimal_text(model.contracts_fp, "contracts_fp", name);
    _assert_decimal_text(model.target_cost_dollars, "target_cost_dollars", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.children, 2, 57, "children", name);

    return model;
end

# GET /communications/rfq_batches/{rfq_batch_id} -
function _assert_endpoint(model::MyKalshiGetRFQBatchEndpointModel)::MyKalshiGetRFQBatchEndpointModel

    name = "MyKalshiGetRFQBatchEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);

    return model;
end

# DELETE /communications/rfq_batches/{rfq_batch_id} -
function _assert_endpoint(model::MyKalshiDeleteRFQBatchEndpointModel)::MyKalshiDeleteRFQBatchEndpointModel

    name = "MyKalshiDeleteRFQBatchEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);

    return model;
end

# GET /communications/rfq_batches/{rfq_batch_id}/best_quotes -
function _assert_endpoint(model::MyKalshiGetRFQBatchBestQuotesEndpointModel)::MyKalshiGetRFQBatchBestQuotesEndpointModel

    name = "MyKalshiGetRFQBatchBestQuotesEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);

    return model;
end

# PUT /communications/rfq_batches/{rfq_batch_id}/accept -
function _assert_endpoint(model::MyKalshiAcceptRFQBatchEndpointModel)::MyKalshiAcceptRFQBatchEndpointModel

    name = "MyKalshiAcceptRFQBatchEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.accepted_side, ["yes", "no"], "accepted_side", name);
    _assert_text(model.client_order_id, "client_order_id", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.min_bids, 2, 57, "min_bids", name);
    _assert_item_keys(model.min_bids, ["rfq_id", "bid_dollars"], "min_bids", name);

    return model;
end

# GET /communications/rfq_batches/{rfq_batch_id}/quotes -
function _assert_endpoint(model::MyKalshiGetRFQBatchQuotesEndpointModel)::MyKalshiGetRFQBatchQuotesEndpointModel

    name = "MyKalshiGetRFQBatchQuotesEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);

    return model;
end

# POST /communications/rfq_batches/{rfq_batch_id}/quotes -
function _assert_endpoint(model::MyKalshiCreateRFQBatchQuoteEndpointModel)::MyKalshiCreateRFQBatchQuoteEndpointModel

    name = "MyKalshiCreateRFQBatchQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.allowed_leg_misses, 0, "allowed_leg_misses", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.quotes, 2, 57, "quotes", name);
    _assert_item_keys(model.quotes, ["rfq_id", "yes_bid", "no_bid"], "quotes", name);

    return model;
end

# DELETE /communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id} -
function _assert_endpoint(model::MyKalshiDeleteRFQBatchQuoteEndpointModel)::MyKalshiDeleteRFQBatchQuoteEndpointModel

    name = "MyKalshiDeleteRFQBatchQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);
    _assert_path_value(model.batch_quote_id, "batch_quote_id", name);

    return model;
end

# PUT /communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}/confirm -
function _assert_endpoint(model::MyKalshiConfirmRFQBatchQuoteEndpointModel)::MyKalshiConfirmRFQBatchQuoteEndpointModel

    name = "MyKalshiConfirmRFQBatchQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.rfq_batch_id, "rfq_batch_id", name);
    _assert_path_value(model.batch_quote_id, "batch_quote_id", name);

    return model;
end

# GET /communications/quotes -
function _assert_endpoint(model::MyKalshiGetQuotesEndpointModel)::MyKalshiGetQuotesEndpointModel

    name = "MyKalshiGetQuotesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.status, "status", name);
    _assert_text(model.quote_creator_user_id, "quote_creator_user_id", name);
    _assert_one_of(model.user_filter, ["self"], "user_filter", name);
    _assert_one_of(model.rfq_user_filter, ["self"], "rfq_user_filter", name);
    _assert_text(model.rfq_creator_user_id, "rfq_creator_user_id", name);
    _assert_text(model.rfq_creator_subtrader_id, "rfq_creator_subtrader_id", name);
    _assert_text(model.rfq_id, "rfq_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 1, 500, "limit", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# POST /communications/quotes -
function _assert_endpoint(model::MyKalshiCreateQuoteEndpointModel)::MyKalshiCreateQuoteEndpointModel

    name = "MyKalshiCreateQuoteEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.rfq_id, "rfq_id", name);

    # text that holds a number or a date -
    _assert_decimal_text(model.yes_bid, "yes_bid", name);
    _assert_decimal_text(model.no_bid, "no_bid", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.subaccount, 0, "subaccount", name);
    _assert_at_least(model.allowed_leg_misses, 0, "allowed_leg_misses", name);

    return model;
end

# GET /communications/quotes/stats -
function _assert_endpoint(model::MyKalshiGetQuoteStatsEndpointModel)::MyKalshiGetQuoteStatsEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /communications/quotes/{quote_id} -
function _assert_endpoint(model::MyKalshiGetQuoteEndpointModel)::MyKalshiGetQuoteEndpointModel

    name = "MyKalshiGetQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.quote_id, "quote_id", name);

    return model;
end

# DELETE /communications/quotes/{quote_id} -
function _assert_endpoint(model::MyKalshiDeleteQuoteEndpointModel)::MyKalshiDeleteQuoteEndpointModel

    name = "MyKalshiDeleteQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.quote_id, "quote_id", name);

    return model;
end

# PUT /communications/quotes/{quote_id}/accept -
function _assert_endpoint(model::MyKalshiAcceptQuoteEndpointModel)::MyKalshiAcceptQuoteEndpointModel

    name = "MyKalshiAcceptQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.quote_id, "quote_id", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.accepted_side, ["yes", "no"], "accepted_side", name);

    return model;
end

# PUT /communications/quotes/{quote_id}/confirm -
function _assert_endpoint(model::MyKalshiConfirmQuoteEndpointModel)::MyKalshiConfirmQuoteEndpointModel

    name = "MyKalshiConfirmQuoteEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.quote_id, "quote_id", name);

    return model;
end

# GET /api_keys -
function _assert_endpoint(model::MyKalshiGetApiKeysEndpointModel)::MyKalshiGetApiKeysEndpointModel

    name = "MyKalshiGetApiKeysEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.fcm_subtrader_id, "fcm_subtrader_id", name);

    return model;
end

# POST /api_keys -
function _assert_endpoint(model::MyKalshiCreateApiKeyEndpointModel)::MyKalshiCreateApiKeyEndpointModel

    name = "MyKalshiCreateApiKeyEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.name, "name", name);
    _assert_text(model.public_key, "public_key", name);
    _assert_text(model.fcm_subtrader_id, "fcm_subtrader_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.subaccount, 0, 63, "subaccount", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.scopes, 0, typemax(Int64), "scopes", name);
    _assert_items_one_of(model.scopes,
        ["read", "write", "read::block_trade_accept", "read::portfolio_balance", "write::trade", "write::transfer", "write::fcm_risk", "write::block_trade_accept"],
        "scopes", name);

    return model;
end

# POST /api_keys/generate -
function _assert_endpoint(model::MyKalshiGenerateApiKeyEndpointModel)::MyKalshiGenerateApiKeyEndpointModel

    name = "MyKalshiGenerateApiKeyEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.name, "name", name);
    _assert_one_of(model.key_type, ["rsa", "ed25519"], "key_type", name);
    _assert_text(model.fcm_subtrader_id, "fcm_subtrader_id", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.subaccount, 0, 63, "subaccount", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.scopes, 0, typemax(Int64), "scopes", name);
    _assert_items_one_of(model.scopes,
        ["read", "write", "read::block_trade_accept", "read::portfolio_balance", "write::trade", "write::transfer", "write::fcm_risk", "write::block_trade_accept"],
        "scopes", name);

    return model;
end

# DELETE /api_keys/{api_key} -
function _assert_endpoint(model::MyKalshiDeleteApiKeyEndpointModel)::MyKalshiDeleteApiKeyEndpointModel

    name = "MyKalshiDeleteApiKeyEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.api_key, "api_key", name);

    return model;
end

# GET /account/limits -
function _assert_endpoint(model::MyKalshiGetAccountApiLimitsEndpointModel)::MyKalshiGetAccountApiLimitsEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# POST /account/api_usage_level/upgrade -
function _assert_endpoint(model::MyKalshiUpgradeAccountApiUsageLevelEndpointModel)::MyKalshiUpgradeAccountApiUsageLevelEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /account/api_usage_level/volume_progress -
function _assert_endpoint(model::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel)::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /account/endpoint_costs -
function _assert_endpoint(model::MyKalshiGetAccountEndpointCostsEndpointModel)::MyKalshiGetAccountEndpointCostsEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /live_data/milestone/{milestone_id} -
function _assert_endpoint(model::MyKalshiGetLiveDataByMilestoneEndpointModel)::MyKalshiGetLiveDataByMilestoneEndpointModel

    name = "MyKalshiGetLiveDataByMilestoneEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.milestone_id, "milestone_id", name);

    return model;
end

# GET /live_data/{type}/milestone/{milestone_id} -
function _assert_endpoint(model::MyKalshiGetLiveDataEndpointModel)::MyKalshiGetLiveDataEndpointModel

    name = "MyKalshiGetLiveDataEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.type, "type", name);
    _assert_path_value(model.milestone_id, "milestone_id", name);

    return model;
end

# GET /live_data/batch -
function _assert_endpoint(model::MyKalshiGetLiveDatasEndpointModel)::MyKalshiGetLiveDatasEndpointModel

    name = "MyKalshiGetLiveDatasEndpointModel";
    _assert_built(model, name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.milestone_ids, 1, 100, "milestone_ids", name);

    return model;
end

# GET /live_data/milestone/{milestone_id}/game_stats -
function _assert_endpoint(model::MyKalshiGetGameStatsEndpointModel)::MyKalshiGetGameStatsEndpointModel

    name = "MyKalshiGetGameStatsEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.milestone_id, "milestone_id", name);

    return model;
end

# GET /live_data/events/{event_ticker} -
function _assert_endpoint(model::MyKalshiGetEventLiveDataEndpointModel)::MyKalshiGetEventLiveDataEndpointModel

    name = "MyKalshiGetEventLiveDataEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.event_ticker, "event_ticker", name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.range, "range", name);

    return model;
end

# GET /live_data/weather/{city} -
function _assert_endpoint(model::MyKalshiGetWeatherIndexEndpointModel)::MyKalshiGetWeatherIndexEndpointModel

    name = "MyKalshiGetWeatherIndexEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.city, "city", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.from, 0, "from", name);
    _assert_at_least(model.to, 0, "to", name);
    _assert_at_least(model.last_sec, 0, "last_sec", name);
    _assert_ordered(model.from, model.to, "from", "to", name);

    return model;
end

# GET /live_data/weather/{city}/calibrations -
function _assert_endpoint(model::MyKalshiGetWeatherIndexCalibrationsEndpointModel)::MyKalshiGetWeatherIndexCalibrationsEndpointModel

    name = "MyKalshiGetWeatherIndexCalibrationsEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.city, "city", name);

    return model;
end

# GET /structured_targets -
function _assert_endpoint(model::MyKalshiGetStructuredTargetsEndpointModel)::MyKalshiGetStructuredTargetsEndpointModel

    name = "MyKalshiGetStructuredTargetsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.type, "type", name);
    _assert_text(model.competition, "competition", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.page_size, 1, 2000, "page_size", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.ids, 0, 2000, "ids", name);

    return model;
end

# GET /structured_targets/{structured_target_id} -
function _assert_endpoint(model::MyKalshiGetStructuredTargetEndpointModel)::MyKalshiGetStructuredTargetEndpointModel

    name = "MyKalshiGetStructuredTargetEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.structured_target_id, "structured_target_id", name);

    return model;
end

# GET /milestones/{milestone_id} -
function _assert_endpoint(model::MyKalshiGetMilestoneEndpointModel)::MyKalshiGetMilestoneEndpointModel

    name = "MyKalshiGetMilestoneEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.milestone_id, "milestone_id", name);

    return model;
end

# GET /milestones -
function _assert_endpoint(model::MyKalshiGetMilestonesEndpointModel)::MyKalshiGetMilestonesEndpointModel

    name = "MyKalshiGetMilestonesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.minimum_start_date, "minimum_start_date", name);
    _assert_text(model.category, "category", name);
    _assert_text(model.competition, "competition", name);
    _assert_text(model.source_id, "source_id", name);
    _assert_text(model.type, "type", name);
    _assert_text(model.related_event_ticker, "related_event_ticker", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 500, "limit", name);
    _assert_at_least(model.min_updated_ts, 0, "min_updated_ts", name);

    return model;
end

# POST /weather_point_markets -
function _assert_endpoint(model::MyKalshiCreateWeatherPointMarketEndpointModel)::MyKalshiCreateWeatherPointMarketEndpointModel

    name = "MyKalshiCreateWeatherPointMarketEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_one_of(model.variable, ["precip_hours", "precip_total", "max_temp", "min_temp"], "variable", name);
    _assert_one_of(model.strike_type, ["greater", "less", "between"], "strike_type", name);
    _assert_text(model.timezone, "timezone", name);

    # text that holds a number or a date -
    _assert_date_text(model.date, "date", name);
    _assert_date_text(model.end_date, "end_date", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.start_hour, 0, 23, "start_hour", name);
    _assert_between(model.end_hour, 1, 24, "end_hour", name);

    return model;
end

# GET /weather_point_markets/availability -
function _assert_endpoint(model::MyKalshiGetWeatherPointAvailabilityEndpointModel)::MyKalshiGetWeatherPointAvailabilityEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# POST /concert_cancellation_markets -
function _assert_endpoint(model::MyKalshiCreateConcertCancellationMarketEndpointModel)::MyKalshiCreateConcertCancellationMarketEndpointModel

    name = "MyKalshiCreateConcertCancellationMarketEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.jambase_event_id, "jambase_event_id", name);
    _assert_one_of(model.cover, ["postponed", "cancelled", "either"], "cover", name);

    # text that holds a number or a date -
    _assert_date_text(model.scheduled_date, "scheduled_date", name);

    return model;
end

# GET /concert_cancellation_markets/availability -
function _assert_endpoint(model::MyKalshiGetConcertCancellationAvailabilityEndpointModel)::MyKalshiGetConcertCancellationAvailabilityEndpointModel

    name = "MyKalshiGetConcertCancellationAvailabilityEndpointModel";
    _assert_built(model, name);

    # text that holds a number or a date -
    _assert_date_text(model.date_from, "date_from", name);
    _assert_date_text(model.date_to, "date_to", name);

    return model;
end

# GET /concert_cancellation_markets/concerts -
function _assert_endpoint(model::MyKalshiGetConcertsEndpointModel)::MyKalshiGetConcertsEndpointModel

    name = "MyKalshiGetConcertsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.metro_id, "metro_id", name);

    # text that holds a number or a date -
    _assert_date_text(model.date_from, "date_from", name);
    _assert_date_text(model.date_to, "date_to", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.page, 1, 20, "page", name);

    return model;
end

# GET /concert_cancellation_markets/concerts/search -
function _assert_endpoint(model::MyKalshiSearchConcertsEndpointModel)::MyKalshiSearchConcertsEndpointModel

    name = "MyKalshiSearchConcertsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.q, "q", name);
    _assert_length(model.q, 80, "q", name);

    return model;
end

# POST /flight_disruption_markets -
function _assert_endpoint(model::MyKalshiCreateFlightDisruptionMarketEndpointModel)::MyKalshiCreateFlightDisruptionMarketEndpointModel

    name = "MyKalshiCreateFlightDisruptionMarketEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.carrier, "carrier", name);
    _assert_text(model.flight_number, "flight_number", name);
    _assert_text(model.departure_airport, "departure_airport", name);
    _assert_text(model.arrival_airport, "arrival_airport", name);
    _assert_one_of(model.cover, ["cancelled", "delayed", "either"], "cover", name);
    _assert_one_of(model.delay_basis, ["departure", "arrival"], "delay_basis", name);

    # text that holds a number or a date -
    _assert_date_text(model.scheduled_date, "scheduled_date", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.delay_minutes, 0, "delay_minutes", name);

    return model;
end

# GET /flight_disruption_markets/availability -
function _assert_endpoint(model::MyKalshiGetFlightDisruptionAvailabilityEndpointModel)::MyKalshiGetFlightDisruptionAvailabilityEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# GET /flight_disruption_markets/flights -
function _assert_endpoint(model::MyKalshiGetFlightsEndpointModel)::MyKalshiGetFlightsEndpointModel

    name = "MyKalshiGetFlightsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.carrier, "carrier", name);
    _assert_length(model.carrier, 2, "carrier", name);
    _assert_text(model.flight_number, "flight_number", name);
    _assert_length(model.flight_number, 4, "flight_number", name);

    # text that holds a number or a date -
    _assert_date_text(model.date, "date", name);

    return model;
end

# POST /multivariate_event_collections/{collection_ticker} -
function _assert_endpoint(model::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel)::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel

    name = "MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel";
    _assert_built(model, name);

    # the values that go into the path of the URL -
    _assert_path_value(model.collection_ticker, "collection_ticker", name);

    # lists: the number of entries, and what each entry holds -
    _assert_items(model.selected_markets, 0, typemax(Int64), "selected_markets", name);
    _assert_item_keys(model.selected_markets, ["market_ticker", "event_ticker", "side"], "selected_markets", name);

    return model;
end

# GET /fcm/fills -
function _assert_endpoint(model::MyKalshiGetFCMFillsEndpointModel)::MyKalshiGetFCMFillsEndpointModel

    name = "MyKalshiGetFCMFillsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /fcm/orders -
function _assert_endpoint(model::MyKalshiGetFCMOrdersEndpointModel)::MyKalshiGetFCMOrdersEndpointModel

    name = "MyKalshiGetFCMOrdersEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);
    _assert_text(model.client_order_ids, "client_order_ids", name);
    _assert_text(model.cursor, "cursor", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.ticker, "ticker", name);
    _assert_one_of(model.status, ["resting", "canceled", "executed"], "status", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_at_least(model.min_ts, 0, "min_ts", name);
    _assert_at_least(model.max_ts, 0, "max_ts", name);
    _assert_between(model.limit, 1, 1000, "limit", name);
    _assert_ordered(model.min_ts, model.max_ts, "min_ts", "max_ts", name);

    return model;
end

# GET /fcm/subtraders -
function _assert_endpoint(model::MyKalshiListFCMSubtradersEndpointModel)::MyKalshiListFCMSubtradersEndpointModel

    # this endpoint takes no parameters, so there is nothing to check -
    return model;
end

# POST /fcm/subtraders -
function _assert_endpoint(model::MyKalshiCreateFCMSubtraderEndpointModel)::MyKalshiCreateFCMSubtraderEndpointModel

    name = "MyKalshiCreateFCMSubtraderEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_suffix, "subtrader_suffix", name);

    return model;
end

# GET /fcm/subtraders/event_contract_daily_cap -
function _assert_endpoint(model::MyKalshiGetFCMEventContractDailyCapEndpointModel)::MyKalshiGetFCMEventContractDailyCapEndpointModel

    name = "MyKalshiGetFCMEventContractDailyCapEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);

    return model;
end

# PUT /fcm/subtraders/event_contract_daily_cap -
function _assert_endpoint(model::MyKalshiUpdateFCMEventContractDailyCapEndpointModel)::MyKalshiUpdateFCMEventContractDailyCapEndpointModel

    name = "MyKalshiUpdateFCMEventContractDailyCapEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);

    # text that holds a number or a date -
    _assert_decimal_text(model.limit, "limit", name);

    return model;
end

# DELETE /fcm/subtraders/event_contract_daily_cap -
function _assert_endpoint(model::MyKalshiDeleteFCMEventContractDailyCapEndpointModel)::MyKalshiDeleteFCMEventContractDailyCapEndpointModel

    name = "MyKalshiDeleteFCMEventContractDailyCapEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);

    return model;
end

# GET /fcm/subtraders/blocked_categories -
function _assert_endpoint(model::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel)::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel

    name = "MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);

    return model;
end

# PUT /fcm/subtraders/blocked_categories -
function _assert_endpoint(model::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel)::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel

    name = "MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);
    _assert_text(model.category, "category", name);

    return model;
end

# GET /fcm/positions -
function _assert_endpoint(model::MyKalshiGetFCMPositionsEndpointModel)::MyKalshiGetFCMPositionsEndpointModel

    name = "MyKalshiGetFCMPositionsEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.subtrader_id, "subtrader_id", name);
    _assert_text(model.ticker, "ticker", name);
    _assert_text(model.event_ticker, "event_ticker", name);
    _assert_text(model.count_filter, "count_filter", name);
    _assert_one_of(model.settlement_status, ["all", "unsettled", "settled"], "settlement_status", name);
    _assert_text(model.cursor, "cursor", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.limit, 1, 1000, "limit", name);

    return model;
end

# POST /fcm/positions/transfers -
function _assert_endpoint(model::MyKalshiCreateFCMPositionTransferEndpointModel)::MyKalshiCreateFCMPositionTransferEndpointModel

    name = "MyKalshiCreateFCMPositionTransferEndpointModel";
    _assert_built(model, name);

    # text: not blank, and from the list of the exchange when there is one -
    _assert_text(model.source_subtrader_id, "source_subtrader_id", name);
    _assert_text(model.target_subtrader_id, "target_subtrader_id", name);
    _assert_text(model.market_ticker, "market_ticker", name);

    # numbers: not negative, and inside the limits of the exchange -
    _assert_between(model.price_centicents, 0, 10000, "price_centicents", name);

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
that the same model always builds the same URL. A parameter that holds a list
repeats its key once for each entry, e.g. `ids=a&ids=b`, which is how the Kalshi
API reads a list. Returns an empty string when nothing was set.
"""
function _query_string(options::Dict{String,Any})::String

    if (isempty(options) == true)
        return "";
    end

    parameters = Array{String,1}();
    for key ∈ sort(collect(keys(options)))

        value = options[key];

        # a list repeats its key, once for each entry: ids=a&ids=b -
        if (isa(value, AbstractVector) == true)
            for item ∈ value
                push!(parameters, "$(key)=$(_encode_query_value(item))");
            end
            continue;
        end

        push!(parameters, "$(key)=$(_encode_query_value(value))");
    end

    # a list with no entries adds nothing, so the query string can still be empty -
    if (isempty(parameters) == true)
        return "";
    end

    return "?" * join(parameters, "&");
end

# === BUILDING THE QUERY STRING ABOVE HERE =================================== #

# === BUILDING THE REQUEST BODY BELOW HERE =================================== #
"""
    _add_body_field!(body::Dict{String,Any}, key::String, value) -> Dict{String,Any}

Record one field of a JSON request body, and skip a field that was never set.
Mutates `body`, which is why the name ends in `!`.
"""
function _add_body_field!(body::Dict{String,Any}, key::String, value)::Dict{String,Any}

    if (isnothing(value) == true)
        return body;
    end

    body[key] = value;

    return body;
end

# === BUILDING THE REQUEST BODY ABOVE HERE =================================== #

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
    - `tickers::Vector{String}` (required): the market tickers, between `1` and `100` tickers.

### Returns
- `MyKalshiGetMarketOrderbooksEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text or a list with too few or too many entries.

### Example
```julia
model = build(MyKalshiGetMarketOrderbooksEndpointModel, (
    tickers = ["KXBTCD-26DEC31-T100000", "KXBTCD-26DEC31-T110000"],));
```
"""
function build(model::Type{MyKalshiGetMarketOrderbooksEndpointModel}, data::NamedTuple)::MyKalshiGetMarketOrderbooksEndpointModel

    name = "MyKalshiGetMarketOrderbooksEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.tickers = _required_value(data, :tickers, Vector{String}, name);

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
    tickers = ["KXBTCD-26DEC31-T100000", "KXBTCD-26DEC31-T110000"],));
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
    - `percentiles::Vector{Int64}` (required): the percentiles to return, each between `0` and `9999`, between `1` and `10` percentiles. A percentile is in hundredths of a percent, so `5000` is the median.
    - `start_ts::Int64` (required): the first interval to return, as a unix timestamp in seconds.
    - `end_ts::Int64` (required): the last interval to return, as a unix timestamp in seconds.
    - `period_interval::Int64` (required): the length of one interval in minutes: `0`, `1`, `60`, or `1440`.

### Returns
- `MyKalshiGetEventForecastPercentilesHistoryEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a value outside the range or the list given for its key, a range of time that ends before it starts, a list with too few or too many entries, or a `series_ticker` or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel, (
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31", percentiles = [2500, 5000, 7500],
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
    endpoint.percentiles = _required_value(data, :percentiles, Vector{Int64}, name);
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
    series_ticker = "KXBTCD", ticker = "KXBTCD-26DEC31", percentiles = [2500, 5000, 7500],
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
An HTTP POST call to this URL places one order and returns it.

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
An HTTP POST call to this URL places several orders in one request.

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
An HTTP DELETE call to this URL cancels one resting order.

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
An HTTP DELETE call to this URL cancels several resting orders in one request.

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
An HTTP DELETE call to this URL cancels every resting order of the account.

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
An HTTP POST call to this URL changes the price or the size of a resting order.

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
An HTTP POST call to this URL reduces the remaining size of a resting order.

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

"""
    build(model::Type{MyKalshiGetIncentiveProgramsEndpointModel}, data::NamedTuple) -> MyKalshiGetIncentiveProgramsEndpointModel

Build the endpoint model for the Kalshi `GET /incentive_programs` endpoint from `data`, and check every value.
This endpoint returns the incentive programs, which pay rewards for trading in named markets.

### Arguments
- `model::Type{MyKalshiGetIncentiveProgramsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `status::String` (optional): restrict by status: `"all"`, `"active"`, `"upcoming"`, `"closed"`, or `"paid_out"`.
    - `type::String` (optional): restrict by the type of the incentive: `"all"`, `"liquidity"`, `"volume"`, `"margin_maker_volume"`, or `"margin_taker_volume"`.
    - `incentive_description::String` (optional): restrict the result to the incentives with this exact description.
    - `series_ticker::String` (optional): restrict the result to one series.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `limit::Int64` (optional): the largest number of incentive programs on one page, between `1` and `10000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetIncentiveProgramsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetIncentiveProgramsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetIncentiveProgramsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetIncentiveProgramsEndpointModel}, data::NamedTuple)::MyKalshiGetIncentiveProgramsEndpointModel

    name = "MyKalshiGetIncentiveProgramsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.type = _optional_value(data, :type, String, name);
    endpoint.incentive_description = _optional_value(data, :incentive_description, String, name);
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetIncentiveProgramsEndpointModel) -> String

Build the URL string for the `/incentive_programs` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the incentive programs, which pay rewards for trading in named markets.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetIncentiveProgramsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/incentive_programs"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetIncentiveProgramsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetIncentiveProgramsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/incentive_programs";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "type", model.type);
    _add_query_parameter!(options, "incentive_description", model.incentive_description);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetIncentiveSchedulesEndpointModel}, data::NamedTuple) -> MyKalshiGetIncentiveSchedulesEndpointModel

Build the endpoint model for the Kalshi `GET /incentive_schedules` endpoint.
This endpoint returns the recurring incentives: what each market of a series, or of an event, can expect to earn in each window.

### Arguments
- `model::Type{MyKalshiGetIncentiveSchedulesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetIncentiveSchedulesEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetIncentiveSchedulesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetIncentiveSchedulesEndpointModel);
```
"""
function build(model::Type{MyKalshiGetIncentiveSchedulesEndpointModel}, data::NamedTuple)::MyKalshiGetIncentiveSchedulesEndpointModel

    name = "MyKalshiGetIncentiveSchedulesEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetIncentiveSchedulesEndpointModel) -> String

Build the URL string for the `/incentive_schedules` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the recurring incentives: what each market of a series, or of an event, can expect to earn in each window.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetIncentiveSchedulesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/incentive_schedules"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetIncentiveSchedulesEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetIncentiveSchedulesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/incentive_schedules";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetDlpProgramsEndpointModel}, data::NamedTuple) -> MyKalshiGetDlpProgramsEndpointModel

Build the endpoint model for the Kalshi `GET /dlp_programs` endpoint.
This endpoint returns the public listing of the Designated Liquidity Provider (DLP) program: the programs that take bids, and the programs whose providers are selected.

### Arguments
- `model::Type{MyKalshiGetDlpProgramsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetDlpProgramsEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetDlpProgramsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetDlpProgramsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetDlpProgramsEndpointModel}, data::NamedTuple)::MyKalshiGetDlpProgramsEndpointModel

    name = "MyKalshiGetDlpProgramsEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetDlpProgramsEndpointModel) -> String

Build the URL string for the `/dlp_programs` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the public listing of the Designated Liquidity Provider (DLP) program: the programs that take bids, and the programs whose providers are selected.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetDlpProgramsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/dlp_programs"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetDlpProgramsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetDlpProgramsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/dlp_programs";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetTagsForSeriesCategoriesEndpointModel}, data::NamedTuple) -> MyKalshiGetTagsForSeriesCategoriesEndpointModel

Build the endpoint model for the Kalshi `GET /search/tags_by_categories` endpoint.
This endpoint returns the tags of each series category.

### Arguments
- `model::Type{MyKalshiGetTagsForSeriesCategoriesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetTagsForSeriesCategoriesEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetTagsForSeriesCategoriesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetTagsForSeriesCategoriesEndpointModel);
```
"""
function build(model::Type{MyKalshiGetTagsForSeriesCategoriesEndpointModel}, data::NamedTuple)::MyKalshiGetTagsForSeriesCategoriesEndpointModel

    name = "MyKalshiGetTagsForSeriesCategoriesEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetTagsForSeriesCategoriesEndpointModel) -> String

Build the URL string for the `/search/tags_by_categories` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the tags of each series category.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetTagsForSeriesCategoriesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/search/tags_by_categories"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetTagsForSeriesCategoriesEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetTagsForSeriesCategoriesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/search/tags_by_categories";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetFiltersForSportsEndpointModel}, data::NamedTuple) -> MyKalshiGetFiltersForSportsEndpointModel

Build the endpoint model for the Kalshi `GET /search/filters_by_sport` endpoint.
This endpoint returns the filters of each sport, e.g. the competitions of the sport, and the order in which to show the sports.

### Arguments
- `model::Type{MyKalshiGetFiltersForSportsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetFiltersForSportsEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetFiltersForSportsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetFiltersForSportsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetFiltersForSportsEndpointModel}, data::NamedTuple)::MyKalshiGetFiltersForSportsEndpointModel

    name = "MyKalshiGetFiltersForSportsEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetFiltersForSportsEndpointModel) -> String

Build the URL string for the `/search/filters_by_sport` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the filters of each sport, e.g. the competitions of the sport, and the order in which to show the sports.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFiltersForSportsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/search/filters_by_sport"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFiltersForSportsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFiltersForSportsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/search/filters_by_sport";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetMultivariateEventCollectionEndpointModel}, data::NamedTuple) -> MyKalshiGetMultivariateEventCollectionEndpointModel

Build the endpoint model for the Kalshi `GET /multivariate_event_collections/{collection_ticker}` endpoint from `data`, and check every value.
This endpoint returns one multivariate event collection, a set of events whose markets can be combined into combo markets.

### Arguments
- `model::Type{MyKalshiGetMultivariateEventCollectionEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `collection_ticker::String` (required): the ticker of the multivariate event collection.

### Returns
- `MyKalshiGetMultivariateEventCollectionEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `collection_ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMultivariateEventCollectionEndpointModel, (
    collection_ticker = "KXMVESPORTSMULTIGAMEEXTENDED",));
```
"""
function build(model::Type{MyKalshiGetMultivariateEventCollectionEndpointModel}, data::NamedTuple)::MyKalshiGetMultivariateEventCollectionEndpointModel

    name = "MyKalshiGetMultivariateEventCollectionEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.collection_ticker = _required_value(data, :collection_ticker, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMultivariateEventCollectionEndpointModel) -> String

Build the URL string for the `/multivariate_event_collections/{collection_ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one multivariate event collection, a set of events whose markets can be combined into combo markets.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMultivariateEventCollectionEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/multivariate_event_collections/<collection_ticker>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMultivariateEventCollectionEndpointModel, (
    collection_ticker = "KXMVESPORTSMULTIGAMEEXTENDED",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMultivariateEventCollectionEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    collection_ticker = HTTP.escapeuri(model.collection_ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/multivariate_event_collections/$(collection_ticker)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetMultivariateEventCollectionsEndpointModel}, data::NamedTuple) -> MyKalshiGetMultivariateEventCollectionsEndpointModel

Build the endpoint model for the Kalshi `GET /multivariate_event_collections` endpoint from `data`, and check every value.
This endpoint returns multivariate event collections, latest open date first.

### Arguments
- `model::Type{MyKalshiGetMultivariateEventCollectionsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `status::String` (optional): restrict by status: `"unopened"`, `"open"`, or `"closed"`.
    - `associated_event_ticker::String` (optional): restrict the result to the collections of one event.
    - `series_ticker::String` (optional): restrict the result to one series.
    - `limit::Int64` (optional): the largest number of collections on one page, between `1` and `200`. When the key is left out, the exchange returns every collection in one response.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetMultivariateEventCollectionsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetMultivariateEventCollectionsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetMultivariateEventCollectionsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetMultivariateEventCollectionsEndpointModel}, data::NamedTuple)::MyKalshiGetMultivariateEventCollectionsEndpointModel

    name = "MyKalshiGetMultivariateEventCollectionsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.associated_event_ticker = _optional_value(data, :associated_event_ticker, String, name);
    endpoint.series_ticker = _optional_value(data, :series_ticker, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMultivariateEventCollectionsEndpointModel) -> String

Build the URL string for the `/multivariate_event_collections` endpoint of the Kalshi API.
An HTTP GET call to this URL returns multivariate event collections, latest open date first.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMultivariateEventCollectionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/multivariate_event_collections"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMultivariateEventCollectionsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMultivariateEventCollectionsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/multivariate_event_collections";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "associated_event_ticker", model.associated_event_ticker);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiSetEventContractExitTriggerEndpointModel}, data::NamedTuple) -> MyKalshiSetEventContractExitTriggerEndpointModel

Build the endpoint model for the Kalshi `PUT /portfolio/positions/{ticker}/exit_trigger` endpoint from `data`, and check every value.
This endpoint sets a take-profit and stop-loss bracket on an open position.

### Arguments
- `model::Type{MyKalshiSetEventContractExitTriggerEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker of the position.
    - `subaccount::Int64` (optional): the subaccount that holds the position, when your account has more than one.
    - `slippage::Dict{String,Any}` (optional): how far from the trigger price the sell may fill, as a dictionary with the keys `"unit"` and `"value"`. The unit is `"bps"`, with a value between `0` and `9999`, or `"cents"`, with a value between `0` and `99`. A value of `0` allows no slippage.
    - `kind::String` (optional): the kind of exit trigger. The only value is `"bracket"`.
    - `stop_loss_price::String` (optional): the YES price at which the stop-loss sells, in dollars written as text, e.g. `"0.3000"`.
    - `take_profit_price::String` (optional): the YES price at which the take-profit sells, in dollars written as text, e.g. `"0.8000"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiSetEventContractExitTriggerEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, an amount that is not a number written as text, a dictionary without the keys it must hold, or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiSetEventContractExitTriggerEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000", take_profit_price = "0.8000",
    stop_loss_price = "0.3000"));
```
"""
function build(model::Type{MyKalshiSetEventContractExitTriggerEndpointModel}, data::NamedTuple)::MyKalshiSetEventContractExitTriggerEndpointModel

    name = "MyKalshiSetEventContractExitTriggerEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.slippage = _optional_value(data, :slippage, Dict{String,Any}, name);
    endpoint.kind = _optional_value(data, :kind, String, name);
    endpoint.stop_loss_price = _optional_value(data, :stop_loss_price, String, name);
    endpoint.take_profit_price = _optional_value(data, :take_profit_price, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiSetEventContractExitTriggerEndpointModel) -> String

Build the URL string for the `/portfolio/positions/{ticker}/exit_trigger` endpoint of the Kalshi API.
An HTTP PUT call to this URL sets a take-profit and stop-loss bracket on an open position.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiSetEventContractExitTriggerEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/positions/<ticker>/exit_trigger"`.
  A parameter the model leaves unset is left out of the query string.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiSetEventContractExitTriggerEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000", take_profit_price = "0.8000",
    stop_loss_price = "0.3000"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiSetEventContractExitTriggerEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/positions/$(ticker)/exit_trigger";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

# the JSON body of the PUT /portfolio/positions/{ticker}/exit_trigger request -
function _request_body(model::MyKalshiSetEventContractExitTriggerEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "slippage", model.slippage);
    _add_body_field!(body, "kind", model.kind);
    _add_body_field!(body, "stop_loss_price", model.stop_loss_price);
    _add_body_field!(body, "take_profit_price", model.take_profit_price);

    return body;
end

"""
    build(model::Type{MyKalshiGetEventContractExitTriggersEndpointModel}, data::NamedTuple) -> MyKalshiGetEventContractExitTriggersEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/positions/{ticker}/exit_trigger` endpoint from `data`, and check every value.
This endpoint returns the take-profit and stop-loss brackets on a position.

### Arguments
- `model::Type{MyKalshiGetEventContractExitTriggersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker of the position.
    - `subaccount::Int64` (optional): the subaccount that holds the position, when your account has more than one.
    - `kind::String` (optional): the kind of exit trigger. The only value is `"bracket"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetEventContractExitTriggersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetEventContractExitTriggersEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000",));
```
"""
function build(model::Type{MyKalshiGetEventContractExitTriggersEndpointModel}, data::NamedTuple)::MyKalshiGetEventContractExitTriggersEndpointModel

    name = "MyKalshiGetEventContractExitTriggersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.kind = _optional_value(data, :kind, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventContractExitTriggersEndpointModel) -> String

Build the URL string for the `/portfolio/positions/{ticker}/exit_trigger` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the take-profit and stop-loss brackets on a position.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventContractExitTriggersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/positions/<ticker>/exit_trigger"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventContractExitTriggersEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventContractExitTriggersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/positions/$(ticker)/exit_trigger";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "kind", model.kind);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiDeleteEventContractExitTriggerEndpointModel}, data::NamedTuple) -> MyKalshiDeleteEventContractExitTriggerEndpointModel

Build the endpoint model for the Kalshi `DELETE /portfolio/positions/{ticker}/exit_trigger` endpoint from `data`, and check every value.
This endpoint cancels the take-profit and stop-loss bracket on a position.

### Arguments
- `model::Type{MyKalshiDeleteEventContractExitTriggerEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ticker::String` (required): the market ticker of the position.
    - `subaccount::Int64` (optional): the subaccount that holds the position, when your account has more than one.
    - `kind::String` (optional): the kind of exit trigger. The only value is `"bracket"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiDeleteEventContractExitTriggerEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a `ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteEventContractExitTriggerEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000",));
```
"""
function build(model::Type{MyKalshiDeleteEventContractExitTriggerEndpointModel}, data::NamedTuple)::MyKalshiDeleteEventContractExitTriggerEndpointModel

    name = "MyKalshiDeleteEventContractExitTriggerEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ticker = _required_value(data, :ticker, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.kind = _optional_value(data, :kind, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteEventContractExitTriggerEndpointModel) -> String

Build the URL string for the `/portfolio/positions/{ticker}/exit_trigger` endpoint of the Kalshi API.
An HTTP DELETE call to this URL cancels the take-profit and stop-loss bracket on a position.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteEventContractExitTriggerEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/positions/<ticker>/exit_trigger"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteEventContractExitTriggerEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteEventContractExitTriggerEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    ticker = HTTP.escapeuri(model.ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/positions/$(ticker)/exit_trigger";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "kind", model.kind);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiIntraExchangeInstanceTransferEndpointModel}, data::NamedTuple) -> MyKalshiIntraExchangeInstanceTransferEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/intra_exchange_instance_transfer` endpoint from `data`, and check every value.
This endpoint moves your money between exchange instances, or between your Predictions account and your Perps account.

### Arguments
- `model::Type{MyKalshiIntraExchangeInstanceTransferEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `client_transfer_id::String` (optional): an identifier of your own for the transfer, a UUID, so that a retry of the same request does not move the money twice.
    - `source::String` (required): the kind of account the money leaves: `"event_contract"` or `"margined"`. The Predictions account is `"event_contract"`, and the Perps account is `"margined"`.
    - `destination::String` (required): the kind of account the money goes to: `"event_contract"` or `"margined"`.
    - `amount::Int64` (required): the amount to move, in hundredths of a cent, at least `1`. An amount of `10000` is one dollar.
    - `source_exchange_shard::Int64` (optional): the exchange instance the money leaves, between `0` and `100`.
    - `destination_exchange_shard::Int64` (optional): the exchange instance the money goes to, between `0` and `100`.
    - `source_subaccount::Int64` (optional): the subaccount the money leaves; `0` is the primary account.
    - `destination_subaccount::Int64` (optional): the subaccount the money goes to; `0` is the primary account.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiIntraExchangeInstanceTransferEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiIntraExchangeInstanceTransferEndpointModel, (
    source = "event_contract", destination = "margined", amount = 10000));
```
"""
function build(model::Type{MyKalshiIntraExchangeInstanceTransferEndpointModel}, data::NamedTuple)::MyKalshiIntraExchangeInstanceTransferEndpointModel

    name = "MyKalshiIntraExchangeInstanceTransferEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.client_transfer_id = _optional_value(data, :client_transfer_id, String, name);
    endpoint.source = _required_value(data, :source, String, name);
    endpoint.destination = _required_value(data, :destination, String, name);
    endpoint.amount = _required_value(data, :amount, Int64, name);
    endpoint.source_exchange_shard = _optional_value(data, :source_exchange_shard, Int64, name);
    endpoint.destination_exchange_shard = _optional_value(data, :destination_exchange_shard, Int64, name);
    endpoint.source_subaccount = _optional_value(data, :source_subaccount, Int64, name);
    endpoint.destination_subaccount = _optional_value(data, :destination_subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiIntraExchangeInstanceTransferEndpointModel) -> String

Build the URL string for the `/portfolio/intra_exchange_instance_transfer` endpoint of the Kalshi API.
An HTTP POST call to this URL moves your money between exchange instances, or between your Predictions account and your Perps account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiIntraExchangeInstanceTransferEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/intra_exchange_instance_transfer"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiIntraExchangeInstanceTransferEndpointModel, (
    source = "event_contract", destination = "margined", amount = 10000));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiIntraExchangeInstanceTransferEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/intra_exchange_instance_transfer";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /portfolio/intra_exchange_instance_transfer request -
function _request_body(model::MyKalshiIntraExchangeInstanceTransferEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "client_transfer_id", model.client_transfer_id);
    _add_body_field!(body, "source", model.source);
    _add_body_field!(body, "destination", model.destination);
    _add_body_field!(body, "amount", model.amount);
    _add_body_field!(body, "source_exchange_shard", model.source_exchange_shard);
    _add_body_field!(body, "destination_exchange_shard", model.destination_exchange_shard);
    _add_body_field!(body, "source_subaccount", model.source_subaccount);
    _add_body_field!(body, "destination_subaccount", model.destination_subaccount);

    return body;
end

"""
    build(model::Type{MyKalshiGetIntraExchangeInstanceTransfersEndpointModel}, data::NamedTuple) -> MyKalshiGetIntraExchangeInstanceTransfersEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/intra_exchange_instance_transfers` endpoint from `data`, and check every value.
This endpoint returns your transfers between exchange instances, newest first.

### Arguments
- `model::Type{MyKalshiGetIntraExchangeInstanceTransfersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of transfers on one page, between `1` and `500`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetIntraExchangeInstanceTransfersEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetIntraExchangeInstanceTransfersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetIntraExchangeInstanceTransfersEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetIntraExchangeInstanceTransfersEndpointModel}, data::NamedTuple)::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel

    name = "MyKalshiGetIntraExchangeInstanceTransfersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel) -> String

Build the URL string for the `/portfolio/intra_exchange_instance_transfers` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your transfers between exchange instances, newest first.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/intra_exchange_instance_transfers"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetIntraExchangeInstanceTransfersEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/intra_exchange_instance_transfers";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetIntraExchangeInstanceTransferEndpointModel}, data::NamedTuple) -> MyKalshiGetIntraExchangeInstanceTransferEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/intra_exchange_instance_transfers/{transfer_id}` endpoint from `data`, and check every value.
This endpoint returns one of your transfers between exchange instances.

### Arguments
- `model::Type{MyKalshiGetIntraExchangeInstanceTransferEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `transfer_id::String` (required): the identifier that the exchange returned when the transfer was made.

### Returns
- `MyKalshiGetIntraExchangeInstanceTransferEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `transfer_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetIntraExchangeInstanceTransferEndpointModel, (
    transfer_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetIntraExchangeInstanceTransferEndpointModel}, data::NamedTuple)::MyKalshiGetIntraExchangeInstanceTransferEndpointModel

    name = "MyKalshiGetIntraExchangeInstanceTransferEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.transfer_id = _required_value(data, :transfer_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetIntraExchangeInstanceTransferEndpointModel) -> String

Build the URL string for the `/portfolio/intra_exchange_instance_transfers/{transfer_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one of your transfers between exchange instances.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetIntraExchangeInstanceTransferEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/intra_exchange_instance_transfers/<transfer_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetIntraExchangeInstanceTransferEndpointModel, (
    transfer_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetIntraExchangeInstanceTransferEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    transfer_id = HTTP.escapeuri(model.transfer_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/intra_exchange_instance_transfers/$(transfer_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCreateSubaccountEndpointModel}, data::NamedTuple) -> MyKalshiCreateSubaccountEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/subaccounts` endpoint from `data`, and check every value.
This endpoint creates a subaccount of your account.

### Arguments
- `model::Type{MyKalshiCreateSubaccountEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `exchange_index::Int64` (optional): the exchange instance to create the subaccount on.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiCreateSubaccountEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiCreateSubaccountEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds a negative number.

### Example
```julia
model = build(MyKalshiCreateSubaccountEndpointModel);
```
"""
function build(model::Type{MyKalshiCreateSubaccountEndpointModel}, data::NamedTuple)::MyKalshiCreateSubaccountEndpointModel

    name = "MyKalshiCreateSubaccountEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateSubaccountEndpointModel) -> String

Build the URL string for the `/portfolio/subaccounts` endpoint of the Kalshi API.
An HTTP POST call to this URL creates a subaccount of your account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateSubaccountEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/subaccounts"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateSubaccountEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateSubaccountEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/subaccounts";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /portfolio/subaccounts request -
function _request_body(model::MyKalshiCreateSubaccountEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "exchange_index", model.exchange_index);

    return body;
end

"""
    build(model::Type{MyKalshiApplySubaccountTransferEndpointModel}, data::NamedTuple) -> MyKalshiApplySubaccountTransferEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/subaccounts/transfer` endpoint from `data`, and check every value.
This endpoint moves money between two of your subaccounts.

### Arguments
- `model::Type{MyKalshiApplySubaccountTransferEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `client_transfer_id::String` (required): an identifier of your own for the transfer, a UUID, so that a retry of the same request does not move the money twice.
    - `from_subaccount::Int64` (required): the subaccount the money leaves: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
    - `to_subaccount::Int64` (required): the subaccount the money goes to: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
    - `amount_cents::Int64` (required): the amount to move, in cents, at least `1`.
    - `exchange_index::Int64` (optional): the exchange instance on which to move the money.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiApplySubaccountTransferEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiApplySubaccountTransferEndpointModel, (
    client_transfer_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", from_subaccount = 0,
    to_subaccount = 1, amount_cents = 500));
```
"""
function build(model::Type{MyKalshiApplySubaccountTransferEndpointModel}, data::NamedTuple)::MyKalshiApplySubaccountTransferEndpointModel

    name = "MyKalshiApplySubaccountTransferEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.client_transfer_id = _required_value(data, :client_transfer_id, String, name);
    endpoint.from_subaccount = _required_value(data, :from_subaccount, Int64, name);
    endpoint.to_subaccount = _required_value(data, :to_subaccount, Int64, name);
    endpoint.amount_cents = _required_value(data, :amount_cents, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiApplySubaccountTransferEndpointModel) -> String

Build the URL string for the `/portfolio/subaccounts/transfer` endpoint of the Kalshi API.
An HTTP POST call to this URL moves money between two of your subaccounts.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiApplySubaccountTransferEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/subaccounts/transfer"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiApplySubaccountTransferEndpointModel, (
    client_transfer_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", from_subaccount = 0,
    to_subaccount = 1, amount_cents = 500));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiApplySubaccountTransferEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/subaccounts/transfer";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /portfolio/subaccounts/transfer request -
function _request_body(model::MyKalshiApplySubaccountTransferEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "client_transfer_id", model.client_transfer_id);
    _add_body_field!(body, "from_subaccount", model.from_subaccount);
    _add_body_field!(body, "to_subaccount", model.to_subaccount);
    _add_body_field!(body, "amount_cents", model.amount_cents);
    _add_body_field!(body, "exchange_index", model.exchange_index);

    return body;
end

"""
    build(model::Type{MyKalshiGetSubaccountBalancesEndpointModel}, data::NamedTuple) -> MyKalshiGetSubaccountBalancesEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/subaccounts/balances` endpoint.
This endpoint returns the balance of every subaccount, the primary account included.

### Arguments
- `model::Type{MyKalshiGetSubaccountBalancesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetSubaccountBalancesEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetSubaccountBalancesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetSubaccountBalancesEndpointModel);
```
"""
function build(model::Type{MyKalshiGetSubaccountBalancesEndpointModel}, data::NamedTuple)::MyKalshiGetSubaccountBalancesEndpointModel

    name = "MyKalshiGetSubaccountBalancesEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetSubaccountBalancesEndpointModel) -> String

Build the URL string for the `/portfolio/subaccounts/balances` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the balance of every subaccount, the primary account included.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSubaccountBalancesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/subaccounts/balances"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSubaccountBalancesEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSubaccountBalancesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/subaccounts/balances";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetSubaccountTransfersEndpointModel}, data::NamedTuple) -> MyKalshiGetSubaccountTransfersEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/subaccounts/transfers` endpoint from `data`, and check every value.
This endpoint returns your transfers between subaccounts, newest first.

### Arguments
- `model::Type{MyKalshiGetSubaccountTransfersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of transfers on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetSubaccountTransfersEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetSubaccountTransfersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetSubaccountTransfersEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetSubaccountTransfersEndpointModel}, data::NamedTuple)::MyKalshiGetSubaccountTransfersEndpointModel

    name = "MyKalshiGetSubaccountTransfersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSubaccountTransfersEndpointModel) -> String

Build the URL string for the `/portfolio/subaccounts/transfers` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your transfers between subaccounts, newest first.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSubaccountTransfersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/subaccounts/transfers"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSubaccountTransfersEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSubaccountTransfersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/subaccounts/transfers";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiUpdateSubaccountNettingEndpointModel}, data::NamedTuple) -> MyKalshiUpdateSubaccountNettingEndpointModel

Build the endpoint model for the Kalshi `PUT /portfolio/subaccounts/netting` endpoint from `data`, and check every value.
This endpoint switches the netting setting of one subaccount on or off.

### Arguments
- `model::Type{MyKalshiUpdateSubaccountNettingEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subaccount_number::Int64` (required): the subaccount: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
    - `enabled::Bool` (required): whether netting is on for the subaccount.

### Returns
- `MyKalshiUpdateSubaccountNettingEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number.

### Example
```julia
model = build(MyKalshiUpdateSubaccountNettingEndpointModel, (
    subaccount_number = 1, enabled = true));
```
"""
function build(model::Type{MyKalshiUpdateSubaccountNettingEndpointModel}, data::NamedTuple)::MyKalshiUpdateSubaccountNettingEndpointModel

    name = "MyKalshiUpdateSubaccountNettingEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subaccount_number = _required_value(data, :subaccount_number, Int64, name);
    endpoint.enabled = _required_value(data, :enabled, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiUpdateSubaccountNettingEndpointModel) -> String

Build the URL string for the `/portfolio/subaccounts/netting` endpoint of the Kalshi API.
An HTTP PUT call to this URL switches the netting setting of one subaccount on or off.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiUpdateSubaccountNettingEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/subaccounts/netting"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiUpdateSubaccountNettingEndpointModel, (
    subaccount_number = 1, enabled = true));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiUpdateSubaccountNettingEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/subaccounts/netting";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the PUT /portfolio/subaccounts/netting request -
function _request_body(model::MyKalshiUpdateSubaccountNettingEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "subaccount_number", model.subaccount_number);
    _add_body_field!(body, "enabled", model.enabled);

    return body;
end

"""
    build(model::Type{MyKalshiGetSubaccountNettingEndpointModel}, data::NamedTuple) -> MyKalshiGetSubaccountNettingEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/subaccounts/netting` endpoint.
This endpoint returns the netting setting of every subaccount.

### Arguments
- `model::Type{MyKalshiGetSubaccountNettingEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetSubaccountNettingEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetSubaccountNettingEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetSubaccountNettingEndpointModel);
```
"""
function build(model::Type{MyKalshiGetSubaccountNettingEndpointModel}, data::NamedTuple)::MyKalshiGetSubaccountNettingEndpointModel

    name = "MyKalshiGetSubaccountNettingEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetSubaccountNettingEndpointModel) -> String

Build the URL string for the `/portfolio/subaccounts/netting` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the netting setting of every subaccount.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSubaccountNettingEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/subaccounts/netting"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetSubaccountNettingEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSubaccountNettingEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/subaccounts/netting";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetCreditHistoryEndpointModel}, data::NamedTuple) -> MyKalshiGetCreditHistoryEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/credit_history` endpoint from `data`, and check every value.
This endpoint returns the credits to your account, newest first.

### Arguments
- `model::Type{MyKalshiGetCreditHistoryEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of credits on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `min_ts::Int64` (optional): the earliest time a credit was created, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the time before which a credit was created, as a unix timestamp in seconds.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetCreditHistoryEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetCreditHistoryEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetCreditHistoryEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetCreditHistoryEndpointModel}, data::NamedTuple)::MyKalshiGetCreditHistoryEndpointModel

    name = "MyKalshiGetCreditHistoryEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetCreditHistoryEndpointModel) -> String

Build the URL string for the `/portfolio/credit_history` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the credits to your account, newest first.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetCreditHistoryEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/credit_history"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetCreditHistoryEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetCreditHistoryEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/credit_history";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetDepositsEndpointModel}, data::NamedTuple) -> MyKalshiGetDepositsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/deposits` endpoint from `data`, and check every value.
This endpoint returns the deposits into your account.

### Arguments
- `model::Type{MyKalshiGetDepositsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of deposits on one page, between `1` and `500`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetDepositsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetDepositsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetDepositsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetDepositsEndpointModel}, data::NamedTuple)::MyKalshiGetDepositsEndpointModel

    name = "MyKalshiGetDepositsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetDepositsEndpointModel) -> String

Build the URL string for the `/portfolio/deposits` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the deposits into your account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetDepositsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/deposits"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetDepositsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetDepositsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/deposits";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetWithdrawalsEndpointModel}, data::NamedTuple) -> MyKalshiGetWithdrawalsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/withdrawals` endpoint from `data`, and check every value.
This endpoint returns the withdrawals from your account.

### Arguments
- `model::Type{MyKalshiGetWithdrawalsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (optional): the largest number of withdrawals on one page, between `1` and `500`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetWithdrawalsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetWithdrawalsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetWithdrawalsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetWithdrawalsEndpointModel}, data::NamedTuple)::MyKalshiGetWithdrawalsEndpointModel

    name = "MyKalshiGetWithdrawalsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetWithdrawalsEndpointModel) -> String

Build the URL string for the `/portfolio/withdrawals` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the withdrawals from your account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetWithdrawalsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/withdrawals"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetWithdrawalsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetWithdrawalsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/withdrawals";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel}, data::NamedTuple) -> MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/summary/total_resting_order_value` endpoint.
This endpoint returns the value of your resting orders, in total and by exchange instance.

### Arguments
- `model::Type{MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel);
```
"""
function build(model::Type{MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel}, data::NamedTuple)::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel

    name = "MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel) -> String

Build the URL string for the `/portfolio/summary/total_resting_order_value` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the value of your resting orders, in total and by exchange instance.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/summary/total_resting_order_value"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/summary/total_resting_order_value";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetTargetBalanceAllocationEndpointModel}, data::NamedTuple) -> MyKalshiGetTargetBalanceAllocationEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/target_balance_allocation` endpoint.
This endpoint returns the target share of your balance that each exchange instance holds.

### Arguments
- `model::Type{MyKalshiGetTargetBalanceAllocationEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetTargetBalanceAllocationEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetTargetBalanceAllocationEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetTargetBalanceAllocationEndpointModel);
```
"""
function build(model::Type{MyKalshiGetTargetBalanceAllocationEndpointModel}, data::NamedTuple)::MyKalshiGetTargetBalanceAllocationEndpointModel

    name = "MyKalshiGetTargetBalanceAllocationEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetTargetBalanceAllocationEndpointModel) -> String

Build the URL string for the `/portfolio/target_balance_allocation` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the target share of your balance that each exchange instance holds.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetTargetBalanceAllocationEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/target_balance_allocation"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetTargetBalanceAllocationEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetTargetBalanceAllocationEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/target_balance_allocation";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiSetTargetBalanceAllocationEndpointModel}, data::NamedTuple) -> MyKalshiSetTargetBalanceAllocationEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/target_balance_allocation` endpoint from `data`, and check every value.
This endpoint sets the target share of your balance that each exchange instance holds.

### Arguments
- `model::Type{MyKalshiSetTargetBalanceAllocationEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `allocations::Vector{Dict{String,Any}}` (required): the shares, one dictionary for each exchange instance with the keys `"exchange_index"` and `"percent"`, at most `101` exchange instances. The percent is a whole number between `0` and `100`.
    - `resting_margin_reservation::String` (optional): the collateral that an automatic move leaves behind for your resting orders: `"none"`, `"max"`, or `"sum"`. The value `"none"` leaves nothing, `"max"` leaves the largest commitment of one side of one market, and `"sum"` leaves the margin of every resting order. The exchange uses `"sum"` when the key is left out.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiSetTargetBalanceAllocationEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a value outside the range or the list given for its key, a list with too few or too many entries, or a dictionary without the keys it must hold.

### Example
```julia
model = build(MyKalshiSetTargetBalanceAllocationEndpointModel, (
    allocations = [Dict("exchange_index" => 0, "percent" => 100)],));
```
"""
function build(model::Type{MyKalshiSetTargetBalanceAllocationEndpointModel}, data::NamedTuple)::MyKalshiSetTargetBalanceAllocationEndpointModel

    name = "MyKalshiSetTargetBalanceAllocationEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.allocations = _required_value(data, :allocations, Vector{Dict{String,Any}}, name);
    endpoint.resting_margin_reservation = _optional_value(data, :resting_margin_reservation, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiSetTargetBalanceAllocationEndpointModel) -> String

Build the URL string for the `/portfolio/target_balance_allocation` endpoint of the Kalshi API.
An HTTP POST call to this URL sets the target share of your balance that each exchange instance holds.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiSetTargetBalanceAllocationEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/target_balance_allocation"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiSetTargetBalanceAllocationEndpointModel, (
    allocations = [Dict("exchange_index" => 0, "percent" => 100)],));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiSetTargetBalanceAllocationEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/target_balance_allocation";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /portfolio/target_balance_allocation request -
function _request_body(model::MyKalshiSetTargetBalanceAllocationEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "allocations", model.allocations);
    _add_body_field!(body, "resting_margin_reservation", model.resting_margin_reservation);

    return body;
end

"""
    build(model::Type{MyKalshiCreateOrderWithExitTriggerEndpointModel}, data::NamedTuple) -> MyKalshiCreateOrderWithExitTriggerEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/events/orders/with_exit_trigger` endpoint from `data`, and check every value.
This endpoint places one order with a take-profit or stop-loss bracket attached, and returns the order.

The [`submit`](@ref) function builds this model for you when you pass it the `exit_trigger`
keyword, so you rarely call this method yourself.

### Arguments
- `model::Type{MyKalshiCreateOrderWithExitTriggerEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `payload::Dict{String,Any}` (required): the JSON body of the request, as a dictionary. The dictionary must hold the keys of an order, `"ticker"`, `"side"`, `"count"`, `"price"`, `"time_in_force"`, and `"self_trade_prevention_type"`, and an `"exit_trigger"` dictionary.

### Returns
- `MyKalshiCreateOrderWithExitTriggerEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a payload without the keys it must hold.

### Example
```julia
payload = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross",
    "exit_trigger" => Dict{String,Any}("take_profit_price" => "0.8000"));
model = build(MyKalshiCreateOrderWithExitTriggerEndpointModel, (payload = payload,));
```
"""
function build(model::Type{MyKalshiCreateOrderWithExitTriggerEndpointModel}, data::NamedTuple)::MyKalshiCreateOrderWithExitTriggerEndpointModel

    name = "MyKalshiCreateOrderWithExitTriggerEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.payload = _required_value(data, :payload, Dict{String,Any}, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateOrderWithExitTriggerEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/with_exit_trigger` endpoint of the Kalshi API.
An HTTP POST call to this URL places one order with a take-profit or stop-loss bracket attached, and returns the order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateOrderWithExitTriggerEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/with_exit_trigger"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
payload = Dict{String,Any}("ticker" => "KXBTCD-26DEC31-T100000", "side" => "bid",
    "count" => "1.00", "price" => "0.4200", "time_in_force" => "good_till_canceled",
    "self_trade_prevention_type" => "taker_at_cross",
    "exit_trigger" => Dict{String,Any}("take_profit_price" => "0.8000"));
model = build(MyKalshiCreateOrderWithExitTriggerEndpointModel, (payload = payload,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateOrderWithExitTriggerEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/with_exit_trigger";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetOrderGroupsEndpointModel}, data::NamedTuple) -> MyKalshiGetOrderGroupsEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/order_groups` endpoint from `data`, and check every value.
This endpoint returns your order groups.

### Arguments
- `model::Type{MyKalshiGetOrderGroupsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subaccount::Int64` (optional): the subaccount whose order groups to read, when your account has more than one.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetOrderGroupsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetOrderGroupsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds a negative number.

### Example
```julia
model = build(MyKalshiGetOrderGroupsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetOrderGroupsEndpointModel}, data::NamedTuple)::MyKalshiGetOrderGroupsEndpointModel

    name = "MyKalshiGetOrderGroupsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderGroupsEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your order groups.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderGroupsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetOrderGroupsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderGroupsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateOrderGroupEndpointModel}, data::NamedTuple) -> MyKalshiCreateOrderGroupEndpointModel

Build the endpoint model for the Kalshi `POST /portfolio/order_groups/create` endpoint from `data`, and check every value.
This endpoint creates an order group, a set of orders that share a limit on the contracts matched over a rolling window.

### Arguments
- `model::Type{MyKalshiCreateOrderGroupEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subaccount::Int64` (optional): the subaccount of the order group: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
    - `contracts_limit::Int64` (optional): the limit of the group, in whole contracts, at least `1`.
    - `contracts_limit_fp::String` (optional): the limit of the group as a count of contracts written as text, e.g. `"10.00"`.
    - `exchange_index::Int64` (optional): the exchange instance of the order group.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiCreateOrderGroupEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiCreateOrderGroupEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or an amount that is not a number written as text.

### Example
```julia
model = build(MyKalshiCreateOrderGroupEndpointModel, (contracts_limit = 10,));
```
"""
function build(model::Type{MyKalshiCreateOrderGroupEndpointModel}, data::NamedTuple)::MyKalshiCreateOrderGroupEndpointModel

    name = "MyKalshiCreateOrderGroupEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.contracts_limit = _optional_value(data, :contracts_limit, Int64, name);
    endpoint.contracts_limit_fp = _optional_value(data, :contracts_limit_fp, String, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateOrderGroupEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups/create` endpoint of the Kalshi API.
An HTTP POST call to this URL creates an order group, a set of orders that share a limit on the contracts matched over a rolling window.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateOrderGroupEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups/create"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateOrderGroupEndpointModel, (contracts_limit = 10,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateOrderGroupEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups/create";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /portfolio/order_groups/create request -
function _request_body(model::MyKalshiCreateOrderGroupEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "subaccount", model.subaccount);
    _add_body_field!(body, "contracts_limit", model.contracts_limit);
    _add_body_field!(body, "contracts_limit_fp", model.contracts_limit_fp);
    _add_body_field!(body, "exchange_index", model.exchange_index);

    return body;
end

"""
    build(model::Type{MyKalshiGetOrderGroupEndpointModel}, data::NamedTuple) -> MyKalshiGetOrderGroupEndpointModel

Build the endpoint model for the Kalshi `GET /portfolio/order_groups/{order_group_id}` endpoint from `data`, and check every value.
This endpoint returns one order group: its limit, the identifiers of its resting orders, and whether the group has been triggered.

### Arguments
- `model::Type{MyKalshiGetOrderGroupEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_group_id::String` (required): the identifier of the order group.
    - `subaccount::Int64` (optional): the subaccount of the order group, when your account has more than one.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetOrderGroupEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number or an `order_group_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetOrderGroupEndpointModel}, data::NamedTuple)::MyKalshiGetOrderGroupEndpointModel

    name = "MyKalshiGetOrderGroupEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_group_id = _required_value(data, :order_group_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderGroupEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups/{order_group_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one order group: its limit, the identifiers of its resting orders, and whether the group has been triggered.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderGroupEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups/<order_group_id>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderGroupEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_group_id = HTTP.escapeuri(model.order_group_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups/$(order_group_id)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiDeleteOrderGroupEndpointModel}, data::NamedTuple) -> MyKalshiDeleteOrderGroupEndpointModel

Build the endpoint model for the Kalshi `DELETE /portfolio/order_groups/{order_group_id}` endpoint from `data`, and check every value.
This endpoint deletes an order group and cancels every order in the group.

### Arguments
- `model::Type{MyKalshiDeleteOrderGroupEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_group_id::String` (required): the identifier of the order group.
    - `subaccount::Int64` (optional): the subaccount of the order group, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance of the order group.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiDeleteOrderGroupEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number or an `order_group_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiDeleteOrderGroupEndpointModel}, data::NamedTuple)::MyKalshiDeleteOrderGroupEndpointModel

    name = "MyKalshiDeleteOrderGroupEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_group_id = _required_value(data, :order_group_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteOrderGroupEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups/{order_group_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL deletes an order group and cancels every order in the group.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteOrderGroupEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups/<order_group_id>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteOrderGroupEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_group_id = HTTP.escapeuri(model.order_group_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups/$(order_group_id)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiResetOrderGroupEndpointModel}, data::NamedTuple) -> MyKalshiResetOrderGroupEndpointModel

Build the endpoint model for the Kalshi `PUT /portfolio/order_groups/{order_group_id}/reset` endpoint from `data`, and check every value.
This endpoint resets the count of matched contracts of an order group to zero, so that the group takes orders again.

### Arguments
- `model::Type{MyKalshiResetOrderGroupEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_group_id::String` (required): the identifier of the order group.
    - `subaccount::Int64` (optional): the subaccount of the order group, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance of the order group.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiResetOrderGroupEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number or an `order_group_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiResetOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiResetOrderGroupEndpointModel}, data::NamedTuple)::MyKalshiResetOrderGroupEndpointModel

    name = "MyKalshiResetOrderGroupEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_group_id = _required_value(data, :order_group_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiResetOrderGroupEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups/{order_group_id}/reset` endpoint of the Kalshi API.
An HTTP PUT call to this URL resets the count of matched contracts of an order group to zero, so that the group takes orders again.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiResetOrderGroupEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups/<order_group_id>/reset"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiResetOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiResetOrderGroupEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_group_id = HTTP.escapeuri(model.order_group_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups/$(order_group_id)/reset";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiTriggerOrderGroupEndpointModel}, data::NamedTuple) -> MyKalshiTriggerOrderGroupEndpointModel

Build the endpoint model for the Kalshi `PUT /portfolio/order_groups/{order_group_id}/trigger` endpoint from `data`, and check every value.
This endpoint triggers an order group: the exchange cancels every order in the group and takes no new order in the group until the group is reset.

### Arguments
- `model::Type{MyKalshiTriggerOrderGroupEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_group_id::String` (required): the identifier of the order group.
    - `subaccount::Int64` (optional): the subaccount of the order group, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance of the order group.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiTriggerOrderGroupEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number or an `order_group_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiTriggerOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiTriggerOrderGroupEndpointModel}, data::NamedTuple)::MyKalshiTriggerOrderGroupEndpointModel

    name = "MyKalshiTriggerOrderGroupEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_group_id = _required_value(data, :order_group_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiTriggerOrderGroupEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups/{order_group_id}/trigger` endpoint of the Kalshi API.
An HTTP PUT call to this URL triggers an order group: the exchange cancels every order in the group and takes no new order in the group until the group is reset.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiTriggerOrderGroupEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups/<order_group_id>/trigger"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiTriggerOrderGroupEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiTriggerOrderGroupEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_group_id = HTTP.escapeuri(model.order_group_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups/$(order_group_id)/trigger";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiUpdateOrderGroupLimitEndpointModel}, data::NamedTuple) -> MyKalshiUpdateOrderGroupLimitEndpointModel

Build the endpoint model for the Kalshi `PUT /portfolio/order_groups/{order_group_id}/limit` endpoint from `data`, and check every value.
This endpoint changes the limit of an order group.

### Arguments
- `model::Type{MyKalshiUpdateOrderGroupLimitEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `order_group_id::String` (required): the identifier of the order group.
    - `subaccount::Int64` (optional): the subaccount of the order group, when your account has more than one.
    - `exchange_index::Int64` (optional): the exchange instance of the order group.
    - `contracts_limit::Int64` (optional): the new limit of the group, in whole contracts, at least `1`.
    - `contracts_limit_fp::String` (optional): the new limit of the group as a count of contracts written as text, e.g. `"10.00"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiUpdateOrderGroupLimitEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, an amount that is not a number written as text, or an `order_group_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiUpdateOrderGroupLimitEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", contracts_limit = 10));
```
"""
function build(model::Type{MyKalshiUpdateOrderGroupLimitEndpointModel}, data::NamedTuple)::MyKalshiUpdateOrderGroupLimitEndpointModel

    name = "MyKalshiUpdateOrderGroupLimitEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.order_group_id = _required_value(data, :order_group_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.exchange_index = _optional_value(data, :exchange_index, Int64, name);
    endpoint.contracts_limit = _optional_value(data, :contracts_limit, Int64, name);
    endpoint.contracts_limit_fp = _optional_value(data, :contracts_limit_fp, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiUpdateOrderGroupLimitEndpointModel) -> String

Build the URL string for the `/portfolio/order_groups/{order_group_id}/limit` endpoint of the Kalshi API.
An HTTP PUT call to this URL changes the limit of an order group.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiUpdateOrderGroupLimitEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/order_groups/<order_group_id>/limit"`.
  A parameter the model leaves unset is left out of the query string.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiUpdateOrderGroupLimitEndpointModel, (
    order_group_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", contracts_limit = 10));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiUpdateOrderGroupLimitEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    order_group_id = HTTP.escapeuri(model.order_group_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/order_groups/$(order_group_id)/limit";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

# the JSON body of the PUT /portfolio/order_groups/{order_group_id}/limit request -
function _request_body(model::MyKalshiUpdateOrderGroupLimitEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "contracts_limit", model.contracts_limit);
    _add_body_field!(body, "contracts_limit_fp", model.contracts_limit_fp);

    return body;
end

"""
    build(model::Type{MyKalshiGetCommunicationsIDEndpointModel}, data::NamedTuple) -> MyKalshiGetCommunicationsIDEndpointModel

Build the endpoint model for the Kalshi `GET /communications/id` endpoint.
This endpoint returns your communications identifier, the public name that other traders see on your requests for quotes and on your quotes.

### Arguments
- `model::Type{MyKalshiGetCommunicationsIDEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetCommunicationsIDEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetCommunicationsIDEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetCommunicationsIDEndpointModel);
```
"""
function build(model::Type{MyKalshiGetCommunicationsIDEndpointModel}, data::NamedTuple)::MyKalshiGetCommunicationsIDEndpointModel

    name = "MyKalshiGetCommunicationsIDEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetCommunicationsIDEndpointModel) -> String

Build the URL string for the `/communications/id` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your communications identifier, the public name that other traders see on your requests for quotes and on your quotes.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetCommunicationsIDEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/id"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetCommunicationsIDEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetCommunicationsIDEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/id";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetBlockTradeProposalsEndpointModel}, data::NamedTuple) -> MyKalshiGetBlockTradeProposalsEndpointModel

Build the endpoint model for the Kalshi `GET /communications/block-trade-proposals` endpoint from `data`, and check every value.
This endpoint returns the block trade proposals that you can see.

### Arguments
- `model::Type{MyKalshiGetBlockTradeProposalsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `market_ticker::String` (optional): restrict the result to one market.
    - `limit::Int64` (optional): the largest number of proposals on one page, between `1` and `100`.
    - `status::String` (optional): restrict by status: `"pending"`, `"executed"`, `"cancelled"`, or `"rejected"`.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetBlockTradeProposalsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetBlockTradeProposalsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetBlockTradeProposalsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetBlockTradeProposalsEndpointModel}, data::NamedTuple)::MyKalshiGetBlockTradeProposalsEndpointModel

    name = "MyKalshiGetBlockTradeProposalsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.market_ticker = _optional_value(data, :market_ticker, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.status = _optional_value(data, :status, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetBlockTradeProposalsEndpointModel) -> String

Build the URL string for the `/communications/block-trade-proposals` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the block trade proposals that you can see.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetBlockTradeProposalsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/block-trade-proposals"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetBlockTradeProposalsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetBlockTradeProposalsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/block-trade-proposals";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "market_ticker", model.market_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "status", model.status);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiProposeBlockTradeEndpointModel}, data::NamedTuple) -> MyKalshiProposeBlockTradeEndpointModel

Build the endpoint model for the Kalshi `POST /communications/block-trade-proposals` endpoint from `data`, and check every value.
This endpoint proposes a block trade, a large trade between two named accounts at an agreed price.

### Arguments
- `model::Type{MyKalshiProposeBlockTradeEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `buyer_user_id::String` (required): the user identifier of the buyer.
    - `buyer_subtrader_id::String` (optional): the subtrader of the buyer. Give this key or `buyer_subaccount`, not both.
    - `buyer_subaccount::Int64` (optional): the subaccount of the buyer, between `0` and `63`. Give this key or `buyer_subtrader_id`, not both.
    - `seller_user_id::String` (required): the user identifier of the seller.
    - `seller_subtrader_id::String` (optional): the subtrader of the seller. Give this key or `seller_subaccount`, not both.
    - `seller_subaccount::Int64` (optional): the subaccount of the seller, between `0` and `63`. Give this key or `seller_subtrader_id`, not both.
    - `market_ticker::String` (required): the market of the trade.
    - `price_centi_cents::Int64` (required): the price of one contract, in hundredths of a cent, at least `1`. A price of `5000` is fifty cents.
    - `centicount::Int64` (required): the number of contracts, in hundredths of a contract, at least `1`. A count of `2500000` is 25,000 contracts.
    - `maker_side::String` (required): the side of the maker of the trade: `"yes"` or `"no"`.
    - `expiration_ts::String` (required): the time at which the proposal expires, as RFC 3339 text, e.g. `"2026-12-31T17:00:00Z"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiProposeBlockTradeEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiProposeBlockTradeEndpointModel, (
    buyer_user_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    seller_user_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",
    market_ticker = "KXBTCD-26DEC31-T100000", price_centi_cents = 5000,
    centicount = 2500000, maker_side = "yes", expiration_ts = "2026-12-31T17:00:00Z"));
```
"""
function build(model::Type{MyKalshiProposeBlockTradeEndpointModel}, data::NamedTuple)::MyKalshiProposeBlockTradeEndpointModel

    name = "MyKalshiProposeBlockTradeEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.buyer_user_id = _required_value(data, :buyer_user_id, String, name);
    endpoint.buyer_subtrader_id = _optional_value(data, :buyer_subtrader_id, String, name);
    endpoint.buyer_subaccount = _optional_value(data, :buyer_subaccount, Int64, name);
    endpoint.seller_user_id = _required_value(data, :seller_user_id, String, name);
    endpoint.seller_subtrader_id = _optional_value(data, :seller_subtrader_id, String, name);
    endpoint.seller_subaccount = _optional_value(data, :seller_subaccount, Int64, name);
    endpoint.market_ticker = _required_value(data, :market_ticker, String, name);
    endpoint.price_centi_cents = _required_value(data, :price_centi_cents, Int64, name);
    endpoint.centicount = _required_value(data, :centicount, Int64, name);
    endpoint.maker_side = _required_value(data, :maker_side, String, name);
    endpoint.expiration_ts = _required_value(data, :expiration_ts, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiProposeBlockTradeEndpointModel) -> String

Build the URL string for the `/communications/block-trade-proposals` endpoint of the Kalshi API.
An HTTP POST call to this URL proposes a block trade, a large trade between two named accounts at an agreed price.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiProposeBlockTradeEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/block-trade-proposals"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiProposeBlockTradeEndpointModel, (
    buyer_user_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    seller_user_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",
    market_ticker = "KXBTCD-26DEC31-T100000", price_centi_cents = 5000,
    centicount = 2500000, maker_side = "yes", expiration_ts = "2026-12-31T17:00:00Z"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiProposeBlockTradeEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/block-trade-proposals";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /communications/block-trade-proposals request -
function _request_body(model::MyKalshiProposeBlockTradeEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "buyer_user_id", model.buyer_user_id);
    _add_body_field!(body, "buyer_subtrader_id", model.buyer_subtrader_id);
    _add_body_field!(body, "buyer_subaccount", model.buyer_subaccount);
    _add_body_field!(body, "seller_user_id", model.seller_user_id);
    _add_body_field!(body, "seller_subtrader_id", model.seller_subtrader_id);
    _add_body_field!(body, "seller_subaccount", model.seller_subaccount);
    _add_body_field!(body, "market_ticker", model.market_ticker);
    _add_body_field!(body, "price_centi_cents", model.price_centi_cents);
    _add_body_field!(body, "centicount", model.centicount);
    _add_body_field!(body, "maker_side", model.maker_side);
    _add_body_field!(body, "expiration_ts", model.expiration_ts);

    return body;
end

"""
    build(model::Type{MyKalshiCancelBlockTradeProposalEndpointModel}, data::NamedTuple) -> MyKalshiCancelBlockTradeProposalEndpointModel

Build the endpoint model for the Kalshi `DELETE /communications/block-trade-proposals/{block_trade_proposal_id}` endpoint from `data`, and check every value.
This endpoint cancels a pending block trade proposal.

### Arguments
- `model::Type{MyKalshiCancelBlockTradeProposalEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `block_trade_proposal_id::String` (required): the identifier of the block trade proposal.

### Returns
- `MyKalshiCancelBlockTradeProposalEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `block_trade_proposal_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiCancelBlockTradeProposalEndpointModel, (
    block_trade_proposal_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiCancelBlockTradeProposalEndpointModel}, data::NamedTuple)::MyKalshiCancelBlockTradeProposalEndpointModel

    name = "MyKalshiCancelBlockTradeProposalEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.block_trade_proposal_id = _required_value(data, :block_trade_proposal_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCancelBlockTradeProposalEndpointModel) -> String

Build the URL string for the `/communications/block-trade-proposals/{block_trade_proposal_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL cancels a pending block trade proposal.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCancelBlockTradeProposalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/block-trade-proposals/<block_trade_proposal_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCancelBlockTradeProposalEndpointModel, (
    block_trade_proposal_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCancelBlockTradeProposalEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    block_trade_proposal_id = HTTP.escapeuri(model.block_trade_proposal_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/block-trade-proposals/$(block_trade_proposal_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiAcceptBlockTradeProposalEndpointModel}, data::NamedTuple) -> MyKalshiAcceptBlockTradeProposalEndpointModel

Build the endpoint model for the Kalshi `POST /communications/block-trade-proposals/{block_trade_proposal_id}/accept` endpoint from `data`, and check every value.
This endpoint accepts a block trade proposal for your side of the trade.

### Arguments
- `model::Type{MyKalshiAcceptBlockTradeProposalEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `block_trade_proposal_id::String` (required): the identifier of the block trade proposal.
    - `subtrader_id::String` (optional): the subtrader to book your side onto. Give this key or `subaccount`, not both. With neither key, your side keeps the account that the proposal named.
    - `subaccount::Int64` (optional): the subaccount to book your side onto, between `0` and `63`. Give this key or `subtrader_id`, not both.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiAcceptBlockTradeProposalEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a `block_trade_proposal_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiAcceptBlockTradeProposalEndpointModel, (
    block_trade_proposal_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiAcceptBlockTradeProposalEndpointModel}, data::NamedTuple)::MyKalshiAcceptBlockTradeProposalEndpointModel

    name = "MyKalshiAcceptBlockTradeProposalEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.block_trade_proposal_id = _required_value(data, :block_trade_proposal_id, String, name);
    endpoint.subtrader_id = _optional_value(data, :subtrader_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiAcceptBlockTradeProposalEndpointModel) -> String

Build the URL string for the `/communications/block-trade-proposals/{block_trade_proposal_id}/accept` endpoint of the Kalshi API.
An HTTP POST call to this URL accepts a block trade proposal for your side of the trade.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiAcceptBlockTradeProposalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/block-trade-proposals/<block_trade_proposal_id>/accept"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiAcceptBlockTradeProposalEndpointModel, (
    block_trade_proposal_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiAcceptBlockTradeProposalEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    block_trade_proposal_id = HTTP.escapeuri(model.block_trade_proposal_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/block-trade-proposals/$(block_trade_proposal_id)/accept";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /communications/block-trade-proposals/{block_trade_proposal_id}/accept request -
function _request_body(model::MyKalshiAcceptBlockTradeProposalEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "subtrader_id", model.subtrader_id);
    _add_body_field!(body, "subaccount", model.subaccount);

    return body;
end

"""
    build(model::Type{MyKalshiRejectBlockTradeProposalEndpointModel}, data::NamedTuple) -> MyKalshiRejectBlockTradeProposalEndpointModel

Build the endpoint model for the Kalshi `POST /communications/block-trade-proposals/{block_trade_proposal_id}/reject` endpoint from `data`, and check every value.
This endpoint rejects a pending block trade proposal.

### Arguments
- `model::Type{MyKalshiRejectBlockTradeProposalEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `block_trade_proposal_id::String` (required): the identifier of the block trade proposal.

### Returns
- `MyKalshiRejectBlockTradeProposalEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `block_trade_proposal_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiRejectBlockTradeProposalEndpointModel, (
    block_trade_proposal_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiRejectBlockTradeProposalEndpointModel}, data::NamedTuple)::MyKalshiRejectBlockTradeProposalEndpointModel

    name = "MyKalshiRejectBlockTradeProposalEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.block_trade_proposal_id = _required_value(data, :block_trade_proposal_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiRejectBlockTradeProposalEndpointModel) -> String

Build the URL string for the `/communications/block-trade-proposals/{block_trade_proposal_id}/reject` endpoint of the Kalshi API.
An HTTP POST call to this URL rejects a pending block trade proposal.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiRejectBlockTradeProposalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/block-trade-proposals/<block_trade_proposal_id>/reject"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiRejectBlockTradeProposalEndpointModel, (
    block_trade_proposal_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiRejectBlockTradeProposalEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    block_trade_proposal_id = HTTP.escapeuri(model.block_trade_proposal_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/block-trade-proposals/$(block_trade_proposal_id)/reject";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetRFQsEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQsEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfqs` endpoint from `data`, and check every value.
This endpoint returns requests for quotes (RFQs), most recently updated first.

### Arguments
- `model::Type{MyKalshiGetRFQsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `market_ticker::String` (optional): restrict the result to one market.
    - `subaccount::Int64` (optional): restrict the result to one subaccount.
    - `limit::Int64` (optional): the largest number of RFQs on one page, between `1` and `100`.
    - `status::String` (optional): restrict by status: `"open"` or `"closed"`.
    - `creator_user_id::String` (optional): restrict the result to the RFQs of one user. The exchange takes your own user identifier only.
    - `user_filter::String` (optional): restrict the result to your own RFQs. The only value is `"self"`.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetRFQsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetRFQsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetRFQsEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetRFQsEndpointModel}, data::NamedTuple)::MyKalshiGetRFQsEndpointModel

    name = "MyKalshiGetRFQsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.market_ticker = _optional_value(data, :market_ticker, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.creator_user_id = _optional_value(data, :creator_user_id, String, name);
    endpoint.user_filter = _optional_value(data, :user_filter, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQsEndpointModel) -> String

Build the URL string for the `/communications/rfqs` endpoint of the Kalshi API.
An HTTP GET call to this URL returns requests for quotes (RFQs), most recently updated first.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQsEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "market_ticker", model.market_ticker);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "creator_user_id", model.creator_user_id);
    _add_query_parameter!(options, "user_filter", model.user_filter);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateRFQEndpointModel}, data::NamedTuple) -> MyKalshiCreateRFQEndpointModel

Build the endpoint model for the Kalshi `POST /communications/rfqs` endpoint from `data`, and check every value.
This endpoint creates a request for quote (RFQ) on one market.

### Arguments
- `model::Type{MyKalshiCreateRFQEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `market_ticker::String` (required): the market to request quotes on.
    - `contracts::Int64` (optional): the size of the RFQ, in whole contracts.
    - `contracts_fp::String` (optional): the size of the RFQ as a count of contracts written as text, e.g. `"10.00"`.
    - `target_cost_centi_cents::Int64` (optional): the target cost, in hundredths of a cent. Kalshi has deprecated this key; use `target_cost_dollars`.
    - `target_cost_dollars::String` (optional): the size of the RFQ as the cost you want to pay, in dollars written as text, e.g. `"25.00"`.
    - `target_cost_excludes_fees::Bool` (optional): whether the target cost is the cost before fees. When the value is `false`, which the exchange uses when the key is left out, the target cost covers the fees too.
    - `obscure_creator_id::Bool` (optional): whether to hide your communications identifier from other users until a quote executes.
    - `rest_remainder::Bool` (required): whether the part of the RFQ that does not execute stays open.
    - `replace_existing::Bool` (optional): whether to close your oldest open RFQs to make room for this RFQ.
    - `subtrader_id::String` (optional): the subtrader to create the RFQ for, for FCM members only.
    - `subaccount::Int64` (optional): the subaccount to create the RFQ for: `0` is the primary account, and `1` to `63` are the numbered subaccounts.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateRFQEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or an amount that is not a number written as text.

### Example
```julia
model = build(MyKalshiCreateRFQEndpointModel, (
    market_ticker = "KXBTCD-26DEC31-T100000", contracts = 10, rest_remainder = false));
```
"""
function build(model::Type{MyKalshiCreateRFQEndpointModel}, data::NamedTuple)::MyKalshiCreateRFQEndpointModel

    name = "MyKalshiCreateRFQEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.market_ticker = _required_value(data, :market_ticker, String, name);
    endpoint.contracts = _optional_value(data, :contracts, Int64, name);
    endpoint.contracts_fp = _optional_value(data, :contracts_fp, String, name);
    endpoint.target_cost_centi_cents = _optional_value(data, :target_cost_centi_cents, Int64, name);
    endpoint.target_cost_dollars = _optional_value(data, :target_cost_dollars, String, name);
    endpoint.target_cost_excludes_fees = _optional_value(data, :target_cost_excludes_fees, Bool, name);
    endpoint.obscure_creator_id = _optional_value(data, :obscure_creator_id, Bool, name);
    endpoint.rest_remainder = _required_value(data, :rest_remainder, Bool, name);
    endpoint.replace_existing = _optional_value(data, :replace_existing, Bool, name);
    endpoint.subtrader_id = _optional_value(data, :subtrader_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateRFQEndpointModel) -> String

Build the URL string for the `/communications/rfqs` endpoint of the Kalshi API.
An HTTP POST call to this URL creates a request for quote (RFQ) on one market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateRFQEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateRFQEndpointModel, (
    market_ticker = "KXBTCD-26DEC31-T100000", contracts = 10, rest_remainder = false));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateRFQEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /communications/rfqs request -
function _request_body(model::MyKalshiCreateRFQEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "market_ticker", model.market_ticker);
    _add_body_field!(body, "contracts", model.contracts);
    _add_body_field!(body, "contracts_fp", model.contracts_fp);
    _add_body_field!(body, "target_cost_centi_cents", model.target_cost_centi_cents);
    _add_body_field!(body, "target_cost_dollars", model.target_cost_dollars);
    _add_body_field!(body, "target_cost_excludes_fees", model.target_cost_excludes_fees);
    _add_body_field!(body, "obscure_creator_id", model.obscure_creator_id);
    _add_body_field!(body, "rest_remainder", model.rest_remainder);
    _add_body_field!(body, "replace_existing", model.replace_existing);
    _add_body_field!(body, "subtrader_id", model.subtrader_id);
    _add_body_field!(body, "subaccount", model.subaccount);

    return body;
end

"""
    build(model::Type{MyKalshiGetRFQEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfqs/{rfq_id}` endpoint from `data`, and check every value.
This endpoint returns one request for quote (RFQ).

### Arguments
- `model::Type{MyKalshiGetRFQEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ, as the exchange returned it when the RFQ was created.

### Returns
- `MyKalshiGetRFQEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetRFQEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetRFQEndpointModel}, data::NamedTuple)::MyKalshiGetRFQEndpointModel

    name = "MyKalshiGetRFQEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQEndpointModel) -> String

Build the URL string for the `/communications/rfqs/{rfq_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one request for quote (RFQ).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs/<rfq_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_id = HTTP.escapeuri(model.rfq_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs/$(rfq_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiDeleteRFQEndpointModel}, data::NamedTuple) -> MyKalshiDeleteRFQEndpointModel

Build the endpoint model for the Kalshi `DELETE /communications/rfqs/{rfq_id}` endpoint from `data`, and check every value.
This endpoint deletes one request for quote (RFQ).

### Arguments
- `model::Type{MyKalshiDeleteRFQEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ, as the exchange returned it when the RFQ was created.

### Returns
- `MyKalshiDeleteRFQEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteRFQEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiDeleteRFQEndpointModel}, data::NamedTuple)::MyKalshiDeleteRFQEndpointModel

    name = "MyKalshiDeleteRFQEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteRFQEndpointModel) -> String

Build the URL string for the `/communications/rfqs/{rfq_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL deletes one request for quote (RFQ).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteRFQEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs/<rfq_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteRFQEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteRFQEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_id = HTTP.escapeuri(model.rfq_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs/$(rfq_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetRFQQuoteEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQQuoteEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfqs/{rfq_id}/quotes/{quote_id}` endpoint from `data`, and check every value.
This endpoint returns one quote on a request for quote (RFQ).

### Arguments
- `model::Type{MyKalshiGetRFQQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ, as the exchange returned it when the RFQ was created.
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.

### Returns
- `MyKalshiGetRFQQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_id` or a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
```
"""
function build(model::Type{MyKalshiGetRFQQuoteEndpointModel}, data::NamedTuple)::MyKalshiGetRFQQuoteEndpointModel

    name = "MyKalshiGetRFQQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);
    endpoint.quote_id = _required_value(data, :quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfqs/{rfq_id}/quotes/{quote_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one quote on a request for quote (RFQ).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs/<rfq_id>/quotes/<quote_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_id = HTTP.escapeuri(model.rfq_id);
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs/$(rfq_id)/quotes/$(quote_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiDeleteRFQQuoteEndpointModel}, data::NamedTuple) -> MyKalshiDeleteRFQQuoteEndpointModel

Build the endpoint model for the Kalshi `DELETE /communications/rfqs/{rfq_id}/quotes/{quote_id}` endpoint from `data`, and check every value.
This endpoint deletes one quote on a request for quote (RFQ), so that the quote can no longer be accepted.

### Arguments
- `model::Type{MyKalshiDeleteRFQQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ, as the exchange returned it when the RFQ was created.
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.

### Returns
- `MyKalshiDeleteRFQQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_id` or a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
```
"""
function build(model::Type{MyKalshiDeleteRFQQuoteEndpointModel}, data::NamedTuple)::MyKalshiDeleteRFQQuoteEndpointModel

    name = "MyKalshiDeleteRFQQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);
    endpoint.quote_id = _required_value(data, :quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteRFQQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfqs/{rfq_id}/quotes/{quote_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL deletes one quote on a request for quote (RFQ), so that the quote can no longer be accepted.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteRFQQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs/<rfq_id>/quotes/<quote_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteRFQQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_id = HTTP.escapeuri(model.rfq_id);
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs/$(rfq_id)/quotes/$(quote_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiAcceptRFQQuoteEndpointModel}, data::NamedTuple) -> MyKalshiAcceptRFQQuoteEndpointModel

Build the endpoint model for the Kalshi `PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/accept` endpoint from `data`, and check every value.
This endpoint accepts one quote on a request for quote (RFQ).

### Arguments
- `model::Type{MyKalshiAcceptRFQQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ, as the exchange returned it when the RFQ was created.
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.
    - `accepted_side::String` (required): the side of the quote to accept: `"yes"` or `"no"`.

### Returns
- `MyKalshiAcceptRFQQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a value outside the range or the list given for its key, or an `rfq_id` or a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiAcceptRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f", accepted_side = "yes"));
```
"""
function build(model::Type{MyKalshiAcceptRFQQuoteEndpointModel}, data::NamedTuple)::MyKalshiAcceptRFQQuoteEndpointModel

    name = "MyKalshiAcceptRFQQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);
    endpoint.quote_id = _required_value(data, :quote_id, String, name);
    endpoint.accepted_side = _required_value(data, :accepted_side, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiAcceptRFQQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfqs/{rfq_id}/quotes/{quote_id}/accept` endpoint of the Kalshi API.
An HTTP PUT call to this URL accepts one quote on a request for quote (RFQ).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiAcceptRFQQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs/<rfq_id>/quotes/<quote_id>/accept"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiAcceptRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f", accepted_side = "yes"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiAcceptRFQQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_id = HTTP.escapeuri(model.rfq_id);
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs/$(rfq_id)/quotes/$(quote_id)/accept";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/accept request -
function _request_body(model::MyKalshiAcceptRFQQuoteEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "accepted_side", model.accepted_side);

    return body;
end

"""
    build(model::Type{MyKalshiConfirmRFQQuoteEndpointModel}, data::NamedTuple) -> MyKalshiConfirmRFQQuoteEndpointModel

Build the endpoint model for the Kalshi `PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/confirm` endpoint from `data`, and check every value.
This endpoint confirms a quote of yours that was accepted on a request for quote (RFQ), which starts the timer for the trade to execute.

### Arguments
- `model::Type{MyKalshiConfirmRFQQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ, as the exchange returned it when the RFQ was created.
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.

### Returns
- `MyKalshiConfirmRFQQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_id` or a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiConfirmRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
```
"""
function build(model::Type{MyKalshiConfirmRFQQuoteEndpointModel}, data::NamedTuple)::MyKalshiConfirmRFQQuoteEndpointModel

    name = "MyKalshiConfirmRFQQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);
    endpoint.quote_id = _required_value(data, :quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiConfirmRFQQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfqs/{rfq_id}/quotes/{quote_id}/confirm` endpoint of the Kalshi API.
An HTTP PUT call to this URL confirms a quote of yours that was accepted on a request for quote (RFQ), which starts the timer for the trade to execute.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiConfirmRFQQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfqs/<rfq_id>/quotes/<quote_id>/confirm"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiConfirmRFQQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiConfirmRFQQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_id = HTTP.escapeuri(model.rfq_id);
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfqs/$(rfq_id)/quotes/$(quote_id)/confirm";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetRFQBatchesEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQBatchesEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfq_batches` endpoint from `data`, and check every value.
This endpoint returns batches of requests for quotes (RFQs), most recently updated first, each with its child RFQs.

### Arguments
- `model::Type{MyKalshiGetRFQBatchesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `subaccount::Int64` (optional): restrict the result to one subaccount.
    - `limit::Int64` (optional): the largest number of batches on one page, between `1` and `20`.
    - `status::String` (optional): restrict by status: `"open"`, `"accepted"`, or `"closed"`.
    - `user_filter::String` (optional): restrict the result to your own batches. The only value is `"self"`.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetRFQBatchesEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetRFQBatchesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetRFQBatchesEndpointModel, (limit = 20,));
```
"""
function build(model::Type{MyKalshiGetRFQBatchesEndpointModel}, data::NamedTuple)::MyKalshiGetRFQBatchesEndpointModel

    name = "MyKalshiGetRFQBatchesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.user_filter = _optional_value(data, :user_filter, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQBatchesEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches` endpoint of the Kalshi API.
An HTTP GET call to this URL returns batches of requests for quotes (RFQs), most recently updated first, each with its child RFQs.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQBatchesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQBatchesEndpointModel, (limit = 20,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQBatchesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "user_filter", model.user_filter);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateRFQBatchEndpointModel}, data::NamedTuple) -> MyKalshiCreateRFQBatchEndpointModel

Build the endpoint model for the Kalshi `POST /communications/rfq_batches` endpoint from `data`, and check every value.
This endpoint creates a batch of requests for quotes (RFQs), one on each of several combo markets.

### Arguments
- `model::Type{MyKalshiCreateRFQBatchEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `children::Vector{Dict{String,Any}}` (required): the combo markets to request quotes on, one dictionary for each child RFQ, between `2` and `57` child RFQs. A child names an existing combo market with the key `"market_ticker"`, or names the legs of the combo with the key `"selected_markets"`. A child can set its own size with the key `"contracts_fp"` or the key `"target_cost_dollars"`.
    - `mve_collection_ticker::String` (optional): the multivariate event collection in which a child that uses `"selected_markets"` is looked up or created.
    - `contracts_fp::String` (optional): the size of every child that sets no size of its own, as a count of contracts written as text, e.g. `"10.00"`. Give at most one of `contracts_fp` and `target_cost_dollars`.
    - `target_cost_dollars::String` (optional): the size of every child that sets no size of its own, as a target cost in dollars written as text, e.g. `"25.00"`.
    - `target_cost_excludes_fees::Bool` (optional): whether the target cost is the cost before fees.
    - `rest_remainder::Bool` (optional): whether a remainder stays open. The value must be `false`: a batch executes in full or not at all.
    - `replace_existing::Bool` (optional): whether to close your oldest open RFQ batches to make room for this batch.
    - `obscure_creator_id::Bool` (optional): whether to hide your communications identifier from other users until a quote executes.
    - `client_batch_id::String` (optional): a key of your own for the batch, at most 64 characters, that no other RFQ batch of yours uses.
    - `subtrader_id::String` (optional): the subtrader to create the batch for, for FCM members only.
    - `subaccount::Int64` (optional): the subaccount to create the batch for: `0` is the primary account, and `1` to `63` are the numbered subaccounts.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateRFQBatchEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, an amount that is not a number written as text, or a list with too few or too many entries.

### Example
```julia
children = [Dict("market_ticker" => "KXMVE-A"), Dict("market_ticker" => "KXMVE-B")];
model = build(MyKalshiCreateRFQBatchEndpointModel, (
    children = children, contracts_fp = "10.00"));
```
"""
function build(model::Type{MyKalshiCreateRFQBatchEndpointModel}, data::NamedTuple)::MyKalshiCreateRFQBatchEndpointModel

    name = "MyKalshiCreateRFQBatchEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.children = _required_value(data, :children, Vector{Dict{String,Any}}, name);
    endpoint.mve_collection_ticker = _optional_value(data, :mve_collection_ticker, String, name);
    endpoint.contracts_fp = _optional_value(data, :contracts_fp, String, name);
    endpoint.target_cost_dollars = _optional_value(data, :target_cost_dollars, String, name);
    endpoint.target_cost_excludes_fees = _optional_value(data, :target_cost_excludes_fees, Bool, name);
    endpoint.rest_remainder = _optional_value(data, :rest_remainder, Bool, name);
    endpoint.replace_existing = _optional_value(data, :replace_existing, Bool, name);
    endpoint.obscure_creator_id = _optional_value(data, :obscure_creator_id, Bool, name);
    endpoint.client_batch_id = _optional_value(data, :client_batch_id, String, name);
    endpoint.subtrader_id = _optional_value(data, :subtrader_id, String, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateRFQBatchEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches` endpoint of the Kalshi API.
An HTTP POST call to this URL creates a batch of requests for quotes (RFQs), one on each of several combo markets.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateRFQBatchEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
children = [Dict("market_ticker" => "KXMVE-A"), Dict("market_ticker" => "KXMVE-B")];
model = build(MyKalshiCreateRFQBatchEndpointModel, (
    children = children, contracts_fp = "10.00"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateRFQBatchEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /communications/rfq_batches request -
function _request_body(model::MyKalshiCreateRFQBatchEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "children", model.children);
    _add_body_field!(body, "mve_collection_ticker", model.mve_collection_ticker);
    _add_body_field!(body, "contracts_fp", model.contracts_fp);
    _add_body_field!(body, "target_cost_dollars", model.target_cost_dollars);
    _add_body_field!(body, "target_cost_excludes_fees", model.target_cost_excludes_fees);
    _add_body_field!(body, "rest_remainder", model.rest_remainder);
    _add_body_field!(body, "replace_existing", model.replace_existing);
    _add_body_field!(body, "obscure_creator_id", model.obscure_creator_id);
    _add_body_field!(body, "client_batch_id", model.client_batch_id);
    _add_body_field!(body, "subtrader_id", model.subtrader_id);
    _add_body_field!(body, "subaccount", model.subaccount);

    return body;
end

"""
    build(model::Type{MyKalshiGetRFQBatchEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQBatchEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfq_batches/{rfq_batch_id}` endpoint from `data`, and check every value.
This endpoint returns one batch of requests for quotes (RFQs), with its child RFQs.

### Arguments
- `model::Type{MyKalshiGetRFQBatchEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Returns
- `MyKalshiGetRFQBatchEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_batch_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetRFQBatchEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetRFQBatchEndpointModel}, data::NamedTuple)::MyKalshiGetRFQBatchEndpointModel

    name = "MyKalshiGetRFQBatchEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQBatchEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one batch of requests for quotes (RFQs), with its child RFQs.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQBatchEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQBatchEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQBatchEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiDeleteRFQBatchEndpointModel}, data::NamedTuple) -> MyKalshiDeleteRFQBatchEndpointModel

Build the endpoint model for the Kalshi `DELETE /communications/rfq_batches/{rfq_batch_id}` endpoint from `data`, and check every value.
This endpoint closes a batch of requests for quotes (RFQs) and every child RFQ of the batch.

### Arguments
- `model::Type{MyKalshiDeleteRFQBatchEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Returns
- `MyKalshiDeleteRFQBatchEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_batch_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteRFQBatchEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiDeleteRFQBatchEndpointModel}, data::NamedTuple)::MyKalshiDeleteRFQBatchEndpointModel

    name = "MyKalshiDeleteRFQBatchEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteRFQBatchEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL closes a batch of requests for quotes (RFQs) and every child RFQ of the batch.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteRFQBatchEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteRFQBatchEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteRFQBatchEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetRFQBatchBestQuotesEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQBatchBestQuotesEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfq_batches/{rfq_batch_id}/best_quotes` endpoint from `data`, and check every value.
This endpoint returns the best open bid on each side of every child of your batch of requests for quotes (RFQs).

### Arguments
- `model::Type{MyKalshiGetRFQBatchBestQuotesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Returns
- `MyKalshiGetRFQBatchBestQuotesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_batch_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetRFQBatchBestQuotesEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetRFQBatchBestQuotesEndpointModel}, data::NamedTuple)::MyKalshiGetRFQBatchBestQuotesEndpointModel

    name = "MyKalshiGetRFQBatchBestQuotesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQBatchBestQuotesEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}/best_quotes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the best open bid on each side of every child of your batch of requests for quotes (RFQs).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQBatchBestQuotesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>/best_quotes"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQBatchBestQuotesEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQBatchBestQuotesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)/best_quotes";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiAcceptRFQBatchEndpointModel}, data::NamedTuple) -> MyKalshiAcceptRFQBatchEndpointModel

Build the endpoint model for the Kalshi `PUT /communications/rfq_batches/{rfq_batch_id}/accept` endpoint from `data`, and check every value.
This endpoint accepts every child of your batch of requests for quotes (RFQs) on one side, each child from the maker with the best quote on that side.

### Arguments
- `model::Type{MyKalshiAcceptRFQBatchEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.
    - `accepted_side::String` (required): the side to accept on every child: `"yes"` or `"no"`.
    - `min_bids::Vector{Dict{String,Any}}` (required): the lowest bid you accept for each child, one dictionary for each child with the keys `"rfq_id"` and `"bid_dollars"`, between `2` and `57` children. The accept fails when the best bid of a child is now below the bid given for that child.
    - `client_order_id::String` (optional): a key of your own for the accept, so that a retry returns the result of the accept that succeeded.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiAcceptRFQBatchEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a value outside the range or the list given for its key, a list with too few or too many entries, a dictionary without the keys it must hold, or an `rfq_batch_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
min_bids = [
    Dict("rfq_id" => "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", "bid_dollars" => "0.5600"),
    Dict("rfq_id" => "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f", "bid_dollars" => "0.4100")];
model = build(MyKalshiAcceptRFQBatchEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", accepted_side = "yes",
    min_bids = min_bids));
```
"""
function build(model::Type{MyKalshiAcceptRFQBatchEndpointModel}, data::NamedTuple)::MyKalshiAcceptRFQBatchEndpointModel

    name = "MyKalshiAcceptRFQBatchEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);
    endpoint.accepted_side = _required_value(data, :accepted_side, String, name);
    endpoint.min_bids = _required_value(data, :min_bids, Vector{Dict{String,Any}}, name);
    endpoint.client_order_id = _optional_value(data, :client_order_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiAcceptRFQBatchEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}/accept` endpoint of the Kalshi API.
An HTTP PUT call to this URL accepts every child of your batch of requests for quotes (RFQs) on one side, each child from the maker with the best quote on that side.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiAcceptRFQBatchEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>/accept"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
min_bids = [
    Dict("rfq_id" => "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", "bid_dollars" => "0.5600"),
    Dict("rfq_id" => "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f", "bid_dollars" => "0.4100")];
model = build(MyKalshiAcceptRFQBatchEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", accepted_side = "yes",
    min_bids = min_bids));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiAcceptRFQBatchEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)/accept";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the PUT /communications/rfq_batches/{rfq_batch_id}/accept request -
function _request_body(model::MyKalshiAcceptRFQBatchEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "accepted_side", model.accepted_side);
    _add_body_field!(body, "min_bids", model.min_bids);
    _add_body_field!(body, "client_order_id", model.client_order_id);

    return body;
end

"""
    build(model::Type{MyKalshiGetRFQBatchQuotesEndpointModel}, data::NamedTuple) -> MyKalshiGetRFQBatchQuotesEndpointModel

Build the endpoint model for the Kalshi `GET /communications/rfq_batches/{rfq_batch_id}/quotes` endpoint from `data`, and check every value.
This endpoint returns the batch quotes on a batch of requests for quotes (RFQs) that you can see.

### Arguments
- `model::Type{MyKalshiGetRFQBatchQuotesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Returns
- `MyKalshiGetRFQBatchQuotesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_batch_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetRFQBatchQuotesEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetRFQBatchQuotesEndpointModel}, data::NamedTuple)::MyKalshiGetRFQBatchQuotesEndpointModel

    name = "MyKalshiGetRFQBatchQuotesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetRFQBatchQuotesEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}/quotes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the batch quotes on a batch of requests for quotes (RFQs) that you can see.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetRFQBatchQuotesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>/quotes"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetRFQBatchQuotesEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetRFQBatchQuotesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)/quotes";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCreateRFQBatchQuoteEndpointModel}, data::NamedTuple) -> MyKalshiCreateRFQBatchQuoteEndpointModel

Build the endpoint model for the Kalshi `POST /communications/rfq_batches/{rfq_batch_id}/quotes` endpoint from `data`, and check every value.
This endpoint quotes every child of a batch of requests for quotes (RFQs).

### Arguments
- `model::Type{MyKalshiCreateRFQBatchQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.
    - `quotes::Vector{Dict{String,Any}}` (required): the prices, one dictionary for each child RFQ with the keys `"rfq_id"`, `"yes_bid"`, and `"no_bid"`, between `2` and `57` child RFQs. The two bids are in dollars written as text, e.g. `"0.5600"`.
    - `rest_remainder::Bool` (required): whether the part of each child quote that does not execute stays open.
    - `post_only::Bool` (optional): whether a resting order of yours that would take liquidity is cancelled in place of trading.
    - `subaccount::Int64` (optional): the subaccount to place the batch quote under.
    - `allowed_leg_misses::Int64` (optional): the number of legs that may miss, as the child RFQs of the batch state it. The key is required when that number is above `0`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateRFQBatchQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a list with too few or too many entries, a dictionary without the keys it must hold, or an `rfq_batch_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
quotes = [
    Dict("rfq_id" => "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
        "yes_bid" => "0.5600", "no_bid" => "0.4200"),
    Dict("rfq_id" => "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",
        "yes_bid" => "0.4100", "no_bid" => "0.5700")];
model = build(MyKalshiCreateRFQBatchQuoteEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", quotes = quotes,
    rest_remainder = false));
```
"""
function build(model::Type{MyKalshiCreateRFQBatchQuoteEndpointModel}, data::NamedTuple)::MyKalshiCreateRFQBatchQuoteEndpointModel

    name = "MyKalshiCreateRFQBatchQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);
    endpoint.quotes = _required_value(data, :quotes, Vector{Dict{String,Any}}, name);
    endpoint.rest_remainder = _required_value(data, :rest_remainder, Bool, name);
    endpoint.post_only = _optional_value(data, :post_only, Bool, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.allowed_leg_misses = _optional_value(data, :allowed_leg_misses, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateRFQBatchQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}/quotes` endpoint of the Kalshi API.
An HTTP POST call to this URL quotes every child of a batch of requests for quotes (RFQs).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateRFQBatchQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>/quotes"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
quotes = [
    Dict("rfq_id" => "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
        "yes_bid" => "0.5600", "no_bid" => "0.4200"),
    Dict("rfq_id" => "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",
        "yes_bid" => "0.4100", "no_bid" => "0.5700")];
model = build(MyKalshiCreateRFQBatchQuoteEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", quotes = quotes,
    rest_remainder = false));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateRFQBatchQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)/quotes";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /communications/rfq_batches/{rfq_batch_id}/quotes request -
function _request_body(model::MyKalshiCreateRFQBatchQuoteEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "quotes", model.quotes);
    _add_body_field!(body, "rest_remainder", model.rest_remainder);
    _add_body_field!(body, "post_only", model.post_only);
    _add_body_field!(body, "subaccount", model.subaccount);
    _add_body_field!(body, "allowed_leg_misses", model.allowed_leg_misses);

    return body;
end

"""
    build(model::Type{MyKalshiDeleteRFQBatchQuoteEndpointModel}, data::NamedTuple) -> MyKalshiDeleteRFQBatchQuoteEndpointModel

Build the endpoint model for the Kalshi `DELETE /communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}` endpoint from `data`, and check every value.
This endpoint withdraws one of your open batch quotes, so that the batch quote can no longer be accepted.

### Arguments
- `model::Type{MyKalshiDeleteRFQBatchQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.
    - `batch_quote_id::String` (required): the identifier of the batch quote, as the exchange returned it when the batch quote was created.

### Returns
- `MyKalshiDeleteRFQBatchQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_batch_id` or a `batch_quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteRFQBatchQuoteEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    batch_quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
```
"""
function build(model::Type{MyKalshiDeleteRFQBatchQuoteEndpointModel}, data::NamedTuple)::MyKalshiDeleteRFQBatchQuoteEndpointModel

    name = "MyKalshiDeleteRFQBatchQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);
    endpoint.batch_quote_id = _required_value(data, :batch_quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteRFQBatchQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL withdraws one of your open batch quotes, so that the batch quote can no longer be accepted.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteRFQBatchQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>/quotes/<batch_quote_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteRFQBatchQuoteEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    batch_quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteRFQBatchQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);
    batch_quote_id = HTTP.escapeuri(model.batch_quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)/quotes/$(batch_quote_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiConfirmRFQBatchQuoteEndpointModel}, data::NamedTuple) -> MyKalshiConfirmRFQBatchQuoteEndpointModel

Build the endpoint model for the Kalshi `PUT /communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}/confirm` endpoint from `data`, and check every value.
This endpoint confirms the children that your batch quote won on a batch of requests for quotes (RFQs).

### Arguments
- `model::Type{MyKalshiConfirmRFQBatchQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_batch_id::String` (required): the identifier of the RFQ batch, as the exchange returned it when the batch was created.
    - `batch_quote_id::String` (required): the identifier of the batch quote, as the exchange returned it when the batch quote was created.

### Returns
- `MyKalshiConfirmRFQBatchQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `rfq_batch_id` or a `batch_quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiConfirmRFQBatchQuoteEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    batch_quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
```
"""
function build(model::Type{MyKalshiConfirmRFQBatchQuoteEndpointModel}, data::NamedTuple)::MyKalshiConfirmRFQBatchQuoteEndpointModel

    name = "MyKalshiConfirmRFQBatchQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_batch_id = _required_value(data, :rfq_batch_id, String, name);
    endpoint.batch_quote_id = _required_value(data, :batch_quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiConfirmRFQBatchQuoteEndpointModel) -> String

Build the URL string for the `/communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}/confirm` endpoint of the Kalshi API.
An HTTP PUT call to this URL confirms the children that your batch quote won on a batch of requests for quotes (RFQs).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiConfirmRFQBatchQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/rfq_batches/<rfq_batch_id>/quotes/<batch_quote_id>/confirm"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiConfirmRFQBatchQuoteEndpointModel, (
    rfq_batch_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    batch_quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiConfirmRFQBatchQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    rfq_batch_id = HTTP.escapeuri(model.rfq_batch_id);
    batch_quote_id = HTTP.escapeuri(model.batch_quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/rfq_batches/$(rfq_batch_id)/quotes/$(batch_quote_id)/confirm";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetQuotesEndpointModel}, data::NamedTuple) -> MyKalshiGetQuotesEndpointModel

Build the endpoint model for the Kalshi `GET /communications/quotes` endpoint from `data`, and check every value.
This endpoint returns the quotes that you created and the quotes on your requests for quotes (RFQs).

### Arguments
- `model::Type{MyKalshiGetQuotesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `min_ts::Int64` (optional): the earliest time a quote was last updated, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest time a quote was last updated, as a unix timestamp in seconds.
    - `limit::Int64` (optional): the largest number of quotes on one page, between `1` and `500`.
    - `status::String` (optional): restrict by status: `"open"`, `"accepted"`, `"confirmed"`, `"executed"`, or `"cancelled"`.
    - `quote_creator_user_id::String` (optional): restrict the result to the quotes that one user created. Kalshi has deprecated this key; use `user_filter`.
    - `user_filter::String` (optional): restrict the result to the quotes that you created. The only value is `"self"`.
    - `rfq_user_filter::String` (optional): restrict the result to the quotes on the RFQs that you created. The only value is `"self"`.
    - `rfq_creator_user_id::String` (optional): restrict the result to the quotes on the RFQs of one user. Kalshi has deprecated this key; use `rfq_user_filter`.
    - `rfq_creator_subtrader_id::String` (optional): restrict the result to the quotes on the RFQs of one subtrader, for FCM members only.
    - `rfq_id::String` (optional): restrict the result to the quotes on one RFQ.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetQuotesEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetQuotesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetQuotesEndpointModel, (user_filter = "self", limit = 100));
```
"""
function build(model::Type{MyKalshiGetQuotesEndpointModel}, data::NamedTuple)::MyKalshiGetQuotesEndpointModel

    name = "MyKalshiGetQuotesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.quote_creator_user_id = _optional_value(data, :quote_creator_user_id, String, name);
    endpoint.user_filter = _optional_value(data, :user_filter, String, name);
    endpoint.rfq_user_filter = _optional_value(data, :rfq_user_filter, String, name);
    endpoint.rfq_creator_user_id = _optional_value(data, :rfq_creator_user_id, String, name);
    endpoint.rfq_creator_subtrader_id = _optional_value(data, :rfq_creator_subtrader_id, String, name);
    endpoint.rfq_id = _optional_value(data, :rfq_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetQuotesEndpointModel) -> String

Build the URL string for the `/communications/quotes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the quotes that you created and the quotes on your requests for quotes (RFQs).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetQuotesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetQuotesEndpointModel, (user_filter = "self", limit = 100));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetQuotesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "quote_creator_user_id", model.quote_creator_user_id);
    _add_query_parameter!(options, "user_filter", model.user_filter);
    _add_query_parameter!(options, "rfq_user_filter", model.rfq_user_filter);
    _add_query_parameter!(options, "rfq_creator_user_id", model.rfq_creator_user_id);
    _add_query_parameter!(options, "rfq_creator_subtrader_id", model.rfq_creator_subtrader_id);
    _add_query_parameter!(options, "rfq_id", model.rfq_id);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateQuoteEndpointModel}, data::NamedTuple) -> MyKalshiCreateQuoteEndpointModel

Build the endpoint model for the Kalshi `POST /communications/quotes` endpoint from `data`, and check every value.
This endpoint creates a quote in answer to a request for quote (RFQ).

### Arguments
- `model::Type{MyKalshiCreateQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `rfq_id::String` (required): the identifier of the RFQ to quote on.
    - `yes_bid::String` (required): the price you bid for YES, in dollars written as text, e.g. `"0.5600"`.
    - `no_bid::String` (required): the price you bid for NO, in dollars written as text, e.g. `"0.4200"`.
    - `rest_remainder::Bool` (required): whether the part of the quote that does not execute stays open.
    - `post_only::Bool` (optional): whether a resting order of yours that would take liquidity is cancelled in place of trading.
    - `subaccount::Int64` (optional): the subaccount to place the quote under.
    - `allowed_leg_misses::Int64` (optional): the number of legs that may miss, as the RFQ states it. The key is required when that number is above `0`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or an amount that is not a number written as text.

### Example
```julia
model = build(MyKalshiCreateQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", yes_bid = "0.5600", no_bid = "0.4200",
    rest_remainder = false));
```
"""
function build(model::Type{MyKalshiCreateQuoteEndpointModel}, data::NamedTuple)::MyKalshiCreateQuoteEndpointModel

    name = "MyKalshiCreateQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.rfq_id = _required_value(data, :rfq_id, String, name);
    endpoint.yes_bid = _required_value(data, :yes_bid, String, name);
    endpoint.no_bid = _required_value(data, :no_bid, String, name);
    endpoint.rest_remainder = _required_value(data, :rest_remainder, Bool, name);
    endpoint.post_only = _optional_value(data, :post_only, Bool, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.allowed_leg_misses = _optional_value(data, :allowed_leg_misses, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateQuoteEndpointModel) -> String

Build the URL string for the `/communications/quotes` endpoint of the Kalshi API.
An HTTP POST call to this URL creates a quote in answer to a request for quote (RFQ).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateQuoteEndpointModel, (
    rfq_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d", yes_bid = "0.5600", no_bid = "0.4200",
    rest_remainder = false));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /communications/quotes request -
function _request_body(model::MyKalshiCreateQuoteEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "rfq_id", model.rfq_id);
    _add_body_field!(body, "yes_bid", model.yes_bid);
    _add_body_field!(body, "no_bid", model.no_bid);
    _add_body_field!(body, "rest_remainder", model.rest_remainder);
    _add_body_field!(body, "post_only", model.post_only);
    _add_body_field!(body, "subaccount", model.subaccount);
    _add_body_field!(body, "allowed_leg_misses", model.allowed_leg_misses);

    return body;
end

"""
    build(model::Type{MyKalshiGetQuoteStatsEndpointModel}, data::NamedTuple) -> MyKalshiGetQuoteStatsEndpointModel

Build the endpoint model for the Kalshi `GET /communications/quotes/stats` endpoint.
This endpoint returns how many of your latest 10,000 accepted quotes you went on to confirm.

### Arguments
- `model::Type{MyKalshiGetQuoteStatsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetQuoteStatsEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetQuoteStatsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetQuoteStatsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetQuoteStatsEndpointModel}, data::NamedTuple)::MyKalshiGetQuoteStatsEndpointModel

    name = "MyKalshiGetQuoteStatsEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetQuoteStatsEndpointModel) -> String

Build the URL string for the `/communications/quotes/stats` endpoint of the Kalshi API.
An HTTP GET call to this URL returns how many of your latest 10,000 accepted quotes you went on to confirm.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetQuoteStatsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes/stats"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetQuoteStatsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetQuoteStatsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes/stats";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetQuoteEndpointModel}, data::NamedTuple) -> MyKalshiGetQuoteEndpointModel

Build the endpoint model for the Kalshi `GET /communications/quotes/{quote_id}` endpoint from `data`, and check every value.
This endpoint returns one quote.

### Arguments
- `model::Type{MyKalshiGetQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.

### Returns
- `MyKalshiGetQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",));
```
"""
function build(model::Type{MyKalshiGetQuoteEndpointModel}, data::NamedTuple)::MyKalshiGetQuoteEndpointModel

    name = "MyKalshiGetQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.quote_id = _required_value(data, :quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetQuoteEndpointModel) -> String

Build the URL string for the `/communications/quotes/{quote_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one quote.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes/<quote_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes/$(quote_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiDeleteQuoteEndpointModel}, data::NamedTuple) -> MyKalshiDeleteQuoteEndpointModel

Build the endpoint model for the Kalshi `DELETE /communications/quotes/{quote_id}` endpoint from `data`, and check every value.
This endpoint deletes one quote, so that the quote can no longer be accepted.

### Arguments
- `model::Type{MyKalshiDeleteQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.

### Returns
- `MyKalshiDeleteQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",));
```
"""
function build(model::Type{MyKalshiDeleteQuoteEndpointModel}, data::NamedTuple)::MyKalshiDeleteQuoteEndpointModel

    name = "MyKalshiDeleteQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.quote_id = _required_value(data, :quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteQuoteEndpointModel) -> String

Build the URL string for the `/communications/quotes/{quote_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL deletes one quote, so that the quote can no longer be accepted.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes/<quote_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes/$(quote_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiAcceptQuoteEndpointModel}, data::NamedTuple) -> MyKalshiAcceptQuoteEndpointModel

Build the endpoint model for the Kalshi `PUT /communications/quotes/{quote_id}/accept` endpoint from `data`, and check every value.
This endpoint accepts one quote.

### Arguments
- `model::Type{MyKalshiAcceptQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.
    - `accepted_side::String` (required): the side of the quote to accept: `"yes"` or `"no"`.

### Returns
- `MyKalshiAcceptQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a value outside the range or the list given for its key, or a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiAcceptQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f", accepted_side = "yes"));
```
"""
function build(model::Type{MyKalshiAcceptQuoteEndpointModel}, data::NamedTuple)::MyKalshiAcceptQuoteEndpointModel

    name = "MyKalshiAcceptQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.quote_id = _required_value(data, :quote_id, String, name);
    endpoint.accepted_side = _required_value(data, :accepted_side, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiAcceptQuoteEndpointModel) -> String

Build the URL string for the `/communications/quotes/{quote_id}/accept` endpoint of the Kalshi API.
An HTTP PUT call to this URL accepts one quote.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiAcceptQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes/<quote_id>/accept"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiAcceptQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f", accepted_side = "yes"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiAcceptQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes/$(quote_id)/accept";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the PUT /communications/quotes/{quote_id}/accept request -
function _request_body(model::MyKalshiAcceptQuoteEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "accepted_side", model.accepted_side);

    return body;
end

"""
    build(model::Type{MyKalshiConfirmQuoteEndpointModel}, data::NamedTuple) -> MyKalshiConfirmQuoteEndpointModel

Build the endpoint model for the Kalshi `PUT /communications/quotes/{quote_id}/confirm` endpoint from `data`, and check every value.
This endpoint confirms a quote of yours that was accepted, which starts the timer for the trade to execute.

### Arguments
- `model::Type{MyKalshiConfirmQuoteEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `quote_id::String` (required): the identifier of the quote, as the exchange returned it when the quote was created.

### Returns
- `MyKalshiConfirmQuoteEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `quote_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiConfirmQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",));
```
"""
function build(model::Type{MyKalshiConfirmQuoteEndpointModel}, data::NamedTuple)::MyKalshiConfirmQuoteEndpointModel

    name = "MyKalshiConfirmQuoteEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.quote_id = _required_value(data, :quote_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiConfirmQuoteEndpointModel) -> String

Build the URL string for the `/communications/quotes/{quote_id}/confirm` endpoint of the Kalshi API.
An HTTP PUT call to this URL confirms a quote of yours that was accepted, which starts the timer for the trade to execute.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiConfirmQuoteEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/communications/quotes/<quote_id>/confirm"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiConfirmQuoteEndpointModel, (
    quote_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiConfirmQuoteEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    quote_id = HTTP.escapeuri(model.quote_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/communications/quotes/$(quote_id)/confirm";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetApiKeysEndpointModel}, data::NamedTuple) -> MyKalshiGetApiKeysEndpointModel

Build the endpoint model for the Kalshi `GET /api_keys` endpoint from `data`, and check every value.
This endpoint returns the API keys of your account.

### Arguments
- `model::Type{MyKalshiGetApiKeysEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `fcm_subtrader_id::String` (optional): restrict the result to the keys bound to one FCM subtrader.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetApiKeysEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetApiKeysEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiGetApiKeysEndpointModel);
```
"""
function build(model::Type{MyKalshiGetApiKeysEndpointModel}, data::NamedTuple)::MyKalshiGetApiKeysEndpointModel

    name = "MyKalshiGetApiKeysEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.fcm_subtrader_id = _optional_value(data, :fcm_subtrader_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetApiKeysEndpointModel) -> String

Build the URL string for the `/api_keys` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the API keys of your account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetApiKeysEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/api_keys"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetApiKeysEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetApiKeysEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/api_keys";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "fcm_subtrader_id", model.fcm_subtrader_id);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateApiKeyEndpointModel}, data::NamedTuple) -> MyKalshiCreateApiKeyEndpointModel

Build the endpoint model for the Kalshi `POST /api_keys` endpoint from `data`, and check every value.
This endpoint registers a public key of your own as a new API key.

### Arguments
- `model::Type{MyKalshiCreateApiKeyEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `name::String` (required): a name for the key, which says what the key is for.
    - `public_key::String` (required): the RSA or Ed25519 public key, in PEM format.
    - `scopes::Vector{String}` (optional): the scopes to grant to the key: `"read"`, `"write"`, `"read::block_trade_accept"`, `"read::portfolio_balance"`, `"write::trade"`, `"write::transfer"`, `"write::fcm_risk"`, or `"write::block_trade_accept"`. The exchange grants `"read"` and `"write"` when the key is left out.
    - `subaccount::Int64` (optional): the one subaccount that the key may read and trade on, between `0` and `63`.
    - `fcm_subtrader_id::String` (optional): the one FCM subtrader that the key is bound to, for FCM members only.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateApiKeyEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
public_key = read(joinpath(homedir(), ".kalshi", "new_public_key.pem"), String);
model = build(MyKalshiCreateApiKeyEndpointModel, (
    name = "recorder", public_key = public_key));
```
"""
function build(model::Type{MyKalshiCreateApiKeyEndpointModel}, data::NamedTuple)::MyKalshiCreateApiKeyEndpointModel

    name = "MyKalshiCreateApiKeyEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.name = _required_value(data, :name, String, name);
    endpoint.public_key = _required_value(data, :public_key, String, name);
    endpoint.scopes = _optional_value(data, :scopes, Vector{String}, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.fcm_subtrader_id = _optional_value(data, :fcm_subtrader_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateApiKeyEndpointModel) -> String

Build the URL string for the `/api_keys` endpoint of the Kalshi API.
An HTTP POST call to this URL registers a public key of your own as a new API key.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateApiKeyEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/api_keys"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
public_key = read(joinpath(homedir(), ".kalshi", "new_public_key.pem"), String);
model = build(MyKalshiCreateApiKeyEndpointModel, (
    name = "recorder", public_key = public_key));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateApiKeyEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/api_keys";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /api_keys request -
function _request_body(model::MyKalshiCreateApiKeyEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "name", model.name);
    _add_body_field!(body, "public_key", model.public_key);
    _add_body_field!(body, "scopes", model.scopes);
    _add_body_field!(body, "subaccount", model.subaccount);
    _add_body_field!(body, "fcm_subtrader_id", model.fcm_subtrader_id);

    return body;
end

"""
    build(model::Type{MyKalshiGenerateApiKeyEndpointModel}, data::NamedTuple) -> MyKalshiGenerateApiKeyEndpointModel

Build the endpoint model for the Kalshi `POST /api_keys/generate` endpoint from `data`, and check every value.
This endpoint creates a new API key with its key pair, and returns the private key.

### Arguments
- `model::Type{MyKalshiGenerateApiKeyEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `name::String` (required): a name for the key, which says what the key is for.
    - `key_type::String` (optional): the signature algorithm of the key pair: `"rsa"` or `"ed25519"`. The exchange uses `"rsa"` when the key is left out.
    - `scopes::Vector{String}` (optional): the scopes to grant to the key: `"read"`, `"write"`, `"read::block_trade_accept"`, `"read::portfolio_balance"`, `"write::trade"`, `"write::transfer"`, `"write::fcm_risk"`, or `"write::block_trade_accept"`. The exchange grants `"read"` and `"write"` when the key is left out.
    - `subaccount::Int64` (optional): the one subaccount that the key may read and trade on, between `0` and `63`.
    - `fcm_subtrader_id::String` (optional): the one FCM subtrader that the key is bound to, for FCM members only.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGenerateApiKeyEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGenerateApiKeyEndpointModel, (name = "recorder",));
```
"""
function build(model::Type{MyKalshiGenerateApiKeyEndpointModel}, data::NamedTuple)::MyKalshiGenerateApiKeyEndpointModel

    name = "MyKalshiGenerateApiKeyEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.name = _required_value(data, :name, String, name);
    endpoint.key_type = _optional_value(data, :key_type, String, name);
    endpoint.scopes = _optional_value(data, :scopes, Vector{String}, name);
    endpoint.subaccount = _optional_value(data, :subaccount, Int64, name);
    endpoint.fcm_subtrader_id = _optional_value(data, :fcm_subtrader_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGenerateApiKeyEndpointModel) -> String

Build the URL string for the `/api_keys/generate` endpoint of the Kalshi API.
An HTTP POST call to this URL creates a new API key with its key pair, and returns the private key.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGenerateApiKeyEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/api_keys/generate"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGenerateApiKeyEndpointModel, (name = "recorder",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGenerateApiKeyEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/api_keys/generate";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /api_keys/generate request -
function _request_body(model::MyKalshiGenerateApiKeyEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "name", model.name);
    _add_body_field!(body, "key_type", model.key_type);
    _add_body_field!(body, "scopes", model.scopes);
    _add_body_field!(body, "subaccount", model.subaccount);
    _add_body_field!(body, "fcm_subtrader_id", model.fcm_subtrader_id);

    return body;
end

"""
    build(model::Type{MyKalshiDeleteApiKeyEndpointModel}, data::NamedTuple) -> MyKalshiDeleteApiKeyEndpointModel

Build the endpoint model for the Kalshi `DELETE /api_keys/{api_key}` endpoint from `data`, and check every value.
This endpoint deletes one API key for good.

### Arguments
- `model::Type{MyKalshiDeleteApiKeyEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `api_key::String` (required): the identifier of the API key to delete.

### Returns
- `MyKalshiDeleteApiKeyEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds an `api_key` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiDeleteApiKeyEndpointModel, (
    api_key = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiDeleteApiKeyEndpointModel}, data::NamedTuple)::MyKalshiDeleteApiKeyEndpointModel

    name = "MyKalshiDeleteApiKeyEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.api_key = _required_value(data, :api_key, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteApiKeyEndpointModel) -> String

Build the URL string for the `/api_keys/{api_key}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL deletes one API key for good.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteApiKeyEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/api_keys/<api_key>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteApiKeyEndpointModel, (
    api_key = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteApiKeyEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    api_key = HTTP.escapeuri(model.api_key);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/api_keys/$(api_key)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetAccountApiLimitsEndpointModel}, data::NamedTuple) -> MyKalshiGetAccountApiLimitsEndpointModel

Build the endpoint model for the Kalshi `GET /account/limits` endpoint.
This endpoint returns the API usage tier of your account and the rate limits of the tier.

### Arguments
- `model::Type{MyKalshiGetAccountApiLimitsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetAccountApiLimitsEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetAccountApiLimitsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetAccountApiLimitsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetAccountApiLimitsEndpointModel}, data::NamedTuple)::MyKalshiGetAccountApiLimitsEndpointModel

    name = "MyKalshiGetAccountApiLimitsEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetAccountApiLimitsEndpointModel) -> String

Build the URL string for the `/account/limits` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the API usage tier of your account and the rate limits of the tier.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetAccountApiLimitsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/account/limits"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetAccountApiLimitsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetAccountApiLimitsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/account/limits";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiUpgradeAccountApiUsageLevelEndpointModel}, data::NamedTuple) -> MyKalshiUpgradeAccountApiUsageLevelEndpointModel

Build the endpoint model for the Kalshi `POST /account/api_usage_level/upgrade` endpoint.
This endpoint upgrades your account to the Advanced API usage tier.

### Arguments
- `model::Type{MyKalshiUpgradeAccountApiUsageLevelEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiUpgradeAccountApiUsageLevelEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiUpgradeAccountApiUsageLevelEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiUpgradeAccountApiUsageLevelEndpointModel);
```
"""
function build(model::Type{MyKalshiUpgradeAccountApiUsageLevelEndpointModel}, data::NamedTuple)::MyKalshiUpgradeAccountApiUsageLevelEndpointModel

    name = "MyKalshiUpgradeAccountApiUsageLevelEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiUpgradeAccountApiUsageLevelEndpointModel) -> String

Build the URL string for the `/account/api_usage_level/upgrade` endpoint of the Kalshi API.
An HTTP POST call to this URL upgrades your account to the Advanced API usage tier.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiUpgradeAccountApiUsageLevelEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/account/api_usage_level/upgrade"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiUpgradeAccountApiUsageLevelEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiUpgradeAccountApiUsageLevelEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/account/api_usage_level/upgrade";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel}, data::NamedTuple) -> MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel

Build the endpoint model for the Kalshi `GET /account/api_usage_level/volume_progress` endpoint.
This endpoint returns your trading volume counted toward the API usage tiers that are earned by volume.

### Arguments
- `model::Type{MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel);
```
"""
function build(model::Type{MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel}, data::NamedTuple)::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel

    name = "MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel) -> String

Build the URL string for the `/account/api_usage_level/volume_progress` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your trading volume counted toward the API usage tiers that are earned by volume.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/account/api_usage_level/volume_progress"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/account/api_usage_level/volume_progress";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetAccountEndpointCostsEndpointModel}, data::NamedTuple) -> MyKalshiGetAccountEndpointCostsEndpointModel

Build the endpoint model for the Kalshi `GET /account/endpoint_costs` endpoint.
This endpoint returns the endpoints whose rate-limit cost differs from the default cost.

### Arguments
- `model::Type{MyKalshiGetAccountEndpointCostsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetAccountEndpointCostsEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetAccountEndpointCostsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetAccountEndpointCostsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetAccountEndpointCostsEndpointModel}, data::NamedTuple)::MyKalshiGetAccountEndpointCostsEndpointModel

    name = "MyKalshiGetAccountEndpointCostsEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetAccountEndpointCostsEndpointModel) -> String

Build the URL string for the `/account/endpoint_costs` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the endpoints whose rate-limit cost differs from the default cost.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetAccountEndpointCostsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/account/endpoint_costs"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetAccountEndpointCostsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetAccountEndpointCostsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/account/endpoint_costs";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetLiveDataByMilestoneEndpointModel}, data::NamedTuple) -> MyKalshiGetLiveDataByMilestoneEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/milestone/{milestone_id}` endpoint from `data`, and check every value.
This endpoint returns the live data of one milestone, e.g. the score and the status of a game.

### Arguments
- `model::Type{MyKalshiGetLiveDataByMilestoneEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `milestone_id::String` (required): the identifier of the milestone.
    - `include_player_stats::Bool` (optional): whether to include the statistics of each player, for the sports where Kalshi has them.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetLiveDataByMilestoneEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `milestone_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetLiveDataByMilestoneEndpointModel, (
    milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetLiveDataByMilestoneEndpointModel}, data::NamedTuple)::MyKalshiGetLiveDataByMilestoneEndpointModel

    name = "MyKalshiGetLiveDataByMilestoneEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.milestone_id = _required_value(data, :milestone_id, String, name);
    endpoint.include_player_stats = _optional_value(data, :include_player_stats, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetLiveDataByMilestoneEndpointModel) -> String

Build the URL string for the `/live_data/milestone/{milestone_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the live data of one milestone, e.g. the score and the status of a game.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetLiveDataByMilestoneEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/milestone/<milestone_id>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetLiveDataByMilestoneEndpointModel, (
    milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetLiveDataByMilestoneEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    milestone_id = HTTP.escapeuri(model.milestone_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/milestone/$(milestone_id)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "include_player_stats", model.include_player_stats);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetLiveDataEndpointModel}, data::NamedTuple) -> MyKalshiGetLiveDataEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/{type}/milestone/{milestone_id}` endpoint from `data`, and check every value.
This endpoint returns the live data of one milestone, with the type of the live data in the path.

### Arguments
- `model::Type{MyKalshiGetLiveDataEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `type::String` (required): the type of the live data, which is the type of the milestone, e.g. `"football_game"`.
    - `milestone_id::String` (required): the identifier of the milestone.
    - `include_player_stats::Bool` (optional): whether to include the statistics of each player, for the sports where Kalshi has them.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetLiveDataEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `type` or a `milestone_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetLiveDataEndpointModel, (
    type = "football_game", milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d"));
```
"""
function build(model::Type{MyKalshiGetLiveDataEndpointModel}, data::NamedTuple)::MyKalshiGetLiveDataEndpointModel

    name = "MyKalshiGetLiveDataEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.type = _required_value(data, :type, String, name);
    endpoint.milestone_id = _required_value(data, :milestone_id, String, name);
    endpoint.include_player_stats = _optional_value(data, :include_player_stats, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetLiveDataEndpointModel) -> String

Build the URL string for the `/live_data/{type}/milestone/{milestone_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the live data of one milestone, with the type of the live data in the path.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetLiveDataEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/<type>/milestone/<milestone_id>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetLiveDataEndpointModel, (
    type = "football_game", milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetLiveDataEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    type = HTTP.escapeuri(model.type);
    milestone_id = HTTP.escapeuri(model.milestone_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/$(type)/milestone/$(milestone_id)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "include_player_stats", model.include_player_stats);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetLiveDatasEndpointModel}, data::NamedTuple) -> MyKalshiGetLiveDatasEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/batch` endpoint from `data`, and check every value.
This endpoint returns the live data of several milestones in one request.

### Arguments
- `model::Type{MyKalshiGetLiveDatasEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `milestone_ids::Vector{String}` (required): the identifiers of the milestones, between `1` and `100` identifiers.
    - `include_player_stats::Bool` (optional): whether to include the statistics of each player, for the sports where Kalshi has them.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetLiveDatasEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text or a list with too few or too many entries.

### Example
```julia
milestone_ids = ["7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"];
model = build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = milestone_ids,));
```
"""
function build(model::Type{MyKalshiGetLiveDatasEndpointModel}, data::NamedTuple)::MyKalshiGetLiveDatasEndpointModel

    name = "MyKalshiGetLiveDatasEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.milestone_ids = _required_value(data, :milestone_ids, Vector{String}, name);
    endpoint.include_player_stats = _optional_value(data, :include_player_stats, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetLiveDatasEndpointModel) -> String

Build the URL string for the `/live_data/batch` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the live data of several milestones in one request.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetLiveDatasEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/batch"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
milestone_ids = ["7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",
    "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f"];
model = build(MyKalshiGetLiveDatasEndpointModel, (milestone_ids = milestone_ids,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetLiveDatasEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/batch";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "milestone_ids", model.milestone_ids);
    _add_query_parameter!(options, "include_player_stats", model.include_player_stats);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetGameStatsEndpointModel}, data::NamedTuple) -> MyKalshiGetGameStatsEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/milestone/{milestone_id}/game_stats` endpoint from `data`, and check every value.
This endpoint returns the play-by-play statistics of the game of one milestone.

### Arguments
- `model::Type{MyKalshiGetGameStatsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `milestone_id::String` (required): the identifier of the milestone.

### Returns
- `MyKalshiGetGameStatsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `milestone_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetGameStatsEndpointModel, (
    milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetGameStatsEndpointModel}, data::NamedTuple)::MyKalshiGetGameStatsEndpointModel

    name = "MyKalshiGetGameStatsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.milestone_id = _required_value(data, :milestone_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetGameStatsEndpointModel) -> String

Build the URL string for the `/live_data/milestone/{milestone_id}/game_stats` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the play-by-play statistics of the game of one milestone.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetGameStatsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/milestone/<milestone_id>/game_stats"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetGameStatsEndpointModel, (
    milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetGameStatsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    milestone_id = HTTP.escapeuri(model.milestone_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/milestone/$(milestone_id)/game_stats";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetEventLiveDataEndpointModel}, data::NamedTuple) -> MyKalshiGetEventLiveDataEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/events/{event_ticker}` endpoint from `data`, and check every value.
This endpoint returns the live data of one event, e.g. a price chart or weather observations.

### Arguments
- `model::Type{MyKalshiGetEventLiveDataEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `event_ticker::String` (required): the event ticker.
    - `range::String` (optional): the window of time to return, e.g. `"15min"`, `"1h"`, or `"1d"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetEventLiveDataEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text or an `event_ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetEventLiveDataEndpointModel, (event_ticker = "KXBTCD-26DEC31",));
```
"""
function build(model::Type{MyKalshiGetEventLiveDataEndpointModel}, data::NamedTuple)::MyKalshiGetEventLiveDataEndpointModel

    name = "MyKalshiGetEventLiveDataEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.event_ticker = _required_value(data, :event_ticker, String, name);
    endpoint.range = _optional_value(data, :range, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventLiveDataEndpointModel) -> String

Build the URL string for the `/live_data/events/{event_ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the live data of one event, e.g. a price chart or weather observations.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventLiveDataEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/events/<event_ticker>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetEventLiveDataEndpointModel, (event_ticker = "KXBTCD-26DEC31",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventLiveDataEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    event_ticker = HTTP.escapeuri(model.event_ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/events/$(event_ticker)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "range", model.range);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetWeatherIndexEndpointModel}, data::NamedTuple) -> MyKalshiGetWeatherIndexEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/weather/{city}` endpoint from `data`, and check every value.
This endpoint returns Kalshi's temperature index of one city, minute by minute, in degrees Fahrenheit.

### Arguments
- `model::Type{MyKalshiGetWeatherIndexEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `city::String` (required): the city of the index, e.g. `"miami"`.
    - `from::Int64` (optional): the start of the window, as a unix timestamp in milliseconds. Give `from` together with `to`.
    - `to::Int64` (optional): the end of the window, as a unix timestamp in milliseconds.
    - `last_sec::Int64` (optional): the length of a window that ends now, in seconds. Give this key, or `from` and `to`, and not both.
    - `detailed::Bool` (optional): whether to include the reading of each weather station on every point.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetWeatherIndexEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a negative number, a range of time that ends before it starts, or a `city` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetWeatherIndexEndpointModel, (city = "miami", last_sec = 3600));
```
"""
function build(model::Type{MyKalshiGetWeatherIndexEndpointModel}, data::NamedTuple)::MyKalshiGetWeatherIndexEndpointModel

    name = "MyKalshiGetWeatherIndexEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.city = _required_value(data, :city, String, name);
    endpoint.from = _optional_value(data, :from, Int64, name);
    endpoint.to = _optional_value(data, :to, Int64, name);
    endpoint.last_sec = _optional_value(data, :last_sec, Int64, name);
    endpoint.detailed = _optional_value(data, :detailed, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetWeatherIndexEndpointModel) -> String

Build the URL string for the `/live_data/weather/{city}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns Kalshi's temperature index of one city, minute by minute, in degrees Fahrenheit.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetWeatherIndexEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/weather/<city>"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetWeatherIndexEndpointModel, (city = "miami", last_sec = 3600));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetWeatherIndexEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    city = HTTP.escapeuri(model.city);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/weather/$(city)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "from", model.from);
    _add_query_parameter!(options, "to", model.to);
    _add_query_parameter!(options, "last_sec", model.last_sec);
    _add_query_parameter!(options, "detailed", model.detailed);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetWeatherIndexCalibrationsEndpointModel}, data::NamedTuple) -> MyKalshiGetWeatherIndexCalibrationsEndpointModel

Build the endpoint model for the Kalshi `GET /live_data/weather/{city}/calibrations` endpoint from `data`, and check every value.
This endpoint returns the history of the settings behind the temperature index of one city: the station weights and the offsets, by the time each setting took effect.

### Arguments
- `model::Type{MyKalshiGetWeatherIndexCalibrationsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `city::String` (required): the city of the index, e.g. `"miami"`.

### Returns
- `MyKalshiGetWeatherIndexCalibrationsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `city` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetWeatherIndexCalibrationsEndpointModel, (city = "miami",));
```
"""
function build(model::Type{MyKalshiGetWeatherIndexCalibrationsEndpointModel}, data::NamedTuple)::MyKalshiGetWeatherIndexCalibrationsEndpointModel

    name = "MyKalshiGetWeatherIndexCalibrationsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.city = _required_value(data, :city, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetWeatherIndexCalibrationsEndpointModel) -> String

Build the URL string for the `/live_data/weather/{city}/calibrations` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the history of the settings behind the temperature index of one city: the station weights and the offsets, by the time each setting took effect.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetWeatherIndexCalibrationsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/live_data/weather/<city>/calibrations"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetWeatherIndexCalibrationsEndpointModel, (city = "miami",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetWeatherIndexCalibrationsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    city = HTTP.escapeuri(model.city);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/live_data/weather/$(city)/calibrations";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetStructuredTargetsEndpointModel}, data::NamedTuple) -> MyKalshiGetStructuredTargetsEndpointModel

Build the endpoint model for the Kalshi `GET /structured_targets` endpoint from `data`, and check every value.
This endpoint returns structured targets, Kalshi's records of what markets refer to, each with a name, a type, and details.

### Arguments
- `model::Type{MyKalshiGetStructuredTargetsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `ids::Vector{String}` (optional): restrict the result to these identifiers, at most `2000` identifiers.
    - `type::String` (optional): restrict by the type of the structured target.
    - `competition::String` (optional): restrict by competition, e.g. a league, a conference, or a tour.
    - `page_size::Int64` (optional): the largest number of structured targets on one page, between `1` and `2000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetStructuredTargetsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetStructuredTargetsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a list with too few or too many entries.

### Example
```julia
model = build(MyKalshiGetStructuredTargetsEndpointModel, (page_size = 100,));
```
"""
function build(model::Type{MyKalshiGetStructuredTargetsEndpointModel}, data::NamedTuple)::MyKalshiGetStructuredTargetsEndpointModel

    name = "MyKalshiGetStructuredTargetsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.ids = _optional_value(data, :ids, Vector{String}, name);
    endpoint.type = _optional_value(data, :type, String, name);
    endpoint.competition = _optional_value(data, :competition, String, name);
    endpoint.page_size = _optional_value(data, :page_size, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetStructuredTargetsEndpointModel) -> String

Build the URL string for the `/structured_targets` endpoint of the Kalshi API.
An HTTP GET call to this URL returns structured targets, Kalshi's records of what markets refer to, each with a name, a type, and details.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetStructuredTargetsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/structured_targets"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetStructuredTargetsEndpointModel, (page_size = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetStructuredTargetsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/structured_targets";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ids", model.ids);
    _add_query_parameter!(options, "type", model.type);
    _add_query_parameter!(options, "competition", model.competition);
    _add_query_parameter!(options, "page_size", model.page_size);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetStructuredTargetEndpointModel}, data::NamedTuple) -> MyKalshiGetStructuredTargetEndpointModel

Build the endpoint model for the Kalshi `GET /structured_targets/{structured_target_id}` endpoint from `data`, and check every value.
This endpoint returns one structured target, Kalshi's record of something that markets refer to.

### Arguments
- `model::Type{MyKalshiGetStructuredTargetEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `structured_target_id::String` (required): the identifier of the structured target.

### Returns
- `MyKalshiGetStructuredTargetEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `structured_target_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetStructuredTargetEndpointModel, (
    structured_target_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetStructuredTargetEndpointModel}, data::NamedTuple)::MyKalshiGetStructuredTargetEndpointModel

    name = "MyKalshiGetStructuredTargetEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.structured_target_id = _required_value(data, :structured_target_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetStructuredTargetEndpointModel) -> String

Build the URL string for the `/structured_targets/{structured_target_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one structured target, Kalshi's record of something that markets refer to.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetStructuredTargetEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/structured_targets/<structured_target_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetStructuredTargetEndpointModel, (
    structured_target_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetStructuredTargetEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    structured_target_id = HTTP.escapeuri(model.structured_target_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/structured_targets/$(structured_target_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetMilestoneEndpointModel}, data::NamedTuple) -> MyKalshiGetMilestoneEndpointModel

Build the endpoint model for the Kalshi `GET /milestones/{milestone_id}` endpoint from `data`, and check every value.
This endpoint returns one milestone.

### Arguments
- `model::Type{MyKalshiGetMilestoneEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `milestone_id::String` (required): the identifier of the milestone.

### Returns
- `MyKalshiGetMilestoneEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a `milestone_id` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
model = build(MyKalshiGetMilestoneEndpointModel, (
    milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
```
"""
function build(model::Type{MyKalshiGetMilestoneEndpointModel}, data::NamedTuple)::MyKalshiGetMilestoneEndpointModel

    name = "MyKalshiGetMilestoneEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.milestone_id = _required_value(data, :milestone_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMilestoneEndpointModel) -> String

Build the URL string for the `/milestones/{milestone_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one milestone.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMilestoneEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/milestones/<milestone_id>"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMilestoneEndpointModel, (
    milestone_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMilestoneEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    milestone_id = HTTP.escapeuri(model.milestone_id);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/milestones/$(milestone_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetMilestonesEndpointModel}, data::NamedTuple) -> MyKalshiGetMilestonesEndpointModel

Build the endpoint model for the Kalshi `GET /milestones` endpoint from `data`, and check every value.
This endpoint returns milestones.

### Arguments
- `model::Type{MyKalshiGetMilestonesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `limit::Int64` (required): the largest number of milestones on one page, between `1` and `500`.
    - `minimum_start_date::String` (optional): the earliest start of a milestone, as RFC 3339 text, e.g. `"2026-12-31T00:00:00Z"`.
    - `category::String` (optional): restrict by category, e.g. `"Sports"` or `"Elections"`.
    - `competition::String` (optional): restrict by competition, e.g. `"Pro Football"`.
    - `source_id::String` (optional): restrict by the identifier of the source.
    - `type::String` (optional): restrict by the type of the milestone, e.g. `"football_game"`.
    - `related_event_ticker::String` (optional): restrict the result to the milestones of one event.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `min_updated_ts::Int64` (optional): return the milestones whose details changed after this time, as a unix timestamp in seconds.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetMilestonesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetMilestonesEndpointModel, (limit = 100,));
```
"""
function build(model::Type{MyKalshiGetMilestonesEndpointModel}, data::NamedTuple)::MyKalshiGetMilestonesEndpointModel

    name = "MyKalshiGetMilestonesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.limit = _required_value(data, :limit, Int64, name);
    endpoint.minimum_start_date = _optional_value(data, :minimum_start_date, String, name);
    endpoint.category = _optional_value(data, :category, String, name);
    endpoint.competition = _optional_value(data, :competition, String, name);
    endpoint.source_id = _optional_value(data, :source_id, String, name);
    endpoint.type = _optional_value(data, :type, String, name);
    endpoint.related_event_ticker = _optional_value(data, :related_event_ticker, String, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.min_updated_ts = _optional_value(data, :min_updated_ts, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMilestonesEndpointModel) -> String

Build the URL string for the `/milestones` endpoint of the Kalshi API.
An HTTP GET call to this URL returns milestones.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMilestonesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/milestones"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetMilestonesEndpointModel, (limit = 100,));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMilestonesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/milestones";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "minimum_start_date", model.minimum_start_date);
    _add_query_parameter!(options, "category", model.category);
    _add_query_parameter!(options, "competition", model.competition);
    _add_query_parameter!(options, "source_id", model.source_id);
    _add_query_parameter!(options, "type", model.type);
    _add_query_parameter!(options, "related_event_ticker", model.related_event_ticker);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateWeatherPointMarketEndpointModel}, data::NamedTuple) -> MyKalshiCreateWeatherPointMarketEndpointModel

Build the endpoint model for the Kalshi `POST /weather_point_markets` endpoint from `data`, and check every value.
This endpoint returns the weather market for one location, one window of time, and one threshold, and creates the market when there is none yet.

### Arguments
- `model::Type{MyKalshiCreateWeatherPointMarketEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `latitude::Float64` (required): the latitude of the location, in degrees.
    - `longitude::Float64` (required): the longitude of the location, in degrees.
    - `variable::String` (required): what the market measures over its window: `"precip_hours"`, `"precip_total"`, `"max_temp"`, or `"min_temp"`.
    - `strike_type::String` (required): how the measured value is compared with the thresholds: `"greater"`, `"less"`, or `"between"`. A `"greater"` market settles YES above `floor_value`, a `"less"` market below `cap_value`, and a `"between"` market from `floor_value` to `cap_value`.
    - `floor_value::Int64` (optional): the lower threshold, in the unit of the variable. Required for `"greater"` and `"between"`.
    - `cap_value::Int64` (optional): the upper threshold, in the unit of the variable. Required for `"less"` and `"between"`.
    - `date::String` (required): the local date on which the window starts, as `YYYY-MM-DD` text.
    - `end_date::String` (optional): the local date on which the window ends, as `YYYY-MM-DD` text. Leave the key out for a window inside one day.
    - `start_hour::Int64` (required): the first local hour of the window, between `0` and `23`.
    - `end_hour::Int64` (required): the local hour at which the window ends, between `1` and `24`. The window does not include the end hour.
    - `timezone::String` (required): the IANA time zone in which the dates and the hours are read, e.g. `"America/New_York"`.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateWeatherPointMarketEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a date that is not written as `YYYY-MM-DD`.

### Example
```julia
model = build(MyKalshiCreateWeatherPointMarketEndpointModel, (
    latitude = 40.7128, longitude = -74.0060, variable = "max_temp",
    strike_type = "greater", floor_value = 40, date = "2026-12-31", start_hour = 0,
    end_hour = 24, timezone = "America/New_York"));
```
"""
function build(model::Type{MyKalshiCreateWeatherPointMarketEndpointModel}, data::NamedTuple)::MyKalshiCreateWeatherPointMarketEndpointModel

    name = "MyKalshiCreateWeatherPointMarketEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.latitude = _required_value(data, :latitude, Float64, name);
    endpoint.longitude = _required_value(data, :longitude, Float64, name);
    endpoint.variable = _required_value(data, :variable, String, name);
    endpoint.strike_type = _required_value(data, :strike_type, String, name);
    endpoint.floor_value = _optional_value(data, :floor_value, Int64, name);
    endpoint.cap_value = _optional_value(data, :cap_value, Int64, name);
    endpoint.date = _required_value(data, :date, String, name);
    endpoint.end_date = _optional_value(data, :end_date, String, name);
    endpoint.start_hour = _required_value(data, :start_hour, Int64, name);
    endpoint.end_hour = _required_value(data, :end_hour, Int64, name);
    endpoint.timezone = _required_value(data, :timezone, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateWeatherPointMarketEndpointModel) -> String

Build the URL string for the `/weather_point_markets` endpoint of the Kalshi API.
An HTTP POST call to this URL returns the weather market for one location, one window of time, and one threshold, and creates the market when there is none yet.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateWeatherPointMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/weather_point_markets"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateWeatherPointMarketEndpointModel, (
    latitude = 40.7128, longitude = -74.0060, variable = "max_temp",
    strike_type = "greater", floor_value = 40, date = "2026-12-31", start_hour = 0,
    end_hour = 24, timezone = "America/New_York"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateWeatherPointMarketEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/weather_point_markets";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /weather_point_markets request -
function _request_body(model::MyKalshiCreateWeatherPointMarketEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "latitude", model.latitude);
    _add_body_field!(body, "longitude", model.longitude);
    _add_body_field!(body, "variable", model.variable);
    _add_body_field!(body, "strike_type", model.strike_type);
    _add_body_field!(body, "floor_value", model.floor_value);
    _add_body_field!(body, "cap_value", model.cap_value);
    _add_body_field!(body, "date", model.date);
    _add_body_field!(body, "end_date", model.end_date);
    _add_body_field!(body, "start_hour", model.start_hour);
    _add_body_field!(body, "end_hour", model.end_hour);
    _add_body_field!(body, "timezone", model.timezone);

    return body;
end

"""
    build(model::Type{MyKalshiGetWeatherPointAvailabilityEndpointModel}, data::NamedTuple) -> MyKalshiGetWeatherPointAvailabilityEndpointModel

Build the endpoint model for the Kalshi `GET /weather_point_markets/availability` endpoint.
This endpoint returns which weather markets can be created: whether creation is on, and the variables and the areas on offer.

### Arguments
- `model::Type{MyKalshiGetWeatherPointAvailabilityEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetWeatherPointAvailabilityEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetWeatherPointAvailabilityEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetWeatherPointAvailabilityEndpointModel);
```
"""
function build(model::Type{MyKalshiGetWeatherPointAvailabilityEndpointModel}, data::NamedTuple)::MyKalshiGetWeatherPointAvailabilityEndpointModel

    name = "MyKalshiGetWeatherPointAvailabilityEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetWeatherPointAvailabilityEndpointModel) -> String

Build the URL string for the `/weather_point_markets/availability` endpoint of the Kalshi API.
An HTTP GET call to this URL returns which weather markets can be created: whether creation is on, and the variables and the areas on offer.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetWeatherPointAvailabilityEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/weather_point_markets/availability"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetWeatherPointAvailabilityEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetWeatherPointAvailabilityEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/weather_point_markets/availability";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCreateConcertCancellationMarketEndpointModel}, data::NamedTuple) -> MyKalshiCreateConcertCancellationMarketEndpointModel

Build the endpoint model for the Kalshi `POST /concert_cancellation_markets` endpoint from `data`, and check every value.
This endpoint returns the market on whether one concert is called off, and creates the market when there is none yet.

### Arguments
- `model::Type{MyKalshiCreateConcertCancellationMarketEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `jambase_event_id::String` (required): the show, as `jambase:<id>` text from the concert listing or the concert search.
    - `scheduled_date::String` (required): the date the show is scheduled for at the venue, as `YYYY-MM-DD` text.
    - `cover::String` (required): what the market pays on: `"postponed"`, `"cancelled"`, or `"either"`.

### Returns
- `MyKalshiCreateConcertCancellationMarketEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a value outside the range or the list given for its key, or a date that is not written as `YYYY-MM-DD`.

### Example
```julia
model = build(MyKalshiCreateConcertCancellationMarketEndpointModel, (
    jambase_event_id = "jambase:12345678", scheduled_date = "2026-12-31", cover = "either"));
```
"""
function build(model::Type{MyKalshiCreateConcertCancellationMarketEndpointModel}, data::NamedTuple)::MyKalshiCreateConcertCancellationMarketEndpointModel

    name = "MyKalshiCreateConcertCancellationMarketEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.jambase_event_id = _required_value(data, :jambase_event_id, String, name);
    endpoint.scheduled_date = _required_value(data, :scheduled_date, String, name);
    endpoint.cover = _required_value(data, :cover, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateConcertCancellationMarketEndpointModel) -> String

Build the URL string for the `/concert_cancellation_markets` endpoint of the Kalshi API.
An HTTP POST call to this URL returns the market on whether one concert is called off, and creates the market when there is none yet.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateConcertCancellationMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/concert_cancellation_markets"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateConcertCancellationMarketEndpointModel, (
    jambase_event_id = "jambase:12345678", scheduled_date = "2026-12-31", cover = "either"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateConcertCancellationMarketEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/concert_cancellation_markets";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /concert_cancellation_markets request -
function _request_body(model::MyKalshiCreateConcertCancellationMarketEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "jambase_event_id", model.jambase_event_id);
    _add_body_field!(body, "scheduled_date", model.scheduled_date);
    _add_body_field!(body, "cover", model.cover);

    return body;
end

"""
    build(model::Type{MyKalshiGetConcertCancellationAvailabilityEndpointModel}, data::NamedTuple) -> MyKalshiGetConcertCancellationAvailabilityEndpointModel

Build the endpoint model for the Kalshi `GET /concert_cancellation_markets/availability` endpoint from `data`, and check every value.
This endpoint returns which concert markets are on offer: the covers, how far ahead a show may be, and the metro areas whose concerts are listed.

### Arguments
- `model::Type{MyKalshiGetConcertCancellationAvailabilityEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `date_from::String` (optional): count the shows from this date, as `YYYY-MM-DD` text.
    - `date_to::String` (optional): count the shows up to this date, as `YYYY-MM-DD` text.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetConcertCancellationAvailabilityEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetConcertCancellationAvailabilityEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text or a date that is not written as `YYYY-MM-DD`.

### Example
```julia
model = build(MyKalshiGetConcertCancellationAvailabilityEndpointModel);
```
"""
function build(model::Type{MyKalshiGetConcertCancellationAvailabilityEndpointModel}, data::NamedTuple)::MyKalshiGetConcertCancellationAvailabilityEndpointModel

    name = "MyKalshiGetConcertCancellationAvailabilityEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.date_from = _optional_value(data, :date_from, String, name);
    endpoint.date_to = _optional_value(data, :date_to, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetConcertCancellationAvailabilityEndpointModel) -> String

Build the URL string for the `/concert_cancellation_markets/availability` endpoint of the Kalshi API.
An HTTP GET call to this URL returns which concert markets are on offer: the covers, how far ahead a show may be, and the metro areas whose concerts are listed.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetConcertCancellationAvailabilityEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/concert_cancellation_markets/availability"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetConcertCancellationAvailabilityEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetConcertCancellationAvailabilityEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/concert_cancellation_markets/availability";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "date_from", model.date_from);
    _add_query_parameter!(options, "date_to", model.date_to);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetConcertsEndpointModel}, data::NamedTuple) -> MyKalshiGetConcertsEndpointModel

Build the endpoint model for the Kalshi `GET /concert_cancellation_markets/concerts` endpoint from `data`, and check every value.
This endpoint returns the upcoming concerts of one metro area that a market can still be created for, soonest first.

### Arguments
- `model::Type{MyKalshiGetConcertsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `metro_id::String` (required): the metro area, from the availability endpoint, e.g. `"jambase:1"`.
    - `date_from::String` (optional): list the shows from this date, as `YYYY-MM-DD` text.
    - `date_to::String` (optional): list the shows up to this date, as `YYYY-MM-DD` text.
    - `page::Int64` (optional): the page to return, between `1` and `20`. The exchange returns page `1` when the key is left out.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiGetConcertsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a date that is not written as `YYYY-MM-DD`.

### Example
```julia
model = build(MyKalshiGetConcertsEndpointModel, (metro_id = "jambase:1",));
```
"""
function build(model::Type{MyKalshiGetConcertsEndpointModel}, data::NamedTuple)::MyKalshiGetConcertsEndpointModel

    name = "MyKalshiGetConcertsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.metro_id = _required_value(data, :metro_id, String, name);
    endpoint.date_from = _optional_value(data, :date_from, String, name);
    endpoint.date_to = _optional_value(data, :date_to, String, name);
    endpoint.page = _optional_value(data, :page, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetConcertsEndpointModel) -> String

Build the URL string for the `/concert_cancellation_markets/concerts` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the upcoming concerts of one metro area that a market can still be created for, soonest first.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetConcertsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/concert_cancellation_markets/concerts"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetConcertsEndpointModel, (metro_id = "jambase:1",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetConcertsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/concert_cancellation_markets/concerts";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "metro_id", model.metro_id);
    _add_query_parameter!(options, "date_from", model.date_from);
    _add_query_parameter!(options, "date_to", model.date_to);
    _add_query_parameter!(options, "page", model.page);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiSearchConcertsEndpointModel}, data::NamedTuple) -> MyKalshiSearchConcertsEndpointModel

Build the endpoint model for the Kalshi `GET /concert_cancellation_markets/concerts/search` endpoint from `data`, and check every value.
This endpoint returns the upcoming concerts whose acts, venues, or cities match a name.

### Arguments
- `model::Type{MyKalshiSearchConcertsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `q::String` (required): the name to search for, or part of the name, between 2 and 80 characters.

### Returns
- `MyKalshiSearchConcertsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiSearchConcertsEndpointModel, (q = "symphony",));
```
"""
function build(model::Type{MyKalshiSearchConcertsEndpointModel}, data::NamedTuple)::MyKalshiSearchConcertsEndpointModel

    name = "MyKalshiSearchConcertsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.q = _required_value(data, :q, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiSearchConcertsEndpointModel) -> String

Build the URL string for the `/concert_cancellation_markets/concerts/search` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the upcoming concerts whose acts, venues, or cities match a name.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiSearchConcertsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/concert_cancellation_markets/concerts/search"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiSearchConcertsEndpointModel, (q = "symphony",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiSearchConcertsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/concert_cancellation_markets/concerts/search";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "q", model.q);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateFlightDisruptionMarketEndpointModel}, data::NamedTuple) -> MyKalshiCreateFlightDisruptionMarketEndpointModel

Build the endpoint model for the Kalshi `POST /flight_disruption_markets` endpoint from `data`, and check every value.
This endpoint returns the market on whether one flight is canceled or delayed, and creates the market when there is none yet.

### Arguments
- `model::Type{MyKalshiCreateFlightDisruptionMarketEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `carrier::String` (required): the two-character code of the operating airline, from the flight lookup.
    - `flight_number::String` (required): the flight number of the operating airline, one to four digits.
    - `departure_airport::String` (required): the three-letter code of the departure airport.
    - `arrival_airport::String` (required): the three-letter code of the arrival airport.
    - `scheduled_date::String` (required): the scheduled departure date at the departure airport, as `YYYY-MM-DD` text.
    - `cover::String` (required): what the market pays on: `"cancelled"`, `"delayed"`, or `"either"`.
    - `delay_basis::String` (optional): the gate time at which a delay is measured: `"departure"` or `"arrival"`.
    - `delay_minutes::Int64` (optional): the delay, in minutes, at which the market pays. Required for the `"delayed"` and `"either"` covers.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateFlightDisruptionMarketEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a date that is not written as `YYYY-MM-DD`.

### Example
```julia
model = build(MyKalshiCreateFlightDisruptionMarketEndpointModel, (
    carrier = "AA", flight_number = "100", departure_airport = "JFK",
    arrival_airport = "LAX", scheduled_date = "2026-12-31", cover = "cancelled"));
```
"""
function build(model::Type{MyKalshiCreateFlightDisruptionMarketEndpointModel}, data::NamedTuple)::MyKalshiCreateFlightDisruptionMarketEndpointModel

    name = "MyKalshiCreateFlightDisruptionMarketEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.carrier = _required_value(data, :carrier, String, name);
    endpoint.flight_number = _required_value(data, :flight_number, String, name);
    endpoint.departure_airport = _required_value(data, :departure_airport, String, name);
    endpoint.arrival_airport = _required_value(data, :arrival_airport, String, name);
    endpoint.scheduled_date = _required_value(data, :scheduled_date, String, name);
    endpoint.cover = _required_value(data, :cover, String, name);
    endpoint.delay_basis = _optional_value(data, :delay_basis, String, name);
    endpoint.delay_minutes = _optional_value(data, :delay_minutes, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateFlightDisruptionMarketEndpointModel) -> String

Build the URL string for the `/flight_disruption_markets` endpoint of the Kalshi API.
An HTTP POST call to this URL returns the market on whether one flight is canceled or delayed, and creates the market when there is none yet.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateFlightDisruptionMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/flight_disruption_markets"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateFlightDisruptionMarketEndpointModel, (
    carrier = "AA", flight_number = "100", departure_airport = "JFK",
    arrival_airport = "LAX", scheduled_date = "2026-12-31", cover = "cancelled"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateFlightDisruptionMarketEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/flight_disruption_markets";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /flight_disruption_markets request -
function _request_body(model::MyKalshiCreateFlightDisruptionMarketEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "carrier", model.carrier);
    _add_body_field!(body, "flight_number", model.flight_number);
    _add_body_field!(body, "departure_airport", model.departure_airport);
    _add_body_field!(body, "arrival_airport", model.arrival_airport);
    _add_body_field!(body, "scheduled_date", model.scheduled_date);
    _add_body_field!(body, "cover", model.cover);
    _add_body_field!(body, "delay_basis", model.delay_basis);
    _add_body_field!(body, "delay_minutes", model.delay_minutes);

    return body;
end

"""
    build(model::Type{MyKalshiGetFlightDisruptionAvailabilityEndpointModel}, data::NamedTuple) -> MyKalshiGetFlightDisruptionAvailabilityEndpointModel

Build the endpoint model for the Kalshi `GET /flight_disruption_markets/availability` endpoint.
This endpoint returns which flight markets can be created: the covers, the delay thresholds, and how far ahead a flight may be.

### Arguments
- `model::Type{MyKalshiGetFlightDisruptionAvailabilityEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiGetFlightDisruptionAvailabilityEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiGetFlightDisruptionAvailabilityEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiGetFlightDisruptionAvailabilityEndpointModel);
```
"""
function build(model::Type{MyKalshiGetFlightDisruptionAvailabilityEndpointModel}, data::NamedTuple)::MyKalshiGetFlightDisruptionAvailabilityEndpointModel

    name = "MyKalshiGetFlightDisruptionAvailabilityEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiGetFlightDisruptionAvailabilityEndpointModel) -> String

Build the URL string for the `/flight_disruption_markets/availability` endpoint of the Kalshi API.
An HTTP GET call to this URL returns which flight markets can be created: the covers, the delay thresholds, and how far ahead a flight may be.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFlightDisruptionAvailabilityEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/flight_disruption_markets/availability"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFlightDisruptionAvailabilityEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFlightDisruptionAvailabilityEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/flight_disruption_markets/availability";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiGetFlightsEndpointModel}, data::NamedTuple) -> MyKalshiGetFlightsEndpointModel

Build the endpoint model for the Kalshi `GET /flight_disruption_markets/flights` endpoint from `data`, and check every value.
This endpoint returns the flights of one flight number on one departure date that a market can still be created for.

### Arguments
- `model::Type{MyKalshiGetFlightsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `carrier::String` (required): the two-character code of the airline, e.g. `"AA"`.
    - `flight_number::String` (required): the flight number without the airline code, at most four digits, e.g. `"100"`.
    - `date::String` (required): the scheduled departure date at the departure airport, as `YYYY-MM-DD` text.

### Returns
- `MyKalshiGetFlightsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a value outside the range or the list given for its key, or a date that is not written as `YYYY-MM-DD`.

### Example
```julia
model = build(MyKalshiGetFlightsEndpointModel, (
    carrier = "AA", flight_number = "100", date = "2026-12-31"));
```
"""
function build(model::Type{MyKalshiGetFlightsEndpointModel}, data::NamedTuple)::MyKalshiGetFlightsEndpointModel

    name = "MyKalshiGetFlightsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.carrier = _required_value(data, :carrier, String, name);
    endpoint.flight_number = _required_value(data, :flight_number, String, name);
    endpoint.date = _required_value(data, :date, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFlightsEndpointModel) -> String

Build the URL string for the `/flight_disruption_markets/flights` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the flights of one flight number on one departure date that a market can still be created for.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFlightsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/flight_disruption_markets/flights"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFlightsEndpointModel, (
    carrier = "AA", flight_number = "100", date = "2026-12-31"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFlightsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/flight_disruption_markets/flights";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "carrier", model.carrier);
    _add_query_parameter!(options, "flight_number", model.flight_number);
    _add_query_parameter!(options, "date", model.date);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel}, data::NamedTuple) -> MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel

Build the endpoint model for the Kalshi `POST /multivariate_event_collections/{collection_ticker}` endpoint from `data`, and check every value.
This endpoint returns the combo market for one selection of markets in a multivariate event collection, and creates the combo market when there is none yet.

### Arguments
- `model::Type{MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `collection_ticker::String` (required): the ticker of the multivariate event collection.
    - `selected_markets::Vector{Dict{String,Any}}` (required): the markets that make up the combo, one dictionary for each market with the keys `"market_ticker"`, `"event_ticker"`, and `"side"`. The side is `"yes"` or `"no"`.
    - `with_market_payload::Bool` (optional): whether to include the market in the response.

  An optional key that is left out is left out of the request.

### Returns
- `MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds a dictionary without the keys it must hold or a `collection_ticker` that is blank or that holds a space, `/`, `?`, or `#`.

### Example
```julia
selected_markets = [
    Dict("market_ticker" => "KXNFLGAME-26DEC31-A",
        "event_ticker" => "KXNFLGAME-26DEC31", "side" => "yes"),
    Dict("market_ticker" => "KXNBAGAME-26DEC31-B",
        "event_ticker" => "KXNBAGAME-26DEC31", "side" => "no")];
model = build(MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel, (
    collection_ticker = "KXMVESPORTSMULTIGAMEEXTENDED", selected_markets = selected_markets));
```
"""
function build(model::Type{MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel}, data::NamedTuple)::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel

    name = "MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.collection_ticker = _required_value(data, :collection_ticker, String, name);
    endpoint.selected_markets = _required_value(data, :selected_markets, Vector{Dict{String,Any}}, name);
    endpoint.with_market_payload = _optional_value(data, :with_market_payload, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel) -> String

Build the URL string for the `/multivariate_event_collections/{collection_ticker}` endpoint of the Kalshi API.
An HTTP POST call to this URL returns the combo market for one selection of markets in a multivariate event collection, and creates the combo market when there is none yet.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/multivariate_event_collections/<collection_ticker>"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
selected_markets = [
    Dict("market_ticker" => "KXNFLGAME-26DEC31-A",
        "event_ticker" => "KXNFLGAME-26DEC31", "side" => "yes"),
    Dict("market_ticker" => "KXNBAGAME-26DEC31-B",
        "event_ticker" => "KXNBAGAME-26DEC31", "side" => "no")];
model = build(MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel, (
    collection_ticker = "KXMVESPORTSMULTIGAMEEXTENDED", selected_markets = selected_markets));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # get the path parameters from the model, and escape each one -
    collection_ticker = HTTP.escapeuri(model.collection_ticker);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/multivariate_event_collections/$(collection_ticker)";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /multivariate_event_collections/{collection_ticker} request -
function _request_body(model::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "selected_markets", model.selected_markets);
    _add_body_field!(body, "with_market_payload", model.with_market_payload);

    return body;
end

"""
    build(model::Type{MyKalshiGetFCMFillsEndpointModel}, data::NamedTuple) -> MyKalshiGetFCMFillsEndpointModel

Build the endpoint model for the Kalshi `GET /fcm/fills` endpoint from `data`, and check every value.
This endpoint returns the fills of the subtraders of a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiGetFCMFillsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `min_ts::Int64` (optional): the earliest fill time, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest fill time, as a unix timestamp in seconds.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetFCMFillsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetFCMFillsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetFCMFillsEndpointModel);
```
"""
function build(model::Type{MyKalshiGetFCMFillsEndpointModel}, data::NamedTuple)::MyKalshiGetFCMFillsEndpointModel

    name = "MyKalshiGetFCMFillsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFCMFillsEndpointModel) -> String

Build the URL string for the `/fcm/fills` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the fills of the subtraders of a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFCMFillsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/fills"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFCMFillsEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFCMFillsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/fills";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetFCMOrdersEndpointModel}, data::NamedTuple) -> MyKalshiGetFCMOrdersEndpointModel

Build the endpoint model for the Kalshi `GET /fcm/orders` endpoint from `data`, and check every value.
This endpoint returns the orders of the subtraders of a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiGetFCMOrdersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (optional): restrict the result to one subtrader.
    - `client_order_ids::String` (optional): restrict the result to these client order identifiers, at most 100, separated by commas.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `ticker::String` (optional): restrict the result to one market.
    - `min_ts::Int64` (optional): the earliest time an order was created, as a unix timestamp in seconds.
    - `max_ts::Int64` (optional): the latest time an order was created, as a unix timestamp in seconds.
    - `status::String` (optional): restrict by status: `"resting"`, `"canceled"`, or `"executed"`.
    - `limit::Int64` (optional): the largest number of orders on one page, between `1` and `1000`.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetFCMOrdersEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetFCMOrdersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, a value outside the range or the list given for its key, or a range of time that ends before it starts.

### Example
```julia
model = build(MyKalshiGetFCMOrdersEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", limit = 100));
```
"""
function build(model::Type{MyKalshiGetFCMOrdersEndpointModel}, data::NamedTuple)::MyKalshiGetFCMOrdersEndpointModel

    name = "MyKalshiGetFCMOrdersEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _optional_value(data, :subtrader_id, String, name);
    endpoint.client_order_ids = _optional_value(data, :client_order_ids, String, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.min_ts = _optional_value(data, :min_ts, Int64, name);
    endpoint.max_ts = _optional_value(data, :max_ts, Int64, name);
    endpoint.status = _optional_value(data, :status, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFCMOrdersEndpointModel) -> String

Build the URL string for the `/fcm/orders` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the orders of the subtraders of a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFCMOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFCMOrdersEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", limit = 100));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFCMOrdersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subtrader_id", model.subtrader_id);
    _add_query_parameter!(options, "client_order_ids", model.client_order_ids);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "limit", model.limit);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiListFCMSubtradersEndpointModel}, data::NamedTuple) -> MyKalshiListFCMSubtradersEndpointModel

Build the endpoint model for the Kalshi `GET /fcm/subtraders` endpoint.
This endpoint returns the subtraders of a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiListFCMSubtradersEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request. This endpoint takes no parameters, so `data` must be the empty `(;)`. The shorter `build(MyKalshiListFCMSubtradersEndpointModel)` passes the empty `(;)` for you.

### Returns
- `MyKalshiListFCMSubtradersEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds any key.

### Example
```julia
model = build(MyKalshiListFCMSubtradersEndpointModel);
```
"""
function build(model::Type{MyKalshiListFCMSubtradersEndpointModel}, data::NamedTuple)::MyKalshiListFCMSubtradersEndpointModel

    name = "MyKalshiListFCMSubtradersEndpointModel";

    # this endpoint takes no parameters, so any key is a mistake -
    _assert_keys(data, model, name);

    # there are no fields to fill in -
    return model();
end

"""
    url(client::KalshiClient, model::MyKalshiListFCMSubtradersEndpointModel) -> String

Build the URL string for the `/fcm/subtraders` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the subtraders of a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiListFCMSubtradersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders"`.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiListFCMSubtradersEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiListFCMSubtradersEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    build(model::Type{MyKalshiCreateFCMSubtraderEndpointModel}, data::NamedTuple) -> MyKalshiCreateFCMSubtraderEndpointModel

Build the endpoint model for the Kalshi `POST /fcm/subtraders` endpoint from `data`, and check every value.
This endpoint creates a subtrader under a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiCreateFCMSubtraderEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_suffix::String` (required): the suffix of the new subtrader, 1 to 16 letters and digits. The identifier of the subtrader becomes your account identifier, an underscore, and the suffix.

### Returns
- `MyKalshiCreateFCMSubtraderEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiCreateFCMSubtraderEndpointModel, (subtrader_suffix = "desk1",));
```
"""
function build(model::Type{MyKalshiCreateFCMSubtraderEndpointModel}, data::NamedTuple)::MyKalshiCreateFCMSubtraderEndpointModel

    name = "MyKalshiCreateFCMSubtraderEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_suffix = _required_value(data, :subtrader_suffix, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateFCMSubtraderEndpointModel) -> String

Build the URL string for the `/fcm/subtraders` endpoint of the Kalshi API.
An HTTP POST call to this URL creates a subtrader under a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateFCMSubtraderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateFCMSubtraderEndpointModel, (subtrader_suffix = "desk1",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateFCMSubtraderEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /fcm/subtraders request -
function _request_body(model::MyKalshiCreateFCMSubtraderEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "subtrader_suffix", model.subtrader_suffix);

    return body;
end

"""
    build(model::Type{MyKalshiGetFCMEventContractDailyCapEndpointModel}, data::NamedTuple) -> MyKalshiGetFCMEventContractDailyCapEndpointModel

Build the endpoint model for the Kalshi `GET /fcm/subtraders/event_contract_daily_cap` endpoint from `data`, and check every value.
This endpoint returns the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk, and how much of the cap is used.

### Arguments
- `model::Type{MyKalshiGetFCMEventContractDailyCapEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (optional): the subtrader whose daily cap to read.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetFCMEventContractDailyCapEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetFCMEventContractDailyCapEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiGetFCMEventContractDailyCapEndpointModel);
```
"""
function build(model::Type{MyKalshiGetFCMEventContractDailyCapEndpointModel}, data::NamedTuple)::MyKalshiGetFCMEventContractDailyCapEndpointModel

    name = "MyKalshiGetFCMEventContractDailyCapEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _optional_value(data, :subtrader_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFCMEventContractDailyCapEndpointModel) -> String

Build the URL string for the `/fcm/subtraders/event_contract_daily_cap` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk, and how much of the cap is used.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFCMEventContractDailyCapEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders/event_contract_daily_cap"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFCMEventContractDailyCapEndpointModel);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFCMEventContractDailyCapEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders/event_contract_daily_cap";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subtrader_id", model.subtrader_id);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiUpdateFCMEventContractDailyCapEndpointModel}, data::NamedTuple) -> MyKalshiUpdateFCMEventContractDailyCapEndpointModel

Build the endpoint model for the Kalshi `PUT /fcm/subtraders/event_contract_daily_cap` endpoint from `data`, and check every value.
This endpoint sets the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk.

### Arguments
- `model::Type{MyKalshiUpdateFCMEventContractDailyCapEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (required): the subtrader whose daily cap to set.
    - `limit::String` (required): the cap, in dollars written as text, e.g. `"1000.00"`.

### Returns
- `MyKalshiUpdateFCMEventContractDailyCapEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text or an amount that is not a number written as text.

### Example
```julia
model = build(MyKalshiUpdateFCMEventContractDailyCapEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", limit = "1000.00"));
```
"""
function build(model::Type{MyKalshiUpdateFCMEventContractDailyCapEndpointModel}, data::NamedTuple)::MyKalshiUpdateFCMEventContractDailyCapEndpointModel

    name = "MyKalshiUpdateFCMEventContractDailyCapEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _required_value(data, :subtrader_id, String, name);
    endpoint.limit = _required_value(data, :limit, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiUpdateFCMEventContractDailyCapEndpointModel) -> String

Build the URL string for the `/fcm/subtraders/event_contract_daily_cap` endpoint of the Kalshi API.
An HTTP PUT call to this URL sets the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiUpdateFCMEventContractDailyCapEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders/event_contract_daily_cap"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiUpdateFCMEventContractDailyCapEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", limit = "1000.00"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiUpdateFCMEventContractDailyCapEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders/event_contract_daily_cap";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the PUT /fcm/subtraders/event_contract_daily_cap request -
function _request_body(model::MyKalshiUpdateFCMEventContractDailyCapEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "subtrader_id", model.subtrader_id);
    _add_body_field!(body, "limit", model.limit);

    return body;
end

"""
    build(model::Type{MyKalshiDeleteFCMEventContractDailyCapEndpointModel}, data::NamedTuple) -> MyKalshiDeleteFCMEventContractDailyCapEndpointModel

Build the endpoint model for the Kalshi `DELETE /fcm/subtraders/event_contract_daily_cap` endpoint from `data`, and check every value.
This endpoint removes the daily cap of one subtrader of a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiDeleteFCMEventContractDailyCapEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (required): the subtrader whose daily cap to remove.

### Returns
- `MyKalshiDeleteFCMEventContractDailyCapEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiDeleteFCMEventContractDailyCapEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1",));
```
"""
function build(model::Type{MyKalshiDeleteFCMEventContractDailyCapEndpointModel}, data::NamedTuple)::MyKalshiDeleteFCMEventContractDailyCapEndpointModel

    name = "MyKalshiDeleteFCMEventContractDailyCapEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _required_value(data, :subtrader_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiDeleteFCMEventContractDailyCapEndpointModel) -> String

Build the URL string for the `/fcm/subtraders/event_contract_daily_cap` endpoint of the Kalshi API.
An HTTP DELETE call to this URL removes the daily cap of one subtrader of a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDeleteFCMEventContractDailyCapEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders/event_contract_daily_cap"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiDeleteFCMEventContractDailyCapEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDeleteFCMEventContractDailyCapEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders/event_contract_daily_cap";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subtrader_id", model.subtrader_id);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel}, data::NamedTuple) -> MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel

Build the endpoint model for the Kalshi `GET /fcm/subtraders/blocked_categories` endpoint from `data`, and check every value.
This endpoint returns the event categories that a futures commission merchant (FCM) has blocked for one subtrader.

### Arguments
- `model::Type{MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (required): the subtrader whose blocked categories to read.

### Returns
- `MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1",));
```
"""
function build(model::Type{MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel}, data::NamedTuple)::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel

    name = "MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _required_value(data, :subtrader_id, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel) -> String

Build the URL string for the `/fcm/subtraders/blocked_categories` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the event categories that a futures commission merchant (FCM) has blocked for one subtrader.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders/blocked_categories"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1",));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders/blocked_categories";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subtrader_id", model.subtrader_id);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel}, data::NamedTuple) -> MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel

Build the endpoint model for the Kalshi `PUT /fcm/subtraders/blocked_categories` endpoint from `data`, and check every value.
This endpoint blocks or unblocks one event category for one subtrader of a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (required): the subtrader whose blocked categories to change.
    - `category::String` (required): the event category, 1 to 100 characters, e.g. `"Politics"`.
    - `blocked::Bool` (required): whether the category is blocked: `true` blocks the category, and `false` unblocks the category.

### Returns
- `MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text.

### Example
```julia
model = build(MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", category = "Politics",
    blocked = true));
```
"""
function build(model::Type{MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel}, data::NamedTuple)::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel

    name = "MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _required_value(data, :subtrader_id, String, name);
    endpoint.category = _required_value(data, :category, String, name);
    endpoint.blocked = _required_value(data, :blocked, Bool, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel) -> String

Build the URL string for the `/fcm/subtraders/blocked_categories` endpoint of the Kalshi API.
An HTTP PUT call to this URL blocks or unblocks one event category for one subtrader of a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/subtraders/blocked_categories"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", category = "Politics",
    blocked = true));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/subtraders/blocked_categories";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the PUT /fcm/subtraders/blocked_categories request -
function _request_body(model::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "subtrader_id", model.subtrader_id);
    _add_body_field!(body, "category", model.category);
    _add_body_field!(body, "blocked", model.blocked);

    return body;
end

"""
    build(model::Type{MyKalshiGetFCMPositionsEndpointModel}, data::NamedTuple) -> MyKalshiGetFCMPositionsEndpointModel

Build the endpoint model for the Kalshi `GET /fcm/positions` endpoint from `data`, and check every value.
This endpoint returns the positions of the subtraders of a futures commission merchant (FCM).

### Arguments
- `model::Type{MyKalshiGetFCMPositionsEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `subtrader_id::String` (optional): restrict the result to one subtrader.
    - `ticker::String` (optional): restrict the result to one market.
    - `event_ticker::String` (optional): restrict the result to one event.
    - `count_filter::String` (optional): restrict by what is non zero, e.g. `"position"`.
    - `settlement_status::String` (optional): restrict by settlement status: `"all"`, `"unsettled"`, or `"settled"`.
    - `limit::Int64` (optional): the largest number of positions on one page, between `1` and `1000`.
    - `cursor::String` (optional): the page to read; `api` follows the pages for you.

  Every key is optional. A key that is left out is left out of the request, and `build(MyKalshiGetFCMPositionsEndpointModel)` leaves out all of them.

### Returns
- `MyKalshiGetFCMPositionsEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiGetFCMPositionsEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", limit = 100));
```
"""
function build(model::Type{MyKalshiGetFCMPositionsEndpointModel}, data::NamedTuple)::MyKalshiGetFCMPositionsEndpointModel

    name = "MyKalshiGetFCMPositionsEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.subtrader_id = _optional_value(data, :subtrader_id, String, name);
    endpoint.ticker = _optional_value(data, :ticker, String, name);
    endpoint.event_ticker = _optional_value(data, :event_ticker, String, name);
    endpoint.count_filter = _optional_value(data, :count_filter, String, name);
    endpoint.settlement_status = _optional_value(data, :settlement_status, String, name);
    endpoint.limit = _optional_value(data, :limit, Int64, name);
    endpoint.cursor = _optional_value(data, :cursor, String, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFCMPositionsEndpointModel) -> String

Build the URL string for the `/fcm/positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the positions of the subtraders of a futures commission merchant (FCM).

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFCMPositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/positions"`.
  A parameter the model leaves unset is left out of the query string.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiGetFCMPositionsEndpointModel, (
    subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1", limit = 100));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFCMPositionsEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subtrader_id", model.subtrader_id);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "count_filter", model.count_filter);
    _add_query_parameter!(options, "settlement_status", model.settlement_status);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    build(model::Type{MyKalshiCreateFCMPositionTransferEndpointModel}, data::NamedTuple) -> MyKalshiCreateFCMPositionTransferEndpointModel

Build the endpoint model for the Kalshi `POST /fcm/positions/transfers` endpoint from `data`, and check every value.
This endpoint moves a position in one market from a subtrader of a futures commission merchant (FCM) to a subtrader under the error account of the FCM.

### Arguments
- `model::Type{MyKalshiCreateFCMPositionTransferEndpointModel}`: the type of the model to build.
- `data::NamedTuple`: the data of the request, with the keys:
    - `source_subtrader_id::String` (required): the subtrader that gives up the position.
    - `target_subtrader_id::String` (required): the subtrader under the error account that receives the position.
    - `market_ticker::String` (required): the market of the position.
    - `position_centicount::Int64` (required): the contracts to move, in hundredths of a contract. A positive number moves YES, and a negative number moves NO, so `1000` moves 10 YES contracts.
    - `price_centicents::Int64` (required): the YES price of one contract, in hundredths of a cent, between `0` and `10000`. A price of `4500` is 45 cents.

### Returns
- `MyKalshiCreateFCMPositionTransferEndpointModel`: the model, ready to pass to [`api`](@ref).

### Throws
- `ArgumentError`: when `data` holds a key that is not listed under Arguments, when a required key is missing, when a value is of the wrong type, or when `data` holds blank text, a negative number, or a value outside the range or the list given for its key.

### Example
```julia
model = build(MyKalshiCreateFCMPositionTransferEndpointModel, (
    source_subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1",
    target_subtrader_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f_errors",
    market_ticker = "KXBTCD-26DEC31-T100000", position_centicount = 1000,
    price_centicents = 4500));
```
"""
function build(model::Type{MyKalshiCreateFCMPositionTransferEndpointModel}, data::NamedTuple)::MyKalshiCreateFCMPositionTransferEndpointModel

    name = "MyKalshiCreateFCMPositionTransferEndpointModel";

    # refuse a key that this endpoint does not have -
    _assert_keys(data, model, name);

    # build an empty model, and fill in its fields from the data -
    endpoint = model();
    endpoint.source_subtrader_id = _required_value(data, :source_subtrader_id, String, name);
    endpoint.target_subtrader_id = _required_value(data, :target_subtrader_id, String, name);
    endpoint.market_ticker = _required_value(data, :market_ticker, String, name);
    endpoint.position_centicount = _required_value(data, :position_centicount, Int64, name);
    endpoint.price_centicents = _required_value(data, :price_centicents, Int64, name);

    # check the values, and return the model -
    return _assert_endpoint(endpoint);
end

"""
    url(client::KalshiClient, model::MyKalshiCreateFCMPositionTransferEndpointModel) -> String

Build the URL string for the `/fcm/positions/transfers` endpoint of the Kalshi API.
An HTTP POST call to this URL moves a position in one market from a subtrader of a futures commission merchant (FCM) to a subtrader under the error account of the FCM.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateFCMPositionTransferEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/fcm/positions/transfers"`.
  The fields that go into the JSON body are not part of the URL.

### Throws
- `ArgumentError`: when the model was never built, or a field holds a value that the `build` method of the model refuses.

### Example
```julia
client = load_client();
model = build(MyKalshiCreateFCMPositionTransferEndpointModel, (
    source_subtrader_id = "7d4e7ec2-1f0b-4c4e-9d39-3f0e6a1b2c3d_desk1",
    target_subtrader_id = "3f6c1d2e-8a4b-4c7d-9e1f-2b5a6c7d8e9f_errors",
    market_ticker = "KXBTCD-26DEC31-T100000", position_centicount = 1000,
    price_centicents = 4500));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateFCMPositionTransferEndpointModel)::String

    # check the model again: a field can be changed after the build method checked it -
    _assert_endpoint(model);

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/fcm/positions/transfers";

    # this endpoint has no query parameters -
    return path_string;
end

# the JSON body of the POST /fcm/positions/transfers request -
function _request_body(model::MyKalshiCreateFCMPositionTransferEndpointModel)::Dict{String,Any}

    # collect the fields that go into the body, and skip a field that was never set -
    body = Dict{String,Any}();
    _add_body_field!(body, "source_subtrader_id", model.source_subtrader_id);
    _add_body_field!(body, "target_subtrader_id", model.target_subtrader_id);
    _add_body_field!(body, "market_ticker", model.market_ticker);
    _add_body_field!(body, "position_centicount", model.position_centicount);
    _add_body_field!(body, "price_centicents", model.price_centicents);

    return body;
end

# === THE build(...) AND url(...) METHODS OF THE ENDPOINT MODELS ABOVE HERE == #

# --- PUBLIC METHODS ABOVE HERE ----------------------------------------------------------------------------- #
