---
name: deploy
version: 1.5.0
description: >-
  Deploy one or more Magento 2 modules with pre-flight validation, ordered execution,
  smoke testing, and rollback on failure. Use when the user wants to deploy changes,
  enable a new module, run setup:upgrade after a code change, or roll back a previous
  deploy. Supports environment targets (local, staging, production) and produces a
  deploy report. Used by magento2-tools:feature, magento2-tools:fix, and
  magento2-tools:upgrade for their D* deploy step.
---

# Magento 2 Deploy

Coordinate the Magento deploy sequence safely. Validate before, execute in order, smoke
test after, and roll back on any failure.

## Core Rules

- **Never deploy without validation.** Pre-flight checks must pass before any
  state-modifying command runs. See `references/pre-flight-checks.md`.
- **Atomic by failure class.** A failure in `setup:upgrade` halts the sequence; the skill
  does not attempt later steps in the chain.
- **Rollback by recipe.** Each step that can fail has an explicit rollback recipe — see
  `references/rollback-recipes.md`.
- **One environment at a time.** Multi-env deploys are sequential
  (local → staging → production), gated on explicit user approval between environments.
  See `references/multi-env-protocol.md`.
- **Production gating.** Deploys to production require: an explicit `--env=production`
  flag AND an interactive confirmation. `--yes --env=production` is rejected unless
  `--i-know-what-im-doing` is also passed.
- **Dry run.** `--dry-run` runs Phases 0–2 only, writes the validation report and exits. It asks
  nothing and runs no `setup:upgrade`, cache flush, static-content deploy or maintenance toggle.
- **Snapshot before high-risk steps.** Offer a snapshot (`--snapshot`) before any
  production deploy. The snapshot captures `generated/`, `var/`, optionally `vendor/`.
- **Reports are written before state changes commit.** If the skill crashes mid-deploy,
  the report folder shows where it stopped.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.

## Workflow

### Phase 0 — Context Resolution

Invoke `context`. Capture `runner`, `magento_cli`, `composer`. If `magento_cli`
is null, the deploy cannot proceed — abort with "no Magento CLI available; deploy
requires `bin/magento`."

### Phase 1 — Pre-flight Validation

Run **without modifying state**. Take `{timestamp}` (UTC, `YYYY-MM-DD-HHMMSS`) once here and use it in every file name
of the run. See `references/pre-flight-checks.md` for the full catalogue. Required by default:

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

Any required check failing aborts the deploy with a clear report. Run via
`${CLAUDE_SKILL_DIR}/scripts/preflight.sh`, with `OUTPUT_FILE` set to the `-preflight.json` path in
Outputs and `MODULES` separated by spaces. The script does not create the directory.

### Phase 2 — Plan (APPROVAL GATE)

Build the **deploy plan** as an ordered list of commands. Use the template matching the
target environment from `references/deploy-plan-templates.md`. Present it with `templates/plan.md`; fill `{skill_versions}`
with the output of `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh deploy context`.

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

With `--snapshot`, or "yes" to the production prompt, first run, from the Magento root and with an
absolute output path,
`OUTPUT_BASENAME=deploy-{env}-{timestamp} ${CLAUDE_SKILL_DIR}/scripts/snapshot.sh {output_root}/deployments`.

Run each command in order via `${CLAUDE_SKILL_DIR}/scripts/execute-plan.sh` or by direct shell:

- Capture exit code, stdout, stderr per command.
- Exit code != 0: STOP. Invoke rollback (Phase 4).
- Exit code 0 with warnings on stderr: log them, continue.
- Update the in-progress report file after every step so a crash leaves an auditable
  partial state.

### Phase 4 — Rollback Recipes (per failed step)

Triggered only on failure during Phase 3. See `references/rollback-recipes.md` for the
authoritative table.

| Failed step                   | Rollback recipe                                                                            |
|-------------------------------|--------------------------------------------------------------------------------------------|
| `module:enable`               | `module:disable {modules}`                                                                 |
| `setup:upgrade`               | Restore the DB dump (see below), `git revert <deploy commit>`, then re-run `setup:upgrade` |
| `setup:di:compile`            | Restore `generated/` from snapshot (if `--snapshot` was set)                               |
| `setup:static-content:deploy` | Re-run from previous version's git ref                                                     |
| `cache:flush`                 | Idempotent — no rollback needed                                                            |
| `indexer:reindex`             | Mark indexers invalid; re-run after the underlying issue is fixed                          |
| `queue:consumers:start`       | `queue:consumers:stop {consumer}`; clear bad messages                                      |

**`setup:upgrade` rollback is lossy without a DB backup.** Reverting code and re-running
`setup:upgrade` does NOT undo schema or data changes already applied:

- Applied **data patches** are recorded in `patch_list` and will be neither re-applied nor
  reverted by `setup:upgrade` (unless they implement `PatchRevertableInterface` and the
  module is uninstalled).
- **Declarative-schema** column/table drops are destructive — the data is gone and cannot
  be recovered from code.

To roll the database back you need a dump taken *before* the deploy: run the snapshot with
`--include-db` (writes `deploy-{env}-{timestamp}-db.sql.gz`) and restore it before re-running `setup:upgrade`:

```
gunzip < {output_root}/deployments/deploy-{env}-{timestamp}-db.sql.gz | MYSQL_PWD=<pass> mysql -h <host> -P <port> -u <user> <dbname>
```

Rollback is best-effort. Report exactly what was rolled back and what wasn't, with file
paths and commands for manual completion.

### Phase 5 — Smoke Tests

Run smoke tests appropriate to the modules deployed. See `references/smoke-tests.md`.

| Surface                          | Smoke                                                                                     |
|----------------------------------|-------------------------------------------------------------------------------------------|
| Any                              | `{magento_cli} module:status` shows all expected modules enabled                          |
| Any                              | `{magento_cli} setup:db:status` shows "Magento Database is up to date"                    |
| `service_contracts` + `rest_api` | `curl -s {host}/rest/V1/{vendor}/{route}/` returns 200/401 (not 500)                      |
| `graphql`                        | `curl -s -X POST {host}/graphql -d '{"query":"{__schema{queryType{name}}}"}'` returns 200 |
| `admin_ui`                       | `curl -s {host}/<frontName>/` returns 302 (login redirect) — frontName from `ADMIN_PATH`, else `app/etc/env.php`; a 404 on a guessed `/admin/` is skipped, not failed |
| `frontend_ui`                    | `curl -s {host}/{vendor_lower}_{module_lower}/{route}/` returns expected status           |
| `cron`                           | crontab installed (`crontab -l \| grep cron:run`) + `cron_schedule` has recent rows (no `cron:status` command exists) |
| `queue`                          | `{magento_cli} queue:consumers:list` shows new consumers registered                       |
| Any                              | no `var/report/**` file and no module-attributed ERROR+ `var/log/*.log` entry since the deploy started — two of Magento's three error sinks never write to `exception.log` |

A smoke failure does NOT trigger rollback (the deploy completed) but is reported as a
"needs investigation" finding. Run via `${CLAUDE_SKILL_DIR}/scripts/smoke.sh`, passing
`SINCE_TS` (the Phase 3 start timestamp), `MAGENTO_ROOT`, `MODULES` and `BASE_URL` — without
`SINCE_TS` the error-signal scan silently widens to a 15-minute window. `MAGENTO_ROOT` is also
where the admin frontName is read from; pass `ADMIN_PATH` when it is not there. HTTPS certificates
are verified except on `localhost`, `*.localhost`, `*.test` and loopback hosts, or when
`SMOKE_CURL_INSECURE=1`.

### Phase 6 — Report

Write to `{output_root}/deployments/deploy-{env}-{timestamp}.md` AND the JSON sibling,
where `{output_root}` is the `--docs-root` value when the caller passed one, else
`{ctx.docs_root}` (see "Output Root" below). Use `templates/report.md`. Sections:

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
        [--yes] [--dry-run] [--snapshot [--include-db] [--include-vendor]] [--full] [--docs-root=<path>]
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
| `--docs-root=<path>` | unset | Output-root override; see "Output root" below. |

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

`{output_root}` (`.docs` by default, `{ctx.docs_root}`) is anchored at the project root,
never under `{ctx.magento_root}`, `app/code`, or a module dir. See the **Artifact location**
rule in `context/SKILL.md`.

### Output root (`--docs-root`)

With `--docs-root=<path>` (see `context/references/artifact-layout.md`) all deploy artifacts land
under `<path>/deployments/`; otherwise under `{ctx.docs_root}/deployments/`. The scripts take their
output path from the caller: `OUTPUT_FILE` for pre-flight, execute-plan and smoke, the first argument
for `snapshot.sh`. Orchestrators such as `feature` pass this to collect a run's artifacts under one
folder.

## Reference Files

- `references/pre-flight-checks.md` — full pre-flight check catalogue.
- `references/deploy-plan-templates.md` — per-environment plan templates.
- `references/rollback-recipes.md` — per-step rollback procedures.
- `references/smoke-tests.md` — surface-driven smoke test catalogue.
- `references/multi-env-protocol.md` — local → staging → production gating.
- `references/maintenance-mode.md` — when to enable/disable maintenance mode.

## Templates

- `templates/report.md` — deploy report template (Markdown).
- `templates/plan.md` — pre-execution plan template (printed for user approval).

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/preflight.sh` — run pre-flight checks; emit JSON pass/fail summary.
- `${CLAUDE_SKILL_DIR}/scripts/execute-plan.sh` — execute a plan file step-by-step, log per-step results.
- `${CLAUDE_SKILL_DIR}/scripts/smoke.sh` — run smoke tests for given module list.
- `${CLAUDE_SKILL_DIR}/scripts/snapshot.sh` — create a pre-deploy snapshot of `generated/`, `var/`, optionally
  `vendor/` (`--include-vendor`) and the database (`--include-db`, required for a non-lossy `setup:upgrade` rollback).

## Acceptance Criteria

- Aborts on any required pre-flight failure with a clear list of failed checks.
- Never proceeds to production without explicit interactive confirmation.
- Rollback restores the prior known-good state for any failure during `module:enable`,
  `setup:upgrade`, or `setup:di:compile`.
- Smoke tests run for every applicable surface.
- Report contains enough information to re-deploy or roll back without consulting the
  skill again.

## Notes on Safety

- **Default-deny on destructive steps.** Production deploys require both a flag and an
  interactive confirm.
- **No flag combination silently does dangerous things.** `--yes --env=production`
  rejected unless `--i-know-what-im-doing` is also set.
- **Reports are written before state changes commit.** If the skill crashes mid-deploy,
  the report folder shows where it stopped.
- **Snapshots are opt-in but offered every time on production.** The first prompt in
  production deploys asks "snapshot before deploy? (y/n)".

## Related Skills

| Caller                       | Use                                                        |
|------------------------------|------------------------------------------------------------|
| `feature` | Phase 5 D1 task                                            |
| `fix`           | Phase 6 (optional)                                         |
| `upgrade`    | After upgrade is patched                                   |
| `release`           | Phase 2 (`--dry-run --strict` pre-flight)                  |
| Direct user                  | `/deploy --env=staging --module=Acme_ModuleA,Acme_ModuleB` |
