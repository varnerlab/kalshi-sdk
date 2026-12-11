# Events and series

An event groups the markets that settle on one question, and a series groups events that repeat. These models read that structure, and the forecast history of an event.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiEventEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetEventsEndpointModel`](@ref) | the events that match a filter, one row per event | yes | [`process_events_response_dataframe`](@ref) |
| [`MyKalshiGetEventEndpointModel`](@ref) | the description of one event, and optionally its markets | no | generic |
| [`MyKalshiGetEventMetadataEndpointModel`](@ref) | the metadata of one event, such as its image and settlement sources | no | generic |
| [`MyKalshiGetEventFeeChangesEndpointModel`](@ref) | announced and historical fee changes, by event | yes | generic |
| [`MyKalshiGetMultivariateEventsEndpointModel`](@ref) | the multivariate events that match a filter | yes | generic |
| [`MyKalshiGetMarketCandlesticksByEventEndpointModel`](@ref) | the price history of every market in one event | no | [`process_candlesticks_response_dataframe`](@ref) |
| [`MyKalshiGetEventForecastPercentilesHistoryEndpointModel`](@ref) | the history of the forecast percentiles of one event | no | generic |
| [`MyKalshiGetTagsForSeriesCategoriesEndpointModel`](@ref) | the tags of each series category | no | generic |
| [`MyKalshiGetFiltersForSportsEndpointModel`](@ref) | the filters of each sport, e.g. the competitions of the sport, and the order in which to show the sports | no | generic |
| [`MyKalshiGetMultivariateEventCollectionEndpointModel`](@ref) | one multivariate event collection, a set of events whose markets can be combined into combo markets | no | generic |
| [`MyKalshiGetMultivariateEventCollectionsEndpointModel`](@ref) | multivariate event collections, latest open date first | yes | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetEventsEndpointModel
build(::Type{MyKalshiGetEventsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventsEndpointModel)
MyKalshiGetEventEndpointModel
build(::Type{MyKalshiGetEventEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventEndpointModel)
MyKalshiGetEventMetadataEndpointModel
build(::Type{MyKalshiGetEventMetadataEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventMetadataEndpointModel)
MyKalshiGetEventFeeChangesEndpointModel
build(::Type{MyKalshiGetEventFeeChangesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventFeeChangesEndpointModel)
MyKalshiGetMultivariateEventsEndpointModel
build(::Type{MyKalshiGetMultivariateEventsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMultivariateEventsEndpointModel)
MyKalshiGetMarketCandlesticksByEventEndpointModel
build(::Type{MyKalshiGetMarketCandlesticksByEventEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMarketCandlesticksByEventEndpointModel)
MyKalshiGetEventForecastPercentilesHistoryEndpointModel
build(::Type{MyKalshiGetEventForecastPercentilesHistoryEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetEventForecastPercentilesHistoryEndpointModel)
MyKalshiGetTagsForSeriesCategoriesEndpointModel
build(::Type{MyKalshiGetTagsForSeriesCategoriesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetTagsForSeriesCategoriesEndpointModel)
MyKalshiGetFiltersForSportsEndpointModel
build(::Type{MyKalshiGetFiltersForSportsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFiltersForSportsEndpointModel)
MyKalshiGetMultivariateEventCollectionEndpointModel
build(::Type{MyKalshiGetMultivariateEventCollectionEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMultivariateEventCollectionEndpointModel)
MyKalshiGetMultivariateEventCollectionsEndpointModel
build(::Type{MyKalshiGetMultivariateEventCollectionsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetMultivariateEventCollectionsEndpointModel)
```
