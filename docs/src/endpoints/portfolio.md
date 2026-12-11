# Portfolio

These models read your own account: the cash balance, the positions, the fills, the settlements, the deposits, and the withdrawals. The models marked **writes** change the account: they make a subaccount, move money between subaccounts and between exchange instances, and set a take-profit and stop-loss bracket on a position.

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
| [`MyKalshiSetEventContractExitTriggerEndpointModel`](@ref) | **writes**: sets a take-profit and stop-loss bracket on an open position | no | generic |
| [`MyKalshiGetEventContractExitTriggersEndpointModel`](@ref) | the take-profit and stop-loss brackets on a position | no | generic |
| [`MyKalshiDeleteEventContractExitTriggerEndpointModel`](@ref) | **writes**: cancels the take-profit and stop-loss bracket on a position | no | generic |
| [`MyKalshiIntraExchangeInstanceTransferEndpointModel`](@ref) | **writes**: moves your money between exchange instances, or between your Predictions account and your Perps account | no | generic |
| [`MyKalshiGetIntraExchangeInstanceTransfersEndpointModel`](@ref) | your transfers between exchange instances, newest first | yes | generic |
| [`MyKalshiGetIntraExchangeInstanceTransferEndpointModel`](@ref) | one of your transfers between exchange instances | no | generic |
| [`MyKalshiCreateSubaccountEndpointModel`](@ref) | **writes**: creates a subaccount of your account | no | generic |
| [`MyKalshiApplySubaccountTransferEndpointModel`](@ref) | **writes**: moves money between two of your subaccounts | no | generic |
| [`MyKalshiGetSubaccountBalancesEndpointModel`](@ref) | the balance of every subaccount, the primary account included | no | generic |
| [`MyKalshiGetSubaccountTransfersEndpointModel`](@ref) | your transfers between subaccounts, newest first | yes | generic |
| [`MyKalshiUpdateSubaccountNettingEndpointModel`](@ref) | **writes**: switches the netting setting of one subaccount on or off | no | generic |
| [`MyKalshiGetSubaccountNettingEndpointModel`](@ref) | the netting setting of every subaccount | no | generic |
| [`MyKalshiGetCreditHistoryEndpointModel`](@ref) | the credits to your account, newest first | yes | generic |
| [`MyKalshiGetDepositsEndpointModel`](@ref) | the deposits into your account | yes | generic |
| [`MyKalshiGetWithdrawalsEndpointModel`](@ref) | the withdrawals from your account | yes | generic |
| [`MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel`](@ref) | the value of your resting orders, in total and by exchange instance | no | generic |
| [`MyKalshiGetTargetBalanceAllocationEndpointModel`](@ref) | the target share of your balance that each exchange instance holds | no | generic |
| [`MyKalshiSetTargetBalanceAllocationEndpointModel`](@ref) | **writes**: sets the target share of your balance that each exchange instance holds | no | generic |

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
MyKalshiSetEventContractExitTriggerEndpointModel
build(::Type{MyKalshiSetEventContractExitTriggerEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiSetEventContractExitTriggerEndpointModel)
MyKalshiGetEventContractExitTriggersEndpointModel
build(::Type{MyKalshiGetEventContractExitTriggersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventContractExitTriggersEndpointModel)
MyKalshiDeleteEventContractExitTriggerEndpointModel
build(::Type{MyKalshiDeleteEventContractExitTriggerEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteEventContractExitTriggerEndpointModel)
MyKalshiIntraExchangeInstanceTransferEndpointModel
build(::Type{MyKalshiIntraExchangeInstanceTransferEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiIntraExchangeInstanceTransferEndpointModel)
MyKalshiGetIntraExchangeInstanceTransfersEndpointModel
build(::Type{MyKalshiGetIntraExchangeInstanceTransfersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel)
MyKalshiGetIntraExchangeInstanceTransferEndpointModel
build(::Type{MyKalshiGetIntraExchangeInstanceTransferEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetIntraExchangeInstanceTransferEndpointModel)
MyKalshiCreateSubaccountEndpointModel
build(::Type{MyKalshiCreateSubaccountEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateSubaccountEndpointModel)
MyKalshiApplySubaccountTransferEndpointModel
build(::Type{MyKalshiApplySubaccountTransferEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiApplySubaccountTransferEndpointModel)
MyKalshiGetSubaccountBalancesEndpointModel
build(::Type{MyKalshiGetSubaccountBalancesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSubaccountBalancesEndpointModel)
MyKalshiGetSubaccountTransfersEndpointModel
build(::Type{MyKalshiGetSubaccountTransfersEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSubaccountTransfersEndpointModel)
MyKalshiUpdateSubaccountNettingEndpointModel
build(::Type{MyKalshiUpdateSubaccountNettingEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiUpdateSubaccountNettingEndpointModel)
MyKalshiGetSubaccountNettingEndpointModel
build(::Type{MyKalshiGetSubaccountNettingEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSubaccountNettingEndpointModel)
MyKalshiGetCreditHistoryEndpointModel
build(::Type{MyKalshiGetCreditHistoryEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetCreditHistoryEndpointModel)
MyKalshiGetDepositsEndpointModel
build(::Type{MyKalshiGetDepositsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetDepositsEndpointModel)
MyKalshiGetWithdrawalsEndpointModel
build(::Type{MyKalshiGetWithdrawalsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetWithdrawalsEndpointModel)
MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel
build(::Type{MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel)
MyKalshiGetTargetBalanceAllocationEndpointModel
build(::Type{MyKalshiGetTargetBalanceAllocationEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetTargetBalanceAllocationEndpointModel)
MyKalshiSetTargetBalanceAllocationEndpointModel
build(::Type{MyKalshiSetTargetBalanceAllocationEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiSetTargetBalanceAllocationEndpointModel)
```
