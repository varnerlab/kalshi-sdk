# Order endpoints

These models read, place, change, and cancel orders. The write endpoints here are the only ones in the package that can spend money.

You rarely build the write models yourself: [`submit`](@ref), [`amend`](@ref), [`decrease`](@ref), [`cancel`](@ref), and [`cancelall`](@ref) build them for you and return an [`Order`](@ref). The [Trading](../api/trading.md) page covers the verbs.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiTradingEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetOrdersEndpointModel`](@ref) | your orders, one row per order | yes | [`process_orders_response_dataframe`](@ref) |
| [`MyKalshiGetOrderEndpointModel`](@ref) | one of your orders | no | [`process_orders_response_dataframe`](@ref) |
| [`MyKalshiGetOrderQueuePositionsEndpointModel`](@ref) | where each of your resting orders sits in its price queue | no | generic |
| [`MyKalshiGetOrderQueuePositionEndpointModel`](@ref) | where one resting order sits in its price queue | no | generic |
| [`MyKalshiCreateOrderEndpointModel`](@ref) | **writes** | no | generic |
| [`MyKalshiBatchCreateOrdersEndpointModel`](@ref) | **writes** | no | generic |
| [`MyKalshiCancelOrderEndpointModel`](@ref) | **writes** | no | generic |
| [`MyKalshiBatchCancelOrdersEndpointModel`](@ref) | **writes** | no | generic |
| [`MyKalshiCancelAllOrdersEndpointModel`](@ref) | **writes** | no | generic |
| [`MyKalshiAmendOrderEndpointModel`](@ref) | **writes** | no | generic |
| [`MyKalshiDecreaseOrderEndpointModel`](@ref) | **writes** | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetOrdersEndpointModel
url(::KalshiClient, ::MyKalshiGetOrdersEndpointModel)
MyKalshiGetOrderEndpointModel
url(::KalshiClient, ::MyKalshiGetOrderEndpointModel)
MyKalshiGetOrderQueuePositionsEndpointModel
url(::KalshiClient, ::MyKalshiGetOrderQueuePositionsEndpointModel)
MyKalshiGetOrderQueuePositionEndpointModel
url(::KalshiClient, ::MyKalshiGetOrderQueuePositionEndpointModel)
MyKalshiCreateOrderEndpointModel
url(::KalshiClient, ::MyKalshiCreateOrderEndpointModel)
MyKalshiBatchCreateOrdersEndpointModel
url(::KalshiClient, ::MyKalshiBatchCreateOrdersEndpointModel)
MyKalshiCancelOrderEndpointModel
url(::KalshiClient, ::MyKalshiCancelOrderEndpointModel)
MyKalshiBatchCancelOrdersEndpointModel
url(::KalshiClient, ::MyKalshiBatchCancelOrdersEndpointModel)
MyKalshiCancelAllOrdersEndpointModel
url(::KalshiClient, ::MyKalshiCancelAllOrdersEndpointModel)
MyKalshiAmendOrderEndpointModel
url(::KalshiClient, ::MyKalshiAmendOrderEndpointModel)
MyKalshiDecreaseOrderEndpointModel
url(::KalshiClient, ::MyKalshiDecreaseOrderEndpointModel)
```
