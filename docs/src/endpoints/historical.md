# Historical archive

These models read Kalshi's archive of settled markets, served separately from the live exchange. [`MyKalshiGetHistoricalCutoffEndpointModel`](@ref) gives the timestamp before which the archive is authoritative.

The archive holds markets, trades, candlesticks, and your own orders, fills, and positions. It does not hold order books.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiHistoricalEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetHistoricalCutoffEndpointModel`](@ref) | the timestamp before which the historical endpoints are authoritative | no | generic |
| [`MyKalshiGetHistoricalMarketsEndpointModel`](@ref) | settled markets from the historical archive | yes | [`process_markets_response_dataframe`](@ref) |
| [`MyKalshiGetHistoricalMarketEndpointModel`](@ref) | one settled market from the historical archive | no | [`process_market_response_dataframe`](@ref) |
| [`MyKalshiGetMarketCandlesticksHistoricalEndpointModel`](@ref) | the archived price history of one settled market | no | [`process_candlesticks_response_dataframe`](@ref) |
| [`MyKalshiGetTradesHistoricalEndpointModel`](@ref) | the archived public trade tape | yes | [`process_trades_response_dataframe`](@ref) |
| [`MyKalshiGetHistoricalOrdersEndpointModel`](@ref) | your archived orders | yes | [`process_orders_response_dataframe`](@ref) |
| [`MyKalshiGetFillsHistoricalEndpointModel`](@ref) | your archived fills | yes | [`process_fills_response_dataframe`](@ref) |
| [`MyKalshiGetHistoricalPositionsEndpointModel`](@ref) | your archived positions | yes | [`process_positions_response_dataframe`](@ref) |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetHistoricalCutoffEndpointModel
build(::Type{MyKalshiGetHistoricalCutoffEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetHistoricalCutoffEndpointModel)
MyKalshiGetHistoricalMarketsEndpointModel
build(::Type{MyKalshiGetHistoricalMarketsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetHistoricalMarketsEndpointModel)
MyKalshiGetHistoricalMarketEndpointModel
build(::Type{MyKalshiGetHistoricalMarketEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetHistoricalMarketEndpointModel)
MyKalshiGetMarketCandlesticksHistoricalEndpointModel
build(::Type{MyKalshiGetMarketCandlesticksHistoricalEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketCandlesticksHistoricalEndpointModel)
MyKalshiGetTradesHistoricalEndpointModel
build(::Type{MyKalshiGetTradesHistoricalEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetTradesHistoricalEndpointModel)
MyKalshiGetHistoricalOrdersEndpointModel
build(::Type{MyKalshiGetHistoricalOrdersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetHistoricalOrdersEndpointModel)
MyKalshiGetFillsHistoricalEndpointModel
build(::Type{MyKalshiGetFillsHistoricalEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFillsHistoricalEndpointModel)
MyKalshiGetHistoricalPositionsEndpointModel
build(::Type{MyKalshiGetHistoricalPositionsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetHistoricalPositionsEndpointModel)
```
