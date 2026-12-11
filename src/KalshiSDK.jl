module KalshiSDK

    # load external packages -
    import HTTP # make the HTTP calls and the websocket connection, and encode text for a URL
    import JSON # parse the JSON text that Kalshi returns, and write the bodies we send
    import TOML # read the configuration file that names the credentials
    import Base64: base64encode # encode the signature of a request
    import Dates: DateTime, unix2datetime, datetime2unix, now, UTC # the timestamps on the records
    import Dates: format, @dateformat_str # naming the recorder's hourly files
    import Dates: Date # checking a date that is written as text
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
    export AbstractKalshiLiveDataEndpointModel, AbstractKalshiCommunicationsEndpointModel
    export AbstractKalshiMarketCreationEndpointModel, AbstractKalshiAccountEndpointModel
    export AbstractKalshiFCMEndpointModel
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
    export MyKalshiGetIncentiveProgramsEndpointModel
    export MyKalshiGetIncentiveSchedulesEndpointModel
    export MyKalshiGetDlpProgramsEndpointModel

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
    export MyKalshiGetTagsForSeriesCategoriesEndpointModel
    export MyKalshiGetFiltersForSportsEndpointModel
    export MyKalshiGetMultivariateEventCollectionEndpointModel
    export MyKalshiGetMultivariateEventCollectionsEndpointModel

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
    export MyKalshiSetEventContractExitTriggerEndpointModel
    export MyKalshiGetEventContractExitTriggersEndpointModel
    export MyKalshiDeleteEventContractExitTriggerEndpointModel
    export MyKalshiIntraExchangeInstanceTransferEndpointModel
    export MyKalshiGetIntraExchangeInstanceTransfersEndpointModel
    export MyKalshiGetIntraExchangeInstanceTransferEndpointModel
    export MyKalshiCreateSubaccountEndpointModel
    export MyKalshiApplySubaccountTransferEndpointModel
    export MyKalshiGetSubaccountBalancesEndpointModel
    export MyKalshiGetSubaccountTransfersEndpointModel
    export MyKalshiUpdateSubaccountNettingEndpointModel
    export MyKalshiGetSubaccountNettingEndpointModel
    export MyKalshiGetCreditHistoryEndpointModel
    export MyKalshiGetDepositsEndpointModel
    export MyKalshiGetWithdrawalsEndpointModel
    export MyKalshiGetPortfolioRestingOrderTotalValueEndpointModel
    export MyKalshiGetTargetBalanceAllocationEndpointModel
    export MyKalshiSetTargetBalanceAllocationEndpointModel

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
    export MyKalshiCreateOrderWithExitTriggerEndpointModel
    export MyKalshiGetOrderGroupsEndpointModel
    export MyKalshiCreateOrderGroupEndpointModel
    export MyKalshiGetOrderGroupEndpointModel
    export MyKalshiDeleteOrderGroupEndpointModel
    export MyKalshiResetOrderGroupEndpointModel
    export MyKalshiTriggerOrderGroupEndpointModel
    export MyKalshiUpdateOrderGroupLimitEndpointModel

    # communications endpoints: requests for quotes, quotes, and block trades -
    export MyKalshiGetCommunicationsIDEndpointModel
    export MyKalshiGetBlockTradeProposalsEndpointModel
    export MyKalshiProposeBlockTradeEndpointModel
    export MyKalshiCancelBlockTradeProposalEndpointModel
    export MyKalshiAcceptBlockTradeProposalEndpointModel
    export MyKalshiRejectBlockTradeProposalEndpointModel
    export MyKalshiGetRFQsEndpointModel
    export MyKalshiCreateRFQEndpointModel
    export MyKalshiGetRFQEndpointModel
    export MyKalshiDeleteRFQEndpointModel
    export MyKalshiGetRFQQuoteEndpointModel
    export MyKalshiDeleteRFQQuoteEndpointModel
    export MyKalshiAcceptRFQQuoteEndpointModel
    export MyKalshiConfirmRFQQuoteEndpointModel
    export MyKalshiGetRFQBatchesEndpointModel
    export MyKalshiCreateRFQBatchEndpointModel
    export MyKalshiGetRFQBatchEndpointModel
    export MyKalshiDeleteRFQBatchEndpointModel
    export MyKalshiGetRFQBatchBestQuotesEndpointModel
    export MyKalshiAcceptRFQBatchEndpointModel
    export MyKalshiGetRFQBatchQuotesEndpointModel
    export MyKalshiCreateRFQBatchQuoteEndpointModel
    export MyKalshiDeleteRFQBatchQuoteEndpointModel
    export MyKalshiConfirmRFQBatchQuoteEndpointModel
    export MyKalshiGetQuotesEndpointModel
    export MyKalshiCreateQuoteEndpointModel
    export MyKalshiGetQuoteStatsEndpointModel
    export MyKalshiGetQuoteEndpointModel
    export MyKalshiDeleteQuoteEndpointModel
    export MyKalshiAcceptQuoteEndpointModel
    export MyKalshiConfirmQuoteEndpointModel

    # account endpoints: API keys and the API usage tier -
    export MyKalshiGetApiKeysEndpointModel
    export MyKalshiCreateApiKeyEndpointModel
    export MyKalshiGenerateApiKeyEndpointModel
    export MyKalshiDeleteApiKeyEndpointModel
    export MyKalshiGetAccountApiLimitsEndpointModel
    export MyKalshiUpgradeAccountApiUsageLevelEndpointModel
    export MyKalshiGetAccountApiUsageLevelVolumeProgressEndpointModel
    export MyKalshiGetAccountEndpointCostsEndpointModel

    # live data endpoints: milestones, live data, and structured targets -
    export MyKalshiGetLiveDataByMilestoneEndpointModel
    export MyKalshiGetLiveDataEndpointModel
    export MyKalshiGetLiveDatasEndpointModel
    export MyKalshiGetGameStatsEndpointModel
    export MyKalshiGetEventLiveDataEndpointModel
    export MyKalshiGetWeatherIndexEndpointModel
    export MyKalshiGetWeatherIndexCalibrationsEndpointModel
    export MyKalshiGetStructuredTargetsEndpointModel
    export MyKalshiGetStructuredTargetEndpointModel
    export MyKalshiGetMilestoneEndpointModel
    export MyKalshiGetMilestonesEndpointModel

    # market creation endpoints: combo, weather, concert, and flight markets -
    export MyKalshiCreateWeatherPointMarketEndpointModel
    export MyKalshiGetWeatherPointAvailabilityEndpointModel
    export MyKalshiCreateConcertCancellationMarketEndpointModel
    export MyKalshiGetConcertCancellationAvailabilityEndpointModel
    export MyKalshiGetConcertsEndpointModel
    export MyKalshiSearchConcertsEndpointModel
    export MyKalshiCreateFlightDisruptionMarketEndpointModel
    export MyKalshiGetFlightDisruptionAvailabilityEndpointModel
    export MyKalshiGetFlightsEndpointModel
    export MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel

    # FCM endpoints: the subtraders of a futures commission merchant -
    export MyKalshiGetFCMFillsEndpointModel
    export MyKalshiGetFCMOrdersEndpointModel
    export MyKalshiListFCMSubtradersEndpointModel
    export MyKalshiCreateFCMSubtraderEndpointModel
    export MyKalshiGetFCMEventContractDailyCapEndpointModel
    export MyKalshiUpdateFCMEventContractDailyCapEndpointModel
    export MyKalshiDeleteFCMEventContractDailyCapEndpointModel
    export MyKalshiGetFCMSubtraderBlockedCategoriesEndpointModel
    export MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel
    export MyKalshiGetFCMPositionsEndpointModel
    export MyKalshiCreateFCMPositionTransferEndpointModel

end # module KalshiSDK
