---
name: frontend
version: 1.0.6
description: >-
  Create Magento 2 frontend code for Luma, Hyva or a custom theme: theme, RequireJS module,
  Knockout or Alpine component, LESS/CSS, email template, static assets. On a Breeze store use
  breeze-theme or breeze-adapt. For a CMS widget (etc/widget.xml) use widget.
---

# Magento 2 Frontend Create

Frontend-specific scaffolding `module-create` doesn't cover.

## Core Rules

- **Theme-aware.** Detect theme from `context` (Luma / Hyva / custom). Hyva
  installs use Alpine.js + Tailwind, NOT Knockout/RequireJS.
- **Breeze-aware.** `context` emits a separate `theme.breeze` object
  (`installed` / `active` / `parent`) for Swissup Breeze (Breezefront) stores. Breeze
  replaces RequireJS/Knockout/jQuery with a Cash-based stack, and a Breeze child theme
  has a different layout (`web/css/breeze/_default.less` with `@critical` guards, a
  `Swissup/breeze-*` parent, a Breeze-only layout handle). This skill does NOT scaffold
  Breeze themes or Breeze widgets — it **routes** them: theme work → `breeze-theme`,
  widget/JS adapter work → `breeze-adapt`. See Phase 1.
- **One operation per invocation.** Each call generates ONE of: theme, RequireJS module,
  KO/Alpine component, LESS scaffold, email template, static asset.
- **Layout-driven.** Generated assets include the layout XML to activate them, not just
  the source files.
- **Append-safe.** Never overwrite an existing `requirejs-config.js` or `email_templates.xml`
  — append/merge.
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

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture theme detection result.

### Phase 1 — Operation Plan

Ask:
- Operation: theme | requirejs-module | ko-component | alpine-component | email-template | static-asset
- Parent theme (for theme operation)
- Module to host (for non-theme operations)

`--theme=` and `--module=` answer the target: `--theme=` for the `theme` operation, `--module=` for
every other one. With the wrong one for the operation, stop and say which is needed.

If the theme is Hyva and the user asks for `ko-component`, suggest `alpine-component`
instead — Hyva doesn't run Knockout.

**Breeze routing (check `theme.breeze` from Phase 0):**

- If `theme.breeze.active` is true (or the user asks for a "Breeze theme" / "Breeze child
  theme") and the operation is `theme` → **stop and route to `breeze-theme`**.
  A Breeze child theme is not a Luma/Hyva scaffold; generating one here would produce the
  wrong structure (Luma `web/css/source/` instead of Breeze `web/css/breeze/` with
  `@critical` guards, and a Luma parent instead of `Swissup/breeze-*`).
- If `theme.breeze.active` is true and the operation is `requirejs-module` or `ko-component`,
  note that Breeze does not run RequireJS/Knockout on Breeze-enhanced pages. Generate the
  Luma-fallback scaffold if the user still wants it, but **suggest `breeze-adapt`**
  to add the matching Cash `$.widget` adapter (run `breeze-compat` first to
  see what needs adapting).
- If `theme.breeze.installed` is true but `active` is false, surface that Breeze is installed
  but not the active theme, and ask which stack the user is targeting before scaffolding.

### Phase 2 — Generate

Read only the reference of the operation first.

#### Theme — `references/theme-patterns.md`

- `theme.xml`, `registration.php`, `composer.json`
- Parent theme reference
- `web/css/source/_extend.less` (`references/less-css-rules.md` for anything beyond the stub)
- `view.xml`
- `Magento_Theme/layout/default.xml` stub

#### RequireJS module — `references/requirejs-patterns.md`

- `view/frontend/web/js/{name}.js` with module pattern
- `view/frontend/requirejs-config.js` registration (append-safe)

#### Knockout component (UI component) — `references/ko-component-patterns.md`

- Component class extending `uiComponent`
- HTML template
- LESS/CSS sibling
- Layout XML wiring

#### Alpine component (Hyva) — `references/alpine-patterns.md`

- `view/frontend/templates/{name}.phtml` with `x-data`, `x-show`, etc.
- `view/frontend/layout/{handle}.xml` to render the template

#### Email template — `references/email-template-rules.md`

- `view/frontend/email/{name}.html`
- `etc/email_templates.xml` registration (append-safe)
- `etc/config.xml` default path

#### Static asset — `references/static-asset-rules.md`

- `view/frontend/web/css/...` or `view/frontend/web/images/...`
- Layout reference

### Phase 3 — Verify

- `xmllint --noout` on every XML file.
- `node --check` on every JS file.
- `npm run lint` if the project has a JS linter.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh <module or theme directory> {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).

### Phase 4 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/frontend/{Vendor}_{Module}-frontend-{slug}-{date}.md`. Add to it:

- Operation and detected theme stack
- Layout handle or registration that activates the asset
- Next steps: the activation commands

`{slug}` is the operation and the asset name, e.g. `ko-component-mini-cart`. The `theme` operation uses
`{Vendor}_{Theme}` in place of the module.

Theme generation requires:
```
{ctx.magento_cli} setup:upgrade
{ctx.magento_cli} setup:static-content:deploy -f
```

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/frontend <operation> --module=<Vendor>_<Module> [operation-specific flags] [--dry-run] [--docs-root=<path>]
/frontend theme --theme=<Vendor>/<Theme> [operation-specific flags] [--dry-run] [--docs-root=<path>]
```

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

Files written under `{ctx.magento_root}/app/code/{Vendor}/{Module}/view/frontend/` or
`src/app/design/frontend/{Vendor}/{Theme}/`, and the run report
`{output_root}/frontend/{Vendor}_{Module}-frontend-{slug}-{date}.md`.

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/theme-patterns.md` — Luma inheritance, Hyva inheritance, custom theme.
- `references/requirejs-patterns.md` — module structure, deps, shim.
- `references/ko-component-patterns.md` — UI component vs KO-only.
- `references/alpine-patterns.md` — Hyva Alpine.js patterns.
- `references/less-css-rules.md` — `_module.less` convention, var/mixin scoping.
- `references/email-template-rules.md` — Magento-specific variable syntax, fallback paths.
- `references/static-asset-rules.md` — publish path, fallback chain.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/theme.xml`
- `templates/theme-registration.php`
- `templates/theme-composer.json`
- `templates/theme-view.xml`
- `templates/requirejs-module.js`
- `templates/requirejs-config.js`
- `templates/ko-ui-component.js`
- `templates/ko-ui-component.html`
- `templates/alpine-component.phtml`
- `templates/email-template.html`
- `templates/email_templates.xml`
- `templates/_extend.less`

## Acceptance Criteria

- Theme generation produces a working theme registered in `app/design/frontend/`.
- RequireJS modules pass `node --check`.
- KO components render in browser without errors when wired correctly.
- Hyva-detected projects do NOT receive KO scaffolds — Alpine scaffolds instead.
- The run report is saved.

## Theme Awareness

| Detected theme | Default scaffolds |
|----------------|------------------|
| Luma | Standard Magento patterns; RequireJS-heavy |
| Hyva | Tailwind/Alpine.js; no KO; AlpineJS components instead |
| Breeze (`theme.breeze.active`) | Cash-based stack; no RequireJS/KO. Route theme → `breeze-theme`, widgets → `breeze-adapt` |
| Custom | Ask user; default to Luma unless told otherwise |

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| 1 (Breeze theme) | `breeze-theme` — scaffold a Swissup Breeze child theme |
| 1 (Breeze widget/JS) | `breeze-adapt` — build the Breeze Cash adapter; `breeze-compat` to scope it first |
| (after Phase 3) | `review` for the host module |
| (caller) | `feature` Phase 5 (F* tasks) |
