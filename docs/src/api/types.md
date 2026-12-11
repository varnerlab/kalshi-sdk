# Types and errors

## The hierarchy

Every endpoint model is a subtype of [`AbstractKalshiEndpointModel`](@ref), which
is what lets [`url`](@ref) and [`api`](@ref) dispatch on the endpoint. The tree
below it follows the domains of the Kalshi API.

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

Dispatching on a branch rather than a concrete model is how you write something
that applies to a whole domain. A function that logs every public data request
takes an `AbstractKalshiMarketDataEndpointModel` and picks up a new market
endpoint without being changed:

```julia
function logged(client, model::AbstractKalshiMarketDataEndpointModel)
    @info "reading" url = url(client, model);
    return api(client, model);
end
```

Nothing under `AbstractKalshiMarketDataEndpointModel` can change your account:
every model under that type reads. The models that write are under the other branches.
They place and cancel orders, accept quotes, move money between subaccounts, and
create or delete API keys. The pages under Endpoints mark each of them with
**writes**.

```@docs
AbstractKalshiEndpointModel
AbstractKalshiExchangeEndpointModel
AbstractKalshiMarketDataEndpointModel
AbstractKalshiMarketEndpointModel
AbstractKalshiEventEndpointModel
AbstractKalshiHistoricalEndpointModel
AbstractKalshiLiveDataEndpointModel
AbstractKalshiPortfolioEndpointModel
AbstractKalshiTradingEndpointModel
AbstractKalshiCommunicationsEndpointModel
AbstractKalshiMarketCreationEndpointModel
AbstractKalshiAccountEndpointModel
AbstractKalshiFCMEndpointModel
AbstractKalshiOrderModel
```

## Building a model

Every model is made with [`build`](@ref). The first argument is the type of the
model, and the second is a `NamedTuple` that holds the data of the request:

```julia
model = build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",
    depth = 10));
```

A `NamedTuple` with one key needs a comma after the value. Julia reads
`(ticker = "M1")` as the text `"M1"` in parentheses, and `(ticker = "M1",)` as a
`NamedTuple`:

```julia
model = build(MyKalshiGetMarketEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",));
```

A model whose keys are all optional, and a model that takes no parameters, can be
built from no data:

```julia
model = build(MyKalshiGetMarketsEndpointModel);         # every market, no filter
model = build(MyKalshiGetExchangeStatusEndpointModel);  # this endpoint takes no parameters
```

The `build` method of each model is documented beside the model on the pages
under **Endpoints**, with the keys the model takes.

```@docs
build(::Type{<:Union{AbstractKalshiEndpointModel,AbstractKalshiOrderModel}})
build(::Type{<:Union{AbstractKalshiEndpointModel,AbstractKalshiOrderModel}}, ::Any)
```

## What build checks

The `build` method checks the data before it returns the model, and throws an
`ArgumentError` that names the model, the key, and the value:

- **A key the model does not have.** A `NamedTuple` takes any key, so a misspelled key such as `limt` would otherwise be dropped, and the request would go out without the filter.
- **A required key that is missing.** A required field is typed directly, e.g. `ticker::String`.
- **A value of the wrong type.** Text for a number, a number for text, or `true` for a number.
- **A value outside the limits of the exchange.** Blank text, a negative number, a page size outside the range the endpoint takes, a value that is not in the list the exchange publishes for the key, or a range of time that ends before it starts.
- **A ticker or an order id that would change the path of the URL.** A blank ticker gives the path `/markets/`, which is the path of a different endpoint.

```julia
build(MyKalshiGetMarketEndpointModel)
# ArgumentError: MyKalshiGetMarketEndpointModel needs the ticker key: it is required, and
# the data does not have it. Add ticker = ... to the NamedTuple that you pass to build(...).

build(MyKalshiGetMarketsEndpointModel, (status = "opne",))
# ArgumentError: MyKalshiGetMarketsEndpointModel got status = "opne", which is not one of
# "unopened", "open", "paused", "closed", "settled".
```

The exchange answers some of these mistakes with no error. The exchange ignores
a `mve_filter` value that it does not know and returns unfiltered markets, and a
range of close times that ends before it starts returns no markets, so the check
in `build` is the only place the mistake shows.

An optional field is typed `Union{Nothing,T}`. A key that the data leaves out
becomes `nothing`, and a field that is `nothing` is left out of the query
string, so the exchange applies its own default.

The models are mutable, so a field can be changed after the model was built.
The [`url`](@ref) method runs the same checks again before every request.

The ranges and the lists of allowed values come from Kalshi's OpenAPI document,
version 3.40.0, read on 2026-12-11.

## Naming

A model is named `MyKalshi<OperationId>EndpointModel`, where `<OperationId>` is
the operation identifier from Kalshi's own OpenAPI specification, so `GetMarkets`
becomes [`MyKalshiGetMarketsEndpointModel`](@ref). The mapping is mechanical: an
endpoint in Kalshi's documentation can be found here by name.

## Errors

```@docs
KalshiError
KalshiSequenceError
```

[`KalshiSequenceError`](@ref) is worth reading even if you never trade. It is
the one error in this package that is better treated as data than as a failure:
a sequence gap is a fact about your recording, and the span it marks is a hole
in the dataset.
