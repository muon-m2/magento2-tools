---
name: eav-attribute
version: 1.4.1
description: >-
  Add a product, customer, customer address or category attribute (EAV) to Magento 2 through an
  idempotent data patch, with scope, input type, source/backend/frontend models and form or grid
  visibility. For other data seeding or migration use data-migration.
---

# Magento 2 EAV Attribute

Add a product, customer, customer-address, or category attribute via an idempotent data
patch with correct backend / source / frontend models, scope, store-view handling, and
indexer integration.

## Core Rules

- **One attribute per patch.** Each `Add{Code}Attribute.php` adds exactly one attribute.
  Bundling multiple attributes per patch makes failures harder to recover from.
- **Idempotent.** Re-running `setup:upgrade` must not duplicate the attribute. Use
  `EavSetup::getAttribute()` check before adding.
- **`getDependencies()` always present.** Even when empty, the method must be implemented.
- **Use the matching Setup factory.** Product → `EavSetupFactory`; Customer →
  `CustomerSetupFactory`; etc. Mixing factories breaks the patch.
- **No legacy `Setup/InstallData.php`.** Use `Setup/Patch/Data/` only.
- **Generate companions only when needed.** Source model only for select/multiselect;
  backend model only for date/image/price/multiselect/non-trivial; frontend model only
  when explicitly requested.
- **Test-first for the attribute effect.** Write the failing integration test before the patch
  (red → green → refactor) and **watch it fail for the right reason**. It asserts the attribute
  exists after the patch runs with the declared **scope** (`is_global`), `frontend_input`, and
  any backend/source model wiring — plus **idempotency** (patch runs twice → no duplicate, no
  error). Behaviour-bearing source/backend models get a test-first **unit** test (e.g. the source
  model's `toOptionArray()`). See `context/references/tdd-discipline.md`.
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

### Phase 1 — Resolve Inputs

Ask for any missing values:

| Input                             | Default | Notes                                                                         |
|-----------------------------------|---------|-------------------------------------------------------------------------------|
| Entity type                       | (ask)   | `product`, `customer`, `customer_address`, `category`                         |
| Module to host the patch          | (ask)   | Existing `{Vendor}_{Module}` or new                                           |
| Attribute code                    | (ask)   | snake_case, ≤ 30 chars                                                        |
| Attribute label                   | (ask)   | Human-readable                                                                |
| Input type                        | text    | text, textarea, select, multiselect, date, boolean, price, image, media_image |
| Scope                             | store   | global, website, store                                                        |
| Required                          | false   | true/false                                                                    |
| Source model                      | none    | Required if select/multiselect                                                |
| Backend model                     | none    | Required for multiselect, image, date, price                                  |
| Frontend model                    | none    | Optional                                                                      |
| Used in product listing           | false   | Triggers flat-table inclusion                                                 |
| Used for sorting                  | false   | Triggers flat-table inclusion                                                 |
| Filterable in catalog search      | false   | Layered nav                                                                   |
| Searchable                        | false   | Catalog search index                                                          |
| Visible on storefront             | true    | Triggers system attribute group assignment                                    |
| Apply to product types            | all     | Restrict to simple, configurable, etc.                                        |
| Form / grid visibility (customer) | varies  | `is_used_in_grid`, `is_visible_in_grid` etc.                                  |

Read `references/input-types.md` before you settle the input type (it names the required models), `references/entity-types.md`
for the entity, and `references/scope-rules.md` when the scope is not clear.

### Phase 2 — Plan (APPROVAL GATE)

Present the file plan:

- `Setup/Patch/Data/Add{AttributeCode}Attribute.php`
- Optionally: source model `Model/Source/{AttributeCode}.php`
- Optionally: backend model `Model/Attribute/Backend/{AttributeCode}.php`
- Optionally: frontend model `Model/Attribute/Frontend/{AttributeCode}.php`
- Optionally: indexer/system attribute registration in `etc/indexer.xml`
- Optionally: DI binding for source model in `etc/di.xml`

Wait for approval: `context/references/approval-gate.md`.

### Phase 3 — Test First, then Generate

**3A — Write the failing test (RED).** Before any patch code, add an integration test under
`Test/Integration/` that loads the attribute (via the entity's attribute repository / EAV config)
and asserts it exists with the declared scope, input type, and backend/source wiring, plus
idempotency (running the patch twice does not duplicate or error). Follow
`context/references/tdd-discipline.md` and the integration patterns in
`test-generate/references/integration-patterns.md`. Run it and **confirm it fails for
the right reason** (attribute absent), not a setup error. If no Magento test DB is available,
follow the *tiered fallback*: for an attribute with a behavioural source/backend model, write a
test-first unit test of that model; record the integration gap in the Phase 5 report.

**3B — Generate the patch (GREEN).** Write the minimal patch to turn 3A green, using the
entity-specific template:

- `templates/eav-add-product-attribute-patch.php`
- `templates/eav-add-customer-attribute-patch.php`
- `templates/eav-add-customer-address-attribute-patch.php`
- `templates/eav-add-category-attribute-patch.php`

Plus companion templates as needed, each after its reference:

- `templates/source-model.php` — `references/source-model-patterns.md`
- `templates/backend-model.php` — `references/backend-model-patterns.md`
- `templates/frontend-model.php` — `references/frontend-impact.md`, also for listing, sorting, search and layered nav

### Phase 4 — Verify

- `php -l` on every generated file.
- Run the Phase 3A test with `{ctx.runner} vendor/bin/phpunit` and confirm it now **passes**
  (it failed before 3B); run the affected module's suite to confirm nothing else broke.
  Config, path form and what a container needs: `test-generate/references/running-tests.md`.
- `composer validate` if composer.json was modified.
- Verify dependencies in `getDependencies()` reference existing classes.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/eav-attributes/{Vendor}_{Module}-eav-{code}-{date}.md`. Add to it:

- Test path + red→green evidence (or the recorded integration gap if no test DB was available)
- Next steps: `bin/magento setup:upgrade`, a reindex hint if the attribute is searchable /
  filterable, a cache flush hint

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/eav-attribute --entity=product --code=acme_color --label="Acme Color" --type=select --module=Acme_Catalog [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/Setup/Patch/Data/Add{Code}Attribute.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/Source/{Code}.php          # if applicable
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/Attribute/Backend/{Code}.php # if applicable
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Integration/.../Add{Code}AttributeTest.php  # test-first (Phase 3A)

{output_root}/eav-attributes/{Vendor}_{Module}-eav-{code}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/entity-types.md` — Phase 1: per-entity-type input map.
- `references/input-types.md` — Phase 1: each input type's required backend/source model.
- `references/scope-rules.md` — Phase 1, unclear scope: global vs website vs store semantics.
- `references/source-model-patterns.md` — Phase 3, a source model: standard source model implementations.
- `references/backend-model-patterns.md` — Phase 3, a backend model: standard backend model implementations.
- `references/frontend-impact.md` — Phase 3, a storefront attribute: listing, sorting, search, layered nav.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

Every file in `templates/` is named in Phase 3. `module-create` uses these same files for a new module.

## Acceptance Criteria

- Generated patch is idempotent.
- An integration test asserting the attribute's scope/input-type/wiring **and** idempotency was
  written and **watched to fail** before the patch existed, and passes after (or, when no test DB
  is available, a test-first unit test covers a behavioural source/backend model and the
  integration gap is recorded).
- Patch implements `DataPatchInterface` and uses the correct `*SetupFactory` for the
  entity type.
- Source/backend/frontend model is generated only when actually required.
- Generated patch passes `review` with zero Critical/High findings.

## Common Pitfalls Handled

| Pitfall                                            | How the skill avoids it                      |
|----------------------------------------------------|----------------------------------------------|
| Forgetting `getDependencies()` returns             | Always emitted, even when empty              |
| `addAttribute` without `apply_to` for product type | Asked in Phase 1                             |
| `is_global` set wrong                              | Asked in Phase 1; default `store`            |
| Missing DI for source model                        | Generated when source model used             |
| Missing `is_used_in_grid` / `is_visible_in_grid`   | Asked in Phase 1                             |
| Legacy `Setup/InstallData.php`                     | Skill refuses; uses `Setup/Patch/Data/` only |

## Related Skills

| Phase    | Skill                                                                         |
|----------|-------------------------------------------------------------------------------|
| 0        | `context`                                                            |
| (caller) | `feature` Phase 5 — when blueprint declares EAV attributes |
