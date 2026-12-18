# KalshiSDK.jl

A Julia client for the trading and market data API of [Kalshi](https://kalshi.com),
built on the architecture of [Alpaca.jl](https://github.com/varnerlab/alpaca-markets-sdk):
a client object, one model type per endpoint under a type hierarchy, `api(client, model)`
returning a `DataFrame`, trading verbs, and a websocket stream.
KalshiSDK.jl is an unofficial package. Kalshi did not write it, and does not endorse or
support it.

The documentation is published at [varnerlab.org/kalshi-sdk](https://varnerlab.org/kalshi-sdk/dev/).
The Documentation section at the end of this file explains how to build it locally.

## Install

```julia
using Pkg
Pkg.add(url = "https://github.com/varnerlab/kalshi-sdk.git")
```

Needs Julia 1.9 or later and the `openssl` binary on your `PATH`, which signs the
requests.

## Credentials

Kalshi issues a key identifier and a private key, and signs every request —
nothing secret travels in a URL. Generate a key pair in your Kalshi account
settings, keep the private key **outside** this repository, and name its path in
the configuration file:

```bash
cp conf/Configuration-template.toml conf/Configuration.toml
```

```toml
[Credentials]
base_url = "https://external-api.demo.kalshi.co"
key_id = "your-key-id"
private_key_path = "~/.kalshi/demo_private_key.pem"
```

Both `conf/Configuration.toml` and `*.pem` are in `.gitignore`. An ignore rule
only covers the file it names, though, and a credential leaks just as well
through a log excerpt pasted into a doc or a fixture built from a real request.
Install the pre-commit guard once per clone to check staged *content* too:

```bash
scripts/check-staged-credentials.sh --install
```

It refuses any commit carrying a value from your `conf/Configuration.toml`, a
PEM private key block under any filename, or a credential shaped line whose
value is not a placeholder. It reads the live values at run time and stores
none, and git hooks are per-clone, which is why each clone installs it.

Develop against the demo exchange. Keys are environment specific: a demo key is
rejected by production, so moving hosts means changing `key_id` and
`private_key_path` at the same time as `base_url`.

## Three steps

```julia
using KalshiSDK

client = load_client();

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
```

The `url(client, model)` function gives the request URL on its own, which is what you look at
when a call fails: a failure is almost always either the wrong URL or a rejected
signature, and the URL tells you which.

## The type hierarchy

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

Dispatch on a branch to cover a whole domain:

```julia
logged(client, model::AbstractKalshiMarketDataEndpointModel) =
    (@info "reading" url = url(client, model); api(client, model));
```

Nothing under `AbstractKalshiMarketDataEndpointModel` can change your account:
every model under that type reads. The models that write are under the other branches.
They place and cancel orders, accept quotes, move money between subaccounts, and
create or delete API keys. The Endpoints pages of the documentation mark
each of them with **writes**.

Order models sit on their own root, `AbstractKalshiOrderModel`, because an order
is a payload rather than an endpoint.

## Pagination

The `api` function follows the cursor and merges the pages, so the whole trade tape is one
call:

```julia
tape = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = ticker, limit = 1000)));
```

The `max_pages` keyword caps a long download, and the table carries the cursor to resume
from in `metadata(table, "next_cursor", nothing)`.

## Handlers

The `api(client, model)` function returns the table that fits the endpoint; `_default_handler`
has one method per endpoint type. Pass `handler` for a different shape — the
parsed response is one line away:

```julia
payload = api(client, model; handler = (T, body) -> JSON.parse(body));
```

Two conventions hold everywhere:

**Every price column is in dollars.** Kalshi reports a price either as integer
cents (`yes_bid = 42`) or as a decimal dollar string (`yes_bid_dollars = "0.4200"`)
depending on the endpoint. The handlers read whichever came and always return
dollars.

**A field that is absent becomes `missing`, not an error.** These recorders run
unattended for months, and a schema change should cost one column rather than a
night of data. The consequence: a handler reading a field name the API does not
use gives a column of `missing` rather than a failure, so if a column is empty
where you expected values, get the parsed payload and compare the keys.

## Trading

```julia
order = submit(client, build(MyKalshiLimitOrderModel, (ticker = ticker,
    action = "buy", side = "yes", count = 1.0, price = 0.05)));

order = decrease(client, order; reduce_by = 1.0);
order = cancel(client, order);
```

Prices are in dollars here too — `0.42`, not `42` — and the `build` method rejects
anything outside the open interval from zero to one, which catches a price given
in cents. A count is a `Float64`, since Kalshi supports fractional contracts down
to `0.01`. The five verbs are `submit`, `amend`, `decrease`, `cancel`, and
`cancelall`; a read-only API key cannot drive any of them.

**The order endpoint quotes every market from the YES side.** You say
`action = "buy", side = "no"`; the wire says `side = "ask"` at one minus your
price, because selling YES and buying NO are the same trade. The package
translates in one place, and the returned order reports both readings —
`outcome_side` for the contract you hold, `book_side` for where it sits on the
YES book, and `price` for the price of the `outcome_side` contract. One
consequence to internalise: buying NO at `0.58` and selling YES at `0.42` are
indistinguishable to the exchange, so an order placed as sell YES at `0.42`
comes back with `outcome_side = "no"` and `price = 0.58`.

## Streaming

The REST endpoints read the order book as it stands now. Kalshi serves a
market's price history long after it settles and the book only in the present, so
a book that was not recorded at the time cannot be recovered. The stream is how
you record it.

```julia
stream = connect_market_stream(client;
    channels = ["orderbook_delta", "trade"], market_tickers = [ticker]);

on_orderbook_snapshot(stream, event -> println("snapshot  ", event["msg"]["market_ticker"]));
on_orderbook_delta(stream, event -> println("delta     ", event["msg"]));
on_sequence_gap(stream, gap -> println("gap on ", gap.channel, ": expected ",
    gap.expected, ", received ", gap.received));

start!(stream);
wait(stream);          # blocks until stop!(stream), or until the stream fails
```

The stream reconnects on its own after a dropped connection. A key that the
exchange refuses stops the stream, and `wait(stream)` then throws.

Every message carries a `seq` counting the messages of one subscription. A gap
means the local book is wrong from that point on, silently, because each later
delta assumes a state you no longer have. The stream detects it, hands you a
`KalshiSequenceError`, and requests a fresh snapshot. **Register
`on_sequence_gap` on anything that records** — the span between the gap and the
snapshot is a hole in your data, and writing it down is what makes the dataset
honest.

The setting `update_interval_ms = 0` sends every change; `100` or `1000` conflates. Across
hundreds of markets, conflate.

## AI assistant

The `kalshi-mcp/` folder holds a Model Context Protocol (MCP) server that connects an AI
assistant, Claude Code or the Codex command-line tool, to your Kalshi account through this
package. With the server connected, you ask the assistant in plain English to download
market data, to read your account, to place and cancel orders, and to move money between
exchange instances. The server offers 26 tools, and two of them, `read_endpoint` and
`write_endpoint`, reach all 147 operations. See [kalshi-mcp/README.md](kalshi-mcp/README.md)
for the setup.

## Conventions

- Private helpers come first in every file and their names begin with `_`.
- Functions that mutate an argument end in `!`.
- Models are named `MyKalshi<OperationId>EndpointModel`, where `<OperationId>` is from Kalshi's own OpenAPI specification, so `GetMarkets` → `MyKalshiGetMarketsEndpointModel`.

## Layout

```
src/
  KalshiSDK.jl   the module: imports, includes, exports
  Types.jl       the client, the errors, the hierarchy, the models
  Utility.jl     load_client, the page merge, the shared parsers
  Factory.jl     the build(...) and url(...) methods, and the checks
  Handler.jl     the response handlers
  Network.jl     api(...), the signing, the HTTP calls
  Trading.jl     submit, amend, decrease, cancel, cancelall
  Streaming.jl   the websocket stream
kalshi-mcp/      the MCP server for an AI assistant; see kalshi-mcp/README.md
docs/            the Documenter site
scripts/
  smoke.jl             a twelve rung diagnostic ladder
  capture_fixtures.jl  saves one real response per endpoint
test/
  runtests.jl    offline; no network calls
  operations.jl  the 147 operations of the Kalshi API, one row for each model
  mcp.jl         the tests of the MCP server, against servers on this machine
  fixtures.jl    runs the handlers against captured responses
```

## Tests

```bash
julia --project=. -e 'using Pkg; Pkg.instantiate(); Pkg.test()'
```

Offline: no credentials, no network. It builds all 147 models from their required
fields and checks each URL against the path of its operation, exercises the hierarchy and the traits, and runs
every handler against fixture responses in both the cents and the dollars shape.

Then, with credentials in place:

```bash
julia --project=. scripts/smoke.jl             # rungs 1-6 make no network calls
julia --project=. scripts/capture_fixtures.jl  # writes test/fixtures/
julia --project=. -e 'using Pkg; Pkg.test()'   # now includes the fixture tests
```

Capturing fixtures is worth doing early and repeating. Each capture pins the
API's actual shape, the suite then checks the handlers against it, and a diff in
`test/fixtures/` is the earliest warning that Kalshi changed something.

## Documentation

```bash
julia --project=docs -e 'using Pkg; Pkg.develop(PackageSpec(path=pwd())); Pkg.instantiate()'
julia --project=docs docs/make.jl
```

The result lands in `docs/build/`. The `.github/workflows/Docs.yml` workflow builds and
deploys it on every push to `main`; the repository and canonical URL are set at
the top of `docs/make.jl` and need changing together if the package moves.
