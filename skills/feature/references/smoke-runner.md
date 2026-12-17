# Smoke Runner

How Phase 6B actually executes — environment probe, REST invocation, browser driving, and
graceful fallbacks. This file is the **only** source of truth for the smoke runner; do not
hardcode runner choices in `SKILL.md`.

---

## 1. Environment Probe (S1)

Run once at the start of Phase 6B. Record every result in `.docs/{FeatureName}/smoke/baseline.txt`.
Never assume a tool exists; degrade explicitly.

| Probe | How to detect | If missing |
|-------|---------------|------------|
| Base URL | `CLAUDE.md` line `Base URL:` → else `{magento} config:show web/secure/base_url` → else ask | Halt 6B with "no base URL — smoke cannot run". |
| Admin URL fragment | `{runner} php -r "echo (require 'app/etc/env.php')['backend']['frontName'] ?? 'admin';"`. Behind a container runner the path has no root prefix. With bare PHP in a `src/` layout it is `{ctx.magento_root}/app/etc/env.php` | Default `/admin` and warn. Pass it to the browser driver as `--admin-path=/<frontName>`. |
| Admin user | `CLAUDE.md` line `Smoke admin user:` → else env `M2_SMOKE_ADMIN_USER` → else prompt once | Halt S3 only; other suites continue. |
| Admin password | env `M2_SMOKE_ADMIN_PASS` → else prompt once (echo suppressed). **Do NOT read the password from `CLAUDE.md`** — that file is committed; a password there leaks into version control. (A `Smoke admin pass:` line in CLAUDE.md, if present, must be ignored and the user warned.) | Halt S3 only. |
| HTTP client | `{ctx.tools.curl}` (resolved by `context`) → fallback `{runner} php -r "echo function_exists('curl_init') ? 'php' : 'no';"` | Skip S2; record explicit limitation. |
| Headless browser | `{ctx.tools.headless_browser}` (resolved by `context`) | **Not an error.** Sets `browser_policy = curl-only`; S3–S7 run the degraded curl tier (§3). |
| Node | `node --version` | Skip browser-dependent suites. |
| jq | `jq --version` | Optional — fall back to raw JSON in report. |

`${CLAUDE_SKILL_DIR}/scripts/smoke-browser.mjs` implements the Playwright → Puppeteer ladder
itself and picks the first available at startup; the probe above only records **which** one
context resolved, so the run report is honest about what drove the browser suites.

There is no third rung. A bare `google-chrome` / `chromium` binary cannot drive these suites —
the raw-CDP path that used one was deleted for fake-passing — so a machine with Chrome but no
Playwright/Puppeteer resolves to `curl-only`.

### Production guard

After resolving `Base URL`, run the production heuristic from `smoke-test-guide.md` §Data Hygiene.
If the URL looks like production AND `CLAUDE.md` does **not** contain
`Allow smoke on production: true`, halt 6B with:

> Base URL `{url}` looks like production. Smoke runs create and delete data; refusing to run.
> To override, add `Allow smoke on production: true` to CLAUDE.md.

### 1.1 Browser policy for this run

Resolve `browser_policy` (`auto` | `curl-only`) before S2. The precedence table, the exact
prompt phrasings that select `curl-only`, and the rule against caching the value are defined
once in `context/references/runtime-test-tooling.md` — do not restate them here.

Record the outcome in `baseline.txt` and in the run report:

```
browser_policy: curl-only
reason: prompt directive ("do not use browser")
```

Under `curl-only`:

- S2 (REST) and S8 (error signals) run **in full** — they never used a browser.
- S3–S7 run the degraded curl tier (§3) instead of `smoke-browser.mjs`.
- S9 must emit the mandatory Medium `coverage` finding defined by the shared policy.

`auto` is the only other value; there is no way to force a browser for REST (Rule 1 of the
shared policy is absolute).

---

## 2. REST Invocation (S2)

For each REST scenario in `scenarios.md`, the runner:

1. Resolves an auth token according to the scenario's `Auth` column:
   - `admin token` → POST `/V1/integration/admin/token` with admin user/pass; cache token for the run.
   - `customer token` → POST `/V1/integration/customer/token` with the throwaway customer
     created in S7. If S7 has not run yet, create the customer inline as part of S2 prep.
   - `none` → no Authorization header.
   - `wrong ACL` → use the customer token (or an integration token with no admin ACL).
2. Builds the request: method + URL (`{base}/rest{route}`) + body (read from scenarios.md sample).
3. Executes via `curl --silent --show-error --include` (or PHP cURL fallback).
4. Parses status line and body; matches against the scenario's `Expect status` + `Expect body match`
   (the latter is a JSONPath-style expression; jq is preferred when available, regex fallback otherwise).
5. Writes the actual status into the `Actual` column and pass/fail into the `Pass` column.
6. Stores the raw request/response under `smoke/raw/S2/{scenario-id}.txt` so failures are debuggable.

Auth tokens are stored only in memory; never written to baseline.txt or any file.

---

## 3. Admin and Storefront Suites (S3–S7)

Read `references/smoke-browser-suites.md` when the run has one of these suites: the commands of the browser
driver, its exit codes, and the degraded curl tier that replaces it under `curl-only` or on exit `78`. A
missing browser never skips a suite.

---

## 4. Error-Signal Diff (S8)

Implemented by `${CLAUDE_SKILL_DIR}/scripts/smoke-baseline.sh` (S1) and
`${CLAUDE_SKILL_DIR}/scripts/smoke-tail-since.sh` (S8). Three signal sources — `exception.log`,
every other `var/log/*.log`, and `var/report/**` — because Magento writes failures to all three
and two of them never touch `exception.log`. Run the scripts, do not read them. On exit `0` nothing more is
needed. **On any other exit code read `references/error-signal-baseline.md` before you classify a signal**:
level policy, attribution rules, all exit codes, allowlist, and how a fixed signal stays in the diff.

Both scripts read `{ctx.magento_root}/var` on the host. With a stack profile whose `synced_paths` cover neither
`var` nor `.`, the logs are only in the container: record S1 and S8 as not measurable, never as passed.

```bash
# S1 — capture. Second arg is {ctx.magento_root}; omit to auto-resolve. Prints 2 lines;
#      VERBOSE=1 adds the root/size/timestamp echo (it is all in the baseline file anyway).
bash ${CLAUDE_SKILL_DIR}/scripts/smoke-baseline.sh .docs/{FeatureName}/smoke/baseline.txt {ctx.magento_root}

# S8 — diff. --namespace takes every module the feature owns (comma-separated); it is what
# separates "the feature broke this" (Critical, gating) from background noise (Medium, recorded).
bash ${CLAUDE_SKILL_DIR}/scripts/smoke-tail-since.sh \
    .docs/{FeatureName}/smoke/baseline.txt \
    .docs/{FeatureName}/smoke/raw/S8/exception-diff.log \
    --json=.docs/{FeatureName}/smoke/raw/S8/signals.json \
    --namespace={Vendor}_{Module}[,{Vendor}_{Other}] \
    --surfaces=cron,queue \
    --allowlist=.docs/{FeatureName}/smoke/allowlist.txt
```

Artefacts: `exception-diff.log` (unchanged legacy path), `logs/{name}.diff` per other log that
grew, `reports/{name}.json` per new/refreshed report file, and `signals.json` — the file S9
reads. Every finding in `signals.json` carries `severity`, `gating`, `category`, `attributed`,
`occurrences` and a stable `signature`; S9 copies them into `findings.md` keyed by that signature.

Exit codes drive the iteration verdict: `1` = gating signal, 6B fails · `4` = non-gating signals
only, iteration may pass · `0` = clean · `5` = **degraded scan** (python3 missing or a
pre-manifest baseline): only `exception.log` was checked, so record a Medium coverage finding and
say so in the run report — a `5` is not a pass.

Before S8, write the `Smoke exception ignore:` patterns from `CLAUDE.md` to
`smoke/allowlist.txt` (one Python `re` pattern per line) so the run is reproducible from its own artefacts.

The baseline file persists across iterations within the same run, so iteration 2's S8 still
diffs against iteration 1's S1 baseline — i.e. signals created by iteration 1's fix attempts are
not "forgiven". This is intentional; `findings.md` carries the resolved/unresolved memory.

---

## 5. Runner Composition

```mermaid
flowchart TD
    A[S1 baseline & probe] --> B{Probe OK?}
    B -- No --> H([Halt 6B with limitations])
    B -- Yes --> C[S2 REST scenarios]
    C --> D[S3 Admin login]
    D --> E[S4 Stores Config walk]
    E --> F[S5 Admin grids]
    F --> G[S6 New/changed routes]
    G --> I[S7 Customer flows]
    I --> J[S8 Error-signal diff]
    J --> K[S9 Triage and report]
```

Suites S2–S7 run sequentially (not parallel) — they share auth state and would race on the
error-signal baseline. Within a suite, individual scenarios may parallelise as long as the
runner script supports it; the default browser wrapper runs serially for predictability.

---

## 6. Failure handling inside the runner

The runner does **not** retry on its own. A first failure is recorded and the next suite continues
so the user sees the full damage in one report. The skill — not the runner — decides whether the
overall iteration is a pass.

Two exceptions:

- Auth token requests in S2 may retry once on network timeout (Magento token endpoints are
  occasionally slow on cold start).
- Browser navigation may retry once on `net::ERR_CONNECTION_REFUSED` after a 5s wait (gives a
  just-deployed PHP-FPM time to warm up).

Both retries are logged in the run report so a flaky environment is visible.
