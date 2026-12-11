# Response handlers

[`api`](@ref) hands the body of each page to a handler. The `_default_handler` function has
one method per endpoint type, so `api(client, model)` with no `handler` keyword
already returns the table that fits the endpoint — the **Handler** column on
each endpoint page says which one.

Pass `handler` when you want a different shape. The parsed response itself is one
line away:

```julia
payload = api(client, model; handler = (T, body) -> JSON.parse(body));
```

Two conventions hold across every handler, and both come from these recorders
being meant to run unattended for months.

**Every price column is in dollars.** Kalshi reports a price either as an integer
number of cents, as in `yes_bid = 42`, or as a decimal string of dollars, as in
`yes_bid_dollars = "0.4200"`, depending on the endpoint. The handlers read
whichever came and always return dollars, so a column means one thing wherever
it came from.

**A field that is absent becomes `missing`, not an error.** A response that gains
or loses a field should cost you one column rather than a night of recording.

The second convention has a consequence worth stating plainly: a handler reading
a field name the API does not use produces a column of `missing` rather than a
failure. If a column is empty where you expected values, get the parsed payload
with the line above, look at the keys the exchange actually sent, and compare.

## Market data

```@docs
process_orderbook_response_dataframe
process_trades_response_dataframe
process_candlesticks_response_dataframe
process_markets_response_dataframe
process_market_response_dataframe
process_events_response_dataframe
process_series_response_dataframe
```

### The order book

Kalshi publishes two ladders of resting **buy** orders and no asks, because an
offer to sell YES at a price is the same thing as a bid to buy NO at one dollar
minus that price. [`process_orderbook_response_dataframe`](@ref) stacks both
ladders into one long table with `side`, `price`, and `count`, so the top of
book is:

```julia
book = api(client, build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = ticker,)));

yes_prices = book[book.side .== "yes", :price];
no_prices  = book[book.side .== "no", :price];

# a side with no resting orders has no best price, and maximum(...) of an
# empty column throws, so check both sides first
if (isempty(yes_prices) == false && isempty(no_prices) == false)
    best_bid = maximum(yes_prices);          # the best YES bid
    best_ask = 1.0 - maximum(no_prices);     # the best YES ask
    spread   = best_ask - best_bid;
end
```

## Account data

```@docs
process_balance_response_dataframe
process_positions_response_dataframe
process_fills_response_dataframe
process_orders_response_dataframe
```

## Anything else

```@docs
process_generic_response_dataframe
```
