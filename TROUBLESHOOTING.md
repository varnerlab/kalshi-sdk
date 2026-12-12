# Troubleshooting log

Every error and dead end hit while building this package, what actually caused
it, and what fixed it. Organised by the symptom you would search for rather than
by date, because that is how you will come back to this.

Entries marked **[open]** are not fixed yet.

---

## 1. Package installation and the registry

### 1.1 `ERROR: expected package Base64 [2a0f44e3] to be registered`

**Symptom.** `Pkg.instantiate()` or `Pkg.test()` fails with the above. It
sometimes appeared right after a registry warning, which made it look like a
network problem.

**Cause.** A **wrong UUID in `Project.toml`**. The entry read
`2a0f44e3-6c83-55bd-87e4-c1f77f0e3b36`; the real Base64 UUID is
`2a0f44e3-6c83-55bd-87e4-b1978d98bd5f`. Pkg finds the registry fine, looks up
that UUID, finds nothing, and reports it as unregistered.

**Fix.** Correct the UUID. The authoritative source is the dependency's own
`Project.toml` in its upstream repository — never memory, and never another
project's lockfile.

**Why it cost two sessions.** The error names a *package* and the word
*registered*, so it reads as "the registry is broken." It was initially
misdiagnosed that way, and a genuine registry timeout (§1.2) was happening at
the same time, which reinforced the wrong theory. The giveaway that it is a UUID
problem and not a network problem: the error names a **stdlib** (Base64, Dates,
TOML ship with Julia and are never downloaded), and it persists with no registry
warning present.

**Rule that came out of it.** All six dependency UUIDs were then checked against
each package's own `Project.toml` upstream. The other five were correct. Any
future change to `Project.toml` gets the same treatment.

### 1.2 Registry download hangs or times out

**Symptom.**

```
Updating registry at `~/.julia/registries/General.toml`
```

sitting for minutes, or failing with `Operation too slow` /
`Connection timed out after 30003 ms` against `pkg.julialang.org`.

**Cause.** The Julia package server was slow or unreachable. Unrelated to §1.1,
though the two overlapped and confused the diagnosis.

**Fix.** Clear the registry and bypass the package server so Pkg clones the
registry from GitHub directly:

```
rm -rf ~/.julia/registries
JULIA_PKG_SERVER="" julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

This resolved itself on retry. If it recurs, the above is the workaround.

### 1.3 First precompile takes a long time

**Symptom.** A long pause with no output on first use; `~/.julia/packages`
grows to several hundred megabytes.

**Cause.** Not an error. DataFrames and HTTP pull a large dependency tree and
precompile once.

**Fix.** Wait it out. It is a one-time cost per Julia version. Checking
`du -sh ~/.julia/packages` and watching it grow is a reasonable way to confirm
progress rather than a hang.

---

## 2. Credentials and configuration

### 2.1 DNS failure on the API host

**Symptom.** `scripts/smoke.jl` rungs 1–6 pass, then rung 7 or 8 fails with a
DNS resolution error.

**Cause.** The host in `conf/Configuration.toml` was `external-api.kalshi.co` —
a blend of the two real hosts. There is no such domain.

**Fix.** Use exactly one of:

- production: `https://external-api.kalshi.com`
- demo: `https://external-api.demo.kalshi.co`

Note the production host ends in `.com` and the demo host ends in `.co`. That
asymmetry is the trap. The constants `KALSHI_PRODUCTION_BASE_URL` and
`KALSHI_DEMO_BASE_URL` are exported so the string need not be typed by hand.

**Diagnostic value.** Rungs 1–6 of the smoke test make no network calls. If they
pass and rung 7+ fails, the code is fine and the problem is configuration.

### 2.2 Is a `.txt` private key a problem?

**Symptom.** The key downloaded from Kalshi was saved as `.txt`, not `.pem`.

**Cause.** None. The extension is irrelevant; only the contents matter. A valid
key begins with `-----BEGIN PRIVATE KEY-----` or
`-----BEGIN RSA PRIVATE KEY-----`.

**Fix.** Rename it if you prefer, or point the config at the `.txt`. What does
matter: the file should be outside the repository and mode `600`.

```
chmod 600 ~/.kalshi/private_key.pem
```

### 2.3 `openssl pkey ... No such file or directory`

**Symptom.** An `openssl` command against the key path fails this way.

**Cause.** The path named a file that did not exist — the key had been saved
under a different name than the command assumed.

**Fix.** `ls -la ~/.kalshi/` and use the name that is actually there. Obvious in
hindsight, but it is easy to lose twenty minutes to this while assuming the key
itself is malformed.

### 2.4 A bare `401` with no error body

**Symptom.** A signed request returns `401` with nothing useful in the body.

**Cause.** One of three. **A key made for the other environment**: a key made
on kalshi.com works on the production host only, and a key made on
demo.kalshi.co works on the demo host only. The exchange answers such a key with
`401 authentication_error`. **Clock skew**: the timestamp is inside the signed
text (`timestamp + METHOD + path`), so a system clock more than a few seconds
off the exchange produces a signature the exchange computes differently. **A
read-only key** being used for a write.

**Fix.** Rung 13 of `scripts/smoke.jl` reads the balance of the account, which
is the first request the exchange refuses for a wrong key, and names the host
the client points at. For the clock, enable NTP: rung 7 compares the system
clock against the exchange's `Date` header and fails with the measured skew if
it exceeds 10 seconds.

Rungs 8 to 12 read public data, which the exchange serves whichever key signs
the request, so twelve passing rungs say nothing about the key (§5.12).

**Design consequence.** Because the timestamp is signed, auth headers must be
rebuilt for **every** request and for every retry. `_http_call!` re-signs on each
429 backoff rather than reusing the original headers.

---

## 3. Julia language gotchas

### 3.1 `MethodError: no method matching rung(::var"#2#3", ::Int64, ::String)`

**Symptom.** `scripts/smoke.jl` failed immediately with the above.

**Cause.** A `do` block passes its function as the **first** positional
argument. `rung(1, "name") do ... end` lowers to `rung(body, 1, "name")`, but
the signature was `rung(number, name, body)`.

**Fix.** Put the function first:

```julia
function rung(body::Function, number::Int, name::String)
```

All other `do`-block call sites were then audited (`mktempdir`, `ws_open`, two
`open` calls) and were correct, since those are stdlib functions whose
signatures already expect the function first.

The scripts no longer use a `do` block for a rung. Each rung is a named function,
e.g. `check_openssl()`, and `run_rung(number, name, check)` takes the function as
its last argument (§5.12).

### 3.2 Soft-scope warning on an assignment inside a loop

**Symptom.** A warning about a variable in soft scope in
`scripts/compile_check.jl`.

**Cause.** A variable named `key_path` was assigned inside a block where a
same-named binding already existed at top level, so Julia warned about which one
was meant.

**Fix.** Renamed the inner one to `stream_key_path`. Renaming is better than
adding `global` here — the two really were different things.

### 3.3 A missing required keyword raises `UndefKeywordError`, not `MethodError`

**Symptom.** A test written as
`@test_throws MethodError amend(CLIENT, "order-1")` failed, because the call
raised something else.

**Cause.** A keyword argument declared with no default is *required*. Omitting
it is not a dispatch failure — the method matches, then errors on the missing
keyword.

**Fix.** Assert `UndefKeywordError`. `MethodError` is for when no method matches
the positional signature at all.

Both `amend` methods now rely on this deliberately: `price` and `count` are
declared with no default precisely so that omitting one is an error rather than
a silent half-amend.

### 3.4 `TypeError: in keyword argument count, expected Float64, got a value of type Int64`

**Symptom.** After `count` on the order models changed from `Int64` to
`Float64`, every existing call site broke — `count = 1` raised the above.

**Cause.** **Julia does not convert typed keyword arguments.** A type annotation
on a *positional* argument participates in dispatch, and a mismatch there can
still find another method; an annotation on a *keyword* argument is a hard
assertion on the value, and `1` is not a `Float64`. There is no implicit
`convert` and no fallback method to find.

**Fix.** Pass `count = 1.0`. Every call site in the repository was updated
(`README.md`, `docs/src/api/trading.md`, `docs/src/getting_started.md`,
`scripts/compile_check.jl`, `test/runtests.jl`, and the `submit` docstring).

**Caller impact worth remembering.** This is a source-breaking change that no
test inside the package can catch for *you* — any notebook or script outside the
repo that passes an integer count will fail the same way. The alternative,
declaring the keyword `::Real` and converting in the constructor, was not taken:
`count` is a `Float64` field and the loud failure is preferable to quietly
accepting a type the field does not hold.

**Since the build refactor (§5.13).** The order models have no keyword
constructor any more, so an order built with `count = 1` no longer raises this
`TypeError`. The decision is the same: the `build` method refuses a whole number
for `count` or `price` with an `ArgumentError` that names the key and says to
write `1.0`. The two `amend` methods still take `price` and `count` as typed
keywords, so `amend(client, order; price = 0.42, count = 1)` still raises the
`TypeError`.

---

## 4. Kalshi API behaviour that caused real bugs

### 4.1 Columns come back entirely `missing`

**Symptom.** A `DataFrame` parses with the right number of rows but a column is
all `missing`.

**Cause.** Production sends **only** the `*_dollars` decimal strings and the
`*_fp` fixed-point counts. The plain integer-cent and integer-count fields are
legacy and are not emitted. A handler reading only the legacy name finds
nothing. This hit `_markets_dataframe`, which was not reading `yes_bid_size`,
`yes_ask_size`, or `volume_24h` in their `_fp` forms.

**Fix.** Read every price through `_dollars_from(record, legacy_key,
dollars_key)` and every count through `_count_from(record, legacy_key, fp_key)`.
Both prefer the newer field and fall back to the legacy one, so a column means
one thing regardless of which endpoint or era it came from.

**How to diagnose.** Rung 12 of `scripts/smoke.jl` prints the raw field names
the exchange actually sent for a market. Compare that list against what the
handler reads. The fixture tests also `@warn` on any column that is entirely
`missing`, which is how this class of bug surfaces without anyone looking.

**Deliberate design choice.** A handler reading a field name the API does not use
produces a `missing` column rather than throwing. For a recorder meant to run
unattended for months, a schema change should cost one column, not a night of
data. The cost is that you have to actively check for empty columns.

### 4.2 A valid limit price was rejected by our own code

**Symptom.** `ArgumentError` on a price of `0.425`.

**Cause.** `_cents_from_dollars` threw on any price that was not a whole number
of cents. But markets with
`price_level_structure: "center_deci_edge_centi_cent"` quote in **tenths of a
cent**, and `FixedPointDollars` accepts 2–4 decimal places.

**Fix.** The function was deleted. Prices now go on the wire as 4-decimal
fixed-point strings via `_fixed_point_dollars`, which throws only when a price
needs *more* than four places. Counts likewise go out as 2-decimal strings and
may be fractional down to `0.01` of a contract.

### 4.3 The V1 write endpoints are gone

**Symptom.** Investigating the above revealed the order payload was the V1
shape (`action`, `type`, integer `yes_price`/`no_price`) being POSTed to a V2
endpoint.

**Cause.** The package was written against V1 field names. Kalshi has since
removed the V1 write endpoints — they return **`410 Gone`** — so there was no
version to fall back to and the whole order path had to move to
`CreateOrderV2Request`.

**Fix.** Done. The URLs in `src/Factory.jl` were already correct; the payloads
and the response parser were not. What changed:

- `src/Types.jl` — `Order` rewritten to the V2 response (20 fields: both
  `outcome_side` and `book_side`, both prices, the three `*_count` fields, the
  four cost and fee fields, three timestamps, and a derived `price`). The
  deprecated `action`/`side` pair was dropped. Both order models gained
  `time_in_force` and `self_trade_prevention_type`, and `count` became
  `Float64` (§3.4).
- `src/Trading.jl` — `_cents_from_dollars` deleted (§4.2). Added
  `_fixed_point_dollars`, `_fixed_point_count`, and `_book_side_and_price`
  (§4.4). `_order_payload` now emits the six required V2 fields with `price`
  and `count` as strings; `_order_from` reads the V2 names with fallbacks to
  the legacy ones. `amend` became two methods sharing one `_amend`, and
  `decrease` takes `reduce_by`/`reduce_to`.
- `src/Handler.jl` — `_orders_dataframe` now parses each record through
  `_order_from`, so the response schema is written down in exactly one place.

`scripts/compile_check.jl` passes all seven layers and `Pkg.test()` is at 632
passing assertions (up from 554). The one remaining failure is §5.1, which is
unrelated. Still unverified against the live exchange — see §7.

**Two judgment calls, recorded so they are not relitigated.** The package keeps
its `(action, side, price)` ergonomics and translates to `bid`/`ask` internally
rather than exposing the wire dialect (§4.4), and `MyKalshiMarketOrderModel`
takes a required price as a slippage cap rather than pretending an uncapped
market order exists (§4.5).

### 4.4 `bid`/`ask` does not mean buy/sell

**Symptom.** Two parts of the OpenAPI spec appeared to contradict each other.
`BookSide` says *"`bid` means buy YES, `ask` means sell YES"*, while the `Order`
response says *"'bid' is equivalent to outcome_side 'yes'; 'ask' is equivalent
to outcome_side 'no'"* — which reads like ask means NO, not sell-YES.

**Cause.** Not a contradiction. **Selling YES is buying NO.** Both statements
describe the same thing from different ends. The operative fact is the rest of
the `BookSide` description: the endpoint *quotes everything from the YES side*,
so `price` on the wire is always a YES price.

**Fix.** The mapping is written down in exactly one function,
`_book_side_and_price`, with the table in a comment above it:

| what the caller means | wire `side` | wire `price` |
| --- | --- | --- |
| buy YES at P | `bid` | P |
| sell YES at P | `ask` | P |
| buy NO at P | `ask` | 1 − P |
| sell NO at P | `bid` | 1 − P |

Both spec passages were made to agree on all four rows before any code was
written. **Do not re-derive this from one passage alone.**

### 4.5 There is no market order

**Symptom.** No way to express an order without a price.

**Cause.** `price` is **required** on `CreateOrderV2Request`, and `type`
(`limit`|`market`) exists only on the *response*. An uncapped market order is
not expressible.

**Fix.** `MyKalshiMarketOrderModel` requires a `price` that is documented as the
worst acceptable price — a slippage cap — with a `time_in_force` that forbids
resting. Pretending otherwise would have produced an order that behaves
differently from its name.

### 4.6 Order books cannot be backfilled

Not a bug, but the constraint the whole recorder design follows from: **past
order books are unrecoverable.** Only price history is served retroactively. A
recording gap is permanent, which is why the recorder is built for unattended
multi-month operation with a dead-man's-switch watchdog.

### 4.7 A websocket sequence gap is a corrupted suffix

Also not a bug, but the thing most likely to be got wrong later. `seq` counts
messages per subscription. A gap does not mean one lost update that can be
patched — it means the local book is silently wrong and stays wrong until a
fresh snapshot arrives. A gap must force a resubscribe. (`clock` is the exchange
clock and is identical across connections, which is what makes de-duplication
across multiple recorders possible.)

### 4.8 The websocket sends the `*_dollars_fp` spelling, not `yes`/`no`

**Symptom.** `scripts/stream_check.jl` reported *"the snapshot carried no price
levels, so this market has an empty book"* for a market with volume 55,271 and
a quoted bid and ask. The book was not empty.

**Cause.** §4.1 again, on the stream this time. The check was counting levels
under `yes` and `no`; production sends them under **`yes_dollars_fp`** and
**`no_dollars_fp`**. Reading the legacy names counts a 91-level book as zero.

**The shapes, captured from the live stream** — these are what the book
reconstruction work has to consume, so they are written down rather than
inferred:

```jsonc
// orderbook_snapshot msg: ladders of [price, size] decimal-string pairs
{ "market_ticker": "KXITFMATCH-...", "market_id": "01a22e17-...",
  "clock": 29170238758,
  "yes_dollars_fp": [["0.0100","23059.85"], ["0.0200","8902.00"]],
  "no_dollars_fp":  [["0.9300","6986.44"],  ["0.9400","7625.91"]] }

// orderbook_delta msg: one price level's size changes by delta_fp
{ "market_ticker": "KXITFMATCH-...", "market_id": "01a22e17-...",
  "clock": 29170243470, "side": "no",
  "price_dollars": "0.6100", "delta_fp": "695.00",
  "ts_ms": 1796078107977, "ts": "2026-11-30T22:35:07.977Z" }
```

Three things to note before building a book from these:

- **Prices and sizes are strings**, not numbers, and prices carry four decimal
  places. Parse, do not assume.
- **Sizes are fractional and deltas are signed** (`"-8.30"`). A book keyed on
  integer sizes will be wrong.
- `clock` is present on both and is the exchange clock, identical across
  connections, which is what makes dedup across several recorders possible.

**Fix.** `process_orderbook_response_dataframe` already read both spellings
correctly, so no package code was wrong — only the check and the hand-written
test fixtures, which used the legacy shape. The fixtures in
`test/runtests.jl` and in rung 5 of `stream_check.jl` are now the production
shape, so the next thing built on them is built against reality.

### 4.9 `/markets` returns thousands of multivariate parlays first

**Symptom.** Ranking open markets by volume to find a liquid one picked
`KXMVECROSSCATEGORY-S2026...`, a parlay whose order book is empty. Filtering
those out client-side then failed with *"every two-sided market was a
multivariate parlay"* — across the first 2,000 rows, **every single one** was
`KXMVE`.

**Cause.** Two facts combining. The spec states `/markets` sorts by creation
time, newest first, and parlays are generated constantly, so the newest several
thousand markets are nothing else. And a parlay reports a volume, a bid and an
ask while still quoting an empty book, so no client-side liquidity filter
rescues it.

**Fix.** `mve_filter = "exclude"` on the request. The spec's enum for that
parameter is exactly `['only', 'exclude']` — which is worth stating because the
package's own docstring for the field says only "how to treat multivariate event
markets" and does not list the values, so it had to be read from
`openapi.yaml` rather than guessed. With parlays excluded, 2,387 of 4,000 open
markets quote two-sided and the busiest is a genuine market.

**This is the same bug as the open `capture_fixtures.jl` item in §7**, and the
same fix should settle it: that script lands on illiquid markets for this
reason, not by bad luck.

---

## 5. Bugs in our own code and tooling

### 5.1 `wss://wss://external-api-ws.kalshi.com`

**Symptom.** One test failure, in `_derive_stream_url`. It was the single
failure out of 555 before the V2 trading work and the single failure out of 633
after it.

**Cause.** The scheme-stripping regex was `r"^https?://"`, which does not match
`wss://`. A base URL already using the websocket scheme kept it, so the
`startswith(host, "external-api-ws.")` branch never matched and the final
`return "wss://" * host` prepended a second scheme.

**Fix — applied** at `src/Utility.jl`. Strip any scheme, not just `http(s)`:

```julia
host = replace(String(base_url), r"^[A-Za-z][A-Za-z0-9+.\-]*://" => "");
```

Verified against six inputs — both REST hosts, both stream hosts, a trailing
slash, and a non-Kalshi host — plus idempotency on each. The suite is now
**653 passing, 0 failing**, green for the first time.

**The idempotency property is the real guard**, and it is now a test rather than
a one-off check: for every host, `_derive_stream_url` of its own output must
equal that output, must start with `wss://`, and must not contain `wss://wss://`.
A scheme-stripping bug of this shape cannot survive that assertion, whereas
checking two or three literal inputs is what let the original through.

**How this entry read for weeks, and the lesson.** It previously described the
fix in the past tense — "Verified against six inputs plus idempotency" — while
the broken regex sat in the source. See §6 rule 8. The entry was confident
enough that nobody re-ran the test.

### 5.2 `send(::Nothing, ::String)` warning from the stream

**Symptom.** A warning during streaming teardown.

**Cause.** `_check_sequence!` detected a gap and tried to request a snapshot
without checking that the socket still existed.

**Fix.** An early return before the request:

```julia
if (isnothing(ws) == true) return false; end
```

### 5.3 A regex rewrite corrupted a source file

**Symptom.** `scripts/capture_fixtures.jl` became syntactically invalid after an
automated edit, with statements run together on one line.

**Cause.** A regex substitution using `DOTALL` combined with whitespace
collapsing. `.` matched across newlines and swallowed the statement boundaries.

**Fix.** The file was rewritten by hand. **Rule that came out of it:** edit
Julia source by anchored line-range splice, or by exact-string replacement
verified to match exactly once — never by a regex that can span statements.
Every later edit in this project used an anchor-based approach with an assertion
that the anchor matched exactly once.

### 5.4 The verification tooling had its own bugs

Julia was not available in the environment where most of this code was written,
so correctness was checked with purpose-built Python linters: delimiter and
block balance, naming conventions, per-endpoint wiring, the UUID table, and
documentation coverage. Four bugs were found in those linters by deliberately
feeding them known-bad input:

1. The supertype check matched the indented copy of a declaration inside a
   docstring instead of the real declaration. Fixed by anchoring with `^` and
   `re.M`.
2. The docs-coverage regex dropped a trailing `!`, so `subscribe!` looked
   undocumented.
3. The balance checker could not track multi-line `"""` strings and miscounted
   anything containing one. Replaced with a real scanner.
4. A one-line `function name end` forward declaration was counted as
   unbalanced.

**The lesson is the method, not the bugs.** A linter that reports "no problems"
is worthless until it has been shown to catch a problem you planted. Negative-
testing the checker found more real issues than running it did.

### 5.5 Offline verification of arithmetic — *retired*

With no Julia runtime available, the fixed-point formatters and the YES/NO price
conversion were ported to Python and run against the same table the Julia tests
assert, including a sweep over all 9,999 four-decimal prices through the
`1 − P` path. This confirmed that float residue such as
`0.42000000000000004` is absorbed by the `isapprox` tolerance and formats to
`"0.4200"`.

**This workaround is retired.** Julia 1.12.7 is available in the current
environment and the sweep has been re-run natively against the real
implementation: all 9,999 four-decimal prices, all 9,999 complements through
`1.0 - p`, 100,000 counts, and every price again through the full
`_order_payload` buy-NO path. All round-trip exactly. The Python port is no
longer the authority for this and should not be consulted.

The companion hand-check, also run natively: `_order_from` builds its `Order`
with exactly as many positional arguments as the struct has fields, verified by
parsing a record that names all 20 fields distinctly and printing each one, so a
shifted argument would be visible rather than merely type-correct.

### 5.6 `ArgumentError: Unable to automatically determine remote for main repo`

**Symptom.** `julia --project=docs docs/make.jl` fails before building anything.

**Cause.** **The working tree is not a git repository.** Documenter resolves
source links from the git remote, and with no `.git` at all it cannot, so it
refuses rather than emitting broken links. Nothing to do with the docstrings.

**Fix.** For a local check of docstring coverage only, run `makedocs` with
`remotes = nothing` and no `deploydocs`, pointing `root` at a copy of
`docs/src`. The real build needs the repository under git — which it should be
anyway, see the note below.

**Diagnostic value.** This is worth distinguishing from a real docs failure.
Documenter here runs with `checkdocs = :exports` and
`warnonly = [:missing_docs]`, so a *new export with no `@docs` entry* is only a
warning, but a docstring claimed twice is a hard error. The scheme-level failure
above happens first and masks both.

### 5.7 The repository is not under version control

Not an error, but the reason several entries above are harder than they need to
be. The live working tree at `~/Desktop/cornell/kalshi/KalshiSDK.jl` has no
`.git`, so there is no diff to review before a large rewrite, no `git log`, no
blame, and no way to undo a bad edit. `~/Downloads/KalshiSDK.jl` is an older
snapshot that happened to be byte-identical for every file the V2 trading work
touched and served as the only fallback; that is luck, not a backup strategy.
`git init` here is the cheapest risk reduction available to this project.

### 5.8 The websocket stream, verified live

Not a bug — the record of what was actually proven, so the next person does not
re-litigate it or over-trust it.

`scripts/stream_check.jl` walks eleven rungs, the first five with no network, so
a failure localises the way `smoke.jl` does: if rung 5 passes and rung 7 fails,
the code is fine and it is the key, the clock, or the network. Run it with
`OBSERVE_SECONDS=...` to change the window, or pass a ticker to skip discovery.

**Result of a five-minute run against production**, on
`KXITFMATCH-26NOV30CASALC-ALC` (volume 58,447, two-sided):

| what | result |
| --- | --- |
| handshake | signed `/trade-api/ws/v2`, accepted, no 401 |
| subscriptions | `orderbook_delta` -> sid 2, `trade` -> sid 1 |
| snapshot | 1, carrying 91 price levels |
| deltas | 6,393 received; `seq` 1-6394, **all present** |
| trades | 206 received; `seq` 1-206, all present |
| gaps | **0** |
| reconnects | 0 (the snapshot count stayed at 1) |
| throughput | ~21 messages/second, sustained |
| shutdown | `stop!` returned and the task ended within 10 s |

The rung that matters most is 10: it rebuilds the `seq` run per `sid` from what
the callbacks actually received and **cross-checks it against the gap detector**,
failing if the two disagree. A gap the detector missed is far worse than a gap
it reported, and nothing else in the suite would catch that disagreement.

Two more rungs were added afterwards, and **both found real bugs** — which is
the argument for forcing failure paths rather than watching healthy ones:

- **Rung 11** induces a sequence gap on the live connection and fails unless a
  fresh snapshot actually comes back. It found §5.9: recovery was broken.
- **Rung 12** drops the connection by closing the underlying io mid-read, and
  fails unless the stream heals, resubscribes, gets a fresh snapshot, **and
  reports no spurious gap**. Testing it found §5.10, the credential leak.

**The reconnect result.** The stream heals without intervention, in 0.3-2.6 s
across runs. `isrunning` stays true, a new subscription is established, fresh
snapshots re-establish the book, and the deltas that follow are contiguous. The
key assertion is **zero gaps across the boundary**: a new connection's `seq`
restarts near 1, so if `_run_stream!` did not clear `last_seq` the restart would
read as an enormous backwards jump. It clears it, and the run proves it on live
numbering (connection 1 ended at seq 54, connection 2 resumed from 21, no gap
reported).

The reconnect also re-signs the handshake. That is not asserted directly, but a
successful reconnect implies it: the timestamp is inside the signature, so
reused headers would be rejected with a 401 rather than upgraded.

Note that snapshots consume `seq` on the subscription too — subscribing to 20
markets means the first delta arrives at about seq 21, not 1.

**What this still does not prove.** One market for a few minutes says nothing
about hundreds of markets for months, which is what the recorder will actually
do. `update_interval_ms = 0` was used throughout; the conflated settings
(`100`, `1000`) are what a many-market subscription will need, and under
conflation `clock` can decrease. Nothing here tests a reconnect *storm* — a
flapping connection, or the exchange refusing a reconnect — where the backoff
and its 30 s ceiling are what matter.

### 5.9 Gap recovery was silently broken: `code 12, "Exactly one subscription ID is required"`

**The most consequential bug found in this project so far**, and it was
invisible from the outside.

**Symptom.** None, until it was looked for. Gap *detection* worked perfectly —
the callback fired with the right `expected` and `received`. But the recovery
snapshot never arrived, so the local book would have stayed wrong **for the
entire life of the connection**, with nothing in the logs unless someone was
watching for the error message. For a recorder meant to run unattended for
months, this is the worst possible failure shape: silent, permanent, and
affecting exactly the data the study depends on.

**How it surfaced.** Forcing a gap deliberately. `_check_sequence!` was reached
by rewinding `stream.last_seq[sid]` on a live connection, which makes the next
genuine delta arrive with a jumped sequence number — indistinguishable to the
detector from lost messages. The gap was reported; the snapshot was not. The
stream carried an error message:

```text
Kalshi stream error  code = "12"  message = "Exactly one subscription ID is required"
```

**Cause.** `_request_snapshot!` put the subscription id at the **top level** of
the command, beside `cmd`:

```jsonc
// rejected
{"id": 4, "cmd": "update_subscription", "sid": 1,
 "params": {"action": "get_snapshot", "market_tickers": ["..."]}}
```

The documented shape puts it **inside `params`, as a `sids` array of exactly
one**:

```jsonc
// accepted
{"id": 4, "cmd": "update_subscription",
 "params": {"sids": [1], "action": "get_snapshot", "market_tickers": ["..."]}}
```

`_send_unsubscribe!` had this right all along (`params.sids = [sid]`), which is
what made the inconsistency easy to miss — two commands next to each other in
the same file, one correct.

**Fix.** Applied. Verified live: gap `1818 -> 1823` detected, recovery snapshot
`seq 1847` with 29 price levels arrived, and 1,806 further deltas followed
contiguously with no further gaps.

**Why it survived.** A websocket command is fire-and-forget. A rejected one
comes back only as an `error` message on the same stream the data flows down,
so a malformed command looks exactly like a working one until you assert on the
thing it was supposed to cause. Nothing in the test suite could see it, because
the suite never sent a command anywhere.

**What changed to stop a repeat.** The three commands are now built by pure
functions — `_subscribe_command`, `_unsubscribe_command`, `_snapshot_command` —
separate from the `_send_*!` that writes them to the socket, so the wire shape
is asserted offline without needing a connection. Rung 11 of
`scripts/stream_check.jl` additionally induces a gap against the live exchange
and **fails unless a fresh snapshot actually arrives**, which is the only check
that can catch a command the exchange has started rejecting.

**The general lesson, now rule 10 in §6.** Asserting that a request was *sent*
proves nothing. Assert on the effect.

### 5.10 The reconnect logged the API key on every disconnect

**Found while testing the reconnect path, not by looking for it.** Killing the
socket produced a reconnect warning containing the entire failed request:

```text
┌ Warning: Stream disconnected, reconnecting in 1.0s
│    GET /trade-api/ws/v2 HTTP/1.1
│    KALSHI-ACCESS-KEY: aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
│    KALSHI-ACCESS-SIGNATURE: EXAMPLEc2lnbmF0dXJlIHBsYWNlaG9sZGVyIG5vdCByZWFs...
```

**Cause.** `_run_stream!` handed the exception to the logger whole:
`@warn "..." exception = (exception, catch_backtrace())`. An
`HTTP.RequestError` renders **the request that failed, headers included**, and
the websocket handshake's headers are the credentials.

**Why it matters more here than it looks.** The recorder is designed to run
unattended for months and reconnects as a matter of course, so this writes the
access key into the log on every disconnection — potentially thousands of
times. Log files get shipped, shared, tailed in terminals, and pasted into bug
reports. The package already had [`hidesignature`](@ref) precisely because "the
headers prove the request came from the holder of your private key", and this
path went straight around it.

**Fix.** Applied. A new private `_redact_credentials` renders the exception to
text and replaces the credential header values, so the warning keeps its
diagnostics — the error type, the host, the path, the timestamp, the
backtrace — and loses the secrets:

```text
KALSHI-ACCESS-KEY: <key>
KALSHI-ACCESS-SIGNATURE: <signature>
KALSHI-ACCESS-TIMESTAMP: 1796087287877      <- kept: not secret, and useful for skew
```

`hidesignature` handles headers held as a list; this handles text that has
already been rendered, which is the only form available inside a `catch`.

**Verified** by forcing the exception branch on a live connection and grepping
the log: the placeholders are present and no raw key or signature appears. A
unit test asserts the same against the exact rendered text observed here.

**Worth noting for anything else that logs an exception.** Any `@warn`/`@error`
that passes an `HTTP` exception to the logger has this problem. The two other
sites were checked: the `KalshiError` branch in `_run_stream!` logs a
`KalshiError`, which carries only status, code, message and body, and
`_http_call!` does not log the request. Only the reconnect path was affected.

### 5.11 The recorder, and what a day of data actually costs

`src/Recorder.jl`, `scripts/record.jl` and `scripts/watchdog.jl` now exist.
They were on the open-work list unwritten, which meant "record for a day" was a
build task, not a run task.

**Storage decision, made and worth not relitigating.** Messages are written
as newline-delimited JSON, one hourly file, gzipped on rotation. The message
body is kept whole and nothing is parsed into columns. The line is the parsed
message written out again, so its key order and spacing are ours and not the
exchange's. Arrow versus Parquet was the blocking question
and it is the wrong one to block on: past order books are unrecoverable, so
every day spent settling a schema is a day permanently lost, while converting
raw JSONL to Arrow afterwards is an ordinary local transform. Raw capture is the
decision that can be revisited; a missing day is not.

**No new dependency.** Compression shells out to `/usr/bin/gzip` rather than
linking CodecZlib. A fabricated UUID has already cost this project two sessions
(§1.1), and that is a poor trade for a library call when `gzip` is on the PATH.

**Measured on a 90-second live run**, one liquid market at
`update_interval_ms = 0`:

| | |
| --- | --- |
| messages | 469 (448 deltas, 20 trades, 1 snapshot) |
| raw size | 388 bytes per message |
| compression | **11.8x** |
| rate | 5.2 messages/second |
| projected | 0.17 GB/day raw, **0.015 GB/day gzipped** |

A busier market measured 21 messages/second earlier (§5.8), so call it
0.05-0.06 GB/day gzipped per active market. At one or two markets this disk
holds years of recording; the constraint only bites at tens of markets, which
is what `update_interval_ms = 100` is for.

**Three things the design is deliberate about.**

- The **event log is flushed on every write and the data log is not.** A crash takes its last buffered messages, which is an accepted loss bounded by the heartbeat interval. The one line that must survive is the event explaining why it died.
- The **heartbeat is written to a temporary name and moved into place.** A move within a directory is atomic, so the watchdog reads either the old beat or the new one, never a half-written file that looks like a dead recorder.
- **`kill` or `kill -INT`, never `kill -9`.** A plain kill or an interrupt closes the open hour and hands it to `gzip`. A `kill -9` loses the lines written since the last heartbeat and leaves the open hour as an uncompressed `.jsonl` file, which the next run in the same hour appends to. How the clean shutdown works, and the two ways it did not, are in §5.12.

**The watchdog distinguishes finished from dead**, which took a second pass.
Its first version reported a cleanly stopped recorder as `UNHEALTHY` with two
problems, one of them ("alive but its stream is not running") simply wrong for
that case. A watchdog that cries wolf gets ignored, so it now reads the event
log for a shutdown event and only alarms when the heartbeat went cold *without*
one. Both paths were then tested, per §6 rule 10: a clean finish reports
`HEALTHY` and exits 0, and a simulated death — heartbeat backdated 900 s, the
shutdown event removed — reports `UNHEALTHY` and exits 1, so `cron` can act on
it.

**Not in `openapi.yaml`.** That file is REST only; it contains no
`update_subscription`, no `get_snapshot`, no `sids`. The websocket commands are
documented separately at `https://docs.kalshi.com/websockets/websocket-connection`
and `/websockets/orderbook-updates`. §6 rule 2 should be read as naming both.
Also from those pages, and worth knowing before building the book:

- `params.action` takes exactly `add_markets`, `delete_markets`, `get_snapshot`.
- `get_snapshot` given only a `market_id` is rejected with **code 14** — pass `market_tickers`.
- **A repeated `subscribe` does not resynchronise.** It is applied to the existing `sid` and returns no `subscribed` and no snapshot. The two documented recoveries are `get_snapshot`, or `unsubscribe` → wait for `unsubscribed` → `subscribe`.
- "Always replace your local book with a received snapshot before applying subsequent deltas for that market."
- A snapshot includes every change with a `clock` at or below its own; deltas after it on that connection have higher clocks. Under conflation (`update_interval_ms` of 100 or 1000) `clock` can decrease, so gap logic stays `seq`-based.

### 5.12 The review of 2026-12-11: what the demo exchange and a local server turned up

Every source file was read, and each claim was checked against the demo exchange
(read-only) or against a server on this machine. Each bug in this section has a
test in `test/runtests.jl` that failed before the fix. The tests that run the
stream and `api(...)` against a local server are new, and they are the reason
several of these bugs were found at all: the earlier tests called the helpers
one at a time and never ran the connection loop.

**Handlers that returned nothing, and looked healthy.**

- **The order book handler returned no rows for every market.** The REST response is now `{"orderbook_fp": {"yes_dollars": [...], "no_dollars": [...]}}`, and the handler looked under `orderbook` only. Rung 10 of the smoke test accepted the empty table as "normal for a quiet market", which is §6 rule 10 again. The `_orderbook_ladder` function now tries each spelling the exchange has used, and rung 10 fails when a market that quotes a bid returns no levels.
- **The batch and event candlestick handlers returned no rows, and the single-market handler left `ticker` missing.** The three endpoints wrap their candlesticks three different ways. The `_candlestick_groups` function reads all three.
- **The balance handler had an `available_balance` column the exchange does not send.** The columns are now `balance` and `portfolio_value`.
- **Timestamps lost their milliseconds, and a timestamp that did not parse threw.** The exchange sends microseconds, e.g. `2026-12-11T12:52:29.618388Z`. The `_as_datetime` function now keeps the milliseconds, moves an offset to UTC, and returns `missing` for text that is not a timestamp.

**The recorder could destroy data.**

- **A recorder stopped and started again inside one hour replaced the archive of the first run.** Both runs wrote `<label>-<hour>.jsonl`, and `gzip -f` compressed the second file over the first archive. The `gzip` command now runs without `-f`, and a run that finds an archive for its hour writes `<label>-<hour>-part2.jsonl`.
- **An interrupt (`Ctrl-C`) did not close the recording.** Julia ends a script on an interrupt without running any `catch` block, so the `catch` for `InterruptException` in `record!` only ever ran in the REPL. Two fixes were tried and failed, and both are worth knowing:
  1. A call to `Base.exit_on_sigint(false)` turns the interrupt into an exception, but Julia throws that exception into **whichever task is running**. When it landed inside HTTP.jl, the stream hung and the recorder ran on, deaf.
  2. An `atexit` function that called `stop!(recorder)` deadlocked. Julia runs an `atexit` function on top of the task the signal interrupted, so waiting for the task of the stream never ended, and the wait let the record loop wake into a half-closed recorder.

  What works: an `atexit` function that **only closes files and waits for nothing** (`_stop_at_exit!`). The same function runs on a plain `kill`, which the old code did not handle at all. A hangup signal still ends Julia with no shutdown, hence `nohup`.
- **An empty snapshot was logged as `market_settled`.** An empty snapshot also arrives for a market nobody has an order in. The event is now `empty_snapshot`, and its note says how to tell the two causes apart.
- **A recorder whose key was refused kept running.** The process stayed alive, the heartbeat stayed fresh, and nothing was recorded. The `record!` function now writes `stream_failed`, closes the files, and throws. The watchdog reported such a run as `HEALTHY`, because the run did write `stopped`; it now reads the events of the last run for a failure.

**The stream.**

- **A refused key reconnected forever.** HTTP.jl does not hand back the error that ended a connection. It wraps the error in an `HTTP.Exceptions.RequestError`, so `isa(exception, KalshiError)` was never true, and the status of a refused handshake is on `exception.request.response`, not on the error. The `_root_cause` and `_handshake_status` functions read both. A `401` or `403` at the handshake, an authentication error message, and a key that cannot sign now stop the stream, and the reason is in `stream.failure`.
- **A connection the exchange closed normally was reopened at once, 294 times in 4 seconds.** HTTP.jl reports a normal close by returning, with no error, and the wait before a reconnect sat in the `catch` block. The wait now follows every ended connection, and goes back to one second only after a connection has delivered a message.
- **A call to `stop!` waited out the reconnect delay**, up to 30 seconds. The delay is now made of sleeps of a tenth of a second.
- **A live `subscribe!` with a new channel and a new market subscribed only that channel on that market.** The `_subscription_plan` function sends the new channels on every market and the existing channels on the new markets.

**Trading.** None of this was sent to an exchange: no order was placed during the review.

- **A legacy order record for a sell was read as a buy.** The `_order_from` function copied the deprecated `side` and ignored `action`, so `amend` on such an order would have turned the sell into a buy. The `_legacy_outcome_side` function reads both.
- **An order edited after it was built was sent unchecked.** The order models are mutable. A NO order edited to `price = 42.0` went out as `-41.0000`. The `_order_payload` function now runs the checks of the constructor again.
- **A price of `1.0e-11` passed the check and was sent as `0.0000`**, and a count of `1.0e-9` as `0.00`.

**Requests.**

- **A cursor the exchange repeats would page forever.** The `api(...)` function now throws when a cursor comes back a second time.
- **A redirect was followed with the signature in its headers.** The request now passes `redirect = false`.
- **Merged `Dict` pages kept the cursor of a page already read**, and a handler that returned anything but a table, a `Dict`, or a `Vector` failed with a `MethodError` after every page had been downloaded.

**The smoke test passed 12 of 12 with a key the exchange refuses.** Every rung read public data. Rung 13 reads the balance (§2.4).

**A second pass over the fixes themselves** found these, each with a test:

- **The exit function left the last heartbeat saying `running = true`**, so after a plain `kill` the watchdog would in time report a recorder that died. The exit function now writes the heartbeat first.
- **A call to `stop!(stream)` never returned when the server accepted the connection and then said nothing.** The task of the stream sits inside the connection attempt, where nothing can end it. The `stop!` function now waits five seconds at most, and `start!` refuses to run a second loop until the old task has ended. The same refusal covers `stop!` then `start!` from inside a callback, which without it made 129 connections in 2.5 seconds.
- **A call to `stop!(recorder)` from another task made `record!` throw** "the stream stopped without reporting an error". The record loop now checks `recorder.running` when it wakes.
- **A run killed in the middle of a write left a line with no end, and the next run in that hour joined its first line onto the torn one.** The `_open_hour!` function now starts on a new line.
- **A repeated cursor on the last page that `max_pages` allows was handed back as the place to resume from**, and the cursor a download resumed from was not counted as followed.
- **An interrupt while `openssl` signed was reported as a bad key.**
- **Rung 10 of `scripts/stream_check.jl` compared missing messages with gap callbacks.** One jump that skips two messages is one callback, so the rung now counts jumps.

**Verified after the fixes.** The offline suite passes, 949 assertions. On the demo exchange: `scripts/smoke.jl` passes 13 of 13 and reads a live price level; the order book and all three candlestick handlers return rows with the ticker filled; `scripts/stream_check.jl` passes 13 of 13 with a 40-second watch, including an induced gap and a dropped connection that healed in 1.8 seconds.

**Not fixed.** A live `subscribe!` that the exchange rejects leaves the new ticker in `stream.market_tickers`, so a second `subscribe!` with the same ticker sends nothing until the next reconnect. The `_assert_count` check rejects a count above roughly 100 million contracts that has hundredths, because the check multiplies by 100 in `Float64`.

**Not verified.** The `scripts/capture_fixtures.jl` script was edited and parses, and was not run. The code of the authentication error message on the websocket, `9`, is our reading of Kalshi's table and has not been seen on a live connection.

### 5.13 The build refactor of 2026-12-11: every model is made with `build(...)`

**What changed.** Every endpoint model and both order models had a keyword
constructor that checked the required fields. Each model now has an empty
constructor only, and is made with `build(model, data::NamedTuple)`, the pattern
of the CHEME 5800 course code. A call such as
`MyKalshiGetMarketEndpointModel(; ticker = "M1")` is now
`build(MyKalshiGetMarketEndpointModel, (ticker = "M1",))`. This breaks every
notebook and script outside the repository that makes a model the old way: the
old call fails with a `MethodError`.

**Where the code is.** The `src/Types.jl` file holds the types. The
`src/Factory.jl` file holds, for each endpoint, one `_assert_endpoint` method,
one `build` method, and one `url` method.

- The `build` method refuses a key the model does not have, copies the data into the fields, and calls the `_assert_endpoint` method.
- The `_assert_endpoint` method holds every check on the values. To change a range or a list of allowed values, change it in the `_assert_endpoint` method of that endpoint and in the Fields list of the docstring of the type.
- The `url` method calls the `_assert_endpoint` method again, because the models are mutable and a field can be changed after the model was built. A model made with the empty constructor and never filled in is refused there too.
- The two `_assert_order` methods do the same job for the order models. The `build` method calls them, and so does `_order_payload` before an order is sent.

**Where the limits come from.** The ranges and the lists of allowed values were
taken from Kalshi's OpenAPI document, `https://docs.kalshi.com/openapi.yaml`,
version 3.40.0, read on 2026-12-11. All 43 endpoint models were compared with
that document field by field. One field was missing: `sort_by` on
`GET /portfolio/positions`, which is now a field of
`MyKalshiGetPositionsEndpointModel`.

**Why the checks are made here and not left to the exchange.** The demo exchange
was sent bad values, read-only, before the checks were written:

| value sent | what the demo exchange did |
| --- | --- |
| `limit = 5000`, `depth = 500`, `period_interval = 7` | `400`, with a message that names the field |
| `status = "opne"`, `settlement_status = "x"`, `start_ts` later than `end_ts` | `400 bad request`, with no field named |
| `mve_filter = "none"` | ignored the filter and returned rows |
| `limit = 0` | returned 100 rows |
| `min_close_ts` later than `max_close_ts`, `subaccount = -2` | returned no rows and no error |

The last three rows of the table are the dangerous ones: the request succeeds,
and the rows that come back are not the rows that were asked for.

**Decisions a maintainer will meet.**

- **A key the model does not have is refused.** A `NamedTuple` takes any key, so `(limt = 5,)` would otherwise build a model with no limit.
- **A `NamedTuple` with one key needs a comma**: `(ticker = "M1",)`. Julia reads `(ticker = "M1")` as the text `"M1"`. The `build` method for data that is not a `NamedTuple` throws an `ArgumentError` that says this.
- **A whole number is refused for a `Float64` field** (§3.4). A whole number is taken for an `Int64` field, and `true` is refused for every number.
- **A ticker or an order id that goes into the path is checked and escaped.** Before the refactor, a ticker of `A/B?x=1` or `../portfolio/balance` changed the path of the URL, and a blank ticker built `/markets/`.
- **A request body is checked for the keys the exchange requires.** The trading verbs build these bodies, so this check matters only for a body written by hand.

**A recorder sent Ctrl-C in its first seconds can hang.** This was found while
the refactor was tested, and it is not caused by the refactor. The test "Ctrl-C
and kill close the recording cleanly" failed once in a full run of the suite.
Run on its own 16 times, with the signal sent at the first heartbeat, the
recorder process did not exit 3 times. Stack samples of the stuck processes
(the macOS `sample` tool) show two causes, both inside Julia 1.12.7 on macOS:

- The signal arrived while the process was compiling a method. Julia runs the `atexit` functions on the thread that the signal interrupted, the exit function of the recorder needed a method compiled, and the compile waited for the compile that the signal had interrupted.
- The signal arrived while the process was looking up the stack trace of a failed connection. Julia prints a stack trace when a signal ends the process, and that second lookup waited for a lock that the interrupted lookup held.

Both need the signal to land while Julia is compiling or reading debug
information. A recorder does that in its first seconds, and after that only
when it runs a piece of code for the first time, e.g. at the first reconnect or
the first change of hour. The test now sends the signal after the second failed
connection, when the process has settled: 30 of 30 trials exited. The package
cannot fix the wait, because it is inside the
Julia runtime. A recorder that does not exit after Ctrl-C has to be ended with
`kill -9 <pid>`. Its last heartbeat then says `running = true`, so the watchdog
reports the recorder as one that died, and the data file of the open hour is
left uncompressed and complete up to the last flush.

**Verified after the refactor.** The offline suite passes, 1160 assertions, run
directly and through `Pkg.test()`. The `scripts/compile_check.jl` script passes
all seven layers. On the demo exchange, `scripts/smoke.jl` passes 13 of 13. The
documentation builds, and each `build` method is listed beside its model on the
pages under Endpoints.

**Not verified.** Rungs 1 to 8 of `scripts/stream_check.jl` pass on the demo
exchange: the socket connects, authenticates, subscribes, and delivers an order
book snapshot. Rung 9 failed three times, with watches of 30, 120, and 300
seconds, because no delta arrived on the market that rung 6 chose
(`KXSCOTTISHPREM1HTOTAL-26DEC12DUUMIR-1`, volume 31), so rungs 10 to 13 did not
run. The stream code did not change in the refactor, and the same script passed
13 of 13 earlier the same day (§5.12). The `scripts/capture_fixtures.jl` script
was converted to `build(...)` and parses, and was not run.

**Not done.** At the time of this refactor the package covered 43 of the 147
operations in the OpenAPI document. §5.14 added the other 104. The order models
cannot set `cancel_order_on_pause` or `exchange_index`, and `amend` cannot set
`client_order_id`, `updated_client_order_id`, or `expiration_time`.

### 5.14 Full coverage of 2026-12-11: a model for each of the 147 operations

**What changed.** The package had a model for 43 of the 147 operations in
Kalshi's OpenAPI document, `https://docs.kalshi.com/openapi.yaml`, version
3.40.0. The package now has a model for each of the 147 operations. The 104 new
models cover order groups, take-profit and stop-loss brackets, subaccounts and
transfers, requests for quotes (RFQs), RFQ batches, block trades, API keys and
the API usage tier, milestones and live data, structured targets, multivariate
event collections, the weather, concert, and flight markets, incentive
programs, and the endpoints of a futures commission merchant (FCM).

**Where the code is.** Each new endpoint has the same four pieces as the first
43: a type in `src/Types.jl`, and an `_assert_endpoint` method, a `build`
method, and a `url` method in `src/Factory.jl`. Five things are new:

- Five abstract types: `AbstractKalshiLiveDataEndpointModel`, which is under `AbstractKalshiMarketDataEndpointModel`, and `AbstractKalshiCommunicationsEndpointModel`, `AbstractKalshiMarketCreationEndpointModel`, `AbstractKalshiAccountEndpointModel`, and `AbstractKalshiFCMEndpointModel`, which are under `AbstractKalshiEndpointModel`.
- A new model that sends a JSON body holds each key of the body as a typed field, so the `build` method checks each key. The `_request_body` method of the model, beside its `url` method in `src/Factory.jl`, builds the body from the fields. The order endpoints still hold the whole body in a `payload` field, and so does `MyKalshiCreateOrderWithExitTriggerEndpointModel`, which `submit(client, order; exit_trigger = ...)` builds.
- The `_http_method` methods in `src/Network.jl` list the 52 models that write, and the `_is_paginated` methods list the 30 models that return pages.
- The `test/operations.jl` file holds one row for each operation: the HTTP method, the path, the model, and a value for each required key. The test suite checks the method and the URL of every model against its row, and `scripts/compile_check.jl` builds every row.
- The documentation has seven new pages under Endpoints, and new rows on the Exchange, Events and series, Portfolio, and Order endpoints pages.

**Which endpoints write.** Until this change, the seven order endpoints were the
only endpoints that wrote. Now 52 endpoints write: they place and cancel orders,
accept quotes and block trades, move money between subaccounts and exchange
instances, create and delete API keys, and create markets. Every model under
`AbstractKalshiMarketDataEndpointModel` still reads, and the test "the write
endpoints are the 52 that the document lists, and none is market data" holds
that rule.

**What the exchange does that the code had to handle.**

- A list in the query string is a repeated key, `ids=a&ids=b`. The `_query_string` function repeats the key for a field that holds a list.
- Two models from before this change sent a list as one comma separated text, and the exchange read the text as one value. On the demo exchange, `GET /markets/orderbooks?tickers=A,B` returned one order book, and `tickers=A&tickers=B` returned two. The `forecast_percentile_history` endpoint answered `percentiles=2500,5000,7500` with a `400`, "Invalid format for parameter percentiles". The `tickers` field of `MyKalshiGetMarketOrderbooksEndpointModel` is now a `Vector{String}`, and the `percentiles` field of `MyKalshiGetEventForecastPercentilesHistoryEndpointModel` is now a `Vector{Int64}` of values from `0` to `9999`. Code that passed text to either field now gets an `ArgumentError`. The other comma separated fields, such as `tickers` on `GET /markets`, are text in Kalshi's document and are unchanged.
- The `GET /incentive_programs` endpoint returns its cursor under `next_cursor`, and every other paginated endpoint returns it under `cursor`. The `_next_cursor` function reads `cursor` first, and then `next_cursor`.
- Several write endpoints answer `204` with no body. The `process_generic_response_dataframe` handler returns an empty `DataFrame` for an empty body.
- The `GET /communications/quotes` endpoint answers `403` unless the request sets `user_filter = "self"` or `rfq_user_filter = "self"`.
- The six read endpoints under `/fcm`, and `GET /portfolio/summary/total_resting_order_value`, answer `403`, `permission_denied`, for an account that is not an FCM member.

**How the 104 models were written.** A script read the OpenAPI document and a
hand-written table of descriptions, and wrote the types, the methods, the
documentation pages, and `test/operations.jl`. The script is not in the
repository: the files in `src/` are the source, and they are edited by hand
from here on. To add an operation that Kalshi adds later: add the type to
`src/Types.jl`; add the `_assert_endpoint`, `build`, and `url` methods to
`src/Factory.jl`, and a `_request_body` method when the operation sends a body;
add an `_http_method` line to `src/Network.jl` when the operation writes, and an
`_is_paginated` line when the operation returns a cursor; export the type from
`src/KalshiSDK.jl`; add a row and the three `@docs` entries to the page under
`docs/src/endpoints/`; and add a row to `test/operations.jl`. The test "the
table of operations holds every model once" fails until the row is there.

**Verified.** The offline suite passes, 2762 assertions, run directly and
through `Pkg.test()`. The `scripts/compile_check.jl` script passes all seven
layers and builds all 147 models. The fields of the 147 models were compared
with the OpenAPI document: 457 parameters and body keys, each with its type and
whether it is required, and no difference. The example in the docstring of every
`build` method and every `url` method runs. The documentation builds.

On the demo exchange, read-only: 44 of the 59 new read endpoints answered `200`.
Of the other 15, seven answered `403` because the account is not an FCM member,
seven answered `404` because the demo account has nothing for the endpoint to
return (no order group, no transfer, no bracket on a position, no quote for
either of the two endpoints that return one quote, no best quote on the RFQ
batch that was tried, and no live data for the event that was tried), and `GET /flight_disruption_markets/flights` answered `503`. The
`api` function followed `next_cursor` through three pages of incentive programs
and returned 30 distinct programs. `MyKalshiGetMarketOrderbooksEndpointModel`
returned three order books for three tickers.

**Not verified.** None of the 45 new write endpoints was sent to an exchange,
because each of them moves money, commits to a trade, creates or deletes a key,
or creates a market. Their HTTP method, path, and body were checked against the
OpenAPI document, and five of them were sent to a server on this machine in the
test suite, one of them through the `exit_trigger` keyword of `submit`. The
demo exchange answered the repeated `percentiles` key with a different `400`,
`bad_request`, on each of 40 events, and no request for forecast percentiles
answered `200`. The repeated key follows the OpenAPI document and is not
confirmed by a response.

**Not done.** Three of the new endpoints have a handler of their own
(`GET /fcm/orders`, `GET /fcm/fills`, and `GET /fcm/positions` reuse the
handlers for orders, fills, and positions). The other 101 use
`process_generic_response_dataframe`. `MyKalshiGetConcertsEndpointModel` reads
one page for each call, because the endpoint pages by page number and has no
cursor. The documentation build warns that the Portfolio, Order endpoints, and
Requests for quotes pages are over 100 KiB.

### 5.15 The MCP server of 2026-12-11: an AI assistant calls the SDK

**What changed.** The `kalshi-mcp/` folder holds a Model Context Protocol (MCP)
server. An AI assistant, Claude Code or the Codex command-line tool, starts the
server as a subprocess and calls its 26 tools to download market data, to read
the account, to submit, cancel, amend, and decrease orders, and to move money
between exchange instances. Kalshi has an MCP connector of its own, at
`https://api.elections.kalshi.com/mcp`. That connector reads markets and the
portfolio on the production exchange only: it places no orders, moves no money,
and returns no bulk data, which is why this server exists.

**Where the code is.** The server is a module, `KalshiMCP`, that is not a
package: `kalshi-mcp/server.jl` includes it and runs with the environment of
this repository. It has no dependency of its own. The setup is in
`kalshi-mcp/README.md`.

- `src/Server.jl` is the protocol: JSON-RPC over the standard input and output, one message on each line, with no MCP library. It answers `initialize` (protocol version 2025-06-18), `server/discover` (2026-07-28), `ping`, `tools/list`, and `tools/call`.
- `src/Endpoints.jl` reads the endpoints from the SDK when the server starts: the exported subtypes of `AbstractKalshiEndpointModel`, their fields, and the description of each field from the docstring of the model. An endpoint model that is added to the SDK is offered by the server with no change to the server. The docstring of a new model must name its path in the sentence "Endpoint model for the Kalshi `GET /path` endpoint." and describe each field in its Fields list, or the server stops at startup with an error that names the model.
- `src/Calls.jl` holds the two ways a tool calls Kalshi: `_read_table(...)` for a read and `_send_write(...)` for a write.
- `src/catalog/` holds the tools, one file for each area.
- The `read_endpoint` and `write_endpoint` tools reach every endpoint. The `read_endpoint` tool refuses an endpoint that writes, so a host that is allowed to call it without asking cannot change the account through it.

**What the server reads from the SDK that the SDK does not export.**
`KalshiSDK._http_method(...)`, `KalshiSDK._is_paginated(...)`, and
`KalshiSDK._fixed_point_dollars(...)`. A test in `test/mcp.jl` calls each one,
so a rename fails that test.

**Rules the server follows, each with a test.**

- The server signs requests, so `load_server_configuration(...)` refuses a `base_url` that is not `KALSHI_DEMO_BASE_URL` or `KALSHI_PRODUCTION_BASE_URL`. Apart from that check, the server does not treat the two exchanges differently.
- The key id and the path of the private key are replaced by placeholders in every result and every error. A private key that `GenerateApiKey` returns is saved to a file with mode `600`, and the result holds the path of the file.
- An order or a transfer gets its `client_order_id` or `client_transfer_id` before the request is sent. When the answer never arrives (a network failure, or a status of `500` or more), the tool returns an error that starts with `OUTCOME UNKNOWN` and names the identifier. A refusal of the exchange, a status from `400` to `499`, is an ordinary error.
- An order tool returns the receipt of the exchange and, under `order`, a read of the order that the tool makes after the request. The reason is the order that was placed and canceled on the demo exchange on 2026-12-11, one YES contract at `0.01`: the answer to the new order held the order id and the counts and no status or price, the answer to the cancel held the order id and `reduced_by` only, and a read straight after the cancel still returned `resting`. The tool makes up to three reads, half a second apart: it reads again when the exchange answers `404 not_found`, and after a cancel it reads again while the order still reads as `resting`. A read that fails for any other reason is not repeated, and the result then says that the request was sent and that the order is not verified.
- A long table comes back in blocks of at most `300` rows and at most `50000` characters of JSON. The `first_row` argument starts the next block, and the cursor of the next page of Kalshi comes with the last block of a page, so no row is skipped.

**Two changes to the SDK.** The markets table has a new last column,
`exchange_index`, the exchange instance a market trades on, because an order
needs funds on that instance: on 2026-12-11 the demo exchange refused an order
on a market with `exchange_index = 3` with `404 insufficient_shard_balance`,
while the account held its mock funds on instance `0`. The
`process_generic_response_dataframe` handler returns an empty table for a
response that holds nothing but empty lists and a cursor, such as
`{"settlements": [], "cursor": ""}`. Before, that response gave one row whose
`settlements` cell was the text `[]`.

**What went wrong on the way.**

- `Pkg.test()` runs the tests with a load path that holds the test environment only. `import UUIDs` in the server failed there, because `UUIDs` is not a dependency of the package, and passed when `test/runtests.jl` was run directly. The server now makes its version 4 UUID from `rand(UInt128)` and `Base.UUID`. The test that starts `kalshi-mcp/server.jl` as a subprocess failed for the same reason: the subprocess inherited `JULIA_LOAD_PATH` and could not load `Pkg`. The test removes `JULIA_LOAD_PATH` and `JULIA_PROJECT` from the environment of the subprocess. Run the suite both ways before trusting it.
- The first order that `submit_order` placed on the demo exchange came back with `verified = false`. The exchange accepted the order, and the read that the tool made straight after answered `404 not_found`; a read of the resting orders a moment later showed the order. The tool made one read after a new order at that time, and three after a cancel. The tool now reads again after a `404 not_found`, and the second order came back with `verified = true`. The offline tests could not show this delay, because the server on this machine that stands in for the exchange answers a read at once.
- The tests of pull request 2 failed on Julia `1.13.5` and passed on Julia `1.10` and `1.12`: `MethodError: no method matching doc(::Type{...})`. The server read the docstring of each endpoint model with `Docs.doc(...)`. From Julia `1.13` on, that function has a method only when the `REPL` package is loaded, and neither the server nor `Pkg.test()` loads it. The `_docstring_text(...)` function in `kalshi-mcp/src/Endpoints.jl` now reads the text of the docstring from the documentation table of the module, `Base.Docs.meta(...)`, and the `_docstring_lines(...)` function puts each paragraph and each list item on one line. The path, the summary, and the field descriptions of the 147 endpoints are the same text as before. The automatic tests on GitHub run Julia `1.10` and the newest release, so a local run on one Julia version does not stand in for them.
- `api(client, model)` for `MyKalshiGetEventEndpointModel` returns the markets of the event and not the event, because the generic handler returns the longest list of records in the response. The `get_event` tool reads the JSON of the response and returns both. The SDK still has no handler for the single event.

**Verified.** The offline suite passes, 7269 of 7269, run directly and through
`Pkg.test()` on Julia `1.12.7`, and through `Pkg.test()` on Julia `1.10.12` and
`1.13.5`; 4498 of those tests are in `test/mcp.jl`. One test builds each of
the 147 models from JSON arguments through `read_endpoint` or `write_endpoint`
and checks the method, the path, and the body of the request against the model.
Eleven guards were each broken on purpose, and a test failed for each one.
`scripts/compile_check.jl` and the documentation build exit `0`. On the demo
exchange, the server was started as a host starts it, and each of the 20 tools
that do not write was called at least once. The key id and the path of the
private key appeared nowhere in the output of the server. Two orders went
through `submit_order` and `cancel_order` on the demo exchange, each a
post-only buy of one YES contract at `0.01` on
`KXESOCCERGAME-26DEC112026BRUKDORA-TIE`. Each order read as `resting` after the
submit and as `canceled` after the cancel, and the balance stayed at `100.00`
with no position.

**Not verified.** Four tools that write have not been called against an
exchange: `amend_order`, `decrease_order`, `transfer_between_instances`, and
`write_endpoint` were called against a server on this machine only. The server
has not been connected to Claude Code or to Codex in a live session. The
sentence in the tool descriptions that a repeated `client_order_id` or
`client_transfer_id` is taken once by the exchange follows the docstrings of
the SDK and Kalshi's documentation, and is not confirmed by a response.

**Not done.** The websocket stream and the recorder have no tool. A download
keeps every page in memory until the CSV file is written.

---

## 6. Process rules that came out of all this

1. **Never write a package UUID from memory.** Copy it from the dependency's own
   `Project.toml`.
2. **Never infer Kalshi semantics from a field name.** Read
   `https://docs.kalshi.com/openapi.yaml` (~505 KB; fetch it in ranges).
   Several fields mean something other than they look like.
3. **When two parts of a spec seem to disagree, resolve it before writing
   code.** Both passages are usually true and describe the same thing from
   different ends.
4. **Edit source by anchored splice, not by regex that can span statements.**
5. **Negative-test every checker** before trusting a clean report from it.
6. **Fix the lowest-numbered smoke-test failure first.** A later rung cannot be
   trusted while an earlier one is broken.
7. **Use a read-only API key for everything that is not trading.** It is a
   stronger guarantee against an accidental order than any check in Julia.
8. **Never trust a past-tense "Fix" in this log without checking the code.**
   §5.1 described its fix as applied and verified for weeks while the broken
   regex sat in `src/Utility.jl`. An entry for a fix that is written but not
   applied must say so and carry **[open]**, because a confident entry stops
   anyone from looking. Run the failing test, do not read about it.
9. **Record judgment calls next to the bug that forced them.** §4.3 and §4.5
   each note a decision that looks wrong at a glance and is not, so the next
   person does not "fix" it back. A decision recorded only in a task file
   disappears when that file is deleted.
10. **Assert on the effect, never on the attempt.** §5.9 sent a malformed
    websocket command for as long as the code existed, because a rejected
    command is fire-and-forget: it comes back only as an error message on the
    same stream the data flows down. "The request was sent" is not a test.
    "The snapshot arrived" is.
11. **Force the failure path; do not wait for it.** §5.9 was found by rewinding
    a sequence counter to manufacture a gap on a live connection. Zero gaps in
    6,600 messages had looked like evidence the recovery worked, when it was
    only evidence that recovery had never been needed. Any recovery path worth
    having is worth triggering deliberately.
12. **Test the loop, not only its helpers.** Most of §5.12 was invisible to
    tests that called `_dispatch_message!` or `_open_hour!` one at a time. A
    server on this machine (`HTTP.serve!`, `HTTP.WebSockets.listen!`) costs a
    few lines and runs the real connection loop, the real pagination loop, and
    the real shutdown.
13. **An empty table is a result to explain, not a pass.** The order book
    handler returned no rows for months, and the smoke test called that normal.
    When a check can pass on nothing, give it a case where nothing is wrong.

---

## 7. Still open

- **[open] The UUID guard does not travel with the repository.** It lives in an
  external Python linter, so the single most expensive bug in this project has
  no regression test in the package itself. It should become a Julia test that
  asserts each `[deps]` UUID against a hard-coded verified table, so CI catches
  a bad UUID instead of a developer losing a day to it.

  **`CLAUDE.md` currently contradicts this**, stating that
  "`scripts/compile_check.jl` now guards the UUID table; keep that guard."
  There is no such guard in that script — all seven layers were read while
  updating layer 6 for V2. The instruction to *keep* a guard that does not
  exist is the reason nobody has written one. Fix the note or write the guard,
  and prefer writing the guard.
- **[open] The MCP server of §5.15 has not amended or decreased an order or
  moved money on an exchange, and has not been used from Claude Code or
  Codex.** The `submit_order` and `cancel_order` tools placed and canceled two
  orders on the demo exchange. The other write tools are tested against a
  server on this machine only. The check that settles them is a session on the
  demo exchange: amend and decrease one resting order, and move a small amount
  between two exchange instances.
- **[open] The 45 write endpoints added in §5.14 have never been sent to an
  exchange.** They are checked against Kalshi's OpenAPI document and against a
  local server only. The check that settles each one is a request on the demo
  exchange, which has not been made because each request changes the account.
- **[open] `scripts/capture_fixtures.jl` finds illiquid markets.** Market
  discovery returned `KXMVECROSSCATEGORY-...`, a provisional parlay with an
  empty order book, which makes for useless fixtures.

  **The cause is now known and the fix is one parameter** — see §4.9. It is not
  bad luck: `/markets` sorts newest-first and the newest thousands are all
  parlays, so `mve_filter = "exclude"` is what this script needs, plus a
  two-sided-quote check. `scripts/stream_check.jl` rung 6 does exactly this and
  can be copied. Still open only because `capture_fixtures.jl` has not been
  changed yet.
- **[open] The V2 trading rewrite is unverified against the live exchange.** The
  code is written and offline-green (§4.3): seven compile-check layers, 632
  passing assertions, and the arithmetic swept exhaustively in Julia (§5.5).
  None of that proves the exchange agrees. The check that settles it: submit a
  1-contract `buy`/`no` limit at a price that cannot fill, and confirm the
  returned `Order` has `book_side == "ask"` and the YES price the §4.4 table
  predicts. Do this on demo first, and check `base_url` in
  `conf/Configuration.toml` before you do: the template names the demo host.
  The same order would settle two more things §5.12 left open: what a sell
  comes back as, and what the batch create response wraps each order in.
  `_orders_handler` reads each entry of a batch response as an order record,
  and that shape has not been seen.
- **[open] The repository is not under git** (§5.7). No diff, no undo, no
  blame. It also blocks the real Documenter build (§5.6).
- **CLOSED: the gap-recovery path.** Forced deliberately and now verified live
  (§5.9) — and it was **broken**, which is why this mattered. Gap detection was
  fine; the recovery request was malformed and silently rejected, so a gapped
  book would never have resynchronised. Fixed, verified, and guarded by both an
  offline command-shape test and rung 11 of `scripts/stream_check.jl`.

- **CLOSED: the reconnect path.** Forced by closing the underlying io mid-read
  and now verified live (§5.8): the stream heals unattended, resubscribes, gets
  a fresh snapshot, and reports no spurious gap across the boundary. Testing it
  turned up §5.10, a credential leak into the log on every disconnect, now
  fixed. Guarded by rung 12 of `scripts/stream_check.jl`.

  A **reconnect storm** is now exercised offline, against a server on this
  machine (§5.12): a connection that is closed as soon as it opens is retried
  after one second, then two, and a refused key stops the stream. The 30 s
  ceiling itself has not been waited out in a test.
- **[open] Fixture capture has never been run to completion**, so the list of
  all-`missing` columns it would warn about is unknown. That list is the fastest
  way to find remaining instances of §4.1.
- **[open] No recording has run longer than 90 seconds.** The recorder works
  end-to-end (§5.11) but everything proven about it is short. A day or more is
  the next step, and the things that only appear over that span are: whether
  hourly rotation and gzip hold up across many hours, how often the connection
  actually drops in the wild, what the exchange does at market open and close,
  whether a market going dormant trips the watchdog's quiet check spuriously,
  and whether memory stays flat. Read `events.jsonl` and `stderr.log` afterwards
  rather than trusting the absence of complaints.
- **[open] Nothing converts raw JSONL to a columnar format yet.** That is the
  deferred half of the §5.11 storage decision, and it is deliberate — but the
  study's order-flow imbalance measure needs depth at the touch, so a reader
  that replays snapshot + deltas into a book is the real next piece of work.
  `samples/validation-90s/` holds a small real capture to develop it against —
  kept deliberately **outside** `recordings/`, so that a glob over a day's
  recording cannot quietly mix a 90-second test into the data.
