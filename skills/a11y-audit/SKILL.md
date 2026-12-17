---
name: a11y-audit
version: 1.2.1
description: >-
  Audit a Magento 2 module's or theme's storefront templates for accessibility (WCAG): alt text,
  form labels, ARIA, heading order, keyboard use, color contrast. Static and read-only; pa11y
  runtime pass on request. To build frontend code use frontend; general quality: review.
---

# Magento 2 Accessibility Audit

Audit a module's or theme's storefront templates for **WCAG 2.1 Level AA** accessibility
issues and emit ranked findings. This is a **read-only, static-first** audit skill — it
never modifies templates and does not require a running Magento instance.

## Core Rules

- **STATIC-FIRST.** The default pass analyzes `.phtml` / `.html` templates and
  `.less` / `.css` files with no running Magento, no Docker, no credentials. See
  `references/wcag-rules.md` for the static check catalog.
- **RUNTIME OPT-IN.** The pa11y pass is strictly opt-in (`--runtime`). It requires (1)
  a storefront URL the user provides, and (2) `pa11y` present in `{ctx.tools}`. When
  either is absent the runtime pass is skipped with an honest "runtime pass unavailable"
  note in `scanner_errors` — the result is **never invented**. See
  `references/runtime-pa11y.md`.
- **THEME-AWARE.** Read the templates by the rules of their theme family, printed in Phase 0.
- **READ-ONLY.** Never modifies templates, never installs packages, never uploads.
- **WCAG CRITERION MAPPING.** Every finding records the WCAG 2.1 success criterion it
  violates (e.g. `1.1.1`, `4.1.2`) as a `subcategory` or tag.
- **SHARED SEVERITY SCALE.** Calibrate to `context/references/severity.md`.
  Missing alt on a product image = `high`; color-contrast heuristic = `medium`; purely
  advisory structural suggestion = `low`/`info`.
- **HONEST GAPS.** If no templates are found, state so. If the runtime pa11y pass is
  unavailable, record a `scanner_errors` entry — never emit fabricated findings.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `{ctx}` including `{ctx.theme}`, `{ctx.tools}`, and
`{ctx.magento_root}`. Hard-stop if the target module or theme directory cannot be
resolved. Then, from the project root:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/theme-preset.sh --only=a11y
```

It prints the theme family in `[ ]` and what differs for accessibility. Exit 1 for an unknown theme: go on without a
family, and say so in the report. Any other message: show it and stop.

### Phase 1 — Scope

Determine the audit target:

- **Module scope** (`--module=<Vendor>_<Module>`): scan
  `{magento_root}/app/code/{Vendor}/{Module}/view/frontend/templates/**/*.phtml` and any
  `app/design/frontend/**/{Vendor}_{Module}/**`.
- **Theme scope** (`--theme=<Vendor>/<Theme>`): scan
  `{magento_root}/app/design/frontend/{Vendor}/{Theme}/**`.
- **Default**: infer the first custom module or the active `{ctx.theme}` path.

See `references/theme-discovery.md` for template location rules.

### Phase 2 — Static Scan

```bash
TARGET_PATH=<module or theme path> TARGET_MODULE=<Vendor_Module> THEME=<family> \
EXTRA_SCAN_ROOTS=<theme overrides> bash ${CLAUDE_SKILL_DIR}/scripts/scan-templates.sh
```

It prints a JSON array of findings. `build-findings.sh` (Phase 4) runs the same scan and saves it, so run this one
alone only to look at the result first.

- Scans `.phtml` and `.html` for the WCAG check catalog in `references/wcag-rules.md`.
- Scans `.less` and `.css` for color-contrast heuristics (WCAG 1.4.3 — heuristic only;
  note this cannot fully verify contrast without rendering).
- Each finding's `category` is one of the buckets (`alt-text`, `aria`, `semantic-html`, `keyboard`, `contrast`,
  `forms`) so findings summarize by bucket.
- Only the family `hyva` changes the scan: the LESS contrast check is off.
- For **module scope**, pass any resolved theme-override roots (e.g.
  `app/design/frontend/{ctx.theme.frontend}/{Vendor}_{Module}/templates`, per
  `references/theme-discovery.md`) via `EXTRA_SCAN_ROOTS` (os.pathsep- or newline-separated)
  so the single scan covers both the module's own templates and the overrides that render.

### Phase 3 — Optional Runtime pa11y Pass (OPT-IN)

Skipped by default. Only runs when **all** of:
1. `--runtime` flag is passed.
2. The user provides a `--url=<storefront-url>`.
3. `pa11y` is present in `{ctx.tools}`.

When conditions are met, run `pa11y <url>` (or `pa11y-ci`) and merge runtime findings
with static findings. See `references/runtime-pa11y.md` for the merge strategy.

When any condition is unmet, add a `scanner_errors` entry:
```json
{"scanner": "pa11y", "stderr": "runtime pass skipped — <reason>"}
```
Never invent runtime findings.

### Phase 4 — Report

1. **JSON and SARIF**, by the script:

   ```bash
   TARGET_MODULE=<Vendor_Module|theme> TARGET_PATH=<path> SCOPE=<module|theme|site> THEME=<family> \
   EXTRA_SCAN_ROOTS=<theme overrides> DOCS_ROOT=<output_root> \
   bash ${CLAUDE_SKILL_DIR}/scripts/build-findings.sh > /dev/null
   ```

   It saves the `.json` and the `.sarif` file and prints the path on stderr: `INFO: emit-json: wrote {path}`. Standard
   output repeats the whole JSON, so it is dropped here. Exit 0: saved, findings or not. Any other code: no usable report,
   read the message.
2. **Markdown**, written by you under the printed base name. Sections: target and scope, findings by WCAG criterion
   (Critical to Info), the static-only caveat, the state of the runtime pass, skipped checks, next steps (each names the
   skill that does it: `frontend` for template fixes).

## Execution Mode

Default: **auto**: `agents` when the context-budget hook attached a note, else `inline`. Flags, the user's words and
`{ctx.execution_mode}` come first, in that order.

In `agents` mode the judgement passes go to the read-only `reviewer` agent with the dimension **Accessibility** and
`model: "sonnet"`, and this skill owns synthesis; read `context/references/execution-modes.md` before you dispatch. The
scanner scripts run as scripts in both modes. Name the mode in the report.

## WCAG Checks (Summary)

See `references/wcag-rules.md` for the full static check catalog.

| Rule | WCAG SC | Severity |
|------|---------|----------|
| `<img>` missing `alt` | 1.1.1 | high |
| Form input without label/`for`/`aria-label` | 1.3.1, 4.1.2 | high |
| `<a>` / `<button>` with no accessible text | 2.4.4, 4.1.2 | high |
| Heading-order skip (e.g. h1→h3) | 1.3.1 | medium |
| Missing `lang` on `<html>` | 3.1.1 | low |
| Invalid or abused ARIA roles / `aria-*` | 4.1.2 | medium |
| Positive `tabindex` / keyboard traps | 2.4.3 | medium |
| Missing skip-link | 2.4.1 | medium |
| Color-contrast heuristic in LESS/CSS | 1.4.3 | medium |

## Severity Calibration (a11y-specific)

| Severity | A11y example                                                         |
|----------|----------------------------------------------------------------------|
| High     | `<img>` missing `alt`; form input with no label/`aria-label`        |
| High     | `<a>`/`<button>` with no accessible text                            |
| Medium   | Heading order skip (h1→h3); positive `tabindex`; missing skip-link  |
| Medium   | ARIA role misuse (e.g. `role="button"` on `<div>` without keyboard) |
| Medium   | Color-contrast heuristic flag in LESS/CSS (1.4.3 — heuristic only)  |
| Low      | Missing `lang` attribute on root `<html>`                           |
| Low      | Missing `<title>` on partial layouts                                |
| Info     | Runtime pa11y pass skipped (no URL or pa11y absent)                 |

## Inputs

```
/magento2-tools:a11y-audit [--module=<Vendor>_<Module>]
    [--theme=<Vendor>/<Theme>]
    [--runtime --url=<storefront-url>]
    [--format=markdown|json|sarif]
    [--scope=module|theme]
    [--agents|--inline]
    [--docs-root=<path>]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{output_root}/accessibility/{Vendor}_{Module}-a11y-{date}.{json,sarif,md}   # module
{output_root}/accessibility/a11y-{scope}-{date}.{json,sarif,md}             # theme or site
```
`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/wcag-rules.md` — Phase 2: the static checks, each with its WCAG criterion.
- `references/theme-discovery.md` — Phase 1: where templates are, theme overrides, root layouts.
- `references/runtime-pa11y.md` — Phase 3, only with `--runtime`.
- `context/references/severity.md` — only for a severity the two tables above do not settle.
- `context/references/finding-shape.md` — only when you write findings of your own (runtime or agent pass).

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/scan-templates.sh` — read-only static scan; outputs a
  JSON array of findings.
- `${CLAUDE_SKILL_DIR}/scripts/build-findings.sh` — runs that scan and saves JSON and SARIF.

## Acceptance Criteria

- Markdown, JSON and SARIF exist under `{output_root}/accessibility/` with the same basename, and
  the JSON has `outputKind=accessibility`.
- Every finding has a severity, `file:line` evidence, a category bucket, and the WCAG success
  criterion it violates.
- When the runtime pass did not run, `scanner_errors` says why, and no finding claims a runtime
  result.
- When the target has no templates, the report says so instead of reading as clean.
- No template was changed and nothing was installed.

## Related Skills

| Concern | Skill |
|---------|-------|
| Build accessible frontend templates / components | `frontend` |
| General module quality/architecture review | `review` |
| Context resolution (Phase 0) | `context` |
| Deep static-analysis gate (phpcs, phpstan) | `lint` |
