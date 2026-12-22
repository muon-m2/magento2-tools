# Configuration

How the toolkit learns about your project, how to correct it when detection isn't
enough, and how to plug its outputs into CI.

## The context resolver

`context` is the single source of truth every skill consults. Resolution
priority for each value:

1. explicit `CLAUDE.md` hint
2. file/composer probe (composer.json, `app/etc/config.php`, compose files, …)
3. tool probe (running containers, binaries on PATH / in `vendor/bin`)
4. ask the user

Never a silent guess: every resolved value records its origin in `resolution_source`,
and a missing tool is `null` rather than an invented path.

What gets resolved:

| Field | Meaning |
|-------|---------|
| `vendor` / `vendor_lower` | Vendor prefix for all generated code |
| `magento_root` / `module_dir` | Repo layout: `.` or `src`; where `app/code` lives |
| `edition` / `magento_version` | open-source / commerce / Commerce Cloud / Mage-OS + version |
| `php_version` / `php_constraint` / `framework_constraint` | For generated `composer.json` files |
| `runner` / `runner_kind` | Command prefix to reach PHP: `""` for bare host PHP, `docker compose exec …` for containers; kind = `bare` / `docker-compose` / `docker-exec` / `custom` / `null` (no PHP env) |
| `stack` / `stack_profile` | A recognised development stack, now only `docker-magento`, and what the skills need to work in it: services, shared paths, copy commands. Both `null` in any other project. See [docker-magento](#docker-magento-nothing-to-configure) |
| `magento_cli` / `composer` | Full `bin/magento` and composer invocations (null when unavailable — deploy aborts, others degrade) |
| `theme.frontend` / `theme.adminhtml` / `theme.chain` | Active theme (Luma / Hyva / Breeze / custom), with source, and its parents; drives frontend scaffolding |
| `tools.*` | Paths for phpcs, phpstan, phpunit, phpmd, rector, psalm, xmllint, semgrep, gitleaks, trufflehog, node, pa11y, magerun2, … |
| `execution_mode` | Project default for the findings/RCA family (`agents` / `inline` / `auto` / `null`), from `.claude/m2.json` |

### Cache

The JSON is cached at `.claude/.cache/context.json`. The cache key combines
the sha256 of `composer.lock`, `composer.json`, and `CLAUDE.md`; the resolver
short-circuits only when the key is byte-identical and the cache is fresh (default 24h).

- Force refresh: pass `--no-cache` or delete the cache file.
- Changing any override (env var, `m2.json`, `CLAUDE.md`) busts the cache automatically.
- Recommended: add `.claude/.cache/` to `.gitignore` — the cache is per-machine.

### Check the setup: doctor

`/magento2-tools:doctor` prints one page: which runner was chosen and why, where each tool was found or why it is
missing and how to get it, the age of the cache and what changed since, whether `.claude/m2.json` and `.claude/m2/` are
valid, and whether the hooks work. It changes nothing.

In CI, accept the problems of now once and fail only on new ones:

```bash
bash <plugin>/skills/context/scripts/doctor.sh --baseline   # writes .claude/m2/doctor-baseline.json, commit it
bash <plugin>/skills/context/scripts/doctor.sh --check      # exit 1 only for a problem that is not in it
```

Run both in the same environment: a laptop and a CI machine have different tools. Details:
[doctor.md](../skills/context/references/doctor.md).

### docker-magento: nothing to configure

A project made with [markshust/docker-magento](https://github.com/markshust/docker-magento) is recognised from its
files: `bin/clinotty` in the project root, and a `compose.yaml` (else `docker-compose.yml`) there that uses a
`markoshust/magento-*` image. It needs no `M2_*` variable, no `.claude/m2.json` and no line in `CLAUDE.md`. The context
then has `stack: "docker-magento"` and a `stack_profile` that the skills read.

What the plugin does in such a project:

| Topic | Behaviour |
|-------|-----------|
| Runner | `bin/clinotty`, the stack's own command for the `phpfpm` service, run from the project root. Without `-u`: the image has its own user. The Magento CLI is `bin/clinotty bin/magento` |
| Magento root | `src`, also while that folder holds little on the host |
| Shared files | The container shares only some paths with the host. With the default `compose.dev.yaml` these are `app/code`, `app/design`, `app/etc`, `composer.json`, `composer.lock`, `generated` and `var`. The plugin reads the list from the running container, so `compose.dev-linux.yaml`, which shares the whole root, is seen too |
| Files outside these paths | Whether a tool or a file is there, such as `vendor/bin/phpcs` or `bin/magento`, is asked in the container. A file that a skill writes outside the shared paths, such as a test config below `dev/tests/`, goes in with `bin/copytocontainer <path>`. A result comes back with `bin/copyfromcontainer <path>`. Module and theme code is written below `app/code` and `app/design`, which are shared |
| Xdebug and coverage | Run in the `phpfpm-xdebug` service. `phpfpm` has no Xdebug |
| Stopped containers | No runner (`runner_kind` is `null`), with the advice to run `bin/start`. PHP on the host does not take its place, and neither does a container of another project |

`/magento2-tools:doctor` names the stack and its PHP service, lists the shared paths with the two copy commands, and
reports stopped containers as a problem with `bin/start` as the fix.

The overrides work as everywhere: `M2_PHP_CONTAINER` or `php_container`, a `Runner:` or `Docker prefix:` line in
`CLAUDE.md`, and `M2_MAGENTO_ROOT` or `magento_root`. Leave out `Docker user:`. With it the runner becomes
`docker compose exec -T -u <user> phpfpm`, and `doctor` reports a user that the container does not have.

Limits:

- The containers must run. Start them with `bin/start`. The context notices by itself that they were started,
  stopped or started with other mounts, and is resolved again.
- The plugin copies single files and folders that it names. It never copies all of `vendor/` or the whole root by
  itself.
- `bin/setup` leaves a copy of `vendor/` on the host, which gets old after a `composer update` in the container. The
  plugin does not detect an old copy. When core or third-party code matters, as in a review or a plugin on a core
  class, refresh it first with `bin/copyfromcontainer vendor`.
- The PHP service must have the upstream name `phpfpm`.
- Integration and API tests need their config in the container. The plugin does not make a test database by itself.
  It offers `bin/setup-integration-tests` and asks first.

## Environment variables

Env vars win over `.claude/m2.json`:

| Variable | Default | Effect |
|----------|---------|--------|
| `M2_PHP_CONTAINER` | auto-detect | Name of the running PHP container. It wins over a `Runner:` line in `CLAUDE.md` and over detection. If it isn't running, `doctor` says so and detection goes on: the `CLAUDE.md` line, Compose, then name patterns, which take only a container that mounts this project or whose Compose project lives in it. |
| `M2_MAGENTO_ROOT` | auto-detect (`.` or `src`) | Magento root inside the repo. |
| `M2_CHECK_TIMEOUT` | `60` | Seconds that `doctor`, the pending-work check of `deploy` and magerun2 wait for one command. |
| `M2_CACHE_TTL` | `86400` (24h) | Context cache TTL in seconds; `0` disables caching. |
| `MAGENTO2_FI_PER_TASK_COMMITS` | unset | `1` enables per-task git commits in `feature`. |
| `MAGENTO2_FI_TDD` | unset | `1` turns on **test-first (TDD) mode** in `feature`: behaviour-bearing `M*`/`X*` tasks are implemented test-first (write the failing test, watch it fail, then the minimal code). Off by default; `spike` mode always exempt. |
| `MAGENTO2_SMOKE_NO_BROWSER` | unset | `1` forces **curl-only** smoke testing: REST and error-signal suites run in full, admin/storefront suites run a degraded curl reachability tier and emit a Medium coverage finding. Use in CI where no headless browser is installed. Lowest-priority of the explicit switches — outranked by a prompt directive, the `--no-browser` flag, and `CLAUDE.md`'s `Smoke browser: off`. |
| `MAGENTO2_DEPLOY_NON_INTERACTIVE` | unset | `1` puts `deploy` in CI mode: approval prompts are skipped (pair it with `--yes`), production is still refused without `--i-know-what-im-doing`, JSON reports are emitted, and the run exits non-zero on any failure. |
| `M2_SMOKE_ADMIN_USER` | unset | Admin username for the `feature` smoke battery's authenticated admin suite. Consulted after the `CLAUDE.md` `Smoke admin user:` line and before prompting. |
| `M2_SMOKE_ADMIN_PASS` | unset | Admin password for the same suite. **Env or interactive prompt only** — the skills deliberately refuse to read a password from `CLAUDE.md`, which is a committed file. |
| `MAGENTO2_TOOLS_CTX_WARN` | `200000` | Context budget, in tokens, for the [context-budget hook](#context-budget-hook). Above it, starting a `/magento2-tools:…` command shows a `/clear` recommendation, and `auto` execution mode resolves to `agents`. `0` disables the hook. Set it in your shell or in `settings.json` `env` — the hook reads the environment Claude Code runs it in. |
| `VERBOSE` | unset | `1` (or the `--verbose` flag) restores per-item output from the scripts that are quiet by default: `module-create`'s `create-dirs.sh` and `verify-created.sh`, and `feature`'s `smoke-baseline.sh`. Warnings, errors and exit codes are identical either way. |
| `DOCS_ROOT` | `.docs` | Output root for artifact-writing **scripts**. Skills take the same value as `--docs-root={path}`. Because env vars do not persist between a skill's Bash calls, it is passed explicitly per invocation rather than exported once. |

## `.claude/m2.json`

The plugin's own override file. Commit it so the whole team shares the same settings:

```json
{
  "php_container": "my-php-container",
  "magento_root": "src",
  "execution_mode": "agents"
}
```

| Key | Effect |
|-----|--------|
| `php_container` | Name of the PHP container, when detection picks the wrong one or finds none |
| `magento_root` | Magento root inside the repo (`.` or `src`) when the layout probe is wrong |
| `execution_mode` | `"agents"`, `"inline"` or `"auto"` — the project default for the findings/RCA family (see [Execution modes](#execution-modes-agents-inline-auto)) |

All three are resolved by `context` and folded into its cache key, so editing this file
takes effect on the next skill run without manual cache busting. An unrecognised
`execution_mode` resolves to `null` with the reason recorded in `resolution_source`
rather than being guessed at.

> This is **not** Claude Code's `.claude/settings.json`. The plugin never parses that
> file, and Claude Code accepts unknown keys in it silently — a plugin setting placed
> there would do nothing, with no error to tell you.

## `.claude/m2/` house rules

Optional files for what `m2.json` cannot express. Commit them.

| Path | Effect |
|------|--------|
| `.claude/m2/rules.md` | House rules in prose. Generators follow them and `review` checks them |
| `.claude/m2/templates/{skill}/{file}` | Used in place of the plugin template with the same file name |
| `.claude/m2/themes/{family}.json`, `{Vendor}_{Theme}.json` | Corrects what the plugin knows about your storefront theme, such as its build command. See below |
| `.claude/m2/doctor-baseline.json` | Known setup problems, written by `doctor --baseline` |
| `.claude/m2/waivers.yml` | Waivers, see [Waivers](#waivers--docsfindingswaiversyml) |

They change what is generated or checked. They never skip an approval or a security check.

### Theme facts

`frontend`, `breeze-theme` and `a11y-audit` work from a small preset for the theme family: `luma`, `hyva`, `breeze`, or
`custom` for a theme on none of these bases. Put a file in `.claude/m2/themes/` to correct or extend it:

```json
{
  "family": "hyva",
  "css": { "build": ["npm --prefix app/design/frontend/Acme/store/web/tailwind run build"] },
  "avoid+": ["Magewire: not installed in this project"]
}
```

`hyva.json` applies to every Hyva theme, `Acme_store.json` only to the active theme `Acme/store`. `family` is for the
second kind, when the plugin does not recognise the base of your theme. A list replaces the preset's list; with `+`
after its name it is added. A file with a mistake stops the skill with the reason. All keys:
[theme-detection.md](../skills/context/references/theme-detection.md#theme-presets).

## Hyva's own skills

Hyva publishes skills for AI agents: [hyva-ai-tools](https://github.com/hyva-themes/hyva-ai-tools). There is nothing to
configure. When Claude Code lists such a skill, from the project or from your own `~/.claude/skills`, `frontend` and
`test-generate` use it for the Hyva part of the work, also inside a `feature` run. Approvals, dry runs, the runner,
new modules, review and reports work as always.

Each skill is looked at by itself. Without one, the built-in patterns are used and the report says so. Only Hyva UI
components, Hyva CMS components and fields, and Playwright tests need the Hyva skill. The plugin never installs one:

```bash
git clone https://github.com/hyva-themes/hyva-ai-tools.git
./hyva-ai-tools/install-hyva-skill.sh hyva-alpine-component claude
```

The full list is in [hyva-skills.md](../skills/context/references/hyva-skills.md).

## `CLAUDE.md` hints

Skills read your project's `CLAUDE.md` for these lines:

| Line | Read by | Effect |
|------|---------|--------|
| `Vendor prefix: **Acme**` | context resolver (and `feature` fallback) | Vendor for all generated namespaces, tables, ACLs, routes |
| `Runner: docker exec -i my-php` | context resolver | The prefix for every PHP, Composer and Magento CLI command, taken as written. `Runner: php` forces the PHP of the host. A running container named in `M2_PHP_CONTAINER` or `php_container` wins over it |
| `Docker prefix: docker exec -i my-php` | context resolver | The same as `Runner:` |
| `Docker user: www-data` | context resolver | The user for `docker compose exec -u` when the runner is found by itself. Default `magento`. A docker-magento project needs none: leave it out |
| `Allow smoke on production: true` | `feature` smoke runner | Permits Phase 6B smoke tests against a production base URL (refused otherwise) |
| `Feature implement: per-task commits = on` | `feature` | Same as `MAGENTO2_FI_PER_TASK_COMMITS=1` / `--per-task-commits` |
| `Feature implement: tdd = on` | `feature` | Same as `MAGENTO2_FI_TDD=1` / `--tdd` — behaviour tasks implemented test-first (red → green → refactor) |
| `Smoke browser: off` | `feature`, `a11y-audit` | Same as `MAGENTO2_SMOKE_NO_BROWSER=1` / `--no-browser` — smoke and the pa11y runtime pass never drive a browser |
| `Smoke admin user: admin` | `feature` smoke runner | Admin username for the authenticated admin smoke suite. There is deliberately **no** password equivalent — a `Smoke admin pass:` line is ignored and warned about, since `CLAUDE.md` is committed |
| `Explorer model: sonnet` | feature / review / fix | Model tier (`haiku`/`sonnet`/`opus`) for the read-only `explorer` comprehension agent. Defaults to `haiku`; name the tier that matches your session model to run it there. Does not affect `reviewer`. |
| MySQL slow-log path | `perf-audit` / `debug` | Where to read the slow query log when non-default |

`CLAUDE.md` participates in the context cache key, so editing it takes effect on the
next skill run without manual cache busting.

> The per-task `Model tier (advisory)` fields in `feature` plans are recommendations for
> tasks run through the `Skill` tool — no sub-skill of this plugin pins a model, so those run on
> the session model. Tiers take live effect wherever a skill dispatches a subagent: `explorer`
> follows `Explorer model:` above (default `haiku`); `reviewer` defaults to `sonnet` and is
> dispatched on `opus` for the Security and Architecture/API dimensions. See the `feature`
> task-breakdown guide for the tier-by-type mapping.

## Execution modes: agents, inline, auto

The findings/RCA family — `audit`, `review`, `security`, `perf-audit`, `a11y-audit`,
`marketplace`, and `fix` — can run its analysis two ways. The mode changes only *where*
the work runs: the same references, checklists, and findings schema apply either way.

| Mode | What happens | When it wins |
|------|--------------|--------------|
| `agents` | Read-only subagents run in parallel — `reviewer` (one per findings dimension), `explorer` (comprehension / RCA path-tracing) — and the skill owns synthesis: dedup, severity normalization, conflict tie-breaking | Large modules, multi-dimension audits, security-sensitive targets. Faster wall-clock; your main context stays small |
| `inline` | The skill runs the same analysis itself, sequentially, in the conversation | Small targets, step-by-step steering, environments where subagents are unavailable. Cheap only while the conversation is small — every inline turn re-reads the whole conversation |
| `auto` | `agents` when the [context-budget hook](#context-budget-hook) reports the conversation above `MAGENTO2_TOOLS_CTX_WARN`, `inline` otherwise | The default for everything except `audit` |

Selected in precedence order:

1. **Per run** — `--agents` / `--inline` on the invocation, or plain language
   ("in one flow", "without subagents", "use parallel agents", "delegate").
2. **Per project** — `"execution_mode"` (`"agents"` | `"inline"` | `"auto"`) in
   [`.claude/m2.json`](#claudem2json). Absence means no preference; so does an
   unrecognised value, which is reported rather than guessed at.
3. **Per-skill default** — `audit` defaults to `agents` (fanning out is its whole
   point); every other consumer defaults to `auto`, which behaves exactly like the old
   `inline` default until the conversation grows past the context budget.

The chosen mode, and what chose it, is stated in the run header of every report.

**Invariants in both modes:** approval gates always run in the main conversation and are
never delegated; both modes read the same reference packs and emit the same
findings-schema JSON/SARIF; the `reviewer` and `explorer` agents are strictly read-only.

**One documented divergence:** an inline run can pause to ask you a clarifying question
mid-analysis. A subagent cannot — in `agents` mode ambiguities are resolved
conservatively and listed under **Open questions** in the report instead. Pick `inline`
when the target is ambiguous enough that mid-run steering matters.

Contract: `skills/context/references/execution-modes.md`.

## Context-budget hook

Every turn of a workflow re-reads the whole conversation, so a run's cost depends on the context
it **starts** in: the same `/magento2-tools:fix` costs several times more at 700k tokens than in a
fresh session. The plugin ships a warn-only hook (`hooks/context-budget.sh`) that measures the
conversation when a magento2-tools entry point starts:

- **You type `/magento2-tools:…`** in a conversation above `MAGENTO2_TOOLS_CTX_WARN` (default
  200k tokens): you see a one-line recommendation to `/clear` and re-run, and the skill is told the
  size so `auto` execution mode moves its analysis into fresh-context subagents.
- **A skill chains into another** (e.g. `feature` invoking `review`): only the skill is told; it
  mentions the `/clear` recommendation once at its next natural stopping point.

It never blocks a prompt, and it stays silent when it cannot measure (no transcript, an
unrecognised format, a compaction it cannot size). Set `MAGENTO2_TOOLS_CTX_WARN=0` to turn it off.

## Run-tracker hook

A skill that keeps a run manifest (`.docs/runs/{run id}.json`) gets two things from
`hooks/run-tracker.sh`, with nothing to set up:

- **Subagents are recorded.** Each subagent started from the conversation is added to the manifest
  of the open run: its type, the model it really ran on, and its short description. Never the
  prompt or the answer. While a run is open this includes subagents you start for other work.
- **A compaction does not lose the run.** After Claude Code compacts the conversation, the model is
  told which run is open, its last recorded phase and approvals, and which skill file to read
  again. The note approves nothing: a gate that was not approved is still asked.

Only runs that this conversation started or continued count. Without one, or when anything cannot
be read, the hook does nothing and prints nothing. It never blocks.

## Token usage

`/magento2-tools:usage` shows what used the tokens of the current session: the main conversation by skill, the subagents by
type, command output by kind, and the largest file reads. `--list` shows the other sessions of the project,
`--session=<id>` takes one of them. The first line says which session was taken. The cost is a relative unit that
weighs input, cache and output tokens, not money.

It reads the transcript that Claude Code keeps on your machine and prints names, sizes and counts, never text from the
conversation. The transcript format is internal to Claude Code, so a later version can leave out some numbers.

**Teams with OpenTelemetry.** Claude Code can export the same split to your own collector
([monitoring usage](https://code.claude.com/docs/en/monitoring-usage)). Set `CLAUDE_CODE_ENABLE_TELEMETRY=1` and an
exporter, `OTEL_METRICS_EXPORTER` or `OTEL_LOGS_EXPORTER`. The metrics `claude_code.token.usage` and `claude_code.cost.usage`
and the event `claude_code.api_request` carry:

| Attribute | Value |
|-----------|-------|
| `skill.name` | The active skill. Absent when none is active |
| `plugin.name` | The plugin that owns the active skill or subagent |
| `agent.name` | The subagent type that made the request. Absent for the main conversation |
| `query_source` | On the two metrics: `main`, `subagent`, `auxiliary` and others |

This plugin is not from the official marketplace, so its names can arrive as `third-party`, and its agents as `custom`.
`OTEL_LOG_TOOL_DETAILS=1` sends the real names, but also shell commands and tool input: set it only when your collector may
hold that. This section follows the Claude Code documentation of December 2026. The plugin does not test it.

## Output conventions

Durable skill outputs go to `.docs/` in your project (full map in
[Flows and scenarios](flows-and-scenarios.md#artifact-map)). Every artifact-producing
skill accepts `--docs-root={path}` to write somewhere else — the skill always appends
its own category subdirectory, so `--docs-root=build/reports` yields
`build/reports/audits/…`. `feature` uses this to nest a whole run's sub-skill artifacts
under one feature folder, and `audit` uses it to keep every dimension's output together.

Decide once per project whether to commit `.docs/`:

- **Commit it** — the team gets shared engineering memory: blueprints, RCAs, deploy
  history, audit baselines. (Feature folders are also what makes interrupted
  feature runs resumable across machines.)
  `.docs/runs/` holds one JSON record per run, with branch, commit and file names but no code. Better ignore
  that folder: a run whose record is tracked by git can be continued, but every approval is asked again.
- **Ignore it** — keep reports local; CI artifacts can still be uploaded from the
  generated JSON/SARIF files.

## Waivers — `.docs/findings/waivers.yml`

The one file in `.docs/` that you write and the toolkit reads. It records decisions you
have already taken about findings, so re-running an audit converges instead of re-reporting
the same accepted risks at full severity forever.

```yaml
version: 1
waivers:
  - fingerprint: "a3f9c1…"            # 64-char sha256; see below
    finding: "security/csrf: POST controller missing form key validation"
    file: Controller/Adminhtml/Order/Save.php
    verdict: false-positive           # false-positive | accepted-risk | wont-fix
    reason: "Validated by the parent Action; see ADR-14"
    author: jane
    expires: 2027-01-01               # optional
```

**Why a fingerprint and not a file:line.** A finding's `id` is regenerated on every run
(`{skill}-{date}-{seq}`), and its line number moves the first time you patch the file.
Neither can carry a decision forward. The fingerprint is a sha256 over
`producer`, `category`, `subcategory`, `title`, `file` and the normalized evidence snippet —
deliberately excluding the line number and the run date, so it survives a patch or a
reformat. Copy it from the finding in any `.json` report.

Behaviour you can rely on:

- A waived finding is **reported** in the `waived` bucket with its reason and author. It is
  never silently dropped, and never counted as closed.
- An `expires` date in the past **resurfaces** the finding as needs-triage. Suppression that
  outlives its own deadline is how a deferred risk becomes a forgotten one.
- A waiver matching nothing in the current report is reported as **stale**, so dead entries
  get pruned rather than accumulating.
- Waivers written against a JSON report also match the same finding read back from that
  run's SARIF. They do **not** match a foreign CI SARIF, which lacks the evidence snippet
  the fingerprint is built from.

**Commit this file.** `.docs/` is gitignored in most projects, so `triage` runs
`git check-ignore` on it and warns when suppressions would silently reset. Either commit it
or move it to `.claude/m2/waivers.yml`, which is read when the one under `.docs/` does not exist.
`--waivers=<path>` names any other place.

---

## CI integration

### Deploy gate

```bash
# In CI: validate without deploying. Exit 0 = all required pre-flight checks pass.
/magento2-tools:deploy --dry-run --strict --env=local Acme_ModuleA
```

Produces `.docs/deployments/deploy-local-{timestamp}.json` with `"mode": "validate-only"` — parse it
or just use the exit code. `release` runs exactly this as its Phase 2 gate.

### Findings to GitHub Code Scanning

`audit`, `review`, `security`, `perf-audit`, `lint`, `a11y-audit`, `marketplace`, `breeze-compat`
and `upgrade` all emit the shared findings schema
(`skills/context/references/findings-schema.md`) as JSON, with a SARIF 2.1.0
sibling generated by the shared `emit-sarif.sh`. Upload the `.sarif` with
`github/codeql-action/upload-sarif` to surface findings as PR annotations.

`audit` keeps the trend itself, in `.docs/findings/history.jsonl`: score, verdict and counts of every audit.

### Audit threshold

A CI job can fail on audit findings of a severity. `audit` runs inside Claude, and the exit code of `claude -p` only says
whether the session ran. So the job checks the saved JSON in a second step, with a script that needs bash and python3 only:

```bash
DOCS_ROOT="$OUT" bash <plugin>/skills/audit/scripts/check-threshold.sh --fail-on=high "$OUT/audits"
```

It exits 0 when there is nothing at that severity or above, 1 for findings, 2 for a wrong call or a missing report, and 3 when
a scanner failed or a dimension has no result. Let every code except 0 fail the job. A check whose tool is not installed is
printed as `NOT CHECKED` and does not fail it. The output names the report it judged
and its date. `--baseline=<audit.json>` leaves out the findings that an accepted earlier report has, and lists them; without it
nothing is compared. The complete example and its limits:
[`findings-history.md`](../skills/audit/references/findings-history.md#in-ci).

### Severity scale (shared by all finding-producing skills)

| Severity | Meaning |
|----------|---------|
| Critical | Exploitable auth/payment/data-loss issue, RCE, secret leak, deployment-breaking defect |
| High | Security bypass, broken public API, unsafe state mutation, production-breaking DI/schema issue |
| Medium | Architectural violation, missing validation, maintainability risk, insufficient tests for risky logic |
| Low | Style, documentation, naming, optional hardening |
| Info | Positive observation, skipped check, context |

Domain calibrations: security findings are bumped by PCI/GDPR impact
(`skills/security/references/severity-security.md`); performance
findings are weighted by impact at scale
(`skills/perf-audit/references/severity-perf.md`).

## Smoke test tooling

Skills that exercise a running Magento instance follow one policy, defined in
`skills/context/references/runtime-test-tooling.md`:

- **REST, GraphQL, and every Web-API surface use `curl`** — always, with no override. A browser
  masks the contract under test.
- **Admin and storefront smoke use a headless browser**, never a headed one and never a
  browser-automation MCP server.
- **A browser is never assumed to exist.** When none is found, admin/storefront suites degrade to
  unauthenticated `curl` reachability checks and the run emits a Medium coverage finding naming
  what was not verified.

To force curl-only testing, in priority order:

```bash
# 1. Say so in the prompt — highest priority
#    "implement X, do not use browser"   /   "…use curl for the smoke tests"

# 2. Flag
/magento2-tools:feature "add X" --no-browser

# 3. CLAUDE.md
echo 'Smoke browser: off' >> CLAUDE.md

# 4. Environment
export MAGENTO2_SMOKE_NO_BROWSER=1
```

Authenticated admin screens (Stores → Configuration walks, admin grids) are **not** covered by
the curl tier — Magento 2.4 requires a form key and mandatory 2FA, so a scripted admin login
would fail for environmental reasons and misreport as a product defect. Those suites are listed
as not covered rather than faked.

## Production safety switches

Collected in one place, since they span skills:

| Switch | Where | Effect |
|--------|-------|--------|
| `--env=production` + interactive confirm | deploy | Both required for any production deploy |
| `--yes --env=production` rejected | deploy | Unless `--i-know-what-im-doing` is also passed |
| Snapshot prompt (`--snapshot`, `--include-db`) | deploy | Offered on every production deploy; DB dump is the only non-lossy `setup:upgrade` rollback |
| `Allow smoke on production: true` | `feature` | Smoke battery refuses production URLs without it |
| Typing `release` | release | Only confirmation that pushes tags |
| Clean git tree + composer dry-run | deploy pre-flight | Required checks on production targets only |
