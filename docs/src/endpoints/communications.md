# Requests for quotes

These models are for requests for quotes. A request for quote (RFQ) asks the market makers to quote a price for a size that you name, away from the order book. A quote is the answer of one market maker: a bid for YES and a bid for NO. You accept one side of a quote, and the market maker then confirms the quote before the trade executes.

The models marked **writes** commit you to trades. Accepting a quote spends money.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiCommunicationsEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetCommunicationsIDEndpointModel`](@ref) | your communications identifier, the public name that other traders see on your requests for quotes and on your quotes | no | generic |
| [`MyKalshiGetRFQsEndpointModel`](@ref) | requests for quotes (RFQs), most recently updated first | yes | generic |
| [`MyKalshiCreateRFQEndpointModel`](@ref) | **writes**: creates a request for quote (RFQ) on one market | no | generic |
| [`MyKalshiGetRFQEndpointModel`](@ref) | one request for quote (RFQ) | no | generic |
| [`MyKalshiDeleteRFQEndpointModel`](@ref) | **writes**: deletes one request for quote (RFQ) | no | generic |
| [`MyKalshiGetRFQQuoteEndpointModel`](@ref) | one quote on a request for quote (RFQ) | no | generic |
| [`MyKalshiDeleteRFQQuoteEndpointModel`](@ref) | **writes**: deletes one quote on a request for quote (RFQ), so that the quote can no longer be accepted | no | generic |
| [`MyKalshiAcceptRFQQuoteEndpointModel`](@ref) | **writes**: accepts one quote on a request for quote (RFQ) | no | generic |
| [`MyKalshiConfirmRFQQuoteEndpointModel`](@ref) | **writes**: confirms a quote of yours that was accepted on a request for quote (RFQ), which starts the timer for the trade to execute | no | generic |
| [`MyKalshiGetQuotesEndpointModel`](@ref) | the quotes that you created and the quotes on your requests for quotes (RFQs) | yes | generic |
| [`MyKalshiCreateQuoteEndpointModel`](@ref) | **writes**: creates a quote in answer to a request for quote (RFQ) | no | generic |
| [`MyKalshiGetQuoteStatsEndpointModel`](@ref) | how many of your latest 10,000 accepted quotes you went on to confirm | no | generic |
| [`MyKalshiGetQuoteEndpointModel`](@ref) | one quote | no | generic |
| [`MyKalshiDeleteQuoteEndpointModel`](@ref) | **writes**: deletes one quote, so that the quote can no longer be accepted | no | generic |
| [`MyKalshiAcceptQuoteEndpointModel`](@ref) | **writes**: accepts one quote | no | generic |
| [`MyKalshiConfirmQuoteEndpointModel`](@ref) | **writes**: confirms a quote of yours that was accepted, which starts the timer for the trade to execute | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetCommunicationsIDEndpointModel
build(::Type{MyKalshiGetCommunicationsIDEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetCommunicationsIDEndpointModel)
MyKalshiGetRFQsEndpointModel
build(::Type{MyKalshiGetRFQsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQsEndpointModel)
MyKalshiCreateRFQEndpointModel
build(::Type{MyKalshiCreateRFQEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateRFQEndpointModel)
MyKalshiGetRFQEndpointModel
build(::Type{MyKalshiGetRFQEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQEndpointModel)
MyKalshiDeleteRFQEndpointModel
build(::Type{MyKalshiDeleteRFQEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteRFQEndpointModel)
MyKalshiGetRFQQuoteEndpointModel
build(::Type{MyKalshiGetRFQQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQQuoteEndpointModel)
MyKalshiDeleteRFQQuoteEndpointModel
build(::Type{MyKalshiDeleteRFQQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteRFQQuoteEndpointModel)
MyKalshiAcceptRFQQuoteEndpointModel
build(::Type{MyKalshiAcceptRFQQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiAcceptRFQQuoteEndpointModel)
MyKalshiConfirmRFQQuoteEndpointModel
build(::Type{MyKalshiConfirmRFQQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiConfirmRFQQuoteEndpointModel)
MyKalshiGetQuotesEndpointModel
build(::Type{MyKalshiGetQuotesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetQuotesEndpointModel)
MyKalshiCreateQuoteEndpointModel
build(::Type{MyKalshiCreateQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateQuoteEndpointModel)
MyKalshiGetQuoteStatsEndpointModel
build(::Type{MyKalshiGetQuoteStatsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetQuoteStatsEndpointModel)
MyKalshiGetQuoteEndpointModel
build(::Type{MyKalshiGetQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetQuoteEndpointModel)
MyKalshiDeleteQuoteEndpointModel
build(::Type{MyKalshiDeleteQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteQuoteEndpointModel)
MyKalshiAcceptQuoteEndpointModel
build(::Type{MyKalshiAcceptQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiAcceptQuoteEndpointModel)
MyKalshiConfirmQuoteEndpointModel
build(::Type{MyKalshiConfirmQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiConfirmQuoteEndpointModel)
```
