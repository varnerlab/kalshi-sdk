# Types and errors

## The hierarchy

Every endpoint model is a subtype of [`AbstractKalshiEndpointModel`](@ref), which
is what lets [`url`](@ref) and [`api`](@ref) dispatch on the endpoint. The tree
below it follows the domains of the Kalshi API.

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

The split that matters most is the one between
`AbstractKalshiMarketDataEndpointModel` and
`AbstractKalshiTradingEndpointModel`. Nothing under the first can change your
account; the write endpoints under the second are the only calls in the package
that can spend money.

```@docs
AbstractKalshiEndpointModel
AbstractKalshiExchangeEndpointModel
AbstractKalshiMarketDataEndpointModel
AbstractKalshiMarketEndpointModel
AbstractKalshiEventEndpointModel
AbstractKalshiHistoricalEndpointModel
AbstractKalshiPortfolioEndpointModel
AbstractKalshiTradingEndpointModel
AbstractKalshiOrderModel
```

## Required and optional fields

A required field is typed directly and the constructor **throws** when it is
left unset, because an empty required field builds a URL that cannot work: an
empty ticker gives the path `/markets//orderbook`, which fails at the exchange
with a message that does not say what you did wrong.

```julia
MyKalshiGetMarketEndpointModel()
# ArgumentError: MyKalshiGetMarketEndpointModel needs the ticker field: it is
# required, and it is empty. Pass ticker = ... to the constructor.
```

An optional field is typed `Union{Nothing,T}`, defaults to `nothing`, and is
left out of the query string entirely, so the exchange applies its own default.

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
