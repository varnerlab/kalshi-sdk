# Trading

Five verbs place and manage orders. Each builds the write model its endpoint
needs, sends it through [`api`](@ref), and returns an [`Order`](@ref).

**These verbs place orders, and an order spends money.** The other calls that
change your account are [`api`](@ref) calls with a model that the pages under
Endpoints mark with **writes**. Two things make an accident much less likely,
and both are worth doing before the first `submit`:

- Develop against the demo exchange. It takes the same requests and returns the same shapes, and nothing on it is real.
- Use a read-only API key for anything that is not trading. A read-only key cannot drive any of these verbs, which is a stronger guarantee than any check in Julia.

## Placing an order

An order model says what to trade; the verb sends it. An order model is made
with [`build`](@ref), like every model in this package. Prices are in dollars, as
everywhere in this package — a contract at 42 cents is `0.42`, and the `build`
method rejects a price outside the open interval from zero to one, which
catches a price given in cents.

```julia
client = load_client();

order = submit(client, build(MyKalshiLimitOrderModel, (ticker = "KXBTCD-26DEC31-T100000",
    action = "buy", side = "yes", count = 1.0, price = 0.05)));

order.order_id
order.status
```

A count is a `Float64` because Kalshi supports fractional contracts down to
`0.01`. Pass `1.0` rather than `1`: the `build` method refuses a whole number
for a count or a price, with a message that names the key.

## Everything is quoted from the YES side

You say what you mean as a buy or a sell of the YES or the NO contract, which is
how a prediction market reads and how Kalshi's own interface reads. The order
endpoint does not work that way: it quotes every market from the YES leg only,
as a bid or an ask. This package translates in exactly one place.

| what you mean | wire `side` | wire `price` |
| --- | --- | --- |
| buy YES at P | `bid` | P |
| sell YES at P | `ask` | P |
| buy NO at P | `ask` | 1 - P |
| sell NO at P | `bid` | 1 - P |

The consequence worth internalising: **buying NO at `0.58` and selling YES at
`0.42` are the same order.** They leave this package as the same bytes, and the
exchange cannot tell them apart. That is not a quirk of the encoding — selling
YES *is* buying NO, since the two contracts of a market split a dollar.

An [`Order`](@ref) therefore comes back reporting both readings:

- `outcome_side` is the contract the order is positioned for, `"yes"` or `"no"`.
- `book_side` is where it sits on the YES book, `"bid"` or `"ask"`. These are the same bit: `bid` is `yes`, `ask` is `no`.
- `yes_price` and `no_price` are both reported, and they sum to one.
- `price` is **derived, not sent by the exchange.** It is the price of the `outcome_side` contract: `yes_price` when `outcome_side` is `"yes"`, and `no_price` when `outcome_side` is `"no"`. An order placed as buy NO at `0.58` reports `price = 0.58`.

A sell comes back restated as the buy of the other contract. An order placed as
sell YES at `0.42` returns with `outcome_side = "no"`, `book_side = "ask"`,
`yes_price = 0.42`, and `price = 0.58`.

## There is no priceless market order

The `MyKalshiMarketOrderModel` type takes a **required** price, which looks wrong and is
not. The create-order request requires a `price` on every order it accepts, and
the `type` field that distinguishes limit from market exists only on the
response. An order with no price at all cannot be expressed against this API.

So a market order here is an immediate-or-cancel order whose price is a
**slippage cap**: the worst price you will accept, not the price you expect to
pay. You pay what the book charges, which on a thin market can be anywhere
between the touch and your cap. Set it to the furthest you would still want the
fill, and do not read it as an estimate.

```@docs
MyKalshiLimitOrderModel
build(::Type{MyKalshiLimitOrderModel}, ::NamedTuple)
MyKalshiMarketOrderModel
build(::Type{MyKalshiMarketOrderModel}, ::NamedTuple)
Order
KALSHI_TIME_IN_FORCE
KALSHI_SELF_TRADE_PREVENTION
submit
```

## Changing and cancelling

```@docs
amend
decrease
cancel
cancelall
```

Two rules about these are worth knowing before you need them.

**An amend replaces all four of ticker, side, price and count.** There is no
request that moves the price and leaves the size alone, so [`amend`](@ref)
requires both `price` and `count` on every call. Given an [`Order`](@ref) it
reads the ticker and the side off it; given a bare order id it requires
`ticker`, `action`, and `side` too, since an id carries none of them. An amend
also cannot move an order between YES and NO — to change which contract you
hold, cancel and place a new order.

**A decrease takes exactly one of `reduce_by` and `reduce_to`.** They are two
ways to say a size, and they differ once the order has partly filled:
`reduce_by = 3.0` takes three contracts off whatever is left, while
`reduce_to = 3.0` leaves three. Naming both is two answers to one question;
naming neither is not a decrease.

[`amend`](@ref) and [`decrease`](@ref) also differ in what they cost you. An
amend that raises the size, or improves the price, loses the order's place in the
queue, because the exchange treats it as a new order at that price. An amend
that only lowers the size keeps the place, and `decrease` is the verb for that
case — it says so in its name, which is the point.

## A full round trip

```julia
client = load_client();   # pointed at the demo exchange

# a limit order well below the market, so it rests rather than filling
order = submit(client, build(MyKalshiLimitOrderModel, (ticker = ticker,
    action = "buy", side = "yes", count = 10.0, price = 0.05)));

# what is resting right now
resting = api(client, build(MyKalshiGetOrdersEndpointModel, (status = "resting",)));

# halve it, keeping our place in the queue
order = decrease(client, order; reduce_by = 5.0);

# and take it off the book
order = cancel(client, order);
```
