---
name: admin-form
version: 1.2.0
description: >-
  Generate a Magento 2 admin edit form (adminhtml UI component): form XML, DataProvider, buttons,
  New/Edit/Save/Delete controllers. Use to add an admin form, entity edit page or backend screen,
  with fieldsets, WYSIWYG, toggle, dynamic rows, file or image upload. For the grid use
  admin-listing.
---

# Magento 2 Adminhtml Form

Scaffold a backend entity **edit form** the modern way — a declarative
`view/adminhtml/ui_component/{entity}_form.xml` bound to a `DataProvider`, with button
blocks and `New`/`Edit`/`Save`/`Delete` controllers — wired to an existing listing grid.
Never the legacy `Magento\Backend\Block\Widget\Form`.

## Core Rules

- **Declarative UI component only.** The form is XML (`ui_component/{entity}_form.xml`) + a
  PHP `DataProvider`. Never generate `Block\Widget\Form` / `Block\Widget\Form\Container`.
- **The naming contract prevents the blank form.** These five names MUST agree, or the form
  renders empty with no error:
  1. form `<namespace>` and file name → `{entity}_form`
  2. `provider` in `js_config` → `{entity}_form.{entity}_form_data_source`
  3. `<dataSource name>` and `<dataProvider name>` → `{entity}_form_data_source`
  4. layout `<uiComponent name>` → `{entity}_form`
  5. layout handle file → `<route_id>_<controller>_edit.xml` (route id + controller path + action)
- **Button blocks are required.** The `<buttons>` in the form reference PHP block classes; the
  page errors if they are missing. Always emit `GenericButton` + `Back`, `Save`, `Delete`
  (and `SaveAndContinue` when save-and-continue is requested).
- **DataProvider shape is exact.** Extend `Magento\Ui\DataProvider\AbstractDataProvider`
  (modifier-less default) or `Magento\Ui\DataProvider\ModifierPoolDataProvider` (only when
  modifiers are requested). `getData()` returns `[ $id => [field => value, …] ]` — flat fields,
  keyed by entity id. Inject `DataPersistorInterface` so a failed save (and the New screen)
  repopulates. See `references/dataprovider-patterns.md`.
- **Save reads FLAT post data.** A standard UI form posts fields flat;
  `$this->getRequest()->getPostValue()` → `[{entity}_id, …fields]`. Do **not** unwrap a
  `data`/`general` key. Normalise empty id to `null` before `repository->save()`.
- **Only `EDITABLE_FIELDS` are saved.** `Save.php` drops every posted key that is not in that list, so it holds exactly the
  form's fields without the id. Add each new form field to it, also in a later change.
- **The modifier/Pool is an OPTIONAL surface.** Default to modifier-less for a new simple form.
  Generate a `Modifier` + `di-modifier-pool.xml` only when extending an existing form
  (product/customer) or building fields dynamically. See `references/modifier-patterns.md`.
- **acl.xml has no `translate` attribute.** `acl.xsd` allows only `id`, `title`, `sortOrder`,
  `disabled` on `<resource>`. `menu.xml` *does* allow `translate`. Mixing them fails xmllint.
- **No storefront handles.** The edit layout is just `<referenceContainer name="content"><uiComponent .../></referenceContainer>`. Do not add `<update handle="styles"/>` (storefront-only).
- **Edition awareness.** Detect `{ctx.edition}`. Content-staging tabs and B2B company forms are
  **Adobe Commerce only** — never emit staging wiring on Open Source. See
  `references/edition-differences.md`.
- **Test-first.** Write the failing test before the form code (red → green) and **watch it fail
  for the right reason**. See `context/references/tdd-discipline.md`.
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

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Abort with a clear message if the target module
does not exist (offer `module-create`) or if `{ctx.magento_root}` is unresolved.

### Phase 1 — Resolve Inputs

Ask for any missing values:

| Input | Default | Notes |
|-------|---------|-------|
| Target module | (ask) | Existing `{Vendor}_{Module}`; offer `module-create` if absent |
| Entity name | (ask) | PascalCase `{Entity}` + lowercase `{entity}` (e.g. `Faq`/`faq`) |
| Data loading | (ask) | Existing repository/collection for the entity (must exist) |
| Primary field | `{entity}_id` | The id column / request param / redirect key |
| Fields | (ask) | Each: code, label, `formElement`, `dataType`, required?, source options |
| Surfaces | (ask) | modifier? wysiwyg? toggle? dynamicRows? uploader? dependent fields? delete? save-and-continue? menu entry? |
| Listing to return to | (ask) | Name of the grid the Back button / save redirect target (or "none yet") |
| ACL resource | `{Vendor}_{Module}::{entity}` | Guards Save/Delete controllers |

Read `references/field-types.md` before you offer field options, `references/validation-rules.md` when a field has rules,
and `references/edition-differences.md` when a request may need Adobe Commerce, so the options match `{ctx.edition}`.

### Phase 2 — Plan (APPROVAL GATE)

Present the file plan (every path to create/modify, surfaces enabled, ACL/route/menu touches).
Wait for approval: `context/references/approval-gate.md`.

### Phase 3 — Test First, then Generate

**3A — Write the failing test (RED).** Before any form code, add a test under `Test/Integration/`
that boots the `DataProvider` and asserts `getData()` returns the entity shaped as
`[$id => [...]]`, plus a controller test (Save redirects + sets a success message; Edit 404s/
redirects for a missing id, renders for an existing one). If no test DB is available, fall back to
a unit test of any `Modifier::modifyMeta`/`modifyData` and **record the gap** in the Phase 5
report. Run it and confirm it fails for the right reason. See
`context/references/tdd-discipline.md` and
`test-generate/references/integration-patterns.md`.

**3B — Generate (GREEN).** Read `references/form-xml-anatomy.md`, `references/dataprovider-patterns.md` and
`references/controllers-and-routing.md` first. Per enabled surface also: `references/modifier-patterns.md`,
`references/dependent-fields.md`, `references/uploaders-wysiwyg.md`. Write the minimal files from `templates/` to turn 3A green:

- `templates/form.xml` → `view/adminhtml/ui_component/{entity}_form.xml`
- `templates/data-provider.php` → `Model/{Entity}/DataProvider.php`
- `templates/controller-new.php`, `controller-edit.php`, `controller-save.php`, `controller-delete.php`
- `templates/generic-button.php` + `back-button.php`, `save-button.php`, `delete-button.php`
  (+ `save-and-continue-button.php` when requested)
- `templates/routes.xml`, `acl.xml`, `menu.xml` (as needed), `layout-edit.xml`
- Optional: `templates/modifier.php` + `di-modifier-pool.xml` (modifier surface)

### Phase 4 — Verify

- `xmllint --noout` on every XML (`{ctx.tools.xmllint}`): form, layout, routes, acl, menu, di.
- `php -l` on every PHP file.
- Run the Phase 3A test with `{ctx.runner} vendor/bin/phpunit`; confirm it now **passes**; run
  the module suite to confirm no regressions.
- Confirm the five naming-contract names agree (the blank-form check). Read `references/pitfalls.md` when the form stays
  blank, does not save or gives a 404.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- Optionally run `review` on the module → zero Critical/High.
- `bash ${CLAUDE_SKILL_DIR}/scripts/verify-form.sh <module_root> {Entity}` runs the XML + PHP lints in one pass and prints
  each failure.

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/adminhtml-forms/{Vendor}_{Module}-form-{entity}-{date}.md`. Add to it:

- Surfaces enabled
- Test path + red→green evidence (or recorded gap)
- Next steps: `bin/magento setup:upgrade` (if di/routes/menu/acl changed), cache flush,
  `setup:di:compile` note for production
- The form's admin URL + ACL resource to grant
- Links to `review` and `test-generate`

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/admin-form --module=Acme_Faq --entity=Faq --primary=faq_id --wysiwyg=content --listing=acme_faq_listing [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/view/adminhtml/ui_component/{entity}_form.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/{Entity}/DataProvider.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Controller/Adminhtml/{Entity}/{New,Edit,Save,Delete}.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Block/Adminhtml/{Entity}/Edit/*Button.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/view/adminhtml/layout/{vendor_lower}_{entity}_{entity}_edit.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/adminhtml/{routes,menu,di}.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/acl.xml
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Integration/.../{Entity}FormTest.php   # test-first (Phase 3A)

{output_root}/adminhtml-forms/{Vendor}_{Module}-form-{entity}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/form-xml-anatomy.md` — Phase 3: `{entity}_form.xml` structure + the naming contract.
- `references/dataprovider-patterns.md` — Phase 3: DataProvider base classes, `getData()` shape, persistor.
- `references/modifier-patterns.md` — Phase 3, modifier surface: `ModifierInterface` + Pool (optional surface).
- `references/field-types.md` — Phase 1: `formElement`/`dataType` map; toggle, dynamicRows.
- `references/validation-rules.md` — Phase 1, fields with rules: `required-entry`, `validate-number`, custom + server-side.
- `references/dependent-fields.md` — Phase 3, dependent fields: show/hide via `imports`/`exports`, `switcherConfig`.
- `references/controllers-and-routing.md` — Phase 3: controllers, ACL, routes, layout handle derivation.
- `references/uploaders-wysiwyg.md` — Phase 3, uploader or WYSIWYG: image/file uploader controller + WYSIWYG wiring.
- `references/edition-differences.md` — Phase 1, a feature that may be Commerce-only: Open Source vs Adobe Commerce (staging, B2B).
- `references/pitfalls.md` — Phase 4: blank-form / silent-save / 404 root causes and fixes.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

Every file in `templates/` is named in Phase 3.

## Scripts

- `scripts/verify-form.sh <module_root>`: XML and PHP lints over the generated form, in one pass.

## Acceptance Criteria

- The five naming-contract names agree; the form loads existing data and saves it. Every form field is in `EDITABLE_FIELDS`.
- Button block classes exist for every `<button>` referenced by the form.
- DataProvider returns `[$id => [...]]` and injects `DataPersistorInterface`.
- `acl.xml` has no `translate` attribute; every XML passes `xmllint --noout`.
- A test asserting `getData()` shape **and** the Save/Edit controller behaviour was written and
  **watched to fail** before the form existed, and passes after (or the gap is recorded).
- No Commerce-only wiring emitted on Open Source.
- Passes `review` with zero Critical/High findings.

## Common Pitfalls Handled

| Pitfall | How the skill avoids it |
|---------|--------------------------|
| Blank form on Edit | The five-name naming contract is generated consistently |
| A new field never saves, no error | It is in `EDITABLE_FIELDS` of `Save.php` |
| Save writes empty/garbage rows | Flat `getPostValue()`; empty id normalised to `null` |
| Form errors on load | Button block classes always generated for referenced buttons |
| New-record / failed-save loses input | `DataPersistorInterface` injected into the DataProvider |
| `xmllint` fails on acl.xml | No `translate` attribute on `<resource>` |
| Blank content area | Layout handle derived as `<route_id>_<controller>_edit` |
| WYSIWYG renders as plain textarea | Canonical `formElement="wysiwyg"` + `wysiwygConfigData` |
| Commerce-only features on Open Source | Edition checked in Phase 1; staging/B2B gated |
| Legacy `Block\Widget\Form` | Skill refuses; declarative UI component only |

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| upstream | `module-create` — create the module first if absent |
| sibling | `eav-attribute` — add an attribute, then expose it on this form |
| downstream | `test-generate` — fuller unit/integration/MFTF coverage |
| gate | `review` — acceptance gate (zero Critical/High) |
| (caller) | `feature` — the admin-form slice of a feature |
