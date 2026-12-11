module KalshiSDK

    # load external packages -
    import HTTP # make the HTTP calls and the websocket connection, and encode text for a URL
    import JSON # parse the JSON text that Kalshi returns, and write the bodies we send
    import TOML # read the configuration file that names the credentials
    import Base64: base64encode # encode the signature of a request
    import Dates: DateTime, unix2datetime, datetime2unix, now, UTC # the timestamps on the records
    import Dates: format, @dateformat_str # naming the recorder's hourly files
    import Dates: Millisecond, Minute # the fraction of a second and the zone offset of a timestamp
    import DataFrames: DataFrame, metadata, metadata! # tables for the responses

    # load my codes -
    include("Types.jl")      # the client, the errors, the hierarchy, and the endpoint models
    include("Utility.jl")    # load_client, the page merge, and the shared parsers
    include("Factory.jl")    # the build(...) methods for the models, and the url(...) methods
    include("Handler.jl")    # the functions that process the responses
    include("Network.jl")    # the api(...) method, the signing, and the HTTP calls
    include("Trading.jl")    # submit, amend, decrease, cancel, cancelall
    include("Streaming.jl")  # the websocket stream
    include("Recorder.jl")   # writing a stream to disk, unattended

    # ---------------------------------------------------------------------
    # what do we export?
    # ---------------------------------------------------------------------

    # the client -
    export KalshiClient, load_client

    # the verbs. build makes a model, url and api read; the rest trade -
    export build, url, api
    export submit, amend, decrease, cancel, cancelall

    # the hosts -
    export KALSHI_PRODUCTION_BASE_URL, KALSHI_DEMO_BASE_URL
    export KALSHI_PRODUCTION_STREAM_URL, KALSHI_DEMO_STREAM_URL

    # what an order's enumerated fields take -
    export KALSHI_TIME_IN_FORCE, KALSHI_SELF_TRADE_PREVENTION

    # the abstract types -
    export AbstractKalshiEndpointModel, AbstractKalshiExchangeEndpointModel
    export AbstractKalshiMarketDataEndpointModel, AbstractKalshiMarketEndpointModel, AbstractKalshiEventEndpointModel
    export AbstractKalshiHistoricalEndpointModel, AbstractKalshiPortfolioEndpointModel, AbstractKalshiTradingEndpointModel
    export AbstractKalshiOrderModel

    # the errors, and the order that the trading verbs return -
    export KalshiError, KalshiSequenceError, Order

    # the order models -
    export MyKalshiLimitOrderModel, MyKalshiMarketOrderModel

    # the response handlers, and the pagination cursor -
    export process_orderbook_response_dataframe, process_trades_response_dataframe
    export process_candlesticks_response_dataframe
    export process_markets_response_dataframe, process_market_response_dataframe
    export process_events_response_dataframe, process_series_response_dataframe
    export process_orders_response_dataframe, process_fills_response_dataframe
    export process_positions_response_dataframe, process_balance_response_dataframe
    export process_generic_response_dataframe
    export cursor

    # the stream -
    export KalshiStream, connect_market_stream
    export subscribe!, unsubscribe!
    export on_orderbook_snapshot, on_orderbook_delta, on_trade, on_ticker, on_fill
    export on_sequence_gap, on_connect, on_disconnect
    export start!, stop!, isrunning

    # the recorder -
    export KalshiRecorder, connect_recorder, record!

    # the credential helper -
    export hidesignature

    # the endpoint models -

    # exchange endpoints -
    export MyKalshiGetExchangeStatusEndpointModel
    export MyKalshiGetExchangeScheduleEndpointModel
    export MyKalshiGetUserDataTimestampEndpointModel
    export MyKalshiGetSeriesFeeChangesEndpointModel

    # market endpoints -
    export MyKalshiGetMarketsEndpointModel
    export MyKalshiGetMarketEndpointModel
    export MyKalshiGetMarketOrderbookEndpointModel
    export MyKalshiGetMarketOrderbooksEndpointModel
    export MyKalshiGetTradesEndpointModel
    export MyKalshiGetMarketCandlesticksEndpointModel
    export MyKalshiBatchGetMarketCandlesticksEndpointModel
    export MyKalshiGetSeriesListEndpointModel
    export MyKalshiGetSeriesEndpointModel

    # events endpoints -
    export MyKalshiGetEventsEndpointModel
    export MyKalshiGetEventEndpointModel
    export MyKalshiGetEventMetadataEndpointModel
    export MyKalshiGetEventFeeChangesEndpointModel
    export MyKalshiGetMultivariateEventsEndpointModel
    export MyKalshiGetMarketCandlesticksByEventEndpointModel
    export MyKalshiGetEventForecastPercentilesHistoryEndpointModel

    # historical endpoints -
    export MyKalshiGetHistoricalCutoffEndpointModel
    export MyKalshiGetHistoricalMarketsEndpointModel
    export MyKalshiGetHistoricalMarketEndpointModel
    export MyKalshiGetMarketCandlesticksHistoricalEndpointModel
    export MyKalshiGetTradesHistoricalEndpointModel
    export MyKalshiGetHistoricalOrdersEndpointModel
    export MyKalshiGetFillsHistoricalEndpointModel
    export MyKalshiGetHistoricalPositionsEndpointModel

    # portfolio endpoints -
    export MyKalshiGetBalanceEndpointModel
    export MyKalshiGetPositionsEndpointModel
    export MyKalshiGetFillsEndpointModel
    export MyKalshiGetSettlementsEndpointModel

    # trading endpoints -
    export MyKalshiGetOrdersEndpointModel
    export MyKalshiGetOrderEndpointModel
    export MyKalshiGetOrderQueuePositionsEndpointModel
    export MyKalshiGetOrderQueuePositionEndpointModel
    export MyKalshiCreateOrderEndpointModel
    export MyKalshiBatchCreateOrdersEndpointModel
    export MyKalshiCancelOrderEndpointModel
    export MyKalshiBatchCancelOrdersEndpointModel
    export MyKalshiCancelAllOrdersEndpointModel
    export MyKalshiAmendOrderEndpointModel
    export MyKalshiDecreaseOrderEndpointModel

end # module KalshiSDK
