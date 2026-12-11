# Getting Started

This page takes you from a new API key to a table of resting orders. You need
Julia 1.9 or later, the `openssl` binary on your `PATH`, and a Kalshi account.

## 1. Install the package

```julia
using Pkg
Pkg.add(url = "https://github.com/varnerlab/kalshi-sdk.git")
```

## 2. Make an API key

Kalshi does not identify a program with a key in the URL. It issues a key
identifier and a private key, and every request carries a signature made with
that private key.

Open [Account Settings](https://kalshi.com/account/profile), find the **API
Keys** section, and click **Create New API Key**. Take the default algorithm,
Ed25519. Kalshi shows you a key identifier and downloads a private key file.

Save the private key immediately: Kalshi does not store it, and it cannot be
downloaded again. If you lose it, delete the key and create another.

Two things worth knowing before you click:

- **Keys are environment specific.** A key made for the demo exchange is rejected by production, and the reverse. Make a demo key first; moving to production means a second key, and changing `key_id` and `private_key_path` together with `base_url`.
- **A key without scopes gets read and write access.** If you are only reading data, a read-only key makes an accidental order impossible, which is stronger than any check in this package. A key needs `read` for every GET, so do not create a trade-only key and expect to list anything.

## 3. Make a credentials file

Put the private key outside your repository and lock it down:

```bash
mkdir -p ~/.kalshi
mv ~/Downloads/your-key.txt ~/.kalshi/demo_private_key.pem
chmod 600 ~/.kalshi/demo_private_key.pem
```

Then copy `conf/Configuration-template.toml` to `conf/Configuration.toml` and
fill in the credentials:

```toml
[Credentials]
base_url = "https://external-api.demo.kalshi.co"
key_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
private_key_path = "~/.kalshi/demo_private_key.pem"
```

The file names the key; it never holds it. Both `conf/Configuration.toml` and `*.pem`
are in the package's `.gitignore`.

Develop against `https://external-api.demo.kalshi.co`. The demo exchange takes
the same requests and returns the same shapes, and nothing on it is real.

## 4. Build a client and read the exchange status

```julia
using KalshiSDK

client = load_client();
status = api(client, build(MyKalshiGetExchangeStatusEndpointModel));
```

[`load_client`](@ref) reads `conf/Configuration.toml` by default, and
`load_client(path)` reads the file at `path`. It checks that the key file is
where the configuration says it is, which is the mistake worth catching before a
signature fails.

Every request starts with a model, and every model is made with
[`build`](@ref): the type of the model, then a `NamedTuple` that holds the data
of the request. [`MyKalshiGetExchangeStatusEndpointModel`](@ref) takes no
parameters, so it is built from no data, and it is the simplest call there is.

The exchange status is public data, which the exchange serves whichever key
signs the request. If the call returns, the host in your configuration is
reachable. The first request that checks your key is one that reads your
account, such as [`MyKalshiGetBalanceEndpointModel`](@ref).

## 5. Find a market

```julia
markets = api(client, build(MyKalshiGetMarketsEndpointModel, (status = "open", limit = 10)));
ticker = first(skipmissing(markets.ticker));
```

A required field is checked when the model is built, and an optional field left
unset is left out of the query string entirely, so the exchange applies its own
default:

```julia
url(client, build(MyKalshiGetMarketsEndpointModel))
# ".../trade-api/v2/markets"

url(client, build(MyKalshiGetMarketsEndpointModel, (status = "open", limit = 10)))
# ".../trade-api/v2/markets?limit=10&status=open"
```

The query keys are sorted, so the same model always builds the same URL. Two
URLs in a log are therefore comparable.

## 6. Read the order book

```julia
book = api(client, build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = ticker, depth = 10)));
```

Kalshi publishes two ladders of resting **buy** orders and no asks, because an
offer to sell YES at a price is the same thing as a bid to buy NO at one dollar
minus that price. The handler stacks both ladders into one long table with
`side`, `price`, and `count`, so the top of book is:

```julia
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

Every price column in this package is in dollars. Kalshi reports a price either
as an integer number of cents or as a decimal string of dollars depending on the
endpoint; the handlers read whichever came and always return dollars.

## 7. Read the whole trade tape

A list endpoint pages its records, and [`api`](@ref) follows the cursor for you:

```julia
tape = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = ticker, limit = 1000)));
```

One call, every page, merged in order. Cap a long download with `max_pages`, and
the table carries the cursor to resume from in its metadata:

```julia
using DataFrames

head = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = ticker, limit = 1000));
    max_pages = 5);
next_cursor = metadata(head, "next_cursor", nothing);
```

## 8. Place and cancel an order on the demo exchange

**Check that `base_url` names the demo exchange before you run this.** On
production these are real orders for real money.

```julia
# a limit price far below the market, so the order rests instead of filling
order = submit(client, build(MyKalshiLimitOrderModel, (ticker = ticker,
    action = "buy", side = "yes", count = 1.0, price = 0.05)));

resting = api(client, build(MyKalshiGetOrdersEndpointModel, (status = "resting",)));

cancel(client, order);
```

The [Trading](api/trading.md) page covers all five verbs, and the
[Order endpoints](endpoints/trading.md) page covers the models behind them.

## 9. Stream the order book

The REST endpoints read the book as it stands now. To record it as it changes,
open the stream:

```julia
stream = connect_market_stream(client;
    channels = ["orderbook_delta", "trade"],
    market_tickers = [ticker]);

on_orderbook_snapshot(stream, event -> println("snapshot seq ", event["seq"]));
on_orderbook_delta(stream, event -> println("delta seq ", event["seq"]));
on_sequence_gap(stream, gap -> @warn "gap" gap);

start!(stream);
sleep(30);
stop!(stream);
```

Register `on_sequence_gap` on anything that records. A dropped message leaves a
reconstructed book silently wrong, and the gap is the only thing that tells you
which span of your data to distrust. The [Streaming](api/streaming.md) page
explains why in more detail.

## 10. Handle errors

The exchange's refusals arrive as a [`KalshiError`](@ref) carrying its own code
and message:

```julia
try
    api(client, build(MyKalshiGetMarketEndpointModel, (ticker = "NOTATICKER",)));
catch e
    if e isa KalshiError
        println(e.status, " ", something(e.code, ""), ": ", e.message);
    else
        rethrow();
    end
end
```

The statuses worth recognising:

- `401`: the signature was rejected. A key made for the other environment, or a clock more than a few seconds out.
- `400`: a parameter was missing or malformed.
- `404`: the ticker or the order does not exist.
- `429`: the rate limit. The `api` function sends the request up to five times, with an increasing wait between the attempts, before it throws, so seeing one means the limit was hit hard.
