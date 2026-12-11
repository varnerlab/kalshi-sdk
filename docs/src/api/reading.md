# Reading data

Two functions. [`url`](@ref) turns a model into a request URL, and [`api`](@ref)
sends it.

```julia
client = load_client();

model = build(MyKalshiGetMarketOrderbookEndpointModel, (ticker = "KXBTCD-26DEC31-T100000",
    depth = 10));

url(client, model)        # safe to print: nothing secret is in a Kalshi URL
book = api(client, model) # the table
```

Keeping `url` separate from `api` is deliberate. A request that fails is almost
always either the wrong URL or a rejected signature, and being able to look at
the URL on its own tells you which of the two you are dealing with.

The `url` function has one method per endpoint model; each is documented on that endpoint's
page under **Endpoints**.

```@docs
api
```

## Pagination

A list endpoint returns its records a page at a time, with a cursor pointing at
the next page. [`api`](@ref) follows the cursor and merges the pages, so reading
the whole trade tape of a market is one call rather than a loop:

```julia
tape = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = ticker, limit = 1000)));
```

The **Pages** column on each endpoint page says which endpoints this applies to.

The `max_pages` keyword caps a download that would otherwise be long, and the table it
returns carries the cursor to resume from in its metadata:

```julia
using DataFrames

head = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = ticker, limit = 1000));
    max_pages = 5);

next_cursor = metadata(head, "next_cursor", nothing);

# later, or in another session
rest = api(client, build(MyKalshiGetTradesEndpointModel, (ticker = ticker, limit = 1000,
    cursor = next_cursor)));
```

[`cursor`](@ref) reads a cursor out of a parsed response by hand. You need it
only when you pass a handler that returns the payload instead of a table.

```@docs
cursor
```

## Rate limits

Budgets are token buckets refilled per second, and most requests cost 10 tokens.
A `429` is retried automatically with an increasing wait — Kalshi sends no
`Retry-After` header, so a caller cannot know how long to hold off, and `api`
makes five attempts before it throws a [`KalshiError`](@ref).

Each retry is signed again. A retry two seconds later carrying the first
attempt's timestamp would be rejected on arrival, which is a failure mode that
looks like a rate limit problem and is not.

For live order book data, prefer the [stream](streaming.md) over polling. One
subscription replaces a whole polling loop and leaves your read budget for
backfill.
