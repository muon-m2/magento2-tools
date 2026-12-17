---
name: review
version: 2.5.1
description: >-
  Review a Magento 2 module or diff for architecture, framework requirements, security, code quality,
  maintainability, PHPDoc, and test coverage. Use when asked to review, validate, or assess a
  module or diff. Environment-independent: needs no Docker, bin/magento, or database. For a full
  multi-dimension release audit use magento2-tools:audit; for security-only depth (CVEs, secrets,
  EQP) magento2-tools:security; for performance-only depth magento2-tools:perf-audit.
---

# Magento 2 Module Review

Review Magento 2 modules with static evidence first. Use runtime tools only when they are already available and safe. A
missing tool or unavailable Magento runtime is an environment limitation, not a module defect.

## Core Rules

- Treat the module as source under review; do not edit files unless the user asks for fixes.
- Prefer static analysis and direct file inspection over runtime assumptions.
- Do not require Docker, Make, Magento CLI, Composer install, database access, network access, or a running Magento
  instance.
- Use every relevant static-analysis tool that is available locally; skip unavailable tools and report them clearly.
- Avoid reviewing `vendor/` as source unless the user explicitly points to a vendor-distributed module.
- Report findings first, ordered by severity, with file and line references. See
  `references/evidence-citation.md` for citation rules covering grep matches, XML structures,
  missing files, and cross-file findings.
- Separate confirmed defects, recommendations, subjective style notes, and environment limitations.
- Evaluate code style, PHPDoc, DRY, SOLID, KISS, and SRP as maintainability criteria; only escalate when they create
  concrete risk or violate Magento standards.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.

## Workflow

### Phase 0 — Context Resolution

Invoke `context` unless the caller already resolved it. Capture `docs_root`, `magento_root` and
`execution_mode`. A value it cannot resolve is an environment limitation, so go on.

Read `.claude/m2/rules.md` in the project root when it exists. It holds the project's house rules.

### Phase 1 — Module Scope

- Determine module name from `registration.php`, `etc/module.xml`, or `composer.json`.
- **If module identity cannot be resolved from any of these three sources, stop immediately.** Report to
  the user which files are missing or malformed. Do not proceed to Phase 2 with an unknown module.
- Record path, namespace, package type, Magento version hints, and feature surface.
- In Claude Code: use the `Read` tool for individual files, `Bash` with `grep -r` for
  targeted pattern searches, and the `explorer` subagent for broad module discovery
  (keeps results out of main context). Avoid `rg` unless confirmed available.
- After this phase, present a brief module profile (name, path, file counts, surfaces present), then
  continue to Phase 2 without waiting for acknowledgment unless the user has asked to approve scope
  before proceeding.
- **Scope selection:** default to **full review** when the user's request contains any of:
  audit, release-readiness, security review, comprehensive, or report.
  Treat output format (HTML, Markdown) as a separate, orthogonal choice — do not use it as a scope signal.
  Default to **quick review** when the user passes `--quick` or says quick, fast, time-boxed, or brief.
  Ask only when the request is genuinely ambiguous (e.g. bare "review this module").
- **Large module protocol (>50 PHP files or >150 total files):** read all config XML fully; read every
  file in `Api/`, `Controller/`, `Plugin/`, and `Observer/` fully; sample-read (first 60 lines) all
  remaining PHP files; state the sampling strategy in the report scope section.

### Phase 2 — Architecture Map

- Map registration, Composer metadata, DI, routes/controllers, service contracts, domain models, persistence,
  config, presentation, cron/queue, APIs, GraphQL, plugins, observers, and tests.
- Use `references/review-checklist.md` as the evaluation source for all tier criteria. Load it on demand
  when entering each tier — do not load it upfront for areas that will not be reached.

### Phase 3 — Optional Static Tool Passes

- Prefer safe file-only commands first: PHP lint, XML lint, JSON validation, Composer validation, grep-pattern
  scans.
- Run Magento/PHP tooling only if present: PHPCS, PHPMD, PHPStan, Psalm, PHPUnit, Rector dry-run, Semgrep.
- Use `${CLAUDE_SKILL_DIR}/scripts/static-tool-probe.sh` to list available tools and suggested commands without
  assuming they exist.
- Use `${CLAUDE_SKILL_DIR}/scripts/discover-module.sh <module-path>` for a quick source inventory.
- Use `${CLAUDE_SKILL_DIR}/scripts/collect-evidence.sh <module-path>` for grep-based risk and surface scans.
- **Script output:** summarise grep/tool output to the top 30 most relevant file:line references before proceeding.
  Do not dump raw script output into context; extract only patterns that warrant further investigation.
- See `references/static-analysis-tools.md` for the full command list and failure-classification rules.

### Phase 4 — Code Quality and Architecture

- Validate Magento architectural requirements and framework best practices.
- Check security, persistence, API boundaries, DI patterns, frontend escaping, admin ACL/config, cron/queue safety,
  and test coverage.
- Check code style and PHPDoc against `references/phpdoc-code-style.md`.
- Check DRY/SOLID/KISS/SRP and separation of concerns as maintainability concerns.
- Check the module against `.claude/m2/rules.md` when it exists. Quote the broken rule in the finding.
  A house rule adds checks or settles a style question. It never switches off a security check, see
  "Project overrides" in `context/references/cli-contract.md`. Name the file in the report.

### Phase 5 — Report

- Use findings-first structure: severity, impact, evidence, recommendation, verification.
- Include tool results and skipped checks.
- Every run, in every mode, saves three files with one base name,
  `{output_root}/reviews/{Vendor}_{Module}-review-{date}`: `.json`, `.sarif` and `.md`. They are
  anchored at the project root, never under `{ctx.magento_root}`. `{output_root}` is the
  `--docs-root` value when the caller passed one, else `{ctx.docs_root}`. Only a diff run without
  changed files stops earlier and saves nothing.
- **JSON and SARIF:** write the findings array per `context/references/findings-schema.md` to a file,
  then run the shared emitter, which writes both:

  ```bash
  SKILL_NAME=review OUTPUT_KIND=review BASENAME_KIND=review MODE=<full|quick|diff> DIFF_REF=<ref> \
  SKILL_VERSION="$(bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh" review | sed 's/.*@//')" \
  FINDINGS_FILE=<findings.json> TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> \
  OUTPUT_DIR="${DOCS_ROOT_ARG:-.docs}/reviews" \
  bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/emit-findings.sh" > /dev/null
  ```

  `DIFF_REF` counts only with `MODE=diff`: the ref `diff-scope.sh` compared with.
  `DOCS_ROOT_ARG` is the resolved `--docs-root` value. Run it from the project root: an in-`src/` cwd
  would write into the Magento tree.
  It prints `wrote <path>`. The other files take that base name: a second run of the day gets `-2`
  (`context/references/artifact-layout.md`, "Several runs on one day").
- **Markdown:** write it from `references/report-template.md`.
- **Printing** follows `--format`: `markdown` by default, `json` when another skill called. `html`
  also saves the report as `.html` from `templates/report.html`. Load that file only then.
- Update `Reviewer:` to `Claude Code using review`, and fill `{skill_versions}` with the output of
  `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh review context`.

### Phase 6 — Fixes, If Requested

- First route every finding and recommendation per the **Fix Routing** table below. Invoke the
  routed skill for each item it owns; only items the table marks inline are fixed in this skill.
- Fix inline items in severity order: Critical first, then High, then Medium, then Low. Do not
  silently drop any severity level — anything not fixed is listed as residual risk in the second report.
- Keep each change scoped to its confirmed finding. Do not clean up surrounding code.
- After each fix, rerun the best available static check on the modified file before proceeding to the
  next finding. If a fix introduces a new finding, report it to the user rather than fixing it silently.
- Add/update tests for behaviour changes.
- Save a second report as in Phase 5, emitter first. It gets the next free base name, so the first one
  stays. It summarises resolved findings, items delegated to other skills (naming the skill per item),
  and residual risk.

## Execution Mode

Default: **auto** — `agents` when the plugin's context-budget hook reports this conversation
above its threshold, `inline` otherwise. `--agents` (or `execution_mode` in `.claude/m2.json`, surfaced as
`{ctx.execution_mode}`) dispatches one
read-only `reviewer` subagent per review dimension and this skill owns synthesis — the
selection contract, precedence, and invariants are in
`context/references/execution-modes.md`. Read `references/parallel-review.md` before
delegating: it defines the subtask split, tie-breaking, and model guidance.

## Diff Mode

Use when the user invokes with `--diff[=<ref>]` or when this skill is called from
`feature` / `fix` / `upgrade` after a
code change. Read `references/diff-mode.md` for the full algorithm.

- Run `${CLAUDE_SKILL_DIR}/scripts/diff-scope.sh <module-path> <ref>` (default ref `origin/main`) to obtain
  the changed-file list — committed, uncommitted and untracked changes since the branch left `<ref>`,
  so a review run straight after a task sees that task's uncommitted work. If exit 1, report "no
  findings — nothing to review" and stop.
- Restrict mapping, tool passes and the checklist to the changed files, and set the diff fields of
  the report and the JSON, as that file's override table says. Cross-file findings cite the outside
  file with `crossFile: true`.

## Quick Review Mode

Use when the user passes `--quick` or asks for a quick review, or after the Phase 1 profile check when the user confirms. A module qualifies
for quick review when it has **fewer than 20 PHP files AND none of** `webapi.xml`, `etc/schema.graphqls`,
`etc/frontend/routes.xml`, or `etc/adminhtml/routes.xml` present — any of these files warrants a full review regardless
of size.

Cover all **Tier 1 areas** (matching the checklist) plus a registration sanity check. Do not include Testing (Tier 2) in
quick reviews.

- **Security:** ACL, CSRF, escaping, input validation, secrets, SQL safety.
- **Persistence and setup:** declarative schema, parameterised queries, idempotent patches, schema whitelist.
- **Dependency injection:** constructor injection only, no ObjectManager in production code, proxies for heavy deps.
- **Controllers and CSRF:** HTTP interface compliance, form-key validation, GET idempotency, explicit authorisation.
- **Service contracts and APIs:** ACL on all exposed endpoints, anonymous access justified, no raw-array API types.
- **Registration sanity:** `registration.php`, `composer.json`, `etc/module.xml` — naming, constraints, autoload.

Note explicitly which Tier 2 and 3 areas were skipped. If any Critical or High finding appears, recommend a full review.

## Severity

Use the shared five-point scale (Critical / High / Medium / Low / Info) defined in
`context/references/severity.md` — including its adjustment rules and the
suspected-but-unconfirmed handling. Every finding must include impact, evidence,
recommendation, and a verification or test suggestion. See `references/severity-examples.md`
for the Magento-specific calibration matrix.

## Fix Routing

When the user asks to act on findings or report recommendations, route each item to the skill
that owns that work before touching code. The mapping is a **contract, not a judgement call** —
it lives in `context/references/fix-routing.md` and is resolved by
`context/scripts/route-finding.sh`. Do not restate it here and do not pick an
executing skill ad hoc.

```
route-finding.sh --skill=review --category=<finding.category> \
                 [--subcategory=<sub>] [--severity=<sev>] [--file=<evidence path>]
  → owner<TAB>gate<TAB>rationale
```

- Invoke the routed skill with the finding's `file:line` evidence, its `fingerprint`, and the
  report path, so it does not re-derive the diagnosis.
- `gate: auto` may be applied within an approved batch; `gate: manual` items are **never**
  executed automatically — report them as human actions (e.g. rotating a leaked credential,
  which deleting the code does not do).
- `owner: unrouted` means no row matched. Report it as unrouted — never fall back to
  `fix` by guesswork.
- `owner: inline` means this skill fixes it directly, in severity order, per Phase 6 above.
- Exception — invoked from another skill: when this review ran in diff mode on behalf of
  `feature`, `fix`, or `upgrade`, return findings to the calling skill
  instead of routing; the caller owns remediation.
- To route a whole report rather than one finding, use `triage`, which applies
  waivers, filters by confidence, and emits an ordered remediation plan.

## Inputs

```
/review --module=<Vendor>_<Module> | <path> [--diff[=<ref>]] [--quick] [--no-tier-3]
        [--format=markdown|html|json|sarif] [--agents|--inline] [--docs-root=<path>]
```

`<ref>` defaults to `origin/main`. `--no-tier-3` skips `references/tier3-checks.md`. The modes are
described in the sections above; without `--quick`, Phase 1 selects the scope.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.
Deprecated: `--diff <ref>`, use `--diff=<ref>`; a bare `quick` argument, use `--quick`. Start the reply with `WARN: … is deprecated, use …`.

## Outputs

Every run saves three files:

```
{output_root}/reviews/{Vendor}_{Module}-review-{date}.md      # report, written in Phase 5
{output_root}/reviews/{Vendor}_{Module}-review-{date}.json    # findings (emit-findings.sh)
{output_root}/reviews/{Vendor}_{Module}-review-{date}.sarif   # for CI / GitHub Code Scanning
```

`--format=html` adds the `.html` file. `--format` selects what is printed.

### Output root (`--docs-root`)

This skill accepts `--docs-root=<path>` (see
`context/references/artifact-layout.md`). When set, run the emitter with
`OUTPUT_DIR=<path>/reviews` so artifacts land there; otherwise they default
to `{ctx.docs_root}/reviews/`. Orchestrators such as `feature`
pass this to collect a run's artifacts under one folder.

## Reference Files

- `references/review-checklist.md`: full architecture and best-practice checklist (3 risk tiers).
- `references/phpdoc-code-style.md`: PHPDoc, comments, Magento code style, DRY/SOLID/KISS/SRP.
- `references/static-analysis-tools.md`: full tool command list and how to classify failures.
- `references/parallel-review.md`: subtask split, Claude Code agent guidance, model guidance.
- `references/severity-examples.md`: Magento severity calibration matrix.
- `references/evidence-citation.md`: citation rules for grep, XML, missing-file, and cross-file findings.
- `references/report-template.md`: Markdown report structure.
- `references/diff-mode.md`: invocation and algorithm for `--diff` mode.
- `references/tier3-checks.md`: WCAG, plugin/preference collision, PCI scope, GDPR data
  retention. Runs in full review; skipped in quick mode and with `--no-tier-3`.

## Templates

- `templates/report.html`: HTML report template (load only for HTML output).

## Scripts

- `discover-module.sh`, `static-tool-probe.sh` and `collect-evidence.sh` in
  `${CLAUDE_SKILL_DIR}/scripts/`: module inventory, available tools, and grep-based scans (Phase 3).
- `${CLAUDE_SKILL_DIR}/scripts/diff-scope.sh`: lists files changed in a module since a git ref (powers diff mode).
- `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/emit-findings.sh`: writes the findings JSON document per
  the shared schema (`context/references/findings-schema.md`) and its SARIF 2.1.0 copy. Owned by the
  `context` hub and reused by every findings-emitting skill.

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
