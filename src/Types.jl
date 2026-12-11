# =============================================================================
# KalshiSDK | the types
# =============================================================================
# The client, the error types, the abstract hierarchy that `url` and `api`
# dispatch on, the order models, and one endpoint model per endpoint.
#
# Every model has an empty constructor, e.g. MyKalshiGetMarketEndpointModel(),
# and is made with a build(...) method from src/Factory.jl, which fills in the
# fields from a NamedTuple and checks every value.
#
# A required field of an endpoint model is typed directly, e.g. ticker::String.
# An optional field is typed Union{Nothing,T}. The build method sets an optional
# field to nothing when the data leaves its key out, and a field that is nothing
# is left out of the query string, so the exchange applies its own default.
# =============================================================================
# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #

# === CONSTANTS BELOW HERE =================================================== #
"""
    KALSHI_TIME_IN_FORCE

The values `time_in_force` takes on an order, which decide how long the order
lives and whether it may rest on the book at all.

- `"good_till_canceled"`: rest on the book until it fills, you cancel it, or the market closes. This is what a limit order means by default.
- `"immediate_or_cancel"`: fill whatever the book offers right now, and cancel the rest. A partial fill is a normal outcome.
- `"fill_or_kill"`: fill the whole order right now, or none of it. The order never rests.

The last two never rest, so they are the two a market order may use. See
[`MyKalshiLimitOrderModel`](@ref) and [`MyKalshiMarketOrderModel`](@ref).
"""
const KALSHI_TIME_IN_FORCE = ["fill_or_kill", "good_till_canceled", "immediate_or_cancel"];

"""
    KALSHI_SELF_TRADE_PREVENTION

The values `self_trade_prevention_type` takes on an order, which decide what
happens when one of your orders would trade against another of your own.

- `"taker_at_cross"`: the incoming order is cancelled where it would cross your own resting order. The resting order keeps its place.
- `"maker"`: your resting order is cancelled instead, and the incoming one trades.

Self-trading is worth preventing even when it is not an error: a wash trade pays
fees on both legs and moves no position.
"""
const KALSHI_SELF_TRADE_PREVENTION = ["maker", "taker_at_cross"];

# === CONSTANTS ABOVE HERE =================================================== #

# === THE ABSTRACT HIERARCHY BELOW HERE ====================================== #
"""
    AbstractKalshiEndpointModel

The root of every endpoint model in this package. [`url`](@ref) and [`api`](@ref)
dispatch on this type, so a model of any endpoint can be passed to either.

The tree below it follows the domains of the Kalshi API:

```
AbstractKalshiEndpointModel
├── AbstractKalshiExchangeEndpointModel      status, schedule, fees
├── AbstractKalshiMarketDataEndpointModel    public data
│   ├── AbstractKalshiMarketEndpointModel        markets, books, trades, candles
│   ├── AbstractKalshiEventEndpointModel         events, series, forecasts
│   └── AbstractKalshiHistoricalEndpointModel    the settled archive
├── AbstractKalshiPortfolioEndpointModel     balance, positions, fills
└── AbstractKalshiTradingEndpointModel       orders
```

Dispatching on a branch rather than on a concrete model is how you write
something that applies to a whole domain. A function that logs every public data
request takes an `AbstractKalshiMarketDataEndpointModel`, and picks up a new
market endpoint without being changed.
"""
abstract type AbstractKalshiEndpointModel end

"""
    AbstractKalshiExchangeEndpointModel <: AbstractKalshiEndpointModel

Endpoints that read the state of the exchange itself: whether it trades, when it
trades, and what it charges. None of them takes a ticker.
"""
abstract type AbstractKalshiExchangeEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiMarketDataEndpointModel <: AbstractKalshiEndpointModel

Endpoints that read public market data. These need a valid key, because Kalshi
signs every request, but they read nothing specific to your account.
"""
abstract type AbstractKalshiMarketDataEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiMarketEndpointModel <: AbstractKalshiMarketDataEndpointModel

Endpoints that read markets: the contracts on offer, the resting orders behind
each one, the trades that have printed, and the price history.
"""
abstract type AbstractKalshiMarketEndpointModel <: AbstractKalshiMarketDataEndpointModel end

"""
    AbstractKalshiEventEndpointModel <: AbstractKalshiMarketDataEndpointModel

Endpoints that read the structure around markets: events, which group the
markets that settle on one question, series, which group events that repeat, and
the forecast history of an event.
"""
abstract type AbstractKalshiEventEndpointModel <: AbstractKalshiMarketDataEndpointModel end

"""
    AbstractKalshiHistoricalEndpointModel <: AbstractKalshiMarketDataEndpointModel

Endpoints that read Kalshi's archive of settled markets, which is served
separately from the live exchange.

The archive holds markets, trades, and candlesticks. It does not hold order
books: there is no endpoint, here or anywhere, that returns the book of a market
as it stood in the past. A book that was not recorded at the time is gone.
"""
abstract type AbstractKalshiHistoricalEndpointModel <: AbstractKalshiMarketDataEndpointModel end

"""
    AbstractKalshiPortfolioEndpointModel <: AbstractKalshiEndpointModel

Endpoints that read your own account: the cash balance, the positions, the
fills, and the settlements.
"""
abstract type AbstractKalshiPortfolioEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiTradingEndpointModel <: AbstractKalshiEndpointModel

Endpoints that read, place, change, or cancel an order.

The write endpoints under this type are the only ones in the package that can
spend money. [`submit`](@ref), [`cancel`](@ref), and [`amend`](@ref) are the
verbs that drive them; you rarely build these models yourself.
"""
abstract type AbstractKalshiTradingEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiOrderModel

The root of the order models. An order model says what to trade, and
[`submit`](@ref) turns it into a request. It is a separate root from
`AbstractKalshiEndpointModel` because an order is a payload, not an endpoint:
the same order goes to the single order endpoint or the batch one depending on
how you submit it.
"""
abstract type AbstractKalshiOrderModel end

# === THE ABSTRACT HIERARCHY ABOVE HERE ====================================== #

# === THE CLIENT AND THE ERRORS BELOW HERE =================================== #
"""
    KalshiClient

Holds the credentials and the hosts of one Kalshi account. Build one with
[`load_client`](@ref) and pass it to [`url`](@ref), [`api`](@ref), the trading
verbs, and [`connect_market_stream`](@ref).

Kalshi does not carry credentials in a URL. It signs each request with the
private key, so the client holds the path to the key rather than a secret
string, and the signing happens in `api`.

### Fields
- `base_url::String`: the REST host, e.g. `"https://external-api.demo.kalshi.co"`, without a trailing slash.
- `stream_url::String`: the websocket host, e.g. `"wss://external-api-ws.demo.kalshi.co"`.
- `key_id::String`: the identifier of your API key, sent in the `KALSHI-ACCESS-KEY` header.
- `private_key_path::String`: the path to the PEM file holding the private key of that key pair.
- `keytype::Symbol`: `:ed25519` or `:rsa`. The value `:detect` asks `openssl` on the first signature and is then replaced.

### Constructors
- `KalshiClient(base_url, stream_url, key_id, private_key_path, keytype)`: returns a new `KalshiClient`.
"""
mutable struct KalshiClient

    # data about the connection -
    base_url::String
    stream_url::String

    # data about the user -
    key_id::String
    private_key_path::String
    keytype::Symbol

    # methods -
    function KalshiClient(base_url::String, stream_url::String, key_id::String,
        private_key_path::String, keytype::Symbol)

        # the host, the key id, and the path to the key must each hold text -
        required = [(base_url, "base_url"), (key_id, "key_id"),
            (private_key_path, "private_key_path")];
        for (value, field) ∈ required
            if (isempty(strip(value)) == true)
                throw(ArgumentError("KalshiClient needs the $(field) field: it is required, " *
                    "and it is blank."));
            end
        end

        # a key we cannot find is worth catching here, not inside the first signature -
        if (isfile(private_key_path) == false)
            throw(ArgumentError("KalshiClient cannot find a private key at $(private_key_path)."));
        end

        return new(rstrip(base_url, '/'), rstrip(stream_url, '/'), key_id,
            private_key_path, keytype);
    end
end

"""
    Base.show(io::IO, client::KalshiClient)

Print a client without printing its `key_id`.

A `KalshiClient` is the kind of value that ends up rendered by accident: `@show
client` while working, a client interpolated into a log line, or a stack frame
in an error that carries its arguments. The default `show` for a struct prints
every field, so each of those paths writes the API key identifier somewhere it
was never meant to go — and a log file or a pasted stack trace outlives the
session it came from. The key is reachable as `client.key_id` when something
genuinely needs it, such as building the `KALSHI-ACCESS-KEY` header; it simply
never arrives there by default.

See [`hidesignature`](@ref) and `_redact_credentials` for the same guarantee
applied to headers and to already rendered text.
"""
function Base.show(io::IO, client::KalshiClient)
    print(io, "KalshiClient(base_url = \"", client.base_url,
        "\", stream_url = \"", client.stream_url,
        "\", key_id = <key>, private_key_path = \"", client.private_key_path,
        "\", keytype = :", client.keytype, ")");
end

function Base.show(io::IO, ::MIME"text/plain", client::KalshiClient)
    show(io, client);
end

"""
    KalshiError <: Exception

Thrown when the exchange refuses a request. [`api`](@ref) throws this for any
status outside the range 200 to 299.

### Fields
- `status::Int`: the HTTP status, e.g. `401` or `429`.
- `code::Union{Nothing,String}`: Kalshi's own error code, e.g. `"missing_parameters"`, when the body carries one.
- `message::String`: Kalshi's description of the problem, or the raw body when it is not JSON.
- `body::String`: the response body, kept whole so nothing is lost.

### The statuses worth recognising
- `401`: the signature was rejected. Usually a key made for the other environment, or a system clock more than a few seconds out, since the timestamp is part of the signed text.
- `400`: a parameter was missing or malformed.
- `404`: the ticker or the order does not exist.
- `429`: you are over the rate limit. `api` sends the request up to five times, with an increasing wait between the attempts, before it throws.
"""
struct KalshiError <: Exception

    # data -
    status::Int
    code::Union{Nothing,String}
    message::String
    body::String
end

function Base.showerror(io::IO, e::KalshiError)

    print(io, "KalshiError(", e.status);
    if (isnothing(e.code) == false)
        print(io, ", ", e.code);
    end
    print(io, "): ", e.message);

    return nothing;
end

"""
    KalshiSequenceError <: Exception

Handed to the [`on_sequence_gap`](@ref) callbacks of a stream when a sequence
number does not follow the one before it. The stream does not throw this error:
it reports the gap, asks the exchange for a fresh snapshot, and keeps running.

Every websocket message carries a `seq` that counts the messages of one
subscription. A gap means a message was lost, and the local order book built
from those messages is wrong from that point on. It stays wrong, silently,
because each later delta assumes a state you no longer have.

This is the error to treat as data rather than as a failure: the gap is a fact
about your recording, and it belongs in the dataset. The stream recovers by
asking for a fresh snapshot, and a recorder should mark the affected span.

### Fields
- `channel::String`: the channel the gap appeared on, e.g. `"orderbook_delta"`.
- `sid::Int`: the subscription the sequence belongs to.
- `expected::Int`: the sequence number that should have arrived.
- `received::Int`: the sequence number that did arrive.
"""
struct KalshiSequenceError <: Exception

    # data -
    channel::String
    sid::Int
    expected::Int
    received::Int
end

function Base.showerror(io::IO, e::KalshiSequenceError)

    print(io, "KalshiSequenceError on ", e.channel, " (sid ", e.sid, "): expected seq ",
        e.expected, ", received ", e.received, ". The local book is stale until a ",
        "snapshot arrives.");

    return nothing;
end

"""
    Order

One order as the exchange reports it. Returned by [`submit`](@ref),
[`amend`](@ref), and [`cancel`](@ref).

The exchange quotes an order from two directions at once, and both are kept:
`outcome_side` is the contract the order is positioned for, YES or NO, and
`book_side` is where the order sits on the YES book, `"bid"` or `"ask"`. They
are two readings of one fact — `"bid"` is `"yes"`, `"ask"` is `"no"` — and the
table in [`submit`](@ref) is where the translation is written down.

Prices are in dollars, as everywhere in this package: a contract at 42 cents is
`0.42`. Both sides' prices are reported, and they sum to one.

A sell comes back restated as the buy of the other contract. An order placed as
sell YES at `0.42` returns with `outcome_side = "no"`, `book_side = "ask"`,
`yes_price = 0.42`, and `price = 0.58`. The `price` field is
therefore the price you named for a buy, and one minus the price you named for a
sell.

### Fields
- `order_id::String`: the identifier the exchange gave the order. Empty when the record carried none.
- `client_order_id::Union{Missing,String}`: the identifier you gave it, when you gave one.
- `ticker::Union{Missing,String}`: the market.
- `outcome_side::Union{Missing,String}`: `"yes"` or `"no"`, the contract this order is positioned for.
- `book_side::Union{Missing,String}`: `"bid"` or `"ask"`, where the order sits on the YES book.
- `order_type::Union{Missing,String}`: `"limit"` or `"market"`.
- `status::Union{Missing,String}`: e.g. `"resting"`, `"executed"`, `"canceled"`.
- `initial_count::Union{Missing,Float64}`: the number of contracts the order was placed for.
- `fill_count::Union{Missing,Float64}`: the number filled so far.
- `remaining_count::Union{Missing,Float64}`: the number still resting.
- `yes_price::Union{Missing,Float64}`: the order's price for the YES contract, in dollars.
- `no_price::Union{Missing,Float64}`: the order's price for the NO contract, in dollars. One minus `yes_price`.
- `price::Union{Missing,Float64}`: the price of the `outcome_side` contract. **Derived, not sent by the exchange:** it is `yes_price` when `outcome_side` is `"yes"`, and `no_price` when `outcome_side` is `"no"`. An order placed as buy NO at `0.58` reports `price = 0.58`, not its YES restatement `0.42`.
- `taker_fill_cost::Union{Missing,Float64}`: what the taker side of the fills cost, in dollars.
- `maker_fill_cost::Union{Missing,Float64}`: what the maker side of the fills cost, in dollars.
- `taker_fees::Union{Missing,Float64}`: the fees paid on the taker fills, in dollars.
- `maker_fees::Union{Missing,Float64}`: the fees paid on the maker fills, in dollars.
- `created_time::Union{Missing,DateTime}`: when the exchange accepted the order, in UTC.
- `last_update_time::Union{Missing,DateTime}`: when the order last changed, in UTC.
- `expiration_time::Union{Missing,DateTime}`: when the order expires, in UTC, when it expires at all.
"""
struct Order

    # data -
    order_id::String
    client_order_id::Union{Missing,String}
    ticker::Union{Missing,String}
    outcome_side::Union{Missing,String}
    book_side::Union{Missing,String}
    order_type::Union{Missing,String}
    status::Union{Missing,String}
    initial_count::Union{Missing,Float64}
    fill_count::Union{Missing,Float64}
    remaining_count::Union{Missing,Float64}
    yes_price::Union{Missing,Float64}
    no_price::Union{Missing,Float64}
    price::Union{Missing,Float64}
    taker_fill_cost::Union{Missing,Float64}
    maker_fill_cost::Union{Missing,Float64}
    taker_fees::Union{Missing,Float64}
    maker_fees::Union{Missing,Float64}
    created_time::Union{Missing,DateTime}
    last_update_time::Union{Missing,DateTime}
    expiration_time::Union{Missing,DateTime}
end

# === THE CLIENT AND THE ERRORS ABOVE HERE =================================== #

# === THE ORDER MODELS BELOW HERE ============================================ #
"""
    mutable struct MyKalshiLimitOrderModel <: AbstractKalshiOrderModel

An order to buy or sell contracts at a price, or better. It rests on the book
until it fills, you cancel it, or the market closes.

Prices are in dollars, as everywhere in this package: a contract at 42 cents is
`0.42`. The `build` method rejects a price outside the open interval from zero
to one, which catches a price given in cents.

You say `action` and `side` as a buy or a sell of the YES or the NO contract,
which is how a prediction market reads. The endpoint quotes every market from
the YES side instead, and [`submit`](@ref) carries the table that translates
between the two.

### Fields
- `ticker::String`: the market, e.g. `"KXBTCD-26DEC31-T100000"`.
- `action::String`: `"buy"` or `"sell"`.
- `side::String`: `"yes"` or `"no"`, which of the two contracts of the market.
- `count::Float64`: the number of contracts. Fractional contracts are allowed, down to `0.01`.
- `price::Float64`: the limit price in dollars, strictly between `0.0` and `1.0`, for the contract named by `side`.
- `time_in_force::String`: how long the order lives, one of [`KALSHI_TIME_IN_FORCE`](@ref). Defaults to `"good_till_canceled"`, which rests the order until the market closes.
- `self_trade_prevention_type::String`: what happens when this order would trade against your own, one of [`KALSHI_SELF_TRADE_PREVENTION`](@ref). Defaults to `"taker_at_cross"`.
- `client_order_id::Union{Nothing,String}`: your own identifier for the order. Optional, and the way to make a retry safe.
- `expiration_time::Union{Nothing,Int64}`: when the order expires, as a unix timestamp in seconds. Optional.
- `post_only::Union{Nothing,Bool}`: whether to cancel the order instead of letting it cross the spread. Optional.
- `reduce_only::Union{Nothing,Bool}`: whether the order may only reduce a position you already hold, never open or flip one. Optional.
- `order_group_id::Union{Nothing,String}`: the group the order belongs to, for cancelling several together. Optional.

### Constructors
- `MyKalshiLimitOrderModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiLimitOrderModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiLimitOrderModel <: AbstractKalshiOrderModel

    # data -
    ticker::String
    action::String
    side::String
    count::Float64
    price::Float64
    time_in_force::String
    self_trade_prevention_type::String

    # optional -
    client_order_id::Union{Nothing,String}
    expiration_time::Union{Nothing,Int64}
    post_only::Union{Nothing,Bool}
    reduce_only::Union{Nothing,Bool}
    order_group_id::Union{Nothing,String}

    # methods -
    MyKalshiLimitOrderModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiMarketOrderModel <: AbstractKalshiOrderModel

An order to take whatever the book offers right now, up to a price you are
willing to pay. It fills against the resting orders immediately, and whatever
does not fill is cancelled rather than rested.

**This takes a price, and the price is required.** The endpoint requires a price
on every order it accepts, so an order with no price at all cannot be expressed
against this API. `price` is therefore the worst price you will accept — your
slippage cap — and not the price you expect to pay. You pay what the book
charges, which on a thin market can be anywhere between the touch and your cap.
Set it to the furthest you would still want the fill.

### Fields
- `ticker::String`: the market, e.g. `"KXBTCD-26DEC31-T100000"`.
- `action::String`: `"buy"` or `"sell"`.
- `side::String`: `"yes"` or `"no"`, which of the two contracts of the market.
- `count::Float64`: the number of contracts. Fractional contracts are allowed, down to `0.01`.
- `price::Float64`: the worst acceptable price in dollars, for the contract named by `side`. **Required**, and a cap rather than an expectation.
- `time_in_force::String`: `"immediate_or_cancel"` or `"fill_or_kill"`, the two that never rest. Defaults to the former, which allows a partial fill.
- `self_trade_prevention_type::String`: what happens when this order would trade against your own, one of [`KALSHI_SELF_TRADE_PREVENTION`](@ref). Defaults to `"taker_at_cross"`.
- `client_order_id::Union{Nothing,String}`: your own identifier for the order. Optional, and the way to make a retry safe.
- `reduce_only::Union{Nothing,Bool}`: whether the order may only reduce a position you already hold, never open or flip one. Optional.
- `order_group_id::Union{Nothing,String}`: the group the order belongs to, for cancelling several together. Optional.

`post_only` and `expiration_time` are absent on purpose: both describe an order
that rests, and this one cannot.

### Constructors
- `MyKalshiMarketOrderModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiMarketOrderModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiMarketOrderModel <: AbstractKalshiOrderModel

    # data -
    ticker::String
    action::String
    side::String
    count::Float64
    price::Float64
    time_in_force::String
    self_trade_prevention_type::String

    # optional -
    client_order_id::Union{Nothing,String}
    reduce_only::Union{Nothing,Bool}
    order_group_id::Union{Nothing,String}

    # methods -
    MyKalshiMarketOrderModel() = new(); # empty, the build method sets the fields
end

# === THE ORDER MODELS ABOVE HERE ============================================ #

# === EXCHANGE ENDPOINT MODELS BELOW HERE ================================== #

"""
    mutable struct MyKalshiGetExchangeStatusEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /exchange/status` endpoint.
This endpoint returns whether the exchange and the trading engine are currently active.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetExchangeStatusEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetExchangeStatusEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetExchangeStatusEndpointModel <: AbstractKalshiExchangeEndpointModel

    # methods -
    MyKalshiGetExchangeStatusEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetExchangeScheduleEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /exchange/schedule` endpoint.
This endpoint returns the standard trading hours of the exchange, and any maintenance windows.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetExchangeScheduleEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetExchangeScheduleEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetExchangeScheduleEndpointModel <: AbstractKalshiExchangeEndpointModel

    # methods -
    MyKalshiGetExchangeScheduleEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetUserDataTimestampEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /exchange/user_data_timestamp` endpoint.
This endpoint returns the timestamp of the most recent change to your account data.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetUserDataTimestampEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetUserDataTimestampEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetUserDataTimestampEndpointModel <: AbstractKalshiExchangeEndpointModel

    # methods -
    MyKalshiGetUserDataTimestampEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetSeriesFeeChangesEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /series/fee_changes` endpoint.
This endpoint returns announced and historical fee changes, by series.

### Fields
- `series_ticker::Union{Nothing,String}`: restrict the result to one series, e.g. `"KXBTCD"`. Optional; `nothing` leaves it out of the request.
- `show_historical::Union{Nothing,Bool}`: whether to include fee changes that have already taken effect. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetSeriesFeeChangesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetSeriesFeeChangesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetSeriesFeeChangesEndpointModel <: AbstractKalshiExchangeEndpointModel

    # data -
    series_ticker::Union{Nothing,String}
    show_historical::Union{Nothing,Bool}

    # methods -
    MyKalshiGetSeriesFeeChangesEndpointModel() = new(); # empty, the build method sets the fields
end

# === MARKET ENDPOINT MODELS BELOW HERE ==================================== #

"""
    mutable struct MyKalshiGetMarketsEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /markets` endpoint.
This endpoint returns the markets that match a filter, one row per market.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of markets on one page, between `0` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to the markets of one event. Optional; `nothing` leaves it out of the request.
- `series_ticker::Union{Nothing,String}`: restrict the result to the markets of one series. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"unopened"`, `"open"`, `"paused"`, `"closed"`, or `"settled"`. Optional; `nothing` leaves it out of the request.
- `tickers::Union{Nothing,String}`: a comma separated list of market tickers. Optional; `nothing` leaves it out of the request.
- `min_created_ts::Union{Nothing,Int64}`: the earliest creation time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_created_ts::Union{Nothing,Int64}`: the latest creation time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `min_updated_ts::Union{Nothing,Int64}`: the earliest update time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_updated_ts::Union{Nothing,Int64}`: the latest update time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `min_close_ts::Union{Nothing,Int64}`: the earliest close time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_close_ts::Union{Nothing,Int64}`: the latest close time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `min_settled_ts::Union{Nothing,Int64}`: the earliest settlement time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_settled_ts::Union{Nothing,Int64}`: the latest settlement time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `mve_filter::Union{Nothing,String}`: restrict by multivariate event (combo) markets: `"only"` returns only those markets, and `"exclude"` leaves them out. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetMarketsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketsEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    series_ticker::Union{Nothing,String}
    status::Union{Nothing,String}
    tickers::Union{Nothing,String}
    min_created_ts::Union{Nothing,Int64}
    max_created_ts::Union{Nothing,Int64}
    min_updated_ts::Union{Nothing,Int64}
    max_updated_ts::Union{Nothing,Int64}
    min_close_ts::Union{Nothing,Int64}
    max_close_ts::Union{Nothing,Int64}
    min_settled_ts::Union{Nothing,Int64}
    max_settled_ts::Union{Nothing,Int64}
    mve_filter::Union{Nothing,String}

    # methods -
    MyKalshiGetMarketsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMarketEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /markets/{ticker}` endpoint.
This endpoint returns the description of one market: its title, status, prices, and volume.

### Fields
- `ticker::String`: the market ticker, e.g. `"KXBTCD-26DEC31-T100000"`.

### Constructors
- `MyKalshiGetMarketEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    ticker::String

    # methods -
    MyKalshiGetMarketEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMarketOrderbookEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /markets/{ticker}/orderbook` endpoint.
This endpoint returns the resting orders of one market, by price level, as they stand now.

### Fields
- `ticker::String`: the market ticker, e.g. `"KXBTCD-26DEC31-T100000"`.
- `depth::Union{Nothing,Int64}`: the number of price levels on each side, between `0` and `100`. A depth of `0`, or leaving the key out, returns all levels. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetMarketOrderbookEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketOrderbookEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketOrderbookEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    ticker::String
    depth::Union{Nothing,Int64}

    # methods -
    MyKalshiGetMarketOrderbookEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMarketOrderbooksEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /markets/orderbooks` endpoint.
This endpoint returns the order books of several markets in one call.

### Fields
- `tickers::String`: a comma separated list of market tickers.

### Constructors
- `MyKalshiGetMarketOrderbooksEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketOrderbooksEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketOrderbooksEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    tickers::String

    # methods -
    MyKalshiGetMarketOrderbooksEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetTradesEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /markets/trades` endpoint.
This endpoint returns the public trade tape: every trade the exchange has printed.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of trades on one page, between `0` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest trade time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest trade time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `is_block_trade::Union{Nothing,Bool}`: set to `true` for only block trades, and to `false` for only ordinary trades. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetTradesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetTradesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetTradesEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    ticker::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    is_block_trade::Union{Nothing,Bool}

    # methods -
    MyKalshiGetTradesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMarketCandlesticksEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /series/{series_ticker}/markets/{ticker}/candlesticks` endpoint.
This endpoint returns the price history of one market, aggregated into fixed intervals.

### Fields
- `series_ticker::String`: the series ticker of the market, e.g. `"KXBTCD"`.
- `ticker::String`: the market ticker, e.g. `"KXBTCD-26DEC31-T100000"`.
- `start_ts::Int64`: the first interval to return, as a unix timestamp in seconds.
- `end_ts::Int64`: the last interval to return, as a unix timestamp in seconds.
- `period_interval::Int64`: the length of one interval in minutes: `1`, `60`, or `1440`.
- `include_latest_before_start::Union{Nothing,Bool}`: whether to prepend the last interval before `start_ts`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetMarketCandlesticksEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketCandlesticksEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketCandlesticksEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    series_ticker::String
    ticker::String
    start_ts::Int64
    end_ts::Int64
    period_interval::Int64
    include_latest_before_start::Union{Nothing,Bool}

    # methods -
    MyKalshiGetMarketCandlesticksEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiBatchGetMarketCandlesticksEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /markets/candlesticks` endpoint.
This endpoint returns the price history of several markets in one call.

### Fields
- `market_tickers::String`: a comma separated list of market tickers.
- `start_ts::Int64`: the first interval to return, as a unix timestamp in seconds.
- `end_ts::Int64`: the last interval to return, as a unix timestamp in seconds.
- `period_interval::Int64`: the length of one interval in minutes, at least `1`.
- `include_latest_before_start::Union{Nothing,Bool}`: whether to prepend the last interval before `start_ts`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiBatchGetMarketCandlesticksEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiBatchGetMarketCandlesticksEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiBatchGetMarketCandlesticksEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    market_tickers::String
    start_ts::Int64
    end_ts::Int64
    period_interval::Int64
    include_latest_before_start::Union{Nothing,Bool}

    # methods -
    MyKalshiBatchGetMarketCandlesticksEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetSeriesListEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /series` endpoint.
This endpoint returns the series that match a filter, one row per series.

### Fields
- `category::Union{Nothing,String}`: restrict the result to one category, e.g. `"Economics"`. Optional; `nothing` leaves it out of the request.
- `tags::Union{Nothing,String}`: a comma separated list of tags. Optional; `nothing` leaves it out of the request.
- `include_product_metadata::Union{Nothing,Bool}`: whether to add the product metadata of each series. Optional; `nothing` leaves it out of the request.
- `include_volume::Union{Nothing,Bool}`: whether to add the traded volume of each series. Optional; `nothing` leaves it out of the request.
- `min_updated_ts::Union{Nothing,Int64}`: the earliest update time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetSeriesListEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetSeriesListEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetSeriesListEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    category::Union{Nothing,String}
    tags::Union{Nothing,String}
    include_product_metadata::Union{Nothing,Bool}
    include_volume::Union{Nothing,Bool}
    min_updated_ts::Union{Nothing,Int64}

    # methods -
    MyKalshiGetSeriesListEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetSeriesEndpointModel <: AbstractKalshiMarketEndpointModel

Endpoint model for the Kalshi `GET /series/{series_ticker}` endpoint.
This endpoint returns the description of one series: its title, category, and settlement rules.

### Fields
- `series_ticker::String`: the series ticker, e.g. `"KXBTCD"`.
- `include_volume::Union{Nothing,Bool}`: whether to add the traded volume of the series. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetSeriesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetSeriesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetSeriesEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    series_ticker::String
    include_volume::Union{Nothing,Bool}

    # methods -
    MyKalshiGetSeriesEndpointModel() = new(); # empty, the build method sets the fields
end

# === EVENT ENDPOINT MODELS BELOW HERE ===================================== #

"""
    mutable struct MyKalshiGetEventsEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /events` endpoint.
This endpoint returns the events that match a filter, one row per event.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of events on one page, between `1` and `200`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"unopened"`, `"open"`, `"closed"`, or `"settled"`. Optional; `nothing` leaves it out of the request.
- `series_ticker::Union{Nothing,String}`: restrict the result to the events of one series. Optional; `nothing` leaves it out of the request.
- `tickers::Union{Nothing,String}`: a comma separated list of event tickers. Optional; `nothing` leaves it out of the request.
- `with_nested_markets::Union{Nothing,Bool}`: whether to nest each event's markets inside the event. Optional; `nothing` leaves it out of the request.
- `with_milestones::Union{Nothing,Bool}`: whether to add the milestones related to each event. Optional; `nothing` leaves it out of the request.
- `min_close_ts::Union{Nothing,Int64}`: the earliest close time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `min_updated_ts::Union{Nothing,Int64}`: the earliest update time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetEventsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventsEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    status::Union{Nothing,String}
    series_ticker::Union{Nothing,String}
    tickers::Union{Nothing,String}
    with_nested_markets::Union{Nothing,Bool}
    with_milestones::Union{Nothing,Bool}
    min_close_ts::Union{Nothing,Int64}
    min_updated_ts::Union{Nothing,Int64}

    # methods -
    MyKalshiGetEventsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetEventEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /events/{event_ticker}` endpoint.
This endpoint returns the description of one event, and optionally its markets.

### Fields
- `event_ticker::String`: the event ticker, e.g. `"KXBTCD-26DEC31"`.
- `with_nested_markets::Union{Nothing,Bool}`: whether to nest the event's markets inside the event. Optional; `nothing` leaves it out of the request.
- `exclude_markets::Union{Nothing,Bool}`: whether to omit the markets entirely. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetEventEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    event_ticker::String
    with_nested_markets::Union{Nothing,Bool}
    exclude_markets::Union{Nothing,Bool}

    # methods -
    MyKalshiGetEventEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetEventMetadataEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /events/{event_ticker}/metadata` endpoint.
This endpoint returns the metadata of one event, such as its image and settlement sources.

### Fields
- `event_ticker::String`: the event ticker, e.g. `"KXBTCD-26DEC31"`.

### Constructors
- `MyKalshiGetEventMetadataEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventMetadataEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventMetadataEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    event_ticker::String

    # methods -
    MyKalshiGetEventMetadataEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetEventFeeChangesEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /events/fee_changes` endpoint.
This endpoint returns announced and historical fee changes, by event.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of fee changes on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetEventFeeChangesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventFeeChangesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventFeeChangesEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    event_ticker::Union{Nothing,String}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetEventFeeChangesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMultivariateEventsEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /events/multivariate` endpoint.
This endpoint returns the multivariate events that match a filter.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of events on one page, between `1` and `200`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `series_ticker::Union{Nothing,String}`: restrict the result to the events of one series. Optional; `nothing` leaves it out of the request.
- `collection_ticker::Union{Nothing,String}`: restrict the result to one multivariate collection. Optional; `nothing` leaves it out of the request.
- `tickers::Union{Nothing,String}`: a comma separated list of event tickers. Optional; `nothing` leaves it out of the request.
- `with_nested_markets::Union{Nothing,Bool}`: whether to nest each event's markets inside the event. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetMultivariateEventsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMultivariateEventsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMultivariateEventsEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    series_ticker::Union{Nothing,String}
    collection_ticker::Union{Nothing,String}
    tickers::Union{Nothing,String}
    with_nested_markets::Union{Nothing,Bool}

    # methods -
    MyKalshiGetMultivariateEventsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMarketCandlesticksByEventEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /series/{series_ticker}/events/{ticker}/candlesticks` endpoint.
This endpoint returns the price history of every market in one event.

### Fields
- `series_ticker::String`: the series ticker of the event, e.g. `"KXBTCD"`.
- `ticker::String`: the event ticker, e.g. `"KXBTCD-26DEC31"`.
- `start_ts::Int64`: the first interval to return, as a unix timestamp in seconds.
- `end_ts::Int64`: the last interval to return, as a unix timestamp in seconds.
- `period_interval::Int64`: the length of one interval in minutes: `1`, `60`, or `1440`.

### Constructors
- `MyKalshiGetMarketCandlesticksByEventEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketCandlesticksByEventEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketCandlesticksByEventEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    series_ticker::String
    ticker::String
    start_ts::Int64
    end_ts::Int64
    period_interval::Int64

    # methods -
    MyKalshiGetMarketCandlesticksByEventEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetEventForecastPercentilesHistoryEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /series/{series_ticker}/events/{ticker}/forecast_percentile_history` endpoint.
This endpoint returns the history of the forecast percentiles of one event.

### Fields
- `series_ticker::String`: the series ticker of the event, e.g. `"KXBTCD"`.
- `ticker::String`: the event ticker, e.g. `"KXBTCD-26DEC31"`.
- `percentiles::String`: a comma separated list of percentiles, e.g. `"10,50,90"`.
- `start_ts::Int64`: the first interval to return, as a unix timestamp in seconds.
- `end_ts::Int64`: the last interval to return, as a unix timestamp in seconds.
- `period_interval::Int64`: the length of one interval in minutes: `0`, `1`, `60`, or `1440`.

### Constructors
- `MyKalshiGetEventForecastPercentilesHistoryEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventForecastPercentilesHistoryEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventForecastPercentilesHistoryEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    series_ticker::String
    ticker::String
    percentiles::String
    start_ts::Int64
    end_ts::Int64
    period_interval::Int64

    # methods -
    MyKalshiGetEventForecastPercentilesHistoryEndpointModel() = new(); # empty, the build method sets the fields
end

# === HISTORICAL ENDPOINT MODELS BELOW HERE ================================ #

"""
    mutable struct MyKalshiGetHistoricalCutoffEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/cutoff` endpoint.
This endpoint returns the timestamp before which the historical endpoints are authoritative.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetHistoricalCutoffEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetHistoricalCutoffEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetHistoricalCutoffEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # methods -
    MyKalshiGetHistoricalCutoffEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetHistoricalMarketsEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/markets` endpoint.
This endpoint returns settled markets from the historical archive.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of markets on one page, between `0` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `tickers::Union{Nothing,String}`: a comma separated list of market tickers. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to the markets of one event. Optional; `nothing` leaves it out of the request.
- `series_ticker::Union{Nothing,String}`: restrict the result to the markets of one series. Optional; `nothing` leaves it out of the request.
- `mve_filter::Union{Nothing,String}`: leave the multivariate event (combo) markets out of the result. The only value is `"exclude"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetHistoricalMarketsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetHistoricalMarketsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetHistoricalMarketsEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    tickers::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    series_ticker::Union{Nothing,String}
    mve_filter::Union{Nothing,String}

    # methods -
    MyKalshiGetHistoricalMarketsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetHistoricalMarketEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/markets/{ticker}` endpoint.
This endpoint returns one settled market from the historical archive.

### Fields
- `ticker::String`: the market ticker, e.g. `"KXBTCD-25DEC31-T100000"`.

### Constructors
- `MyKalshiGetHistoricalMarketEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetHistoricalMarketEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetHistoricalMarketEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    ticker::String

    # methods -
    MyKalshiGetHistoricalMarketEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMarketCandlesticksHistoricalEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/markets/{ticker}/candlesticks` endpoint.
This endpoint returns the archived price history of one settled market.

### Fields
- `ticker::String`: the market ticker, e.g. `"KXBTCD-25DEC31-T100000"`.
- `start_ts::Int64`: the first interval to return, as a unix timestamp in seconds.
- `end_ts::Int64`: the last interval to return, as a unix timestamp in seconds.
- `period_interval::Int64`: the length of one interval in minutes: `1`, `60`, or `1440`.

### Constructors
- `MyKalshiGetMarketCandlesticksHistoricalEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketCandlesticksHistoricalEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketCandlesticksHistoricalEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    ticker::String
    start_ts::Int64
    end_ts::Int64
    period_interval::Int64

    # methods -
    MyKalshiGetMarketCandlesticksHistoricalEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetTradesHistoricalEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/trades` endpoint.
This endpoint returns the archived public trade tape.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest trade time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest trade time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of trades on one page, between `0` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `is_block_trade::Union{Nothing,Bool}`: set to `true` for only block trades, and to `false` for only ordinary trades. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetTradesHistoricalEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetTradesHistoricalEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetTradesHistoricalEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    ticker::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    is_block_trade::Union{Nothing,Bool}

    # methods -
    MyKalshiGetTradesHistoricalEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetHistoricalOrdersEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/orders` endpoint.
This endpoint returns your archived orders.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest order time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest order time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of orders on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetHistoricalOrdersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetHistoricalOrdersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetHistoricalOrdersEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    ticker::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetHistoricalOrdersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFillsHistoricalEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/fills` endpoint.
This endpoint returns your archived fills.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest fill time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest fill time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of fills on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetFillsHistoricalEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFillsHistoricalEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFillsHistoricalEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    ticker::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetFillsHistoricalEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetHistoricalPositionsEndpointModel <: AbstractKalshiHistoricalEndpointModel

Endpoint model for the Kalshi `GET /historical/positions` endpoint.
This endpoint returns your archived positions.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of positions on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetHistoricalPositionsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetHistoricalPositionsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetHistoricalPositionsEndpointModel <: AbstractKalshiHistoricalEndpointModel

    # data -
    ticker::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetHistoricalPositionsEndpointModel() = new(); # empty, the build method sets the fields
end

# === PORTFOLIO ENDPOINT MODELS BELOW HERE ================================= #

"""
    mutable struct MyKalshiGetBalanceEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/balance` endpoint.
This endpoint returns the cash balance of your account, in dollars.

### Fields
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance to read. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetBalanceEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetBalanceEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetBalanceEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiGetBalanceEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetPositionsEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/positions` endpoint.
This endpoint returns your positions, one row per market.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of positions on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `count_filter::Union{Nothing,String}`: restrict by what is non zero, e.g. `"position"`. Optional; `nothing` leaves it out of the request.
- `settlement_status::Union{Nothing,String}`: restrict by settlement status: `"unsettled"`, `"settled"`, or `"all"`. Optional; `nothing` leaves it out of the request.
- `sort_by::Union{Nothing,String}`: sort the positions by event ticker. The only value is `"event_ticker"`. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance to read. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetPositionsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetPositionsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetPositionsEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    ticker::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    count_filter::Union{Nothing,String}
    settlement_status::Union{Nothing,String}
    sort_by::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiGetPositionsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFillsEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/fills` endpoint.
This endpoint returns your fills, one row per fill.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `order_id::Union{Nothing,String}`: restrict the result to the fills of one order. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest fill time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest fill time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of fills on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance to read. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetFillsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFillsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFillsEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    ticker::Union{Nothing,String}
    order_id::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiGetFillsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetSettlementsEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/settlements` endpoint.
This endpoint returns your settlements, one row per settled market.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of settlements on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest settlement time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest settlement time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetSettlementsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetSettlementsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetSettlementsEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    ticker::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetSettlementsEndpointModel() = new(); # empty, the build method sets the fields
end

# === TRADING ENDPOINT MODELS BELOW HERE =================================== #

"""
    mutable struct MyKalshiGetOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `GET /portfolio/orders` endpoint.
This endpoint returns your orders, one row per order.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status, e.g. `"resting"`, `"canceled"`, `"executed"`. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest order time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest order time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of orders on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance to read. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetOrdersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetOrdersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    ticker::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    status::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiGetOrdersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetOrderEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `GET /portfolio/orders/{order_id}` endpoint.
This endpoint returns one of your orders.

### Fields
- `order_id::String`: the identifier the exchange gave the order.

### Constructors
- `MyKalshiGetOrderEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetOrderEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetOrderEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_id::String

    # methods -
    MyKalshiGetOrderEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetOrderQueuePositionsEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `GET /portfolio/orders/queue_positions` endpoint.
This endpoint returns where each of your resting orders sits in its price queue.

### Fields
- `market_tickers::Union{Nothing,String}`: a comma separated list of market tickers. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to read, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetOrderQueuePositionsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetOrderQueuePositionsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetOrderQueuePositionsEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    market_tickers::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetOrderQueuePositionsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetOrderQueuePositionEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `GET /portfolio/orders/{order_id}/queue_position` endpoint.
This endpoint returns where one resting order sits in its price queue.

### Fields
- `order_id::String`: the identifier the exchange gave the order.

### Constructors
- `MyKalshiGetOrderQueuePositionEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetOrderQueuePositionEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetOrderQueuePositionEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_id::String

    # methods -
    MyKalshiGetOrderQueuePositionEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateOrderEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `POST /portfolio/events/orders` endpoint.
This endpoint places one order and returns it.

This endpoint **writes**. It sends the `payload` field as the JSON body of a
`POST` request, and it is never paginated.

### Fields
- `payload::Dict{String,Any}`: the JSON body of the request, as a dictionary.

### Constructors
- `MyKalshiCreateOrderEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateOrderEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateOrderEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    payload::Dict{String,Any}

    # methods -
    MyKalshiCreateOrderEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiBatchCreateOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `POST /portfolio/events/orders/batched` endpoint.
This endpoint places several orders in one request.

This endpoint **writes**. It sends the `payload` field as the JSON body of a
`POST` request, and it is never paginated.

### Fields
- `payload::Dict{String,Any}`: the JSON body of the request, as a dictionary.

### Constructors
- `MyKalshiBatchCreateOrdersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiBatchCreateOrdersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiBatchCreateOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    payload::Dict{String,Any}

    # methods -
    MyKalshiBatchCreateOrdersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCancelOrderEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `DELETE /portfolio/events/orders/{order_id}` endpoint.
This endpoint cancels one resting order.

This endpoint **writes**. It sends a `DELETE` request with no body: the
`order_id` field goes into the path, and the optional fields go into the query
string. It is never paginated.

### Fields
- `order_id::String`: the identifier the exchange gave the order.
- `market_ticker::Union{Nothing,String}`: the market of the order, which speeds up the cancel. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance of the order. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCancelOrderEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCancelOrderEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCancelOrderEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_id::String
    market_ticker::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiCancelOrderEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiBatchCancelOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `DELETE /portfolio/events/orders/batched` endpoint.
This endpoint cancels several resting orders in one request.

This endpoint **writes**. It sends the `payload` field as the JSON body of a
`DELETE` request, and it is never paginated.

### Fields
- `payload::Dict{String,Any}`: the JSON body of the request, as a dictionary.

### Constructors
- `MyKalshiBatchCancelOrdersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiBatchCancelOrdersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiBatchCancelOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    payload::Dict{String,Any}

    # methods -
    MyKalshiBatchCancelOrdersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCancelAllOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `DELETE /portfolio/events/orders` endpoint.
This endpoint cancels every resting order of the account.

This endpoint **writes**. It sends a `DELETE` request with no body: the
optional `subaccount` field goes into the query string. It is never paginated.

### Fields
- `subaccount::Union{Nothing,Int64}`: the subaccount to clear, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCancelAllOrdersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCancelAllOrdersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCancelAllOrdersEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiCancelAllOrdersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiAmendOrderEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `POST /portfolio/events/orders/{order_id}/amend` endpoint.
This endpoint changes the price or the size of a resting order.

This endpoint **writes**. It sends the `payload` field as the JSON body of a
`POST` request, and it is never paginated.

### Fields
- `order_id::String`: the identifier the exchange gave the order.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `payload::Dict{String,Any}`: the JSON body of the request, as a dictionary.

### Constructors
- `MyKalshiAmendOrderEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiAmendOrderEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiAmendOrderEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_id::String
    subaccount::Union{Nothing,Int64}
    payload::Dict{String,Any}

    # methods -
    MyKalshiAmendOrderEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDecreaseOrderEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `POST /portfolio/events/orders/{order_id}/decrease` endpoint.
This endpoint reduces the remaining size of a resting order.

This endpoint **writes**. It sends the `payload` field as the JSON body of a
`POST` request, and it is never paginated.

### Fields
- `order_id::String`: the identifier the exchange gave the order.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `payload::Dict{String,Any}`: the JSON body of the request, as a dictionary.

### Constructors
- `MyKalshiDecreaseOrderEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDecreaseOrderEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDecreaseOrderEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_id::String
    subaccount::Union{Nothing,Int64}
    payload::Dict{String,Any}

    # methods -
    MyKalshiDecreaseOrderEndpointModel() = new(); # empty, the build method sets the fields
end

# --- PUBLIC METHODS ABOVE HERE ----------------------------------------------------------------------------- #
