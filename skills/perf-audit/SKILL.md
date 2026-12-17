---
name: perf-audit
version: 1.4.1
description: >-
  Performance audit of a Magento 2 module or site: N+1 queries, caching, indexers, queues,
  expensive plugins. Use for slowness or a pre-launch performance check. Static, optional runtime
  checks, ranked findings. Only a quick look at slow queries: debug.
---

# Magento 2 Performance Audit

Static analysis (N+1 patterns, missing cache identities, expensive plugins) with optional
runtime inspection (indexer status, cache hit rates, slow queries, queue backlog).

## Core Rules

- **Static-first.** Default pass uses only the source tree — no runtime, no Magento CLI
  required.
- **Runtime is opt-in.** Phase 3 runs only when the user passes `--runtime`. Requests go to a store only for the
  pages the user names with `--url`: never add a page or guess an address.
- **Severity by impact at scale.** A 50ms ViewModel call in a non-storefront context is
  Low; an N+1 query in checkout is High.
- **Concrete recommendation.** Every finding includes the specific replacement pattern,
  not "improve performance."
- **JSON + SARIF.** Same shape as `review`.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Note presence of Magento CLI, Redis CLI, DB CLI, Blackfire.

### Phase 1 — Scope

- Single module → static analysis only by default; runtime opt-in.
- Multiple modules → static analysis across all; runtime opt-in.
- Site-wide → static across all custom modules + runtime checks.

### Phase 2 — Static Pass

Per `references/perf-checklist.md`:

| Check | Pattern |
|-------|---------|
| N+1 in foreach | Repository / Factory call inside loop body |
| Full-collection load | `getCollection()` without `addFieldToFilter` / `setPageSize` |
| Expensive constructor work | DB / HTTP / external call in `__construct` |
| Missing cache identity | Block subclass without `getIdentities()` |
| Page kept out of the full-page cache | `<block cacheable="false">` in storefront layout XML; no-cache headers in a block, view model, observer or plugin |
| Missing cache lifetime | Block subclass without `getCacheLifetime()` |
| `around` plugin on hot path | Catalog / Quote / Order method intercepted |
| Synchronous external HTTP in storefront | Curl / Client in Block, ViewModel, Resolver |
| Cron job without batch | `foreach ($collection as $item)` in cron with no `setPageSize` |
| Queue consumer without batch | Single-message processing pattern |
| Plugin without `sortOrder` | Order-sensitive plugin chain |

`${CLAUDE_SKILL_DIR}/scripts/static-perf.sh <module-path>` prints these findings as a JSON array. The Phase 5 script
runs it again and saves it, so run it alone only to look first. Before you recommend a fix, read
`references/n-plus-one-patterns.md` for an N+1 finding or `references/caching-rules.md` for a cache finding.

With `--scope=site` the script also scans the themes in `app/design`. Modules and themes below `vendor/` are scanned
only when they are the target, so a clean site scan says nothing about them. Files it could not read are in
`scanner_errors`: report them as not scanned.

### Phase 3 — Runtime Pass (Opt-in)

Only if user authorizes. The `{magento_cli}` rows also need the Magento CLI:

| Check | Command |
|-------|---------|
| Indexer status | `{magento_cli} indexer:status` |
| Indexer mode | `{magento_cli} indexer:show-mode` |
| Pending cron | DB query on `cron_schedule` |
| Queue backlog | `{magento_cli} queue:consumers:list` + RabbitMQ stats |
| Cache type status | `{magento_cli} cache:status` |
| Slow queries | MySQL slow log — resolve the path via `SHOW VARIABLES LIKE 'slow_query_log_file'`; only when `slow_query_log` is ON. How to reach the database and the log: `debug/references/slow-query-patterns.md` |
| Redis hit rate | Redis `INFO stats`: `redis-cli` of the host, else PHP behind `{ctx.runner}` asks the cache server of `app/etc/env.php` |
| Pages served from the full-page cache | `fpc-probe.sh`, only for the pages in `--url` |

`${CLAUDE_SKILL_DIR}/scripts/runtime-checks.sh` automates the tool-based probes (indexer,
cache, queue, Redis) and emits them as findings. The DB (pending cron) and slow-log
rows are run manually when their source is reachable — the script does not emit a
`slow_query` finding, so do not claim a slow-query result unless the slow log was actually
read.

`${CLAUDE_SKILL_DIR}/scripts/fpc-probe.sh <url>[,<url>…]` requests each page without cookies and reads
`X-Magento-Cache-Debug`. A page with no finding and no line on stderr answered `HIT`. Redirects, errors and a missing
header are "not judged", never "cached". Phase 5 runs it, so run it alone only to look first.

Read `references/indexer-health.md` or `references/queue-health.md` to judge an indexer or a backlog.

### Phase 4 — Optional: Blackfire / Tideways Integration

If `BLACKFIRE_*` env vars or `~/.blackfire.ini` present, read `references/blackfire-integration.md`, then:
- Prompt user to run a profiled URL.
- Parse Blackfire profile JSON.
- Surface top 10 hotspots with file:line references.

### Phase 5 — Report

1. **JSON and SARIF**, by the script. It runs the static scan, and the runtime probes with `INCLUDE_RUNTIME=1`.
   Set `FPC_URLS` only for `--url`, in single quotes (a `'` in a URL is `%27`):

   ```bash
   TARGET_MODULE=<Vendor_Module|site> TARGET_PATH=<path> SCOPE=<module|site> \
   SCAN_ROOT={ctx.module_dir} INCLUDE_RUNTIME=<0|1> FPC_URLS='<urls>' DOCS_ROOT=<output_root> \
   bash ${CLAUDE_SKILL_DIR}/scripts/build-findings.sh > /dev/null
   ```

   It saves the `.json` and the `.sarif` file and prints the path on stderr: `INFO: emit-json: wrote {path}`. Standard
   output repeats the whole JSON, so it is dropped here. Exit 0: saved, findings or not. Any other code: no usable report,
   read the message.
2. **Markdown**, written by you under the printed base name, ranked by impact, with concrete
   recommendations. Sample:

   ```markdown
   ### High — Catalog\Block\Category::getProducts() N+1 on store frontend

   Impact: Each category page render triggers 1+N queries (N = product count).
   Evidence: src/app/code/Acme/Catalog/Block/Category.php:47
   Recommendation: Use addAttributeToSelect(['name','price']) before iteration; or use
   the CollectionProcessor pattern.
   Verification: Re-render the page with debug toolbar; query count should drop from
   1+N to 1.
   ```

## Execution Mode

Default: **auto**: `agents` when the context-budget hook attached a note, else `inline`. Flags, the user's words and
`{ctx.execution_mode}` come first, in that order.

In `agents` mode the judgement passes go to the read-only `reviewer` agent with the dimension **Performance/operations** and
`model: "sonnet"`, and this skill owns synthesis; read `context/references/execution-modes.md` before you dispatch. The
scanner scripts run as scripts in both modes. Name the mode in the report.

## Severity

Use the shared five-point scale (`context/references/severity.md`) with the
performance-specific calibration anchors, the storefront-vs-admin bias, and the
profile-backed severity bands in `references/severity-perf.md`.

## Inputs

```
/perf-audit [--module=<Vendor>_<Module>[,…]] [--runtime [--url=<url>[,<url>…]]]
            [--scope=module|site] [--format=markdown|json|sarif] [--agents|--inline] [--docs-root=<path>]
```

Bare module names, separated by spaces, mean the same as `--module=`.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

Flags:
- `--runtime` — opt in to runtime checks (Phase 3, 4)
- `--url=<url>[,<url>…]` — with `--runtime`: ask the store whether these public pages come from the full-page cache,
  at most 10. A local store with its own certificate needs `FPC_INSECURE=1` in front of the Phase 5 command
- `--scope=site` — audit all custom modules + runtime
- `--format=markdown|json|sarif` — what to print; the saved files do not change
- `--docs-root=<path>` — where reports go, see `{output_root}` in Outputs

## Outputs

```
{output_root}/audits/{Vendor}_{Module}-perf-{date}.{json,sarif,md}   # module
{output_root}/audits/perf-{scope}-{date}.{json,sarif,md}             # site
```
`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/perf-checklist.md` — Phase 2: the full check list.
- `references/n-plus-one-patterns.md` — Phase 2, for an N+1 finding: patterns and fixes.
- `references/caching-rules.md` — Phase 2, for a cache finding: identity, lifetime, tags, what decides the full-page cache.
- `references/indexer-health.md`, `references/queue-health.md` — Phase 3: how to read indexer modes and backlogs.
- `references/blackfire-integration.md` — Phase 4.
- `references/severity-perf.md` — Phase 5: severity anchors.
- `context/references/finding-shape.md` — only when you write findings of your own (manual or agent pass).

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/static-perf.sh` — static pattern scan over PHP and layout XML.
- `${CLAUDE_SKILL_DIR}/scripts/runtime-checks.sh` — bin/magento (indexer, cache, queue) and Redis probes.
- `${CLAUDE_SKILL_DIR}/scripts/fpc-probe.sh` — asks a store whether pages come from the full-page cache.
- `${CLAUDE_SKILL_DIR}/scripts/build-findings.sh` — runs them and saves JSON and SARIF (Phase 5).

## Acceptance Criteria

- Runs without Magento CLI; produces static report only.
- Runtime checks gracefully degrade when tools are missing.
- No request goes to a store without `--runtime` and `--url`.
- Top-10 findings are actionable with `file:line` + recommendation.
- JSON output usable in CI for trend detection.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| (none for findings — output is the deliverable) | |
