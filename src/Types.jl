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
├── AbstractKalshiExchangeEndpointModel          status, schedule, fees, incentives
├── AbstractKalshiMarketDataEndpointModel        public data
│   ├── AbstractKalshiMarketEndpointModel            markets, books, trades, candles
│   ├── AbstractKalshiEventEndpointModel             events, series, collections, forecasts
│   ├── AbstractKalshiHistoricalEndpointModel        the settled archive
│   └── AbstractKalshiLiveDataEndpointModel          milestones, live data, structured targets
├── AbstractKalshiPortfolioEndpointModel         balance, positions, fills, subaccounts, transfers
├── AbstractKalshiTradingEndpointModel           orders, order groups
├── AbstractKalshiCommunicationsEndpointModel    requests for quotes, quotes, block trades
├── AbstractKalshiMarketCreationEndpointModel    combo, weather, concert, and flight markets
├── AbstractKalshiAccountEndpointModel           API keys, API usage tier
└── AbstractKalshiFCMEndpointModel               subtraders of a futures commission merchant
```

Every type under `AbstractKalshiMarketDataEndpointModel` reads. The endpoints that
write are under the other branches.

Dispatching on a branch rather than on a concrete model is how you write
something that applies to a whole domain. A function that logs every public data
request takes an `AbstractKalshiMarketDataEndpointModel`, and picks up a new
market endpoint without being changed.
"""
abstract type AbstractKalshiEndpointModel end

"""
    AbstractKalshiExchangeEndpointModel <: AbstractKalshiEndpointModel

Endpoints that read the state of the exchange itself: whether it trades, when it
trades, what it charges, and what it pays for liquidity and for volume. None of
them needs a ticker.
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
markets that settle on one question, series, which group events that repeat,
multivariate event collections, which group events whose markets can be
combined, and the forecast history of an event.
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
    AbstractKalshiLiveDataEndpointModel <: AbstractKalshiMarketDataEndpointModel

Endpoints that read what happens outside the exchange and bears on its markets:
milestones, which are scheduled occurrences such as a game or a race, the live
data of a milestone or an event, such as a score or a temperature, and
structured targets, which are Kalshi's records of what markets refer to.
"""
abstract type AbstractKalshiLiveDataEndpointModel <: AbstractKalshiMarketDataEndpointModel end

"""
    AbstractKalshiPortfolioEndpointModel <: AbstractKalshiEndpointModel

Endpoints for your own account. The read endpoints return the cash balance, the
positions, the fills, the settlements, the deposits, and the withdrawals.

The write endpoints under this type move money and change the account: they make
a subaccount, move money between subaccounts and between exchange instances, set
how the balance is split across exchange instances, and set a take-profit and
stop-loss bracket on a position.
"""
abstract type AbstractKalshiPortfolioEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiTradingEndpointModel <: AbstractKalshiEndpointModel

Endpoints that read, place, change, or cancel an order, and endpoints for order
groups, which are sets of orders that share a limit on the contracts matched over
a short window.

The write endpoints for orders place orders that spend money. [`submit`](@ref),
[`cancel`](@ref), and [`amend`](@ref) are the verbs that drive them; you rarely
build those models yourself.
"""
abstract type AbstractKalshiTradingEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiCommunicationsEndpointModel <: AbstractKalshiEndpointModel

Endpoints for trades that are agreed away from the order book. A request for
quote (RFQ) asks the market makers to quote a price for a size that you name, a
quote is the answer of one market maker, and a block trade is a large trade
between two named accounts at an agreed price.

The write endpoints under this type commit you to trades: accepting a quote, or
accepting a block trade proposal, spends money.
"""
abstract type AbstractKalshiCommunicationsEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiMarketCreationEndpointModel <: AbstractKalshiEndpointModel

Endpoints for the markets that the exchange makes on request: a combo market in
a multivariate event collection, which pays on several outcomes together, and
the weather, concert, and flight markets. Each create endpoint returns the
market for the request, and creates the market when there is none yet. The
read endpoints under this type say what can be created.
"""
abstract type AbstractKalshiMarketCreationEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiAccountEndpointModel <: AbstractKalshiEndpointModel

Endpoints for the API access of your account: the API keys, the API usage tier,
and the rate limits of the tier.

The write endpoints under this type create and delete API keys. Deleting the key
that a client signs with locks that client out.
"""
abstract type AbstractKalshiAccountEndpointModel <: AbstractKalshiEndpointModel end

"""
    AbstractKalshiFCMEndpointModel <: AbstractKalshiEndpointModel

Endpoints for a futures commission merchant (FCM), a firm that places orders for
its customers. A subtrader is one customer account under the FCM. These
endpoints read the orders, the fills, and the positions of the subtraders, and
set the limits of a subtrader. They need an FCM member account.
"""
abstract type AbstractKalshiFCMEndpointModel <: AbstractKalshiEndpointModel end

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
- `429`: you are over the rate limit. The `api` function sends the request up to five times, with an increasing wait between the attempts, before it throws.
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
against this API. The `price` field is therefore the worst price you will accept — your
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

The `post_only` and `expiration_time` fields are absent on purpose: both describe
an order that rests, and a market order cannot rest.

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

"""
    mutable struct MyKalshiGetIncentiveProgramsEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /incentive_programs` endpoint.
This endpoint returns the incentive programs, which pay rewards for trading in named markets.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `status::Union{Nothing,String}`: restrict by status: `"all"`, `"active"`, `"upcoming"`, `"closed"`, or `"paid_out"`. Optional; `nothing` leaves it out of the request.
- `type::Union{Nothing,String}`: restrict by the type of the incentive: `"all"`, `"liquidity"`, `"volume"`, `"margin_maker_volume"`, or `"margin_taker_volume"`. Optional; `nothing` leaves it out of the request.
- `incentive_description::Union{Nothing,String}`: restrict the result to the incentives with this exact description. Optional; `nothing` leaves it out of the request.
- `series_ticker::Union{Nothing,String}`: restrict the result to one series. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of incentive programs on one page, between `1` and `10000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetIncentiveProgramsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetIncentiveProgramsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetIncentiveProgramsEndpointModel <: AbstractKalshiExchangeEndpointModel

    # data -
    status::Union{Nothing,String}
    type::Union{Nothing,String}
    incentive_description::Union{Nothing,String}
    series_ticker::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetIncentiveProgramsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetIncentiveSchedulesEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /incentive_schedules` endpoint.
This endpoint returns the recurring incentives: what each market of a series, or of an event, can expect to earn in each window.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetIncentiveSchedulesEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetIncentiveSchedulesEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetIncentiveSchedulesEndpointModel <: AbstractKalshiExchangeEndpointModel

    # methods -
    MyKalshiGetIncentiveSchedulesEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetDlpProgramsEndpointModel <: AbstractKalshiExchangeEndpointModel

Endpoint model for the Kalshi `GET /dlp_programs` endpoint.
This endpoint returns the public listing of the Designated Liquidity Provider (DLP) program: the programs that take bids, and the programs whose providers are selected.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetDlpProgramsEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetDlpProgramsEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetDlpProgramsEndpointModel <: AbstractKalshiExchangeEndpointModel

    # methods -
    MyKalshiGetDlpProgramsEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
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
- `tickers::Vector{String}`: the market tickers, between `1` and `100` tickers.

### Constructors
- `MyKalshiGetMarketOrderbooksEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMarketOrderbooksEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMarketOrderbooksEndpointModel <: AbstractKalshiMarketEndpointModel

    # data -
    tickers::Vector{String}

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
- `percentiles::Vector{Int64}`: the percentiles to return, each between `0` and `9999`, between `1` and `10` percentiles. A percentile is in hundredths of a percent, so `5000` is the median.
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
    percentiles::Vector{Int64}
    start_ts::Int64
    end_ts::Int64
    period_interval::Int64

    # methods -
    MyKalshiGetEventForecastPercentilesHistoryEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetTagsForSeriesCategoriesEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /search/tags_by_categories` endpoint.
This endpoint returns the tags of each series category.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetTagsForSeriesCategoriesEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetTagsForSeriesCategoriesEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetTagsForSeriesCategoriesEndpointModel <: AbstractKalshiEventEndpointModel

    # methods -
    MyKalshiGetTagsForSeriesCategoriesEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetFiltersForSportsEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /search/filters_by_sport` endpoint.
This endpoint returns the filters of each sport, e.g. the competitions of the sport, and the order in which to show the sports.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetFiltersForSportsEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetFiltersForSportsEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetFiltersForSportsEndpointModel <: AbstractKalshiEventEndpointModel

    # methods -
    MyKalshiGetFiltersForSportsEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetMultivariateEventCollectionEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /multivariate_event_collections/{collection_ticker}` endpoint.
This endpoint returns one multivariate event collection, a set of events whose markets can be combined into combo markets.

### Fields
- `collection_ticker::String`: the ticker of the multivariate event collection.

### Constructors
- `MyKalshiGetMultivariateEventCollectionEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMultivariateEventCollectionEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMultivariateEventCollectionEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    collection_ticker::String

    # methods -
    MyKalshiGetMultivariateEventCollectionEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMultivariateEventCollectionsEndpointModel <: AbstractKalshiEventEndpointModel

Endpoint model for the Kalshi `GET /multivariate_event_collections` endpoint.
This endpoint returns multivariate event collections, latest open date first.

A multivariate event collection is a set of events whose markets can be combined into combo markets.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `status::Union{Nothing,String}`: restrict by status: `"unopened"`, `"open"`, or `"closed"`. Optional; `nothing` leaves it out of the request.
- `associated_event_ticker::Union{Nothing,String}`: restrict the result to the collections of one event. Optional; `nothing` leaves it out of the request.
- `series_ticker::Union{Nothing,String}`: restrict the result to one series. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of collections on one page, between `1` and `200`. When the key is left out, the exchange returns every collection in one response. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetMultivariateEventCollectionsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMultivariateEventCollectionsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMultivariateEventCollectionsEndpointModel <: AbstractKalshiEventEndpointModel

    # data -
    status::Union{Nothing,String}
    associated_event_ticker::Union{Nothing,String}
    series_ticker::Union{Nothing,String}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetMultivariateEventCollectionsEndpointModel() = new(); # empty, the build method sets the fields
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

"""
    mutable struct MyKalshiSetEventContractExitTriggerEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `PUT /portfolio/positions/{ticker}/exit_trigger` endpoint.
This endpoint sets a take-profit and stop-loss bracket on an open position.

The bracket sells the position when the YES price reaches the take-profit price or the
stop-loss price. Both prices are set from the request, so a price that is left out is
cleared, and the exchange needs at least one of the two. Both are YES prices, so on a NO
position the stop-loss price is above the current YES price and the take-profit price is
below the current YES price.

This endpoint **writes**. It sends a `PUT` request. The `ticker` field goes into the path,
the `subaccount` field goes into the query string, and the other fields go into the JSON
body. It is never paginated.

### Fields
- `ticker::String`: the market ticker of the position.
- `subaccount::Union{Nothing,Int64}`: the subaccount that holds the position, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `slippage::Union{Nothing,Dict{String,Any}}`: how far from the trigger price the sell may fill, as a dictionary with the keys `"unit"` and `"value"`. The unit is `"bps"`, with a value between `0` and `9999`, or `"cents"`, with a value between `0` and `99`. A value of `0` allows no slippage. Optional; `nothing` leaves it out of the request.
- `kind::Union{Nothing,String}`: the kind of exit trigger. The only value is `"bracket"`. Optional; `nothing` leaves it out of the request.
- `stop_loss_price::Union{Nothing,String}`: the YES price at which the stop-loss sells, in dollars written as text, e.g. `"0.3000"`. Optional; `nothing` leaves it out of the request.
- `take_profit_price::Union{Nothing,String}`: the YES price at which the take-profit sells, in dollars written as text, e.g. `"0.8000"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiSetEventContractExitTriggerEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiSetEventContractExitTriggerEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiSetEventContractExitTriggerEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    ticker::String
    subaccount::Union{Nothing,Int64}
    slippage::Union{Nothing,Dict{String,Any}}
    kind::Union{Nothing,String}
    stop_loss_price::Union{Nothing,String}
    take_profit_price::Union{Nothing,String}

    # methods -
    MyKalshiSetEventContractExitTriggerEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetEventContractExitTriggersEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/positions/{ticker}/exit_trigger` endpoint.
This endpoint returns the take-profit and stop-loss brackets on a position.

The `exit_triggers` list of the response holds the live brackets. The `exit_trigger` entry
holds the bracket that changed most recently, which can be a bracket that has ended.

### Fields
- `ticker::String`: the market ticker of the position.
- `subaccount::Union{Nothing,Int64}`: the subaccount that holds the position, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `kind::Union{Nothing,String}`: the kind of exit trigger. The only value is `"bracket"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetEventContractExitTriggersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventContractExitTriggersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventContractExitTriggersEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    ticker::String
    subaccount::Union{Nothing,Int64}
    kind::Union{Nothing,String}

    # methods -
    MyKalshiGetEventContractExitTriggersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteEventContractExitTriggerEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `DELETE /portfolio/positions/{ticker}/exit_trigger` endpoint.
This endpoint cancels the take-profit and stop-loss bracket on a position.

The call succeeds when the position has no live bracket.

This endpoint **writes**. It sends a `DELETE` request with no body. The `ticker` field goes
into the path, and the `subaccount` and `kind` fields go into the query string. It is never
paginated.

### Fields
- `ticker::String`: the market ticker of the position.
- `subaccount::Union{Nothing,Int64}`: the subaccount that holds the position, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `kind::Union{Nothing,String}`: the kind of exit trigger. The only value is `"bracket"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiDeleteEventContractExitTriggerEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteEventContractExitTriggerEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteEventContractExitTriggerEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    ticker::String
    subaccount::Union{Nothing,Int64}
    kind::Union{Nothing,String}

    # methods -
    MyKalshiDeleteEventContractExitTriggerEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiIntraExchangeInstanceTransferEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `POST /portfolio/intra_exchange_instance_transfer` endpoint.
This endpoint moves your money between exchange instances, or between your Predictions account and your Perps account.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `client_transfer_id::Union{Nothing,String}`: an identifier of your own for the transfer, a UUID, so that a retry of the same request does not move the money twice. Optional; `nothing` leaves it out of the request.
- `source::String`: the kind of account the money leaves: `"event_contract"` or `"margined"`. The Predictions account is `"event_contract"`, and the Perps account is `"margined"`.
- `destination::String`: the kind of account the money goes to: `"event_contract"` or `"margined"`.
- `amount::Int64`: the amount to move, in hundredths of a cent, at least `1`. An amount of `10000` is one dollar.
- `source_exchange_shard::Union{Nothing,Int64}`: the exchange instance the money leaves, between `0` and `100`. Optional; `nothing` leaves it out of the request.
- `destination_exchange_shard::Union{Nothing,Int64}`: the exchange instance the money goes to, between `0` and `100`. Optional; `nothing` leaves it out of the request.
- `source_subaccount::Union{Nothing,Int64}`: the subaccount the money leaves; `0` is the primary account. Optional; `nothing` leaves it out of the request.
- `destination_subaccount::Union{Nothing,Int64}`: the subaccount the money goes to; `0` is the primary account. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiIntraExchangeInstanceTransferEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiIntraExchangeInstanceTransferEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiIntraExchangeInstanceTransferEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    client_transfer_id::Union{Nothing,String}
    source::String
    destination::String
    amount::Int64
    source_exchange_shard::Union{Nothing,Int64}
    destination_exchange_shard::Union{Nothing,Int64}
    source_subaccount::Union{Nothing,Int64}
    destination_subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiIntraExchangeInstanceTransferEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetIntraExchangeInstanceTransfersEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/intra_exchange_instance_transfers` endpoint.
This endpoint returns your transfers between exchange instances, newest first.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of transfers on one page, between `1` and `500`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetIntraExchangeInstanceTransfersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetIntraExchangeInstanceTransfersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetIntraExchangeInstanceTransfersEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetIntraExchangeInstanceTransfersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetIntraExchangeInstanceTransferEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/intra_exchange_instance_transfers/{transfer_id}` endpoint.
This endpoint returns one of your transfers between exchange instances.

### Fields
- `transfer_id::String`: the identifier that the exchange returned when the transfer was made.

### Constructors
- `MyKalshiGetIntraExchangeInstanceTransferEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetIntraExchangeInstanceTransferEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetIntraExchangeInstanceTransferEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    transfer_id::String

    # methods -
    MyKalshiGetIntraExchangeInstanceTransferEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateSubaccountEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `POST /portfolio/subaccounts` endpoint.
This endpoint creates a subaccount of your account.

Subaccounts are numbered from `1`. An account holds at most 63 subaccounts besides the primary
account, which is subaccount `0`. On the production exchange this endpoint needs the Advanced
API usage tier or a higher tier.

This endpoint **writes**. It sends a `POST` request. The `exchange_index` field goes into
the JSON body. It is never paginated.

### Fields
- `exchange_index::Union{Nothing,Int64}`: the exchange instance to create the subaccount on. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateSubaccountEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateSubaccountEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateSubaccountEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateSubaccountEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiApplySubaccountTransferEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `POST /portfolio/subaccounts/transfer` endpoint.
This endpoint moves money between two of your subaccounts.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `client_transfer_id::String`: an identifier of your own for the transfer, a UUID, so that a retry of the same request does not move the money twice.
- `from_subaccount::Int64`: the subaccount the money leaves: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
- `to_subaccount::Int64`: the subaccount the money goes to: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
- `amount_cents::Int64`: the amount to move, in cents, at least `1`.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance on which to move the money. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiApplySubaccountTransferEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiApplySubaccountTransferEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiApplySubaccountTransferEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    client_transfer_id::String
    from_subaccount::Int64
    to_subaccount::Int64
    amount_cents::Int64
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiApplySubaccountTransferEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetSubaccountBalancesEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/subaccounts/balances` endpoint.
This endpoint returns the balance of every subaccount, the primary account included.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetSubaccountBalancesEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetSubaccountBalancesEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetSubaccountBalancesEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # methods -
    MyKalshiGetSubaccountBalancesEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetSubaccountTransfersEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/subaccounts/transfers` endpoint.
This endpoint returns your transfers between subaccounts, newest first.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of transfers on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetSubaccountTransfersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetSubaccountTransfersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetSubaccountTransfersEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetSubaccountTransfersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiUpdateSubaccountNettingEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `PUT /portfolio/subaccounts/netting` endpoint.
This endpoint switches the netting setting of one subaccount on or off.

This endpoint **writes**. It sends a `PUT` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `subaccount_number::Int64`: the subaccount: `0` is the primary account, and `1` to `63` are the numbered subaccounts.
- `enabled::Bool`: whether netting is on for the subaccount.

### Constructors
- `MyKalshiUpdateSubaccountNettingEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiUpdateSubaccountNettingEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiUpdateSubaccountNettingEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    subaccount_number::Int64
    enabled::Bool

    # methods -
    MyKalshiUpdateSubaccountNettingEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetSubaccountNettingEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/subaccounts/netting` endpoint.
This endpoint returns the netting setting of every subaccount.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetSubaccountNettingEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetSubaccountNettingEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetSubaccountNettingEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # methods -
    MyKalshiGetSubaccountNettingEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetCreditHistoryEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/credit_history` endpoint.
This endpoint returns the credits to your account, newest first.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of credits on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest time a credit was created, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the time before which a credit was created, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetCreditHistoryEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetCreditHistoryEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetCreditHistoryEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}

    # methods -
    MyKalshiGetCreditHistoryEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetDepositsEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/deposits` endpoint.
This endpoint returns the deposits into your account.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of deposits on one page, between `1` and `500`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetDepositsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetDepositsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetDepositsEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetDepositsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetWithdrawalsEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/withdrawals` endpoint.
This endpoint returns the withdrawals from your account.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Union{Nothing,Int64}`: the largest number of withdrawals on one page, between `1` and `500`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetWithdrawalsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetWithdrawalsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetWithdrawalsEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetWithdrawalsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/summary/total_resting_order_value` endpoint.
This endpoint returns the value of your resting orders, in total and by exchange instance.

This endpoint is for the accounts of a futures commission merchant (FCM), a firm that places
orders for its customers. The exchange answers any other account with a `403`.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # methods -
    MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetTargetBalanceAllocationEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `GET /portfolio/target_balance_allocation` endpoint.
This endpoint returns the target share of your balance that each exchange instance holds.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetTargetBalanceAllocationEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetTargetBalanceAllocationEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetTargetBalanceAllocationEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # methods -
    MyKalshiGetTargetBalanceAllocationEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiSetTargetBalanceAllocationEndpointModel <: AbstractKalshiPortfolioEndpointModel

Endpoint model for the Kalshi `POST /portfolio/target_balance_allocation` endpoint.
This endpoint sets the target share of your balance that each exchange instance holds.

The exchange moves your balance between the exchange instances to keep these shares. The
shares must add up to 100. An empty `allocations` list switches the automatic moves off.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `allocations::Vector{Dict{String,Any}}`: the shares, one dictionary for each exchange instance with the keys `"exchange_index"` and `"percent"`, at most `101` exchange instances. The percent is a whole number between `0` and `100`.
- `resting_margin_reservation::Union{Nothing,String}`: the collateral that an automatic move leaves behind for your resting orders: `"none"`, `"max"`, or `"sum"`. The value `"none"` leaves nothing, `"max"` leaves the largest commitment of one side of one market, and `"sum"` leaves the margin of every resting order. The exchange uses `"sum"` when the key is left out. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiSetTargetBalanceAllocationEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiSetTargetBalanceAllocationEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiSetTargetBalanceAllocationEndpointModel <: AbstractKalshiPortfolioEndpointModel

    # data -
    allocations::Vector{Dict{String,Any}}
    resting_margin_reservation::Union{Nothing,String}

    # methods -
    MyKalshiSetTargetBalanceAllocationEndpointModel() = new(); # empty, the build method sets the fields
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

"""
    mutable struct MyKalshiCreateOrderWithExitTriggerEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `POST /portfolio/events/orders/with_exit_trigger` endpoint.
This endpoint places one order with a take-profit or stop-loss bracket attached, and returns the order.

The [`submit`](@ref) function builds this model for you when you pass it the `exit_trigger`
keyword, so you rarely build this model yourself.

This endpoint **writes**. It sends the `payload` field as the JSON body of a
`POST` request, and it is never paginated.

### Fields
- `payload::Dict{String,Any}`: the JSON body of the request, as a dictionary.

### Constructors
- `MyKalshiCreateOrderWithExitTriggerEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateOrderWithExitTriggerEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateOrderWithExitTriggerEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    payload::Dict{String,Any}

    # methods -
    MyKalshiCreateOrderWithExitTriggerEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetOrderGroupsEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `GET /portfolio/order_groups` endpoint.
This endpoint returns your order groups.

An order group is a set of orders that share a limit on the contracts matched over a
short rolling window. When the contracts matched in the window pass the limit, the exchange
cancels every order in the group, and takes no new order in the group until the group is
reset.

### Fields
- `subaccount::Union{Nothing,Int64}`: the subaccount whose order groups to read, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetOrderGroupsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetOrderGroupsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetOrderGroupsEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetOrderGroupsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `POST /portfolio/order_groups/create` endpoint.
This endpoint creates an order group, a set of orders that share a limit on the contracts matched over a rolling window.

The window is 15 seconds on the production exchange and 3 seconds on the demo exchange. When
the contracts matched in the window pass the limit, the exchange cancels every order in the
group, and takes no new order in the group until the group is reset.

Give the limit as `contracts_limit` or as `contracts_limit_fp`. When both are given, the
two limits must match.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order group: `0` is the primary account, and `1` to `63` are the numbered subaccounts. Optional; `nothing` leaves it out of the request.
- `contracts_limit::Union{Nothing,Int64}`: the limit of the group, in whole contracts, at least `1`. Optional; `nothing` leaves it out of the request.
- `contracts_limit_fp::Union{Nothing,String}`: the limit of the group as a count of contracts written as text, e.g. `"10.00"`. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance of the order group. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateOrderGroupEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateOrderGroupEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    subaccount::Union{Nothing,Int64}
    contracts_limit::Union{Nothing,Int64}
    contracts_limit_fp::Union{Nothing,String}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateOrderGroupEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `GET /portfolio/order_groups/{order_group_id}` endpoint.
This endpoint returns one order group: its limit, the identifiers of its resting orders, and whether the group has been triggered.

An order group is a set of orders that share a limit on the contracts matched over a
short rolling window. When the contracts matched in the window pass the limit, the exchange
cancels every order in the group, and takes no new order in the group until the group is
reset.

### Fields
- `order_group_id::String`: the identifier of the order group.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order group, when your account has more than one. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetOrderGroupEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetOrderGroupEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_group_id::String
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiGetOrderGroupEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `DELETE /portfolio/order_groups/{order_group_id}` endpoint.
This endpoint deletes an order group and cancels every order in the group.

An order group is a set of orders that share a limit on the contracts matched over a
short rolling window. When the contracts matched in the window pass the limit, the exchange
cancels every order in the group, and takes no new order in the group until the group is
reset.

This endpoint **writes**. It sends a `DELETE` request with no body. The `order_group_id`
field goes into the path, and the `subaccount` and `exchange_index` fields go into the query
string. It is never paginated.

### Fields
- `order_group_id::String`: the identifier of the order group.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order group, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance of the order group. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiDeleteOrderGroupEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteOrderGroupEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_group_id::String
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiDeleteOrderGroupEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiResetOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `PUT /portfolio/order_groups/{order_group_id}/reset` endpoint.
This endpoint resets the count of matched contracts of an order group to zero, so that the group takes orders again.

An order group is a set of orders that share a limit on the contracts matched over a
short rolling window. When the contracts matched in the window pass the limit, the exchange
cancels every order in the group, and takes no new order in the group until the group is
reset.

This endpoint **writes**. It sends a `PUT` request with no body. The `order_group_id` field
goes into the path, and the `subaccount` and `exchange_index` fields go into the query
string. It is never paginated.

### Fields
- `order_group_id::String`: the identifier of the order group.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order group, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance of the order group. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiResetOrderGroupEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiResetOrderGroupEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiResetOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_group_id::String
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiResetOrderGroupEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiTriggerOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `PUT /portfolio/order_groups/{order_group_id}/trigger` endpoint.
This endpoint triggers an order group: the exchange cancels every order in the group and takes no new order in the group until the group is reset.

An order group is a set of orders that share a limit on the contracts matched over a
short rolling window. When the contracts matched in the window pass the limit, the exchange
cancels every order in the group, and takes no new order in the group until the group is
reset.

This endpoint **writes**. It sends a `PUT` request with no body. The `order_group_id` field
goes into the path, and the `subaccount` and `exchange_index` fields go into the query
string. It is never paginated.

### Fields
- `order_group_id::String`: the identifier of the order group.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order group, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance of the order group. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiTriggerOrderGroupEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiTriggerOrderGroupEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiTriggerOrderGroupEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_group_id::String
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}

    # methods -
    MyKalshiTriggerOrderGroupEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiUpdateOrderGroupLimitEndpointModel <: AbstractKalshiTradingEndpointModel

Endpoint model for the Kalshi `PUT /portfolio/order_groups/{order_group_id}/limit` endpoint.
This endpoint changes the limit of an order group.

An order group is a set of orders that share a limit on the contracts matched over a
short rolling window. When the contracts matched in the window pass the limit, the exchange
cancels every order in the group, and takes no new order in the group until the group is
reset.

When the contracts already matched in the window are above the new limit, the exchange
triggers the group at once.

Give the limit as `contracts_limit` or as `contracts_limit_fp`. When both are given, the
two limits must match.

This endpoint **writes**. It sends a `PUT` request. The `order_group_id` field goes into the
path, the `subaccount` and `exchange_index` fields go into the query string, and the
`contracts_limit` and `contracts_limit_fp` fields go into the JSON body. It is never
paginated.

### Fields
- `order_group_id::String`: the identifier of the order group.
- `subaccount::Union{Nothing,Int64}`: the subaccount of the order group, when your account has more than one. Optional; `nothing` leaves it out of the request.
- `exchange_index::Union{Nothing,Int64}`: the exchange instance of the order group. Optional; `nothing` leaves it out of the request.
- `contracts_limit::Union{Nothing,Int64}`: the new limit of the group, in whole contracts, at least `1`. Optional; `nothing` leaves it out of the request.
- `contracts_limit_fp::Union{Nothing,String}`: the new limit of the group as a count of contracts written as text, e.g. `"10.00"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiUpdateOrderGroupLimitEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiUpdateOrderGroupLimitEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiUpdateOrderGroupLimitEndpointModel <: AbstractKalshiTradingEndpointModel

    # data -
    order_group_id::String
    subaccount::Union{Nothing,Int64}
    exchange_index::Union{Nothing,Int64}
    contracts_limit::Union{Nothing,Int64}
    contracts_limit_fp::Union{Nothing,String}

    # methods -
    MyKalshiUpdateOrderGroupLimitEndpointModel() = new(); # empty, the build method sets the fields
end

# === COMMUNICATIONS ENDPOINT MODELS BELOW HERE ============================ #

"""
    mutable struct MyKalshiGetCommunicationsIDEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/id` endpoint.
This endpoint returns your communications identifier, the public name that other traders see on your requests for quotes and on your quotes.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetCommunicationsIDEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetCommunicationsIDEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetCommunicationsIDEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # methods -
    MyKalshiGetCommunicationsIDEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetBlockTradeProposalsEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/block-trade-proposals` endpoint.
This endpoint returns the block trade proposals that you can see.

A block trade is a large trade between two named accounts at an agreed price.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `market_ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of proposals on one page, between `1` and `100`. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"pending"`, `"executed"`, `"cancelled"`, or `"rejected"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetBlockTradeProposalsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetBlockTradeProposalsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetBlockTradeProposalsEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    cursor::Union{Nothing,String}
    market_ticker::Union{Nothing,String}
    limit::Union{Nothing,Int64}
    status::Union{Nothing,String}

    # methods -
    MyKalshiGetBlockTradeProposalsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiProposeBlockTradeEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/block-trade-proposals` endpoint.
This endpoint proposes a block trade, a large trade between two named accounts at an agreed price.

The size must be at least 25,000 contracts, or 50,000 contracts on a market whose event is in
the Sports category. The trade executes once both accounts have accepted the proposal.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `buyer_user_id::String`: the user identifier of the buyer.
- `buyer_subtrader_id::Union{Nothing,String}`: the subtrader of the buyer. Give this key or `buyer_subaccount`, not both. Optional; `nothing` leaves it out of the request.
- `buyer_subaccount::Union{Nothing,Int64}`: the subaccount of the buyer, between `0` and `63`. Give this key or `buyer_subtrader_id`, not both. Optional; `nothing` leaves it out of the request.
- `seller_user_id::String`: the user identifier of the seller.
- `seller_subtrader_id::Union{Nothing,String}`: the subtrader of the seller. Give this key or `seller_subaccount`, not both. Optional; `nothing` leaves it out of the request.
- `seller_subaccount::Union{Nothing,Int64}`: the subaccount of the seller, between `0` and `63`. Give this key or `seller_subtrader_id`, not both. Optional; `nothing` leaves it out of the request.
- `market_ticker::String`: the market of the trade.
- `price_centi_cents::Int64`: the price of one contract, in hundredths of a cent, at least `1`. A price of `5000` is fifty cents.
- `centicount::Int64`: the number of contracts, in hundredths of a contract, at least `1`. A count of `2500000` is 25,000 contracts.
- `maker_side::String`: the side of the maker of the trade: `"yes"` or `"no"`.
- `expiration_ts::String`: the time at which the proposal expires, as RFC 3339 text, e.g. `"2026-12-31T17:00:00Z"`.

### Constructors
- `MyKalshiProposeBlockTradeEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiProposeBlockTradeEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiProposeBlockTradeEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    buyer_user_id::String
    buyer_subtrader_id::Union{Nothing,String}
    buyer_subaccount::Union{Nothing,Int64}
    seller_user_id::String
    seller_subtrader_id::Union{Nothing,String}
    seller_subaccount::Union{Nothing,Int64}
    market_ticker::String
    price_centi_cents::Int64
    centicount::Int64
    maker_side::String
    expiration_ts::String

    # methods -
    MyKalshiProposeBlockTradeEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCancelBlockTradeProposalEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `DELETE /communications/block-trade-proposals/{block_trade_proposal_id}` endpoint.
This endpoint cancels a pending block trade proposal.

Only the account that made the proposal can cancel the proposal.

This endpoint **writes**. It sends a `DELETE` request with no body. The
`block_trade_proposal_id` field goes into the path. It is never paginated.

### Fields
- `block_trade_proposal_id::String`: the identifier of the block trade proposal.

### Constructors
- `MyKalshiCancelBlockTradeProposalEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCancelBlockTradeProposalEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCancelBlockTradeProposalEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    block_trade_proposal_id::String

    # methods -
    MyKalshiCancelBlockTradeProposalEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiAcceptBlockTradeProposalEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/block-trade-proposals/{block_trade_proposal_id}/accept` endpoint.
This endpoint accepts a block trade proposal for your side of the trade.

The trade executes once both sides have accepted the proposal.

This endpoint **writes**. It sends a `POST` request. The `block_trade_proposal_id` field
goes into the path, and the `subtrader_id` and `subaccount` fields go into the JSON body. It
is never paginated.

### Fields
- `block_trade_proposal_id::String`: the identifier of the block trade proposal.
- `subtrader_id::Union{Nothing,String}`: the subtrader to book your side onto. Give this key or `subaccount`, not both. With neither key, your side keeps the account that the proposal named. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to book your side onto, between `0` and `63`. Give this key or `subtrader_id`, not both. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiAcceptBlockTradeProposalEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiAcceptBlockTradeProposalEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiAcceptBlockTradeProposalEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    block_trade_proposal_id::String
    subtrader_id::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiAcceptBlockTradeProposalEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiRejectBlockTradeProposalEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/block-trade-proposals/{block_trade_proposal_id}/reject` endpoint.
This endpoint rejects a pending block trade proposal.

Either account named in the proposal can reject the proposal, except the account that made
the proposal, which cancels the proposal instead.

This endpoint **writes**. It sends a `POST` request with no body. The
`block_trade_proposal_id` field goes into the path. It is never paginated.

### Fields
- `block_trade_proposal_id::String`: the identifier of the block trade proposal.

### Constructors
- `MyKalshiRejectBlockTradeProposalEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiRejectBlockTradeProposalEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiRejectBlockTradeProposalEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    block_trade_proposal_id::String

    # methods -
    MyKalshiRejectBlockTradeProposalEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQsEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfqs` endpoint.
This endpoint returns requests for quotes (RFQs), most recently updated first.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `market_ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: restrict the result to one subaccount. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of RFQs on one page, between `1` and `100`. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"open"` or `"closed"`. Optional; `nothing` leaves it out of the request.
- `creator_user_id::Union{Nothing,String}`: restrict the result to the RFQs of one user. The exchange takes your own user identifier only. Optional; `nothing` leaves it out of the request.
- `user_filter::Union{Nothing,String}`: restrict the result to your own RFQs. The only value is `"self"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetRFQsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQsEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    cursor::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    market_ticker::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    status::Union{Nothing,String}
    creator_user_id::Union{Nothing,String}
    user_filter::Union{Nothing,String}

    # methods -
    MyKalshiGetRFQsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/rfqs` endpoint.
This endpoint creates a request for quote (RFQ) on one market.

An RFQ asks the market makers to quote a price for a size that you name. Give the size as a
count of contracts, with `contracts` or `contracts_fp`, or as a target cost, with
`target_cost_dollars`. The exchange refuses an RFQ with both sizes, and an RFQ with neither.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `market_ticker::String`: the market to request quotes on.
- `contracts::Union{Nothing,Int64}`: the size of the RFQ, in whole contracts. Optional; `nothing` leaves it out of the request.
- `contracts_fp::Union{Nothing,String}`: the size of the RFQ as a count of contracts written as text, e.g. `"10.00"`. Optional; `nothing` leaves it out of the request.
- `target_cost_centi_cents::Union{Nothing,Int64}`: the target cost, in hundredths of a cent. Kalshi has deprecated this key; use `target_cost_dollars`. Optional; `nothing` leaves it out of the request.
- `target_cost_dollars::Union{Nothing,String}`: the size of the RFQ as the cost you want to pay, in dollars written as text, e.g. `"25.00"`. Optional; `nothing` leaves it out of the request.
- `target_cost_excludes_fees::Union{Nothing,Bool}`: whether the target cost is the cost before fees. When the value is `false`, which the exchange uses when the key is left out, the target cost covers the fees too. Optional; `nothing` leaves it out of the request.
- `obscure_creator_id::Union{Nothing,Bool}`: whether to hide your communications identifier from other users until a quote executes. Optional; `nothing` leaves it out of the request.
- `rest_remainder::Bool`: whether the part of the RFQ that does not execute stays open.
- `replace_existing::Union{Nothing,Bool}`: whether to close your oldest open RFQs to make room for this RFQ. Optional; `nothing` leaves it out of the request.
- `subtrader_id::Union{Nothing,String}`: the subtrader to create the RFQ for, for FCM members only. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to create the RFQ for: `0` is the primary account, and `1` to `63` are the numbered subaccounts. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateRFQEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateRFQEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    market_ticker::String
    contracts::Union{Nothing,Int64}
    contracts_fp::Union{Nothing,String}
    target_cost_centi_cents::Union{Nothing,Int64}
    target_cost_dollars::Union{Nothing,String}
    target_cost_excludes_fees::Union{Nothing,Bool}
    obscure_creator_id::Union{Nothing,Bool}
    rest_remainder::Bool
    replace_existing::Union{Nothing,Bool}
    subtrader_id::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateRFQEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfqs/{rfq_id}` endpoint.
This endpoint returns one request for quote (RFQ).

### Fields
- `rfq_id::String`: the identifier of the RFQ, as the exchange returned it when the RFQ was created.

### Constructors
- `MyKalshiGetRFQEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String

    # methods -
    MyKalshiGetRFQEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `DELETE /communications/rfqs/{rfq_id}` endpoint.
This endpoint deletes one request for quote (RFQ).

This endpoint **writes**. It sends a `DELETE` request with no body. The `rfq_id` field goes
into the path. It is never paginated.

### Fields
- `rfq_id::String`: the identifier of the RFQ, as the exchange returned it when the RFQ was created.

### Constructors
- `MyKalshiDeleteRFQEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteRFQEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteRFQEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String

    # methods -
    MyKalshiDeleteRFQEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfqs/{rfq_id}/quotes/{quote_id}` endpoint.
This endpoint returns one quote on a request for quote (RFQ).

### Fields
- `rfq_id::String`: the identifier of the RFQ, as the exchange returned it when the RFQ was created.
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.

### Constructors
- `MyKalshiGetRFQQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String
    quote_id::String

    # methods -
    MyKalshiGetRFQQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `DELETE /communications/rfqs/{rfq_id}/quotes/{quote_id}` endpoint.
This endpoint deletes one quote on a request for quote (RFQ), so that the quote can no longer be accepted.

This endpoint **writes**. It sends a `DELETE` request with no body. The `rfq_id` and
`quote_id` fields go into the path. It is never paginated.

### Fields
- `rfq_id::String`: the identifier of the RFQ, as the exchange returned it when the RFQ was created.
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.

### Constructors
- `MyKalshiDeleteRFQQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteRFQQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String
    quote_id::String

    # methods -
    MyKalshiDeleteRFQQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiAcceptRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/accept` endpoint.
This endpoint accepts one quote on a request for quote (RFQ).

The maker of the quote then has to confirm the quote before the trade executes.

This endpoint **writes**. It sends a `PUT` request. The `rfq_id` and `quote_id` fields go
into the path, and the `accepted_side` field goes into the JSON body. It is never paginated.

### Fields
- `rfq_id::String`: the identifier of the RFQ, as the exchange returned it when the RFQ was created.
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.
- `accepted_side::String`: the side of the quote to accept: `"yes"` or `"no"`.

### Constructors
- `MyKalshiAcceptRFQQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiAcceptRFQQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiAcceptRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String
    quote_id::String
    accepted_side::String

    # methods -
    MyKalshiAcceptRFQQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiConfirmRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `PUT /communications/rfqs/{rfq_id}/quotes/{quote_id}/confirm` endpoint.
This endpoint confirms a quote of yours that was accepted on a request for quote (RFQ), which starts the timer for the trade to execute.

This endpoint **writes**. It sends a `PUT` request with no body. The `rfq_id` and `quote_id`
fields go into the path. It is never paginated.

### Fields
- `rfq_id::String`: the identifier of the RFQ, as the exchange returned it when the RFQ was created.
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.

### Constructors
- `MyKalshiConfirmRFQQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiConfirmRFQQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiConfirmRFQQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String
    quote_id::String

    # methods -
    MyKalshiConfirmRFQQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQBatchesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfq_batches` endpoint.
This endpoint returns batches of requests for quotes (RFQs), most recently updated first, each with its child RFQs.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: restrict the result to one subaccount. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of batches on one page, between `1` and `20`. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"open"`, `"accepted"`, or `"closed"`. Optional; `nothing` leaves it out of the request.
- `user_filter::Union{Nothing,String}`: restrict the result to your own batches. The only value is `"self"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetRFQBatchesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQBatchesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQBatchesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    cursor::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    status::Union{Nothing,String}
    user_filter::Union{Nothing,String}

    # methods -
    MyKalshiGetRFQBatchesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/rfq_batches` endpoint.
This endpoint creates a batch of requests for quotes (RFQs), one on each of several combo markets.

A combo market pays on several outcomes together, like a parlay. Each child of the batch is
an RFQ on one combo market. Accepting the batch accepts every child or none, and the children
then execute together: no child trades unless every child fills in full.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `children::Vector{Dict{String,Any}}`: the combo markets to request quotes on, one dictionary for each child RFQ, between `2` and `57` child RFQs. A child names an existing combo market with the key `"market_ticker"`, or names the legs of the combo with the key `"selected_markets"`. A child can set its own size with the key `"contracts_fp"` or the key `"target_cost_dollars"`.
- `mve_collection_ticker::Union{Nothing,String}`: the multivariate event collection in which a child that uses `"selected_markets"` is looked up or created. Optional; `nothing` leaves it out of the request.
- `contracts_fp::Union{Nothing,String}`: the size of every child that sets no size of its own, as a count of contracts written as text, e.g. `"10.00"`. Give at most one of `contracts_fp` and `target_cost_dollars`. Optional; `nothing` leaves it out of the request.
- `target_cost_dollars::Union{Nothing,String}`: the size of every child that sets no size of its own, as a target cost in dollars written as text, e.g. `"25.00"`. Optional; `nothing` leaves it out of the request.
- `target_cost_excludes_fees::Union{Nothing,Bool}`: whether the target cost is the cost before fees. Optional; `nothing` leaves it out of the request.
- `rest_remainder::Union{Nothing,Bool}`: whether a remainder stays open. The value must be `false`: a batch executes in full or not at all. Optional; `nothing` leaves it out of the request.
- `replace_existing::Union{Nothing,Bool}`: whether to close your oldest open RFQ batches to make room for this batch. Optional; `nothing` leaves it out of the request.
- `obscure_creator_id::Union{Nothing,Bool}`: whether to hide your communications identifier from other users until a quote executes. Optional; `nothing` leaves it out of the request.
- `client_batch_id::Union{Nothing,String}`: a key of your own for the batch, at most 64 characters, that no other RFQ batch of yours uses. Optional; `nothing` leaves it out of the request.
- `subtrader_id::Union{Nothing,String}`: the subtrader to create the batch for, for FCM members only. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to create the batch for: `0` is the primary account, and `1` to `63` are the numbered subaccounts. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateRFQBatchEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateRFQBatchEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    children::Vector{Dict{String,Any}}
    mve_collection_ticker::Union{Nothing,String}
    contracts_fp::Union{Nothing,String}
    target_cost_dollars::Union{Nothing,String}
    target_cost_excludes_fees::Union{Nothing,Bool}
    rest_remainder::Union{Nothing,Bool}
    replace_existing::Union{Nothing,Bool}
    obscure_creator_id::Union{Nothing,Bool}
    client_batch_id::Union{Nothing,String}
    subtrader_id::Union{Nothing,String}
    subaccount::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateRFQBatchEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfq_batches/{rfq_batch_id}` endpoint.
This endpoint returns one batch of requests for quotes (RFQs), with its child RFQs.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Constructors
- `MyKalshiGetRFQBatchEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQBatchEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String

    # methods -
    MyKalshiGetRFQBatchEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `DELETE /communications/rfq_batches/{rfq_batch_id}` endpoint.
This endpoint closes a batch of requests for quotes (RFQs) and every child RFQ of the batch.

A batch that has been accepted can no longer be closed.

This endpoint **writes**. It sends a `DELETE` request with no body. The `rfq_batch_id` field
goes into the path. It is never paginated.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Constructors
- `MyKalshiDeleteRFQBatchEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteRFQBatchEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String

    # methods -
    MyKalshiDeleteRFQBatchEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQBatchBestQuotesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfq_batches/{rfq_batch_id}/best_quotes` endpoint.
This endpoint returns the best open bid on each side of every child of your batch of requests for quotes (RFQs).

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Constructors
- `MyKalshiGetRFQBatchBestQuotesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQBatchBestQuotesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQBatchBestQuotesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String

    # methods -
    MyKalshiGetRFQBatchBestQuotesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiAcceptRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `PUT /communications/rfq_batches/{rfq_batch_id}/accept` endpoint.
This endpoint accepts every child of your batch of requests for quotes (RFQs) on one side, each child from the maker with the best quote on that side.

This endpoint **writes**. It sends a `PUT` request. The `rfq_batch_id` field goes into the
path, and the other fields go into the JSON body. It is never paginated.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.
- `accepted_side::String`: the side to accept on every child: `"yes"` or `"no"`.
- `min_bids::Vector{Dict{String,Any}}`: the lowest bid you accept for each child, one dictionary for each child with the keys `"rfq_id"` and `"bid_dollars"`, between `2` and `57` children. The accept fails when the best bid of a child is now below the bid given for that child.
- `client_order_id::Union{Nothing,String}`: a key of your own for the accept, so that a retry returns the result of the accept that succeeded. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiAcceptRFQBatchEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiAcceptRFQBatchEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiAcceptRFQBatchEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String
    accepted_side::String
    min_bids::Vector{Dict{String,Any}}
    client_order_id::Union{Nothing,String}

    # methods -
    MyKalshiAcceptRFQBatchEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetRFQBatchQuotesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/rfq_batches/{rfq_batch_id}/quotes` endpoint.
This endpoint returns the batch quotes on a batch of requests for quotes (RFQs) that you can see.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.

### Constructors
- `MyKalshiGetRFQBatchQuotesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetRFQBatchQuotesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetRFQBatchQuotesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String

    # methods -
    MyKalshiGetRFQBatchQuotesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateRFQBatchQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/rfq_batches/{rfq_batch_id}/quotes` endpoint.
This endpoint quotes every child of a batch of requests for quotes (RFQs).

This endpoint **writes**. It sends a `POST` request. The `rfq_batch_id` field goes into the
path, and the other fields go into the JSON body. It is never paginated.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.
- `quotes::Vector{Dict{String,Any}}`: the prices, one dictionary for each child RFQ with the keys `"rfq_id"`, `"yes_bid"`, and `"no_bid"`, between `2` and `57` child RFQs. The two bids are in dollars written as text, e.g. `"0.5600"`.
- `rest_remainder::Bool`: whether the part of each child quote that does not execute stays open.
- `post_only::Union{Nothing,Bool}`: whether a resting order of yours that would take liquidity is cancelled in place of trading. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to place the batch quote under. Optional; `nothing` leaves it out of the request.
- `allowed_leg_misses::Union{Nothing,Int64}`: the number of legs that may miss, as the child RFQs of the batch state it. The key is required when that number is above `0`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateRFQBatchQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateRFQBatchQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateRFQBatchQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String
    quotes::Vector{Dict{String,Any}}
    rest_remainder::Bool
    post_only::Union{Nothing,Bool}
    subaccount::Union{Nothing,Int64}
    allowed_leg_misses::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateRFQBatchQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteRFQBatchQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `DELETE /communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}` endpoint.
This endpoint withdraws one of your open batch quotes, so that the batch quote can no longer be accepted.

This endpoint **writes**. It sends a `DELETE` request with no body. The `rfq_batch_id` and
`batch_quote_id` fields go into the path. It is never paginated.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.
- `batch_quote_id::String`: the identifier of the batch quote, as the exchange returned it when the batch quote was created.

### Constructors
- `MyKalshiDeleteRFQBatchQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteRFQBatchQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteRFQBatchQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String
    batch_quote_id::String

    # methods -
    MyKalshiDeleteRFQBatchQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiConfirmRFQBatchQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `PUT /communications/rfq_batches/{rfq_batch_id}/quotes/{batch_quote_id}/confirm` endpoint.
This endpoint confirms the children that your batch quote won on a batch of requests for quotes (RFQs).

Nothing executes until every maker that won a child has confirmed. When one of those makers
misses the deadline, the whole batch closes without a trade.

This endpoint **writes**. It sends a `PUT` request with no body. The `rfq_batch_id` and
`batch_quote_id` fields go into the path. It is never paginated.

### Fields
- `rfq_batch_id::String`: the identifier of the RFQ batch, as the exchange returned it when the batch was created.
- `batch_quote_id::String`: the identifier of the batch quote, as the exchange returned it when the batch quote was created.

### Constructors
- `MyKalshiConfirmRFQBatchQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiConfirmRFQBatchQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiConfirmRFQBatchQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_batch_id::String
    batch_quote_id::String

    # methods -
    MyKalshiConfirmRFQBatchQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetQuotesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/quotes` endpoint.
This endpoint returns the quotes that you created and the quotes on your requests for quotes (RFQs).

Set `user_filter`, `rfq_user_filter`, or both: the exchange answers a request that names no
creator with a `403`.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest time a quote was last updated, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest time a quote was last updated, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of quotes on one page, between `1` and `500`. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"open"`, `"accepted"`, `"confirmed"`, `"executed"`, or `"cancelled"`. Optional; `nothing` leaves it out of the request.
- `quote_creator_user_id::Union{Nothing,String}`: restrict the result to the quotes that one user created. Kalshi has deprecated this key; use `user_filter`. Optional; `nothing` leaves it out of the request.
- `user_filter::Union{Nothing,String}`: restrict the result to the quotes that you created. The only value is `"self"`. Optional; `nothing` leaves it out of the request.
- `rfq_user_filter::Union{Nothing,String}`: restrict the result to the quotes on the RFQs that you created. The only value is `"self"`. Optional; `nothing` leaves it out of the request.
- `rfq_creator_user_id::Union{Nothing,String}`: restrict the result to the quotes on the RFQs of one user. Kalshi has deprecated this key; use `rfq_user_filter`. Optional; `nothing` leaves it out of the request.
- `rfq_creator_subtrader_id::Union{Nothing,String}`: restrict the result to the quotes on the RFQs of one subtrader, for FCM members only. Optional; `nothing` leaves it out of the request.
- `rfq_id::Union{Nothing,String}`: restrict the result to the quotes on one RFQ. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetQuotesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetQuotesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetQuotesEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    cursor::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    limit::Union{Nothing,Int64}
    status::Union{Nothing,String}
    quote_creator_user_id::Union{Nothing,String}
    user_filter::Union{Nothing,String}
    rfq_user_filter::Union{Nothing,String}
    rfq_creator_user_id::Union{Nothing,String}
    rfq_creator_subtrader_id::Union{Nothing,String}
    rfq_id::Union{Nothing,String}

    # methods -
    MyKalshiGetQuotesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `POST /communications/quotes` endpoint.
This endpoint creates a quote in answer to a request for quote (RFQ).

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `rfq_id::String`: the identifier of the RFQ to quote on.
- `yes_bid::String`: the price you bid for YES, in dollars written as text, e.g. `"0.5600"`.
- `no_bid::String`: the price you bid for NO, in dollars written as text, e.g. `"0.4200"`.
- `rest_remainder::Bool`: whether the part of the quote that does not execute stays open.
- `post_only::Union{Nothing,Bool}`: whether a resting order of yours that would take liquidity is cancelled in place of trading. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the subaccount to place the quote under. Optional; `nothing` leaves it out of the request.
- `allowed_leg_misses::Union{Nothing,Int64}`: the number of legs that may miss, as the RFQ states it. The key is required when that number is above `0`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    rfq_id::String
    yes_bid::String
    no_bid::String
    rest_remainder::Bool
    post_only::Union{Nothing,Bool}
    subaccount::Union{Nothing,Int64}
    allowed_leg_misses::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetQuoteStatsEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/quotes/stats` endpoint.
This endpoint returns how many of your latest 10,000 accepted quotes you went on to confirm.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetQuoteStatsEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetQuoteStatsEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetQuoteStatsEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # methods -
    MyKalshiGetQuoteStatsEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `GET /communications/quotes/{quote_id}` endpoint.
This endpoint returns one quote.

Kalshi has deprecated this endpoint. Use [`MyKalshiGetRFQQuoteEndpointModel`](@ref) in its place.

### Fields
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.

### Constructors
- `MyKalshiGetQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    quote_id::String

    # methods -
    MyKalshiGetQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `DELETE /communications/quotes/{quote_id}` endpoint.
This endpoint deletes one quote, so that the quote can no longer be accepted.

Kalshi has deprecated this endpoint. Use [`MyKalshiDeleteRFQQuoteEndpointModel`](@ref) in its place.

This endpoint **writes**. It sends a `DELETE` request with no body. The `quote_id` field
goes into the path. It is never paginated.

### Fields
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.

### Constructors
- `MyKalshiDeleteQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    quote_id::String

    # methods -
    MyKalshiDeleteQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiAcceptQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `PUT /communications/quotes/{quote_id}/accept` endpoint.
This endpoint accepts one quote.

Kalshi has deprecated this endpoint. Use [`MyKalshiAcceptRFQQuoteEndpointModel`](@ref) in its place.

This endpoint **writes**. It sends a `PUT` request. The `quote_id` field goes into the path,
and the `accepted_side` field goes into the JSON body. It is never paginated.

### Fields
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.
- `accepted_side::String`: the side of the quote to accept: `"yes"` or `"no"`.

### Constructors
- `MyKalshiAcceptQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiAcceptQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiAcceptQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    quote_id::String
    accepted_side::String

    # methods -
    MyKalshiAcceptQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiConfirmQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

Endpoint model for the Kalshi `PUT /communications/quotes/{quote_id}/confirm` endpoint.
This endpoint confirms a quote of yours that was accepted, which starts the timer for the trade to execute.

Kalshi has deprecated this endpoint. Use [`MyKalshiConfirmRFQQuoteEndpointModel`](@ref) in its place.

This endpoint **writes**. It sends a `PUT` request with no body. The `quote_id` field goes
into the path. It is never paginated.

### Fields
- `quote_id::String`: the identifier of the quote, as the exchange returned it when the quote was created.

### Constructors
- `MyKalshiConfirmQuoteEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiConfirmQuoteEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiConfirmQuoteEndpointModel <: AbstractKalshiCommunicationsEndpointModel

    # data -
    quote_id::String

    # methods -
    MyKalshiConfirmQuoteEndpointModel() = new(); # empty, the build method sets the fields
end

# === ACCOUNT ENDPOINT MODELS BELOW HERE =================================== #

"""
    mutable struct MyKalshiGetApiKeysEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `GET /api_keys` endpoint.
This endpoint returns the API keys of your account.

### Fields
- `fcm_subtrader_id::Union{Nothing,String}`: restrict the result to the keys bound to one FCM subtrader. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetApiKeysEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetApiKeysEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetApiKeysEndpointModel <: AbstractKalshiAccountEndpointModel

    # data -
    fcm_subtrader_id::Union{Nothing,String}

    # methods -
    MyKalshiGetApiKeysEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateApiKeyEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `POST /api_keys` endpoint.
This endpoint registers a public key of your own as a new API key.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `name::String`: a name for the key, which says what the key is for.
- `public_key::String`: the RSA or Ed25519 public key, in PEM format.
- `scopes::Union{Nothing,Vector{String}}`: the scopes to grant to the key: `"read"`, `"write"`, `"read::block_trade_accept"`, `"read::portfolio_balance"`, `"write::trade"`, `"write::transfer"`, `"write::fcm_risk"`, or `"write::block_trade_accept"`. The exchange grants `"read"` and `"write"` when the key is left out. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the one subaccount that the key may read and trade on, between `0` and `63`. Optional; `nothing` leaves it out of the request.
- `fcm_subtrader_id::Union{Nothing,String}`: the one FCM subtrader that the key is bound to, for FCM members only. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateApiKeyEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateApiKeyEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateApiKeyEndpointModel <: AbstractKalshiAccountEndpointModel

    # data -
    name::String
    public_key::String
    scopes::Union{Nothing,Vector{String}}
    subaccount::Union{Nothing,Int64}
    fcm_subtrader_id::Union{Nothing,String}

    # methods -
    MyKalshiCreateApiKeyEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGenerateApiKeyEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `POST /api_keys/generate` endpoint.
This endpoint creates a new API key with its key pair, and returns the private key.

The exchange keeps the public key and returns the private key once. The private key cannot
be read again, so store the private key when the response arrives.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `name::String`: a name for the key, which says what the key is for.
- `key_type::Union{Nothing,String}`: the signature algorithm of the key pair: `"rsa"` or `"ed25519"`. The exchange uses `"rsa"` when the key is left out. Optional; `nothing` leaves it out of the request.
- `scopes::Union{Nothing,Vector{String}}`: the scopes to grant to the key: `"read"`, `"write"`, `"read::block_trade_accept"`, `"read::portfolio_balance"`, `"write::trade"`, `"write::transfer"`, `"write::fcm_risk"`, or `"write::block_trade_accept"`. The exchange grants `"read"` and `"write"` when the key is left out. Optional; `nothing` leaves it out of the request.
- `subaccount::Union{Nothing,Int64}`: the one subaccount that the key may read and trade on, between `0` and `63`. Optional; `nothing` leaves it out of the request.
- `fcm_subtrader_id::Union{Nothing,String}`: the one FCM subtrader that the key is bound to, for FCM members only. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGenerateApiKeyEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGenerateApiKeyEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGenerateApiKeyEndpointModel <: AbstractKalshiAccountEndpointModel

    # data -
    name::String
    key_type::Union{Nothing,String}
    scopes::Union{Nothing,Vector{String}}
    subaccount::Union{Nothing,Int64}
    fcm_subtrader_id::Union{Nothing,String}

    # methods -
    MyKalshiGenerateApiKeyEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteApiKeyEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `DELETE /api_keys/{api_key}` endpoint.
This endpoint deletes one API key for good.

A deleted key can no longer sign a request, and the deletion cannot be undone. Deleting the
key that the client signs with locks that client out.

This endpoint **writes**. It sends a `DELETE` request with no body. The `api_key` field goes
into the path. It is never paginated.

### Fields
- `api_key::String`: the identifier of the API key to delete.

### Constructors
- `MyKalshiDeleteApiKeyEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteApiKeyEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteApiKeyEndpointModel <: AbstractKalshiAccountEndpointModel

    # data -
    api_key::String

    # methods -
    MyKalshiDeleteApiKeyEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetAccountApiLimitsEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `GET /account/limits` endpoint.
This endpoint returns the API usage tier of your account and the rate limits of the tier.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetAccountApiLimitsEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetAccountApiLimitsEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetAccountApiLimitsEndpointModel <: AbstractKalshiAccountEndpointModel

    # methods -
    MyKalshiGetAccountApiLimitsEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiUpgradeAccountApiUsageLevelEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `POST /account/api_usage_level/upgrade` endpoint.
This endpoint upgrades your account to the Advanced API usage tier.

The exchange grants the upgrade when at least 1 of your last 100 orders was placed through the API.

This endpoint **writes**. It sends a `POST` request with no body, and it is never paginated.

### Constructors
- `MyKalshiUpgradeAccountApiUsageLevelEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiUpgradeAccountApiUsageLevelEndpointModel)` returns the same model.
"""
mutable struct MyKalshiUpgradeAccountApiUsageLevelEndpointModel <: AbstractKalshiAccountEndpointModel

    # methods -
    MyKalshiUpgradeAccountApiUsageLevelEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `GET /account/api_usage_level/volume_progress` endpoint.
This endpoint returns your trading volume counted toward the API usage tiers that are earned by volume.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel <: AbstractKalshiAccountEndpointModel

    # methods -
    MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetAccountEndpointCostsEndpointModel <: AbstractKalshiAccountEndpointModel

Endpoint model for the Kalshi `GET /account/endpoint_costs` endpoint.
This endpoint returns the endpoints whose rate-limit cost differs from the default cost.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetAccountEndpointCostsEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetAccountEndpointCostsEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetAccountEndpointCostsEndpointModel <: AbstractKalshiAccountEndpointModel

    # methods -
    MyKalshiGetAccountEndpointCostsEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

# === LIVE DATA ENDPOINT MODELS BELOW HERE ================================= #

"""
    mutable struct MyKalshiGetLiveDataByMilestoneEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/milestone/{milestone_id}` endpoint.
This endpoint returns the live data of one milestone, e.g. the score and the status of a game.

A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race.

### Fields
- `milestone_id::String`: the identifier of the milestone.
- `include_player_stats::Union{Nothing,Bool}`: whether to include the statistics of each player, for the sports where Kalshi has them. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetLiveDataByMilestoneEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetLiveDataByMilestoneEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetLiveDataByMilestoneEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    milestone_id::String
    include_player_stats::Union{Nothing,Bool}

    # methods -
    MyKalshiGetLiveDataByMilestoneEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetLiveDataEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/{type}/milestone/{milestone_id}` endpoint.
This endpoint returns the live data of one milestone, with the type of the live data in the path.

A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race.

Kalshi keeps this endpoint for older code. Use
[`MyKalshiGetLiveDataByMilestoneEndpointModel`](@ref), which needs no type.

### Fields
- `type::String`: the type of the live data, which is the type of the milestone, e.g. `"football_game"`.
- `milestone_id::String`: the identifier of the milestone.
- `include_player_stats::Union{Nothing,Bool}`: whether to include the statistics of each player, for the sports where Kalshi has them. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetLiveDataEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetLiveDataEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetLiveDataEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    type::String
    milestone_id::String
    include_player_stats::Union{Nothing,Bool}

    # methods -
    MyKalshiGetLiveDataEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetLiveDatasEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/batch` endpoint.
This endpoint returns the live data of several milestones in one request.

A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race.

### Fields
- `milestone_ids::Vector{String}`: the identifiers of the milestones, between `1` and `100` identifiers.
- `include_player_stats::Union{Nothing,Bool}`: whether to include the statistics of each player, for the sports where Kalshi has them. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetLiveDatasEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetLiveDatasEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetLiveDatasEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    milestone_ids::Vector{String}
    include_player_stats::Union{Nothing,Bool}

    # methods -
    MyKalshiGetLiveDatasEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetGameStatsEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/milestone/{milestone_id}/game_stats` endpoint.
This endpoint returns the play-by-play statistics of the game of one milestone.

A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race.

### Fields
- `milestone_id::String`: the identifier of the milestone.

### Constructors
- `MyKalshiGetGameStatsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetGameStatsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetGameStatsEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    milestone_id::String

    # methods -
    MyKalshiGetGameStatsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetEventLiveDataEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/events/{event_ticker}` endpoint.
This endpoint returns the live data of one event, e.g. a price chart or weather observations.

### Fields
- `event_ticker::String`: the event ticker.
- `range::Union{Nothing,String}`: the window of time to return, e.g. `"15min"`, `"1h"`, or `"1d"`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetEventLiveDataEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetEventLiveDataEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetEventLiveDataEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    event_ticker::String
    range::Union{Nothing,String}

    # methods -
    MyKalshiGetEventLiveDataEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetWeatherIndexEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/weather/{city}` endpoint.
This endpoint returns Kalshi's temperature index of one city, minute by minute, in degrees Fahrenheit.

### Fields
- `city::String`: the city of the index, e.g. `"miami"`.
- `from::Union{Nothing,Int64}`: the start of the window, as a unix timestamp in milliseconds. Give `from` together with `to`. Optional; `nothing` leaves it out of the request.
- `to::Union{Nothing,Int64}`: the end of the window, as a unix timestamp in milliseconds. Optional; `nothing` leaves it out of the request.
- `last_sec::Union{Nothing,Int64}`: the length of a window that ends now, in seconds. Give this key, or `from` and `to`, and not both. Optional; `nothing` leaves it out of the request.
- `detailed::Union{Nothing,Bool}`: whether to include the reading of each weather station on every point. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetWeatherIndexEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetWeatherIndexEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetWeatherIndexEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    city::String
    from::Union{Nothing,Int64}
    to::Union{Nothing,Int64}
    last_sec::Union{Nothing,Int64}
    detailed::Union{Nothing,Bool}

    # methods -
    MyKalshiGetWeatherIndexEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetWeatherIndexCalibrationsEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /live_data/weather/{city}/calibrations` endpoint.
This endpoint returns the history of the settings behind the temperature index of one city: the station weights and the offsets, by the time each setting took effect.

### Fields
- `city::String`: the city of the index, e.g. `"miami"`.

### Constructors
- `MyKalshiGetWeatherIndexCalibrationsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetWeatherIndexCalibrationsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetWeatherIndexCalibrationsEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    city::String

    # methods -
    MyKalshiGetWeatherIndexCalibrationsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetStructuredTargetsEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /structured_targets` endpoint.
This endpoint returns structured targets, Kalshi's records of what markets refer to, each with a name, a type, and details.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `page_size` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `ids::Union{Nothing,Vector{String}}`: restrict the result to these identifiers, at most `2000` identifiers. Optional; `nothing` leaves it out of the request.
- `type::Union{Nothing,String}`: restrict by the type of the structured target. Optional; `nothing` leaves it out of the request.
- `competition::Union{Nothing,String}`: restrict by competition, e.g. a league, a conference, or a tour. Optional; `nothing` leaves it out of the request.
- `page_size::Union{Nothing,Int64}`: the largest number of structured targets on one page, between `1` and `2000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetStructuredTargetsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetStructuredTargetsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetStructuredTargetsEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    ids::Union{Nothing,Vector{String}}
    type::Union{Nothing,String}
    competition::Union{Nothing,String}
    page_size::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetStructuredTargetsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetStructuredTargetEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /structured_targets/{structured_target_id}` endpoint.
This endpoint returns one structured target, Kalshi's record of something that markets refer to.

### Fields
- `structured_target_id::String`: the identifier of the structured target.

### Constructors
- `MyKalshiGetStructuredTargetEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetStructuredTargetEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetStructuredTargetEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    structured_target_id::String

    # methods -
    MyKalshiGetStructuredTargetEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMilestoneEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /milestones/{milestone_id}` endpoint.
This endpoint returns one milestone.

A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race.

### Fields
- `milestone_id::String`: the identifier of the milestone.

### Constructors
- `MyKalshiGetMilestoneEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMilestoneEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMilestoneEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    milestone_id::String

    # methods -
    MyKalshiGetMilestoneEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetMilestonesEndpointModel <: AbstractKalshiLiveDataEndpointModel

Endpoint model for the Kalshi `GET /milestones` endpoint.
This endpoint returns milestones.

A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `limit::Int64`: the largest number of milestones on one page, between `1` and `500`.
- `minimum_start_date::Union{Nothing,String}`: the earliest start of a milestone, as RFC 3339 text, e.g. `"2026-12-31T00:00:00Z"`. Optional; `nothing` leaves it out of the request.
- `category::Union{Nothing,String}`: restrict by category, e.g. `"Sports"` or `"Elections"`. Optional; `nothing` leaves it out of the request.
- `competition::Union{Nothing,String}`: restrict by competition, e.g. `"Pro Football"`. Optional; `nothing` leaves it out of the request.
- `source_id::Union{Nothing,String}`: restrict by the identifier of the source. Optional; `nothing` leaves it out of the request.
- `type::Union{Nothing,String}`: restrict by the type of the milestone, e.g. `"football_game"`. Optional; `nothing` leaves it out of the request.
- `related_event_ticker::Union{Nothing,String}`: restrict the result to the milestones of one event. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `min_updated_ts::Union{Nothing,Int64}`: return the milestones whose details changed after this time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetMilestonesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetMilestonesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetMilestonesEndpointModel <: AbstractKalshiLiveDataEndpointModel

    # data -
    limit::Int64
    minimum_start_date::Union{Nothing,String}
    category::Union{Nothing,String}
    competition::Union{Nothing,String}
    source_id::Union{Nothing,String}
    type::Union{Nothing,String}
    related_event_ticker::Union{Nothing,String}
    cursor::Union{Nothing,String}
    min_updated_ts::Union{Nothing,Int64}

    # methods -
    MyKalshiGetMilestonesEndpointModel() = new(); # empty, the build method sets the fields
end

# === MARKET CREATION ENDPOINT MODELS BELOW HERE =========================== #

"""
    mutable struct MyKalshiCreateWeatherPointMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `POST /weather_point_markets` endpoint.
This endpoint returns the weather market for one location, one window of time, and one threshold, and creates the market when there is none yet.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `latitude::Float64`: the latitude of the location, in degrees.
- `longitude::Float64`: the longitude of the location, in degrees.
- `variable::String`: what the market measures over its window: `"precip_hours"`, `"precip_total"`, `"max_temp"`, or `"min_temp"`.
- `strike_type::String`: how the measured value is compared with the thresholds: `"greater"`, `"less"`, or `"between"`. A `"greater"` market settles YES above `floor_value`, a `"less"` market below `cap_value`, and a `"between"` market from `floor_value` to `cap_value`.
- `floor_value::Union{Nothing,Int64}`: the lower threshold, in the unit of the variable. Required for `"greater"` and `"between"`. Optional; `nothing` leaves it out of the request.
- `cap_value::Union{Nothing,Int64}`: the upper threshold, in the unit of the variable. Required for `"less"` and `"between"`. Optional; `nothing` leaves it out of the request.
- `date::String`: the local date on which the window starts, as `YYYY-MM-DD` text.
- `end_date::Union{Nothing,String}`: the local date on which the window ends, as `YYYY-MM-DD` text. Leave the key out for a window inside one day. Optional; `nothing` leaves it out of the request.
- `start_hour::Int64`: the first local hour of the window, between `0` and `23`.
- `end_hour::Int64`: the local hour at which the window ends, between `1` and `24`. The window does not include the end hour.
- `timezone::String`: the IANA time zone in which the dates and the hours are read, e.g. `"America/New_York"`.

### Constructors
- `MyKalshiCreateWeatherPointMarketEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateWeatherPointMarketEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateWeatherPointMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    latitude::Float64
    longitude::Float64
    variable::String
    strike_type::String
    floor_value::Union{Nothing,Int64}
    cap_value::Union{Nothing,Int64}
    date::String
    end_date::Union{Nothing,String}
    start_hour::Int64
    end_hour::Int64
    timezone::String

    # methods -
    MyKalshiCreateWeatherPointMarketEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetWeatherPointAvailabilityEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `GET /weather_point_markets/availability` endpoint.
This endpoint returns which weather markets can be created: whether creation is on, and the variables and the areas on offer.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetWeatherPointAvailabilityEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetWeatherPointAvailabilityEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetWeatherPointAvailabilityEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # methods -
    MyKalshiGetWeatherPointAvailabilityEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiCreateConcertCancellationMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `POST /concert_cancellation_markets` endpoint.
This endpoint returns the market on whether one concert is called off, and creates the market when there is none yet.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `jambase_event_id::String`: the show, as `jambase:<id>` text from the concert listing or the concert search.
- `scheduled_date::String`: the date the show is scheduled for at the venue, as `YYYY-MM-DD` text.
- `cover::String`: what the market pays on: `"postponed"`, `"cancelled"`, or `"either"`.

### Constructors
- `MyKalshiCreateConcertCancellationMarketEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateConcertCancellationMarketEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateConcertCancellationMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    jambase_event_id::String
    scheduled_date::String
    cover::String

    # methods -
    MyKalshiCreateConcertCancellationMarketEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetConcertCancellationAvailabilityEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `GET /concert_cancellation_markets/availability` endpoint.
This endpoint returns which concert markets are on offer: the covers, how far ahead a show may be, and the metro areas whose concerts are listed.

### Fields
- `date_from::Union{Nothing,String}`: count the shows from this date, as `YYYY-MM-DD` text. Optional; `nothing` leaves it out of the request.
- `date_to::Union{Nothing,String}`: count the shows up to this date, as `YYYY-MM-DD` text. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetConcertCancellationAvailabilityEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetConcertCancellationAvailabilityEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetConcertCancellationAvailabilityEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    date_from::Union{Nothing,String}
    date_to::Union{Nothing,String}

    # methods -
    MyKalshiGetConcertCancellationAvailabilityEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetConcertsEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `GET /concert_cancellation_markets/concerts` endpoint.
This endpoint returns the upcoming concerts of one metro area that a market can still be created for, soonest first.

The result comes 50 concerts to a page, and at most 20 pages. This endpoint has no cursor, so
[`api`](@ref) reads the one page that `page` names.

### Fields
- `metro_id::String`: the metro area, from the availability endpoint, e.g. `"jambase:1"`.
- `date_from::Union{Nothing,String}`: list the shows from this date, as `YYYY-MM-DD` text. Optional; `nothing` leaves it out of the request.
- `date_to::Union{Nothing,String}`: list the shows up to this date, as `YYYY-MM-DD` text. Optional; `nothing` leaves it out of the request.
- `page::Union{Nothing,Int64}`: the page to return, between `1` and `20`. The exchange returns page `1` when the key is left out. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetConcertsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetConcertsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetConcertsEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    metro_id::String
    date_from::Union{Nothing,String}
    date_to::Union{Nothing,String}
    page::Union{Nothing,Int64}

    # methods -
    MyKalshiGetConcertsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiSearchConcertsEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `GET /concert_cancellation_markets/concerts/search` endpoint.
This endpoint returns the upcoming concerts whose acts, venues, or cities match a name.

### Fields
- `q::String`: the name to search for, or part of the name, between 2 and 80 characters.

### Constructors
- `MyKalshiSearchConcertsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiSearchConcertsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiSearchConcertsEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    q::String

    # methods -
    MyKalshiSearchConcertsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateFlightDisruptionMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `POST /flight_disruption_markets` endpoint.
This endpoint returns the market on whether one flight is canceled or delayed, and creates the market when there is none yet.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `carrier::String`: the two-character code of the operating airline, from the flight lookup.
- `flight_number::String`: the flight number of the operating airline, one to four digits.
- `departure_airport::String`: the three-letter code of the departure airport.
- `arrival_airport::String`: the three-letter code of the arrival airport.
- `scheduled_date::String`: the scheduled departure date at the departure airport, as `YYYY-MM-DD` text.
- `cover::String`: what the market pays on: `"cancelled"`, `"delayed"`, or `"either"`.
- `delay_basis::Union{Nothing,String}`: the gate time at which a delay is measured: `"departure"` or `"arrival"`. Optional; `nothing` leaves it out of the request.
- `delay_minutes::Union{Nothing,Int64}`: the delay, in minutes, at which the market pays. Required for the `"delayed"` and `"either"` covers. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateFlightDisruptionMarketEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateFlightDisruptionMarketEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateFlightDisruptionMarketEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    carrier::String
    flight_number::String
    departure_airport::String
    arrival_airport::String
    scheduled_date::String
    cover::String
    delay_basis::Union{Nothing,String}
    delay_minutes::Union{Nothing,Int64}

    # methods -
    MyKalshiCreateFlightDisruptionMarketEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFlightDisruptionAvailabilityEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `GET /flight_disruption_markets/availability` endpoint.
This endpoint returns which flight markets can be created: the covers, the delay thresholds, and how far ahead a flight may be.

This endpoint takes no parameters.

### Constructors
- `MyKalshiGetFlightDisruptionAvailabilityEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiGetFlightDisruptionAvailabilityEndpointModel)` returns the same model.
"""
mutable struct MyKalshiGetFlightDisruptionAvailabilityEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # methods -
    MyKalshiGetFlightDisruptionAvailabilityEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiGetFlightsEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `GET /flight_disruption_markets/flights` endpoint.
This endpoint returns the flights of one flight number on one departure date that a market can still be created for.

### Fields
- `carrier::String`: the two-character code of the airline, e.g. `"AA"`.
- `flight_number::String`: the flight number without the airline code, at most four digits, e.g. `"100"`.
- `date::String`: the scheduled departure date at the departure airport, as `YYYY-MM-DD` text.

### Constructors
- `MyKalshiGetFlightsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFlightsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFlightsEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    carrier::String
    flight_number::String
    date::String

    # methods -
    MyKalshiGetFlightsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel <: AbstractKalshiMarketCreationEndpointModel

Endpoint model for the Kalshi `POST /multivariate_event_collections/{collection_ticker}` endpoint.
This endpoint returns the combo market for one selection of markets in a multivariate event collection, and creates the combo market when there is none yet.

A combo market pays on several outcomes together, like a parlay. A combo market has to be
created with this endpoint before it can be quoted or traded.

This endpoint **writes**. It sends a `POST` request. The `collection_ticker` field goes into
the path, and the `selected_markets` and `with_market_payload` fields go into the JSON body.
It is never paginated.

### Fields
- `collection_ticker::String`: the ticker of the multivariate event collection.
- `selected_markets::Vector{Dict{String,Any}}`: the markets that make up the combo, one dictionary for each market with the keys `"market_ticker"`, `"event_ticker"`, and `"side"`. The side is `"yes"` or `"no"`.
- `with_market_payload::Union{Nothing,Bool}`: whether to include the market in the response. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel <: AbstractKalshiMarketCreationEndpointModel

    # data -
    collection_ticker::String
    selected_markets::Vector{Dict{String,Any}}
    with_market_payload::Union{Nothing,Bool}

    # methods -
    MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel() = new(); # empty, the build method sets the fields
end

# === FCM ENDPOINT MODELS BELOW HERE ======================================= #

"""
    mutable struct MyKalshiGetFCMFillsEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `GET /fcm/fills` endpoint.
This endpoint returns the fills of the subtraders of a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you leave `cursor` alone unless you are resuming a download.

### Fields
- `min_ts::Union{Nothing,Int64}`: the earliest fill time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest fill time, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetFCMFillsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFCMFillsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFCMFillsEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetFCMFillsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFCMOrdersEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `GET /fcm/orders` endpoint.
This endpoint returns the orders of the subtraders of a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

Give `subtrader_id` or `client_order_ids`. The exchange refuses a request with neither key.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `subtrader_id::Union{Nothing,String}`: restrict the result to one subtrader. Optional; `nothing` leaves it out of the request.
- `client_order_ids::Union{Nothing,String}`: restrict the result to these client order identifiers, at most 100, separated by commas. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `min_ts::Union{Nothing,Int64}`: the earliest time an order was created, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `max_ts::Union{Nothing,Int64}`: the latest time an order was created, as a unix timestamp in seconds. Optional; `nothing` leaves it out of the request.
- `status::Union{Nothing,String}`: restrict by status: `"resting"`, `"canceled"`, or `"executed"`. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of orders on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetFCMOrdersEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFCMOrdersEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFCMOrdersEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::Union{Nothing,String}
    client_order_ids::Union{Nothing,String}
    cursor::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    ticker::Union{Nothing,String}
    min_ts::Union{Nothing,Int64}
    max_ts::Union{Nothing,Int64}
    status::Union{Nothing,String}
    limit::Union{Nothing,Int64}

    # methods -
    MyKalshiGetFCMOrdersEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiListFCMSubtradersEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `GET /fcm/subtraders` endpoint.
This endpoint returns the subtraders of a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

This endpoint takes no parameters.

### Constructors
- `MyKalshiListFCMSubtradersEndpointModel()`: returns the model. This endpoint takes no parameters, so the model has
  no fields, and `build(MyKalshiListFCMSubtradersEndpointModel)` returns the same model.
"""
mutable struct MyKalshiListFCMSubtradersEndpointModel <: AbstractKalshiFCMEndpointModel

    # methods -
    MyKalshiListFCMSubtradersEndpointModel() = new(); # this endpoint takes no parameters, so there are no fields
end

"""
    mutable struct MyKalshiCreateFCMSubtraderEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `POST /fcm/subtraders` endpoint.
This endpoint creates a subtrader under a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

This endpoint **writes**. It sends a `POST` request. The `subtrader_suffix` field goes into
the JSON body. It is never paginated.

### Fields
- `subtrader_suffix::String`: the suffix of the new subtrader, 1 to 16 letters and digits. The identifier of the subtrader becomes your account identifier, an underscore, and the suffix.

### Constructors
- `MyKalshiCreateFCMSubtraderEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateFCMSubtraderEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateFCMSubtraderEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_suffix::String

    # methods -
    MyKalshiCreateFCMSubtraderEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFCMEventContractDailyCapEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `GET /fcm/subtraders/event_contract_daily_cap` endpoint.
This endpoint returns the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk, and how much of the cap is used.

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

### Fields
- `subtrader_id::Union{Nothing,String}`: the subtrader whose daily cap to read. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetFCMEventContractDailyCapEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFCMEventContractDailyCapEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFCMEventContractDailyCapEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::Union{Nothing,String}

    # methods -
    MyKalshiGetFCMEventContractDailyCapEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiUpdateFCMEventContractDailyCapEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `PUT /fcm/subtraders/event_contract_daily_cap` endpoint.
This endpoint sets the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk.

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

This endpoint **writes**. It sends a `PUT` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `subtrader_id::String`: the subtrader whose daily cap to set.
- `limit::String`: the cap, in dollars written as text, e.g. `"1000.00"`.

### Constructors
- `MyKalshiUpdateFCMEventContractDailyCapEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiUpdateFCMEventContractDailyCapEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiUpdateFCMEventContractDailyCapEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::String
    limit::String

    # methods -
    MyKalshiUpdateFCMEventContractDailyCapEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiDeleteFCMEventContractDailyCapEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `DELETE /fcm/subtraders/event_contract_daily_cap` endpoint.
This endpoint removes the daily cap of one subtrader of a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

A subtrader with no cap cannot place a new order through the API keys bound to the
subtrader until a cap is set again.

This endpoint **writes**. It sends a `DELETE` request with no body. The `subtrader_id` field
goes into the query string. It is never paginated.

### Fields
- `subtrader_id::String`: the subtrader whose daily cap to remove.

### Constructors
- `MyKalshiDeleteFCMEventContractDailyCapEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiDeleteFCMEventContractDailyCapEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiDeleteFCMEventContractDailyCapEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::String

    # methods -
    MyKalshiDeleteFCMEventContractDailyCapEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `GET /fcm/subtraders/blocked_categories` endpoint.
This endpoint returns the event categories that a futures commission merchant (FCM) has blocked for one subtrader.

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

### Fields
- `subtrader_id::String`: the subtrader whose blocked categories to read.

### Constructors
- `MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::String

    # methods -
    MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `PUT /fcm/subtraders/blocked_categories` endpoint.
This endpoint blocks or unblocks one event category for one subtrader of a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

This endpoint **writes**. It sends a `PUT` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `subtrader_id::String`: the subtrader whose blocked categories to change.
- `category::String`: the event category, 1 to 100 characters, e.g. `"Politics"`.
- `blocked::Bool`: whether the category is blocked: `true` blocks the category, and `false` unblocks the category.

### Constructors
- `MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::String
    category::String
    blocked::Bool

    # methods -
    MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiGetFCMPositionsEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `GET /fcm/positions` endpoint.
This endpoint returns the positions of the subtraders of a futures commission merchant (FCM).

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

This endpoint is paginated. [`api`](@ref) follows every page and merges the
results, so you set `limit` for the page size and leave `cursor` alone unless
you are resuming a download.

### Fields
- `subtrader_id::Union{Nothing,String}`: restrict the result to one subtrader. Optional; `nothing` leaves it out of the request.
- `ticker::Union{Nothing,String}`: restrict the result to one market. Optional; `nothing` leaves it out of the request.
- `event_ticker::Union{Nothing,String}`: restrict the result to one event. Optional; `nothing` leaves it out of the request.
- `count_filter::Union{Nothing,String}`: restrict by what is non zero, e.g. `"position"`. Optional; `nothing` leaves it out of the request.
- `settlement_status::Union{Nothing,String}`: restrict by settlement status: `"all"`, `"unsettled"`, or `"settled"`. Optional; `nothing` leaves it out of the request.
- `limit::Union{Nothing,Int64}`: the largest number of positions on one page, between `1` and `1000`. Optional; `nothing` leaves it out of the request.
- `cursor::Union{Nothing,String}`: the page to read; `api` follows the pages for you. Optional; `nothing` leaves it out of the request.

### Constructors
- `MyKalshiGetFCMPositionsEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiGetFCMPositionsEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiGetFCMPositionsEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    subtrader_id::Union{Nothing,String}
    ticker::Union{Nothing,String}
    event_ticker::Union{Nothing,String}
    count_filter::Union{Nothing,String}
    settlement_status::Union{Nothing,String}
    limit::Union{Nothing,Int64}
    cursor::Union{Nothing,String}

    # methods -
    MyKalshiGetFCMPositionsEndpointModel() = new(); # empty, the build method sets the fields
end

"""
    mutable struct MyKalshiCreateFCMPositionTransferEndpointModel <: AbstractKalshiFCMEndpointModel

Endpoint model for the Kalshi `POST /fcm/positions/transfers` endpoint.
This endpoint moves a position in one market from a subtrader of a futures commission merchant (FCM) to a subtrader under the error account of the FCM.

A futures commission merchant (FCM) is a firm that places orders for its customers, and a
subtrader is one customer account under the FCM. This endpoint needs an FCM member
account.

Kalshi has to switch this endpoint on for the FCM. Until then the exchange answers `400`.

This endpoint **writes**. It sends a `POST` request. Every field goes into the JSON body. It
is never paginated.

### Fields
- `source_subtrader_id::String`: the subtrader that gives up the position.
- `target_subtrader_id::String`: the subtrader under the error account that receives the position.
- `market_ticker::String`: the market of the position.
- `position_centicount::Int64`: the contracts to move, in hundredths of a contract. A positive number moves YES, and a negative number moves NO, so `1000` moves 10 YES contracts.
- `price_centicents::Int64`: the YES price of one contract, in hundredths of a cent, between `0` and `10000`. A price of `4500` is 45 cents.

### Constructors
- `MyKalshiCreateFCMPositionTransferEndpointModel()`: returns an empty instance. Use the [`build`](@ref) method,
  `build(MyKalshiCreateFCMPositionTransferEndpointModel, data::NamedTuple)`, to fill in the fields and to check them.
"""
mutable struct MyKalshiCreateFCMPositionTransferEndpointModel <: AbstractKalshiFCMEndpointModel

    # data -
    source_subtrader_id::String
    target_subtrader_id::String
    market_ticker::String
    position_centicount::Int64
    price_centicents::Int64

    # methods -
    MyKalshiCreateFCMPositionTransferEndpointModel() = new(); # empty, the build method sets the fields
end

# --- PUBLIC METHODS ABOVE HERE ----------------------------------------------------------------------------- #
