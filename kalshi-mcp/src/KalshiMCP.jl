module KalshiMCP

    # load external packages -
    import KalshiSDK # the Kalshi SDK: one endpoint model for each endpoint, api(...) for the calls, and submit(...), cancel(...), amend(...), and decrease(...) for orders
    import JSON # read and write JSON text: the MCP messages
    import TOML # read the credentials file
    import Dates # the times of a result as text, and the time in the name of a downloaded file
    import DataFrames # the Kalshi SDK returns each table as a DataFrame

    # what do we want to export?
    export MyMCPToolModel, MyMCPServerModel
    export configuration_path, load_server_configuration
    export process_message, serve, build_kalshi_server

    # The server reads three things from the SDK that the SDK does not export: KalshiSDK._http_method(...) and
    # KalshiSDK._is_paginated(...), which tell whether an endpoint writes and whether it returns pages, and
    # KalshiSDK._fixed_point_dollars(...), which writes a price as Kalshi reads it. The tests in test/mcp.jl
    # call all three, so a change to one of them shows up there -

    # load my codes. The Kalshi calls go through the KalshiSDK package -
    include("Types.jl")     # the MCP tool and server models
    include("Factory.jl")   # build(...) for tools and servers
    include("Utility.jl")   # read the credentials file, hide the key, and write a CSV file
    include("Tools.jl")     # what every tool needs: the arguments, the input schema, and the rows of a result
    include("Endpoints.jl") # the list of the endpoints, read from the SDK, and the step from JSON arguments to an endpoint model
    include("Calls.jl")     # how every tool calls Kalshi: one block of a table for a read, and the answer of the exchange for a write
    include(joinpath("catalog", "Connection.jl")) # the tool that tells which exchange the server is on
    include(joinpath("catalog", "Data.jl"))       # the tools that read markets, events, series, order books, trades, and candlesticks
    include(joinpath("catalog", "Account.jl"))    # the tools that read the balance, the positions, the orders, the fills, and the settlements
    include(joinpath("catalog", "Orders.jl"))     # the tools that submit, cancel, amend, and decrease an order
    include(joinpath("catalog", "Money.jl"))      # the tools that move money between exchange instances
    include(joinpath("catalog", "General.jl"))    # the tools that reach every endpoint, and the download tool
    include("Catalog.jl")   # the instructions of the server, and build_kalshi_server(...), which collects the tools
    include("Server.jl")    # the MCP server: process one message, and the server loop
end
