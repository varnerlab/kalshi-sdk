# Client

A [`KalshiClient`](@ref) holds the credentials and the hosts of one account.
Build one with [`load_client`](@ref) and pass it to [`url`](@ref), [`api`](@ref),
the trading verbs, and [`connect_market_stream`](@ref).

## How Kalshi authenticates

Kalshi does not carry a key in the query string. It issues a key identifier and
a private key, and every request carries a signature over

```
timestamp * METHOD * path
```

in three headers, where the path excludes the host and the query string. So a
request URL built by [`url`](@ref) holds nothing secret and is safe to print or
log; the signature rides in a header.

Two consequences are worth knowing before you debug a `401`:

- **The headers are rebuilt for every request.** The timestamp is inside the signed text, so a cached header dictionary stops working within seconds. This is handled for you, including across a websocket reconnect.
- **Your clock is part of the signature.** A system clock more than a few seconds out invalidates every request, and the only symptom is a bare `401`. If signing works and the call still fails, check the clock before you check the key.

Signing shells out to the `openssl` binary, which must be on your `PATH`.
Ed25519 and RSA-PSS keys are both supported, and the algorithm is detected from
the key file on the first signature and then cached on the client.

## The configuration file

```toml
[Credentials]
base_url = "https://external-api.demo.kalshi.co"
key_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
private_key_path = "~/.kalshi/demo_private_key.pem"
```

The file names the private key; it never contains it. Keep the PEM file outside
the repository, and keep `conf/Configuration.toml` out of git — the package's
`.gitignore` excludes both it and `*.pem`.

The `stream_url` key is optional: left out, it is derived from `base_url`, since Kalshi
serves the websocket from the same name with `-ws` added.

```@docs
KalshiClient
load_client
hidesignature
```

## The hosts

Develop against the demo exchange. Keys are environment specific — a demo key is
rejected by production — so moving hosts means changing `key_id` and
`private_key_path` at the same time as `base_url`.

```@docs
KALSHI_DEMO_BASE_URL
KALSHI_PRODUCTION_BASE_URL
KALSHI_DEMO_STREAM_URL
KALSHI_PRODUCTION_STREAM_URL
```
