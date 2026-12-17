# Smoke Suites S3–S7: Browser and Curl Tier

Read when Phase 6B runs one of the suites S3–S7. `smoke-runner.md` resolves `browser_policy` first.

## Browser Driving

The runner uses `${CLAUDE_SKILL_DIR}/scripts/smoke-browser.mjs` — a thin wrapper around Playwright/Puppeteer.
It exposes one command per suite step:

```bash
node ${CLAUDE_SKILL_DIR}/scripts/smoke-browser.mjs <command> [options]
```

Auth is cookie-file based (there is no `--token` flag): `admin-login` saves the session
cookies with `--save-cookies=<file>`, and the S4–S6 commands re-load them via
`--admin-cookie-file=<file>`. Pass `--admin-path=/<frontName>` when the admin uses a custom
front name.

| Command | Purpose | Output |
|---------|---------|--------|
| `admin-login --url=…/admin --user=… --pass=… --save-cookies=admin.json` | Drive S3 + save session | `{ ok, status, adminPath, cookiesSaved, consoleErrors[] }` |
| `stores-config-walk --url=… --admin-cookie-file=admin.json --sections=a/b/c,d/e/f` | Drive S4 (loads sections; no field write) | per-section status |
| `grid --url=… --admin-cookie-file=admin.json --route=/{admin}/customer/index/index --filter='name:Smith'` | Drive S5 per grid | row count, `filterApplied` (no clear) |
| `visit --url=… --route=/path --click=#cta --screenshot=out.png` | Drive S6 per route | render status, console errors |
| `customer-flow --url=… --email=smoke+{uuid}@example.test --pass=…` | Drive S7 | each step result |
| `cleanup --url=… --admin-cookie-file=admin.json --customer-email=…` | S9 cleanup (navigates to grid; `deleted:false`) | best-effort note |

The wrapper:

- Captures `page.on('console')` errors (`error` and `pageerror` only — `warn`/`info` ignored).
- Captures any HTTP response with status >= 500 as a Critical finding.
- Captures uncaught JS exceptions as High findings.
- Saves a screenshot per command to `smoke/screenshots/run-{N}/{slug}.png`.
- Times out at 30s per page navigation; surfaces a finding rather than retrying silently.

## Tool selection at startup

```
if (npx playwright is available)        → Playwright (chromium, headless)
else if (npx puppeteer is available)    → Puppeteer
else                                    → exit 78 (unavailable)
```

Exit codes: `0` = pass, `1` = at least one finding, `78` = tool unavailable.

An exit `78` — or a run where `browser_policy == curl-only` before the script is even reached —
does **not** skip S3–S7. It routes them to the curl tier below, **and makes its coverage finding
mandatory even though the policy said `auto`**. The finding is gated on the curl tier having
run, not on the policy value, so an over-optimistic probe cannot silently buy back a full-
coverage claim.

## Degraded Curl Tier (S3–S7 without a browser)

Used whenever `browser_policy == curl-only`. What it asserts, what it deliberately does not
attempt, and the mandatory Medium `coverage` finding are defined in
`context/references/runtime-test-tooling.md` §Rule 5. The per-suite mapping:

| Suite | Under `auto` | Under `curl-only` |
|-------|--------------|-------------------|
| S3 Admin login | `admin-login` drives the form, asserts dashboard + no console error | `curl -s -o /dev/null -w '%{http_code}' "{base}/{adminPath}"` → expect 302 or 200. **No authentication attempted** (form key + mandatory 2FA). |
| S4 Stores → Configuration | walks each new/changed section | **Not covered** — needs an admin session. Named in the coverage finding. |
| S5 Admin grids | loads each grid, applies a filter | **Not covered** — needs an admin session. Named in the coverage finding. |
| S6 New / changed routes | render + click CTA + console errors | per admin route: expect 302 to login (proves registered, not 404/500). Per frontend route: expect non-5xx, plus the route's expected-marker grep when the task recorded one. |
| S7 Customer storefront flows | registers a throwaway customer, logs in, walks My Account | REST customer-token scenarios in S2 already prove auth works. Storefront pages: `GET` each, expect non-5xx. JS-driven cart and checkout are **not covered**. |

Example, per route:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -A 'magento2-smoke' "{base_url}{route}"
```

Store each raw response under `smoke/raw/S{n}/{slug}.txt` exactly as the browser tier stores
screenshots, so a failure is debuggable from the artefacts alone.

A 5xx here is **Critical**, identical to the browser tier — the tier is degraded in coverage,
not in severity. No screenshots are produced; the run report's screenshot section says
`none — curl tier` rather than being omitted.
