# =============================================================================
# KalshiSDK | the recorder entry point
# =============================================================================
# Records one or more markets to disk until interrupted. Meant to be run
# detached, for days at a time:
#
#   mkdir -p recordings
#   nohup julia --project=. scripts/record.jl > recordings/stderr.log 2>&1 &
#   echo $! > recordings/record.pid
#
# Redirecting stderr is not optional housekeeping. The warnings of the library
# go there, e.g. an error message from the exchange, and so does the error that
# ends a run. The structured events, which include every disconnect and
# reconnect, go to recordings/events.jsonl either way.
#
# To stop it:   kill $(cat recordings/record.pid)
# A plain kill, like Ctrl-C, closes the open hour and hands it to gzip. kill -9
# does not: the lines written since the last heartbeat are lost, and the open
# hour stays an uncompressed .jsonl file, which the next run appends to.
#
# The script ends with an error, and a non-zero exit code, when the exchange
# refuses the key. Retrying the same key cannot work, so the recorder stops.
#
# Options, all through the environment:
#   OUTPUT_DIR=recordings     where to write
#   MARKETS=1                 how many to auto-pick, when none are named
#   MIN_HOURS_TO_CLOSE=24     skip markets that settle before this; see below
#   UPDATE_INTERVAL_MS=0      0 every change, 100 or 1000 conflated
#   DURATION_SECONDS=         stop after this long; empty means until interrupted
#   MIN_FREE_GB=5             refuse to start below this much free disk
#
# Markets can also be named directly:
#   julia --project=. scripts/record.jl KXBTCD-26DEC31-T100000
# =============================================================================
using KalshiSDK
using DataFrames
using Dates

const _PATH_TO_ROOT = dirname(dirname(@__FILE__));

const OUTPUT_DIR = get(ENV, "OUTPUT_DIR", joinpath(_PATH_TO_ROOT, "recordings"));
const MARKETS = parse(Int, get(ENV, "MARKETS", "1"));
const MIN_HOURS_TO_CLOSE = parse(Int, get(ENV, "MIN_HOURS_TO_CLOSE", "24"));
const UPDATE_INTERVAL_MS = parse(Int, get(ENV, "UPDATE_INTERVAL_MS", "0"));
const MIN_FREE_GB = parse(Float64, get(ENV, "MIN_FREE_GB", "5"));

"""
    duration_from_environment() -> Union{Nothing,Float64}

The number of seconds to record for, from the `DURATION_SECONDS` environment
variable. `nothing`, which records until interrupted, when the variable is
unset or empty.
"""
function duration_from_environment()::Union{Nothing,Float64}

    text = get(ENV, "DURATION_SECONDS", "");
    if (isempty(text) == true)
        return nothing;
    end

    return parse(Float64, text);
end

const DURATION_SECONDS = duration_from_environment();

"""
    free_gigabytes(path::AbstractString) -> Float64

The free space on the filesystem holding `path`, in gigabytes, via `df`.

A recorder that fills the disk stops recording, and the gap it leaves cannot be
backfilled, so this is checked before starting rather than discovered at 3am.
"""
function free_gigabytes(path::AbstractString)::Float64

    output = read(`df -k $(path)`, String);
    fields = split(split(output, '\n')[2]);

    return parse(Float64, fields[4]) / 1024.0 / 1024.0;
end

println("=" ^ 78);
println("KalshiSDK recorder");
println("started  ", now(UTC), " UTC");
println("pid      ", getpid());
println("=" ^ 78);

client = load_client(joinpath(_PATH_TO_ROOT, "conf", "Configuration.toml"));
println("host     ", client.base_url);
println("stream   ", client.stream_url);

if (occursin("demo", client.base_url) == false)
    println();
    println("NOTE: this is the production host. Recording is read-only -- no order can be");
    println("placed from this script -- but the connection uses your real key.");
end

# --- what to record ---------------------------------------------------------
tickers = String[];
if (isempty(ARGS) == false)

    tickers = String.(ARGS);
    println();
    println("markets  ", join(tickers, ", "), "  (named on the command line)");
else

    println();
    print("picking the $(MARKETS) busiest two-sided market(s) ... ");

    # mve_filter excludes the multivariate parlays, which report volume and a
    # quote while their book is empty. /markets sorts newest first and the
    # newest thousands are all parlays, so without this the pick never reaches
    # a real market -
    markets = api(client, build(MyKalshiGetMarketsEndpointModel, (status = "open",
        mve_filter = "exclude", limit = 1000)); max_pages = 4);

    candidates = dropmissing(markets, [:yes_bid, :yes_ask, :volume, :close_time]);
    candidates = candidates[(candidates.yes_bid .> 0.0) .& (candidates.yes_ask .> 0.0), :];

    # Volume alone picks whatever is hottest *right now*, and that is reliably
    # a short-horizon event market minutes from settling -- the first run of
    # this script chose an esports match that finalized nine minutes later and
    # then recorded nothing for hours. A market that settles is not a market
    # that went quiet: the exchange sends an empty snapshot and removes it from
    # the subscription silently, so the recorder stays healthy and deaf.
    #
    # For a long recording, time-to-close is the first filter and volume is
    # only the tiebreak.
    horizon = now(UTC) + Hour(MIN_HOURS_TO_CLOSE);
    long_lived = candidates[candidates.close_time .>= horizon, :];

    if (nrow(long_lived) == 0)
        println("FAILED");
        println("No open two-sided market closes more than $(MIN_HOURS_TO_CLOSE) h from");
        println("now, so nothing would survive the recording. Lower MIN_HOURS_TO_CLOSE,");
        println("or name a ticker directly.");
        exit(1);
    end

    sort!(long_lived, :volume; rev = true);
    take = min(MARKETS, nrow(long_lived));
    tickers = String.(long_lived.ticker[1:take]);
    println("ok");

    println("  $(nrow(long_lived)) of $(nrow(candidates)) two-sided markets survive " *
        "$(MIN_HOURS_TO_CLOSE) h");
    for row ∈ eachrow(long_lived[1:take, :])
        hours = round((row.close_time - now(UTC)).value / 3_600_000; digits = 1);
        println("  $(row.ticker)  volume $(Int(round(row.volume)))  " *
            "bid $(row.yes_bid) / ask $(row.yes_ask)  closes in $(hours) h");
    end
end

# --- is there room? ---------------------------------------------------------
mkpath(OUTPUT_DIR);
free = free_gigabytes(OUTPUT_DIR);

# measured: ~21 messages/second on one liquid market at update_interval_ms = 0,
# ~275 bytes each, so ~500 MB/day raw and ~50 MB/day once gzip has it. A
# conflated stream is taken to send a fifth of that, which is an estimate and
# was not measured
interval_note = "(every change)";
conflation_factor = 1.0;
if (UPDATE_INTERVAL_MS != 0)
    interval_note = "(conflated)";
    conflation_factor = 0.2;
end
estimated_raw_gb_per_day = 0.5 * length(tickers) * conflation_factor;

duration_note = "until interrupted";
if (isnothing(DURATION_SECONDS) == false)
    duration_note = "$(DURATION_SECONDS) s";
end

println();
println("output   ", OUTPUT_DIR);
println("free     ", round(free; digits = 1), " GB");
println("estimate ", round(estimated_raw_gb_per_day; digits = 2), " GB/day raw, ",
    round(estimated_raw_gb_per_day / 10.0; digits = 2), " GB/day gzipped");
println("interval ", UPDATE_INTERVAL_MS, " ms ", interval_note);
println("duration ", duration_note);

if (free < MIN_FREE_GB)
    println();
    println("REFUSING TO START: only $(round(free; digits = 1)) GB free, and MIN_FREE_GB " *
        "is $(MIN_FREE_GB).");
    println("A recorder that fills the disk stops recording, and the gap cannot be");
    println("backfilled. Free some space, or lower MIN_FREE_GB deliberately.");
    exit(1);
end

# --- go ---------------------------------------------------------------------
# the label is the prefix of every data file: the ticker when one market is
# recorded, and "multi" when several share the files
label = "multi";
if (length(tickers) == 1)
    label = tickers[1];
end

recorder = connect_recorder(client; market_tickers = tickers,
    channels = ["orderbook_delta", "trade"],
    update_interval_ms = UPDATE_INTERVAL_MS,
    output_dir = OUTPUT_DIR,
    label = label);

println();
println("recording. events -> $(joinpath(OUTPUT_DIR, "events.jsonl"))");
println("           heartbeat -> $(joinpath(OUTPUT_DIR, "heartbeat.json"))");
println("watch it with: julia --project=. scripts/watchdog.jl $(OUTPUT_DIR)");
println("-" ^ 78);
flush(stdout);

record!(recorder; duration_seconds = DURATION_SECONDS);

println("-" ^ 78);
println("stopped  ", now(UTC), " UTC");
for key ∈ sort(collect(keys(recorder.counters)))
    println("  ", rpad(key, 30), recorder.counters[key]);
end
println("=" ^ 78);
