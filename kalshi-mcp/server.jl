# =============================================================================
# Kalshi MCP server: the program that a host starts
# =============================================================================
# A host, e.g., Claude Code or the Codex command-line tool, starts this file as
# a subprocess, e.g.,
#
#   julia --startup-file=no --project=. kalshi-mcp/server.jl
#
# and then talks to it over the standard input and output of the subprocess.
# The standard output is reserved for MCP messages. Julia, Pkg, and the Kalshi
# SDK write their own messages, e.g., "Activating project ...", to the standard
# error stream.
# =============================================================================

# activate the environment of the repository, and load the server code -
include(joinpath(@__DIR__, "Include.jl"));

# the table of the credentials file to read: KALSHI_SECTION if it is set, otherwise [Credentials] -
section = get(ENV, "KALSHI_SECTION", "");
if (isempty(section) == true)
    section = "Credentials";
end

# read the credentials file: KALSHI_CONFIGURATION if it is set, otherwise conf/Configuration.toml in the repository.
# The key id and the private key stay in this process. The server refuses a file whose base_url is not a host of
# Kalshi. When the file cannot be used, the server still starts, and each tool reports the reason -
configuration = load_server_configuration(configuration_path(KALSHI_MCP_ROOT); section = section);

# build the server, and run its loop until the client closes the connection -
server = build_kalshi_server(configuration);
serve(server; input = stdin, output = stdout);
