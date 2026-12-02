# =============================================================================
# KalshiSDK | the recorder watchdog
# =============================================================================
# Reads recordings/heartbeat.json and complains if the recorder has died, gone
# quiet, or started logging errors. Run it once as a check, or with --watch to
# keep checking.
#
#   julia --project=. scripts/watchdog.jl                    # one check
#   julia --project=. scripts/watchdog.jl recordings --watch # keep checking
#
# Exits 0 when healthy and 1 when not, so cron or launchd can use it directly:
#
#   */10 * * * * cd /path/to/KalshiSDK.jl && julia --project=. \
#       scripts/watchdog.jl recordings >> recordings/watchdog.log 2>&1
#
# The point of a watchdog here is that the failure this guards against is
# silent. A recorder that dies at 2am leaves a file that simply stops growing,
# and a book that was not recorded cannot be recovered afterwards. Nothing else
# will tell you.
#
# Thresholds, through the environment:
#   STALE_SECONDS=120      heartbeat older than this means dead or wedged
#   QUIET_SECONDS=600      no new messages for this long is suspicious
#   NOTIFY=1               also raise a macOS desktop notification
# =============================================================================
import JSON
using Dates

const STALE_SECONDS = parse(Float64, get(ENV, "STALE_SECONDS", "120"));
const QUIET_SECONDS = parse(Float64, get(ENV, "QUIET_SECONDS", "600"));
const NOTIFY = get(ENV, "NOTIFY", "0") == "1";

const DIRECTORY = let positional = filter(a -> startswith(a, "--") == false, ARGS)
    isempty(positional) == true ?
        joinpath(dirname(dirname(@__FILE__)), "recordings") : String(positional[1])
end;
const WATCH = in("--watch", ARGS);

"""
    notify(title::String, message::String)

Raise a desktop notification on macOS, and do nothing anywhere else. Best
effort: a watchdog that fails because it could not draw a notification would be
worse than no watchdog.
"""
function notify(title::String, message::String)

    NOTIFY == false && return nothing;
    Sys.isapple() == false && return nothing;

    try
        script = "display notification \"$(message)\" with title \"$(title)\"";
        run(pipeline(`osascript -e $(script)`; stdout = devnull, stderr = devnull));
    catch
        # not worth reporting: the text is already on stdout -
    end

    return nothing;
end

"""
    check(directory::String) -> Tuple{Bool,Vector{String}}

Inspect one recording directory. Returns whether it looks healthy, and the
lines to print either way.
"""
function check(directory::String)::Tuple{Bool,Vector{String}}

    lines = String[];
    problems = String[];

    heartbeat_path = joinpath(directory, "heartbeat.json");
    if (isfile(heartbeat_path) == false)
        return (false, ["no heartbeat file at $(heartbeat_path).",
            "The recorder has not started, or OUTPUT_DIR points somewhere else."]);
    end

    beat = nothing;
    try
        beat = JSON.parse(read(heartbeat_path, String));
    catch exception
        # a torn read is possible in principle; the writer moves the file into
        # place atomically, so a second attempt should succeed -
        sleep(0.5);
        try
            beat = JSON.parse(read(heartbeat_path, String));
        catch
            return (false, ["the heartbeat file could not be parsed: " *
                sprint(showerror, exception)]);
        end
    end

    age = time() - get(beat, "unix", 0.0);
    counters = get(beat, "counters", Dict{String,Any}());
    messages = get(counters, "messages", 0);
    gaps = get(counters, "gaps", 0);
    write_errors = get(counters, "write_errors", 0);

    push!(lines, "pid              $(get(beat, "pid", "?"))");
    push!(lines, "heartbeat age    $(round(age; digits = 1)) s");
    push!(lines, "uptime           $(get(beat, "uptime_seconds", "?")) s");
    push!(lines, "running          $(get(beat, "running", "?"))");
    push!(lines, "stream running   $(get(beat, "stream_running", "?"))");
    push!(lines, "markets          $(join(get(beat, "markets", []), ", "))");
    push!(lines, "data file        $(get(beat, "data_file", "?"))");
    push!(lines, "messages         $(messages)");
    push!(lines, "gaps             $(gaps)");
    push!(lines, "write errors     $(write_errors)");

    # Did it shut down on purpose? A recorder that wrote a `stopped` event
    # finished its run; one whose heartbeat simply went cold did not. Reporting
    # those the same way is how a watchdog teaches you to ignore it.
    stopped_cleanly = false;
    events_path = joinpath(directory, "events.jsonl");
    if (isfile(events_path) == true)
        for line ∈ Iterators.reverse(collect(eachline(events_path)))
            try
                record = JSON.parse(line);
                event = get(record, "event", "");
                if (event == "stopped" || event == "interrupted" ||
                    event == "duration_reached")
                    stopped_cleanly = true;
                    break;
                end
                if (event == "started")
                    break;      # a later run began and has not stopped
                end
            catch
                continue;
            end
        end
    end

    running = get(beat, "running", false);

    if (running == false && stopped_cleanly == true)
        push!(lines, "");
        push!(lines, "this recorder finished its run cleanly; it is not broken.");
        push!(lines, "nothing is being recorded now, so start it again when you want more.");
        return (true, lines);
    end

    # is it alive at all?
    if (age > STALE_SECONDS)
        push!(problems, "the heartbeat is $(round(age; digits = 1)) s old " *
            "(limit $(STALE_SECONDS) s): the recorder is dead or wedged, and it did not " *
            "stop on purpose.");
    end

    if (running == false)
        push!(problems, "the recorder reports that it has stopped, with no clean " *
            "shutdown event in the log. It died rather than finished.");
    elseif (get(beat, "stream_running", true) == false)
        # only meaningful while the recorder still claims to be running: a
        # live process whose stream is dead records nothing and looks healthy
        push!(problems, "the recorder is alive but its stream is not running, " *
            "so nothing is being recorded.");
    end

    if (write_errors > 0)
        push!(problems, "$(write_errors) write error(s): check the disk.");
    end

    # Is it still receiving? A live process recording nothing is the failure a
    # naive liveness check misses entirely. The heartbeat names the file as it
    # was when open, and rotation hands it to gzip, so both names are tried.
    data_file = get(beat, "data_file", "");
    if (isempty(data_file) == false && running == true)
        for candidate ∈ [joinpath(directory, "data", data_file),
                         joinpath(directory, "data", data_file * ".gz")]
            if (isfile(candidate) == true)
                quiet_for = time() - mtime(candidate);
                push!(lines, "data file age    $(round(quiet_for; digits = 1)) s");
                if (quiet_for > QUIET_SECONDS)
                    push!(problems, "the data file has not been written to for " *
                        "$(round(quiet_for; digits = 1)) s (limit $(QUIET_SECONDS) s). " *
                        "The market may be dormant, or the stream may be silently dead.");
                end
                break;
            end
        end
    end

    # the tail of the event log, which is where the reasons live -
    events_path = joinpath(directory, "events.jsonl");
    if (isfile(events_path) == true)
        recent = String[];
        for line ∈ Iterators.reverse(collect(eachline(events_path)))
            length(recent) >= 5 && break;
            try
                record = JSON.parse(line);
                level = get(record, "level", "?");
                if (level == "error" || level == "warn")
                    push!(recent, "  [$(get(record, "time", "?"))] $(level): " *
                        "$(get(record, "event", "?"))");
                end
            catch
                continue;
            end
        end
        if (isempty(recent) == false)
            push!(lines, "");
            push!(lines, "recent warnings and errors in events.jsonl:");
            append!(lines, Iterators.reverse(recent));
        end
    end

    return (isempty(problems) == true, isempty(problems) == true ? lines :
        vcat(lines, "", problems));
end

function report(directory::String)::Bool

    healthy, lines = check(directory);

    println("=" ^ 78);
    println("recorder watchdog  ", now(UTC), " UTC");
    println("directory          ", directory);
    println("=" ^ 78);
    for line ∈ lines
        println(line);
    end
    println("-" ^ 78);

    if (healthy == true)
        println("HEALTHY");
    else
        println("UNHEALTHY");
        notify("Kalshi recorder", "The recorder needs attention: see watchdog output.");
    end
    println("=" ^ 78);
    flush(stdout);

    return healthy;
end

if (WATCH == true)

    println("watching $(DIRECTORY) every 60 s. ^C to stop.");
    try
        while (true)
            report(DIRECTORY);
            sleep(60.0);
        end
    catch exception
        isa(exception, InterruptException) || rethrow();
        println("stopped watching.");
    end
    exit(0);
end

exit(report(DIRECTORY) == true ? 0 : 1);
