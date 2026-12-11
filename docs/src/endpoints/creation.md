# Markets made on request

These models are for the markets that the exchange makes on request: a combo market in a multivariate event collection, which pays on several outcomes together, like a parlay, and the weather, concert, and flight markets.

Each model marked **writes** returns the market for the request, and creates the market when there is none yet. The same request always returns the same market. The read models say what can be created.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiMarketCreationEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiCreateWeatherPointMarketEndpointModel`](@ref) | **writes**: returns the weather market for one location, one window of time, and one threshold, and creates the market when there is none yet | no | generic |
| [`MyKalshiGetWeatherPointAvailabilityEndpointModel`](@ref) | which weather markets can be created: whether creation is on, and the variables and the areas on offer | no | generic |
| [`MyKalshiCreateConcertCancellationMarketEndpointModel`](@ref) | **writes**: returns the market on whether one concert is called off, and creates the market when there is none yet | no | generic |
| [`MyKalshiGetConcertCancellationAvailabilityEndpointModel`](@ref) | which concert markets are on offer: the covers, how far ahead a show may be, and the metro areas whose concerts are listed | no | generic |
| [`MyKalshiGetConcertsEndpointModel`](@ref) | the upcoming concerts of one metro area that a market can still be created for, soonest first | no | generic |
| [`MyKalshiSearchConcertsEndpointModel`](@ref) | the upcoming concerts whose acts, venues, or cities match a name | no | generic |
| [`MyKalshiCreateFlightDisruptionMarketEndpointModel`](@ref) | **writes**: returns the market on whether one flight is canceled or delayed, and creates the market when there is none yet | no | generic |
| [`MyKalshiGetFlightDisruptionAvailabilityEndpointModel`](@ref) | which flight markets can be created: the covers, the delay thresholds, and how far ahead a flight may be | no | generic |
| [`MyKalshiGetFlightsEndpointModel`](@ref) | the flights of one flight number on one departure date that a market can still be created for | no | generic |
| [`MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel`](@ref) | **writes**: returns the combo market for one selection of markets in a multivariate event collection, and creates the combo market when there is none yet | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiCreateWeatherPointMarketEndpointModel
build(::Type{MyKalshiCreateWeatherPointMarketEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateWeatherPointMarketEndpointModel)
MyKalshiGetWeatherPointAvailabilityEndpointModel
build(::Type{MyKalshiGetWeatherPointAvailabilityEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetWeatherPointAvailabilityEndpointModel)
MyKalshiCreateConcertCancellationMarketEndpointModel
build(::Type{MyKalshiCreateConcertCancellationMarketEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateConcertCancellationMarketEndpointModel)
MyKalshiGetConcertCancellationAvailabilityEndpointModel
build(::Type{MyKalshiGetConcertCancellationAvailabilityEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetConcertCancellationAvailabilityEndpointModel)
MyKalshiGetConcertsEndpointModel
build(::Type{MyKalshiGetConcertsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetConcertsEndpointModel)
MyKalshiSearchConcertsEndpointModel
build(::Type{MyKalshiSearchConcertsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiSearchConcertsEndpointModel)
MyKalshiCreateFlightDisruptionMarketEndpointModel
build(::Type{MyKalshiCreateFlightDisruptionMarketEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateFlightDisruptionMarketEndpointModel)
MyKalshiGetFlightDisruptionAvailabilityEndpointModel
build(::Type{MyKalshiGetFlightDisruptionAvailabilityEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFlightDisruptionAvailabilityEndpointModel)
MyKalshiGetFlightsEndpointModel
build(::Type{MyKalshiGetFlightsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetFlightsEndpointModel)
MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel
build(::Type{MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel)
```
