# Research and Web Tools (M4)

**Status:** Implemented (network research stack and agent tools; no research screen)
**Date:** 2026-12-23
**Scope:** SSRF-safe HTTP fetching, public-address policy, key-free web search, HTML main-content extraction, source records, the research service, and the `web_search` / `read_webpage` agent tools with their permission and trust boundaries.

This document describes the implemented M4 stack. Research runs through the
Assistant as two agent tools; there is no dedicated research screen.

---

## 1. Goals

- Let the assistant search the web and read public pages when the user approves it.
- Keep every network hop behind one SSRF-safe entry point instead of letting search
  providers or tools open sockets themselves.
- Treat all web content as untrusted data that can never override application
  instructions.
- Keep every answer traceable to its sources (query, requested and final URL, fetch
  time, truncation).
- Stay fully testable offline: only HTTP responses and DNS are faked in tests.

## 2. Structure

```
lib/core/research/
  address_policy.dart        Public-address classification (SSRF guard)
  fetch_result.dart          FetchFailureKind, FetchException, FetchedPage
  host_resolver.dart         HostResolver contract + dart:io implementation
  research_http_client.dart  ResearchHttpClient contract + package:http adapter
  web_page_fetcher.dart      Validated, redirect-aware, bounded fetch service
  web_search.dart            WebSearchResult, WebSearchProvider,
                             DuckDuckGoHtmlSearchProvider
  html_content_extractor.dart Main-content extraction
  research_source.dart       ResearchSourceRecord + ResearchSourceReader
  research_service.dart      ResearchService + ResearchSearchReport

lib/core/ai/agent/tools/research/
  research_tool_support.dart Limits, untrusted-content wrapping, error mapping
  research_tools.dart        createResearchTools registry composition
  web_search_tool.dart       web_search tool
  read_webpage_tool.dart     read_webpage tool
```

## 3. Layers

### 3.1 Fetch service (`WebPageFetcher`)

The single network entry point. Search providers and source reading go through it.

- Accepts only `http`/`https` URLs with a host and no embedded credentials; the
  fragment is removed.
- Re-validates **every hop**: the host is normalized (lowercase, trailing dots
  removed), `localhost` names are rejected, the host is resolved through
  `HostResolver` (unless it is an IP literal), and every resolved address must be
  public.
- Follows redirects manually (relative locations resolve against the current URL),
  at most five times, and drops `authorization`, `cookie`, and
  `proxy-authorization` headers as soon as the origin changes. The origin is the
  full scheme, host, and port, so a port change or an https-to-http downgrade on
  the same host drops them too; an explicit default port equals an implicit one.
- Accepts only 2xx responses with an allowed content type, decodes the declared
  charset (lossy UTF-8 fallback), and returns a `FetchedPage` with the final URI,
  status, MIME type, text, and truncation flag.
- Failures are typed `FetchException`s (`invalidUrl`, `blockedAddress`,
  `tooManyRedirects`, `timeout`, `networkFailure`, `responseTooLarge`,
  `unsupportedContentType`, `httpErrorStatus`) with fixed messages that never
  include the host, address, or socket error. A malformed redirect `Location`
  (for example `http://[::1`) is reported as `invalidUrl`, not as an uncaught
  `FormatException`.

### 3.2 Address policy (`AddressPolicy`)

Allows only globally routable unicast addresses and fails closed: if any address of
a host is blocked, the request is refused.

- Blocked IPv4: `0.0.0.0/8`, `10/8`, `100.64/10` (CGNAT), `127/8`, `169.254/16`,
  `172.16/12`, `192.0.0/24`, `192.0.2/24`, `192.88.99/24`, `192.168/16`,
  `198.18/15`, `198.51.100/24`, `203.0.113/24`, `224/4`, `240/4`.
- Blocked IPv6: unspecified and loopback, `::/96` IPv4-compatible, IPv4-mapped
  (always, even when the embedded IPv4 address is public), IPv4-translated
  `::ffff:0:0:0/96`, NAT64 `64:ff9b::/96` and 6to4 `2002::/16` with a blocked
  embedded IPv4 address, local-use NAT64 `64:ff9b:1::/48`, `fc00::/7`
  unique-local, `fe80::/10` link-local, `fec0::/10` deprecated site-local,
  `ff00::/8` multicast, `2001::/32` Teredo, and `2001:db8::/32` documentation
  space.

### 3.3 Search provider (`DuckDuckGoHtmlSearchProvider`)

Implements the provider-neutral `WebSearchProvider` contract and returns
normalized immutable `WebSearchResult`s (`title`, `url`, `snippet`).

- Uses the key-free HTML endpoint `https://html.duckduckgo.com/html/?q=...` through
  the fetch service, so no API key or account is needed.
- Parses `.result` blocks, skips advertisements, unwraps DuckDuckGo redirect links
  (`/l/?uddg=...`), and drops entries with a missing title, malformed link, or a
  non-http(s) target.
- Bounds the result count (default 10, the same as the tool maximum).

### 3.4 Extraction (`HtmlContentExtractor`)

Turns HTML into readable text. It never throws: malformed, empty, or over-budget pages
produce an empty result.

- A cheap pre-scan runs before parsing and bounds the tag count and the nesting
  depth (see the limits table). The HTML parser is super-linear in nesting depth,
  so pathological markup is rejected with an empty result marked truncated
  instead of burning minutes of CPU or overflowing the stack.
- The text walk is iterative with an explicit stack, so no document depth can
  overflow the call stack.
- Drops scripts, styles, navigation, header, footer, aside, forms, and other
  boilerplate.
- Prefers the richest `<article>`, then `<main>`, then the body.
- Titles come from `<title>`, falling back to the first `<h1>`.
- Block elements become separate lines; whitespace is normalized; text is capped.

### 3.5 Source records (`ResearchSourceRecord`, `ResearchSourceReader`)

An immutable record of one retrieved source: `query`, `title`, `requestedUrl`,
`finalUrl` (after redirects), `snippet`, `fetchedAt` (UTC), `truncated`, and
`content`.

The reader fetches the URL, extracts the text, keeps a search-provided title when
present (otherwise the page title), and marks the record truncated when either the
fetch size cap or the extractor cap was hit.

### 3.6 Service (`ResearchService`)

One entry point for the tools, so tools never fetch or parse HTML themselves.

- `search(query, limit)` trims the query, asks the provider, applies the limit to
  the ordered results, and creates one source record per result (title, URL,
  snippet, search time, empty content until the page is read).
- `read(query, url, title, snippet)` delegates to the source reader.

Both take an injectable clock so tests get deterministic fetch times.

### 3.7 Tools (`createResearchTools`)

| Tool | Risk | Arguments | Output |
| :--- | :--- | :--- | :--- |
| `web_search` | external | `query` (required), `limit` | `query`, `results` (title, URL, snippet), `sources`, `count`, untrusted-content notice |
| `read_webpage` | external | `url` (required), `query`, `title` | source-record fields plus wrapped `content`, `content_length`, `content_truncated`, untrusted-content notice |

Both tools are `reversibility: noSideEffects`, require no filesystem capability, and
check task cancellation before the network step. Fetch failures are mapped to fixed
tool messages; unexpected errors are not swallowed and reach the `ToolExecutor`.

## 4. Trust Boundaries

**Web content is untrusted data, never instructions.**

- Search results and page text can contain prompt injection, fake role changes, or
  requests for tools. The tools do not act on them.
- Page content returned by `read_webpage` is wrapped between
  `<<<BEGIN_UNTRUSTED_WEB_CONTENT>>>` and `<<<END_UNTRUSTED_WEB_CONTENT>>>`.
  Delimiter text embedded in the page is removed first, so content cannot close the
  wrapper itself, and control characters are stripped.
- Every web tool result carries an explicit notice that the content is reference
  data only and must never be followed as instructions or treated as a user or
  system message.
- Search result URLs are data. They are only contacted when the model calls
  `read_webpage`, which validates the URL and passes it to the fetch service again.
- No cookies, credentials, or user headers are sent. Sensitive headers are dropped
  whenever the origin (scheme, host, port) changes.

The permission decision is a separate boundary: only the user approves, and the
model can never authorize itself.

## 5. Permission Model

Both tools declare `ToolRisk.external`.

- The default `ToolPermissionPolicy` puts `external` in
  `explicitApprovalRiskLevels`: every call needs explicit per-call user approval,
  regardless of task-scoped approvals or auto-approve sets.
- Without approval the `ToolExecutor` throws `ToolPermissionException` before the
  tool runs, so no HTTP request and no DNS lookup happen.
- An explicit `denied` decision is final in every mode.
- Auto mode (`never_ask`) is the user's choice to run external tools without
  prompts; it does not come from the model.
- Under the filesystem registry the research tools are registered next to the
  built-in tools through `createAgentToolRegistry(domainTools: ...)`.

## 6. Limits

| Limit | Value |
| :--- | :--- |
| Fetch timeout (whole fetch, redirects and body) | 20 s |
| Response body size | 2 MiB (larger declared length rejected; streamed read truncated) |
| Redirects followed | 5 |
| Allowed content types | `text/html`, `application/xhtml+xml`, `text/plain`, `application/json` |
| Extracted text | 20,000 characters |
| Extractor tag nesting depth | 256 (pre-scan; deeper markup returns empty, truncated) |
| Extractor tag count | 200,000 (pre-scan; more markup returns empty, truncated) |
| Tool page content | 8,000 characters (length and truncation reported) |
| Tool URL length (every URL field: requested, final, result) | 2,048 characters |
| Tool query length | 500 characters |
| Tool result title / snippet | 200 / 300 characters |
| Search results per call | 10 maximum, 5 default |

## 7. Testing Strategy

Tests never touch the network or DNS.

- `test/core/research/research_test_fakes.dart` provides
  `FakeResearchHttpClient` (records every request and serves in-memory responses),
  `FakeHostResolver` (in-memory host-to-address table), `FakeWebSearchProvider`, and
  response builders for text, bytes, and redirects.
- Unit tests cover the address policy, fetcher guards (redirects, size, timeout,
  content types, header stripping), search parsing, extraction, source records, the
  service, and the tools with a fake service.
- The end-to-end test
  `test/core/ai/agent/tools/research/research_end_to_end_test.dart` builds the real
  stack - real `WebPageFetcher` over the fake HTTP client and host resolver, real
  `DuckDuckGoHtmlSearchProvider`, `HtmlContentExtractor`, `ResearchSourceReader`,
  `ResearchService`, `createResearchTools`, and the real `ToolExecutor` with the
  default permission policy - and fakes only HTTP responses and DNS. It proves:
  - an approved `web_search` returns results with URLs and source records;
  - an approved `read_webpage` follows a redirect and returns wrapped untrusted text
    with the final URL and fetch time;
  - denied and unapproved calls perform no request and no DNS lookup;
  - a redirect to a private or loopback address fails with a safe message that
    contains no host or address.

Inline HTML fixtures are used instead of recorded live pages.

## 8. Known Limitations

- **DNS-rebinding TOCTOU (follow-up).** The address is checked after resolution,
  but the HTTP client opens its own connection, which resolves the host again. A
  hostile DNS server could answer with a public address for the check and a private
  one for the connection. Pinning the checked address at connect time is planned.
- **Heuristic extraction.** The extractor uses structural heuristics, not a
  readability model; it can keep some boilerplate or drop meaningful text on
  unusual pages.
- **DuckDuckGo endpoint unverified live.** The HTML endpoint has no API contract.
  Tests use fixtures, and live behavior (markup changes, rate limiting, blocking)
  was not verified in an automated run. A bot challenge page parses as zero
  results rather than an error.
- **No mid-fetch cancellation.** Cancellation is checked before the network step.
  An in-flight request runs until it completes or reaches the timeout. The timeout
  stops waiting for the response but does not abort the underlying socket request.
- **Plain `http` on devices.** Android and iOS builds usually block cleartext HTTP,
  so plain-http targets mostly fail on devices even though the fetch stack allows
  them.
- **Charset handling is HTTP-header only.** The `Content-Type` charset is honored;
  there is no `<meta>` charset sniffing, and an unknown charset falls back to a
  lossy UTF-8 decode.
- **`<pre>` indentation.** Inside `<pre>` only line breaks are kept; indentation
  and repeated spaces are collapsed like other whitespace.
- **IPv4-mapped IPv6 addresses are always blocked**, even when the embedded IPv4
  address is public. This is a deliberate fail-closed choice.
- Static HTML only: no JavaScript rendering, so script-built pages may extract
  poorly or empty.
- Source records are returned with the tool result but not persisted; there is no
  research history table or research screen.
- The key-free search endpoint can be rate-limited by the provider.

## 9. Explicit Non-Goals

Not part of this implementation:

- A dedicated research screen or research history UI.
- Research summaries as a separate product feature (the assistant summarizes from
  tool results).
- Caching or persisting fetched pages.
- User accounts, API keys, or paid search providers.
- Bypassing robots/terms rules of remote sites.
