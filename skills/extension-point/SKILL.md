---
name: extension-point
version: 1.2.1
description: >-
  Change an *existing* Magento 2 class without editing it: a plugin (before/after/around
  interceptor), an observer, or a preference. Use to intercept a core or third-party method, react
  to an event, or swap an implementation. New module: module-create; several surfaces: feature.
---

# Magento 2 Extension Point

Wire behaviour onto an existing Magento 2 class without editing it. Three modes:

- **plugin** — before/after/around interceptor declared in `di.xml`
- **observer** — `Observer` class reacting to a dispatched event declared in `events.xml`
- **preference** — replaces an interface or class binding in the DI container

## Core Rules

- **Never edit the target class.** All wiring is additive — the target file is read-only.
- **Lightest mechanism first.** Prefer observer < plugin < preference; reach for the
  lightest one that expresses the intent.
- **`around` only when before+after cannot express it.** `around` wraps `$proceed` and
  blocks every other interceptor on the chain; it is expensive and fragile.
- **Never plugin `final`, `private`, or `static` methods.** Magento's interceptor
  generator skips them silently, producing a proxy that doesn't intercept. Never plugin
  data interfaces (they are generated, not real classes).
- **Area-scope the wiring.** Use `etc/di.xml` for global scope; use
  `etc/{area}/di.xml` or `etc/{area}/events.xml` for area-specific behaviour.
  See `${CLAUDE_SKILL_DIR}/references/area-scoping.md`.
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
not exist, offer `module-create` first.

### Phase 1 — Resolve Inputs

Ask for any missing values in one batch. Required inputs differ by mode:

**Plugin mode**

| Input | Default | Notes |
|-------|---------|-------|
| Target FQCN | (ask) | Fully-qualified class name to intercept |
| Method | (ask) | Public, non-final, non-static method name |
| Plugin type | (ask) | `before`, `after`, or `around` |
| Plugin class name | (ask) | PascalCase, placed in `Plugin/` |
| Plugin name (DI) | (ask) | snake_case identifier in di.xml |
| SortOrder | 10 | Integer; lower runs first |
| Area | global | `global`, `frontend`, `adminhtml`, `webapi_rest`, `graphql`, `crontab` |
| Module | (ask) | Existing `{Vendor}_{Module}` |

**Observer mode**

| Input | Default | Notes |
|-------|---------|-------|
| Event name | (ask) | e.g. `sales_order_save_after` |
| Observer class name | (ask) | PascalCase, placed in `Observer/` |
| Observer name (XML) | (ask) | snake_case identifier in events.xml |
| Area | global | `global`, `frontend`, `adminhtml`, etc. |
| Module | (ask) | Existing `{Vendor}_{Module}` |
| Dispatched data shape | (ask) | Keys available via `$observer->getData()` / `$observer->getEvent()` |

**Preference mode**

| Input | Default | Notes |
|-------|---------|-------|
| `for` (interface/class FQCN) | (ask) | Interface or class being replaced → `{PreferenceFor}` |
| Replacement class name | (ask) | PascalCase, placed in `Model/` |
| Area | global | `global`, `frontend`, `adminhtml`, etc. |
| Module | (ask) | Existing `{Vendor}_{Module}` |

The generator derives `{PreferenceForShort}` as the unqualified short class name from the
`{PreferenceFor}` FQCN (i.e., the last segment after the final `\`). This short name is
used in the `implements`/`extends` clause of the generated PHP class after the `use {PreferenceFor};`
import, so that PHPCS `Magento2` (ReferenceUsedNamesOnly) is satisfied. The FQCN form
`{PreferenceFor}` is still used as-is in `preference-di.xml` XML attribute values.

Read the one for the mechanism: `references/plugin-types.md`, `references/observer-events.md`, or
`references/preference-vs-plugin.md` (also when the choice is open). `references/area-scoping.md` when the area is not clear.

Check the target method in the code the store runs. With a stack profile in the context, `vendor/` may be only in the
container, or old on the host: read the class with `{ctx.runner} cat vendor/<package>/<file>`
(`context/references/stack-profile.md`).

### Phase 2 — Plan (APPROVAL GATE)

Present every file to create or modify. Typical file sets per mode:

**Plugin:** `Plugin/{PluginName}.php`, `etc/{area}/di.xml` (merge),
`Test/Unit/Plugin/{PluginName}Test.php`

**Observer:** `Observer/{ObserverName}.php`, `etc/{area}/events.xml` (merge),
`Test/Unit/Observer/{ObserverName}Test.php`

**Preference:** `Model/{EntityName}.php`, `etc/{area}/di.xml` (merge)

Wait for approval:
`context/references/approval-gate.md`.

### Phase 3 — Test First, then Generate

**3A — Write the failing test (RED).** Before generating implementation code, write a
test that expresses the expected behaviour and watch it fail for the right reason:

- **Plugin:** unit test mocking the subject class and asserting the interceptor
  transforms the argument or return value as intended.
- **Observer:** unit test mocking `\Magento\Framework\Event\Observer` and the inner
  `\Magento\Framework\Event`, asserting `execute()` acts on the event payload.
- **Preference:** integration test asserting
  `\Magento\TestFramework\Helper\Bootstrap::getObjectManager()->get({for})` returns an
  instance of the replacement class. When no test DB is available, write a unit test
  asserting the replacement class can be instantiated.

Follow `context/references/tdd-discipline.md`. Run the test and confirm it
fails for the right reason (not a setup or autoload error).

**3B — Generate implementation (GREEN).** Write the minimal code to make the 3A test
pass, using the templates:

- `${CLAUDE_SKILL_DIR}/templates/plugin-class.php`
- `${CLAUDE_SKILL_DIR}/templates/plugin-di.xml`
- `${CLAUDE_SKILL_DIR}/templates/observer-class.php`
- `${CLAUDE_SKILL_DIR}/templates/events.xml`
- `${CLAUDE_SKILL_DIR}/templates/preference-di.xml`
- `${CLAUDE_SKILL_DIR}/templates/preference-class.php`

For test files: `${CLAUDE_SKILL_DIR}/templates/test-plugin-unit.php` and
`${CLAUDE_SKILL_DIR}/templates/test-observer-unit.php`.

### Phase 4 — Verify

- `php -l` on every generated `.php` file.
- `xmllint --noout` on every generated `.xml` file.
- Run the Phase 3A test with `{ctx.runner} vendor/bin/phpunit` and confirm it now
  **passes** (it failed before 3B); run the module's suite to confirm nothing else broke.
- Run `review --diff` (gate: zero Critical/High findings).
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- Consult `${CLAUDE_SKILL_DIR}/references/pitfalls.md` before declaring Phase 4 done.

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/extension-points/{Vendor}_{Module}-extension-{slug}-{date}.md`. Add to it:

- Test path + red→green evidence
- Area scope chosen and rationale
- Next steps: `bin/magento setup:upgrade` if `registration.php` / `di.xml` changed, and
  `bin/magento cache:flush`

`{slug}` is the mode and the generated class, e.g. `plugin-cart-limit`.

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/extension-point --mode=plugin --target=Magento\Checkout\Model\Cart --method=addProduct --type=after --module=Acme_Checkout
/extension-point --mode=observer --event=sales_order_save_after --module=Acme_Sales
/extension-point --mode=preference --for=Magento\Catalog\Api\ProductRepositoryInterface --module=Acme_Catalog [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/Plugin/{PluginName}.php           # plugin mode
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/{area}/di.xml                 # plugin / preference mode
{ctx.magento_root}/app/code/{Vendor}/{Module}/Observer/{ObserverName}.php       # observer mode
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/{area}/events.xml             # observer mode
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/{EntityName}.php            # preference mode
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/Plugin/{PluginName}Test.php
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/Observer/{ObserverName}Test.php

{output_root}/extension-points/{Vendor}_{Module}-extension-{slug}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `${CLAUDE_SKILL_DIR}/references/plugin-types.md` — Phase 1, plugin: before/after/around semantics,
  return-value and argument rules, `$proceed` cost, sortOrder.
- `${CLAUDE_SKILL_DIR}/references/observer-events.md` — Phase 1, observer: common dispatched events,
  Observer/Event payload access, area-scoped events.xml.
- `${CLAUDE_SKILL_DIR}/references/preference-vs-plugin.md` — Phase 1, preference or open choice: decision matrix, why
  preferences are a last resort, conflict risk.
- `${CLAUDE_SKILL_DIR}/references/area-scoping.md` — Phase 1, unclear area: which di.xml/events.xml to use:
  global vs frontend/adminhtml/webapi_rest/graphql/crontab.
- `${CLAUDE_SKILL_DIR}/references/pitfalls.md` — end of Phase 4: final/private/static, data-interface
  plugins, around-proceed perf, observer idempotency, no DB writes in hot events.
- `context/references/naming.md` — naming conventions.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/plugin-class.php` → `Plugin/{PluginName}.php`
- `templates/plugin-di.xml` → `etc/{area}/di.xml` (merge)
- `templates/observer-class.php` → `Observer/{ObserverName}.php`
- `templates/events.xml` → `etc/{area}/events.xml` (merge)
- `templates/preference-di.xml` → `etc/{area}/di.xml` (merge)
- `templates/preference-class.php` → `Model/{EntityName}.php`
- `templates/test-plugin-unit.php` → `Test/Unit/Plugin/{PluginName}Test.php`
- `templates/test-observer-unit.php` → `Test/Unit/Observer/{ObserverName}Test.php`

## Acceptance Criteria

- The target class is never edited.
- Correct mechanism chosen (lightest possible for the use case).
- `around` plugin is used only when before/after cannot express the logic.
- No plugin on a `final`, `private`, `static` method or data interface.
- XML is area-scoped to the narrowest applicable scope.
- A failing unit test (or integration test for preference) was written and watched to
  fail before implementation, and passes after.
- All generated files pass `php -l` / `xmllint --noout`.
- `review --diff` returns zero Critical/High findings.

## Common Pitfalls Handled

See `${CLAUDE_SKILL_DIR}/references/pitfalls.md` for the full list. Key ones:

| Pitfall | How the skill avoids it |
|---------|------------------------|
| Plugging a `final`/`private`/`static` method | Phase 1 validates the method signature |
| Plugging a data interface | Phase 1 rejects FQCN matching `*/Api/Data/*Interface` |
| Unnecessary `around` | Phase 1 asks for justification; before/after suggested first |
| Global di.xml when only frontend needs it | Phase 1 asks for area; defaults to global with warning |
| DB writes inside a hot event observer | Reference pitfalls.md; Phase 4 review gate |

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| Before (if module absent) | `module-create` |
| (caller) | `feature` Phase 5 — when a blueprint declares interception tasks |
| After | `review --diff` |
