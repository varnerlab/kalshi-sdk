# Portfolio

These models read your own account: the cash balance, the positions, the fills, and the settlements.

A position is signed, so one number covers both sides of a market: a positive `position` is a holding of YES contracts and a negative one is a holding of NO.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiPortfolioEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetBalanceEndpointModel`](@ref) | the cash balance of your account, in dollars | no | [`process_balance_response_dataframe`](@ref) |
| [`MyKalshiGetPositionsEndpointModel`](@ref) | your positions, one row per market | yes | [`process_positions_response_dataframe`](@ref) |
| [`MyKalshiGetFillsEndpointModel`](@ref) | your fills, one row per fill | yes | [`process_fills_response_dataframe`](@ref) |
| [`MyKalshiGetSettlementsEndpointModel`](@ref) | your settlements, one row per settled market | yes | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetBalanceEndpointModel
build(::Type{MyKalshiGetBalanceEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetBalanceEndpointModel)
MyKalshiGetPositionsEndpointModel
build(::Type{MyKalshiGetPositionsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetPositionsEndpointModel)
MyKalshiGetFillsEndpointModel
build(::Type{MyKalshiGetFillsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFillsEndpointModel)
MyKalshiGetSettlementsEndpointModel
build(::Type{MyKalshiGetSettlementsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSettlementsEndpointModel)
```
