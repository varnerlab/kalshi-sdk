# =============================================================================
# KalshiSDK | tests against captured fixtures
# =============================================================================
# Runs every handler against a real response saved by scripts/capture_fixtures.jl.
# The fixtures are what the exchange actually sent, so these tests catch the one
# failure the hand written tests cannot: a handler that reads a field name the
# API does not use, which returns a column of `missing` rather than an error.
#
# There are no fixtures in a fresh clone, so this file reports that and passes.
# Capture them with:
#
#   julia --project=. scripts/capture_fixtures.jl
# =============================================================================
import JSON

const _PATH_TO_FIXTURES = joinpath(@__DIR__, "fixtures");

# a column whose name says it holds a price, which must be in dollars -
const PRICE_COLUMNS = [:price, :yes_price, :no_price, :yes_bid, :yes_ask, :last_price,
    :open, :high, :low, :close, :yes_bid_close, :yes_ask_close];

# a column that identifies a record. When a table has rows, these cannot be empty -
const IDENTIFIER_COLUMNS = [:ticker, :trade_id, :event_ticker, :side];

"""
    _fixture_names() -> Array{String,1}

The endpoints we have a fixture for, from the file names in test/fixtures/.
"""
function _fixture_names()::Array{String,1}

    if (isdir(_PATH_TO_FIXTURES) == false)
        return String[];
    end

    names_of_fixtures = String[];
    for file ∈ sort(readdir(_PATH_TO_FIXTURES))

        if (endswith(file, ".json") == false || file == "manifest.json")
            continue;
        end

        push!(names_of_fixtures, replace(file, ".json" => ""));
    end

    return names_of_fixtures;
end

"""
    _endpoint_type(name::String) -> Union{Nothing,Type}

The endpoint model type a fixture came from, resolved from its file name.
"""
function _endpoint_type(name::String)::Union{Nothing,Type}

    symbol = Symbol("MyKalshi" * name * "EndpointModel");
    if (isdefined(KalshiSDK, symbol) == false)
        return nothing;
    end

    return getfield(KalshiSDK, symbol);
end

const FIXTURE_NAMES = _fixture_names();

@testset "fixtures" begin

    if (isempty(FIXTURE_NAMES) == true)

        @info """No fixtures found in test/fixtures/, so the handlers were only
        checked against the hand written responses above. Capture real ones with
        `julia --project=. scripts/capture_fixtures.jl` and run the suite again.""";

        @test true   # nothing to check, and that is not a failure

    else

        # what we learned, printed once at the end so it is readable -
        empty_columns = Vector{Tuple{String,Symbol}}();
        empty_tables = String[];

        for name ∈ FIXTURE_NAMES

            @testset "$(name)" begin

                endpoint = _endpoint_type(name);
                @test !isnothing(endpoint)

                if (isnothing(endpoint) == true)
                    return;
                end

                body = read(joinpath(_PATH_TO_FIXTURES, "$(name).json"), String);

                # the fixture has to be the JSON we think it is -
                payload = JSON.parse(body);
                @test isa(payload, Dict)

                # the handler for this endpoint has to shape it without throwing.
                # This is the assertion that earns the whole file: it runs our
                # parsing against the exchange's own output -
                table = KalshiSDK._default_handler(endpoint, body);
                @test isa(table, DataFrame)

                if (nrow(table) == 0)
                    push!(empty_tables, name);
                end

                # every price is in dollars, between zero and one. A price above
                # one means a field in cents was read as dollars -
                for column ∈ PRICE_COLUMNS

                    if (in(column, propertynames(table)) == false)
                        continue;
                    end

                    values_present = collect(skipmissing(table[!, column]));
                    if (isempty(values_present) == true)
                        nrow(table) > 0 && push!(empty_columns, (name, column));
                        continue;
                    end

                    @test all(v -> isa(v, Real), values_present)
                    @test minimum(values_present) >= 0.0
                    @test maximum(values_present) <= 1.0
                end

                # an identifier cannot be absent from every row of a table that
                # has rows: that is the signature of a wrong field name -
                for column ∈ IDENTIFIER_COLUMNS

                    if (in(column, propertynames(table)) == false || nrow(table) == 0)
                        continue;
                    end

                    values_present = collect(skipmissing(table[!, column]));
                    @test !isempty(values_present)
                    @test all(v -> isa(v, AbstractString) && !isempty(v), values_present)
                end

                # a timestamp column, where there is one, has to have parsed -
                for column ∈ [:created_time, :open_time, :close_time, :end_period]

                    if (in(column, propertynames(table)) == false || nrow(table) == 0)
                        continue;
                    end

                    values_present = collect(skipmissing(table[!, column]));
                    if (isempty(values_present) == true)
                        push!(empty_columns, (name, column));
                        continue;
                    end

                    @test all(v -> isa(v, DateTime), values_present)
                    # a timestamp outside this range means we parsed the wrong units
                    @test all(v -> DateTime(2020) <= v <= DateTime(2040), values_present)
                end
            end
        end

        # ------------------------------------------------------------- report
        if (isempty(empty_tables) == false)
            @info "Fixtures whose handler returned no rows (check whether the " *
                "response was genuinely empty): " * join(empty_tables, ", ");
        end

        if (isempty(empty_columns) == false)

            lines = ["$(name).$(column)" for (name, column) ∈ empty_columns];
            @warn """These columns were missing in every row of a non empty table.
            Either the endpoint does not send that field, or the handler is reading
            the wrong name for it. Check against the fixture before trusting the
            column: $(join(lines, ", "))""";
        end
    end
end
