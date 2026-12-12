# =============================================================================
# Kalshi MCP server: the server and its tools
# =============================================================================
# The tools are in src/catalog/, one file for each area: the connection, the
# market data, the account, the orders, the money, and the general tools that
# reach every endpoint. Each file holds the handlers of its tools and an
# _add_<area>_tools!(...) function that lists each tool's name, description,
# input schema, and handler. A handler takes the arguments of the call and the
# configuration of the server, and returns its result as a dictionary. This file
# holds the instructions of the server and build_kalshi_server(...), which
# collects the tools of all six files.
# =============================================================================

# the instructions that the server sends to the host, which can pass them to its language model -
const SERVER_INSTRUCTIONS = """
Tools for one Kalshi account. Kalshi is an exchange for event contracts: a market is one yes-or-no question, a YES
contract pays 1 dollar when the market resolves yes, and a NO contract pays 1 dollar when it resolves no. An event
groups the markets of one question, and a series is a recurring family of events.
The server is connected to one exchange, the demo exchange (mock funds) or the production exchange (real money).
Call get_connection before the first order or transfer of a conversation, and tell the user which exchange it is.
In the tools named for a task (search_markets, get_orders, submit_order, and the like), a price is in dollars for one
contract, greater than 0 and less than 1, a count is a number of contracts, money is in dollars, and a time is in UTC,
unless the description of the tool names another unit.
Buying NO at 0.58 and selling YES at 0.42 are the same order at the exchange, so an order that was placed as a sell
reads back as a buy of the other contract.
Kalshi runs its markets on several exchange instances, numbered from 0. An order needs funds on the instance of its
market, and an order without them fails with insufficient_shard_balance. get_balance shows the balance on each
instance, and transfer_between_instances moves money between two instances.
Every endpoint of the Kalshi API can be called: list_endpoints finds an endpoint, describe_endpoint lists its
arguments, read_endpoint calls an endpoint that reads, and write_endpoint calls an endpoint that writes. The values
of read_endpoint and write_endpoint are in the units of Kalshi, which describe_endpoint names for each argument.
A long result comes in blocks. When a result says truncated = true, call the tool again with first_row set to its
next_first_row. When a result holds next_cursor, pass it as cursor for the next page. download_data saves a whole
table to a CSV file and returns the path of the file.
Call submit_order, cancel_order, amend_order, decrease_order, transfer_between_instances, and write_endpoint only
after the user asks for that change. When a result says OUTCOME UNKNOWN, the request may have reached the exchange:
check as the message says before you send anything again.""";

# --- PUBLIC METHODS BELOW HERE -------------------------------------------------------------------------------- #
"""
    build_kalshi_server(configuration::Dict{String,Any}) -> MyMCPServerModel

Build the Kalshi server: its identity, its instructions, and its tools. The function reads the endpoints of the
SDK with `endpoint_registry()`, stores them in the configuration under the key `"endpoints"`, and lets each file
in `src/catalog/` add the tools of its area.

### Arguments
- `configuration::Dict{String,Any}`: the configuration from `load_server_configuration(...)` or
  `server_configuration(...)`.

### Returns
- `MyMCPServerModel`: the server, ready for `serve(...)`.
"""
function build_kalshi_server(configuration::Dict{String,Any})::MyMCPServerModel

    # the endpoints of the SDK, which the tools look up by name -
    endpoints = endpoint_registry();
    configuration["endpoints"] = endpoints;

    # collect the tools of each area -
    tools = Array{MyMCPToolModel,1}();
    _add_connection_tools!(tools);
    _add_data_tools!(tools, endpoints);
    _add_account_tools!(tools, endpoints);
    _add_orders_tools!(tools);
    _add_money_tools!(tools, endpoints);
    _add_general_tools!(tools);

    # build the server -
    server = build(MyMCPServerModel, (name = "kalshi", version = "0.1.0", instructions = SERVER_INSTRUCTIONS,
        tools = tools, configuration = configuration));
    return server;
end
# --- PUBLIC METHODS ABOVE HERE -------------------------------------------------------------------------------- #
