---
name: breeze-adapt
version: 1.1.0
description: >-
  Make an existing Magento 2 module work with Swissup Breeze: generates a companion module
  {Vendor}_{Module}Breeze that ports RequireJS/Knockout/jQuery widgets to Cash `$.widget`. Never
  edits the target, so vendor modules work too. Only checking: breeze-compat. Plugins or
  observers: extension-point.
---

# Magento 2 Breeze Module Adapt

Generates a **companion integration module** that makes an existing module work with a
[Swissup Breeze](https://breezefront.com/docs/custom-module) theme, without touching the target
module. Breeze replaces RequireJS/Knockout/jQuery with a Cash-based stack, so a Luma module's
frontend JS usually needs a Breeze adapter (or Better Compatibility mode).

## Core Rules

- **Breeze-required.** Resolve `context`; if `theme.breeze.installed` is `false`, do NOT
  generate — print the install path and stop:
  ```
  composer require swissup/breeze-evolution && \
    bin/magento setup:upgrade --safe-mode=1 && \
    bin/magento marketplace:package:install swissup/breeze-evolution
  ```
- **Separate companion module — never edit the target.** Output goes to a new
  `{Vendor}_{Module}Breeze` module so the adapter survives target upgrades and works even when the
  target lives in read-only `vendor/`.
- **Sequence after the target and Swissup_Breeze.** `module.xml` declares
  `<sequence>` on `{Vendor}_{Module}` and `Swissup_Breeze` so layout/JS load in the right order.
- **One target per invocation.** Adapt one module per run.
- **Append-safe.** If the companion module already exists, merge into `breeze_default.xml` and add
  new widget files — never clobber existing adapter code.
- **Breeze-only layout.** Layout files are `breeze_`-prefixed so they never affect blank/luma.
- **Prefer Better Compatibility when a port isn't warranted.** For a module that only needs its
  existing RequireJS to keep working, register it under the `breeze.js` `better_compatibility`
  array instead of hand-porting every widget. See `references/breeze-js-conversion.md`.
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

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `theme.breeze`, `vendor`, `php_constraint`,
`framework_constraint`. Enforce the Breeze-required rule.

### Phase 1 — Scope

- Identify the target module `{Vendor}_{Module}` (`--module=`) and locate it (`app/code` or `vendor/`).
- Recommended: run `breeze-compat` on the target first; its findings tell you which
  surfaces need adapting (which widgets to port vs. enable Better Compatibility for).
- Decide surfaces: JS widgets (port) and/or Better Compatibility (register), CSS (move to
  `breeze/_default.less`), layout (move blocks).
- Name the companion: `{Vendor}_{Module}Breeze` under
  `{ctx.magento_root}/app/code/{Vendor}/{Module}Breeze/`.

### Phase 2 — Generate companion module

Read `references/breeze-module-patterns.md` first, and `references/breeze-js-conversion.md` when a widget is ported.

From templates:
- `registration.php` (`templates/registration.php`) — registers `{Vendor}_{Module}Breeze`.
- `etc/module.xml` (`templates/module.xml`) — `<sequence>` target + `Swissup_Breeze`.
- `composer.json` (`templates/composer.json`).
- `view/frontend/layout/breeze_default.xml` (`templates/breeze_default.xml`) — registers the
  widget component (and a commented `better_compatibility` alternative) on `breeze.js`.
- `view/frontend/web/css/breeze/_default.less` (`templates/breeze_default.less`) — `@critical`.
- `view/frontend/web/js/breeze/widget.js` (`templates/breeze-widget.js`) — one Cash `$.widget`
  stub per detected widget, each with a TODO pointing at the original source.

### Phase 3 — Enable & verify

- `xmllint --noout` on XML, `node --check` on JS, `php -l` on PHP.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module}Breeze {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- ```
  {ctx.magento_cli} setup:upgrade
  {ctx.magento_cli} setup:static-content:deploy -f
  ```
- Test on a Breeze page with `?breeze=1&compat=1` (debug mode) and watch the console for the
  module's activation message.

### Phase 4 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/breeze-adapt/{Vendor}_{Module}-breeze-adapt-{date}.md`. Add to it:

- Companion module name; the rest of the name above is the target module
- Per widget: ported, or registered for Better Compatibility, and why
- TODOs left in the widget stubs, with the original source of each
- Next steps: the Phase 3 commands and the Breeze page check, when they did not run

## Inputs

```
/breeze-adapt --module=<Vendor>_<Module> [--better-compatibility-only] [--dry-run] [--docs-root=<path>]
```

`--module=` names the module to adapt, not the companion.

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

A companion module under `{ctx.magento_root}/app/code/{Vendor}/{Module}Breeze/`, and the run report
`{output_root}/breeze-adapt/{Vendor}_{Module}-breeze-adapt-{date}.md`.

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/breeze-module-patterns.md` — Phase 2: companion-module rationale, `<sequence>`, the `breeze_`
  layout rule, `web/css/breeze/` auto-include, `breeze.js` registration (component vs
  `better_compatibility`).
- `references/breeze-js-conversion.md` — Phase 2, ported widgets: mapping RequireJS/Knockout/jQuery widgets to Breeze Cash
  `$.widget`, `data-mage-init`/`x-magento-init` handling, Cash gaps.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

Every file in `templates/` is named in Phase 2.

## Acceptance Criteria

- A companion `{Vendor}_{Module}Breeze` module is generated; the target module is unchanged.
- `module.xml` sequences the target and `Swissup_Breeze`.
- XML passes `xmllint`, JS passes `node --check`, PHP passes `php -l`.
- The run report is saved.
- The skill refuses (with the install command) when `theme.breeze.installed` is `false`.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| 1 (recommended first) | `breeze-compat` to find what needs adapting |
| (sibling) | `extension-point` for non-Breeze plugin/observer/preference wiring |
| (theme) | `breeze-theme` for a new Breeze theme |
