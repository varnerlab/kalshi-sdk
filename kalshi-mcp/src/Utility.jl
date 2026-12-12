# =============================================================================
# Kalshi MCP server: the credentials, the hidden values, and the files
# =============================================================================
# The functions that read the credentials file and build the configuration of
# the server, hide the Kalshi key id and the path of the private key in a text,
# make the identifier of an order or a transfer, and write a table to a CSV
# file.
# =============================================================================

# the two hosts of Kalshi. The server signs each request with the private key, so it sends requests to these
# two hosts and to no other -
const KALSHI_HOSTS = [KalshiSDK.KALSHI_DEMO_BASE_URL, KalshiSDK.KALSHI_PRODUCTION_BASE_URL];

# the text that takes the place of the key id and of the path of the private key in a message -
const KEY_ID_PLACEHOLDER = "<your Kalshi key id>";
const KEY_PATH_PLACEHOLDER = "<the path of your private key>";

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# Which exchange a host is: the demo exchange, where the money is not real, or the production exchange -
function _exchange_label(base_url::String)::String

    if (base_url == KalshiSDK.KALSHI_DEMO_BASE_URL)
        return "demo";
    elseif (base_url == KalshiSDK.KALSHI_PRODUCTION_BASE_URL)
        return "production";
    end
    return "other";
end

# The values of a credentials file that never go into a message: the key id and the path of the private key, as
# the file writes the path and with ~ replaced by the home folder. We read them from the file itself, so that
# they are known even when load_client(...) refuses the file. A file that cannot be read has no values to hide -
function _hidden_values(path::String, section::String)::Array{Pair{String,String},1}

    hidden = Array{Pair{String,String},1}();

    # read the file. A file that is not valid TOML gives no table -
    parsed = TOML.tryparsefile(path);
    if (isa(parsed, AbstractDict) == false || haskey(parsed, section) == false)
        return hidden;
    end
    credentials = parsed[section];
    if (isa(credentials, AbstractDict) == false)
        return hidden;
    end

    # the key id -
    key_id = get(credentials, "key_id", "");
    if (isa(key_id, AbstractString) == true && isempty(key_id) == false)
        push!(hidden, String(key_id) => KEY_ID_PLACEHOLDER);
    end

    # the path of the private key, in both of its forms -
    key_path = get(credentials, "private_key_path", "");
    if (isa(key_path, AbstractString) == true && isempty(key_path) == false)
        push!(hidden, expanduser(String(key_path)) => KEY_PATH_PLACEHOLDER);
        push!(hidden, String(key_path) => KEY_PATH_PLACEHOLDER);
    end
    return hidden;
end

# Reduce the name of a file to letters, digits, the hyphen, and the underscore. Any other character becomes an
# underscore, so the name cannot point to another folder -
function _safe_file_name(name::String)::String

    safe = replace(name, r"[^A-Za-z0-9_-]" => "_");
    if (isempty(safe) == true)
        safe = "file";
    end
    return safe;
end

# The path of a new file in a folder: the name, the time now, and the extension, e.g., getmarkets-20261211-153000.csv.
# The folder is made when it is absent. A path that is taken gets a number added, so a file is never overwritten -
function _new_file_path(folder::String, name::String, extension::String)::String

    # the folder itself must not be a link to another place -
    if (islink(folder) == true)
        throw(ArgumentError("the folder $(folder) is a link to another folder. Name a real folder."));
    end
    mkpath(folder);

    # the first free path -
    stamp = Dates.format(Dates.now(), "yyyymmdd-HHMMSS");
    base = "$(_safe_file_name(name))-$(stamp)";
    path = joinpath(folder, "$(base).$(extension)");
    counter = 1;
    while (ispath(path) == true || islink(path) == true)
        counter = counter + 1;
        path = joinpath(folder, "$(base)-$(counter).$(extension)");
    end
    return path;
end

# One value of a table as a CSV field. A missing value is an empty field. A field that holds a comma, a double
# quote, or a line break goes inside double quotes, with each double quote written twice -
function _csv_field(value)::String

    if (ismissing(value) == true || isnothing(value) == true)
        return "";
    end
    text = string(value);
    if (occursin(',', text) == true || occursin('"', text) == true || occursin('\n', text) == true ||
        occursin('\r', text) == true)
        return "\"" * replace(text, "\"" => "\"\"") * "\"";
    end
    return text;
end

# Write a table to a CSV file: one line of column names, and one line for each row -
function _write_csv(path::String, df::DataFrames.DataFrame)::Nothing

    columns = names(df);
    file = open(path, "w");
    try
        # the line of column names -
        fields = Array{String,1}();
        for column ∈ columns
            push!(fields, _csv_field(column));
        end
        println(file, join(fields, ","));

        # one line for each row -
        for i ∈ 1:DataFrames.nrow(df)
            fields = Array{String,1}();
            for column ∈ columns
                push!(fields, _csv_field(df[i, column]));
            end
            println(file, join(fields, ","));
        end
    finally
        close(file);
    end
    return nothing;
end

# A new identifier for an order or a transfer, a version 4 UUID as text, e.g.,
# 3f2b8c1e-9d4a-4e7b-a1c2-5d6e7f8091a2. The tool makes the identifier before it sends the request, so that the
# same request sent twice is one order or one transfer at the exchange. A version 4 UUID is 128 random bits, of
# which six are fixed: four bits hold the version, 4, and two bits hold the variant of the UUID standard -
function _new_identifier()::String

    bits = rand(UInt128);

    # the version: the first four bits of the third group of the text become 0100 -
    version_mask = UInt128(0xf000) << 64;
    bits = (bits & ~version_mask) | (UInt128(0x4000) << 64);

    # the variant: the first two bits of the fourth group of the text become 10 -
    variant_mask = UInt128(0xc000) << 48;
    bits = (bits & ~variant_mask) | (UInt128(0x8000) << 48);

    return string(Base.UUID(bits));
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    configuration_path(root::String) -> String

The path of the credentials file that the server reads: the value of the environment variable
`KALSHI_CONFIGURATION` when it is set, and `conf/Configuration.toml` in the repository otherwise. To use
another account, e.g., a production account, set `KALSHI_CONFIGURATION` to the path of its credentials file.

### Arguments
- `root::String`: the `kalshi-mcp/` folder. The repository is the folder that holds it.

### Returns
- `String`: the absolute path of the credentials file.
"""
function configuration_path(root::String)::String

    path = get(ENV, "KALSHI_CONFIGURATION", "");
    if (isempty(path) == true)
        path = joinpath(dirname(root), "conf", "Configuration.toml");
    end
    return abspath(expanduser(path));
end

"""
    server_configuration(client::KalshiSDK.KalshiClient) -> Dict{String,Any}

Build the configuration of the server from a Kalshi client. The server passes the configuration to each tool.

### Arguments
- `client::KalshiSDK.KalshiClient`: the client that holds the host and the credentials.

### Returns
- `Dict{String,Any}`: the configuration, with the keys
    - `"client"`: the client,
    - `"host"`: the host of the client,
    - `"exchange"`: `"demo"`, `"production"`, or `"other"`,
    - `"hidden"`: the key id and the path of the private key, each paired with the text that takes its place in a message,
    - `"readback_wait"`: the seconds between two reads of an order that follow a request for that order, `0.5`,
    - `"downloads"`: the folder of the CSV files, `KALSHI_MCP_DOWNLOADS` when it is set, and `kalshi-mcp/downloads` otherwise,
    - `"keys"`: the folder where a newly generated private key is saved, `KALSHI_MCP_KEYS` when it is set, and `~/.kalshi` otherwise.
"""
function server_configuration(client::KalshiSDK.KalshiClient)::Dict{String,Any}

    configuration = Dict{String,Any}();
    configuration["client"] = client;
    configuration["host"] = client.base_url;
    configuration["exchange"] = _exchange_label(client.base_url);

    # the values that never go into a message -
    hidden = Array{Pair{String,String},1}();
    push!(hidden, client.private_key_path => KEY_PATH_PLACEHOLDER);
    push!(hidden, client.key_id => KEY_ID_PLACEHOLDER);
    configuration["hidden"] = hidden;

    # the wait between the reads of an order that follow a cancel, in seconds -
    configuration["readback_wait"] = 0.5;

    # the folders that the server writes to. The path of this file gives the kalshi-mcp/ folder, so the folders do
    # not depend on the working directory of the host -
    root = dirname(@__DIR__);
    configuration["downloads"] = abspath(expanduser(get(ENV, "KALSHI_MCP_DOWNLOADS", joinpath(root, "downloads"))));
    configuration["keys"] = abspath(expanduser(get(ENV, "KALSHI_MCP_KEYS", joinpath("~", ".kalshi"))));
    return configuration;
end

"""
    load_server_configuration(path::String; section::String = "Credentials",
        hosts::Array{String,1} = KALSHI_HOSTS) -> Dict{String,Any}

Read the credentials file, and build the configuration of the server. The function never throws: when the file
cannot be used, the configuration holds the reason under the key `"setup_error"`, the server still starts, and
each tool reports the reason. The reason never holds the key id or the path of the private key.

### Arguments
- `path::String`: the path of the credentials file, e.g., from `configuration_path(...)`.
- `section::String`: the table of the file to read. The default is `"Credentials"`.
- `hosts::Array{String,1}`: the hosts that the server may send requests to. The default is the demo host and the
  production host of Kalshi. A file whose `base_url` is any other host is refused, because the server signs each
  request with the private key.

### Returns
- `Dict{String,Any}`: the configuration of `server_configuration(...)`, or a dictionary with the keys `"setup_error"`
  and `"hidden"`.
"""
function load_server_configuration(path::String; section::String = "Credentials",
    hosts::Array{String,1} = KALSHI_HOSTS)::Dict{String,Any}

    failed = Dict{String,Any}();
    failed["hidden"] = Array{Pair{String,String},1}();

    # is the file there?
    if (isfile(path) == false)
        failed["setup_error"] = "there is no credentials file at $(path). Copy conf/Configuration-template.toml to " *
            "conf/Configuration.toml and fill it in, or set the environment variable KALSHI_CONFIGURATION to the path " *
            "of your credentials file. Then restart the server.";
        return failed;
    end

    # the values of the file that never go into a message, read before load_client(...) can refuse the file -
    failed["hidden"] = _hidden_values(path, section);

    # read the file with the SDK. The message of a failure can hold the path of the private key, so we hide it -
    client = nothing;
    try
        client = KalshiSDK.load_client(path; section = section);
    catch exception
        reason = hide_credentials(sprint(showerror, exception), failed);
        failed["setup_error"] = "the credentials file $(path) could not be used. Fix the file, and restart the server. " *
            "The reason: $(reason)";
        return failed;
    end

    # the host must be one of the hosts of Kalshi -
    if ((client.base_url in hosts) == false)
        failed["setup_error"] = "the base_url entry of the credentials file $(path) is not a Kalshi host. The server " *
            "sends signed requests to $(join(hosts, " and to ")) only. Fix the base_url entry, and restart the server.";
        return failed;
    end

    return server_configuration(client);
end

"""
    hide_credentials(text::String, configuration::AbstractDict) -> String

Replace the Kalshi key id and the path of the private key in a text with placeholders. The server calls this
function on every text that goes into an MCP message, an error message included.

### Arguments
- `text::String`: the text of a result or of an error.
- `configuration::AbstractDict`: the configuration of the server. Its `"hidden"` entry lists each value to hide,
  paired with its placeholder.

### Returns
- `String`: the text with each hidden value replaced.
"""
function hide_credentials(text::String, configuration::AbstractDict)::String

    hidden = get(configuration, "hidden", Array{Pair{String,String},1}());
    for (value, placeholder) ∈ hidden
        if (isempty(value) == false)
            text = replace(text, value => placeholder);
        end
    end
    return text;
end
# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
