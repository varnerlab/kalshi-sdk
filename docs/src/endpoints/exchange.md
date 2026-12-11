# Exchange

These models read the state of the exchange itself: whether it is trading, when it trades, what it charges, and what it pays for liquidity and for volume. None of them needs a ticker, which makes [`MyKalshiGetExchangeStatusEndpointModel`](@ref) the simplest call to try when you are checking that your credentials and your clock are right.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiExchangeEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetExchangeStatusEndpointModel`](@ref) | whether the exchange and the trading engine are currently active | no | generic |
| [`MyKalshiGetExchangeScheduleEndpointModel`](@ref) | the standard trading hours of the exchange, and any maintenance windows | no | generic |
| [`MyKalshiGetUserDataTimestampEndpointModel`](@ref) | the timestamp of the most recent change to your account data | no | generic |
| [`MyKalshiGetSeriesFeeChangesEndpointModel`](@ref) | announced and historical fee changes, by series | no | generic |
| [`MyKalshiGetIncentiveProgramsEndpointModel`](@ref) | the incentive programs, which pay rewards for trading in named markets | yes | generic |
| [`MyKalshiGetIncentiveSchedulesEndpointModel`](@ref) | the recurring incentives: what each market of a series, or of an event, can expect to earn in each window | no | generic |
| [`MyKalshiGetDlpProgramsEndpointModel`](@ref) | the public listing of the Designated Liquidity Provider (DLP) program: the programs that take bids, and the programs whose providers are selected | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetExchangeStatusEndpointModel
build(::Type{MyKalshiGetExchangeStatusEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetExchangeStatusEndpointModel)
MyKalshiGetExchangeScheduleEndpointModel
build(::Type{MyKalshiGetExchangeScheduleEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetExchangeScheduleEndpointModel)
MyKalshiGetUserDataTimestampEndpointModel
build(::Type{MyKalshiGetUserDataTimestampEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetUserDataTimestampEndpointModel)
MyKalshiGetSeriesFeeChangesEndpointModel
build(::Type{MyKalshiGetSeriesFeeChangesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetSeriesFeeChangesEndpointModel)
MyKalshiGetIncentiveProgramsEndpointModel
build(::Type{MyKalshiGetIncentiveProgramsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetIncentiveProgramsEndpointModel)
MyKalshiGetIncentiveSchedulesEndpointModel
build(::Type{MyKalshiGetIncentiveSchedulesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetIncentiveSchedulesEndpointModel)
MyKalshiGetDlpProgramsEndpointModel
build(::Type{MyKalshiGetDlpProgramsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetDlpProgramsEndpointModel)
```
