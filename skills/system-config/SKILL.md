---
name: system-config
version: 1.2.0
description: >-
  Add store configuration to an existing Magento 2 module: system.xml field, config.xml default,
  ACL, typed config reader. Use for 'add a config field', toggle or API-key setting in Stores >
  Configuration. A form to edit records: admin-form. New module: module-create.
---

# Magento 2 System Config

Add admin Stores → Configuration settings to an existing Magento 2 module: `system.xml`
section/group/field declarations, `config.xml` defaults, `acl.xml` resource, optional
source and backend models, and a typed `Config` reader that wraps `ScopeConfigInterface`.

## Core Rules

- **Config path convention:** `{vendor_lower}_{module_lower}/{GroupId}/{FieldId}` (all
  lowercase). The section id is the first segment only when it differs from
  `{vendor_lower}_{module_lower}`; typically one module owns one section. See
  `context/references/naming.md`.
- **Secrets use the Encrypted backend model.** Any API key or password field must declare
  `backend_model="Magento\Config\Model\Config\Backend\Encrypted"` and `type="obscure"` in
  `system.xml`. The typed reader decrypts via `encryptor->decrypt()` before returning.
- **Never read config ad-hoc in business code.** All `ScopeConfigInterface::getValue()`
  calls must go through the generated typed reader. Business classes receive the reader
  via DI; they never import `ScopeConfigInterface` directly.
- **ACL.** The config resource node nests under `{Vendor}_{Module}::config` (a child of
  `{Vendor}_{Module}::main`, under `Magento_Config::config` conceptually in the ACL tree).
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

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Abort if `{ctx.magento_root}` is unresolved. If the target module does
not exist, stop and offer `module-create` first — do not scaffold config into a
non-existent module.

### Phase 1 — Resolve Inputs

Ask for any missing values in one batch:

| Input | Default | Notes |
|-------|---------|-------|
| Module | (ask) | Existing `{Vendor}_{Module}` |
| Section id | `{vendor_lower}_{module_lower}` | snake_case, appears in Stores → Config sidebar |
| Section label | (ask) | Human-readable, e.g. `"Acme Checkout"` |
| Section tab | `general` | Tab id in Stores → Config, e.g. `general`, `catalog`, `sales` |
| Group(s) | (ask) | One or more group ids (snake_case) + labels |
| Fields per group | (ask) | Per field: id, label, type, sortOrder, showInDefault, showInWebsite, showInStore, source\_model?, backend\_model?, comment?, depends? |
| Generate typed reader? | yes | Creates `Model/Config.php` + `Test/Unit/Model/ConfigTest.php` |

Read `references/field-types.md` before you offer field types, and `references/scope-and-paths.md` before you propose
paths and scopes.

### Phase 2 — Plan (APPROVAL GATE)

Present every file to create or modify. Typical file set:

- `etc/adminhtml/system.xml` (merge) — section/group/field tree
- `etc/config.xml` (merge) — `<default>` values
- `etc/acl.xml` (merge) — config ACL resource
- `Model/Config/Source/{SourceName}.php` — for each select/multiselect field (optional)
- `Model/Config/Backend/{BackendModelName}.php` — for each custom backend model (optional)
- `Model/Config.php` — typed reader (when requested)
- `Test/Unit/Model/ConfigTest.php` — unit test for the typed reader
- `Test/Unit/Model/Config/Source/{SourceName}Test.php` — unit test per source model

Wait for approval:
`context/references/approval-gate.md`.

### Phase 3 — Test First, then Generate

**3A — Write the failing tests (RED).** Before generating implementation code, write
tests that express expected behaviour and confirm they fail for the right reason:

- **Typed reader test** (`Test/Unit/Model/ConfigTest.php`): mock
  `Magento\Framework\App\Config\ScopeConfigInterface` and
  `Magento\Store\Model\ScopeInterface`; for each getter assert that `getValue` (or
  `isSetFlag` for boolean/toggle fields) is called with the exact config path
  `{vendor_lower}_{module_lower}/{GroupId}/{FieldId}` and the correct scope constant,
  and that the return value is cast to the declared type. Use real
  `self::assertSame(...)` and `expects(self::once())` mock expectations — no
  `markTestIncomplete`, no `self::assertTrue(true)`.
- **Source model test** (per source model): assert that `toOptionArray()` returns an
  array whose entries each have `value` and `label` keys.

Follow `context/references/tdd-discipline.md`. Run tests and confirm they fail
for the right reason.

**3B — Generate implementation (GREEN).** Write the minimal code to make the 3A tests
pass, using the templates:

- `${CLAUDE_SKILL_DIR}/templates/system.xml`
- `${CLAUDE_SKILL_DIR}/templates/config.xml`
- `${CLAUDE_SKILL_DIR}/templates/acl.xml`
- `${CLAUDE_SKILL_DIR}/templates/source-model.php`
- `${CLAUDE_SKILL_DIR}/templates/backend-model.php`
- `${CLAUDE_SKILL_DIR}/templates/config-reader.php`
- `${CLAUDE_SKILL_DIR}/templates/test-config-reader-unit.php`
- `${CLAUDE_SKILL_DIR}/templates/test-source-model-unit.php`

Read `references/system-xml-anatomy.md` and `references/config-reader-pattern.md` before generating, and
`references/encrypted-fields.md` for a secret field.

### Phase 4 — Verify

- `php -l` on every generated `.php` file.
- `xmllint --noout` on every generated `.xml` file.
- Run the Phase 3A tests with `{ctx.runner} vendor/bin/phpunit` and confirm they now
  **pass** (they failed before 3B).
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- Run `review --diff` (gate: zero Critical/High findings).
- Check that admin path `Stores → Configuration → {SectionLabel}` shows the group and
  fields (manual or via `bin/magento config:show` in a running instance).

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/system-config/{Vendor}_{Module}-config-{section}-{date}.md`. Add to it:

- Admin path: `Stores → Configuration → {SectionLabel}`
- Config paths (one per field: `{vendor_lower}_{module_lower}/{GroupId}/{FieldId}`)
- ACL resource: `{Vendor}_{Module}::config`
- Default values (from `config.xml`)
- Test path + red→green evidence
- Next steps: `bin/magento setup:upgrade` + `bin/magento cache:flush` commands

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/system-config --module=Acme_Checkout --section=acme_checkout --group=general --field=enable_feature --type=select
/system-config --module=Acme_Catalog --section=acme_catalog --group=api --field=api_key --type=obscure [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/adminhtml/system.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/config.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/acl.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/Config/Source/{SourceName}.php   # optional
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/Config/Backend/{BackendModelName}.php  # optional
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/Config.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/Model/ConfigTest.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/Model/Config/Source/{SourceName}Test.php  # optional

{output_root}/system-config/{Vendor}_{Module}-config-{section}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `${CLAUDE_SKILL_DIR}/references/system-xml-anatomy.md` — Phase 3: section/group/field
  structure, scope flags, depends, source/backend/frontend model hooks.
- `${CLAUDE_SKILL_DIR}/references/field-types.md` — Phase 1: text, select, multiselect, textarea,
  file, obscure (password), button-via-frontend_model.
- `${CLAUDE_SKILL_DIR}/references/scope-and-paths.md` — Phase 1: default/website/store scope,
  config_path convention, showInDefault/Website/Store flags.
- `${CLAUDE_SKILL_DIR}/references/config-reader-pattern.md` — Phase 3: ScopeConfigInterface +
  ScopeInterface, store-aware getters, isSetFlag for booleans, type casting.
- `${CLAUDE_SKILL_DIR}/references/encrypted-fields.md` — Phase 3, a secret field: Encrypted backend model,
  type="obscure", reading via getValue + decrypt.
- `context/references/naming.md` — naming conventions (including config path).
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/system.xml` → `etc/adminhtml/system.xml` (merge)
- `templates/config.xml` → `etc/config.xml` (merge)
- `templates/acl.xml` → `etc/acl.xml` (merge)
- `templates/source-model.php` → `Model/Config/Source/{SourceName}.php`
- `templates/backend-model.php` → `Model/Config/Backend/{BackendModelName}.php`
- `templates/config-reader.php` → `Model/Config.php`
- `templates/test-config-reader-unit.php` → `Test/Unit/Model/ConfigTest.php`
- `templates/test-source-model-unit.php` → `Test/Unit/Model/Config/Source/{SourceName}Test.php`

## Acceptance Criteria

- All generated files pass `php -l` / `xmllint --noout`.
- Config paths match the pattern `{vendor_lower}_{module_lower}/{GroupId}/{FieldId}`.
- Secrets use `type="obscure"` + Encrypted backend model.
- No raw `ScopeConfigInterface` usage outside the typed reader.
- ACL resource `{Vendor}_{Module}::config` is declared.
- Unit test mocks `ScopeConfigInterface`, asserts exact path + scope, asserts type cast.
- Source model test asserts `toOptionArray()` returns the correct array shape.
- `review --diff` returns zero Critical/High findings.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| Before (if module absent) | `module-create` |
| Form for config data (not store config) | `admin-form` |
| After | `review --diff` |
