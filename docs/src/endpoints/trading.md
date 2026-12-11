# Order endpoints

These models read, place, change, and cancel orders, and manage order groups. An order group is a set of orders that share a limit on the contracts matched over a short window. The write endpoints for orders place orders that spend money.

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
| [`MyKalshiCreateOrderWithExitTriggerEndpointModel`](@ref) | **writes**: places one order with a take-profit or stop-loss bracket attached, and returns the order | no | generic |
| [`MyKalshiGetOrderGroupsEndpointModel`](@ref) | your order groups | no | generic |
| [`MyKalshiCreateOrderGroupEndpointModel`](@ref) | **writes**: creates an order group, a set of orders that share a limit on the contracts matched over a rolling window | no | generic |
| [`MyKalshiGetOrderGroupEndpointModel`](@ref) | one order group: its limit, the identifiers of its resting orders, and whether the group has been triggered | no | generic |
| [`MyKalshiDeleteOrderGroupEndpointModel`](@ref) | **writes**: deletes an order group and cancels every order in the group | no | generic |
| [`MyKalshiResetOrderGroupEndpointModel`](@ref) | **writes**: resets the count of matched contracts of an order group to zero, so that the group takes orders again | no | generic |
| [`MyKalshiTriggerOrderGroupEndpointModel`](@ref) | **writes**: triggers an order group: the exchange cancels every order in the group and takes no new order in the group until the group is reset | no | generic |
| [`MyKalshiUpdateOrderGroupLimitEndpointModel`](@ref) | **writes**: changes the limit of an order group | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetOrdersEndpointModel
build(::Type{MyKalshiGetOrdersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetOrdersEndpointModel)
MyKalshiGetOrderEndpointModel
build(::Type{MyKalshiGetOrderEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetOrderEndpointModel)
MyKalshiGetOrderQueuePositionsEndpointModel
build(::Type{MyKalshiGetOrderQueuePositionsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetOrderQueuePositionsEndpointModel)
MyKalshiGetOrderQueuePositionEndpointModel
build(::Type{MyKalshiGetOrderQueuePositionEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetOrderQueuePositionEndpointModel)
MyKalshiCreateOrderEndpointModel
build(::Type{MyKalshiCreateOrderEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateOrderEndpointModel)
MyKalshiBatchCreateOrdersEndpointModel
build(::Type{MyKalshiBatchCreateOrdersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiBatchCreateOrdersEndpointModel)
MyKalshiCancelOrderEndpointModel
build(::Type{MyKalshiCancelOrderEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCancelOrderEndpointModel)
MyKalshiBatchCancelOrdersEndpointModel
build(::Type{MyKalshiBatchCancelOrdersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiBatchCancelOrdersEndpointModel)
MyKalshiCancelAllOrdersEndpointModel
build(::Type{MyKalshiCancelAllOrdersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCancelAllOrdersEndpointModel)
MyKalshiAmendOrderEndpointModel
build(::Type{MyKalshiAmendOrderEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiAmendOrderEndpointModel)
MyKalshiDecreaseOrderEndpointModel
build(::Type{MyKalshiDecreaseOrderEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDecreaseOrderEndpointModel)
MyKalshiCreateOrderWithExitTriggerEndpointModel
build(::Type{MyKalshiCreateOrderWithExitTriggerEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateOrderWithExitTriggerEndpointModel)
MyKalshiGetOrderGroupsEndpointModel
build(::Type{MyKalshiGetOrderGroupsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetOrderGroupsEndpointModel)
MyKalshiCreateOrderGroupEndpointModel
build(::Type{MyKalshiCreateOrderGroupEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateOrderGroupEndpointModel)
MyKalshiGetOrderGroupEndpointModel
build(::Type{MyKalshiGetOrderGroupEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetOrderGroupEndpointModel)
MyKalshiDeleteOrderGroupEndpointModel
build(::Type{MyKalshiDeleteOrderGroupEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteOrderGroupEndpointModel)
MyKalshiResetOrderGroupEndpointModel
build(::Type{MyKalshiResetOrderGroupEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiResetOrderGroupEndpointModel)
MyKalshiTriggerOrderGroupEndpointModel
build(::Type{MyKalshiTriggerOrderGroupEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiTriggerOrderGroupEndpointModel)
MyKalshiUpdateOrderGroupLimitEndpointModel
build(::Type{MyKalshiUpdateOrderGroupLimitEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiUpdateOrderGroupLimitEndpointModel)
```
