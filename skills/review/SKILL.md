---
name: review
version: 2.6.1
description: >-
  Review a Magento 2 module or diff for architecture, framework rules, security, code quality,
  PHPDoc and test coverage. Use to review, validate or assess code. Needs no running Magento. Full
  release audit: audit. CVEs and secrets: security. Performance only: perf-audit.
---

# Magento 2 Module Review

Review Magento 2 modules with static evidence first. A missing tool or Magento runtime is an environment limitation, not a
module defect.

## Core Rules

- Treat the module as source under review; do not edit files unless the user asks for fixes.
- Do not require Docker, Make, Magento CLI, Composer install, database or network access, or a running Magento instance.
  Use runtime tools only when they are already available and safe.
- Use every relevant static-analysis tool that is available locally; skip unavailable tools and report them clearly.
- Avoid reviewing `vendor/` as source unless the user explicitly points to a vendor-distributed module.
- Report findings first, ordered by severity, with file and line references.
- Separate confirmed defects, recommendations, style notes, and environment limitations.
- Evaluate code style, PHPDoc, DRY, SOLID, KISS, and SRP as maintainability criteria; only escalate when they create
  concrete risk or violate Magento standards.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

With `--explain=<rule-id>` review nothing: go to **Explain a Rule** below.

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `docs_root`, `magento_root` and
`execution_mode`. A value it cannot resolve is an environment limitation, so go on.

Read the project's house rules, `.claude/m2/rules.md` in the project root, when the file exists.

### Phase 1 — Module Scope

- Determine module name from `registration.php`, `etc/module.xml`, or `composer.json`.
- **If module identity cannot be resolved from any of these three sources, stop immediately.** Report to
  the user which files are missing or malformed. Do not proceed to Phase 2 with an unknown module.
- Record path, namespace, package type, Magento version hints, and feature surface.
- For a broad discovery use the `explorer` subagent, which keeps the results out of this conversation.
- After this phase, present a brief module profile (name, path, file counts, surfaces present), then
  continue to Phase 2 without waiting for acknowledgment unless the user has asked to approve scope
  before proceeding.
- **Scope selection:** default to **full review** when the user's request contains any of:
  audit, release-readiness, security review, comprehensive, or report.
  Treat output format (HTML, Markdown) as a separate, orthogonal choice — do not use it as a scope signal.
  Default to **quick review** when the user passes `--quick` or says quick, fast, time-boxed, or brief.
  Ask only when the request is genuinely ambiguous (e.g. bare "review this module").
- `${CLAUDE_SKILL_DIR}/scripts/discover-module.sh <module-path>` prints the source inventory.
- **Large module protocol (>50 PHP files or >150 total files):** read all config XML fully; read every
  file in `Api/`, `Controller/`, `Plugin/`, and `Observer/` fully; sample-read (first 60 lines) all
  remaining PHP files; state the sampling strategy in the report scope section.

### Phase 2 — Architecture Map

- Map registration, Composer metadata, DI, routes/controllers, service contracts, domain models, persistence,
  config, presentation, cron/queue, APIs, GraphQL, plugins, observers, and tests.
- Read `references/review-checklist.md`, the index: which file holds which dimension and tier. Read the `checklist-*.md`
  file of a dimension when you start it, and only if the module has code for it.

### Phase 3 — Optional Static Tool Passes

- Safe file-only commands first: PHP lint, XML lint, JSON and Composer validation, grep scans. Then, only if present:
  PHPCS, PHPMD, PHPStan, Psalm, PHPUnit, Rector dry-run, Semgrep.
- `bash ${CLAUDE_SKILL_DIR}/scripts/static-tool-probe.sh <module-path>` lists the tools that are present. Run a command as
  printed, from the project root.
- `bash ${CLAUDE_SKILL_DIR}/scripts/collect-evidence.sh <module-path>` prints grep hits for risks and surfaces.
- Never dump raw output into the conversation. Keep at most the 30 `file:line` references that need a closer look.
- Read `references/static-analysis-tools.md` when a tool is missing or fails, to classify the failure.

### Phase 4 — Code Quality and Architecture

- Work through the checklist files: architecture, security, persistence, API boundaries, DI, frontend escaping, admin
  ACL/config, cron/queue safety, test coverage.
- Check code style and PHPDoc against `references/phpdoc-code-style.md`.
- Tier 3 sections: only in a full review without `--no-tier-3`. `references/tier3-checks.md` lists them.
- Check the module against the house rules. Quote the broken rule in the finding.
  A house rule adds checks or settles a style question. It never switches off a security check, see
  "Project overrides" in `context/references/cli-contract.md`. Name the file in the report.

### Phase 5 — Report

- Use findings-first structure: severity, impact, evidence, recommendation, verification.
- Include tool results and skipped checks.
- Every review, in every mode, saves `.json`, `.sarif` and `.md` with one base name, see **Outputs**. Only a diff run
  without changed files stops earlier and saves nothing.
- **JSON and SARIF:** write the findings array to a file, each finding as `context/references/finding-shape.md` shows,
  then run the shared emitter, which writes both:

  ```bash
  M2_RUN_ID=<run id> SKILL_NAME=review OUTPUT_KIND=review BASENAME_KIND=review MODE=<full|quick|diff> DIFF_REF=<ref> \
  SKILL_VERSION="$(bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh" --bare review)" \
  FINDINGS_FILE=<findings.json> TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> \
  OUTPUT_DIR="${DOCS_ROOT_ARG:-.docs}/reviews" \
  bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/emit-findings.sh" > /dev/null
  ```

  `DIFF_REF` counts only with `MODE=diff`: the ref `diff-scope.sh` compared with.
  `DOCS_ROOT_ARG` is the resolved `--docs-root` value. Run it from the project root, never from `src/`.
  It prints `wrote <path>`. The other files take that base name: a second run of the day gets `-2`.
- **Markdown:** write it from `references/report-template.md`. Read `references/evidence-citation.md` first for a finding
  that rests on a grep match, XML, a missing file or more than one file.
- **Printing** follows `--format`: `markdown` by default, `json` when another skill called. `html`
  also saves the report as `.html` from `templates/report.html`. Load that file only then.
- Fill `{skill_versions}` with the output of
  `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh review context`.

### Phase 6 — Fixes, If Requested

- First route every finding and recommendation per the **Fix Routing** table below. Invoke the
  routed skill for each item it owns; only items the table marks inline are fixed in this skill.
- Fix inline items in severity order, Critical first. Never drop a severity level silently: what is not fixed is listed as
  residual risk in the second report.
- Keep each change scoped to its confirmed finding. Do not clean up surrounding code.
- After each fix, rerun the best available static check on the file before the next one. Report a finding that a fix
  introduces, never fix it silently.
- Add/update tests for behaviour changes.
- Save a second report as in Phase 5, emitter first. It gets the next free base name, so the first one
  stays. It names resolved findings, items delegated (and to which skill) and residual risk.

## Execution Mode

Default: **auto**: `agents` when the context-budget hook attached a note, else `inline`. Flags, the user's words and
`{ctx.execution_mode}` come first, in that order. Name the mode in the report.

In `agents` mode one read-only `reviewer` subagent works per review dimension and this skill owns synthesis. Before you
dispatch, read `context/references/execution-modes.md` and `references/parallel-review.md` (the split, tie-breaking, models).

## Diff Mode

Use when the user invokes with `--diff[=<ref>]` or when this skill is called from
`feature` / `fix` / `upgrade` after a
code change. Read `references/diff-mode.md` first.

- `bash ${CLAUDE_SKILL_DIR}/scripts/diff-scope.sh <module-path> <ref>` (default ref `origin/main`) prints the changed
  files: committed, uncommitted and untracked since the branch left `<ref>`. On exit 1, report "no findings — nothing
  to review" and stop.
- Restrict mapping, tool passes and the checklist to the changed files, and set the diff fields of the report and the JSON
  as `references/diff-mode.md` says. Cross-file findings cite the outside file with `crossFile: true`.

## Explain a Rule

`--explain=<rule-id>` reads no module and saves no report. Run this and show what it prints: the rule, why it matters,
a compliant example and who fixes it.

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/explain-rule.sh <rule-id>
```

- The id is `{skill}/{category}/{subcategory}` of a finding, such as `security/csrf`, or a rule id alone, such as `SI-07`.
  The `id` field of a finding is only a running number: look up its skill, category and subcategory in the report.
- Exit 1: unknown id. Show the nearest ids it prints, never explain the rule from memory.
- House rules in `.claude/m2/rules.md` have no ids: quote that file.

## Quick Review Mode

Use with `--quick`, when the user asks for a quick review, or when the user confirms it after the Phase 1 profile. A module
qualifies when it has **fewer than 20 PHP files AND none of** `webapi.xml`, `etc/schema.graphqls`,
`etc/frontend/routes.xml`, `etc/adminhtml/routes.xml`: any of these warrants a full review regardless of size.

Cover every **Tier 1** section of `checklist-security.md`, `checklist-architecture.md` and `checklist-performance.md`, plus
"Registration And Packaging" as a sanity check. Do not include Testing (Tier 2).

Name the Tier 2 and 3 areas that were skipped. After a Critical or High finding, recommend a full review.

## Severity

Use the shared five-point scale in `context/references/severity.md`, with its adjustment rules and its handling of
suspected, unconfirmed defects. Read `references/severity-examples.md` when a Magento case is not clear.

## Fix Routing

When the user asks to act on findings or recommendations, first route each item to the skill that owns that work. The
mapping is a **contract, not a judgement call**: never pick an executing skill yourself.

```
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/route-finding.sh --skill=review --category=<finding.category> \
     [--subcategory=<sub>] [--severity=<sev>] [--file=<evidence path>]
  → owner<TAB>gate<TAB>rationale
```

- Invoke the routed skill with the finding's `file:line` evidence, its `fingerprint` and the report path.
- `gate: auto` may be applied within an approved batch; `gate: manual` items are **never**
  executed automatically — report them as human actions (e.g. rotating a leaked credential).
- `owner: unrouted` means no row matched. Report it as unrouted, never fall back to `fix`.
- `owner: inline` means this skill fixes it (Phase 6).
- Exception — invoked from another skill: when this review ran in diff mode on behalf of
  `feature`, `fix`, or `upgrade`, return the findings to the caller instead of routing.
- To route a whole report, use `triage`.

## Inputs

```
/review --module=<Vendor>_<Module> | <path> [--diff[=<ref>]] [--quick] [--no-tier-3]
        [--format=markdown|html|json|sarif] [--agents|--inline] [--docs-root=<path>] [--parent=<run id>]
/review --explain=<rule-id>
```

`<ref>` defaults to `origin/main`. `--no-tier-3` skips the Tier 3 sections of the checklist files. Without `--quick`,
Phase 1 selects the scope.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.
Deprecated: `--diff <ref>`, use `--diff=<ref>`; a bare `quick` argument, use `--quick`. Start the reply with `WARN: … is deprecated, use …`.

## Outputs

Every review saves three files, the report, the findings, and SARIF for CI / GitHub Code Scanning:

```
{output_root}/reviews/{Vendor}_{Module}-review-{date}.{md,json,sarif}
```

`--format=html` adds the `.html` file. `--format` selects what is printed. `--explain` saves nothing.

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never under `{ctx.magento_root}`.

## Reference Files

- `references/review-checklist.md` — Phase 2: the index of the checklist files and the tiers.
- `references/checklist-{security,architecture,performance,frontend,testing,accessibility}.md` — Phases 2 and 4: one per
  dimension, when you start it.
- `references/static-analysis-tools.md` — Phase 3, when a tool is missing or fails.
- `references/phpdoc-code-style.md` — Phase 4: PHPDoc, code style, DRY/SOLID/KISS/SRP.
- `references/tier3-checks.md` — Phase 4, full review without `--no-tier-3`: the Tier 3 sections, how to suppress a hit.
- `references/severity-examples.md` — Phase 5, for a severity that is not clear.
- `references/evidence-citation.md` — Phase 5: how to cite grep, XML, missing files and cross-file findings.
- `references/report-template.md` — Phase 5: the Markdown report.
- `references/diff-mode.md` — only with `--diff`.
- `references/parallel-review.md` — only in `agents` mode.

## Templates

- `templates/report.html`: HTML report template (load only with `--format=html`).

## Scripts

- In `${CLAUDE_SKILL_DIR}/scripts/`: `discover-module.sh` (Phase 1), `static-tool-probe.sh` and `collect-evidence.sh`
  (Phase 3), `diff-scope.sh` (diff mode).
- In `context/scripts/`: `emit-findings.sh` (Phase 5), `route-finding.sh` (Fix Routing), `explain-rule.sh`.

## Acceptance Criteria

- The `.md`, `.json` and `.sarif` files exist under `{output_root}/reviews/` with the same base name.
- The report states its scope (full, quick or diff) and the areas skipped.
- Every finding has severity, impact, evidence, a recommendation and a verification step.
- Missing tools are listed as environment limitations, not as defects.
- No file changed unless the user asked for fixes. After fixes, the v2 report shows each finding as
  resolved, delegated to a named skill, or residual risk.

## Related Skills

| Need | Skill |
|------|-------|
| Full multi-dimension release audit | `audit` |
| Security-only depth: CVEs, secrets, EQP | `security` |
| Performance-only depth | `perf-audit` |
| An ordered remediation plan from the findings | `triage` |
| Behaviour change, or a bug fix with RCA | `feature`, `fix` |
