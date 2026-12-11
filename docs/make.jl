using Documenter
using KalshiSDK

DocMeta.setdocmeta!(KalshiSDK, :DocTestSetup, :(using KalshiSDK); recursive = true)

# The repository that hosts this package. Change these two together when the
# package moves, e.g. to github.com/varnerlab/kalshi-sdk: the canonical URL is
# where the built docs are served, and a wrong one sends the version selector
# and search engines to a site that is not there.
const GITHUB_REPO = "github.com/varnerlab/kalshi-sdk"
const CANONICAL_URL = "https://varnerlab.github.io/kalshi-sdk"

makedocs(;
    modules  = [KalshiSDK],
    sitename = "KalshiSDK.jl",
    authors  = "Cornell MEng Prediction Markets Team",
    repo     = "$(GITHUB_REPO).git",
    format   = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical  = CANONICAL_URL,
        edit_link  = "main",
        assets     = String[],
        repolink   = "https://$(GITHUB_REPO)",
    ),
    pages = [
        "Home"            => "index.md",
        "Getting Started" => "getting_started.md",
        "Endpoints"       => [
            "Exchange"                            => "endpoints/exchange.md",
            "Markets, order books, and trades"    => "endpoints/market.md",
            "Events and series"                   => "endpoints/events.md",
            "Historical archive"                  => "endpoints/historical.md",
            "Portfolio"                           => "endpoints/portfolio.md",
            "Order endpoints"                     => "endpoints/trading.md",
            "Requests for quotes"                 => "endpoints/communications.md",
            "RFQ batches"                         => "endpoints/rfqbatches.md",
            "Block trades"                        => "endpoints/blocktrades.md",
            "Markets made on request"             => "endpoints/creation.md",
            "Milestones and live data"            => "endpoints/livedata.md",
            "API keys and limits"                 => "endpoints/account.md",
            "FCM subtraders"                      => "endpoints/fcm.md",
        ],
        "Reference"       => [
            "Client"            => "api/client.md",
            "Reading data"      => "api/reading.md",
            "Response handlers" => "api/handlers.md",
            "Trading"           => "api/trading.md",
            "Streaming"         => "api/streaming.md",
            "Types and errors"  => "api/types.md",
        ],
    ],
    checkdocs = :exports,
    warnonly  = [:missing_docs],
)

deploydocs(;
    repo         = "$(GITHUB_REPO).git",
    devbranch    = "main",
    push_preview = true,
)
