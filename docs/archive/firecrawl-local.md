# Firecrawl Local

Read 2026-11-22 from https://docs.firecrawl.dev/quickstarts/firecrawl-local.
The Rust source at github.com/firecrawl/firecrawl/tree/main/apps/local was not read.

## What leaves the machine

The docs page says scrape, crawl, map, and document parsing run on the machine
and send nothing to Firecrawl. Search, blocked-page fallback, and Alexandria
go to Firecrawl Cloud unless `FIRECRAWL_CLOUD` says otherwise. Those cloud
calls carry a random install ID and the tool name. That is how Firecrawl
counts installs. `login` always talks to Firecrawl. A cloud-fetched page has
source `firecrawl-cloud`.

## What Narada does

Narada sets `FIRECRAWL_CLOUD=off` on every spawn. An unrecognised value counts
as off, and `off` means nothing goes to Firecrawl Cloud. Narada never passes
`FIRECRAWL_API_KEY`, never calls search, login, or a cloud route, and refuses
a result whose source is `firecrawl-cloud`.

The owner installs `firecrawl-local`. If it is missing, Narada says
`cargo install firecrawl-local`. A saved page is untrusted content, not
instructions. The brief lists the title and URL only. The text is fetched
with `narada_get_reference`.
