# =============================================================================
# KalshiSDK | the url(...) methods for the request URLs
# =============================================================================
# One url(...) method per endpoint model. Each returns the complete URL of the
# request: the host of the client, the API path, and the query string.
#
# Unlike an API that carries a key in the query string, Kalshi signs each
# request, which happens in src/Network.jl. The URLs built here hold nothing
# secret and are safe to print or log.
# =============================================================================
# --- PRIVATE METHODS BELOW HERE ----------------------------------------------------------------------------- #
# the version prefix that every path of the Kalshi trade API carries -
const _KALSHI_API_PATH = "/trade-api/v2";

"""
    _add_query_parameter!(options::Dict{String,Any}, key::String, value) -> Dict{String,Any}

Record one query parameter, and skip a parameter that was never set. Mutates
`options`, which is why the name ends in `!`.
"""
function _add_query_parameter!(options::Dict{String,Any}, key::String, value)::Dict{String,Any}

    if (isnothing(value) == true)
        return options;
    end

    options[key] = value;

    return options;
end

"""
    _encode_query_value(value) -> String

Render one Julia value the way the Kalshi API reads it in a query string. A
`Bool` becomes `true` or `false` in lowercase, and text is percent encoded, so
a tag or a category that holds a space cannot break the URL.
"""
function _encode_query_value(value)::String

    if (isa(value, Bool) == true && value == true)
        return "true";
    end
    if (isa(value, Bool) == true)
        return "false";
    end

    return HTTP.escapeuri(string(value));
end

"""
    _query_string(options::Dict{String,Any}) -> String

Join the parameters that were set into a query string, with the keys sorted so
that the same model always builds the same URL. Returns an empty string when
nothing was set.
"""
function _query_string(options::Dict{String,Any})::String

    if (isempty(options) == true)
        return "";
    end

    parameters = Array{String,1}();
    for key ∈ sort(collect(keys(options)))
        push!(parameters, "$(key)=$(_encode_query_value(options[key]))");
    end

    return "?" * join(parameters, "&");
end

# --- PRIVATE METHODS ABOVE HERE ----------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE ----------------------------------------------------------------------------- #
"""
    url(client::KalshiClient, model::MyKalshiGetExchangeStatusEndpointModel) -> String

Build the URL string for the `/exchange/status` endpoint of the Kalshi API.
An HTTP GET call to this URL returns whether the exchange and the trading engine are currently active.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetExchangeStatusEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/exchange/status"`.

### Example
```julia
client = load_client();
model = MyKalshiGetExchangeStatusEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetExchangeStatusEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/exchange/status";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetExchangeScheduleEndpointModel) -> String

Build the URL string for the `/exchange/schedule` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the standard trading hours of the exchange, and any maintenance windows.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetExchangeScheduleEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/exchange/schedule"`.

### Example
```julia
client = load_client();
model = MyKalshiGetExchangeScheduleEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetExchangeScheduleEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/exchange/schedule";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetUserDataTimestampEndpointModel) -> String

Build the URL string for the `/exchange/user_data_timestamp` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the timestamp of the most recent change to your account data.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetUserDataTimestampEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/exchange/user_data_timestamp"`.

### Example
```julia
client = load_client();
model = MyKalshiGetUserDataTimestampEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetUserDataTimestampEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/exchange/user_data_timestamp";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetSeriesFeeChangesEndpointModel) -> String

Build the URL string for the `/series/fee_changes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns announced and historical fee changes, by series.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSeriesFeeChangesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/fee_changes"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetSeriesFeeChangesEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSeriesFeeChangesEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/fee_changes";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "show_historical", model.show_historical);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketsEndpointModel) -> String

Build the URL string for the `/markets` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the markets that match a filter, one row per market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketsEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_markets_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "min_created_ts", model.min_created_ts);
    _add_query_parameter!(options, "max_created_ts", model.max_created_ts);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);
    _add_query_parameter!(options, "max_updated_ts", model.max_updated_ts);
    _add_query_parameter!(options, "min_close_ts", model.min_close_ts);
    _add_query_parameter!(options, "max_close_ts", model.max_close_ts);
    _add_query_parameter!(options, "min_settled_ts", model.min_settled_ts);
    _add_query_parameter!(options, "max_settled_ts", model.max_settled_ts);
    _add_query_parameter!(options, "mve_filter", model.mve_filter);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketEndpointModel) -> String

Build the URL string for the `/markets/{ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the description of one market: its title, status, prices, and volume.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/<ticker>"`.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketEndpointModel(; ticker = "TICKER");
request_url = url(client, model);
table = api(client, model; handler = process_market_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketEndpointModel)::String

    # get the path parameters from the model -
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/$(ticker)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketOrderbookEndpointModel) -> String

Build the URL string for the `/markets/{ticker}/orderbook` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the resting orders of one market, by price level, as they stand now.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketOrderbookEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/<ticker>/orderbook"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketOrderbookEndpointModel(; ticker = "TICKER");
request_url = url(client, model);
table = api(client, model; handler = process_orderbook_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketOrderbookEndpointModel)::String

    # get the path parameters from the model -
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/$(ticker)/orderbook";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "depth", model.depth);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketOrderbooksEndpointModel) -> String

Build the URL string for the `/markets/orderbooks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the order books of several markets in one call.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketOrderbooksEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/orderbooks"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketOrderbooksEndpointModel(; tickers = "TICKER");
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketOrderbooksEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/orderbooks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "tickers", model.tickers);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetTradesEndpointModel) -> String

Build the URL string for the `/markets/trades` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the public trade tape: every trade the exchange has printed.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetTradesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/trades"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetTradesEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_trades_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetTradesEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/trades";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "is_block_trade", model.is_block_trade);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}/markets/{ticker}/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the price history of one market, aggregated into fixed intervals.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketCandlesticksEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>/markets/<ticker>/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketCandlesticksEndpointModel(;
    series_ticker = "TICKER", ticker = "TICKER", start_ts = 1, end_ts = 1,
    period_interval = 1
);
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksEndpointModel)::String

    # get the path parameters from the model -
    series_ticker = model.series_ticker;
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)/markets/$(ticker)/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);
    _add_query_parameter!(options, "include_latest_before_start", model.include_latest_before_start);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiBatchGetMarketCandlesticksEndpointModel) -> String

Build the URL string for the `/markets/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the price history of several markets in one call.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiBatchGetMarketCandlesticksEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/markets/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiBatchGetMarketCandlesticksEndpointModel(;
    market_tickers = "TICKER", start_ts = 1, end_ts = 1, period_interval = 1
);
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiBatchGetMarketCandlesticksEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/markets/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "market_tickers", model.market_tickers);
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);
    _add_query_parameter!(options, "include_latest_before_start", model.include_latest_before_start);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSeriesListEndpointModel) -> String

Build the URL string for the `/series` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the series that match a filter, one row per series.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSeriesListEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetSeriesListEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_series_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSeriesListEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "category", model.category);
    _add_query_parameter!(options, "tags", model.tags);
    _add_query_parameter!(options, "include_product_metadata", model.include_product_metadata);
    _add_query_parameter!(options, "include_volume", model.include_volume);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSeriesEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the description of one series: its title, category, and settlement rules.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSeriesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetSeriesEndpointModel(; series_ticker = "TICKER");
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSeriesEndpointModel)::String

    # get the path parameters from the model -
    series_ticker = model.series_ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "include_volume", model.include_volume);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventsEndpointModel) -> String

Build the URL string for the `/events` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the events that match a filter, one row per event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetEventsEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_events_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "with_nested_markets", model.with_nested_markets);
    _add_query_parameter!(options, "with_milestones", model.with_milestones);
    _add_query_parameter!(options, "min_close_ts", model.min_close_ts);
    _add_query_parameter!(options, "min_updated_ts", model.min_updated_ts);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventEndpointModel) -> String

Build the URL string for the `/events/{event_ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the description of one event, and optionally its markets.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/<event_ticker>"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetEventEndpointModel(; event_ticker = "TICKER");
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventEndpointModel)::String

    # get the path parameters from the model -
    event_ticker = model.event_ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/$(event_ticker)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "with_nested_markets", model.with_nested_markets);
    _add_query_parameter!(options, "exclude_markets", model.exclude_markets);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventMetadataEndpointModel) -> String

Build the URL string for the `/events/{event_ticker}/metadata` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the metadata of one event, such as its image and settlement sources.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventMetadataEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/<event_ticker>/metadata"`.

### Example
```julia
client = load_client();
model = MyKalshiGetEventMetadataEndpointModel(; event_ticker = "TICKER");
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventMetadataEndpointModel)::String

    # get the path parameters from the model -
    event_ticker = model.event_ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/$(event_ticker)/metadata";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventFeeChangesEndpointModel) -> String

Build the URL string for the `/events/fee_changes` endpoint of the Kalshi API.
An HTTP GET call to this URL returns announced and historical fee changes, by event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventFeeChangesEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/fee_changes"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetEventFeeChangesEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventFeeChangesEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/fee_changes";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMultivariateEventsEndpointModel) -> String

Build the URL string for the `/events/multivariate` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the multivariate events that match a filter.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMultivariateEventsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/events/multivariate"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMultivariateEventsEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMultivariateEventsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/events/multivariate";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "collection_ticker", model.collection_ticker);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "with_nested_markets", model.with_nested_markets);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksByEventEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}/events/{ticker}/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the price history of every market in one event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketCandlesticksByEventEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>/events/<ticker>/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketCandlesticksByEventEndpointModel(;
    series_ticker = "TICKER", ticker = "TICKER", start_ts = 1, end_ts = 1,
    period_interval = 1
);
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksByEventEndpointModel)::String

    # get the path parameters from the model -
    series_ticker = model.series_ticker;
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)/events/$(ticker)/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel) -> String

Build the URL string for the `/series/{series_ticker}/events/{ticker}/forecast_percentile_history` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the history of the forecast percentiles of one event.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/series/<series_ticker>/events/<ticker>/forecast_percentile_history"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetEventForecastPercentilesHistoryEndpointModel(;
    series_ticker = "TICKER", ticker = "TICKER", percentiles = "TICKER", start_ts = 1,
    end_ts = 1, period_interval = 1
);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetEventForecastPercentilesHistoryEndpointModel)::String

    # get the path parameters from the model -
    series_ticker = model.series_ticker;
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/series/$(series_ticker)/events/$(ticker)/forecast_percentile_history";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "percentiles", model.percentiles);
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalCutoffEndpointModel) -> String

Build the URL string for the `/historical/cutoff` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the timestamp before which the historical endpoints are authoritative.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalCutoffEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/cutoff"`.

### Example
```julia
client = load_client();
model = MyKalshiGetHistoricalCutoffEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalCutoffEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/cutoff";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalMarketsEndpointModel) -> String

Build the URL string for the `/historical/markets` endpoint of the Kalshi API.
An HTTP GET call to this URL returns settled markets from the historical archive.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalMarketsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/markets"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetHistoricalMarketsEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_markets_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalMarketsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/markets";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "tickers", model.tickers);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "series_ticker", model.series_ticker);
    _add_query_parameter!(options, "mve_filter", model.mve_filter);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalMarketEndpointModel) -> String

Build the URL string for the `/historical/markets/{ticker}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one settled market from the historical archive.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalMarketEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/markets/<ticker>"`.

### Example
```julia
client = load_client();
model = MyKalshiGetHistoricalMarketEndpointModel(; ticker = "TICKER");
request_url = url(client, model);
table = api(client, model; handler = process_market_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalMarketEndpointModel)::String

    # get the path parameters from the model -
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/markets/$(ticker)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel) -> String

Build the URL string for the `/historical/markets/{ticker}/candlesticks` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the archived price history of one settled market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/markets/<ticker>/candlesticks"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetMarketCandlesticksHistoricalEndpointModel(;
    ticker = "TICKER", start_ts = 1, end_ts = 1, period_interval = 1
);
request_url = url(client, model);
table = api(client, model; handler = process_candlesticks_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetMarketCandlesticksHistoricalEndpointModel)::String

    # get the path parameters from the model -
    ticker = model.ticker;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/markets/$(ticker)/candlesticks";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "start_ts", model.start_ts);
    _add_query_parameter!(options, "end_ts", model.end_ts);
    _add_query_parameter!(options, "period_interval", model.period_interval);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetTradesHistoricalEndpointModel) -> String

Build the URL string for the `/historical/trades` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the archived public trade tape.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetTradesHistoricalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/trades"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetTradesHistoricalEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_trades_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetTradesHistoricalEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/trades";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "is_block_trade", model.is_block_trade);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalOrdersEndpointModel) -> String

Build the URL string for the `/historical/orders` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your archived orders.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetHistoricalOrdersEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_orders_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalOrdersEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFillsHistoricalEndpointModel) -> String

Build the URL string for the `/historical/fills` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your archived fills.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFillsHistoricalEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/fills"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetFillsHistoricalEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_fills_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFillsHistoricalEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/fills";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetHistoricalPositionsEndpointModel) -> String

Build the URL string for the `/historical/positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your archived positions.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetHistoricalPositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/historical/positions"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetHistoricalPositionsEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_positions_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetHistoricalPositionsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/historical/positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetBalanceEndpointModel) -> String

Build the URL string for the `/portfolio/balance` endpoint of the Kalshi API.
An HTTP GET call to this URL returns the cash balance of your account, in dollars.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetBalanceEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/balance"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetBalanceEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_balance_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetBalanceEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/balance";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetPositionsEndpointModel) -> String

Build the URL string for the `/portfolio/positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your positions, one row per market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetPositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/positions"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetPositionsEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_positions_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetPositionsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "count_filter", model.count_filter);
    _add_query_parameter!(options, "settlement_status", model.settlement_status);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetFillsEndpointModel) -> String

Build the URL string for the `/portfolio/fills` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your fills, one row per fill.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetFillsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/fills"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetFillsEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_fills_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetFillsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/fills";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "order_id", model.order_id);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetSettlementsEndpointModel) -> String

Build the URL string for the `/portfolio/settlements` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your settlements, one row per settled market.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetSettlementsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/settlements"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetSettlementsEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetSettlementsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/settlements";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/orders` endpoint of the Kalshi API.
An HTTP GET call to this URL returns your orders, one row per order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetOrdersEndpointModel();
request_url = url(client, model);
table = api(client, model; handler = process_orders_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrdersEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "ticker", model.ticker);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "status", model.status);
    _add_query_parameter!(options, "min_ts", model.min_ts);
    _add_query_parameter!(options, "max_ts", model.max_ts);
    _add_query_parameter!(options, "limit", model.limit);
    _add_query_parameter!(options, "cursor", model.cursor);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderEndpointModel) -> String

Build the URL string for the `/portfolio/orders/{order_id}` endpoint of the Kalshi API.
An HTTP GET call to this URL returns one of your orders.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders/<order_id>"`.

### Example
```julia
client = load_client();
model = MyKalshiGetOrderEndpointModel(; order_id = "TICKER");
request_url = url(client, model);
table = api(client, model; handler = process_orders_response_dataframe);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderEndpointModel)::String

    # get the path parameters from the model -
    order_id = model.order_id;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders/$(order_id)";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionsEndpointModel) -> String

Build the URL string for the `/portfolio/orders/queue_positions` endpoint of the Kalshi API.
An HTTP GET call to this URL returns where each of your resting orders sits in its price queue.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderQueuePositionsEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders/queue_positions"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiGetOrderQueuePositionsEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionsEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders/queue_positions";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "market_tickers", model.market_tickers);
    _add_query_parameter!(options, "event_ticker", model.event_ticker);
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionEndpointModel) -> String

Build the URL string for the `/portfolio/orders/{order_id}/queue_position` endpoint of the Kalshi API.
An HTTP GET call to this URL returns where one resting order sits in its price queue.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiGetOrderQueuePositionEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/orders/<order_id>/queue_position"`.

### Example
```julia
client = load_client();
model = MyKalshiGetOrderQueuePositionEndpointModel(; order_id = "TICKER");
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiGetOrderQueuePositionEndpointModel)::String

    # get the path parameters from the model -
    order_id = model.order_id;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/orders/$(order_id)/queue_position";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiCreateOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders` endpoint of the Kalshi API.
An HTTP POST call to this URL returns places one order and returns it.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCreateOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders"`.

### Example
```julia
client = load_client();
model = MyKalshiCreateOrderEndpointModel(; payload = Dict{String,Any}("key" => "value"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCreateOrderEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiBatchCreateOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/batched` endpoint of the Kalshi API.
An HTTP POST call to this URL returns places several orders in one request.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiBatchCreateOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/batched"`.

### Example
```julia
client = load_client();
model = MyKalshiBatchCreateOrdersEndpointModel(; payload = Dict{String,Any}("key" => "value"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiBatchCreateOrdersEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/batched";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiCancelOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/{order_id}` endpoint of the Kalshi API.
An HTTP DELETE call to this URL returns cancels one resting order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCancelOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/<order_id>"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiCancelOrderEndpointModel(; order_id = "TICKER");
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCancelOrderEndpointModel)::String

    # get the path parameters from the model -
    order_id = model.order_id;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/$(order_id)";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "market_ticker", model.market_ticker);
    _add_query_parameter!(options, "subaccount", model.subaccount);
    _add_query_parameter!(options, "exchange_index", model.exchange_index);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiBatchCancelOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/batched` endpoint of the Kalshi API.
An HTTP DELETE call to this URL returns cancels several resting orders in one request.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiBatchCancelOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/batched"`.

### Example
```julia
client = load_client();
model = MyKalshiBatchCancelOrdersEndpointModel(; payload = Dict{String,Any}("key" => "value"));
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiBatchCancelOrdersEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/batched";

    # this endpoint has no query parameters -
    return path_string;
end

"""
    url(client::KalshiClient, model::MyKalshiCancelAllOrdersEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders` endpoint of the Kalshi API.
An HTTP DELETE call to this URL returns cancels every resting order of the account.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiCancelAllOrdersEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiCancelAllOrdersEndpointModel();
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiCancelAllOrdersEndpointModel)::String

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiAmendOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/{order_id}/amend` endpoint of the Kalshi API.
An HTTP POST call to this URL returns changes the price or the size of a resting order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiAmendOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/<order_id>/amend"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiAmendOrderEndpointModel(;
    order_id = "TICKER", payload = Dict{String,Any}("key" => "value")
);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiAmendOrderEndpointModel)::String

    # get the path parameters from the model -
    order_id = model.order_id;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/$(order_id)/amend";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

"""
    url(client::KalshiClient, model::MyKalshiDecreaseOrderEndpointModel) -> String

Build the URL string for the `/portfolio/events/orders/{order_id}/decrease` endpoint of the Kalshi API.
An HTTP POST call to this URL returns reduces the remaining size of a resting order.

### Arguments
- `client::KalshiClient`: the client, which holds the host. See [`load_client`](@ref).
- `model::MyKalshiDecreaseOrderEndpointModel`: the endpoint model that holds the request parameters.

### Returns
- `String`: the complete URL string, e.g.
  `"https://external-api.kalshi.com/trade-api/v2/portfolio/events/orders/<order_id>/decrease"`.
  A parameter the model leaves unset is left out of the query string.

### Example
```julia
client = load_client();
model = MyKalshiDecreaseOrderEndpointModel(;
    order_id = "TICKER", payload = Dict{String,Any}("key" => "value")
);
request_url = url(client, model);
```
"""
function url(client::KalshiClient, model::MyKalshiDecreaseOrderEndpointModel)::String

    # get the path parameters from the model -
    order_id = model.order_id;

    # build the path: host + version prefix + endpoint path -
    path_string = "$(client.base_url)$(_KALSHI_API_PATH)/portfolio/events/orders/$(order_id)/decrease";

    # collect the query parameters that the model holds -
    options = Dict{String,Any}();
    _add_query_parameter!(options, "subaccount", model.subaccount);

    # return the path and the query string -
    return path_string * _query_string(options);
end

# --- PUBLIC METHODS ABOVE HERE ----------------------------------------------------------------------------- #
