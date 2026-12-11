# KalshiSDK.jl

KalshiSDK.jl is a Julia package for the trading and market data API of
[Kalshi](https://kalshi.com), an exchange where a contract pays one dollar if a
named outcome occurs and nothing if it does not.

Every Kalshi endpoint has a model type in this package. A model holds the
settings of one request, and the call `api(client, model)` sends the request and
returns the result as a `DataFrame`. The verbs `submit`, `amend`, `decrease`,
`cancel`, and `cancelall` place and manage orders, and `connect_market_stream`
opens the websocket feed.

## Install

```julia
using Pkg
Pkg.add(url = "https://github.com/varnerlab/kalshi-sdk.git")
```

Needs Julia 1.9 or later and the `openssl` binary on your `PATH`, which signs
the requests.

## Features

- Credentials from a local TOML file, naming a private key that stays outside the repository.
- Signed requests, with Ed25519 and RSA-PSS keys both supported.
- One model type per endpoint, under a type hierarchy that follows the API's own domains, with required fields checked when the model is built.
- Automatic pagination: `api` follows the cursor and merges the pages.
- Response handlers returning typed `DataFrame` columns, with every price in dollars.
- Real-time websocket streaming, with sequence gaps surfaced as `KalshiSequenceError` rather than lost.
- Automatic retry on a rate limit, and `KalshiError` carrying the exchange's own code and message.

## Quick example

```julia
using KalshiSDK

client = load_client();

# the order book of one market, as a table of price levels
book = api(client, build(MyKalshiGetMarketOrderbookEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000", depth = 10)));

yes_prices = book[book.side .== "yes", :price];
no_prices  = book[book.side .== "no", :price];

# a side with no resting orders has no best price, and maximum(...) of an
# empty column throws, so check both sides first
if (isempty(yes_prices) == false && isempty(no_prices) == false)
    best_bid = maximum(yes_prices);          # the best YES bid
    best_ask = 1.0 - maximum(no_prices);     # the best YES ask
    spread   = best_ask - best_bid;
end

# the whole trade tape of that market: one call, every page
tape = api(client, build(MyKalshiGetTradesEndpointModel, (
    ticker = "KXBTCD-26DEC31-T100000", limit = 1000)));
```

## On order books

Kalshi serves the price history of a market long after it settles, and serves the
order book only as it stands now. A book that was not recorded at the time cannot
be recovered afterwards, from this API or any other.

So if you are assembling a dataset of books over time rather than answering a
question about one market, the [stream](api/streaming.md) is the tool, and the
REST endpoints are for the market and event metadata around it. The stream
surfaces a dropped message as a [`KalshiSequenceError`](@ref) instead of
silently leaving your reconstructed book wrong, which is the one thing that
cannot be fixed after the fact.

## Where to go next

- [Getting Started](getting_started.md) takes you from a new API key to a table of resting orders.
- The **Endpoints** pages cover every endpoint: what each model does, its fields, its URL, whether it paginates, and which handler shapes its response.
- The **Reference** pages cover the client, `url` and `api`, the handlers, the trading verbs, the stream, and the type hierarchy.

This package is not affiliated with Kalshi Inc. or KalshiEX LLC. The package
covers all 147 operations of the Kalshi trade API. The endpoints that write
place and cancel orders, accept quotes, move money between subaccounts, and
create or delete API keys. The Endpoints pages mark each of them with
**writes**, and a read-only API key cannot drive any of them.
