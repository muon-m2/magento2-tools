---
name: admin-listing
version: 1.2.0
description: >-
  Generate a Magento 2 admin grid (adminhtml UI-component listing): listing XML, DataProvider,
  columns, filters, actions column, mass actions. Use to add an admin grid, data grid or listing
  page, or a mass action. For the edit form use admin-form.
---

# Magento 2 Adminhtml Listing

Scaffold a backend entity **grid/listing** the modern way — a declarative
`view/adminhtml/ui_component/{entity}_listing.xml` bound to a `DataProvider`, with an actions
column, mass-action controllers, and an `Index` controller — optionally wired to a sibling edit
form. Never the legacy `Magento\Backend\Block\Widget\Grid`.

## Core Rules

- **Declarative UI component only.** The listing is XML (`ui_component/{entity}_listing.xml`) + a
  PHP `DataProvider`. Never generate `Block\Widget\Grid` / `Block\Widget\Grid\Container`.
- **The naming contract prevents the empty grid.** These five names MUST agree, or the grid
  renders empty with no error:
  1. file name → `{vendor_lower}_{module_lower}_{entity}_listing.xml`
  2. `js_config` → `provider` → `{LISTING}.{SOURCE}` where `LISTING={vendor_lower}_{module_lower}_{entity}_listing` and `SOURCE={LISTING}_data_source`
  3. `<settings>` → `<deps>` → `<dep>` → `{LISTING}.{SOURCE}`
  4. `<dataSource name>` and inner `<dataProvider name>` → both `{SOURCE}`
  5. `<columns name>` → `{vendor_lower}_{module_lower}_{entity}_columns` (referenced by `<spinner>`)
- **Default DataProvider is `AbstractDataProvider` + `CollectionFactory`.** `AbstractDataProvider::getData()` already returns the grid shape (`['items' => [...], 'totalRecords' => N]`) — do NOT override `getData()`. Inject `CollectionFactory` and assign `$this->collection`. See `references/dataprovider-wiring.md`.
- **Optional SearchResult path.** For joins or large grids, swap the PHP DataProvider for the generic `Magento\Framework\View\Element\UiComponent\DataProvider\DataProvider` plus a `di.xml` `CollectionFactory.collections` map pointing to `Grid\Collection extends SearchResult`. The `di-listing.xml` template handles this. See `references/dataprovider-wiring.md` and `references/grid-collection.md`.
- **`selectionsColumn` is required for mass actions.** Without `<selectionsColumn name="ids">`, the mass-action checkboxes never appear and mass actions are silently inert.
- **`actionsColumn` must carry the correct `indexField`.** The `indexField` setting in `<actionsColumn>` must match the primary key column (e.g. `faq_id` for `faq`). A mismatch produces blank or broken edit/delete URLs.
- **Reuse the form's acl/menu/routes when present.** If `admin-form` already created `etc/adminhtml/routes.xml`, `etc/acl.xml`, and `etc/adminhtml/menu.xml` for the same module, do not overwrite them — merge only the listing's ACL resource if absent. Create them when the listing is standalone. **When reusing, the listing's own generated artifacts must reference the FORM's route-id (`{vendor_lower}_{entity}`) and ACL resource (`{Vendor}_{ModuleName}::{entity}`)** — in the `Index`/mass-action controllers' `ADMIN_RESOURCE`, the `<aclResource>` in `{entity}_listing.xml`, the layout handle, the menu `action`/`resource`, and the actions-column Edit/Delete/Add-New URLs — **not** this skill's standalone `{vendor_lower}_{module_lower}` / `::main` defaults, which would not match what the form created (an admin route-404 / access-denied on Edit and Delete). The two skills must resolve to one route-id and one base ACL resource for the same module.
- **Layout uses `admin-1column`.** The listing layout (`layout-index.xml`) must declare `layout="admin-1column"` — a full-width grid. `admin-2columns-left` leaves an empty left column.
- **Never assume a running Magento instance.** Generate files; do not call `bin/magento` or hit the database during generation. `setup:upgrade` is a post-gen command listed in the Phase 5 report.
- **Edition awareness.** Detect `{ctx.edition}`. A basic grid is Open Source-compatible. Flag Commerce-only features (e.g. advanced column types, staging) and gate them. See `references/edition-differences.md`.
- **Test-first.** Write the failing test before the listing code (red → green) and watch it fail for the right reason. See `context/references/tdd-discipline.md`.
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

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Abort with a clear message if the target module does
not exist (offer `module-create`) or if `{ctx.magento_root}` is unresolved.

### Phase 1 — Resolve Inputs

Ask for any missing values:

| Input | Default | Notes |
|-------|---------|-------|
| Target module | (ask) | Existing `{Vendor}_{Module}`; offer `module-create` if absent |
| Entity name | (ask) | PascalCase `{EntityName}` + lowercase `{entity}` (e.g. `Faq`/`faq`) |
| Primary key column | `{entity}_id` | The id column referenced by `selectionsColumn` and `actionsColumn`; matches the paired form's `getParam('{entity}_id')` |
| Columns | (ask) | Each: name, label, column type, filter type, sortOrder |
| Has status field? | (ask) | Enables MassStatus controller + enable/disable mass actions |
| Paired form? | (ask) | Name of the edit form (used for actions column routes); "none" if standalone |
| Performance path? | No | Use `SearchResult` + `di` map when joins / large tables are needed |
| ACL resource | `{Vendor}_{Module}::main` | Guards Index + mass controllers |

Read `references/columns-and-types.md` before you offer column options, and `references/edition-differences.md` when a
request may need Adobe Commerce.

### Phase 2 — Plan (APPROVAL GATE)

Present the file plan (every path to create/modify, surfaces enabled, ACL/route/menu touches,
DataProvider wiring chosen). Wait for approval: `context/references/approval-gate.md`.

### Phase 3 — Test First, then Generate

**3A — Write the failing test (RED).** Before any listing code, add a test under `Test/Integration/`
that boots the `DataProvider` and asserts `getData()` returns the grid shape
(`['items' => [...], 'totalRecords' => N]`), plus a controller test (Index returns HTTP 200 and
the correct page title; MassDelete processes the correct collection). If no test DB is available,
fall back to a unit test of the DataProvider construction and **record the gap** in the Phase 5
report. Run it and confirm it fails for the right reason. See
`context/references/tdd-discipline.md`.

**3B — Generate (GREEN).** Read `references/listing-xml-anatomy.md`, `references/dataprovider-wiring.md` and
`references/controllers-and-routing.md` first. Per choice also: `references/mass-actions.md`,
`references/pairing-with-form.md` (a paired form), `references/grid-collection.md` (performance path). Write the minimal
files from `templates/` to turn 3A green:

- `templates/listing.xml` → `view/adminhtml/ui_component/{vendor_lower}_{module_lower}_{entity}_listing.xml`
- `templates/data-provider.php` → `Ui/DataProvider/{EntityName}DataProvider.php`
- `templates/column-actions.php` → `Ui/Component/Listing/Column/{EntityName}Actions.php`
- `templates/controller-index.php` → `Controller/Adminhtml/{EntityName}/Index.php`
- `templates/controller-mass-delete.php` → `Controller/Adminhtml/{EntityName}/MassDelete.php`
- `templates/controller-mass-status.php` → `Controller/Adminhtml/{EntityName}/MassStatus.php` (when status surface enabled)
- `templates/layout-index.xml` → `view/adminhtml/layout/{vendor_lower}_{module_lower}_{entity}_index.xml`
- `templates/routes.xml`, `acl.xml`, `menu.xml` (created-if-absent / merged-from-form)
- Optional: `templates/di-listing.xml` + `templates/grid-collection.php` (SearchResult path)

### Phase 4 — Verify

- `xmllint --noout` on every XML (`{ctx.tools.xmllint}`): listing, layout, routes, acl, menu, di.
- `php -l` on every PHP file.
- Run the Phase 3A test with `{ctx.runner} vendor/bin/phpunit`; confirm it now **passes**; run the module suite to confirm no regressions.
- Confirm the five naming-contract names agree (the empty-grid check). Read `references/pitfalls.md` when the grid is empty
  or an action does nothing.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- Optionally run `review` on the module → zero Critical/High.
- `bash ${CLAUDE_SKILL_DIR}/scripts/verify-listing.sh <module_root> {EntityName}` runs the XML + PHP lints in one pass and
  prints each failure.

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/adminhtml-listings/{Vendor}_{Module}-listing-{entity}-{date}.md`. Add to it:

- Surfaces enabled
- Test path + red→green evidence (or recorded gap)
- Next steps: `bin/magento setup:upgrade` (if di/routes/menu/acl changed), cache flush, `setup:di:compile` note for production
- The listing's admin URL + ACL resource to grant
- Links to `review` and `test-generate`

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/admin-listing --module=Acme_Faq --entity=Faq --primary=faq_id --status --paired-form=acme_faq_faq [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/view/adminhtml/ui_component/{vendor_lower}_{module_lower}_{entity}_listing.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/Ui/DataProvider/{EntityName}DataProvider.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Ui/Component/Listing/Column/{EntityName}Actions.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Controller/Adminhtml/{EntityName}/Index.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Controller/Adminhtml/{EntityName}/MassDelete.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Controller/Adminhtml/{EntityName}/MassStatus.php  # status surface
{ctx.magento_root}/app/code/{Vendor}/{Module}/view/adminhtml/layout/{vendor_lower}_{module_lower}_{entity}_index.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/adminhtml/{routes,menu}.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/acl.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/di.xml                             # optional: SearchResult path
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/ResourceModel/{EntityName}/Grid/Collection.php  # optional
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Integration/.../{EntityName}ListingTest.php    # test-first

{output_root}/adminhtml-listings/{Vendor}_{Module}-listing-{entity}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/listing-xml-anatomy.md` — Phase 3: `{entity}_listing.xml` structure + the 5-place naming contract.
- `references/dataprovider-wiring.md` — Phase 3: default `AbstractDataProvider` path vs optional `SearchResult`+di path.
- `references/columns-and-types.md` — Phase 1: text/select/date/actionsColumn, filters, options sources, sortOrder.
- `references/mass-actions.md` — Phase 3, mass actions: selectionsColumn + massaction + MassDelete/MassStatus controllers + Filter pattern.
- `references/grid-collection.md` — Phase 3, performance path: SearchResult collection (joins, mainTable/resourceModel, `_initSelect`).
- `references/controllers-and-routing.md` — Phase 3: Index + mass controllers, ADMIN_RESOURCE, routes, layout handles.
- `references/edition-differences.md` — Phase 1, a feature that may be Commerce-only: Open Source vs Adobe Commerce grid notes.
- `references/pairing-with-form.md` — Phase 3, paired form: actions column / Add-New button targeting the form's routes; reusing acl/menu/routes; `admin-1column` layout.
- `references/pitfalls.md` — Phase 4: empty grid, inert mass actions, broken actionsColumn, wrong layout handle.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

Every file in `templates/` is named in Phase 3.

## Scripts

- `scripts/verify-listing.sh <module_root>`: XML and PHP lints over the generated listing, in one pass.

## Acceptance Criteria

- The five naming-contract names agree; the grid loads rows and paginates.
- `selectionsColumn` present and `actionsColumn` carries the correct `indexField`.
- DataProvider returns the grid shape without overriding `getData()`.
- `acl.xml` has no `translate` attribute; every XML passes `xmllint --noout`.
- A test asserting DataProvider construction + grid shape **and** the Index controller render was written and **watched to fail** before the listing existed, and passes after (or the gap is recorded).
- No Commerce-only wiring emitted on Open Source.
- Passes `review` with zero Critical/High findings.

## Common Pitfalls Handled

| Pitfall | How the skill avoids it |
|---------|--------------------------|
| Empty grid | The five-name naming contract is generated consistently |
| Mass actions inert | `selectionsColumn` always generated before any `<massaction>` element |
| Broken edit/delete URLs | `actionsColumn indexField` matches the primary key column |
| Wrong layout (empty left column) | `admin-1column` declared in `layout-index.xml` |
| DataProvider returns wrong shape | `AbstractDataProvider::getData()` not overridden — grid shape by default |
| `xmllint` fails on acl.xml | No `translate` attribute on `<resource>` |
| Empty grid on SearchResult path | `di.xml` collections map key matches `{SOURCE}` name byte-for-byte |
| Commerce-only features on Open Source | Edition checked in Phase 1; advanced features gated |
| Legacy `Block\Widget\Grid` | Skill refuses; declarative UI component only |

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| upstream | `module-create` — create the module first if absent; defers here for standalone grids |
| sibling | `admin-form` — the edit form this listing's actions column links to |
| downstream | `test-generate` — fuller unit/integration/MFTF coverage |
| gate | `review` — acceptance gate (zero Critical/High) |
| (caller) | `feature` — the admin-listing slice of a feature |
