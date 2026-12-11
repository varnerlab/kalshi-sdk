# API keys and limits

These models are for the API access of your account: the API keys, the API usage tier, and the rate limits of the tier.

The models marked **writes** create and delete API keys. Deleting the key that your client signs with locks that client out, and the private key that [`MyKalshiGenerateApiKeyEndpointModel`](@ref) returns cannot be read a second time.

Every example on this page assumes `using KalshiSDK` and a client:

```julia
client = load_client();
```

See [Credentials](../api/client.md) for the configuration file it reads.

All the models on this page are subtypes of [`AbstractKalshiAccountEndpointModel`](@ref).

| Model | What it does | Pages | Handler |
|---|---|---|---|
| [`MyKalshiGetApiKeysEndpointModel`](@ref) | the API keys of your account | no | generic |
| [`MyKalshiCreateApiKeyEndpointModel`](@ref) | **writes**: registers a public key of your own as a new API key | no | generic |
| [`MyKalshiGenerateApiKeyEndpointModel`](@ref) | **writes**: creates a new API key with its key pair, and returns the private key | no | generic |
| [`MyKalshiDeleteApiKeyEndpointModel`](@ref) | **writes**: deletes one API key for good | no | generic |
| [`MyKalshiGetAccountApiLimitsEndpointModel`](@ref) | the API usage tier of your account and the rate limits of the tier | no | generic |
| [`MyKalshiUpgradeAccountApiUsageLevelEndpointModel`](@ref) | **writes**: upgrades your account to the Advanced API usage tier | no | generic |
| [`MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel`](@ref) | your trading volume counted toward the API usage tiers that are earned by volume | no | generic |
| [`MyKalshiGetAccountEndpointCostsEndpointModel`](@ref) | the endpoints whose rate-limit cost differs from the default cost | no | generic |

**Pages** says whether [`api`](@ref) follows a cursor for that endpoint and merges the pages. **Handler** names the handler `api` uses by default; `generic` means the endpoint has no handler of its own and falls back to [`process_generic_response_dataframe`](@ref).

```@docs
MyKalshiGetApiKeysEndpointModel
build(::Type{MyKalshiGetApiKeysEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetApiKeysEndpointModel)
MyKalshiCreateApiKeyEndpointModel
build(::Type{MyKalshiCreateApiKeyEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiCreateApiKeyEndpointModel)
MyKalshiGenerateApiKeyEndpointModel
build(::Type{MyKalshiGenerateApiKeyEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGenerateApiKeyEndpointModel)
MyKalshiDeleteApiKeyEndpointModel
build(::Type{MyKalshiDeleteApiKeyEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiDeleteApiKeyEndpointModel)
MyKalshiGetAccountApiLimitsEndpointModel
build(::Type{MyKalshiGetAccountApiLimitsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetAccountApiLimitsEndpointModel)
MyKalshiUpgradeAccountApiUsageLevelEndpointModel
build(::Type{MyKalshiUpgradeAccountApiUsageLevelEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiUpgradeAccountApiUsageLevelEndpointModel)
MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel
build(::Type{MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel)
MyKalshiGetAccountEndpointCostsEndpointModel
build(::Type{MyKalshiGetAccountEndpointCostsEndpointModel}, ::NamedTuple)
url(::KalshiClient, ::MyKalshiGetAccountEndpointCostsEndpointModel)
```
