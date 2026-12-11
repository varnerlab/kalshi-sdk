# Block trades

These models are for block trades. A block trade is a large trade between two named accounts at an agreed price, away from the order book. A proposal names the buyer and the seller, and the trade executes once both accounts have accepted the proposal.

The models marked **writes** commit you to trades. Accepting a block trade proposal spends money.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiCommunicationsEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetBlockTradeProposalsEndpointModel`](@ref) | the block trade proposals that you can see | yes | generic |
| [`MyKalshiProposeBlockTradeEndpointModel`](@ref) | **writes**: proposes a block trade, a large trade between two named accounts at an agreed price | no | generic |
| [`MyKalshiCancelBlockTradeProposalEndpointModel`](@ref) | **writes**: cancels a pending block trade proposal | no | generic |
| [`MyKalshiAcceptBlockTradeProposalEndpointModel`](@ref) | **writes**: accepts a block trade proposal for your side of the trade | no | generic |
| [`MyKalshiRejectBlockTradeProposalEndpointModel`](@ref) | **writes**: rejects a pending block trade proposal | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetBlockTradeProposalsEndpointModel
build(::Type{MyKalshiGetBlockTradeProposalsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetBlockTradeProposalsEndpointModel)
MyKalshiProposeBlockTradeEndpointModel
build(::Type{MyKalshiProposeBlockTradeEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiProposeBlockTradeEndpointModel)
MyKalshiCancelBlockTradeProposalEndpointModel
build(::Type{MyKalshiCancelBlockTradeProposalEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCancelBlockTradeProposalEndpointModel)
MyKalshiAcceptBlockTradeProposalEndpointModel
build(::Type{MyKalshiAcceptBlockTradeProposalEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiAcceptBlockTradeProposalEndpointModel)
MyKalshiRejectBlockTradeProposalEndpointModel
build(::Type{MyKalshiRejectBlockTradeProposalEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiRejectBlockTradeProposalEndpointModel)
```
