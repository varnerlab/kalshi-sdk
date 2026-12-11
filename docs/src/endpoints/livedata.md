# Milestones and live data

These models read what happens outside the exchange and bears on its markets. A milestone is a scheduled occurrence that markets refer to, e.g. one game or one race. The live data of a milestone or an event is what is known about the milestone or the event now, e.g. a score or a temperature. A structured target is Kalshi's record of something that markets refer to, with a name, a type, and details.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiLiveDataEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetLiveDataByMilestoneEndpointModel`](@ref) | the live data of one milestone, e.g. the score and the status of a game | no | generic |
| [`MyKalshiGetLiveDataEndpointModel`](@ref) | the live data of one milestone, with the type of the live data in the path | no | generic |
| [`MyKalshiGetLiveDatasEndpointModel`](@ref) | the live data of several milestones in one request | no | generic |
| [`MyKalshiGetGameStatsEndpointModel`](@ref) | the play-by-play statistics of the game of one milestone | no | generic |
| [`MyKalshiGetEventLiveDataEndpointModel`](@ref) | the live data of one event, e.g. a price chart or weather observations | no | generic |
| [`MyKalshiGetWeatherIndexEndpointModel`](@ref) | Kalshi's temperature index of one city, minute by minute, in degrees Fahrenheit | no | generic |
| [`MyKalshiGetWeatherIndexCalibrationsEndpointModel`](@ref) | the history of the settings behind the temperature index of one city: the station weights and the offsets, by the time each setting took effect | no | generic |
| [`MyKalshiGetStructuredTargetsEndpointModel`](@ref) | structured targets, Kalshi's records of what markets refer to, each with a name, a type, and details | yes | generic |
| [`MyKalshiGetStructuredTargetEndpointModel`](@ref) | one structured target, Kalshi's record of something that markets refer to | no | generic |
| [`MyKalshiGetMilestoneEndpointModel`](@ref) | one milestone | no | generic |
| [`MyKalshiGetMilestonesEndpointModel`](@ref) | milestones | yes | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetLiveDataByMilestoneEndpointModel
build(::Type{MyKalshiGetLiveDataByMilestoneEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetLiveDataByMilestoneEndpointModel)
MyKalshiGetLiveDataEndpointModel
build(::Type{MyKalshiGetLiveDataEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetLiveDataEndpointModel)
MyKalshiGetLiveDatasEndpointModel
build(::Type{MyKalshiGetLiveDatasEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetLiveDatasEndpointModel)
MyKalshiGetGameStatsEndpointModel
build(::Type{MyKalshiGetGameStatsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetGameStatsEndpointModel)
MyKalshiGetEventLiveDataEndpointModel
build(::Type{MyKalshiGetEventLiveDataEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventLiveDataEndpointModel)
MyKalshiGetWeatherIndexEndpointModel
build(::Type{MyKalshiGetWeatherIndexEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetWeatherIndexEndpointModel)
MyKalshiGetWeatherIndexCalibrationsEndpointModel
build(::Type{MyKalshiGetWeatherIndexCalibrationsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetWeatherIndexCalibrationsEndpointModel)
MyKalshiGetStructuredTargetsEndpointModel
build(::Type{MyKalshiGetStructuredTargetsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetStructuredTargetsEndpointModel)
MyKalshiGetStructuredTargetEndpointModel
build(::Type{MyKalshiGetStructuredTargetEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetStructuredTargetEndpointModel)
MyKalshiGetMilestoneEndpointModel
build(::Type{MyKalshiGetMilestoneEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMilestoneEndpointModel)
MyKalshiGetMilestonesEndpointModel
build(::Type{MyKalshiGetMilestonesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMilestonesEndpointModel)
```
