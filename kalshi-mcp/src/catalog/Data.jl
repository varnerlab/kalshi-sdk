# =============================================================================
# Kalshi MCP server: the tools that read market data
# =============================================================================
# The handlers of the tools that read markets, events, series, order books,
# trades, and candlesticks, followed by _add_data_tools!(...), which lists each
# tool's name, description, input schema, and handler. Each tool reads one
# endpoint, and its arguments are the fields of that endpoint.
# =============================================================================

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# search_markets: the markets that match a filter. A combo market, which combines several events, is left out
# unless the call sets mve_filter -
function _search_markets(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    defaults = Dict{String,Any}("mve_filter" => "exclude");
    return _endpoint_read(arguments, configuration, "GetMarkets", "markets"; defaults = defaults);
end

# get_market: one market, by its ticker -
function _get_market(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetMarket", "markets");
end

# get_orderbook: the resting orders of one market, by price -
function _get_orderbook(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetMarketOrderbook", "levels");
end

# get_trades: the trades of one market, or of every market -
function _get_trades(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetTrades", "trades");
end

# get_candlesticks: the price history of one market, one row for each period -
function _get_candlesticks(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetMarketCandlesticks", "candlesticks");
end

# search_events: the events that match a filter -
function _search_events(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetEvents", "events");
end

# get_event: one event, by its ticker, and the table of its markets. The answer of Kalshi holds the event and
# a list of its markets, so this tool reads the JSON of the answer and returns both -
function _get_event(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    entry = _find_endpoint(configuration, "GetEvent");

    # first_row is an argument of the server. Every other argument is a field of the endpoint -
    first_row = _first_row_argument(arguments);
    fields = Dict{String,Any}();
    for (name, value) ∈ arguments
        if (name != "first_row")
            fields[name] = value;
        end
    end
    model = _endpoint_model(entry, fields);

    # the answer, as Kalshi sent it -
    body = KalshiSDK.api(_client(configuration), model; handler = _body_handler);
    answer = Dict{String,Any}();
    if (isempty(strip(body)) == false)
        answer = JSON.parse(body);
    end

    # the event. With with_nested_markets = true, Kalshi puts the markets inside the event, and otherwise beside it -
    event = Dict{String,Any}();
    records = get(answer, "markets", Any[]);
    if (isa(get(answer, "event", nothing), AbstractDict) == true)
        event = Dict{String,Any}(answer["event"]);
        if (haskey(event, "markets") == true)
            records = event["markets"];
            delete!(event, "markets");
        end
    end

    # the markets, as the table of search_markets, in blocks -
    markets_body = JSON.json(Dict{String,Any}("markets" => records));
    df = KalshiSDK.process_markets_response_dataframe(KalshiSDK.MyKalshiGetMarketsEndpointModel, markets_body);
    result = _block(_rows(df), "markets", first_row);
    result["event"] = _json_value(event);
    return result;
end

# search_series: the series that match a filter -
function _search_series(arguments::AbstractDict, configuration::AbstractDict)::Dict{String,Any}

    return _endpoint_read(arguments, configuration, "GetSeriesList", "series");
end

# Add the market data tools to the list of tools. The input schema of each tool comes from its endpoint -
function _add_data_tools!(tools::Array{MyMCPToolModel,1}, endpoints::AbstractDict)::Nothing

    push!(tools, _endpoint_tool(endpoints, "search_markets",
        "Find markets: one row for each market, with its ticker, title, status, best YES bid and ask, last price, " *
        "volume, open and close times, and exchange_index, the exchange instance that the market trades on. A " *
        "market is one yes-or-no question. Prices are in dollars for one contract, from 0 to 1. Filter by status, by " *
        "series_ticker, or by event_ticker. Combo markets are left out unless you set mve_filter.",
        "GetMarkets", _search_markets));

    push!(tools, _endpoint_tool(endpoints, "get_market",
        "Read one market by its ticker: its title, status, best YES bid and ask, last price, volume, open and " *
        "close times, and exchange_index, the exchange instance that the market trades on. Prices are in dollars " *
        "for one contract.", "GetMarket", _get_market));

    push!(tools, _endpoint_tool(endpoints, "get_orderbook",
        "Read the order book of one market: one row for each price level of the resting YES bids and NO bids, with " *
        "the side (yes or no), the price in dollars, and the number of contracts.", "GetMarketOrderbook", _get_orderbook));

    push!(tools, _endpoint_tool(endpoints, "get_trades",
        "Read the trades of one market: one row for each trade, with the time, the YES and NO price in dollars, " *
        "the number of contracts, and taker_side, the side that crossed the spread. Leave out ticker for the " *
        "trades of every market. The min_ts and max_ts arguments are unix timestamps in seconds.",
        "GetTrades", _get_trades));

    push!(tools, _endpoint_tool(endpoints, "get_candlesticks",
        "Read the price history of one market: one row for each period, with the open, high, low, and close of the " *
        "price in dollars, the YES bid and ask at the close, the volume, and the open interest. The period_interval " *
        "is in minutes: 1, 60, or 1440. The series_ticker is the series of the market, which get_event returns.",
        "GetMarketCandlesticks", _get_candlesticks));

    push!(tools, _endpoint_tool(endpoints, "search_events",
        "Find events: one row for each event, with its ticker, series, title, subtitle, and category. An event groups the " *
        "markets of one question, e.g., one market for each strike of a price on a date.", "GetEvents", _search_events));

    push!(tools, _endpoint_tool(endpoints, "get_event",
        "Read one event by its ticker. Returns event, the fields of the event as Kalshi sends them, e.g., its " *
        "series_ticker, title, and category, and markets, one row for each market of the event, with the columns of " *
        "search_markets.", "GetEvent", _get_event));

    push!(tools, _endpoint_tool(endpoints, "search_series",
        "Find series: one row for each series, with its ticker, title, category, and frequency. A series is a " *
        "recurring family of events, e.g., the daily close of Bitcoin. Filter by category.",
        "GetSeriesList", _search_series));

    return nothing;
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #
