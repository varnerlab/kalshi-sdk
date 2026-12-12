# =============================================================================
# KalshiSDK | the functions that process the responses
# =============================================================================
# A handler receives the type of the endpoint model and the body of one page as
# a String, and returns whatever shape the caller wants.
#
# The `_default_handler` function has one method per endpoint type, so
# `api(client, model)` with no handler keyword returns the table that fits that
# endpoint. Dispatch rather than a lookup table means a new endpoint gets its
# handler by adding a method, and an endpoint with no method of its own falls
# back to the generic table.
#
# Two conventions hold across every handler here, and both come from these
# recorders being meant to run unattended for months:
#
#   1. Every price column is in dollars. Kalshi reports a price either as an
#      integer number of cents or as a decimal string of dollars, depending on
#      the endpoint; _dollars_from reads whichever came and returns dollars.
#   2. A field that is absent becomes `missing`, not an error, because a
#      response that gains or loses a field should cost you one column rather
#      than a night of recording.
#
# The second convention has a consequence worth stating plainly: a handler
# reading a field name the API does not use produces a column of `missing`
# rather than a failure. If a column is empty where you expected values, call
# `api` with `handler = (T, body) -> JSON.parse(body)` and compare the keys.
# =============================================================================
# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
"""
    _markets_dataframe(records::Array{Any,1}) -> DataFrame

Build the market table. The `markets` endpoint and the single market endpoints
return the same record, so both handlers share this, and a market has the same
columns whether it came from the live exchange or from the historical archive.
"""
function _markets_dataframe(records::Array{Any,1})::DataFrame

    # initialize: one array for each column of the table -
    tickers = Array{Union{Missing,String},1}();
    event_tickers = Array{Union{Missing,String},1}();
    titles = Array{Union{Missing,String},1}();
    statuses = Array{Union{Missing,String},1}();
    yes_bids = Array{Union{Missing,Float64},1}();
    yes_asks = Array{Union{Missing,Float64},1}();
    last_prices = Array{Union{Missing,Float64},1}();
    volumes = Array{Union{Missing,Float64},1}();
    open_interests = Array{Union{Missing,Float64},1}();
    open_times = Array{Union{Missing,DateTime},1}();
    close_times = Array{Union{Missing,DateTime},1}();
    exchange_indexes = Array{Union{Missing,Int64},1}();

    # visit the markets one at a time -
    for market ∈ records

        if (isa(market, Dict) == false)
            continue;
        end

        push!(tickers, _as_string(_field(market, "ticker")));
        push!(event_tickers, _as_string(_field(market, "event_ticker")));
        push!(titles, _as_string(_field(market, "title")));
        push!(statuses, _as_string(_field(market, "status")));
        push!(yes_bids, _dollars_from(market, "yes_bid", "yes_bid_dollars"));
        push!(yes_asks, _dollars_from(market, "yes_ask", "yes_ask_dollars"));
        push!(last_prices, _dollars_from(market, "last_price", "last_price_dollars"));
        push!(volumes, _count_from(market, "volume", "volume_fp"));
        push!(open_interests, _count_from(market, "open_interest", "open_interest_fp"));
        push!(open_times, _as_datetime(_field(market, "open_time")));
        push!(close_times, _as_datetime(_field(market, "close_time")));

        # the exchange instance the market trades on. An order on the market
        # needs funds on this instance. A market that does not name its
        # instance stays missing -
        push!(exchange_indexes, _as_int(_field(market, "exchange_index")));
    end

    # put the columns into a table, and return it -
    return DataFrame(ticker = tickers, event_ticker = event_tickers, title = titles,
        status = statuses, yes_bid = yes_bids, yes_ask = yes_asks, last_price = last_prices,
        volume = volumes, open_interest = open_interests, open_time = open_times,
        close_time = close_times, exchange_index = exchange_indexes);
end

"""
    _orders_dataframe(records::Array{Any,1}) -> DataFrame

Build the order table. The live and the archived order endpoints return the same
record, so they share this.

Each record is parsed by [`_order_from`](@ref), the same function the trading
verbs use, so the response schema is written down in exactly one place and a
column here means what the matching field of an [`Order`](@ref) means.
"""
function _orders_dataframe(records::Array{Any,1})::DataFrame

    orders = Order[];
    for record ∈ records
        if (isa(record, Dict) == true)
            push!(orders, _order_from(record));
        end
    end

    return DataFrame(
        order_id = Union{Missing,String}[o.order_id for o ∈ orders],
        client_order_id = Union{Missing,String}[o.client_order_id for o ∈ orders],
        ticker = Union{Missing,String}[o.ticker for o ∈ orders],
        outcome_side = Union{Missing,String}[o.outcome_side for o ∈ orders],
        book_side = Union{Missing,String}[o.book_side for o ∈ orders],
        order_type = Union{Missing,String}[o.order_type for o ∈ orders],
        status = Union{Missing,String}[o.status for o ∈ orders],
        initial_count = Union{Missing,Float64}[o.initial_count for o ∈ orders],
        fill_count = Union{Missing,Float64}[o.fill_count for o ∈ orders],
        remaining_count = Union{Missing,Float64}[o.remaining_count for o ∈ orders],
        yes_price = Union{Missing,Float64}[o.yes_price for o ∈ orders],
        no_price = Union{Missing,Float64}[o.no_price for o ∈ orders],
        price = Union{Missing,Float64}[o.price for o ∈ orders],
        taker_fill_cost = Union{Missing,Float64}[o.taker_fill_cost for o ∈ orders],
        maker_fill_cost = Union{Missing,Float64}[o.maker_fill_cost for o ∈ orders],
        taker_fees = Union{Missing,Float64}[o.taker_fees for o ∈ orders],
        maker_fees = Union{Missing,Float64}[o.maker_fees for o ∈ orders],
        created_time = Union{Missing,DateTime}[o.created_time for o ∈ orders],
        last_update_time = Union{Missing,DateTime}[o.last_update_time for o ∈ orders],
        expiration_time = Union{Missing,DateTime}[o.expiration_time for o ∈ orders],
    );
end

"""
    _orderbook_ladder(response_dict::Dict, side::String) -> Tuple{Array{Any,1},Bool}

Find the price levels of one side of an order book in a response. Returns the
levels, and `true` when the price of each level is in dollars or `false` when
it is in integer cents.

The exchange has spelled the order book more than one way, so the spellings are
tried in order, newest first, and the first one that holds an array is used:

| wrapper key | ladder key | price unit | where it comes from |
| --- | --- | --- | --- |
| `orderbook_fp` | `yes_dollars`, `no_dollars` | dollars | the REST response of the demo exchange, read on 2026-12-11 |
| `orderbook` | `yes_dollars_fp`, `no_dollars_fp` | dollars | the spelling of the websocket snapshot |
| `orderbook` | `yes_dollars`, `no_dollars` | dollars | an older REST response |
| `orderbook` | `yes`, `no` | cents | the oldest REST response |

A ladder that is present but `null` is skipped, so a response that carries a
`null` dollars ladder beside a cents ladder is read from the cents ladder.

### Arguments
- `response_dict::Dict`: the parsed response body.
- `side::String`: `"yes"` or `"no"`.

### Returns
- `Tuple{Array{Any,1},Bool}`: the levels of the ladder, and whether their prices are in dollars. The levels are empty when no spelling matched.
"""
function _orderbook_ladder(response_dict::Dict, side::String)::Tuple{Array{Any,1},Bool}

    # each row is: the key of the wrapper, the key of the ladder inside the
    # wrapper, and whether the prices of that ladder are in dollars -
    spellings = [
        ("orderbook_fp", "$(side)_dollars", true),
        ("orderbook", "$(side)_dollars_fp", true),
        ("orderbook", "$(side)_dollars", true),
        ("orderbook", side, false),
    ];

    for (wrapper_key, ladder_key, in_dollars) ∈ spellings

        wrapper = _nested(response_dict, wrapper_key);
        levels = _field(wrapper, ladder_key, nothing);
        if (isa(levels, AbstractArray) == true)
            return (collect(Any, levels), in_dollars);
        end
    end

    # no spelling matched, which is an empty ladder -
    return (Array{Any,1}(), true);
end

"""
    _candlestick_groups(response_dict::Dict) -> Array{Tuple{Union{Missing,String},Array{Any,1}},1}

Pair each market of a candlestick response with the list of its candlesticks.

The three candlestick endpoints wrap the same candlestick record three ways.
The spellings in this table were read from the demo exchange on 2026-12-11:

- One market: `{"ticker": "M1", "candlesticks": [...]}`. The ticker is on the response, not on each candlestick.
- The batch endpoint: `{"markets": [{"market_ticker": "M1", "candlesticks": [...]}, ...]}`.
- The event endpoint: `{"market_tickers": ["M1", "M2"], "market_candlesticks": [[...], [...]]}`. The two arrays are parallel: the first list of candlesticks belongs to the first ticker.

### Arguments
- `response_dict::Dict`: the parsed response body.

### Returns
- One `(ticker, candlesticks)` pair per market, in the order of the response. A market with no candlesticks has an empty list, and the ticker is `missing` when the response names none.
"""
function _candlestick_groups(response_dict::Dict)::Array{Tuple{Union{Missing,String},Array{Any,1}},1}

    groups = Array{Tuple{Union{Missing,String},Array{Any,1}},1}();

    # the batch endpoint: one object per market under "markets" -
    if (haskey(response_dict, "markets") == true)

        for market ∈ _records(response_dict, "markets")

            if (isa(market, Dict) == false)
                continue;
            end

            ticker = _as_string(_field(market, "market_ticker"));
            push!(groups, (ticker, _records(market, "candlesticks")));
        end

        return groups;
    end

    # the event endpoint: a list of tickers, and a list of lists beside it -
    if (haskey(response_dict, "market_candlesticks") == true)

        tickers = _records(response_dict, "market_tickers");
        lists = _records(response_dict, "market_candlesticks");
        for (index, list) ∈ enumerate(lists)

            if (isa(list, AbstractArray) == false)
                continue;
            end

            # the ticker at the same position, when the response has one there -
            ticker = missing;
            if (index <= length(tickers) && isa(tickers[index], String) == true)
                ticker = tickers[index];
            end

            push!(groups, (ticker, collect(Any, list)));
        end

        return groups;
    end

    # an older spelling of the batch response: a list under "candlesticks"
    # whose entries each hold the ticker and the candlesticks of one market.
    # An entry that has a "candlesticks" list of its own is such a market -
    entries = _records(response_dict, "candlesticks");
    for entry ∈ entries

        if (isa(entry, Dict) == false || isa(get(entry, "candlesticks", nothing), AbstractArray) == false)
            continue;
        end

        ticker = _as_string(_field(entry, "ticker"));
        if (ismissing(ticker) == true)
            ticker = _as_string(_field(entry, "market_ticker"));
        end
        push!(groups, (ticker, _records(entry, "candlesticks")));
    end
    if (isempty(groups) == false)
        return groups;
    end

    # one market: the ticker and the candlesticks are both at the top -
    ticker = _as_string(_field(response_dict, "ticker"));
    push!(groups, (ticker, entries));

    return groups;
end

# --- the default handler: one method per endpoint type, so api(client, model)
# returns the table that fits the endpoint without a handler keyword ---

# the fallback. An endpoint with no method of its own gets the generic table -
function _default_handler(model::Type{T}, response::String) where T <: AbstractKalshiEndpointModel
    return process_generic_response_dataframe(model, response);
end

# order books -
_default_handler(m::Type{MyKalshiGetMarketOrderbookEndpointModel}, r::String) =
    process_orderbook_response_dataframe(m, r);

# the trade tape -
_default_handler(m::Type{MyKalshiGetTradesEndpointModel}, r::String) =
    process_trades_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetTradesHistoricalEndpointModel}, r::String) =
    process_trades_response_dataframe(m, r);

# candlesticks -
_default_handler(m::Type{MyKalshiGetMarketCandlesticksEndpointModel}, r::String) =
    process_candlesticks_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiBatchGetMarketCandlesticksEndpointModel}, r::String) =
    process_candlesticks_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetMarketCandlesticksHistoricalEndpointModel}, r::String) =
    process_candlesticks_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetMarketCandlesticksByEventEndpointModel}, r::String) =
    process_candlesticks_response_dataframe(m, r);

# markets -
_default_handler(m::Type{MyKalshiGetMarketsEndpointModel}, r::String) =
    process_markets_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetHistoricalMarketsEndpointModel}, r::String) =
    process_markets_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetMarketEndpointModel}, r::String) =
    process_market_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetHistoricalMarketEndpointModel}, r::String) =
    process_market_response_dataframe(m, r);

# events and series -
_default_handler(m::Type{MyKalshiGetEventsEndpointModel}, r::String) =
    process_events_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetSeriesListEndpointModel}, r::String) =
    process_series_response_dataframe(m, r);

# the portfolio -
_default_handler(m::Type{MyKalshiGetBalanceEndpointModel}, r::String) =
    process_balance_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetPositionsEndpointModel}, r::String) =
    process_positions_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetHistoricalPositionsEndpointModel}, r::String) =
    process_positions_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetFillsEndpointModel}, r::String) =
    process_fills_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetFillsHistoricalEndpointModel}, r::String) =
    process_fills_response_dataframe(m, r);

# orders -
_default_handler(m::Type{MyKalshiGetOrdersEndpointModel}, r::String) =
    process_orders_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetOrderEndpointModel}, r::String) =
    process_orders_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetHistoricalOrdersEndpointModel}, r::String) =
    process_orders_response_dataframe(m, r);

# the orders, the fills, and the positions of the subtraders of an FCM have the
# shape of your own, so they use the same handlers -
_default_handler(m::Type{MyKalshiGetFCMOrdersEndpointModel}, r::String) =
    process_orders_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetFCMFillsEndpointModel}, r::String) =
    process_fills_response_dataframe(m, r);
_default_handler(m::Type{MyKalshiGetFCMPositionsEndpointModel}, r::String) =
    process_positions_response_dataframe(m, r);

"""
    _holds_only_empty_lists(payload::Dict) -> Bool

Whether a response holds at least one empty list, and nothing beside its empty
lists but a pagination cursor under `"cursor"` or `"next_cursor"`. A list
endpoint with nothing to return sends such a response, e.g.
`{"settlements": [], "cursor": ""}`.
"""
function _holds_only_empty_lists(payload::Dict)::Bool

    empty_lists = 0;
    for (key, value) ∈ payload

        # the cursor of a list endpoint is not data -
        if (key == "cursor" || key == "next_cursor")
            continue;
        end

        # any value that is not an empty list is data -
        if (isa(value, Vector) == false || isempty(value) == false)
            return false;
        end
        empty_lists = empty_lists + 1;
    end

    return (empty_lists > 0);
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    process_orderbook_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the `markets/{ticker}/orderbook` endpoint.

Kalshi keeps two ladders of resting **buy** orders, one for YES and one for NO,
and publishes no asks: an offer to sell YES at a price is the same thing as a
bid to buy NO at one dollar minus that price. This handler returns the two
ladders stacked into one long table, which is the shape that `groupby` and a
join read most easily.

The best YES bid is therefore `maximum(price)` over the YES rows, and the best
YES ask is `1 - maximum(price)` over the NO rows. A side with no resting orders
has no rows, and `maximum` of an empty column throws, so check for rows first.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per price level. The columns are:
    - `side::String`: `"yes"` or `"no"`, which ladder the level sits on.
    - `price::Float64`: the price of the level, in dollars between `0.0` and `1.0`.
    - `count::Float64`: the number of contracts resting at that price.

  The table is empty when the market has no resting orders, which is normal for
  a market that has not opened.

### Example
```julia
book = api(client, build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = ticker,)));

yes_prices = book[book.side .== "yes", :price];
no_prices  = book[book.side .== "no", :price];

# a side with no resting orders has no best price, and maximum(...) of an
# empty column throws, so check both sides first
if (isempty(yes_prices) == false && isempty(no_prices) == false)
    best_bid = maximum(yes_prices);          # the best YES bid
    best_ask = 1.0 - maximum(no_prices);     # the best YES ask
    spread   = best_ask - best_bid;
end
```
"""
function process_orderbook_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    # initialize: one array for each column of the table -
    sides = Array{String,1}();
    prices = Array{Float64,1}();
    counts = Array{Float64,1}();

    # parse the response, and read the YES ladder and then the NO ladder -
    response_dict = JSON.parse(response);
    for side ∈ ["yes", "no"]

        levels, in_dollars = _orderbook_ladder(response_dict, side);
        for level ∈ levels

            # each level is a two element array: the price, then the resting size -
            if (isa(level, AbstractArray) == false || length(level) < 2)
                continue;
            end

            price = _as_float(level[1]);
            count = _as_float(level[2]);
            if (ismissing(price) == true || ismissing(count) == true)
                continue;
            end

            # a ladder in cents is converted, so the price column is always dollars -
            if (in_dollars == false)
                price = price / 100.0;
            end

            push!(sides, side);
            push!(prices, price);
            push!(counts, count);
        end
    end

    return DataFrame(side = sides, price = prices, count = counts);
end

"""
    process_trades_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of `markets/trades`, or of `historical/trades`, which
returns the same records.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per trade, in the order of the response. The columns are
  `trade_id`, `ticker`, `created_time`, `yes_price`, `no_price`, `count`,
  `taker_side`, and `is_block_trade`. The two price columns are in dollars, and
  `taker_side` names the side that crossed the spread.
"""
function process_trades_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    trade_ids = Array{Union{Missing,String},1}();
    tickers = Array{Union{Missing,String},1}();
    created_times = Array{Union{Missing,DateTime},1}();
    yes_prices = Array{Union{Missing,Float64},1}();
    no_prices = Array{Union{Missing,Float64},1}();
    counts = Array{Union{Missing,Float64},1}();
    taker_sides = Array{Union{Missing,String},1}();
    block_flags = Array{Union{Missing,Bool},1}();

    response_dict = JSON.parse(response);
    for trade ∈ _records(response_dict, "trades")

        if (isa(trade, Dict) == false)
            continue;
        end

        push!(trade_ids, _as_string(_field(trade, "trade_id")));
        push!(tickers, _as_string(_field(trade, "ticker")));
        push!(created_times, _as_datetime(_field(trade, "created_time")));
        push!(yes_prices, _dollars_from(trade, "yes_price", "yes_price_dollars"));
        push!(no_prices, _dollars_from(trade, "no_price", "no_price_dollars"));
        push!(counts, _count_from(trade, "count", "count_fp"));
        push!(taker_sides, _as_string(_field(trade, "taker_side")));
        push!(block_flags, _as_bool(_field(trade, "is_block_trade")));
    end

    return DataFrame(trade_id = trade_ids, ticker = tickers, created_time = created_times,
        yes_price = yes_prices, no_price = no_prices, count = counts,
        taker_side = taker_sides, is_block_trade = block_flags);
end

"""
    process_candlesticks_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of any of the candlestick endpoints.

A candlestick record nests its prices one level down, under the `price`,
`yes_bid`, and `yes_ask` keys. This handler flattens the open, high, low, and
close of the traded price, and the close of each side of the book, into columns.

The three candlestick endpoints wrap the records differently: one market, a
batch of markets, and the markets of one event. All three land in the same
table, and the `ticker` column says which market each row belongs to.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per interval. The columns are `ticker`, `end_period_ts`,
  `end_period`, `open`, `high`, `low`, `close`, `yes_bid_close`,
  `yes_ask_close`, `volume`, and `open_interest`. The price columns are in
  dollars, and `end_period` is the end of the interval as a `DateTime` in UTC.
"""
function process_candlesticks_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    tickers = Array{Union{Missing,String},1}();
    end_period_timestamps = Array{Union{Missing,Int64},1}();
    end_periods = Array{Union{Missing,DateTime},1}();
    opens = Array{Union{Missing,Float64},1}();
    highs = Array{Union{Missing,Float64},1}();
    lows = Array{Union{Missing,Float64},1}();
    closes = Array{Union{Missing,Float64},1}();
    yes_bid_closes = Array{Union{Missing,Float64},1}();
    yes_ask_closes = Array{Union{Missing,Float64},1}();
    volumes = Array{Union{Missing,Float64},1}();
    open_interests = Array{Union{Missing,Float64},1}();

    response_dict = JSON.parse(response);

    # one group per market, whichever of the three shapes the response has -
    for (ticker_of_group, candlesticks) ∈ _candlestick_groups(response_dict)

        for candlestick ∈ candlesticks

            if (isa(candlestick, Dict) == false)
                continue;
            end

            # the prices sit one level down, under these three keys -
            price = _nested(candlestick, "price");
            yes_bid = _nested(candlestick, "yes_bid");
            yes_ask = _nested(candlestick, "yes_ask");

            # the end of the interval, as the exchange sent it and as a DateTime -
            timestamp = _as_int(_field(candlestick, "end_period_ts"));
            end_period = missing;
            if (ismissing(timestamp) == false)
                end_period = unix2datetime(timestamp);
            end

            push!(tickers, ticker_of_group);
            push!(end_period_timestamps, timestamp);
            push!(end_periods, end_period);
            push!(opens, _dollars_from(price, "open", "open_dollars"));
            push!(highs, _dollars_from(price, "high", "high_dollars"));
            push!(lows, _dollars_from(price, "low", "low_dollars"));
            push!(closes, _dollars_from(price, "close", "close_dollars"));
            push!(yes_bid_closes, _dollars_from(yes_bid, "close", "close_dollars"));
            push!(yes_ask_closes, _dollars_from(yes_ask, "close", "close_dollars"));
            push!(volumes, _count_from(candlestick, "volume", "volume_fp"));
            push!(open_interests, _count_from(candlestick, "open_interest", "open_interest_fp"));
        end
    end

    return DataFrame(ticker = tickers, end_period_ts = end_period_timestamps,
        end_period = end_periods, open = opens, high = highs, low = lows, close = closes,
        yes_bid_close = yes_bid_closes, yes_ask_close = yes_ask_closes, volume = volumes,
        open_interest = open_interests);
end

"""
    process_markets_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of `markets`, or of `historical/markets`, which returns the
same records.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per market. The columns are `ticker`, `event_ticker`,
  `title`, `status`, `yes_bid`, `yes_ask`, `last_price`, `volume`,
  `open_interest`, `open_time`, `close_time`, and `exchange_index`. The price
  columns are in dollars and the time columns are `DateTime` values in UTC. The
  `exchange_index` column is the number of the exchange instance the market
  trades on: an order on the market needs funds on that instance, and
  `MyKalshiGetSubaccountBalancesEndpointModel` returns the balance on each instance.
"""
function process_markets_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    response_dict = JSON.parse(response);

    return _markets_dataframe(_records(response_dict, "markets"));
end

"""
    process_market_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of `markets/{ticker}`, or of `historical/markets/{ticker}`.
Returns the same columns as [`process_markets_response_dataframe`](@ref), in a
table with one row.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: a one row table, or an empty table when the response holds no market.
"""
function process_market_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    response_dict = JSON.parse(response);

    # the single market endpoints wrap the record, e.g. {"market": {...}} -
    market = _nested(response_dict, "market");
    if (isempty(market) == true)
        market = _unwrap_single_object(response_dict);
    end

    if (haskey(market, "ticker") == false)
        return _markets_dataframe(Array{Any,1}());
    end

    return _markets_dataframe(Any[market]);
end

"""
    process_events_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the `events` endpoint.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per event, with the columns `event_ticker`,
  `series_ticker`, `title`, `sub_title`, `category`, and `mutually_exclusive`.
  When the request asked for nested markets, read those from the payload rather
  than from this table.
"""
function process_events_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    event_tickers = Array{Union{Missing,String},1}();
    series_tickers = Array{Union{Missing,String},1}();
    titles = Array{Union{Missing,String},1}();
    sub_titles = Array{Union{Missing,String},1}();
    categories = Array{Union{Missing,String},1}();
    exclusive_flags = Array{Union{Missing,Bool},1}();

    response_dict = JSON.parse(response);
    for event ∈ _records(response_dict, "events")

        if (isa(event, Dict) == false)
            continue;
        end

        push!(event_tickers, _as_string(_field(event, "event_ticker")));
        push!(series_tickers, _as_string(_field(event, "series_ticker")));
        push!(titles, _as_string(_field(event, "title")));
        push!(sub_titles, _as_string(_field(event, "sub_title")));
        push!(categories, _as_string(_field(event, "category")));
        push!(exclusive_flags, _as_bool(_field(event, "mutually_exclusive")));
    end

    return DataFrame(event_ticker = event_tickers, series_ticker = series_tickers,
        title = titles, sub_title = sub_titles, category = categories,
        mutually_exclusive = exclusive_flags);
end

"""
    process_series_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the `series` endpoint.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per series, with the columns `ticker`, `title`,
  `category`, `frequency`, and `contract_url`.
"""
function process_series_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    tickers = Array{Union{Missing,String},1}();
    titles = Array{Union{Missing,String},1}();
    categories = Array{Union{Missing,String},1}();
    frequencies = Array{Union{Missing,String},1}();
    contract_urls = Array{Union{Missing,String},1}();

    response_dict = JSON.parse(response);
    for series ∈ _records(response_dict, "series")

        if (isa(series, Dict) == false)
            continue;
        end

        push!(tickers, _as_string(_field(series, "ticker")));
        push!(titles, _as_string(_field(series, "title")));
        push!(categories, _as_string(_field(series, "category")));
        push!(frequencies, _as_string(_field(series, "frequency")));
        push!(contract_urls, _as_string(_field(series, "contract_url")));
    end

    return DataFrame(ticker = tickers, title = titles, category = categories,
        frequency = frequencies, contract_url = contract_urls);
end

"""
    process_orders_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the order endpoints, live or archived, and of the single
order endpoint.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per order. The twenty columns are the twenty fields of an [`Order`](@ref), under the same names and in the same order:
    - `order_id`, `client_order_id`, `ticker`: the identifiers and the market.
    - `outcome_side`, `book_side`: the contract the order is positioned for, `"yes"` or `"no"`, and the side of the YES book the order sits on, `"bid"` or `"ask"`.
    - `order_type`, `status`: e.g. `"limit"` and `"resting"`.
    - `initial_count`, `fill_count`, `remaining_count`: numbers of contracts.
    - `yes_price`, `no_price`, `price`: prices in dollars. The `price` column is the price of the `outcome_side` contract.
    - `taker_fill_cost`, `maker_fill_cost`, `taker_fees`, `maker_fees`: dollars.
    - `created_time`, `last_update_time`, `expiration_time`: `DateTime` values in UTC.

  A value the exchange did not send is `missing`.
"""
function process_orders_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    response_dict = JSON.parse(response);

    # the list endpoints hold an array; the single order endpoint wraps one record -
    records = _records(response_dict, "orders");
    if (isempty(records) == true)

        order = _nested(response_dict, "order");
        if (haskey(order, "order_id") == true)
            records = Any[order];
        end
    end

    return _orders_dataframe(records);
end

"""
    process_fills_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the fill endpoints, live or archived.

A fill is one execution against one of your orders. An order that filled in
three pieces has three fills, which is why reconciling a position against your
own orders means summing fills rather than counting orders.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per fill, with the columns `trade_id`, `order_id`,
  `ticker`, `action`, `side`, `count`, `yes_price`, `no_price`, `is_taker`, and
  `created_time`. The price columns are in dollars.
"""
function process_fills_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    trade_ids = Array{Union{Missing,String},1}();
    order_ids = Array{Union{Missing,String},1}();
    tickers = Array{Union{Missing,String},1}();
    actions = Array{Union{Missing,String},1}();
    sides = Array{Union{Missing,String},1}();
    counts = Array{Union{Missing,Float64},1}();
    yes_prices = Array{Union{Missing,Float64},1}();
    no_prices = Array{Union{Missing,Float64},1}();
    taker_flags = Array{Union{Missing,Bool},1}();
    created_times = Array{Union{Missing,DateTime},1}();

    response_dict = JSON.parse(response);
    for fill ∈ _records(response_dict, "fills")

        if (isa(fill, Dict) == false)
            continue;
        end

        push!(trade_ids, _as_string(_field(fill, "trade_id")));
        push!(order_ids, _as_string(_field(fill, "order_id")));
        push!(tickers, _as_string(_field(fill, "ticker")));
        push!(actions, _as_string(_field(fill, "action")));
        push!(sides, _as_string(_field(fill, "side")));
        push!(counts, _count_from(fill, "count", "count_fp"));
        push!(yes_prices, _dollars_from(fill, "yes_price", "yes_price_dollars"));
        push!(no_prices, _dollars_from(fill, "no_price", "no_price_dollars"));
        push!(taker_flags, _as_bool(_field(fill, "is_taker")));
        push!(created_times, _as_datetime(_field(fill, "created_time")));
    end

    return DataFrame(trade_id = trade_ids, order_id = order_ids, ticker = tickers,
        action = actions, side = sides, count = counts, yes_price = yes_prices,
        no_price = no_prices, is_taker = taker_flags, created_time = created_times);
end

"""
    process_positions_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the position endpoints, live or archived.

A position is signed: a positive `position` is a holding of YES contracts and a
negative one is a holding of NO contracts, which is how one number covers both
sides of a market.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per market, with the columns `ticker`, `position`,
  `market_exposure`, `realized_pnl`, `total_traded`, and
  `resting_orders_count`. The three dollar columns are in dollars.
"""
function process_positions_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    tickers = Array{Union{Missing,String},1}();
    positions = Array{Union{Missing,Float64},1}();
    exposures = Array{Union{Missing,Float64},1}();
    realized = Array{Union{Missing,Float64},1}();
    traded = Array{Union{Missing,Float64},1}();
    resting = Array{Union{Missing,Float64},1}();

    response_dict = JSON.parse(response);
    for position ∈ _records(response_dict, "market_positions")

        if (isa(position, Dict) == false)
            continue;
        end

        push!(tickers, _as_string(_field(position, "ticker")));
        push!(positions, _count_from(position, "position", "position_fp"));
        push!(exposures, _dollars_from(position, "market_exposure", "market_exposure_dollars"));
        push!(realized, _dollars_from(position, "realized_pnl", "realized_pnl_dollars"));
        push!(traded, _dollars_from(position, "total_traded", "total_traded_dollars"));
        push!(resting, _count_from(position, "resting_orders_count", "resting_orders_count_fp"));
    end

    return DataFrame(ticker = tickers, position = positions, market_exposure = exposures,
        realized_pnl = realized, total_traded = traded, resting_orders_count = resting);
end

"""
    process_balance_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of the `portfolio/balance` endpoint.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: a one row table with two columns, both in dollars:
    - `balance::Float64`: the cash in the account.
    - `portfolio_value::Float64`: the value of the open positions.
"""
function process_balance_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    response_dict = JSON.parse(response);

    balance = _dollars_from(response_dict, "balance", "balance_dollars");
    portfolio_value = _dollars_from(response_dict, "portfolio_value",
        "portfolio_value_dollars");

    return DataFrame(balance = [balance], portfolio_value = [portfolio_value]);
end

"""
    process_generic_response_dataframe(model::Type{T}, response::String) -> DataFrame where T <: AbstractKalshiEndpointModel

Process the response of any endpoint that has no handler of its own. Finds the
longest list of records in the response and returns one row per record, with a
column for every key that appears in any record. The columns are in the order of
their names. A nested object or array is kept as its JSON text, so nothing in
the response is discarded.

A list of plain values, such as a list of tags, holds no records. A response
with no list of records is read as one record, and gives a table of one row.
A response that holds nothing but empty lists and a cursor, such as
`{"settlements": [], "cursor": ""}`, gives a table with no rows and no columns.

This is the fallback of [`api`](@ref), and the handler to read an endpoint with
while you are working out what it sends. When you know which fields you want,
write a handler like the ones above: typed columns are easier to work with and
they document what the endpoint gives you.

### Arguments
- `model::Type{T}`: the endpoint model type.
- `response::String`: the JSON response body.

### Returns
- `DataFrame`: one row per record of the longest list of records in the response, a table of one row when the response holds no such list, or an empty table when the response holds nothing but empty lists and a cursor. A key that a record lacks is `missing` in the row of that record.
"""
function process_generic_response_dataframe(model::Type{T},
    response::String)::DataFrame where T <: AbstractKalshiEndpointModel

    # a response with no body has no rows and no columns. The exchange answers
    # several of the write endpoints, e.g. a delete, with no body at all -
    if (isempty(strip(response)) == true)
        return DataFrame();
    end

    response_dict = JSON.parse(response);

    # find the collection: the longest list of records in the response. A list
    # of plain values, e.g. of tags, holds no records and is passed over. The
    # keys are visited in sorted order, so two lists of one length always give
    # the same answer -
    records = Array{Any,1}();
    for key ∈ sort(collect(keys(response_dict)))

        candidate = Array{Any,1}();
        for item ∈ _records(response_dict, key)
            if (isa(item, Dict) == true)
                push!(candidate, item);
            end
        end

        if (length(candidate) > length(records))
            records = candidate;
        end
    end

    # no list of records, and nothing in the response but empty lists and a
    # cursor? then the list endpoint has nothing to return, e.g. the settlements
    # of an account that has none, and the table has no rows -
    if (isempty(records) == true && _holds_only_empty_lists(response_dict) == true)
        return DataFrame();
    end

    # no list of records? then the response itself is the one record -
    if (isempty(records) == true)
        records = Any[_unwrap_single_object(response_dict)];
    end

    # the union of the keys across the records, sorted by name. A Dict hands
    # back its keys in no particular order, so the sort is what makes the
    # columns come out in the same order on every call -
    names_seen = Set{String}();
    for record ∈ records
        union!(names_seen, keys(record));
    end
    column_names = sort(collect(names_seen));

    # build the table one column at a time, filling an absent key with missing -
    dataframe = DataFrame();
    for name ∈ column_names

        values = Any[];
        for record ∈ records
            push!(values, _scalarize(get(record, name, missing)));
        end

        # the comprehension gives the column the narrowest type that holds all
        # of its values, e.g. Int64, where values itself is a Vector{Any} -
        dataframe[!, Symbol(name)] = [value for value ∈ values];
    end

    return dataframe;
end

"""
    cursor(payload::Dict) -> Union{Nothing,String}

The pagination cursor of a response, or `nothing` on the last page. Kalshi sends
an empty cursor when there is nothing more to read, and this treats that as
`nothing`, so a paging loop stops on one condition.

[`api`](@ref) follows the pages for you, so you need this only when you pass a
handler that returns the parsed response instead of a table, or when you stopped
a download with `max_pages` and want the cursor out of a payload by hand. A
table that `max_pages` stopped carries the cursor in its metadata instead.

### Arguments
- `payload::Dict`: a parsed response body.

### Returns
- `Union{Nothing,String}`: the cursor of the next page, or `nothing` when the page is last.
"""
function cursor(payload::Dict)::Union{Nothing,String}

    value = _field(payload, "cursor", nothing);
    if (isnothing(value) == true || ismissing(value) == true)
        return nothing;
    end

    if (isa(value, String) == false || isempty(value) == true)
        return nothing;
    end

    return value;
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
