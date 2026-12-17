# Tool Probe

Algorithm for resolving the `tools.*` map.

## Probe Recipe (per tool)

For each tool below, probe with the listed command. If exit 0 → record the resolved
command. If exit non-zero or command not found → record `null`.

| Tool key       | Probe                                                                 | Resolved value example      |
|----------------|-----------------------------------------------------------------------|-----------------------------|
| `phpcs`        | `[ -x vendor/bin/phpcs ] && vendor/bin/phpcs --version`               | `"vendor/bin/phpcs"`        |
| `phpstan`      | `[ -x vendor/bin/phpstan ] && vendor/bin/phpstan --version`           | `"vendor/bin/phpstan"`      |
| `phpunit`      | `[ -x vendor/bin/phpunit ] && vendor/bin/phpunit --version`           | `"vendor/bin/phpunit"`      |
| `phpmd`        | `[ -x vendor/bin/phpmd ] && vendor/bin/phpmd --version`               | `"vendor/bin/phpmd"`        |
| `rector`       | `[ -x vendor/bin/rector ] && vendor/bin/rector --version`             | `"vendor/bin/rector"`       |
| `psalm`        | `[ -x vendor/bin/psalm ] && vendor/bin/psalm --version`               | `"vendor/bin/psalm"`        |
| `php-cs-fixer` | `[ -x vendor/bin/php-cs-fixer ] && vendor/bin/php-cs-fixer --version` | `"vendor/bin/php-cs-fixer"` |
| `xmllint`      | `command -v xmllint && xmllint --version` (stderr)                    | `"xmllint"`                 |
| `composer`     | `command -v composer && composer --version`                           | `"composer"`                |
| `semgrep`      | `command -v semgrep && semgrep --version`                             | `"semgrep"`                 |
| `gitleaks`     | `command -v gitleaks && gitleaks version`                             | `"gitleaks"`                |
| `trufflehog`   | `command -v trufflehog && trufflehog --version`                       | `"trufflehog"`              |
| `node`         | `command -v node && node --version`                                   | `"node"`                    |
| `pa11y`        | `command -v pa11y && pa11y --version`                                 | `"pa11y"`                   |
| `gh`           | `command -v gh && gh --version`                                       | `"gh"`                      |
| `curl`         | `command -v curl && curl --version`                                   | `"curl"`                    |
| `magerun2`     | see "magerun2" below                                                  | `"n98-magerun2"`            |
| `headless_browser` | per backend: `npx --no-install <tool> --version` **and** `node -e "import('<tool>')"` must both succeed; playwright → puppeteer | `"playwright"` / `"puppeteer"` / `null` |

## Runner Awareness

Project-local `vendor/bin/*` tools are **layout- and runner-aware**. The bare host probe
(`[ -x vendor/bin/phpcs ]`) only works for a repo-root install run from the workspace root;
it misses a `src/` layout (where the tool is at `src/vendor/bin/phpcs`) and a Docker runner
(where the tool is at `vendor/bin/phpcs` relative to the container working dir, which is the
Magento root). Resolve in this order:

1. **Host path at the Magento root** — `[ -x {magento_root}/vendor/bin/phpcs ]`. Covers both
   `.` and `src/` layouts without spawning a container. Skipped for a recognised stack whose container does not
   share `vendor/` (`stack_profile.synced_paths`): a `vendor/` on the host is then an old copy, and a tool that
   only it has would not start in the container.
2. **Runner-relative probe** (only if step 1 misses or was skipped, and the runner is Docker, i.e. the tool
   lives inside the image, not on the host mount). This is the normal case for a stack that keeps `vendor/` in
   the container, such as docker-magento with its default mounts. All tools are asked in one call,
   `{runner} sh -c 'for t …; do [ -x vendor/bin/$t ] …'`, because a call into a container can take a second;
   a runner that does not answer it is asked tool by tool with `{runner} test -x vendor/bin/phpcs`. It needs a
   `composer.lock` on the host, or a recognised stack.

**Resolved value is always the bare relative `vendor/bin/<tool>`** (relative to the runner's
working dir = the Magento root) for runner-backed modes, or the host path
`{magento_root}/vendor/bin/<tool>` for bare mode. Do **not** store a runner-prefixed string —
consumers prefix `{runner}` themselves (e.g. deploy runs `{runner} vendor/bin/phpcs`), so a
prefixed value would double the runner.

## magerun2

Optional. The first hit counts: `vendor/bin/n98-magerun2` of the project, then `n98-magerun2`, `magerun2` or
`n98-magerun2.phar` on the PATH of the container, then an executable `bin/n98-magerun2.phar` in the Magento root of
the container (where `bin/n98-magerun2` of docker-magento puts it), then the same names on the PATH of the host. The
value has no runner prefix. `resolution_source["tools.magerun2"]` says where it is: `runner: vendor/bin`,
`runner: PATH`, `runner: bin`, `host: vendor/bin` or `host: PATH`.

Call it only through `scripts/magerun.sh`, which allows four read-only commands. Nothing depends on it.

## Headless Browser Probe

`headless_browser` records **which** driver is available, not just whether one is — consumers
pick their invocation from the value. `null` is a normal, expected result: browsers are not
assumed to exist in CI or sandboxed sessions, and every skill that would drive one has a `curl`
tier instead. See `context/references/runtime-test-tooling.md` for the policy that
consumes this field.

**Only Playwright and Puppeteer count.** A bare `google-chrome`, `chromium`, or
`chromium-browser` binary must never be reported here, however tempting: the only consumer,
`feature/scripts/smoke-browser.mjs`, can drive nothing else — its raw-CDP
rung was deleted because it fake-passed every suite. Reporting a browser on the strength of a
Chrome binary would resolve `browser_policy` to `auto`, suppress the mandatory
degraded-coverage finding, and let the curl tier run while the report claimed full coverage.
That is precisely the failure the policy exists to prevent, so the probe and the driver
enumerate the same two backends and nothing more.

**The CLI alone is not enough.** `smoke-browser.mjs` requires both that `npx <tool> --version`
works *and* that the module is importable, so the probe checks both and mirrors the driver
exactly. A globally-resolvable `playwright` binary with no importable module is common — an MCP
server install produces one — and reporting it would claim a backend the driver then refuses
at exit `78`, leaving the run report saying `auto` while the curl tier actually ran.

The probe never launches a browser and never installs one — `npx --no-install` is deliberate, so
a probe cannot pull a package down as a side effect. Each step is wrapped in `timeout 15` when
`timeout` is available, because a cold `npx` resolution can otherwise stall the whole context
resolution.

## Why Probe at All

Downstream skills are tool-opportunistic: missing tools are reported as skipped checks,
never as defects. Probing once at the start avoids each skill independently asking
"is phpstan installed?".

## Caching Note

`scripts/doctor.sh` explains for each missing tool why it is missing and how to get it.

Tool probes are part of the resolved context and live in the same cache file. The cache
is invalidated when `composer.lock` changes (which is when `vendor/bin/*` paths typically
appear or disappear).
