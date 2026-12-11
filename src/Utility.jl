# =============================================================================
# KalshiSDK | the client loader, the page merge, and the shared parsers
# =============================================================================
# load_client reads a TOML file and builds the client. The rest of this file is
# the machinery the handlers and the stream share: merging the pages of a
# paginated download, and reading one field out of a response.
# =============================================================================
# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
"""
    _derive_stream_url(base_url::AbstractString) -> String

The websocket host that goes with a REST host. Kalshi serves the stream from the
same name with `-ws` added to the first label, over `wss`, so
`https://external-api.demo.kalshi.co` streams from
`wss://external-api-ws.demo.kalshi.co`. A host that does not match that shape,
such as a mock server, comes back with only its scheme changed.

Any scheme is stripped, not just `http`/`https`, so a base URL that already
names a websocket host is returned unchanged rather than given a second scheme.
This function is idempotent: running it on its own output is a no-op.
"""
function _derive_stream_url(base_url::AbstractString)::String

    # the scheme becomes wss. strip whatever scheme is there, including wss
    # itself, or a base_url that already streams gets a second one -
    host = replace(String(base_url), r"^[A-Za-z][A-Za-z0-9+.\-]*://" => "");
    host = rstrip(host, '/');

    # external-api.<rest> becomes external-api-ws.<rest> -
    if (startswith(host, "external-api-ws.") == true)
        return "wss://" * host;
    end
    if (startswith(host, "external-api.") == true)
        return "wss://" * replace(host, "external-api." => "external-api-ws."; count = 1);
    end

    return "wss://" * host;
end

"""
    _redact_credentials(text::AbstractString) -> String

Replace the value of every Kalshi credential found in `text` with a
placeholder, leaving everything else alone. Three spellings are covered: the
header form `KALSHI-ACCESS-KEY: ...`, the pair form a header list prints as
`"KALSHI-ACCESS-KEY" => "..."`, and the configuration form `key_id = "..."`.

This exists for one reason: a failed websocket or HTTP request raises an
`HTTP.RequestError` whose rendering **includes the full request, headers and
all**. Logging such an exception writes `KALSHI-ACCESS-KEY` and
`KALSHI-ACCESS-SIGNATURE` into the log. A recorder meant to run unattended for
months disconnects and reconnects routinely, so that would fill a log file with
credentials — and log files get shipped, shared, and pasted into bug reports.

[`hidesignature`](@ref) does the same job for headers you hold as a list; this
one works on text that has already been rendered, which is the only form
available inside an exception handler.
"""
function _redact_credentials(text::AbstractString)::String

    # the header form, which is what an HTTP.RequestError renders -
    redacted = replace(String(text),
        r"(KALSHI-ACCESS-KEY:)[^\r\n]*" => s"\1 <key>");
    redacted = replace(redacted,
        r"(KALSHI-ACCESS-SIGNATURE:)[^\r\n]*" => s"\1 <signature>");

    # the pair form, which is how a header list prints: "KALSHI-ACCESS-KEY" => "..." -
    redacted = replace(redacted,
        r"(\"KALSHI-ACCESS-KEY\"\s*=>\s*)\"[^\"]*\"" => s"\1\"<key>\"");
    redacted = replace(redacted,
        r"(\"KALSHI-ACCESS-SIGNATURE\"\s*=>\s*)\"[^\"]*\"" => s"\1\"<signature>\"");

    # the configuration form. A malformed Configuration.toml, a logged settings
    # dict, or a quoted TOML line carries the key under its field name rather
    # than under a header name, so the patterns above do not see it -
    redacted = replace(redacted,
        r"(key_id\s*=\s*)\"[^\"]*\"" => s"\1\"<key>\"");
    redacted = replace(redacted,
        r"(\"key_id\"\s*=>\s*)\"[^\"]*\"" => s"\1\"<key>\"");

    return redacted;
end

"""
    _read_configuration(path::AbstractString, section::AbstractString) -> Dict{String,Any}

Read one section of a TOML configuration file. The messages never quote the
file, because the reader of a malformed TOML file quotes the line it could not
read, and that line may hold a credential.

### Throws
- `ArgumentError`: when the file is absent, unreadable, or has no such section.
"""
function _read_configuration(path::AbstractString, section::AbstractString)::Dict{String,Any}

    if (isfile(path) == false)
        throw(ArgumentError("credentials file not found: $(path). Copy " *
            "conf/Configuration-template.toml to conf/Configuration.toml, and fill in " *
            "your Kalshi key id and the path to your private key."));
    end

    configuration = nothing;
    try
        configuration = TOML.parsefile(path);
    catch
        throw(ArgumentError("We cannot read $(path). Check that each value is between the " *
            "quotes on its line, and compare the file with conf/Configuration-template.toml."));
    end

    credentials = get(configuration, section, nothing);
    if (isnothing(credentials) == true)
        throw(ArgumentError("missing [$(section)] table in $(path) " *
            "(available tables: $(collect(keys(configuration))))"));
    end

    return credentials;
end

"""
    _configuration_entry(credentials::Dict{String,Any}, key::String, path::AbstractString) -> String

Read one text entry out of a configuration section.

### Throws
- `ArgumentError`: when the entry is absent or is not text.
"""
function _configuration_entry(credentials::Dict{String,Any}, key::String,
    path::AbstractString)::String

    if (haskey(credentials, key) == false)
        throw(ArgumentError("the credentials table in $(path) has no $(key) entry. " *
            "Compare the file with conf/Configuration-template.toml."));
    end

    value = credentials[key];
    if (isa(value, String) == false)
        throw(ArgumentError("the $(key) entry in $(path) is not text. Put the value " *
            "between the quotes on its line."));
    end

    return value;
end

# --- the page merge: combine the handler results of every page at once, in page
# order. The type of the first page selects the method ---

"""
    _root_cause(exception) -> Any

The error that was thrown first, found by looking inside the wrappers of
HTTP.jl.

HTTP.jl does not hand back the error that ended a request. It wraps the error
in an `HTTP.Exceptions.RequestError`, or in a `ConnectError`, and keeps the
original in a field named `error`. An interrupt, or a [`KalshiError`](@ref)
thrown inside a websocket callback, arrives wrapped this way, so a test of the
type of the outer error never finds either one.
"""
function _root_cause(exception)

    cause = exception;
    while (hasproperty(cause, :error) == true && isa(cause.error, Exception) == true)
        cause = cause.error;
    end

    return cause;
end

"""
    _is_mergeable(page) -> Bool

Whether the handler result of one page is of a type that
[`_merge_pages`](@ref) has a method for: a `DataFrame`, a `Dict`, or a `Vector`.
[`api`](@ref) asks before it downloads a second page.
"""
function _is_mergeable(page)::Bool

    return isa(page, DataFrame) == true || isa(page, Dict) == true || isa(page, Vector) == true;
end

"""
    _merge_pages(first_page::DataFrame, pages::Vector{Any}) -> DataFrame

Stack the tables of every page in one `vcat`, taking the union of the columns so
that a page which carried an extra field does not lose it.
"""
function _merge_pages(first_page::DataFrame, pages::Vector{Any})::DataFrame

    frames = DataFrame[];
    for page ∈ pages
        push!(frames, page);
    end

    return reduce(vcat, frames; cols = :union);
end

"""
    _merge_pages(first_page::Dict, pages::Vector{Any}) -> Dict

Merge the dictionaries of every page. A key whose value is a vector has the
vectors appended in page order; any other key is overwritten by the later page.
[`api`](@ref) sets the `cursor` key of the merged result afterwards, because the
last page of a download often carries no cursor to overwrite the earlier one.
"""
function _merge_pages(first_page::Dict, pages::Vector{Any})::Dict

    merged = Dict{String,Any}();
    for page ∈ pages

        if (isa(page, Dict) == false)
            continue;
        end

        for (key, value) ∈ page

            if (isa(value, AbstractArray) == true && haskey(merged, key) == true &&
                isa(merged[key], AbstractArray) == true)
                merged[key] = vcat(merged[key], value);
            else
                merged[key] = value;
            end
        end
    end

    return merged;
end

"""
    _merge_pages(first_page::Vector, pages::Vector{Any}) -> Vector

Concatenate the vectors of every page, in page order.
"""
function _merge_pages(first_page::Vector, pages::Vector{Any})::Vector

    merged = Any[];
    for page ∈ pages
        append!(merged, page);
    end

    return merged;
end

# --- the shared parsers: one field out of a response, in the type we want ---

"""
    _field(record::Dict, key::String, default = missing)

Return `record[key]`, or `default` when the key is absent or holds JSON `null`.

Reading through this rather than through `record["key"]` is deliberate. A
response that gains or loses a field should put `missing` in one column, not
stop a recorder that has been running unattended for a month.
"""
function _field(record::Dict, key::String, default = missing)

    if (haskey(record, key) == false)
        return default;
    end

    value = record[key];
    if (isnothing(value) == true)
        return default;
    end

    return value;
end

"""
    _as_string(value) -> Union{Missing,String}

Convert a value read from a response to a `String`, passing `missing` through.
"""
function _as_string(value)::Union{Missing,String}

    if (ismissing(value) == true)
        return missing;
    end

    return string(value);
end

"""
    _as_float(value) -> Union{Missing,Float64}

Convert a value read from a response to a `Float64`. Kalshi sends a number
either as a JSON number or as a decimal string, so both are handled. Text that
is not a number becomes `missing` rather than an error.
"""
function _as_float(value)::Union{Missing,Float64}

    if (ismissing(value) == true)
        return missing;
    end

    if (isa(value, Number) == true)
        return Float64(value);
    end

    if (isa(value, String) == true)
        # tryparse returns nothing for text that is not a number -
        parsed = tryparse(Float64, value);
        if (isnothing(parsed) == true)
            return missing;
        end

        return parsed;
    end

    return missing;
end

"""
    _as_int(value) -> Union{Missing,Int64}

Convert a value read from a response to an `Int64`, from a JSON number or from a
decimal string.
"""
function _as_int(value)::Union{Missing,Int64}

    number = _as_float(value);
    if (ismissing(number) == true)
        return missing;
    end

    return round(Int64, number);
end

"""
    _as_bool(value) -> Union{Missing,Bool}

Return a `Bool` read from a response, and `missing` for anything else.
"""
function _as_bool(value)::Union{Missing,Bool}

    if (isa(value, Bool) == true)
        return value;
    end

    return missing;
end

"""
    _as_datetime(value) -> Union{Missing,DateTime}

Convert an RFC 3339 timestamp, e.g. `"2026-01-02T15:04:05.618388Z"`, to a
`DateTime` in UTC.

Three things about the conversion are worth knowing:

- **The fraction of a second is kept to the millisecond.** The exchange writes microseconds, and a `DateTime` holds milliseconds, so `.618388` becomes 618 milliseconds. The digits after the third are dropped, not rounded, so a timestamp never moves forward in time.
- **A zone offset is applied.** The timestamp `15:04:05+02:00` is `13:04:05` in UTC. The exchange writes `Z`, which is UTC already.
- **A value that does not parse becomes `missing`.** One unreadable timestamp costs one cell of a table, not the page that held it.

### Arguments
- `value`: the value read from a response: a `String`, or `missing`.

### Returns
- `Union{Missing,DateTime}`: the moment in UTC, or `missing` when `value` is `missing`, empty, or not a timestamp.
"""
function _as_datetime(value)::Union{Missing,DateTime}

    text = _as_string(value);
    if (ismissing(text) == true || isempty(text) == true)
        return missing;
    end

    # split the text into the clock reading, the fraction of a second, and the
    # zone. The fraction and the zone are both optional -
    pattern = r"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:?\d{2})?$";
    pieces = match(pattern, text);

    # not that shape? Then let Dates try the text as it stands, which is how a
    # bare date such as "2026-01-02" is read -
    if (isnothing(pieces) == true)

        moment = tryparse(DateTime, text);
        if (isnothing(moment) == true)
            return missing;
        end

        return moment;
    end

    clock_text = pieces.captures[1];
    fraction_digits = pieces.captures[2];
    zone_text = pieces.captures[3];

    moment = tryparse(DateTime, clock_text);
    if (isnothing(moment) == true)
        return missing;
    end

    # the first three digits of the fraction are the milliseconds. We read the
    # digits as text, not as a float, so ".999" is 999 and never 998 -
    if (isnothing(fraction_digits) == false)
        millisecond_digits = rpad(first(fraction_digits, 3), 3, '0');
        moment = moment + Millisecond(parse(Int64, millisecond_digits));
    end

    # an offset such as "+02:00" says the clock reading is two hours ahead of
    # UTC, so we subtract the offset to get UTC. "Z" is UTC and needs nothing -
    if (isnothing(zone_text) == false && zone_text != "Z")

        offset_digits = replace(zone_text[2:end], ":" => "");
        offset_minutes = parse(Int64, offset_digits[1:2]) * 60 + parse(Int64, offset_digits[3:4]);
        if (zone_text[1] == '-')
            offset_minutes = -offset_minutes;
        end

        moment = moment - Minute(offset_minutes);
    end

    return moment;
end

"""
    _dollars_from(record::Dict, cents_key::String, dollars_key::String) -> Union{Missing,Float64}

Return a price in dollars. Kalshi reports a price either under `dollars_key` as
a decimal string of dollars, e.g. `"0.5600"`, or under `cents_key` as an integer
number of cents, e.g. `56`. The dollars field wins when both are present, since
it is the newer and the more precise of the two.

Every price column in this package goes through this, so a column means one
thing no matter which endpoint it came from.
"""
function _dollars_from(record::Dict, cents_key::String,
    dollars_key::String)::Union{Missing,Float64}

    dollars = _as_float(_field(record, dollars_key));
    if (ismissing(dollars) == false)
        return dollars;
    end

    # a contract at 56 cents is 0.56 dollars -
    cents = _as_float(_field(record, cents_key));
    if (ismissing(cents) == false)
        return cents / 100.0;
    end

    return missing;
end

"""
    _count_from(record::Dict, count_key::String, fixed_point_key::String) -> Union{Missing,Float64}

Return a number of contracts. Kalshi reports a size either as an integer under
`count_key` or as a decimal string under `fixed_point_key`, which allows
fractional contracts.
"""
function _count_from(record::Dict, count_key::String,
    fixed_point_key::String)::Union{Missing,Float64}

    fixed_point = _as_float(_field(record, fixed_point_key));
    if (ismissing(fixed_point) == false)
        return fixed_point;
    end

    return _as_float(_field(record, count_key));
end

"""
    _records(payload::Dict, key::String) -> Array{Any,1}

The array of records that `payload[key]` holds. An absent or empty collection
gives an empty array, because a page past the end of a cursor is an ordinary
result and not an error.
"""
function _records(payload::Dict, key::String)::Array{Any,1}

    records = _field(payload, key, nothing);
    if (isnothing(records) == true || ismissing(records) == true)
        return Array{Any,1}();
    end

    if (isa(records, AbstractArray) == false)
        return Array{Any,1}();
    end

    return collect(records);
end

"""
    _nested(record::Dict, key::String) -> Dict

The nested object at `record[key]`, or an empty dictionary. A candlestick record
nests its prices one level down, under `record["price"]`.
"""
function _nested(record::Dict, key::String)::Dict

    value = _field(record, key, nothing);
    if (isa(value, Dict) == true)
        return value;
    end

    return Dict{String,Any}();
end

"""
    _scalarize(value)

Render a value so that it can sit in a `DataFrame` cell. A nested object or
array is kept as its JSON text, so the generic handler discards nothing.
"""
function _scalarize(value)

    if (isa(value, Dict) == true || isa(value, AbstractArray) == true)
        return JSON.json(value);
    end

    if (isnothing(value) == true)
        return missing;
    end

    return value;
end

"""
    _unwrap_single_object(payload::Dict) -> Dict

The one nested object of a single object response. Kalshi wraps these, e.g.
`{"market": {...}}`, so this returns the inner object when there is exactly one
key and it holds an object, and the payload itself otherwise.
"""
function _unwrap_single_object(payload::Dict)::Dict

    keys_of_payload = collect(keys(payload));
    if (length(keys_of_payload) == 1)

        candidate = payload[first(keys_of_payload)];
        if (isa(candidate, Dict) == true)
            return candidate;
        end
    end

    return payload;
end

# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    load_client(path::AbstractString = joinpath("conf", "Configuration.toml");
        section::AbstractString = "Credentials",
        stream_url::Union{AbstractString,Nothing} = nothing) -> KalshiClient

Read the credentials from a TOML file and build a [`KalshiClient`](@ref).

The file must hold a table named `section` with the entries `base_url`,
`key_id`, and `private_key_path`. The private key itself is never in this file:
the file names the path to it, and the key stays outside the repository.

Use `section` to select one account when the file holds several, e.g. one for
the demo exchange and one for production:

```toml
[demo]
base_url = "https://external-api.demo.kalshi.co"
key_id = "..."
private_key_path = "~/.kalshi/demo_private_key.pem"

[production]
base_url = "https://external-api.kalshi.com"
key_id = "..."
private_key_path = "~/.kalshi/production_private_key.pem"
```

```julia
client = load_client("conf/Configuration.toml"; section = "demo")
```

### Arguments
- `path::AbstractString`: the path to the TOML credentials file. The default is `conf/Configuration.toml`.
- `section::AbstractString`: the name of the table that holds the credentials. The default is `"Credentials"`.
- `stream_url::Union{AbstractString,Nothing}`: the websocket host. `nothing` takes the `stream_url` entry of the file when it has one, and otherwise derives it from `base_url`. Set this only if Kalshi moves the endpoint.

### Returns
- `KalshiClient`: the client that holds the hosts and the credentials.

### Throws
- `ArgumentError`: when the file is absent or unreadable, when it has no table named `section`, when an entry is absent, or when the private key named by `private_key_path` is not there.

### Example
```julia
using KalshiSDK

client = load_client();
status = api(client, build(MyKalshiGetExchangeStatusEndpointModel));
```
"""
function load_client(path::AbstractString = joinpath("conf", "Configuration.toml");
    section::AbstractString = "Credentials",
    stream_url::Union{AbstractString,Nothing} = nothing)::KalshiClient

    credentials = _read_configuration(path, section);

    base_url = rstrip(_configuration_entry(credentials, "base_url", path), '/');
    key_id = _configuration_entry(credentials, "key_id", path);

    # a path that starts with ~ means the home directory, and TOML does not expand it -
    private_key_path = expanduser(_configuration_entry(credentials, "private_key_path", path));

    # the mistake worth catching early: without the key, every call fails at the signature -
    if (isfile(private_key_path) == false)
        throw(ArgumentError("the private_key_path entry in $(path) points at " *
            "$(private_key_path), and there is no file there. Check the path, and keep the " *
            "key outside the repository."));
    end

    # the websocket host: the argument, then the file, then derived from base_url -
    stream = "";
    if (isnothing(stream_url) == false)
        stream = rstrip(String(stream_url), '/');
    elseif (haskey(credentials, "stream_url") == true)
        stream = rstrip(_configuration_entry(credentials, "stream_url", path), '/');
    else
        stream = _derive_stream_url(base_url);
    end

    # the key algorithm is worked out on the first signature and cached on the client -
    keytype = :detect;
    if (haskey(credentials, "keytype") == true)
        keytype = Symbol(_configuration_entry(credentials, "keytype", path));
    end

    return KalshiClient(String(base_url), String(stream), key_id, private_key_path, keytype);
end

"""
    hidesignature(request_headers) -> Vector{Pair{String,String}}

Return a copy of the request headers that shows the text `<signature>` in place
of the signature. Use the copy to print or share the headers.

A Kalshi URL holds nothing secret, so a URL is safe to print. The headers are
the part to be careful with: `KALSHI-ACCESS-SIGNATURE` is what proves the
request came from the holder of your private key.

### Arguments
- `request_headers`: the headers of a request, as pairs.

### Returns
- `Vector{Pair{String,String}}`: a copy with the signature replaced.
"""
function hidesignature(request_headers)::Vector{Pair{String,String}}

    hidden = Pair{String,String}[];
    for (key, value) ∈ request_headers

        if (key == "KALSHI-ACCESS-SIGNATURE")
            push!(hidden, key => "<signature>");
        else
            push!(hidden, key => value);
        end
    end

    return hidden;
end

# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
