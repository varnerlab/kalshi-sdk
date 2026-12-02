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

**Cause.** Usually **clock skew**. The timestamp is inside the signed text
(`timestamp + METHOD + path`), so a system clock more than a few seconds off the
exchange produces a signature the exchange computes differently. The second
candidate is a read-only key being used for a write.

**Fix.** Enable NTP. Rung 7 of `scripts/smoke.jl` exists for this: it compares
the system clock against the exchange's `Date` header and fails with the measured
skew if it exceeds 10 seconds.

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
**verbatim** as newline-delimited JSON, one hourly file, gzipped on rotation.
Nothing is parsed into columns. Arrow versus Parquet was the blocking question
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
- **`kill -INT`, never `kill -9`.** An interrupt closes and compresses the open hour; a hard kill loses the final gzip block.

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
  predicts. Do this on demo first, and note that `conf/Configuration.toml` is
  production by default.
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

  Still unexercised is a **reconnect storm** — a flapping connection, or the
  exchange refusing the reconnect — where the exponential backoff and its 30 s
  ceiling are the behaviour under test rather than the single happy reconnect.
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
