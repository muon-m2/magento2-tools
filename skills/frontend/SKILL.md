---
name: frontend
version: 1.0.6
description: >-
  Frontend scaffolding for Magento 2: themes, RequireJS modules, Knockout components, LESS/CSS,
  transactional email templates, static asset wiring. Use to add frontend behaviour or a theme.
  Detects Luma, Hyva, or a custom theme and generates matching scaffolds. For Swissup Breeze stores
  (magento2-tools:context theme.breeze) defer theme creation to magento2-tools:breeze-theme and
  widget/JS work to magento2-tools:breeze-adapt. For a CMS widget (etc/widget.xml) use
  magento2-tools:widget.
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
- **Coding style.** Any generated PHP (blocks, ViewModels) follows PER-CS 3.0 as the baseline,
  with the Magento 2 coding standard taking precedence on any conflict; `--standard=Magento2`
  PHPCS is the gate. See `context/references/php-coding-style.md`.
- **Source of truth.** Read `context/references/source-of-truth.md` before generating. Generate from
  project overrides in `.claude/m2/` → templates → shared references → baked-in Magento 2 knowledge
  → official Magento/Adobe docs (live-fetched only when uncertain). Do NOT read, grep, or "study"
  other modules under `app/code`/`vendor/*`/Magento core to infer conventions, entity shapes,
  naming, or wiring. Narrow exceptions: the target module/class of this operation, and the specific
  contract of a module this code explicitly depends on. Name the sources and each override used in
  the report.
- **Dry run.** With `--dry-run`, run the phases up to the first write to the project without asking
  for approval, then print the file list, with the diff for each file that would be merged or
  changed, and the commands a real run would start. Stop there: no project file written, no
  license-header script, no `review`, `docs` or other skill call.

## Workflow

### Phase 0 — Context Resolution

Invoke `context`. Capture theme detection result.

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

Per operation:

#### Theme

- `theme.xml`, `registration.php`, `composer.json`
- Parent theme reference
- `web/css/source/_extend.less`
- `view.xml`
- `Magento_Theme/layout/default.xml` stub

#### RequireJS module

- `view/frontend/web/js/{name}.js` with module pattern
- `view/frontend/requirejs-config.js` registration (append-safe)

#### Knockout component (UI component)

- Component class extending `uiComponent`
- HTML template
- LESS/CSS sibling
- Layout XML wiring

#### Alpine component (Hyva)

- `view/frontend/templates/{name}.phtml` with `x-data`, `x-show`, etc.
- `view/frontend/layout/{handle}.xml` to render the template

#### Email template

- `view/frontend/email/{name}.html`
- `etc/email_templates.xml` registration (append-safe)
- `etc/config.xml` default path

#### Static asset

- `view/frontend/web/css/...` or `view/frontend/web/images/...`
- Layout reference

### Phase 3 — Verify

- `xmllint --noout` on every XML file.
- `node --check` on every JS file.
- `npm run lint` if the project has a JS linter.
- **Apply the shared module-hygiene baseline (required).** After generating or modifying PHP
  files, run
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh <path> {Vendor}`
  — where `<path>` is the host `app/code/{Vendor}/{Module}/` (or the
  `app/design/frontend/{Vendor}/{Theme}/` theme dir) — to stamp the standard copyright header
  onto every new `.php` (idempotent — it skips files that already carry it). When adding a
  `composer.json` `require` entry, resolve a **bounded** constraint via
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/resolve-dep-constraint.sh <vendor/package>`
  — never `"*"`. See `context/references/module-hygiene.md`.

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

> **Docs may now be stale.** This change modified module code. Run
> `docs --module={Vendor}_{Module}` to refresh the module's README,
> CHANGELOG, and `docs/*.md` (technical reference, guides, and API references as
> applicable).

## Inputs

```
/frontend <operation> --module=<Vendor>_<Module> [operation-specific flags] [--dry-run] [--docs-root=<path>]
/frontend theme --theme=<Vendor>/<Theme> [operation-specific flags] [--dry-run] [--docs-root=<path>]
```

`--dry-run` — plan and print only; see **Dry run** in Core Rules.

`--docs-root=<path>` — output-root override; see "Output root" below.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

Files written under `{ctx.magento_root}/app/code/{Vendor}/{Module}/view/frontend/` or
`src/app/design/frontend/{Vendor}/{Theme}/`, and the run report
`{output_root}/frontend/{Vendor}_{Module}-frontend-{slug}-{date}.md`.

`{output_root}` defaults to `.docs` (`{ctx.docs_root}`), anchored at the project root, never
under `{ctx.magento_root}`, `app/code`, or a module dir. See the **Artifact location** rule in
`context/SKILL.md`.

### Output root (`--docs-root`)

This skill accepts `--docs-root=<path>` (see
`context/references/artifact-layout.md`). When set, write the run report (and any
report artifacts) under `<path>/frontend/`; otherwise default to
`{ctx.docs_root}/frontend/`. `feature` passes this so a feature
run's reports collect under its folder.

## Reference Files

- `references/theme-patterns.md` — Luma inheritance, Hyva inheritance, custom theme.
- `references/requirejs-patterns.md` — module structure, deps, shim.
- `references/ko-component-patterns.md` — UI component vs KO-only.
- `references/alpine-patterns.md` — Hyva Alpine.js patterns.
- `references/less-css-rules.md` — `_module.less` convention, var/mixin scoping.
- `references/email-template-rules.md` — Magento-specific variable syntax, fallback paths.
- `references/static-asset-rules.md` — publish path, fallback chain.
- `context/references/source-of-truth.md` — source-of-truth hierarchy + the
  no-unrelated-module-scanning rule (allowed reads, live-doc fetch protocol, report affirmation).
- `context/references/run-report.md` — shape of the saved run report (Phase 4).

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
