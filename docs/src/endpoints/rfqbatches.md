# RFQ batches

These models are for batches of requests for quotes (RFQs). A batch asks for quotes on several combo markets at once, e.g. every parlay of a round robin. A combo market pays on several outcomes together, like a parlay, and each child of the batch is an RFQ on one combo market. Accepting the batch accepts every child or none.

The models marked **writes** commit you to trades. Accepting a batch spends money.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiCommunicationsEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetRFQBatchesEndpointModel`](@ref) | batches of requests for quotes (RFQs), most recently updated first, each with its child RFQs | yes | generic |
| [`MyKalshiCreateRFQBatchEndpointModel`](@ref) | **writes**: creates a batch of requests for quotes (RFQs), one on each of several combo markets | no | generic |
| [`MyKalshiGetRFQBatchEndpointModel`](@ref) | one batch of requests for quotes (RFQs), with its child RFQs | no | generic |
| [`MyKalshiDeleteRFQBatchEndpointModel`](@ref) | **writes**: closes a batch of requests for quotes (RFQs) and every child RFQ of the batch | no | generic |
| [`MyKalshiGetRFQBatchBestQuotesEndpointModel`](@ref) | the best open bid on each side of every child of your batch of requests for quotes (RFQs) | no | generic |
| [`MyKalshiAcceptRFQBatchEndpointModel`](@ref) | **writes**: accepts every child of your batch of requests for quotes (RFQs) on one side, each child from the maker with the best quote on that side | no | generic |
| [`MyKalshiGetRFQBatchQuotesEndpointModel`](@ref) | the batch quotes on a batch of requests for quotes (RFQs) that you can see | no | generic |
| [`MyKalshiCreateRFQBatchQuoteEndpointModel`](@ref) | **writes**: quotes every child of a batch of requests for quotes (RFQs) | no | generic |
| [`MyKalshiDeleteRFQBatchQuoteEndpointModel`](@ref) | **writes**: withdraws one of your open batch quotes, so that the batch quote can no longer be accepted | no | generic |
| [`MyKalshiConfirmRFQBatchQuoteEndpointModel`](@ref) | **writes**: confirms the children that your batch quote won on a batch of requests for quotes (RFQs) | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetRFQBatchesEndpointModel
build(::Type{MyKalshiGetRFQBatchesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQBatchesEndpointModel)
MyKalshiCreateRFQBatchEndpointModel
build(::Type{MyKalshiCreateRFQBatchEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateRFQBatchEndpointModel)
MyKalshiGetRFQBatchEndpointModel
build(::Type{MyKalshiGetRFQBatchEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQBatchEndpointModel)
MyKalshiDeleteRFQBatchEndpointModel
build(::Type{MyKalshiDeleteRFQBatchEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteRFQBatchEndpointModel)
MyKalshiGetRFQBatchBestQuotesEndpointModel
build(::Type{MyKalshiGetRFQBatchBestQuotesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQBatchBestQuotesEndpointModel)
MyKalshiAcceptRFQBatchEndpointModel
build(::Type{MyKalshiAcceptRFQBatchEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiAcceptRFQBatchEndpointModel)
MyKalshiGetRFQBatchQuotesEndpointModel
build(::Type{MyKalshiGetRFQBatchQuotesEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetRFQBatchQuotesEndpointModel)
MyKalshiCreateRFQBatchQuoteEndpointModel
build(::Type{MyKalshiCreateRFQBatchQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateRFQBatchQuoteEndpointModel)
MyKalshiDeleteRFQBatchQuoteEndpointModel
build(::Type{MyKalshiDeleteRFQBatchQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteRFQBatchQuoteEndpointModel)
MyKalshiConfirmRFQBatchQuoteEndpointModel
build(::Type{MyKalshiConfirmRFQBatchQuoteEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiConfirmRFQBatchQuoteEndpointModel)
```
