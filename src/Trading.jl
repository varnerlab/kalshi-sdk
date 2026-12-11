# =============================================================================
# KalshiSDK | the trading verbs
# =============================================================================
# submit, amend, decrease, cancel, and cancelall. Each builds the write model
# its endpoint needs, sends it through api, and returns an Order.
#
# These verbs place orders, and an order spends money. A read-only API key
# cannot drive any of them, which is the cheapest way to make an accidental
# order impossible. The other calls that write are api(...) calls with one of
# the models that src/Network.jl lists under _http_method.
#
# Prices are in dollars everywhere in this package. The order endpoint takes a
# price as a decimal string of dollars, and a count the same way, so the
# formatting happens here, once, in _fixed_point_dollars and _fixed_point_count.
#
# The order endpoint also speaks a different dialect than the rest of the API:
# it quotes every market from the YES side, as a bid or an ask. This package
# lets you say buy or sell of yes or no, and _book_side_and_price is the one
# place that translates.
# =============================================================================
# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
"""
    _fixed_point_dollars(price::Float64) -> String

A price in dollars as the `FixedPointDollars` string the order endpoint takes,
to four decimal places: `0.42` is `"0.4200"`.

Four places, not two, because sub-cent prices are real — a market whose price
level structure is `center_deci_edge_centi_cent` quotes in tenths of a cent, and
rounding such a price to the nearest cent would fill you somewhere you did not
name.

The arithmetic is on integer ten-thousandths rather than on the float, so the
residue of a subtraction like `1.0 - 0.58` formats as the price that was meant
rather than as `0.42000000000000004`.

### Throws
- `ArgumentError`: when the price needs more than four decimal places, since rounding it here would send a price the caller did not name, or when the price would be sent as `0.0000` or less, or as `1.0000` or more.
"""
function _fixed_point_dollars(price::Float64)::String

    ten_thousandths = price * 10_000.0;
    nearest = round(ten_thousandths);

    # the tolerance absorbs float residue, not a fifth decimal place -
    if (isapprox(ten_thousandths, nearest; atol = 1.0e-6) == false)
        throw(ArgumentError("a price of $(price) needs more than four decimal places, " *
            "and the exchange takes at most four. Round it to a price the market quotes."));
    end

    # a price such as 1.0e-11 is within the tolerance of zero ten-thousandths.
    # Sending it would place an order at a price of nothing -
    units = round(Int64, nearest);
    if (units < 1 || units > 9_999)
        throw(ArgumentError("a price of $(price) is outside what the exchange takes: " *
            "the smallest price is 0.0001 and the largest is 0.9999."));
    end

    return "$(div(units, 10_000))." * lpad(rem(units, 10_000), 4, '0');
end

"""
    _fixed_point_count(count::Float64) -> String

A number of contracts as the `FixedPointCount` string the order endpoint takes,
to two decimal places: `10.0` is `"10.00"`.

Kalshi supports fractional contracts down to a hundredth, so a count is a
`Float64` and not an `Int64`.

### Throws
- `ArgumentError`: when the count is not positive, is finer than a hundredth of a contract, or would be sent as `0.00`.
"""
function _fixed_point_count(count::Float64)::String

    if (count <= 0.0)
        throw(ArgumentError("a count of $(count) is not a number of contracts to " *
            "trade: it must be positive."));
    end

    hundredths = count * 100.0;
    nearest = round(hundredths);

    if (isapprox(hundredths, nearest; atol = 1.0e-6) == false)
        throw(ArgumentError("a count of $(count) is finer than a hundredth of a " *
            "contract, which is the smallest piece the exchange takes."));
    end

    # a count such as 1.0e-9 is within the tolerance of zero hundredths -
    units = round(Int64, nearest);
    if (units < 1)
        throw(ArgumentError("a count of $(count) is less than a hundredth of a " *
            "contract, which is the smallest piece the exchange takes."));
    end

    return "$(div(units, 100))." * lpad(rem(units, 100), 2, '0');
end

"""
    _book_side_and_price(action::String, side::String, price::Float64) -> Tuple{String,Float64}

The `side` and `price` the order endpoint wants, from the buy-or-sell of
yes-or-no that the caller said.

The endpoint quotes every market from the YES leg only: `bid` means buy YES and
`ask` means sell YES. Selling YES is economically the same as buying NO at one
minus the price, so the four things a caller can mean collapse onto two sides:

| what the caller means | wire `side` | wire `price` |
| --- | --- | --- |
| buy YES at P | `bid` | P |
| sell YES at P | `ask` | P |
| buy NO at P | `ask` | 1 - P |
| sell NO at P | `bid` | 1 - P |

**This is the only place in the package that knows this table.** Two independent
parts of the Kalshi spec agree on all four rows: the `BookSide` schema, and the
`outcome_side` of the `Order` response. Do not rework it from one of them alone.
"""
function _book_side_and_price(action::String, side::String,
    price::Float64)::Tuple{String,Float64}

    # a NO price is a YES price seen from the other end of the dollar -
    wire_price = price;
    if (side == "no")
        wire_price = 1.0 - price;
    end

    # buying YES and selling NO both rest on the bid; the other two on the ask -
    book_side = "ask";
    if (action == "buy" && side == "yes")
        book_side = "bid";
    end
    if (action == "sell" && side == "no")
        book_side = "bid";
    end

    return (book_side, wire_price);
end

"""
    _order_payload(order::MyKalshiLimitOrderModel) -> Dict{String,Any}

The JSON body of a limit order, as `CreateOrderV2Request`.

Six fields are required on every order — `ticker`, `side`, `count`, `price`,
`time_in_force`, and `self_trade_prevention_type` — and `count` and `price` go
as decimal strings, not numbers. There is no `action` and no `type`: the first
is folded into `side` by [`_book_side_and_price`](@ref), and the second exists
only on the response.
"""
function _order_payload(order::MyKalshiLimitOrderModel)::Dict{String,Any}

    # the order is mutable, so a field may have changed since the build method
    # checked it. Check every field again before anything is built from it -
    _assert_order(order);

    book_side, wire_price = _book_side_and_price(order.action, order.side, order.price);

    payload = Dict{String,Any}(
        "ticker" => order.ticker,
        "side" => book_side,
        "count" => _fixed_point_count(order.count),
        "price" => _fixed_point_dollars(wire_price),
        "time_in_force" => order.time_in_force,
        "self_trade_prevention_type" => order.self_trade_prevention_type,
    );

    # the optional fields, left out when they were not set -
    if (isnothing(order.client_order_id) == false)
        payload["client_order_id"] = order.client_order_id;
    end
    if (isnothing(order.expiration_time) == false)
        payload["expiration_time"] = order.expiration_time;
    end
    if (isnothing(order.post_only) == false)
        payload["post_only"] = order.post_only;
    end
    if (isnothing(order.reduce_only) == false)
        payload["reduce_only"] = order.reduce_only;
    end
    if (isnothing(order.order_group_id) == false)
        payload["order_group_id"] = order.order_group_id;
    end

    return payload;
end

"""
    _order_payload(order::MyKalshiMarketOrderModel) -> Dict{String,Any}

The JSON body of a market order, as `CreateOrderV2Request`.

The same six required fields as a limit order. The price is required here too —
the endpoint accepts no order without one — and it travels as the caller's
slippage cap. A `time_in_force` of `immediate_or_cancel` or `fill_or_kill` is
what makes it a market order rather than a resting one.

The `post_only` and `expiration_time` keys are not sent: both describe an order
that rests on the book, and a market order cannot rest.
"""
function _order_payload(order::MyKalshiMarketOrderModel)::Dict{String,Any}

    # as for a limit order: check again, because the order is mutable -
    _assert_order(order);

    book_side, wire_price = _book_side_and_price(order.action, order.side, order.price);

    payload = Dict{String,Any}(
        "ticker" => order.ticker,
        "side" => book_side,
        "count" => _fixed_point_count(order.count),
        "price" => _fixed_point_dollars(wire_price),
        "time_in_force" => order.time_in_force,
        "self_trade_prevention_type" => order.self_trade_prevention_type,
    );

    if (isnothing(order.client_order_id) == false)
        payload["client_order_id"] = order.client_order_id;
    end
    if (isnothing(order.reduce_only) == false)
        payload["reduce_only"] = order.reduce_only;
    end
    if (isnothing(order.order_group_id) == false)
        payload["order_group_id"] = order.order_group_id;
    end

    return payload;
end

"""
    _legacy_outcome_side(record::Dict) -> Union{Missing,String}

The contract an order is positioned for, `"yes"` or `"no"`, read from the two
deprecated fields of a legacy order record: `side`, the contract the order
names, and `action`, `"buy"` or `"sell"`.

Selling a contract is the same trade as buying the other one, and the exchange
reports every order as the buy. So a legacy record that says sell YES is an
order positioned for NO:

| legacy `action` | legacy `side` | positioned for |
| --- | --- | --- |
| `buy` | `yes` | `yes` |
| `sell` | `yes` | `no` |
| `buy` | `no` | `no` |
| `sell` | `no` | `yes` |

Reading `side` alone, which an earlier version did, puts every sell on the
wrong side of the book, and an [`amend`](@ref) of such an order would turn the
sell into a buy.

### Returns
- `missing` when the record carries no `side`. The value of `side` when the record carries no `action`.
"""
function _legacy_outcome_side(record::Dict)::Union{Missing,String}

    side = _as_string(_field(record, "side"));
    action = _as_string(_field(record, "action"));

    if (ismissing(side) == true || ismissing(action) == true)
        return side;
    end

    # a sell of one contract is a buy of the other -
    if (action == "sell" && side == "yes")
        return "no";
    end
    if (action == "sell" && side == "no")
        return "yes";
    end

    return side;
end

"""
    _order_from(record::Dict) -> Order

Build an [`Order`](@ref) from the order record of a response.

The response reports an order twice over: `outcome_side` is the contract the
order is positioned for, and `book_side` is where the order sits on the YES
book. The value `"yes"` goes with `"bid"` and `"no"` goes with `"ask"`, so either field
gives the other, and a record that carries only one of the two has the other
derived. A legacy record carries neither, and
[`_legacy_outcome_side`](@ref) reads the deprecated `side` and `action`.

Both prices come back on a V2 record. When only one does, the other is one
minus it, because the two contracts of a market split a dollar.
"""
function _order_from(record::Dict)::Order

    # an order with no identifier is reported with an empty one, because the
    # field of the Order is a String -
    order_id = _as_string(_field(record, "order_id"));
    if (ismissing(order_id) == true)
        order_id = "";
    end

    # the two readings of where the order sits. Each one fills in for the other -
    outcome_side = _as_string(_field(record, "outcome_side"));
    book_side = _as_string(_field(record, "book_side"));

    if (ismissing(outcome_side) == true && ismissing(book_side) == false)
        outcome_side = "yes";
        if (book_side == "ask")
            outcome_side = "no";
        end
    end
    if (ismissing(outcome_side) == true)
        outcome_side = _legacy_outcome_side(record);
    end
    if (ismissing(book_side) == true && ismissing(outcome_side) == false)
        book_side = "bid";
        if (outcome_side == "no")
            book_side = "ask";
        end
    end

    yes_price = _dollars_from(record, "yes_price", "yes_price_dollars");
    no_price = _dollars_from(record, "no_price", "no_price_dollars");

    # the two contracts of a market split a dollar, so either gives the other -
    if (ismissing(yes_price) == true && ismissing(no_price) == false)
        yes_price = 1.0 - no_price;
    end
    if (ismissing(no_price) == true && ismissing(yes_price) == false)
        no_price = 1.0 - yes_price;
    end

    # the price of the contract the order is positioned for -
    price = yes_price;
    if (ismissing(outcome_side) == false && outcome_side == "no")
        price = no_price;
    end

    # the rest of the fields, each under the name of the field it fills. Order
    # takes its twenty fields by position, in the order of this list, so the
    # names are what make the call that follows checkable -
    client_order_id = _as_string(_field(record, "client_order_id"));
    ticker = _as_string(_field(record, "ticker"));
    order_type = _as_string(_field(record, "type"));
    status = _as_string(_field(record, "status"));
    initial_count = _count_from(record, "count", "initial_count_fp");
    fill_count = _count_from(record, "fill_count", "fill_count_fp");
    remaining_count = _count_from(record, "remaining_count", "remaining_count_fp");
    taker_fill_cost = _dollars_from(record, "taker_fill_cost", "taker_fill_cost_dollars");
    maker_fill_cost = _dollars_from(record, "maker_fill_cost", "maker_fill_cost_dollars");
    taker_fees = _dollars_from(record, "taker_fees", "taker_fees_dollars");
    maker_fees = _dollars_from(record, "maker_fees", "maker_fees_dollars");
    created_time = _as_datetime(_field(record, "created_time"));
    last_update_time = _as_datetime(_field(record, "last_update_time"));
    expiration_time = _as_datetime(_field(record, "expiration_time"));

    return Order(order_id, client_order_id, ticker, outcome_side, book_side, order_type,
        status, initial_count, fill_count, remaining_count, yes_price, no_price, price,
        taker_fill_cost, maker_fill_cost, taker_fees, maker_fees, created_time,
        last_update_time, expiration_time);
end

"""
    _order_handler(model::Type, response::String) -> Order

The handler the trading verbs pass to [`api`](@ref). An order endpoint wraps its
record, e.g. `{"order": {...}}`, and this unwraps it into an [`Order`](@ref).
"""
function _order_handler(model::Type, response::String)::Order

    payload = JSON.parse(response);

    record = _nested(payload, "order");
    if (isempty(record) == true)
        record = _unwrap_single_object(payload);
    end

    return _order_from(record);
end

"""
    _orders_handler(model::Type, response::String) -> Vector{Order}

The handler for the batch endpoints, which return an array of order records.
"""
function _orders_handler(model::Type, response::String)::Vector{Order}

    payload = JSON.parse(response);

    orders = Order[];
    for record ∈ _records(payload, "orders")
        if (isa(record, Dict) == true)
            push!(orders, _order_from(record));
        end
    end

    return orders;
end

"""
    _order_id_of(order) -> String

The identifier of an order, from an [`Order`](@ref) or from a string, so the
verbs take either.
"""
_order_id_of(order::Order) = order.order_id;
_order_id_of(order::AbstractString) = String(order);

"""
    _amend_payload(ticker::String, action::String, side::String, price::Float64,
        count::Float64) -> Dict{String,Any}

The body of an `AmendOrderV2Request`: the ticker, the side of the YES book, the
YES price, and the count. The `action`, `side`, and `price` arguments describe the order the
way a caller says it, as a buy or a sell of the YES or the NO contract at the
price of that contract, and [`_book_side_and_price`](@ref) translates them.

### Throws
- `ArgumentError`: when `ticker` is empty, when `action` or `side` is not one of its two values, when `price` is not a price in dollars, or when `count` is not a positive multiple of `0.01`.
"""
function _amend_payload(ticker::String, action::String, side::String, price::Float64,
    count::Float64)::Dict{String,Any}

    _assert_text(ticker, "ticker", "amend");
    _assert_one_of(action, ["buy", "sell"], "action", "amend");
    _assert_one_of(side, ["yes", "no"], "side", "amend");
    _assert_price(price, "price", "amend");
    _assert_count(count, "count", "amend");

    book_side, wire_price = _book_side_and_price(action, side, price);

    # all four, on every amend: there is no amend-the-price-only request -
    return Dict{String,Any}(
        "ticker" => ticker,
        "side" => book_side,
        "price" => _fixed_point_dollars(wire_price),
        "count" => _fixed_point_count(count),
    );
end

"""
    _amend(client::KalshiClient, order_id::String, ticker::String, action::String,
        side::String, price::Float64, count::Float64,
        subaccount::Union{Nothing,Int64}) -> Order

Send an `AmendOrderV2Request`. Both [`amend`](@ref) methods come through here,
and [`_amend_payload`](@ref) builds the body of the request.
"""
function _amend(client::KalshiClient, order_id::String, ticker::String, action::String,
    side::String, price::Float64, count::Float64,
    subaccount::Union{Nothing,Int64})::Order

    payload = _amend_payload(ticker, action, side, price, count);

    model = build(MyKalshiAmendOrderEndpointModel, (order_id = order_id,
        subaccount = subaccount, payload = payload));

    return api(client, model; handler = _order_handler);
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    submit(client::KalshiClient, order::AbstractKalshiOrderModel;
        subaccount::Union{Nothing,Int64} = nothing) -> Order

Place one order and return it as the exchange reports it.

**This spends money.** On the production exchange a filled order is a real
position in a real contract. Develop against the demo exchange, and prefer a
read-only API key for anything that is not trading.

## The YES-side restatement

You say what you mean as a buy or a sell of the YES or the NO contract. The
endpoint quotes every market from the YES leg only, as a bid or an ask, and this
package translates in exactly one place:

| what you mean | wire `side` | wire `price` |
| --- | --- | --- |
| buy YES at P | `bid` | P |
| sell YES at P | `ask` | P |
| buy NO at P | `ask` | 1 - P |
| sell NO at P | `bid` | 1 - P |

So buying NO at `0.58` and selling YES at `0.42` are the same order, and the
exchange cannot tell them apart. The returned [`Order`](@ref) reports both
readings: `outcome_side` is the contract you are positioned for, `book_side` is
where the order sits on the YES book, and `price` is the price of the
`outcome_side` contract.

A sell comes back restated as the buy of the other contract. An order placed as
sell YES at `0.42` returns with `outcome_side = "no"`, `book_side = "ask"`,
`yes_price = 0.42`, and `price = 0.58`.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `order::AbstractKalshiOrderModel`: the order. See [`MyKalshiLimitOrderModel`](@ref) and [`MyKalshiMarketOrderModel`](@ref).
- `subaccount::Union{Nothing,Int64}`: the subaccount to trade in, when your account has more than one.
- `exit_trigger::Union{Nothing,AbstractDict}`: a take-profit and stop-loss bracket to attach to the order, as a dictionary with the key `"take_profit_price"`, the key `"stop_loss_price"`, or both. Each price is a YES price in dollars written as text, e.g. `"0.8000"`. An order with a bracket goes to the `POST /portfolio/events/orders/with_exit_trigger` endpoint. Leave the keyword out for an order with no bracket.

### Returns
- `Order`: the order as the exchange accepted it, with its `order_id` and its `status`.

### Throws
- `KalshiError`: when the exchange refuses the order, e.g. for insufficient balance or a closed market.
- `ArgumentError`: when a field of the order was changed to a value the `build` method would have refused, when a price needs more than four decimal places, or when a count is finer than a hundredth of a contract.

### Example
```julia
client = load_client();

# a limit order well below the market, so it rests rather than filling
order = submit(client, build(MyKalshiLimitOrderModel, (ticker = "KXBTCD-26DEC31-T100000",
    action = "buy", side = "yes", count = 1.0, price = 0.05)));

cancel(client, order);

# the same order with a bracket: sell when the YES price reaches 0.80 or 0.02
order = submit(client, build(MyKalshiLimitOrderModel, (ticker = "KXBTCD-26DEC31-T100000",
    action = "buy", side = "yes", count = 1.0, price = 0.05));
    exit_trigger = Dict("take_profit_price" => "0.8000", "stop_loss_price" => "0.0200"));
```
"""
function submit(client::KalshiClient, order::AbstractKalshiOrderModel;
    subaccount::Union{Nothing,Int64} = nothing,
    exit_trigger::Union{Nothing,AbstractDict} = nothing)::Order

    payload = _order_payload(order);
    if (isnothing(subaccount) == false)
        payload["subaccount"] = subaccount;
    end

    # an order with a take-profit and stop-loss bracket goes to its own endpoint,
    # with the bracket in the body beside the order -
    if (isnothing(exit_trigger) == false)
        payload["exit_trigger"] = exit_trigger;
        bracket_model = build(MyKalshiCreateOrderWithExitTriggerEndpointModel, (payload = payload,));

        return api(client, bracket_model; handler = _order_handler);
    end

    model = build(MyKalshiCreateOrderEndpointModel, (payload = payload,));

    return api(client, model; handler = _order_handler);
end

"""
    submit(client::KalshiClient, orders::AbstractVector{<:AbstractKalshiOrderModel};
        subaccount::Union{Nothing,Int64} = nothing) -> Vector{Order}

Place several orders in one request and return them as the exchange reports
them. One request rather than several means the orders arrive together, which
matters when they are two legs of the same idea.

**This spends money.** See the single order method above.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `orders::AbstractVector{<:AbstractKalshiOrderModel}`: the orders.
- `subaccount::Union{Nothing,Int64}`: the subaccount to trade in, when your account has more than one.

### Returns
- `Vector{Order}`: one order per order sent, in the order they were sent.

### Throws
- `KalshiError`: when the exchange refuses the batch.
- `ArgumentError`: when `orders` is empty, when a price needs more than four decimal places, or when a count is finer than a hundredth of a contract.
"""
function submit(client::KalshiClient, orders::AbstractVector{<:AbstractKalshiOrderModel};
    subaccount::Union{Nothing,Int64} = nothing)::Vector{Order}

    if (isempty(orders) == true)
        throw(ArgumentError("submit was given no orders to place."));
    end

    payload = Dict{String,Any}("orders" => [_order_payload(o) for o ∈ orders]);
    if (isnothing(subaccount) == false)
        payload["subaccount"] = subaccount;
    end

    model = build(MyKalshiBatchCreateOrdersEndpointModel, (payload = payload,));

    return api(client, model; handler = _orders_handler);
end

"""
    cancel(client::KalshiClient, order::Union{Order,AbstractString};
        market_ticker::Union{Nothing,String} = nothing,
        subaccount::Union{Nothing,Int64} = nothing) -> Order

Cancel one resting order. Takes an [`Order`](@ref) or an order identifier.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `order::Union{Order,AbstractString}`: the order, or its identifier.
- `market_ticker::Union{Nothing,String}`: the market of the order, which the exchange uses to find it faster.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one.

### Returns
- `Order`: the order as it stands after the cancel, with its remaining count.

### Throws
- `KalshiError`: when the order does not exist, or has already filled or been cancelled.
"""
function cancel(client::KalshiClient, order::Union{Order,AbstractString};
    market_ticker::Union{Nothing,String} = nothing,
    subaccount::Union{Nothing,Int64} = nothing)::Order

    model = build(MyKalshiCancelOrderEndpointModel, (order_id = _order_id_of(order),
        market_ticker = market_ticker, subaccount = subaccount));

    return api(client, model; handler = _order_handler);
end

"""
    cancelall(client::KalshiClient; subaccount::Union{Nothing,Int64} = nothing) -> DataFrame

Cancel every resting order of the account.

This is deliberately a separate verb rather than a method of [`cancel`](@ref)
with no order: cancelling everything is not something to reach by leaving an
argument out.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `subaccount::Union{Nothing,Int64}`: the subaccount to clear, when your account has more than one.

### Returns
- `DataFrame`: what the exchange reported about the cancel.

### Throws
- `KalshiError`: when the exchange refuses the request.
"""
function cancelall(client::KalshiClient;
    subaccount::Union{Nothing,Int64} = nothing)::DataFrame

    model = build(MyKalshiCancelAllOrdersEndpointModel, (subaccount = subaccount,));

    return api(client, model);
end

"""
    amend(client::KalshiClient, order::Order; price::Float64, count::Float64,
        subaccount::Union{Nothing,Int64} = nothing) -> Order

Change the price and the size of a resting order, given the order itself.

**An amend replaces all four of ticker, side, price and count.** There is no
request that changes the price alone, so both `price` and `count` are required:
leaving `count` out would not hold the size, it would have no shape to send. The
ticker and the side come off the `order`, which is why this method needs only
the two.

An amend cannot move an order between YES and NO. To change which contract you
hold, cancel and place a new order.

An amend that raises the size, or improves the price, loses the order's place in
the queue, because the exchange treats it as a new order at that price. An
amend that only lowers the size keeps the place. [`decrease`](@ref) is the verb
for the second case, and it says so in its name.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `order::Order`: the order to amend, as [`submit`](@ref) returned it.
- `price::Float64`: the new price in dollars, for the contract the order is positioned for. Required.
- `count::Float64`: the new number of contracts. Required.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one.

### Returns
- `Order`: the order as it stands after the amend.

### Throws
- `UndefKeywordError`: when `price` or `count` is left out.
- `ArgumentError`: when the order carries no ticker or side to amend against, when `price` is not a price in dollars, or when `count` is not a positive multiple of `0.01`.
- `KalshiError`: when the exchange refuses the amend.

### Example
```julia
order = submit(client, build(MyKalshiLimitOrderModel, (ticker = ticker,
    action = "buy", side = "no", count = 10.0, price = 0.30)));

# move it to 0.28, same size. 0.28 is a NO price, as the original was
order = amend(client, order; price = 0.28, count = 10.0);
```
"""
function amend(client::KalshiClient, order::Order; price::Float64, count::Float64,
    subaccount::Union{Nothing,Int64} = nothing)::Order

    if (ismissing(order.ticker) == true)
        throw(ArgumentError("amend needs the ticker of the order, and this Order " *
            "carries none. Pass the order id and ticker = ... instead."));
    end
    if (ismissing(order.outcome_side) == true)
        throw(ArgumentError("amend needs the side of the order, and this Order " *
            "carries none. Pass the order id and action/side instead."));
    end

    # an Order is always reported as the buy of its outcome_side contract, so
    # "buy" of outcome_side puts the amended order on the book side the order
    # already has, and reads price as the price of that same contract -
    return _amend(client, _order_id_of(order), order.ticker, "buy", order.outcome_side,
        price, count, subaccount);
end

"""
    amend(client::KalshiClient, order_id::AbstractString; ticker::String,
        action::String, side::String, price::Float64, count::Float64,
        subaccount::Union{Nothing,Int64} = nothing) -> Order

Change the price and the size of a resting order, given its identifier.

**An amend replaces all four of ticker, side, price and count**, and an order id
carries none of them, so all five keywords are required here. The method above
takes an [`Order`](@ref) and reads the ticker and the side off it instead.

An amend cannot move an order between YES and NO: the `action` and `side` you
pass must describe the order as it was placed.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `order_id::AbstractString`: the identifier the exchange gave the order.
- `ticker::String`: the market of the order. Required.
- `action::String`: `"buy"` or `"sell"`, as the order was placed. Required.
- `side::String`: `"yes"` or `"no"`, as the order was placed. Required.
- `price::Float64`: the new price in dollars, for the contract named by `side`. Required.
- `count::Float64`: the new number of contracts. Required.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one.

### Returns
- `Order`: the order as it stands after the amend.

### Throws
- `UndefKeywordError`: when any of the five required keywords is left out.
- `ArgumentError`: when `action` or `side` is not one of its two values, when `price` is not a price in dollars, or when `count` is not a positive multiple of `0.01`.
- `KalshiError`: when the exchange refuses the amend.
"""
function amend(client::KalshiClient, order_id::AbstractString; ticker::String,
    action::String, side::String, price::Float64, count::Float64,
    subaccount::Union{Nothing,Int64} = nothing)::Order

    return _amend(client, String(order_id), ticker, action, side, price, count, subaccount);
end

"""
    decrease(client::KalshiClient, order::Union{Order,AbstractString};
        reduce_by::Union{Nothing,Float64} = nothing,
        reduce_to::Union{Nothing,Float64} = nothing,
        market_ticker::Union{Nothing,String} = nothing,
        subaccount::Union{Nothing,Int64} = nothing) -> Order

Reduce the remaining size of a resting order, keeping its place in the queue.

**Exactly one of `reduce_by` and `reduce_to` must be given.** They are two ways
to say a size, and they differ when the order has partly filled since you last
looked: `reduce_by = 3.0` takes three contracts off whatever is left, while
`reduce_to = 3.0` leaves three. Naming both would be two answers to one
question, and naming neither is not a decrease.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host.
- `order::Union{Order,AbstractString}`: the order, or its identifier.
- `reduce_by::Union{Nothing,Float64}`: the number of contracts to take off the order.
- `reduce_to::Union{Nothing,Float64}`: the number of contracts to leave on the order.
- `market_ticker::Union{Nothing,String}`: the market of the order, which the exchange uses to find it faster. Taken from the `order` when one was given.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one.

### Returns
- `Order`: the order as it stands after the decrease.

### Throws
- `ArgumentError`: when neither or both of `reduce_by` and `reduce_to` is given, or when the one given is not a positive multiple of `0.01`.
- `KalshiError`: when the exchange refuses the request.

### Example
```julia
# take 5 contracts off, keeping our place in the queue
order = decrease(client, order; reduce_by = 5.0);

# or leave exactly 5 on, however much has filled since
order = decrease(client, order; reduce_to = 5.0);
```
"""
function decrease(client::KalshiClient, order::Union{Order,AbstractString};
    reduce_by::Union{Nothing,Float64} = nothing,
    reduce_to::Union{Nothing,Float64} = nothing,
    market_ticker::Union{Nothing,String} = nothing,
    subaccount::Union{Nothing,Int64} = nothing)::Order

    if (isnothing(reduce_by) == true && isnothing(reduce_to) == true)
        throw(ArgumentError("decrease needs exactly one of reduce_by or reduce_to, and " *
            "it was given neither. To remove the whole order, use cancel."));
    end
    if (isnothing(reduce_by) == false && isnothing(reduce_to) == false)
        throw(ArgumentError("decrease needs exactly one of reduce_by or reduce_to, and " *
            "it was given both. reduce_by takes contracts off; reduce_to leaves that many."));
    end

    payload = Dict{String,Any}();
    if (isnothing(reduce_by) == false)
        payload["reduce_by"] = _fixed_point_count(reduce_by);
    else
        payload["reduce_to"] = _fixed_point_count(reduce_to);
    end

    # the ticker is on the Order already, so there is no reason to ask for it again -
    ticker = market_ticker;
    if (isnothing(ticker) == true && isa(order, Order) == true &&
        ismissing(order.ticker) == false)
        ticker = order.ticker;
    end
    if (isnothing(ticker) == false)
        payload["market_ticker"] = ticker;
    end

    model = build(MyKalshiDecreaseOrderEndpointModel, (order_id = _order_id_of(order),
        subaccount = subaccount, payload = payload));

    return api(client, model; handler = _order_handler);
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
