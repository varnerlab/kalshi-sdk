# Markets, order books, and trades

These models read the markets: the contracts on offer, the resting orders behind each one, the trades that have printed, and the price history.

[`MyKalshiGetMarketOrderbookEndpointModel`](@ref) reads the book as it stands now, and there is no endpoint that reads it as it stood an hour ago. For a dataset of books over time, the [stream](../api/streaming.md) is the tool.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiMarketEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetMarketsEndpointModel`](@ref) | the markets that match a filter, one row per market | yes | [`process_markets_response_dataframe`](@ref) |
| [`MyKalshiGetMarketEndpointModel`](@ref) | the description of one market: its title, status, prices, and volume | no | [`process_market_response_dataframe`](@ref) |
| [`MyKalshiGetMarketOrderbookEndpointModel`](@ref) | the resting orders of one market, by price level, as they stand now | no | [`process_orderbook_response_dataframe`](@ref) |
| [`MyKalshiGetMarketOrderbooksEndpointModel`](@ref) | the order books of several markets in one call | no | generic |
| [`MyKalshiGetTradesEndpointModel`](@ref) | the public trade tape: every trade the exchange has printed | yes | [`process_trades_response_dataframe`](@ref) |
| [`MyKalshiGetMarketCandlesticksEndpointModel`](@ref) | the price history of one market, aggregated into fixed intervals | no | [`process_candlesticks_response_dataframe`](@ref) |
| [`MyKalshiBatchGetMarketCandlesticksEndpointModel`](@ref) | the price history of several markets in one call | no | [`process_candlesticks_response_dataframe`](@ref) |
| [`MyKalshiGetSeriesListEndpointModel`](@ref) | the series that match a filter, one row per series | no | [`process_series_response_dataframe`](@ref) |
| [`MyKalshiGetSeriesEndpointModel`](@ref) | the description of one series: its title, category, and settlement rules | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetMarketsEndpointModel
build(::Type{MyKalshiGetMarketsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketsEndpointModel)
MyKalshiGetMarketEndpointModel
build(::Type{MyKalshiGetMarketEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketEndpointModel)
MyKalshiGetMarketOrderbookEndpointModel
build(::Type{MyKalshiGetMarketOrderbookEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketOrderbookEndpointModel)
MyKalshiGetMarketOrderbooksEndpointModel
build(::Type{MyKalshiGetMarketOrderbooksEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketOrderbooksEndpointModel)
MyKalshiGetTradesEndpointModel
build(::Type{MyKalshiGetTradesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetTradesEndpointModel)
MyKalshiGetMarketCandlesticksEndpointModel
build(::Type{MyKalshiGetMarketCandlesticksEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketCandlesticksEndpointModel)
MyKalshiBatchGetMarketCandlesticksEndpointModel
build(::Type{MyKalshiBatchGetMarketCandlesticksEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiBatchGetMarketCandlesticksEndpointModel)
MyKalshiGetSeriesListEndpointModel
build(::Type{MyKalshiGetSeriesListEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSeriesListEndpointModel)
MyKalshiGetSeriesEndpointModel
build(::Type{MyKalshiGetSeriesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSeriesEndpointModel)
```
