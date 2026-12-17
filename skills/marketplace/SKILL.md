---
name: marketplace
version: 1.2.1
description: >-
  Assess an existing Magento 2 module's readiness for Adobe Marketplace / EQP submission —
  composer metadata completeness, license headers, MFTF test presence, version-constraint sanity,
  support docs, packaging, and EQP static rules — and emit a tiered, scored readiness report
  (Markdown + JSON + SARIF). Read-only. For the deep CVE/secret/EQP security scan use
  `magento2-tools:security`; to actually version/tag/publish a release use
  `magento2-tools:release`.
---

# Magento 2 Marketplace Prep

Assess an existing module's readiness for **Adobe Commerce Marketplace / EQP submission**
and emit a tiered, scored readiness report. This is a **read-only** audit skill — it never
modifies code, never packages or uploads anything. Submission remains the vendor's manual step.

## Core Rules

- **READ-ONLY.** Never modifies source files, never runs `composer archive`, never uploads.
  All checks are purely file-inspection or non-mutating CLI probes.
- **REUSE EQP static rules.** Phase 2 delegates EQP coding-standard checks to
  `security`'s EQP scan rather than duplicating its rule list. See
  `references/eqp-checklist.md` for the cross-reference.
- **Shared severity, EQP tier as a tag.** Findings are graded on the shared scale
  (`context/references/severity.md`). Each marketplace check also puts its **EQP tier** in the
  finding's `tags`:
  - **blocker** — must-fix to pass EQP. Severity `critical` or `high`.
  - **warning** — Marketplace convention; strongly recommended. Severity `medium`.
  - **info** — best-practice advice. Severity `low` or `info`.
  See `references/readiness-scoring.md`.
- **Readiness score.** A 0–100 score is computed from weighted findings. A **PASS** verdict
  requires 0 blockers. See `references/readiness-scoring.md`.
- **Honest gaps.** A missing tool or file is reported as a finding; it is never invented as
  present.

## Workflow

### Phase 0 — Context Resolution

Invoke `context`. Capture `{ctx}`. Hard-stop if the target module directory does
not exist.

### Phase 1 — Scope

Identify the target module `{Vendor}_{Module}` and its path. If not supplied, infer from
composer.json or the directory tree (first custom module found).

### Phase 2 — Readiness Checks

Run **two** complementary checks:

1. **Marketplace-specific checks** (`${CLAUDE_SKILL_DIR}/scripts/check-readiness.sh`).
   Covers: composer metadata completeness, LICENSE file, license headers in PHP files,
   `registration.php` + `etc/module.xml` presence and consistency, MFTF test presence,
   README / user-docs presence, packaging hygiene, and no dev version constraints.
   See `references/eqp-checklist.md` for the full checklist.

2. **EQP static rules** — delegate to `security`'s Phase 5 (the Magento
   coding-standard / EQP static pass). Do **not** re-implement EQP rules here; incorporate
   the `security` EQP findings into the combined findings list. If
   `security` is not available, skip this sub-check and record a
   `scanner_errors` entry.

### Phase 3 — Report

Produce three deliverables:

1. **Markdown readiness report** (LLM deliverable, NOT automated). Written as:
   `{output_root}/marketplace/{Vendor}_{Module}-readiness-{date}.md` (module scope;
   site scope: `readiness-{scope}-{date}.md`).
   Sections: module identity + summary, readiness score + verdict, blockers, warnings, info,
   EQP static summary, skipped checks / scanner errors, recommended next steps.

2. **JSON + SARIF** (automated via `${CLAUDE_SKILL_DIR}/scripts/build-findings.sh`). The
   automated basename uses the underscore module name (e.g. `Acme_OrderExport` →
   `Acme_OrderExport-readiness-{date}`):
   ```
   {output_root}/marketplace/{Vendor}_{Module}-readiness-{date}.json   # OUTPUT_KIND=marketplace
   {output_root}/marketplace/{Vendor}_{Module}-readiness-{date}.sarif
   ```
   The script aggregates findings from check-readiness.sh — plus the delegated
   `security` EQP findings when `EQP_FINDINGS_FILE` is provided (Phase 2.2)
   — and invokes the shared `context/scripts/emit-findings.sh` pipeline with
   `OUTPUT_KIND=marketplace`. Run `build-findings.sh` with `DOCS_ROOT=<output_root>`
   (the resolved `--docs-root` value, or `.docs` by default) so both artifacts land
   under `{output_root}/marketplace/`.

## Marketplace-Specific Checks (check-readiness.sh)

| Check | EQP tier |
|-------|----------|
| `composer.json` `name` matches `{vendor}/{module-*}` pattern | blocker |
| `composer.json` `type: magento2-module` | blocker |
| `composer.json` `version` present | blocker |
| `composer.json` `license` present | blocker |
| `composer.json` `require` includes `magento/framework` | blocker |
| `composer.json` `require` includes a PHP constraint | blocker |
| `composer.json` PSR-4 autoload configured | blocker |
| No `dev-`/`@dev`/wildcard `*` version constraints | blocker |
| LICENSE file present | blocker |
| Copyright/license header present in PHP files | warning |
| `registration.php` present | blocker |
| `etc/module.xml` present | blocker |
| Module name in `registration.php` matches `etc/module.xml` | blocker |
| MFTF tests present under `Test/Mftf/` | warning |
| README / user documentation present | warning |
| No dev artifacts committed (`.DS_Store`, `node_modules/`, etc.) | warning |
| `.gitignore` present | info |

## Execution Mode

Default: **auto** — `agents` when the plugin's context-budget hook reports this conversation
above its threshold, `inline` otherwise. In `agents` mode (`--agents` flag, or `execution_mode` in
`.claude/m2.json` surfaced as `{ctx.execution_mode}` — selection contract in
`context/references/execution-modes.md`) the judgement
passes of this skill are dispatched to the read-only `reviewer` agent with the dimension
**Marketplace readiness** and `model: "sonnet"`, and this skill owns synthesis. The scripted scanners
(`scripts/build-findings.sh`) are deterministic and run identically in both modes.

## Severity Calibration

Findings are graded on the shared five-point scale (`context/references/severity.md`).
The EQP tier is a tag, and it goes with these severities:
- **blocker** — `critical` (blocks EQP pass) or `high` (likely blocks)
- **warning** — `medium`
- **info** — `low` or `info`

See `references/readiness-scoring.md` for the per-check mapping.

## Inputs

```
/marketplace [--module=<Vendor>_<Module>] [--format=markdown|json|sarif] [--agents|--inline]
             [--docs-root=<path>]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

Module scope (basename uses the underscore module name, e.g. `Acme_OrderExport`):
```
{output_root}/marketplace/{Vendor}_{Module}-readiness-{date}.md     # LLM deliverable (Phase 3)
{output_root}/marketplace/{Vendor}_{Module}-readiness-{date}.json   # automated (build-findings.sh)
{output_root}/marketplace/{Vendor}_{Module}-readiness-{date}.sarif  # automated (build-findings.sh)
```
Site scope:
```
{output_root}/marketplace/readiness-{scope}-{date}.md
{output_root}/marketplace/readiness-{scope}-{date}.json
{output_root}/marketplace/readiness-{scope}-{date}.sarif
```
`{output_root}` defaults to `.docs` (`{ctx.docs_root}`); see the `--docs-root`/`DOCS_ROOT`
recipe in `context/references/artifact-layout.md`.

### Output root (`--docs-root`)

This skill accepts `--docs-root=<path>` (see
`context/references/artifact-layout.md`). When set, run the emitter with
`DOCS_ROOT=<path>` so artifacts land under `<path>/marketplace/`; otherwise they default
to `{ctx.docs_root}/marketplace/`. Orchestrators such as `feature`
pass this to collect a run's artifacts under one folder.

## Reference Files

- `references/eqp-checklist.md` — full EQP submission checklist (cross-references
  `security/references/eqp-rules.md` for static code rules).
- `references/readiness-scoring.md` — severities, the EQP tier tag, score formula, verdict.
- `references/packaging.md` — composer package structure, exclusions, validation.

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/check-readiness.sh` — runs all marketplace-specific
  read-only checks and outputs a findings JSON array conforming to
  `context/references/findings-schema.md`.
- `${CLAUDE_SKILL_DIR}/scripts/build-findings.sh` — aggregates check-readiness output and
  emits via the shared `context/scripts/emit-findings.sh` pipeline (JSON + SARIF).
  `OUTPUT_KIND=marketplace`, `SKILL_NAME=marketplace`. The readiness
  score/verdict is injected by `scripts/compute-readiness-score.sh` (POST_JSON_HOOK).

## Acceptance Criteria

- 0 blockers → PASS verdict. Any blocker → FAIL with blockers listed first.
- Readiness score emitted in the JSON document as `readiness_score` (0–100) and in the
  Markdown summary.
- Every finding carries file evidence and a concrete fix recommendation.
- `scanner_errors` accurately reflects any skipped sub-check.

## Related Skills

| Concern | Skill |
|---------|-------|
| Deep CVE / secret / EQP static scan | `security` |
| Version bump, changelog, tag, publish | `release` |
| Context resolution (Phase 0) | `context` |
| Generate MFTF / API tests (if gaps found) | `test-generate` |
