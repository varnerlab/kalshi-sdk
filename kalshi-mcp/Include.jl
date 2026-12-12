# =============================================================================
# Kalshi MCP server: setup
# =============================================================================
# server.jl runs this file when a host starts the server. It finds this folder,
# activates the environment of the repository (the Project.toml one folder up),
# and loads the server code.
# =============================================================================

# the folder of this file, so nothing depends on the working directory. The guard makes running this file again harmless -
if !isdefined(@__MODULE__, :KALSHI_MCP_ROOT)
    const KALSHI_MCP_ROOT = @__DIR__
end

# activate the environment of the repository, the folder above this one, so the server runs with the Kalshi SDK
# of the repository. Pkg writes its messages to the standard error stream -
import Pkg
Pkg.activate(dirname(KALSHI_MCP_ROOT));

# the server code is wrapped in the KalshiMCP module:
#   src/Types.jl      the MCP tool and server models
#   src/Factory.jl    build(...) for the tools and the server
#   src/Utility.jl    read the credentials file, hide the key id and the path of the private key, and write a CSV file
#   src/Tools.jl      what every tool needs: the arguments, the input schema, and the rows of a result
#   src/Endpoints.jl  the list of the Kalshi endpoints, read from the SDK
#   src/Calls.jl      how every tool calls Kalshi
#   src/catalog/      the tools of the server, one file for each area: Connection.jl, Data.jl, Account.jl,
#                     Orders.jl, Money.jl, and General.jl
#   src/Catalog.jl    the instructions of the server, and build_kalshi_server(...), which collects the tools
#   src/Server.jl     the MCP server
if !isdefined(@__MODULE__, :KalshiMCP)
    include(joinpath(KALSHI_MCP_ROOT, "src", "KalshiMCP.jl"))
end
using .KalshiMCP # the server; the leading dot means the module defined here
