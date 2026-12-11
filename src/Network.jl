# =============================================================================
# KalshiSDK | the api(...) method, the signing, and the HTTP calls
# =============================================================================
# One public entry point. The `api(client, model)` function builds the URL,
# signs the request, sends it, follows the pages of a paginated endpoint, and
# hands each page to a handler.
#
# The signing is what differs most from an API that carries a key in the query
# string. Kalshi requires a signature over the text
#
#     timestamp * METHOD * path
#
# in three request headers, where the path excludes the host and the query
# string. The timestamp is inside the signed text, so the headers are rebuilt
# for every request: a cached header dictionary is the usual reason a working
# client starts failing, and a clock more than a few seconds out invalidates
# every signature with a bare 401 and no explanation.
# =============================================================================
# --- CONSTANTS BELOW HERE ------------------------------------------------------------------------------------- #
"""
    KALSHI_PRODUCTION_BASE_URL

The REST host of the production exchange, `"https://external-api.kalshi.com"`.
"""
const KALSHI_PRODUCTION_BASE_URL = "https://external-api.kalshi.com";

"""
    KALSHI_DEMO_BASE_URL

The REST host of the demo exchange, `"https://external-api.demo.kalshi.co"`.
Develop against this one: it takes the same requests and returns the same
shapes, and nothing on it is real.
"""
const KALSHI_DEMO_BASE_URL = "https://external-api.demo.kalshi.co";

"""
    KALSHI_PRODUCTION_STREAM_URL

The websocket host of the production exchange.
"""
const KALSHI_PRODUCTION_STREAM_URL = "wss://external-api-ws.kalshi.com";

"""
    KALSHI_DEMO_STREAM_URL

The websocket host of the demo exchange.
"""
const KALSHI_DEMO_STREAM_URL = "wss://external-api-ws.demo.kalshi.co";

# how hard we retry a rate limited request before giving up -
const _MAX_ATTEMPTS = 5;
const _INITIAL_BACKOFF = 2.0;   # seconds

# --- CONSTANTS ABOVE HERE ------------------------------------------------------------------------------------- #

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# The handler of api when the caller passes none. This generic function has no
# methods here; the methods are added in Handler.jl, one per endpoint type.
function _default_handler end

"""
    _http_method(model::AbstractKalshiEndpointModel) -> String

The HTTP method of an endpoint. Reading is the default, and the endpoints that
write override it below.
"""
_http_method(model::AbstractKalshiEndpointModel) = "GET";

# the endpoints that write, listed here in one place on purpose. A call to
# api(...) with one of these models changes something on the exchange: it places
# or cancels an order, moves money, makes or deletes a key, or commits to a
# trade. The order endpoints come first -
_http_method(model::MyKalshiCreateOrderEndpointModel) = "POST";
_http_method(model::MyKalshiBatchCreateOrdersEndpointModel) = "POST";
_http_method(model::MyKalshiAmendOrderEndpointModel) = "POST";
_http_method(model::MyKalshiDecreaseOrderEndpointModel) = "POST";
_http_method(model::MyKalshiCancelOrderEndpointModel) = "DELETE";
_http_method(model::MyKalshiBatchCancelOrdersEndpointModel) = "DELETE";
_http_method(model::MyKalshiCancelAllOrdersEndpointModel) = "DELETE";

# order groups, and an order with an exit trigger -
_http_method(model::MyKalshiCreateOrderWithExitTriggerEndpointModel) = "POST";
_http_method(model::MyKalshiCreateOrderGroupEndpointModel) = "POST";
_http_method(model::MyKalshiDeleteOrderGroupEndpointModel) = "DELETE";
_http_method(model::MyKalshiResetOrderGroupEndpointModel) = "PUT";
_http_method(model::MyKalshiTriggerOrderGroupEndpointModel) = "PUT";
_http_method(model::MyKalshiUpdateOrderGroupLimitEndpointModel) = "PUT";

# exit triggers on a position, subaccounts, transfers, and the target balance allocation -
_http_method(model::MyKalshiSetEventContractExitTriggerEndpointModel) = "PUT";
_http_method(model::MyKalshiDeleteEventContractExitTriggerEndpointModel) = "DELETE";
_http_method(model::MyKalshiIntraExchangeInstanceTransferEndpointModel) = "POST";
_http_method(model::MyKalshiCreateSubaccountEndpointModel) = "POST";
_http_method(model::MyKalshiApplySubaccountTransferEndpointModel) = "POST";
_http_method(model::MyKalshiUpdateSubaccountNettingEndpointModel) = "PUT";
_http_method(model::MyKalshiSetTargetBalanceAllocationEndpointModel) = "POST";

# requests for quotes, quotes, and block trades -
_http_method(model::MyKalshiProposeBlockTradeEndpointModel) = "POST";
_http_method(model::MyKalshiCancelBlockTradeProposalEndpointModel) = "DELETE";
_http_method(model::MyKalshiAcceptBlockTradeProposalEndpointModel) = "POST";
_http_method(model::MyKalshiRejectBlockTradeProposalEndpointModel) = "POST";
_http_method(model::MyKalshiCreateRFQEndpointModel) = "POST";
_http_method(model::MyKalshiDeleteRFQEndpointModel) = "DELETE";
_http_method(model::MyKalshiDeleteRFQQuoteEndpointModel) = "DELETE";
_http_method(model::MyKalshiAcceptRFQQuoteEndpointModel) = "PUT";
_http_method(model::MyKalshiConfirmRFQQuoteEndpointModel) = "PUT";
_http_method(model::MyKalshiCreateRFQBatchEndpointModel) = "POST";
_http_method(model::MyKalshiDeleteRFQBatchEndpointModel) = "DELETE";
_http_method(model::MyKalshiAcceptRFQBatchEndpointModel) = "PUT";
_http_method(model::MyKalshiCreateRFQBatchQuoteEndpointModel) = "POST";
_http_method(model::MyKalshiDeleteRFQBatchQuoteEndpointModel) = "DELETE";
_http_method(model::MyKalshiConfirmRFQBatchQuoteEndpointModel) = "PUT";
_http_method(model::MyKalshiCreateQuoteEndpointModel) = "POST";
_http_method(model::MyKalshiDeleteQuoteEndpointModel) = "DELETE";
_http_method(model::MyKalshiAcceptQuoteEndpointModel) = "PUT";
_http_method(model::MyKalshiConfirmQuoteEndpointModel) = "PUT";

# API keys, and the API usage tier -
_http_method(model::MyKalshiCreateApiKeyEndpointModel) = "POST";
_http_method(model::MyKalshiGenerateApiKeyEndpointModel) = "POST";
_http_method(model::MyKalshiDeleteApiKeyEndpointModel) = "DELETE";
_http_method(model::MyKalshiUpgradeAccountApiUsageLevelEndpointModel) = "POST";

# markets made on request -
_http_method(model::MyKalshiCreateWeatherPointMarketEndpointModel) = "POST";
_http_method(model::MyKalshiCreateConcertCancellationMarketEndpointModel) = "POST";
_http_method(model::MyKalshiCreateFlightDisruptionMarketEndpointModel) = "POST";
_http_method(model::MyKalshiCreateMarketInMultivariateEventCollectionEndpointModel) = "POST";

# the subtraders of a futures commission merchant -
_http_method(model::MyKalshiCreateFCMSubtraderEndpointModel) = "POST";
_http_method(model::MyKalshiUpdateFCMEventContractDailyCapEndpointModel) = "PUT";
_http_method(model::MyKalshiDeleteFCMEventContractDailyCapEndpointModel) = "DELETE";
_http_method(model::MyKalshiUpdateFCMSubtraderBlockedCategoriesEndpointModel) = "PUT";
_http_method(model::MyKalshiCreateFCMPositionTransferEndpointModel) = "POST";

"""
    _is_paginated(model::AbstractKalshiEndpointModel) -> Bool

Whether an endpoint returns its records a page at a time. A paginated endpoint
carries a `cursor` in its response, which [`api`](@ref) follows.
"""
_is_paginated(model::AbstractKalshiEndpointModel) = false;

_is_paginated(model::MyKalshiGetMarketsEndpointModel) = true;
_is_paginated(model::MyKalshiGetTradesEndpointModel) = true;
_is_paginated(model::MyKalshiGetEventsEndpointModel) = true;
_is_paginated(model::MyKalshiGetEventFeeChangesEndpointModel) = true;
_is_paginated(model::MyKalshiGetMultivariateEventsEndpointModel) = true;
_is_paginated(model::MyKalshiGetHistoricalMarketsEndpointModel) = true;
_is_paginated(model::MyKalshiGetTradesHistoricalEndpointModel) = true;
_is_paginated(model::MyKalshiGetHistoricalOrdersEndpointModel) = true;
_is_paginated(model::MyKalshiGetFillsHistoricalEndpointModel) = true;
_is_paginated(model::MyKalshiGetHistoricalPositionsEndpointModel) = true;
_is_paginated(model::MyKalshiGetPositionsEndpointModel) = true;
_is_paginated(model::MyKalshiGetFillsEndpointModel) = true;
_is_paginated(model::MyKalshiGetSettlementsEndpointModel) = true;
_is_paginated(model::MyKalshiGetOrdersEndpointModel) = true;
_is_paginated(model::MyKalshiGetIncentiveProgramsEndpointModel) = true;
_is_paginated(model::MyKalshiGetMultivariateEventCollectionsEndpointModel) = true;
_is_paginated(model::MyKalshiGetIntraExchangeInstanceTransfersEndpointModel) = true;
_is_paginated(model::MyKalshiGetSubaccountTransfersEndpointModel) = true;
_is_paginated(model::MyKalshiGetCreditHistoryEndpointModel) = true;
_is_paginated(model::MyKalshiGetDepositsEndpointModel) = true;
_is_paginated(model::MyKalshiGetWithdrawalsEndpointModel) = true;
_is_paginated(model::MyKalshiGetBlockTradeProposalsEndpointModel) = true;
_is_paginated(model::MyKalshiGetRFQsEndpointModel) = true;
_is_paginated(model::MyKalshiGetRFQBatchesEndpointModel) = true;
_is_paginated(model::MyKalshiGetQuotesEndpointModel) = true;
_is_paginated(model::MyKalshiGetStructuredTargetsEndpointModel) = true;
_is_paginated(model::MyKalshiGetMilestonesEndpointModel) = true;
_is_paginated(model::MyKalshiGetFCMFillsEndpointModel) = true;
_is_paginated(model::MyKalshiGetFCMOrdersEndpointModel) = true;
_is_paginated(model::MyKalshiGetFCMPositionsEndpointModel) = true;

"""
    _request_body(model::AbstractKalshiEndpointModel) -> Union{Nothing,Dict{String,Any}}

The JSON body of a request, and `nothing` for a request that sends no body.

The order endpoints hold the whole body in a `payload` field, and their methods
are here. Every other endpoint that sends a body has its method in
`src/Factory.jl`, beside its `url` method, and that method builds the body from
the fields of the model.
"""
_request_body(model::AbstractKalshiEndpointModel) = nothing;

_request_body(model::MyKalshiCreateOrderEndpointModel) = model.payload;
_request_body(model::MyKalshiBatchCreateOrdersEndpointModel) = model.payload;
_request_body(model::MyKalshiBatchCancelOrdersEndpointModel) = model.payload;
_request_body(model::MyKalshiAmendOrderEndpointModel) = model.payload;
_request_body(model::MyKalshiDecreaseOrderEndpointModel) = model.payload;
_request_body(model::MyKalshiCreateOrderWithExitTriggerEndpointModel) = model.payload;

"""
    _signing_path(request_url::String) -> String

The path that goes into the signed text. Kalshi signs the path only, so the host
and the query string are both dropped:
`".../trade-api/v2/markets?limit=10"` signs as `"/trade-api/v2/markets"`.
"""
function _signing_path(request_url::String)::String
    return HTTP.URI(request_url).path;
end

"""
    _assert_openssl_available()

Check that `openssl` is on the PATH. We sign with it, so a missing binary is
worth catching here, with a message that says what to install, rather than
inside the first signature.

### Throws
- `ErrorException`: when `openssl` is not on the PATH.
"""
function _assert_openssl_available()

    if (Sys.which("openssl") === nothing)
        throw(ErrorException("KalshiSDK signs its requests with openssl, and openssl is not " *
            "on the PATH. Install it, e.g. with `brew install openssl` or `apt install openssl`."));
    end

    return nothing;
end

"""
    _detect_key_type(private_key_path::String) -> Symbol

Return `:ed25519` or `:rsa` by asking `openssl` what the key is. We ask rather
than read the header of the file, because both kinds of key are written with the
same PKCS#8 header and the header does not say which it is.

### Throws
- `ArgumentError`: when the file does not hold a private key we can read.
"""
function _detect_key_type(private_key_path::String)::Symbol

    _assert_openssl_available();

    # the error of openssl can quote the contents of the file, which is the
    # private key, so we throw our own error in its place -
    description = nothing;
    try
        description = read(pipeline(`openssl pkey -in $(private_key_path) -noout -text`,
            stderr = devnull), String);
    catch
        throw(ArgumentError("We cannot read a private key from $(private_key_path). " *
            "Check that the file is the private key of your Kalshi API key, in PEM format."));
    end

    if (occursin("ED25519", uppercase(description)) == true)
        return :ed25519;
    end

    return :rsa;
end

"""
    _sign_text(private_key_path::String, text::String, keytype::Symbol) -> String

Sign `text` with the private key and return the signature encoded with base64,
which is the form the header takes. An Ed25519 key signs the text itself; an RSA
key signs with PSS padding over a SHA-256 digest, with a salt the length of the
digest, which is what Kalshi expects.

### Throws
- `ArgumentError`: when `openssl` cannot sign with the file at `private_key_path`, e.g. because the file is not a private key, or `keytype` names the wrong algorithm for it.
- `InterruptException`: when an interrupt arrives while `openssl` runs.
"""
function _sign_text(private_key_path::String, text::String, keytype::Symbol)::String

    _assert_openssl_available();

    # openssl reads and writes files, so we work in a directory that is removed
    # when we are done, whether the signing worked or not -
    directory = mktempdir();
    try
        message_path = joinpath(directory, "message.bin");
        signature_path = joinpath(directory, "signature.bin");
        write(message_path, text);

        command = `openssl dgst -sha256 -sign $(private_key_path) -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:digest -out $(signature_path) $(message_path)`;
        if (keytype == :ed25519)
            command = `openssl pkeyutl -sign -inkey $(private_key_path) -rawin -in $(message_path) -out $(signature_path)`;
        end

        # the error of openssl can quote the contents of the key file, so its
        # output is discarded and we throw our own error in its place -
        try
            run(pipeline(command, stderr = devnull));
        catch exception

            # an interrupt that arrives while openssl runs is not a bad key -
            if (isa(exception, InterruptException) == true)
                rethrow();
            end

            throw(ArgumentError("openssl could not sign with the private key at " *
                "$(private_key_path), read as an $(keytype) key. Check that the file is the " *
                "private key of your Kalshi API key, in PEM format."));
        end

        return base64encode(read(signature_path));
    finally
        rm(directory; force = true, recursive = true);
    end
end

"""
    _build_headers!(client::KalshiClient, method::String, request_url::String) -> Vector{Pair{String,String}}

Build the signed headers of one request. Mutates `client`, which is why the name
ends in `!`: the first call works out the algorithm of the key and stores it on
the client, so later calls do not run `openssl` twice per request.
"""
function _build_headers!(client::KalshiClient, method::String,
    request_url::String)::Vector{Pair{String,String}}

    # the timestamp is part of the signed text, so each request gets its own -
    timestamp = string(round(Int64, time() * 1000.0));

    # work out the algorithm of the key once, and remember it -
    if (client.keytype == :detect)
        client.keytype = _detect_key_type(client.private_key_path);
    end

    signature = _sign_text(client.private_key_path,
        timestamp * method * _signing_path(request_url), client.keytype);

    return [
        "KALSHI-ACCESS-KEY" => client.key_id,
        "KALSHI-ACCESS-SIGNATURE" => signature,
        "KALSHI-ACCESS-TIMESTAMP" => timestamp,
        "Accept" => "application/json",
        "User-Agent" => "KalshiSDK.jl",
    ];
end

"""
    _http_call!(client::KalshiClient, method::String, request_url::String; body = nothing) -> String

Send one signed request and return the body of the response as a `String`. A
`429` is retried with an increasing wait, because Kalshi sends no `Retry-After`
header and the caller cannot know how long to hold off. The request is sent at
most `_MAX_ATTEMPTS` times, with waits of 2, 4, 8, and 16 seconds between the
attempts. Any other status outside 200 to 299 throws a [`KalshiError`](@ref).

A redirect is not followed, and is thrown as a [`KalshiError`](@ref) with its
`3xx` status. HTTP.jl would otherwise send the request again to the address the
redirect names, with the access key and the signature in its headers, and the
exchange never redirects an API call.

Mutates `client` through [`_build_headers!`](@ref), which caches the key
algorithm, so the name ends in `!`.

### Throws
- `ArgumentError`: when the URL is malformed, or the exchange cannot be reached.
- `KalshiError`: when the status is not a success.
- `InterruptException`: when the request is interrupted, e.g. by `Ctrl-C`.
"""
function _http_call!(client::KalshiClient, method::String, request_url::String;
    body = nothing)::String

    # the URL must name its scheme. Without one, HTTP.jl fails with an error
    # that does not say what is wrong -
    if (startswith(request_url, "https://") == false && startswith(request_url, "http://") == false)
        throw(ArgumentError("the url is not properly formatted: it must start with http:// or https://"));
    end

    # a request body is sent as JSON text -
    payload = UInt8[];
    extra_headers = Pair{String,String}[];
    if (isnothing(body) == false)
        push!(extra_headers, "Content-Type" => "application/json");
        payload = Vector{UInt8}(JSON.json(body));
    end

    # send the request. We handle the status on our own, so HTTP.jl does NOT throw
    # for it, does NOT retry, and does NOT follow a redirect. Each attempt is
    # signed again, because a retry a few seconds later carries a timestamp the
    # exchange would otherwise reject -
    response = nothing;
    for attempt ∈ 1:_MAX_ATTEMPTS

        request_headers = vcat(_build_headers!(client, method, request_url), extra_headers);

        try
            response = HTTP.request(method, request_url, request_headers, payload;
                status_exception = false, retry = false, redirect = false);
        catch exception

            # an interrupt is the user stopping the call, not a network failure.
            # HTTP.jl wraps the interrupt in its own error, so look inside -
            cause = _root_cause(exception);
            if (isa(cause, InterruptException) == true)
                throw(cause);
            end

            # the error of HTTP.jl can quote the headers, which hold the signature
            # of the request, so we throw our own error in its place and keep
            # only the name of the type of the original -
            throw(ArgumentError("HTTP $(method) call failed: we could not reach the exchange " *
                "($(nameof(typeof(cause)))). Check the base URL of the client and " *
                "your network connection."));
        end

        # a 429 means we are over the rate limit: wait, and try again -
        if (response.status == 429 && attempt < _MAX_ATTEMPTS)
            wait_seconds = _INITIAL_BACKOFF * 2.0^(attempt - 1);
            @warn "Rate limited (429), retrying in $(wait_seconds)s (attempt $(attempt)/$(_MAX_ATTEMPTS))";
            sleep(wait_seconds);
            continue;
        end

        break;
    end

    response_string = String(response.body);

    # a status from 200 to 299 is a successful call -
    if (200 <= response.status < 300)
        return response_string;
    end

    # otherwise read Kalshi's own code and message out of the body, when it has them.
    # Kalshi writes an error as {"error": {"code": "...", "message": "..."}} -
    error_code = nothing;
    error_message = response_string;
    try
        parsed = JSON.parse(response_string);
        if (isa(parsed, Dict) == true)

            details = get(parsed, "error", parsed);
            if (isa(details, Dict) == true)
                if (haskey(details, "code") == true)
                    error_code = string(details["code"]);
                end
                if (haskey(details, "message") == true)
                    error_message = string(details["message"]);
                end
            end
        end
    catch
        # the body is not JSON, so the message stays the raw body -
    end

    throw(KalshiError(response.status, error_code, error_message, response_string));
end

"""
    _next_cursor(body::String) -> Union{Nothing,String}

Read the `cursor` key of a page. Returns `nothing` when the key is absent, null,
or empty, which is how Kalshi marks the last page.
"""
function _next_cursor(body::String)::Union{Nothing,String}

    parsed = nothing;
    try
        parsed = JSON.parse(body);
    catch
        return nothing;
    end

    if (isa(parsed, Dict) == false)
        return nothing;
    end

    # the cursor is under "cursor". One endpoint, the incentive programs, sends
    # it under "next_cursor" -
    token = get(parsed, "cursor", nothing);
    if (isnothing(token) == true)
        token = get(parsed, "next_cursor", nothing);
    end
    if (isnothing(token) == true || isa(token, String) == false || isempty(token) == true)
        return nothing;
    end

    return token;
end

"""
    _url_with_cursor(client::KalshiClient, model::AbstractKalshiEndpointModel, token::String) -> String

The URL of the next page. A paginated model has a `cursor` field, so we copy the
model, set the cursor on the copy, and build the URL from that. Copying rather
than setting the field means the caller's model comes back unchanged from a
download of fifty pages.
"""
function _url_with_cursor(client::KalshiClient, model::AbstractKalshiEndpointModel,
    token::String)::String

    next_model = deepcopy(model);
    next_model.cursor = token;

    return url(client, next_model);
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    api(client::KalshiClient, model::AbstractKalshiEndpointModel;
        handler::Function = _default_handler, max_pages::Union{Nothing,Int} = nothing)

Send the request that `model` describes, and process the response with a handler.

A paginated endpoint is called once for each page and the handler results are
merged in page order, so a download of the whole trade tape of a market is one
call rather than a loop. A model whose HTTP method is not `GET` sends one
request, with the JSON body of the model, and is never paginated.

### Arguments
- `client::KalshiClient`: the client that holds the credentials and the host. See [`load_client`](@ref).
- `model::AbstractKalshiEndpointModel`: the endpoint model that describes the request.
- `handler::Function`: the function that receives the type of the model and the body of one page as a `String`. The default returns a `DataFrame`; see [Response handlers](@ref). The results of several pages are merged, which `api` can do for a `DataFrame`, a `Dict`, or a `Vector`. A handler that returns anything else, such as the body itself, works on an endpoint that is not paginated, and on a paginated endpoint with `max_pages = 1`.
- `max_pages::Union{Nothing,Int}`: the number of pages after which a paginated request stops. The default, `nothing`, follows every page.

### Returns
- The result of the handler. A paginated endpoint returns the merged result of all pages.
- A `DataFrame` result that `max_pages` stopped carries the cursor of the next page in its metadata under `"next_cursor"`, which you read with `metadata(table, "next_cursor", nothing)` and pass back as the `cursor` field of the model to resume.
- A merged `Dict` result holds, under `"cursor"`, the cursor of the next page when `max_pages` stopped the download, and an empty string when every page was read.

### Throws
- `KalshiError`: when the response status is not in the range 200 to 299.
- `ArgumentError`: when `max_pages` is less than `1`, when the exchange cannot be reached, when the URL is malformed, or when a second page is needed and the handler returned a result that cannot be merged. The check of `max_pages` sends no request.
- `ErrorException`: when `openssl`, which signs the request, is not on the PATH, or when the exchange returns a cursor it has already returned, which would otherwise repeat the same pages without end.

### Example
```julia
client = load_client();

# one call, every page
tape = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",
    limit = 1000)));

# the first two pages, and the cursor to resume from
using DataFrames
head = api(client, build(MyKalshiGetTradesEndpointModel, (limit = 1000,)); max_pages = 2);
next_cursor = metadata(head, "next_cursor", nothing);
```
"""
function api(client::KalshiClient, model::AbstractKalshiEndpointModel;
    handler::Function = _default_handler, max_pages::Union{Nothing,Int} = nothing)

    # check the page cap before we send anything -
    if (isnothing(max_pages) == false && max_pages < 1)
        throw(ArgumentError("max_pages must be at least 1, got $(max_pages)"));
    end

    # the URL of the first page -
    first_url = url(client, model);
    request_url = first_url;
    method = _http_method(model);

    # a write model sends one request with its own method and body -
    if (method != "GET")
        body = _http_call!(client, method, first_url; body = _request_body(model));
        return handler(typeof(model), body);
    end

    # get a page, process it, and follow the cursor until there are no more pages -
    pages = Any[];
    remaining_cursor = nothing;

    # every cursor followed so far, to catch a cursor that comes back. A
    # download that resumes from a cursor has followed that cursor already -
    seen_cursors = Set{String}();
    if (_is_paginated(model) == true && isnothing(model.cursor) == false)
        push!(seen_cursors, model.cursor);
    end

    while (true)

        body = _http_call!(client, "GET", request_url);
        push!(pages, handler(typeof(model), body));

        # only a paginated endpoint has a next page -
        if (_is_paginated(model) == false)
            break;
        end

        token = _next_cursor(body);
        if (isnothing(token) == true)
            break;
        end

        # a cursor we have already followed leads to pages we have already
        # read, and following it again would never end. This check comes before
        # the page cap, so that a repeated cursor is never handed back to the
        # caller as the place to resume from -
        if (in(token, seen_cursors) == true)
            throw(ErrorException("the exchange returned the cursor \"$(token)\" twice " *
                "for $(typeof(model)), after $(length(pages)) pages. The download was " *
                "stopped, because following that cursor again would repeat the same pages."));
        end
        push!(seen_cursors, token);

        # stop at the page cap, and remember where we stopped -
        if (isnothing(max_pages) == false && length(pages) >= max_pages)
            remaining_cursor = token;
            break;
        end

        # another page is coming, so the results will be merged. Refuse a result
        # that cannot be merged now, before the rest of the pages are downloaded -
        if (_is_mergeable(pages[1]) == false)
            throw(ArgumentError("the handler returned a $(typeof(pages[1])), and api can " *
                "merge the pages of a DataFrame, a Dict, or a Vector only. Pass " *
                "max_pages = 1 and follow the cursor yourself, or return one of those three."));
        end

        request_url = _url_with_cursor(client, model, token);
    end

    # one page is the result. Several pages are merged once, in page order, so a
    # long download is not copied again for every page -
    result = pages[1];
    if (length(pages) > 1)
        result = _merge_pages(pages[1], pages);
    end

    # a table that the page cap stopped carries the cursor of the next page -
    if (isnothing(remaining_cursor) == false && isa(result, DataFrame) == true)
        metadata!(result, "next_cursor", remaining_cursor; style = :note);
    end

    # merged dictionaries hold whichever cursor the last page that had one
    # carried, and the last page of a download often carries none. Set the
    # cursor to what is true of the whole download: the next page when the page
    # cap stopped us, and empty when every page was read -
    if (length(pages) > 1 && isa(result, Dict) == true && haskey(result, "cursor") == true)
        result["cursor"] = "";
        if (isnothing(remaining_cursor) == false)
            result["cursor"] = remaining_cursor;
        end
    end

    return result;
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
