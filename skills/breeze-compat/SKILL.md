---
name: breeze-compat
version: 1.2.1
description: >-
  Check whether a Magento 2 module works with Swissup Breeze. Read-only scan of RequireJS,
  Knockout, jQuery widgets and mixins; verdict: compatible, needs Better Compatibility, or needs
  an adapter. To build the adapter use breeze-adapt; general quality: review.
---

# Magento 2 Breeze Compatibility Audit

Static, read-only audit that tells you whether an existing module will work with a
[Swissup Breeze](https://breezefront.com/docs/better-compatibility) theme. Breeze replaces
RequireJS/Knockout/jQuery with a Cash-based stack, so modules that lean on those APIs need either
Breeze's "Better Compatibility" mode or a hand-written adapter.

## Core Rules

- **Static-first.** Default pass uses only the source tree — no runtime, no Magento CLI required.
- **Read-only.** Never modifies code. Findings route to `breeze-adapt` for fixes.
- **Breeze-aware.** Resolve `context`; read `theme.breeze`. If `installed` is `false`,
  note it (the audit still runs, but the verdict says "Breeze not installed").
- **Severity by user-facing breakage.** A Knockout checkout component is High; a `data-mage-init`
  hook Breeze already supports is Info.
- **Concrete remediation.** Every finding names the specific Breeze fix (port to a Cash `$.widget`,
  enable Better Compatibility, move CSS to `breeze/_default.less`) and whether
  `breeze-adapt` can scaffold it.
- **JSON + SARIF.** Same shape as `review` (`outputKind=compatibility`).
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `theme.breeze`, `vendor`, `magento_root`.

### Phase 1 — Scope

- Single module → scan that module subtree.
- Multiple modules / site → scan each custom module under `app/code`.

### Phase 2 — Static Scan

`${CLAUDE_SKILL_DIR}/scripts/static-scan.sh <target>` prints the findings as a JSON array, per `references/breeze-compat-checklist.md`:

| Check | Pattern | Severity |
|-------|---------|----------|
| RequireJS config | `requirejs-config.js` present | Medium (High if `mixins`) |
| RequireJS mixins | `mixins` in `requirejs-config.js` | High |
| Knockout / uiComponent | `'uiComponent'`, `Magento_Ui/js/`, `data-bind` | High |
| jQuery widget | `$.widget(`, `$.mage.` | Medium |
| Inline require | `require([...])` in `.phtml` | Medium |
| mage-init | `data-mage-init`, `text/x-magento-init` | Info (Breeze supports) |
| No adapter yet | ships `view/frontend/web` but no `breeze_*`/`web/css/breeze` | Info |

### Phase 3 — Verdict & Emit

```bash
TARGET_MODULE=<Vendor_Module|site> TARGET_PATH=<path> SCOPE=<module|site> SCAN_ROOT={ctx.module_dir} \
DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/build-findings.sh > /dev/null
```

It runs the Phase 2 scan. It saves the `.json` and the `.sarif` file and prints the path on stderr: `INFO: emit-json: wrote {path}`. Standard
output repeats the whole JSON, so it is dropped here. Exit 0: saved, findings or not. Any other code: no usable report,
read the message.
Write the Markdown summary under the printed base name, with the verdict:

- **Compatible out-of-box** — only Info findings (mage-init / no-adapter).
- **Needs Better Compatibility** — RequireJS/mixins/jQuery-widget findings, no Knockout.
- **Needs manual adapter** — Knockout/uiComponent findings present.

Point the user at `breeze-adapt` for the fix.

## Inputs

```
/breeze-compat [--module=<Vendor>_<Module>[,…]] [--scope=module|site] [--docs-root=<path>]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{output_root}/breeze-compat/{Vendor}_{Module}-breeze-compat-{date}.{json,sarif,md}   # module
{output_root}/breeze-compat/breeze-compat-{scope}-{date}.{json,sarif,md}             # site
```
`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/breeze-compat-checklist.md` — Phase 2: the full check table with patterns, severities, and
  Breeze remediation per row.
- `context/references/findings-schema.md` — only when you write findings of your own.

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/static-scan.sh` — prints the findings array for a module subtree.
- `${CLAUDE_SKILL_DIR}/scripts/build-findings.sh` — runs it and saves JSON and SARIF.

## Acceptance Criteria

- Produces `{Vendor}_{Module}-breeze-compat-{date}.json` (module scope; site scope:
  `breeze-compat-{scope}-{date}.json`) with `outputKind=compatibility`, `findings[]`,
  `scanner_errors[]`, and `.sarif`.
- Each finding has a severity, `file:line` evidence, and a concrete Breeze remediation.
- Emits a verdict (compatible / Better Compatibility / manual adapter).
- Never modifies the scanned module.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| (sibling) | `review` for general architecture/quality |
| (fix) | `breeze-adapt` to generate the adapter |
| (theme) | `breeze-theme` for a new Breeze theme |
