# FCM subtraders

These models are for a futures commission merchant (FCM), a firm that places orders for its customers. A subtrader is one customer account under the FCM. The models read the orders, the fills, and the positions of the subtraders, and set the limits of a subtrader.

Every model on this page needs an FCM member account. The exchange answers a read request from any other account with a `403`.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiFCMEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetFCMFillsEndpointModel`](@ref) | the fills of the subtraders of a futures commission merchant (FCM) | yes | [`process_fills_response_dataframe`](@ref) |
| [`MyKalshiGetFCMOrdersEndpointModel`](@ref) | the orders of the subtraders of a futures commission merchant (FCM) | yes | [`process_orders_response_dataframe`](@ref) |
| [`MyKalshiListFCMSubtradersEndpointModel`](@ref) | the subtraders of a futures commission merchant (FCM) | no | generic |
| [`MyKalshiCreateFCMSubtraderEndpointModel`](@ref) | **writes**: creates a subtrader under a futures commission merchant (FCM) | no | generic |
| [`MyKalshiGetFCMEventContractDailyCapEndpointModel`](@ref) | the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk, and how much of the cap is used | no | generic |
| [`MyKalshiUpdateFCMEventContractDailyCapEndpointModel`](@ref) | **writes**: sets the daily cap on the premium that one subtrader of a futures commission merchant (FCM) may put at risk | no | generic |
| [`MyKalshiDeleteFCMEventContractDailyCapEndpointModel`](@ref) | **writes**: removes the daily cap of one subtrader of a futures commission merchant (FCM) | no | generic |
| [`MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel`](@ref) | the event categories that a futures commission merchant (FCM) has blocked for one subtrader | no | generic |
| [`MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel`](@ref) | **writes**: blocks or unblocks one event category for one subtrader of a futures commission merchant (FCM) | no | generic |
| [`MyKalshiGetFCMPositionsEndpointModel`](@ref) | the positions of the subtraders of a futures commission merchant (FCM) | yes | [`process_positions_response_dataframe`](@ref) |
| [`MyKalshiCreateFCMPositionTransferEndpointModel`](@ref) | **writes**: moves a position in one market from a subtrader of a futures commission merchant (FCM) to a subtrader under the error account of the FCM | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetFCMFillsEndpointModel
build(::Type{MyKalshiGetFCMFillsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFCMFillsEndpointModel)
MyKalshiGetFCMOrdersEndpointModel
build(::Type{MyKalshiGetFCMOrdersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFCMOrdersEndpointModel)
MyKalshiListFCMSubtradersEndpointModel
build(::Type{MyKalshiListFCMSubtradersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiListFCMSubtradersEndpointModel)
MyKalshiCreateFCMSubtraderEndpointModel
build(::Type{MyKalshiCreateFCMSubtraderEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateFCMSubtraderEndpointModel)
MyKalshiGetFCMEventContractDailyCapEndpointModel
build(::Type{MyKalshiGetFCMEventContractDailyCapEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFCMEventContractDailyCapEndpointModel)
MyKalshiUpdateFCMEventContractDailyCapEndpointModel
build(::Type{MyKalshiUpdateFCMEventContractDailyCapEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiUpdateFCMEventContractDailyCapEndpointModel)
MyKalshiDeleteFCMEventContractDailyCapEndpointModel
build(::Type{MyKalshiDeleteFCMEventContractDailyCapEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteFCMEventContractDailyCapEndpointModel)
MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel
build(::Type{MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel)
MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel
build(::Type{MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel)
MyKalshiGetFCMPositionsEndpointModel
build(::Type{MyKalshiGetFCMPositionsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFCMPositionsEndpointModel)
MyKalshiCreateFCMPositionTransferEndpointModel
build(::Type{MyKalshiCreateFCMPositionTransferEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateFCMPositionTransferEndpointModel)
```
