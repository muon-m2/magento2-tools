---
name: widget
version: 1.1.2
description: >-
  Add a Magento 2 CMS widget (etc/widget.xml, block with parameters, template, tests) to an
  existing module. Use for 'add a widget', or to insert X from Content > Widgets, the WYSIWYG
  editor or a widget directive. Not for JS widgets: frontend or breeze-adapt. New module:
  module-create.
---

# Magento 2 CMS Widget Scaffold

Scaffold a CMS widget onto an **existing** Magento 2 module. A widget is a block that a
store admin can drop onto pages without touching code — from **Content → Widgets** (a
*widget instance* bound to layout containers), from the WYSIWYG editor's *Insert Widget*
button, or from a `{{widget type="..." ...}}` directive inside CMS page/block content.
Produces `etc/widget.xml`, the `Magento_Widget` dependency, the block class, the storefront
template, and the tests that prove the parameter contract.

## Core Rules

- **Widget id convention:** `{vendor_lower}_{module_lower}_{widget}` — all lowercase,
  underscore-separated, where `{vendor_lower}` / `{module_lower}` are the snake_case forms
  from `context/references/naming.md` (`OrderExport` → `order_export`) and `{widget}` is
  the snake_case widget class name **minus a duplicated leading `{module_lower}_`**:
  `Acme_Promo` + `PromoBanner` → `acme_promo_banner`. The id must be unique in the whole store.
- **The block contract.** The class extends `Magento\Framework\View\Element\Template` and
  implements `Magento\Widget\Block\BlockInterface`; without it the widget renders as an empty string. `$_template` holds
  the fully-qualified path `{Vendor}_{Module}::widget/{template_name}.phtml`.
- **Every parameter arrives as a string,** a multiselect comma-joined. The block owns **typed accessors** with
  defaults and coercion (`getTitle(): string`, `getItemsCount(): int`,
  `isShowTitle(): bool`); templates never read raw `getData()`.
- **Parameter-aware cache key.** Override `getCacheKeyInfo()` to append every parameter
  value to `parent::getCacheKeyInfo()`. Otherwise, once `cache_lifetime` is set, all instances show the same fragment.
- **No business logic in the block.** Data loading (products, CMS entities, API calls)
  belongs in a constructor-injected service or ViewModel the block delegates to. Tests mock
  the delegate. A widget that renders persisted entities also implements
  `Magento\Framework\DataObject\IdentityInterface` so full-page cache invalidates on save.
- **Theme-neutral template.** Plain PHP + semantic HTML, `$escaper` on every output, no
  jQuery / Knockout / RequireJS / `data-mage-init`: the same file renders under Luma, Hyvä and Breeze.
  JS behaviour is a separate task for `frontend` or `breeze-adapt`.
- **`<containers>` ↔ `template` parameter contract.** Each `<container>/<template value>`
  must equal an `<option name>` of the `template` select parameter; otherwise that
  container offers no template in the widget-instance form. Omit `<containers>` entirely
  to allow every layout container.
- **Selects need a source.** `select` / `multiselect` parameters declare either inline
  `<options>` (`selected="true"` = the form default) or `source_model="..."` (an `OptionSourceInterface`, without a
  declarable default). `<value>` on a `text` parameter is its form default.
- **Declare every dependency.** `etc/module.xml` gains
  `<sequence><module name="Magento_Widget"/></sequence>` and `composer.json` gains a
  **bounded** `magento/module-widget` requirement; every other module whose class
  `widget.xml` names (a source model, a chooser block, `Magento_CatalogWidget` for
  `conditions`) is declared the same way. After any edit of `widget.xml` run
  `{ctx.magento_cli} cache:clean config block_html full_page layout`; a changed sequence
  additionally needs `{ctx.magento_cli} setup:upgrade`.
- **Email compatibility is opt-in.** `is_email_compatible="true"` lists the widget in the
  email-template editor; such widgets must emit inline-styled, JS-free HTML with absolute
  URLs. Default is `false`.
- **Coding style.** PER-CS 3.0; where the Magento 2 standard differs, it wins. Gate: `phpcs --standard=Magento2`.
  `declare(strict_types=1)` on every file; no `final` on any class.
- **Shared rules.** Read `context/references/shared-rules.md` before Phase 1, once per conversation. Run scripts,
  do not read them. Open a reference at the phase that names it, not before.
- **Source of truth.** Generate from the templates and references, with the overrides in `.claude/m2/` first. Never
  read other modules under `app/code`, `vendor/` or Magento core to learn how something is done. Only the target
  and the contract of a declared dependency may be read.
- **Dry run.** `--dry-run` asks for no approval, writes no project file and calls no other skill. It prints the files
  with their diffs, and the commands.
- **After a context compaction,** re-read the reference for the phase in progress before continuing.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Abort if `{ctx.magento_root}` is unresolved.

**Hard stop if the target module does not exist.** Check
`{ctx.magento_root}/app/code/{Vendor}/{Module}/registration.php`. If absent, offer
`module-create` and abort — do not scaffold into a non-existent module.

Read `{ctx.theme.frontend}` and `{ctx.theme.breeze}` for the theme notes in Phase 5. They
do not change what is generated — the template is theme-neutral — but they change the
follow-up advice (Hyvä Tailwind registration, Breeze JS routing). A `null` theme is
reported as "active theme unknown", never assumed to be Luma. Note `{ctx.magento_version}`
for the integration-test attribute choice in Phase 3.

### Phase 1 — Resolve Inputs

Ask for any missing values in one batch. The flags in **Inputs** cover identity only;
parameters, containers and the data source are collected conversationally.

| Input | Default | Notes |
|-------|---------|-------|
| Module | (ask) | Existing `{Vendor}_{Module}` |
| Widget class name | (ask) | PascalCase, e.g. `PromoBanner`; placed in `Block/Widget/` |
| Widget id | derived | `{vendor_lower}_{module_lower}_{widget}` per the Core Rule, e.g. `acme_promo_banner`; `--id` overrides |
| Widget label | (ask) | Shown in the admin widget-type dropdown and WYSIWYG insert dialog |
| Widget description | (ask) | One sentence, shown next to the label in admin |
| Parameters | template set | Per parameter: name, `xsi:type` (`text` / `select` / `multiselect` / `block` / `conditions`), label, required, default, `<options>` or `source_model`, `depends`. The template ships `title` (text, required), `show_title` (inline Yes/No select, default Yes), `items_count` (text, default 5), `template` (select) — extend or replace |
| Template file name | derived | snake_case of the class name (`PromoBanner` → `promo_banner`) → `view/frontend/templates/widget/{template_name}.phtml` |
| Containers | `content`, `sidebar.main`, `sidebar.additional` | Restricts placement in the widget-instance form; say "unrestricted" to omit `<containers>` |
| Email compatible | `false` | `true` only for JS-free, inline-styled output |
| Placeholder image | none | Optional `{Vendor}_{Module}::images/widget/{widget_id}.png` shown in the WYSIWYG editor; the default Magento placeholder is used when absent |
| Data source | none | Optional service / repository the block delegates to; when set, the block also implements `IdentityInterface` |

Read `references/parameter-types.md` when a parameter is not from the template set.

### Phase 2 — Plan (APPROVAL GATE)

Present every file to create or modify. Typical file set:

- `etc/widget.xml` (merge)
- `etc/module.xml` (merge — `Magento_Widget` sequence, plus any borrowed module)
- `composer.json` (merge — bounded `magento/module-widget` requirement, plus any borrowed module)
- `Block/Widget/{WidgetName}.php`
- `view/frontend/templates/widget/{template_name}.phtml`
- `Test/Unit/Block/Widget/{WidgetName}Test.php`
- `Test/Integration/Widget/{WidgetName}DeclarationTest.php`

Wait for approval: `context/references/approval-gate.md`.

### Phase 3 — Test First, then Generate

**RED first (3A):** write the unit + declaration-integration tests, scaffold only the block's signature with every accessor and `getCacheKeyInfo()` throwing `not implemented`, and confirm the behaviour tests fail on that exception. **GREEN (3B):** fill in the real bodies and write `widget.xml`, `module.xml`, the template; keep every `<parameter name>` in lockstep across `widget.xml`, the block accessor, and the unit test. Never report an integration test as passed when it could not run.
**Read `references/phase3-generate.md` before starting this phase.**

### Phase 4 — Verify

- `php -l` on every generated `.php` and `.phtml` file.
- `xmllint --noout` on every generated `.xml` file — well-formedness only. When
  `{ctx.magento_root}/vendor/magento/module-widget/etc/widget.xsd` exists, also validate
  `etc/widget.xml` against it with the XML-catalog recipe in
  `${CLAUDE_SKILL_DIR}/references/widget-anatomy.md` (a misspelled attribute passes
  `--noout` and fails only there or at runtime).
- Run the Phase 3A unit test again and confirm it now **passes** (it failed before 3B);
  run the integration test where the framework is available; run the module suite to
  confirm nothing else broke.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- Run `review --diff` (gate: zero Critical/High findings).
- Consult `${CLAUDE_SKILL_DIR}/references/pitfalls.md` before declaring Phase 4 done.

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/widgets/{Vendor}_{Module}-widget-{widget_id}-{date}.md`. Add to it:

- Widget id, label, block FQCN, and the parameter table (name / type / default)
- Test path + red→green evidence (and any honestly skipped integration test)
- Activation: `{ctx.magento_cli} setup:upgrade` (sequence change) then
  `{ctx.magento_cli} cache:clean config block_html full_page layout` — when
  `{ctx.magento_cli}` is null, print `bin/magento` and say the CLI was not resolved
- The three placement paths — **Content → Widgets → Add Widget** (type = the label),
  the WYSIWYG *Insert Widget* button, and the directive form
  `{{widget type="{Vendor}\{Module}\Block\Widget\{WidgetName}" title="..." items_count="5"}}`
  — plus the layout-XML `<block class="..." template="...">` form for developers
- Theme notes: Hyvä → if the template uses utility classes and the module is not in
  `app/etc/hyva-themes.json`, the next step is `frontend tailwind-module --module={Vendor}_{Module}`; Breeze active → any JS behaviour goes through `breeze-adapt`;
  `theme.frontend` null → "active theme unknown"

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/widget --module=Acme_Promo --class=PromoBanner \
  --label="Promo Banner" --description="Configurable promotional banner" \
  [--id=acme_promo_banner] [--containers=content,sidebar.main] \
  [--email-compatible] [--placeholder-image=Acme_Promo::images/widget/banner.png] \
  [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs. Parameters beyond
the template set are collected conversationally in Phase 1.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/widget.xml                                  (merge)
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/module.xml                                  (merge)
{ctx.magento_root}/app/code/{Vendor}/{Module}/composer.json                                   (merge)
{ctx.magento_root}/app/code/{Vendor}/{Module}/Block/Widget/{WidgetName}.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/view/frontend/templates/widget/{template_name}.phtml
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/Block/Widget/{WidgetName}Test.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Integration/Widget/{WidgetName}DeclarationTest.php

{output_root}/widgets/{Vendor}_{Module}-widget-{widget_id}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/parameter-types.md` — Phase 1: `xsi:type`, options or `source_model`, defaults, `depends`.
- `references/phase3-generate.md` — Phase 3.
- `references/widget-anatomy.md` — Phase 3: `widget.xml` structure, container/template contract; Phase 4: schema check.
- `references/pitfalls.md` — end of Phase 4.
- `context/references/tdd-discipline.md` — Phase 3, when an integration test cannot run.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/widget.xml` → `etc/widget.xml` (merge)
- `templates/module.xml` → `etc/module.xml` (merge — sequence only)
- `templates/widget-block.php` → `Block/Widget/{WidgetName}.php`
- `templates/widget-template.phtml` → `view/frontend/templates/widget/{template_name}.phtml`
- `templates/test-widget-block-unit.php` → `Test/Unit/Block/Widget/{WidgetName}Test.php`
- `templates/test-widget-declaration-integration.php` →
  `Test/Integration/Widget/{WidgetName}DeclarationTest.php`

## Acceptance Criteria

- All generated files pass `php -l` / `xmllint --noout`; `etc/widget.xml` validates
  against `widget.xsd` where a Magento root is available.
- Widget id follows `{vendor_lower}_{module_lower}_{widget}`.
- `etc/module.xml` sequences `Magento_Widget` (and every module whose class `widget.xml`
  names); `composer.json` requires them with bounded constraints.
- The block extends `Template`, implements `BlockInterface`, sets a fully-qualified
  `$_template`, exposes one typed accessor per parameter (except `template`), and
  overrides `getCacheKeyInfo()` with every parameter value.
- Every `<container>/<template value>` matches an `<option name>` of the `template`
  parameter; every `select` / `multiselect` has `<options>` or `source_model`.
- The template escapes every output via `$escaper`, reads only typed accessors, and
  contains no jQuery / Knockout / RequireJS / `data-mage-init` markup.
- Unit test asserts defaults, coercion, and cache-key variance per parameter with real
  assertions and was watched to fail on the throwing stub first; integration test asserts
  the merged widget config and a frontend render (or is skipped with the exact reason
  recorded in the report).
- `review --diff` returns zero Critical/High findings.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| Before (if module absent) | `module-create` |
| After | `review --diff` |
| JS behaviour for the widget (RequireJS / Knockout / Alpine) | `frontend` |
| Breeze-active store needing JS | `breeze-adapt` (scope with `breeze-compat` first) |
| Admin-configurable defaults for the widget | `system-config` |
