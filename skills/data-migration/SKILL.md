---
name: data-migration
version: 1.4.1
description: >-
  Generate idempotent Magento 2 data patches, CSV/JSON importers and data transformations. Use to
  seed reference data, migrate from Magento 1, import bulk data from external systems, or
  restructure existing data. For an EAV attribute use eav-attribute.
---

# Magento 2 Data Migration

Generate data patches, importer services, and transformation scripts.

## Core Rules

- **Idempotent.** Re-running `setup:upgrade` must NOT duplicate data. Check for existing
  state before inserting.
- **DataPatchInterface only.** No legacy `Setup/InstallData.php` or `UpgradeData.php`.
- **Chunked for bulk.** Imports of > 100 rows must process in batches of ≤ 500.
- **Transactional for transformations.** SELECT → INSERT → DELETE wrapped in a single
  DB transaction (where possible).
- **Reversible when feasible.** Patches that delete data must document the rollback path
  (or refuse to delete without `--allow-destructive`).
- **Test-first for the data effect.** Write the failing integration test before the patch body
  (red → green → refactor) and **watch it fail for the right reason**. The test asserts the
  post-migration state and, critically, **idempotency** (apply twice → identical state). The
  patch exists only to turn that test green.
  A patch is exempt only when it is pure config with no data effect — document why.
- **Coding style.** PER-CS 3.0; where the Magento 2 standard differs, it wins. Gate: `phpcs --standard=Magento2`.
- **Shared rules.** Read `context/references/shared-rules.md` before Phase 1, once per conversation. Run scripts,
  do not read them. Open a reference at the phase that names it, not before.
- **Source of truth.** Generate from the templates and references, with the overrides in `.claude/m2/` first. Never
  read other modules under `app/code`, `vendor/` or Magento core to learn how something is done. Only the target
  and the contract of a declared dependency may be read.
- **Dry run.** `--dry-run` asks for no approval, writes no project file and calls no other skill. It prints the files
  with their diffs, and the commands.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`).

### Phase 1 — Plan

Determine migration class:

| Class | When |
|-------|------|
| Fixed seed | Small, known data (< 100 rows hard-coded in PHP) |
| Bulk import | CSV/JSON, > 100 rows from an external source |
| Transformation | Move/rename existing data inside Magento |

Ask the user for:
- Target module (`--module=`), when not given
- Data source (file path, API endpoint, M1 DB connection details)
- Target tables / entities
- Idempotency strategy (hash, unique constraint, lookup-then-insert)
- Whether rollback is required

Read `references/idempotency-strategies.md` before you propose the strategy. For a Magento 1 source also
`references/m1-to-m2-map.md`, and with a rollback or a delete `references/rollback-strategies.md`.

### Phase 2 — Test First, then Generate

**2A — Write the failing test (RED).** Before any patch code, add an integration test under
`Test/Integration/` that asserts the post-migration state **and idempotency** (run the patch
twice → identical rows, no duplicates, no error). Start from
`test-generate/templates/test-integration-data-patch.php` and follow
`context/references/tdd-discipline.md`. Run it and **confirm it fails for the right
reason** (data absent / patch class missing) — not a setup or missing-class error. If no Magento
test DB is available, follow the *tiered fallback* in `tdd-discipline.md`: write a test-first
**unit** test of the importer's idempotency guard (lookup-then-insert) instead, and record the
integration gap in the Phase 4 report.

**2B — Generate the patch (GREEN).** Read `references/data-patch-rules.md` first. Write the minimal patch needed to turn 2A green:

#### Fixed seed

- `Setup/Patch/Data/{Name}.php` with the data inline.

#### Bulk import

Read `references/importer-patterns.md` first.

- `Setup/Patch/Data/{Name}.php` invoking…
- `Service/Importer/{Name}Importer.php` — chunked processing, idempotency checks
- Optional `Console/Command/{Name}Command.php` — CLI entry point
  (`bin/magento {vendor}:{module}:import [--dry-run]`)

#### Transformation

- `Setup/Patch/Data/{Name}.php` with SELECT → INSERT → DELETE inside a transaction.
- Idempotency: check whether destination already has the migrated row before inserting.

**2C — Refactor.** With the test green, tidy only what you touched; keep it green.

### Phase 3 — Verify

- `php -l` on each file.
- Run the Phase 2A test with `{ctx.runner} vendor/bin/phpunit` and confirm it now **passes**
  (it failed before 2B). Run the affected module's suite to confirm nothing else broke.
  Config, path form and what a container needs: `test-generate/references/running-tests.md`.
- The generated import command has its own optional `--dry-run`, which outputs what would be
  imported without writing.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).

### Phase 4 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/migrations/{Vendor}_{Module}-migration-{name}-{date}.md`. Add to it:

- Source described
- Target tables / entities
- Idempotency strategy
- Test path + red→green evidence (or the recorded integration gap if a test DB was unavailable)
- Re-run safety statement
- Rollback statement (if feasible)
- Migration command for the user to run

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/data-migration --module=<Vendor>_<Module> --type=seed|import|transform [source flags] [--allow-destructive] [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/Setup/Patch/Data/{Name}.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Service/Importer/{Name}Importer.php        # if import
{ctx.magento_root}/app/code/{Vendor}/{Module}/Console/Command/{Name}Command.php          # if CLI
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Integration/Setup/Patch/Data/{Name}Test.php  # test-first (Phase 2A)

{output_root}/migrations/{Vendor}_{Module}-migration-{name}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/data-patch-rules.md` — Phase 2: DataPatchInterface idempotency rules.
- `references/importer-patterns.md` — Phase 2, bulk import: chunked import patterns.
- `references/m1-to-m2-map.md` — Phase 1, Magento 1 source: common Magento 1 → 2 transformations.
- `references/idempotency-strategies.md` — Phase 1: hash-based, unique-constraint, lookup-then-insert.
- `references/rollback-strategies.md` — Phase 1, rollback or delete: when rollback is feasible; how to implement.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/data-patch-fixed-seed.php`
- `templates/data-patch-bulk-import.php`
- `templates/data-patch-transformation.php`
- `templates/importer-service.php`
- `templates/import-cli-command.php`

## Acceptance Criteria

- All generated patches implement `DataPatchInterface` and `getDependencies()`.
- All patches are idempotent.
- A test asserting **idempotency** (apply twice → identical state) was written and **watched to
  fail** before the patch existed, and passes after (integration when a test DB is available;
  otherwise a test-first unit test of the idempotency guard, with the integration gap recorded).
- For bulk imports, processing is chunked (default 500 rows).
- For transformations, source data is preserved until destination is verified.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| (after Phase 2) | `review` for the affected module |
