---
name: deploy
version: 1.6.1
description: >-
  Deploy Magento 2 modules: pre-flight checks, ordered execution, smoke tests, rollback on
  failure. Use to deploy changes, enable a module, run setup:upgrade after a code change, or roll
  back a deploy. Targets local, staging, production. To tag and publish a version use release.
---

# Magento 2 Deploy

Coordinate the Magento deploy sequence safely. Validate before, execute in order, smoke
test after, and roll back on any failure.

## Core Rules

- **Never deploy without validation.** Pre-flight checks must pass before any
  state-modifying command runs.
- **Atomic by failure class.** A failure in `setup:upgrade` halts the sequence; the skill
  does not attempt later steps in the chain.
- **Rollback by recipe.** Each step that can fail has its own rollback recipe (Phase 4).
- **One environment at a time.** Multi-env deploys are sequential
  (local → staging → production), gated on explicit user approval between environments.
  See `references/multi-env-protocol.md`.
- **Production gating.** Deploys to production require: an explicit `--env=production`
  flag AND an interactive confirmation. `--yes --env=production` is rejected unless
  `--i-know-what-im-doing` is also passed.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Dry run.** `--dry-run` runs Phases 0–2 only, writes the validation report and exits. It asks
  nothing and runs no `setup:upgrade`, cache flush, static-content deploy or maintenance toggle.
- **Snapshot before high-risk steps.** Every production deploy first asks "snapshot before deploy? (y/n)". The
  snapshot holds `generated/` and `var/`, and only on request `vendor/` and the database.
- **Reports are written before state changes commit.** If the skill crashes mid-deploy,
  the report folder shows where it stopped.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `runner`, `magento_cli`, `composer`. If `magento_cli`
is null, the deploy cannot proceed — abort with "no Magento CLI available; deploy
requires `bin/magento`."

### Phase 1 — Pre-flight Validation

Run **without modifying state**, from the project root (the scripts give the runner its own paths). Take `{timestamp}` (UTC, `YYYY-MM-DD-HHMMSS`) once here and use it in every file name
of the run. Required by default:

| Check                      | Command                                                         | When required               |
|----------------------------|-----------------------------------------------------------------|-----------------------------|
| Module files exist         | `registration.php` in the module's dir — `app/code`, else the `vendor/` or `dev-packages/` package that declares it | All deploys |
| Composer validate          | `composer validate --no-check-publish` per module composer.json | All deploys                 |
| PHPCS Magento2             | `{runner} vendor/bin/phpcs --standard=Magento2 {modules}`       | If `--strict`               |
| PHPStan level 8            | `{runner} vendor/bin/phpstan analyse --level=8 {modules}`       | If `--strict`               |
| Unit tests                 | `{runner} vendor/bin/phpunit {modules}/Test/Unit`               | All deploys                 |
| Disk space                 | `df -h $(pwd)`                                                  | All deploys (warn at < 1GB) |
| Git working tree clean     | `git status --porcelain`                                        | Production only             |
| No pending DB declarations | `{magento_cli} setup:db:status`                                 | All deploys                 |
| Composer install dry-run   | `composer install --no-dev --dry-run`                           | Production only             |

Any required check failing aborts the deploy with a clear report. Run them all with one command:

```bash
mkdir -p {output_root}/deployments
MODULES="{modules, separated by spaces}" ENV={env} STRICT={0|1} \
OUTPUT_FILE={output_root}/deployments/deploy-{env}-{timestamp}-preflight.json \
bash ${CLAUDE_SKILL_DIR}/scripts/preflight.sh
```

It prints the JSON it saves: `passed`, and a result with a note per check. Exit 0: all required checks passed, 1: one
failed, 2: a tool or an input is missing. Read `references/pre-flight-checks.md` only for the reason behind a failed check.

Then read what the installation still has to do. This only reads, so it also runs with `--dry-run`:

```bash
MODULES="{modules, separated by spaces}" bash ${CLAUDE_SKILL_DIR}/scripts/pending.sh
```

Exit 0: nothing is pending. 1: an item is UNKNOWN. 3: something is pending, the usual state before a deploy. None of
these stops the deploy. 2: usage or environment error. "Pending work" in `references/pre-flight-checks.md` says what an item means.

### Phase 2 — Plan (APPROVAL GATE)

Build the **deploy plan** as an ordered list of commands. Use the template matching the
target environment from `references/deploy-plan-templates.md`. Present it with `templates/plan.md`; fill `{skill_versions}`
with the output of `M2_RUN_ID=<run id> bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh deploy context`.
Put the output of `pending.sh` under "Pending Work", before the question. Never present UNKNOWN as nothing pending. A
pending item that no step of the plan covers: say so.

Default plan (local/staging):

```
1. {magento_cli} module:status {modules}                       # Verify state
2. {magento_cli} module:enable {modules}
3. {magento_cli} setup:upgrade
4. For each persistence module: setup:db-declaration:generate-whitelist --module-name=X
5. {magento_cli} cache:flush
6. {magento_cli} indexer:status                                # Report invalid indexers
```

Production plan additionally includes (in order):

```
1. maintenance:enable
... (steps from default)
5b. {magento_cli} setup:di:compile
5c. {magento_cli} setup:static-content:deploy -f
6.  {magento_cli} cache:flush
7.  {magento_cli} indexer:reindex                              # invalid indexers only
8.  {magento_cli} queue:consumers:start                        # new consumers only
9.  maintenance:disable
```

Present the plan and wait for approval, per `context/references/approval-gate.md`. `--yes`
pre-approves it when `--env` is not `production`. Production needs the typed confirmation in
`references/multi-env-protocol.md`.

### Phase 3 — Execute

Read `references/maintenance-mode.md` first when the plan enables maintenance mode.

With `--snapshot`, or "yes" to the production prompt, first run, from the project root (add `--include-db` and
`--include-vendor` as asked; it prints the archive path and the restore commands, and any exit code but 0 means there
is no usable snapshot; the DB dump runs behind `{ctx.runner}`):

```bash
OUTPUT_BASENAME=deploy-{env}-{timestamp} bash ${CLAUDE_SKILL_DIR}/scripts/snapshot.sh {output_root}/deployments
```

Run each command in order by direct shell, or write them to a file, one per line, and run
`PLAN_FILE=<file> OUTPUT_FILE=<log> bash ${CLAUDE_SKILL_DIR}/scripts/execute-plan.sh`. It prints one JSON line per step,
stops at the first failed step and exits with that step's code.

- Capture exit code, stdout, stderr per command.
- Exit code != 0: STOP. Invoke rollback (Phase 4).
- Exit code 0 with warnings on stderr: log them, continue.
- Update the in-progress report file after every step so a crash leaves an auditable
  partial state.

### Phase 4 — Rollback Recipes (per failed step)

Only after a failure in Phase 3. **Read `references/rollback-recipes.md`** and follow the recipe of the failed step
(`module:enable`, `setup:upgrade`, `setup:di:compile`, `setup:static-content:deploy`, `indexer:reindex`,
`queue:consumers:start`, maintenance mode). `cache:flush` needs none, run it again.

**A `setup:upgrade` rollback loses data without a database dump.** Going back to the old code and running
`setup:upgrade` again does not undo applied data patches, and a dropped column or table is gone. Only a dump taken
*before* the deploy (`--include-db`, `deploy-{env}-{timestamp}-db.sql.gz`) brings the database back. Restore it before
`setup:upgrade` runs again.

Rollback is best-effort. Report exactly what was rolled back and what wasn't, with file
paths and commands for manual completion.

### Phase 5 — Smoke Tests

```bash
MODULES="{modules}" MAGENTO_ROOT={ctx.magento_root} SINCE_TS={Phase 3 start, ISO 8601} \
bash ${CLAUDE_SKILL_DIR}/scripts/smoke.sh
```

It reads the store's base URL from its configuration. Pass `BASE_URL=` only to test another address.

It prints one result per check as JSON: module and DB status, the REST, GraphQL, admin, storefront, cron and queue
surfaces, and new `var/report` files and log errors since the deploy. Exit 0 means that the checks ran, so read each
result. Without `SINCE_TS` the error scan silently covers only the last 15 minutes. `MAGENTO_ROOT` is also where the
admin frontName is read from; pass `ADMIN_PATH` when it is not there. HTTPS certificates are verified except on
`localhost`, `*.localhost`, `*.test` and loopback hosts, or with `SMOKE_CURL_INSECURE=1`.

Read `references/smoke-tests.md` for a surface that the script skipped, or to judge a failed check.

A smoke failure does NOT trigger rollback (the deploy completed). Report it as a "needs investigation" finding.

### Phase 6 — Report

Write to `{output_root}/deployments/deploy-{env}-{timestamp}.md` AND the JSON sibling, from `templates/report.md`. Sections:

- Modules deployed (table with version, status)
- Environment
- Approval: `approved`, or `auto` when `--yes` gave it
- Pre-flight results
- Plan executed (with timing per step)
- Per-step results (exit code, stdout digest, stderr digest)
- Smoke test results
- Failures + rollbacks (if any)
- Total time + bytes shifted
- Skill versions: fill `{skill_versions}` as in Phase 2

## Inputs

```
/deploy --module=<Vendor>_<Module>[,<Vendor>_<Module>…] [--env=local|staging|production] [--strict]
        [--yes] [--dry-run] [--snapshot [--include-db] [--include-vendor]] [--full] [--docs-root=<path>] [--parent=<run id>]
```

Bare `<Vendor>_<Module>` arguments work too. Shared flags, old spellings and the limits of `--yes`:
`context/references/cli-contract.md`.
Deprecated and still accepted: `--auto` (use `--yes`), `--validate-only` (use `--dry-run`). Start the reply with `WARN: … is deprecated, use …`.

| Flag | Default | Meaning |
|------|---------|---------|
| `--env` | `local` | Target environment. `production` requires interactive confirm. |
| `--strict` | off | Require PHPCS + PHPStan to pass in pre-flight. |
| `--yes` | off | Pre-approve the Phase 2 plan. Rejected on production unless `--i-know-what-im-doing`. |
| `--dry-run` | off | Run **only** Phases 0–2. Exit 0 if all required checks pass, 1 otherwise. Safe for release / CI gating. |
| `--snapshot` | off (local/staging) / prompted (prod) | Snapshot before deploy for rollback. `--include-db` and `--include-vendor` add the database and `vendor/`. |
| `--full` | off (local/staging) / on (prod) | Run optional steps (maintenance, static-deploy, di:compile). |
| `--i-know-what-im-doing` | off | Required for `--yes --env=production`, and for `--skip-staging`. |
| `--skip-staging` | off | Deploy to production without a staging deploy first. |
| `--docs-root=<path>` | unset | Where reports go, see `{output_root}` in Outputs. |

The `--dry-run` report has the same names, title `Dry run`, the banner
`Validation only — no deploy executed`, and `"mode": "validate-only"` in the JSON, which CI reads.

## Outputs

```
{output_root}/deployments/deploy-{env}-{timestamp}.md                # Markdown report
{output_root}/deployments/deploy-{env}-{timestamp}.json              # Machine-readable for CI
{output_root}/deployments/deploy-{env}-{timestamp}-preflight.json    # Pre-flight results
{output_root}/deployments/deploy-{env}-{timestamp}-snapshot.tar.gz   # Optional, for rollback
{output_root}/deployments/deploy-{env}-{timestamp}-db.sql.gz         # Optional, with --include-db
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/pre-flight-checks.md` — Phase 1, when a check fails.
- `references/deploy-plan-templates.md` — Phase 2.
- `references/multi-env-protocol.md` — Phase 2, for production or more than one environment.
- `references/maintenance-mode.md` — Phase 3, when the plan enables maintenance mode.
- `references/rollback-recipes.md` — Phase 4.
- `references/smoke-tests.md` — Phase 5, for a skipped or failed check.

## Templates

- `templates/report.md` — deploy report template (Markdown).
- `templates/plan.md` — pre-execution plan template (printed for user approval).

## Scripts

In `${CLAUDE_SKILL_DIR}/scripts/`: `preflight.sh` and `pending.sh` (Phase 1), `snapshot.sh` and `execute-plan.sh` (Phase 3), `smoke.sh` (Phase 5).

## Acceptance Criteria

- Aborts on any required pre-flight failure with a clear list of failed checks.
- The plan shows the pending work, with what could not be checked, before approval.
- Never proceeds to production without explicit interactive confirmation.
- Rollback restores the prior known-good state for any failure during `module:enable`,
  `setup:upgrade`, or `setup:di:compile`.
- Smoke tests run for every applicable surface.
- Report contains enough information to re-deploy or roll back without consulting the
  skill again.

## Related Skills

| Caller                       | Use                                                        |
|------------------------------|------------------------------------------------------------|
| `feature` | Phase 5 D1 task                                            |
| `fix`           | Phase 6 (optional)                                         |
| `upgrade`    | After upgrade is patched                                   |
| `release`           | Phase 2 (`--dry-run --strict` pre-flight)                  |
| Direct user                  | `/deploy --env=staging --module=Acme_ModuleA,Acme_ModuleB` |
