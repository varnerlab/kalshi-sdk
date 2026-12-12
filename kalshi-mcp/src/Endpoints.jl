# =============================================================================
# Kalshi MCP server: the endpoints of the SDK
# =============================================================================
# The server reads the list of the Kalshi endpoints from the SDK when it starts:
# one entry for each endpoint model that the SDK exports. An entry holds the
# name, the HTTP method, the path, and the fields of its endpoint, with the
# description of each field from the docstring of the endpoint model. When an
# endpoint model is added to the SDK, the server offers its endpoint with no
# change to the server.
#
# This file also holds the step from the JSON arguments of a tool call to an
# endpoint model: the server checks the names of the arguments, and the
# build(...) method of the SDK checks their values.
# =============================================================================

# the start and the end of the name of each endpoint model, e.g., MyKalshiGetMarketsEndpointModel. The name of
# the endpoint is the part between the two, e.g., GetMarkets -
const ENDPOINT_NAME_PREFIX = "MyKalshi";
const ENDPOINT_NAME_SUFFIX = "EndpointModel";

# the sentence that the docstring of each optional field ends with. The input schema of a tool says which
# arguments are required, so the description of a field leaves the sentence out -
const OPTIONAL_FIELD_SENTENCE = " Optional; `nothing` leaves it out of the request.";

# the description of the cursor field of an endpoint that returns pages -
const CURSOR_DESCRIPTION = "the page to read: the next_cursor of the previous result. Leave it out for the first page.";

# --- PRIVATE METHODS BELOW HERE ------------------------------------------------------------------------------- #
# The type of a field without its Nothing part: Union{Nothing,Int64} becomes Int64 -
function _field_kind(field_type::Type)::Type

    # a Union of two types holds them in its fields a and b -
    if (isa(field_type, Union) == true)
        if (field_type.a == Nothing)
            return field_type.b;
        end
        return field_type.a;
    end
    return field_type;
end

# The JSON Schema of a field, from its Julia type: the JSON type, and the type of the items of a list -
function _field_schema(kind::Type)::Dict{String,Any}

    schema = Dict{String,Any}();
    if (kind == String)
        schema["type"] = "string";
    elseif (kind == Bool)
        schema["type"] = "boolean";
    elseif (kind == Int64)
        schema["type"] = "integer";
    elseif (kind == Float64)
        schema["type"] = "number";
    elseif (kind == Dict{String,Any})
        schema["type"] = "object";
    elseif (kind == Vector{String})
        schema["type"] = "array";
        schema["items"] = Dict{String,Any}("type" => "string");
    elseif (kind == Vector{Int64})
        schema["type"] = "array";
        schema["items"] = Dict{String,Any}("type" => "integer");
    elseif (kind == Vector{Dict{String,Any}})
        schema["type"] = "array";
        schema["items"] = Dict{String,Any}("type" => "object");
    else
        throw(ArgumentError("the server has no JSON type for a field of the type $(kind)"));
    end
    return schema;
end

# The docstring of an endpoint model, as the text that the module of the model holds for it. From Julia 1.13 on,
# the Docs.doc(...) function returns a docstring only when the REPL package is loaded, and the server does not
# load that package, so the server reads the text from the documentation table of the module -
function _docstring_text(model_type::Type)::String

    table = Base.Docs.meta(parentmodule(model_type));
    binding = Base.Docs.Binding(parentmodule(model_type), nameof(model_type));
    if (haskey(table, binding) == false)
        return "";
    end

    # a name holds one docstring for each signature that was documented. A type has one docstring -
    text = "";
    for (signature, docstring) ∈ table[binding].docs
        text = text * join(docstring.text) * "\n";
    end
    return text;
end

# The lines of a docstring, with each paragraph and each list item on one line. The text of a docstring breaks a
# long paragraph over several lines, and the server reads the path, the summary, and the description of a field
# each from one line -
function _docstring_lines(text::String)::Array{String,1}

    lines = Array{String,1}();
    for piece ∈ split(text, "\n")
        line = String(strip(piece));

        # a blank line, a heading, and a list item each start a new line. So does the text after a blank line
        # or a heading. Any other text continues the line before it -
        starts_new_line = false;
        if (isempty(line) == true || startswith(line, "- ") == true || startswith(line, "#") == true)
            starts_new_line = true;
        elseif (isempty(lines) == true || isempty(lines[end]) == true || startswith(lines[end], "#") == true)
            starts_new_line = true;
        end

        if (starts_new_line == true)
            push!(lines, line);
        else
            lines[end] = lines[end] * " " * line;
        end
    end
    return lines;
end

# The entry of one endpoint model: what the server tells a client about the endpoint, and what the server needs
# to call it. The method and the path come from the first sentence of the docstring of the model, e.g.,
# "Endpoint model for the Kalshi `GET /markets` endpoint.", the summary is the rest of that paragraph, and the
# description of a field comes from its line in the Fields list of the docstring -
function _endpoint_entry(model_type::Type)::Dict{String,Any}

    type_name = string(nameof(model_type));
    lines = _docstring_lines(_docstring_text(model_type)); # the docstring of the model, one paragraph on each line

    # the path and the summary -
    path = "";
    summary = "";
    for line ∈ lines
        found = match(r"Endpoint model for the Kalshi `[A-Z]+ ([^`]+)` endpoint\.\s*(.*)$", line);
        if (isnothing(found) == false)
            path = String(found.captures[1]);
            summary = String(strip(found.captures[2]));
            break;
        end
    end
    if (isempty(path) == true)
        throw(ArgumentError("the docstring of $(type_name) does not name the path of its endpoint"));
    end

    # the fields, in the order of the model -
    fields = Array{Dict{String,Any},1}();
    for field_name ∈ fieldnames(model_type)

        field_type = fieldtype(model_type, field_name);
        kind = _field_kind(field_type);

        # the description: the text after the name and the type on the line of the field -
        description = "";
        start = "`$(field_name)::";
        for line ∈ lines
            position = findfirst(start, line);
            if (isnothing(position) == true)
                continue;
            end
            rest = line[last(position)+1:end];
            closing = findfirst("`: ", rest);
            if (isnothing(closing) == false)
                description = String(strip(rest[last(closing)+1:end]));
                break;
            end
        end
        if (isempty(description) == true)
            throw(ArgumentError("the docstring of $(type_name) does not describe the field $(field_name)"));
        end
        description = replace(description, OPTIONAL_FIELD_SENTENCE => "");

        # the docstring describes the cursor for a call of api(...), which follows every page. A tool call reads
        # one page, so the cursor gets the description of a tool call -
        if (field_name == :cursor)
            description = CURSOR_DESCRIPTION;
        end

        field = Dict{String,Any}();
        field["name"] = string(field_name);
        field["schema"] = _field_schema(kind);
        field["required"] = (field_type == kind); # a field that cannot be nothing is required
        field["description"] = description;
        field["kind"] = kind; # the Julia type, which the server uses and does not send
        push!(fields, field);
    end

    # the method and the pages come from an empty model, because the SDK tells both from the type of the model -
    empty_model = model_type();
    method = KalshiSDK._http_method(empty_model);

    entry = Dict{String,Any}();
    entry["name"] = type_name[length(ENDPOINT_NAME_PREFIX)+1:end-length(ENDPOINT_NAME_SUFFIX)];
    entry["method"] = method;
    entry["path"] = path;
    entry["area"] = lowercase(replace(string(nameof(supertype(model_type))), "AbstractKalshi" => "", ENDPOINT_NAME_SUFFIX => ""));
    entry["writes"] = (method != "GET");
    entry["paginated"] = KalshiSDK._is_paginated(empty_model);
    entry["summary"] = summary;
    entry["fields"] = fields;
    entry["type"] = model_type; # the Julia type, which the server uses and does not send
    return entry;
end

# What the server tells a client about one endpoint: its entry without the Julia types -
function _endpoint_row(entry::AbstractDict)::Dict{String,Any}

    row = Dict{String,Any}();
    for key ∈ ["name", "method", "path", "area", "writes", "paginated", "summary"]
        row[key] = entry[key];
    end
    return row;
end

# Find the entry of an endpoint by its name, e.g., GetMarkets. The name of the model, e.g.,
# MyKalshiGetMarketsEndpointModel, works too -
function _find_endpoint(configuration::AbstractDict, name::String)::Dict{String,Any}

    endpoints = configuration["endpoints"];
    if (haskey(endpoints, name) == true)
        return endpoints[name];
    end
    if (startswith(name, ENDPOINT_NAME_PREFIX) == true && endswith(name, ENDPOINT_NAME_SUFFIX) == true)
        short = name[length(ENDPOINT_NAME_PREFIX)+1:end-length(ENDPOINT_NAME_SUFFIX)];
        if (haskey(endpoints, short) == true)
            return endpoints[short];
        end
    end
    throw(ArgumentError("there is no endpoint named $(name). Call list_endpoints for the names of the endpoints."));
end

# Turn one JSON value of a call into the Julia value that the build method of the SDK takes for a field. JSON
# does not tell 1 from 1.0, so a whole number becomes a Float64 for a Float64 field. A JSON list becomes a list
# of the type of the field, and a JSON object becomes a Dict{String,Any}. Every other value goes to the build
# method as it is, and the build method checks it. True and false are never numbers -
function _field_value(value, kind::Type, name::String)

    if (kind == Float64)
        if (isa(value, Real) == true && isa(value, Bool) == false)
            return Float64(value);
        end
    elseif (kind == Dict{String,Any})
        if (isa(value, AbstractDict) == true)
            return Dict{String,Any}(value);
        end
    elseif (kind == Vector{String})
        if (isa(value, AbstractVector) == true)
            items = Array{String,1}();
            for item ∈ value
                if (isa(item, AbstractString) == false)
                    throw(ArgumentError("each entry of $(name) must be text"));
                end
                push!(items, String(item));
            end
            return items;
        end
    elseif (kind == Vector{Int64})
        if (isa(value, AbstractVector) == true)
            items = Array{Int64,1}();
            for item ∈ value
                if (isa(item, Integer) == false || isa(item, Bool) == true)
                    throw(ArgumentError("each entry of $(name) must be a whole number"));
                end
                push!(items, Int64(item));
            end
            return items;
        end
    elseif (kind == Vector{Dict{String,Any}})
        if (isa(value, AbstractVector) == true)
            items = Array{Dict{String,Any},1}();
            for item ∈ value
                if (isa(item, AbstractDict) == false)
                    throw(ArgumentError("each entry of $(name) must be a JSON object"));
                end
                push!(items, Dict{String,Any}(item));
            end
            return items;
        end
    end
    return value;
end

# Build the endpoint model of a call from its JSON arguments. An argument that is not a field of the endpoint is
# an error that lists the fields. An argument whose value is null is left out. The build method of the SDK checks
# the values, and its error message goes back to the language model -
function _endpoint_model(entry::AbstractDict, arguments::AbstractDict)::KalshiSDK.AbstractKalshiEndpointModel

    # the kind of each field, by its name -
    kinds = Dict{String,Type}();
    field_names = Array{String,1}();
    for field ∈ entry["fields"]
        kinds[field["name"]] = field["kind"];
        push!(field_names, field["name"]);
    end

    # read each argument into the value that the build method takes -
    keys_given = Array{Symbol,1}();
    values_given = Array{Any,1}();
    for (name, value) ∈ arguments
        if (haskey(kinds, name) == false)
            if (isempty(field_names) == true)
                throw(ArgumentError("unknown argument: $(name). The endpoint $(entry["name"]) takes no arguments."));
            end
            throw(ArgumentError("unknown argument: $(name). The arguments of the endpoint $(entry["name"]) are: " *
                "$(join(field_names, ", "))."));
        end
        if (isnothing(value) == true)
            continue;
        end
        push!(keys_given, Symbol(name));
        push!(values_given, _field_value(value, kinds[name], name));
    end

    # the build method takes its data as a NamedTuple -
    data = NamedTuple{Tuple(keys_given)}(Tuple(values_given));
    return KalshiSDK.build(entry["type"], data);
end

# The properties of an input schema for the fields of an endpoint, and the names of the required fields -
function _endpoint_properties(entry::AbstractDict)

    properties = Dict{String,Any}();
    required = Array{String,1}();
    for field ∈ entry["fields"]
        property = copy(field["schema"]);
        property["description"] = field["description"];
        properties[field["name"]] = property;
        if (field["required"] == true)
            push!(required, field["name"]);
        end
    end
    return (properties, required);
end
# --- PRIVATE METHODS ABOVE HERE ------------------------------------------------------------------------------- #

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    endpoint_registry() -> Dict{String,Dict{String,Any}}

Read the endpoints of the Kalshi SDK: one entry for each endpoint model that the SDK exports, keyed by the name
of the endpoint, e.g., `"GetMarkets"` for `KalshiSDK.MyKalshiGetMarketsEndpointModel`.

### Returns
- `Dict{String,Dict{String,Any}}`: the entries. An entry holds the keys `"name"`, `"method"`, `"path"`, `"area"`
  (e.g., `"market"` or `"portfolio"`), `"writes"` (whether the endpoint changes something at the exchange),
  `"paginated"`, `"summary"`, `"fields"` (the name, the JSON Schema, the description, and whether it is required,
  for each field), and `"type"` (the endpoint model).

### Throws
- `ArgumentError`: when the docstring of an endpoint model does not name its path or does not describe one of its fields.
"""
function endpoint_registry()::Dict{String,Dict{String,Any}}

    registry = Dict{String,Dict{String,Any}}();
    for name ∈ names(KalshiSDK)

        # an endpoint model is a concrete subtype of AbstractKalshiEndpointModel -
        value = getfield(KalshiSDK, name);
        if (isa(value, Type) == false || isabstracttype(value) == true)
            continue;
        end
        if ((value <: KalshiSDK.AbstractKalshiEndpointModel) == false)
            continue;
        end

        entry = _endpoint_entry(value);
        registry[entry["name"]] = entry;
    end
    return registry;
end
# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
