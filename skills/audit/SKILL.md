---
name: audit
version: 1.2.0
description: >-
  Full pre-release, release-readiness or "audit everything" pass over a Magento 2 module: runs
  review, security, perf-audit, lint and, where they apply, a11y-audit, marketplace and
  breeze-compat into ONE ranked report. Read-only. One dimension: that skill. To build or change
  something use feature.
---

# Magento 2 Audit

Read-only **release-readiness orchestrator**. Runs the whole findings family over a module (or
codebase), fans the dimensions out in parallel, and collapses their per-dimension JSON/SARIF into
one consolidated, de-duplicated, severity-ranked report + one merged SARIF. This is the *inspect*
counterpart to `feature` (which *builds*).

## Core Rules

- **Read-only.** This skill and every dimension it dispatches only read and emit reports. It never
  edits code, also with `--compare`. Remediation is a separate, explicit step (**Fix Routing** below).
- **Delegate by probing, never by assumption.** The dimension skills ship in the **same plugin**: attempt the
  invocation and fall back only on an actual failure.
- **One artifact home.** Every dimension writes below the same `{output_root}`: `--docs-root=<output_root>` for a skill,
  `DOCS_ROOT=<output_root>` for a script.
- **Consolidate, don't concatenate.** The deliverable is ONE document — deduplicated across
  dimensions by `file:line`+category+title, severity-normalized, with a single verdict. Never hand
  the user seven separate reports to reconcile.
- **Reviewer agents by default.** Phase 2 dispatches the `reviewer` agents without asking first: they
  are read-only. Only `--inline` or the project's `execution_mode` changes that, see **Execution
  Mode**. The consolidation is identical either way.
- **Adaptive scope.** Only run the dimensions the module's surface warrants (accessibility only when
  storefront templates exist; breeze-compat only under a Breeze theme; marketplace only when
  release-readiness is asked for). Record skipped dimensions in the report — never let an unrun
  dimension read as "clean."
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Resolve vendor, edition, Magento/PHP versions, runner, theme
(including Breeze), and available tools. All dimensions inherit this — never re-probe per dimension.

### Phase 1 — Scope and dimension selection

Resolve the target module(s) or `--scope=site`. Detect the surfaces present and pick the dimension
set from `references/dimensions.md`:

- **Always:** architecture/quality/security **review**, **security**, **perf-audit**,
  **lint**.
- **Conditional:** **a11y-audit** (storefront `.phtml` present), **breeze-compat**
  (Breeze theme active), **marketplace** (release-readiness / Marketplace submission requested).

Present the chosen dimension set and any skipped dimensions with the reason.

### Phase 2 — Fan-out (parallel)

Dispatch the selected dimensions concurrently, in two ways:

- **Judgement dimensions** → dispatch `reviewer` subagents, one per review dimension
  (Architecture/API · Security · Frontend/admin · Testing/tooling · Performance/operations), per
  `review/references/parallel-review.md`. Read-only agents; pass each one's `model` tier per
  `references/parallel-dispatch.md`. Read both before you dispatch.
- **Scripted dimensions** → run the scanner of each specialist skill (`security`, `perf-audit`, `lint`, `a11y-audit`,
  `marketplace`, `breeze-compat`). They need no LLM turn:

  ```bash
  M2_RUN_ID=<run id> TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> SCOPE=<module|site> SCAN_ROOT={ctx.module_dir} \
  RUNNER="{ctx.runner}" COMPOSER_LOCK={ctx.magento_root}/composer.lock THEME=<family> DOCS_ROOT=<output_root> \
  bash ${CLAUDE_PLUGIN_ROOT}/skills/<skill>/scripts/build-findings.sh > /dev/null
  ```

  `<family>`, for `a11y-audit` only: the name in `[ ]` that
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/theme-preset.sh --only=a11y` prints. Exit 1: leave `THEME` empty.

  Each saves JSON and SARIF and prints the path on stderr: `emit-json: wrote {path}`. Keep the paths for Phase 3.

Record each dimension that did not run, skipped or crashed, with `run-manifest.sh skip <run id> <dimension> --reason=<text>`.

Save the findings of the judgement dimensions too: write them into one JSON array, each shaped as in
`context/references/finding-shape.md` with the categories of `review`, then

```bash
M2_RUN_ID=<run id> SKILL_NAME=review OUTPUT_KIND=review BASENAME_KIND=review FINDINGS_FILE=<findings.json> \
SKILL_VERSION="$(bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh" --bare review)" \
TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> SCOPE=<module|site> OUTPUT_DIR=<output_root>/reviews \
bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/emit-findings.sh" > /dev/null
```

It prints the saved path like the scanners. Write the array also when it is empty: `[]`.

### Phase 3 — Consolidate

```bash
M2_RUN_ID=<run id> INPUT_JSONS="<the JSON paths from Phase 2>" EXPECTED_DIMENSIONS="<skill names of the dimensions from Phase 1>" \
TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> \
SCOPE=<module|site> DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/consolidate.sh > /dev/null
```

`INPUT_DIR` instead of `INPUT_JSONS` reads the newest of each kind in a directory. The script merges the findings,
de-duplicates them by `file:line`+category+title (highest severity, every dimension that raised it), merges
`scanner_errors`, computes `audit_verdict` (`PASS`/`CONDITIONAL`/`FAIL`) and `audit_score`, saves the `outputKind=audit`
JSON and SARIF, and prints the path on stderr. `EXPECTED_DIMENSIONS`, e.g. `review security perf-audit lint`, also names
those that crashed: one without a report is recorded as failed, so the verdict is not `PASS`. The script adds the audit
to the findings history (`references/findings-history.md`). Read `references/consolidation.md` only to explain a score or a merge.

### Phase 4 — Report

Author the consolidated Markdown report at
`{output_root}/audits/{Vendor}_{Module}-audit-{date}.md`, under the base name of the JSON that
`consolidate.sh` printed:

- **Versions and run**, the output of `M2_RUN_ID=<run id> bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh audit context`.
- **Verdict + score** (from Phase 3) and a one-line readiness statement.
- **Dimension coverage table** — every dimension run, its finding count, and every dimension
  skipped with the reason.
- **Findings**, severity-ranked, each with `file:line` evidence, the dimension(s) that raised it,
  impact, and recommendation. Cross-dimension duplicates appear once.
- **Fix Routing** — the owning skill for each finding class (see below), so remediation is a
  deterministic next step.
- **Trend** — the output of this command as it is, with its notes:

  ```bash
  DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/findings-history.sh trend --module=<Vendor_Module> --scope=<module|site>
  ```

### Phase 5 — Closure diff (`--compare` only)

The baseline is the given file, else the last audit of the same module. Find that one before Phase 1:
`DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/findings-history.sh last --module=<Vendor_Module> --scope=<module|site>` prints its path,
and its dimensions on stderr; exit 3 means there is none, so say that nothing can be compared. Run the same dimensions
again unless the user chose others, consolidate, then:

```bash
M2_RUN_ID=<run id> BASELINE_JSON=<baseline.json> CURRENT_JSON=<path that consolidate.sh printed> TARGET_MODULE=<Vendor_Module> \
TARGET_PATH=<path> DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/compare-findings.sh > /dev/null
```

The baseline is never overwritten. The script compares **by fingerprint**, not by `id` or line, and sorts into six buckets:

| Bucket | Meaning |
|--------|---------|
| `closed` | In the baseline, absent now. |
| `still_open` | In the baseline, present now. |
| `waived` | Suppressed by `{output_root}/findings/waivers.yml`, or by `.claude/m2/waivers.yml` when only that file exists — reported with its reason, never counted closed. |
| `regressed` | **Absent from the baseline, present now** — introduced by the remediation itself. |
| `skipped` | Not found again, but its dimension did not run, or one of its scanners newly failed or is `degraded`/`skipped`. **Never** closed: absence of a result is not a result. |
| `not_comparable` | Present now, but its dimension did not run or failed in the baseline. Never called new or regressed. |

Tag a `gate: manual` item that the human has not yet actioned `pending-manual` in the report: it is `still_open`, but the
remediation did not fail.

Author the Markdown closure report alongside the JSON: the bucket counts, the
`verdict_delta` and `score_delta`, every regression in full, and the residual risk. Repeat each `not comparable:` line the
script prints; with different dimensions, do not present the score change as progress.

### Phase 6 — Threshold (`--fail-on` only)

```bash
DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/check-threshold.sh --fail-on=<severity> \
  --require=<dimensions from Phase 1, comma-separated> [--baseline=<baseline.json>] <path that consolidate.sh printed>
```

Exit 0 nothing at that severity or above, 1 findings, 3 unknown because a scanner failed or a dimension has no result, 2 wrong
call. Never turn 3 into a pass, and never choose a baseline yourself. End the answer with the rest of the output and, last,
the `AUDIT GATE:` line, word for word. A CI job cannot read it from the exit code of the session: it runs the script itself on the saved JSON
(`references/findings-history.md`, "In CI").

## Execution Mode

Default: **agents**, the Phase 2 fan-out. `--inline`, or `{ctx.execution_mode}` from the project settings
(`context/references/execution-modes.md`), runs the same dimensions one after the other in the main conversation, with the
same consolidation and the same files.

## Fix Routing

This skill never fixes; it routes. The mapping is a **contract, not a judgement call**: never pick an executing skill
yourself. For each finding run

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/route-finding.sh --skill=<producer> --category=<category> \
     [--subcategory=<sub>] [--severity=<sev>] [--file=<evidence path>]
```

It prints `owner<TAB>gate<TAB>rationale`. An `unrouted` finding is reported as unrouted, never quietly given to `fix`.

For an ordered, approvable plan of the whole report use `triage`; `remediate` then executes it.

## Inputs

```
/audit --module=<Vendor>_<Module>[,…] [--scope=module|site] [--include=<dim,dim>]
       [--exclude=<dim,dim>] [--release-readiness] [--compare[=<baseline.json>]]
       [--fail-on=<severity> [--baseline=<baseline.json>]]
       [--agents|--inline] [--docs-root=<path>] [--parent=<run id>]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

- `--scope=site` — audit the whole `app/code` tree instead of one module.
- `--include=` / `--exclude=` — force a dimension on/off, overriding surface detection.
- `--release-readiness` — always include `marketplace`.
- `--compare[=<baseline.json>]` — after re-running the dimensions, diff against that earlier
  findings document, by default the last audit of the module, and emit a closure report (Phase 5). It re-runs **every**
  selected dimension; narrow it with `--include=` when the remediation was targeted.
- `--fail-on=critical|high|medium|low|info` — end with a pass or fail line for that severity (Phase 6).
  `--baseline=<baseline.json>` leaves out, and lists, what that earlier report already has. Without it nothing is compared.
- `--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

## Outputs

```
{output_root}/audits/{Vendor}_{Module}-audit-{date}.md      # consolidated report (LLM)
{output_root}/audits/{Vendor}_{Module}-audit-{date}.json     # consolidated findings (outputKind=audit)
{output_root}/audits/{Vendor}_{Module}-audit-{date}.sarif    # merged SARIF for CI / Code Scanning
{output_root}/audits/{Vendor}_{Module}-closure-{date}.md     # --compare: closure report (LLM)
{output_root}/audits/{Vendor}_{Module}-closure-{date}.json    # --compare: outputKind=closure
{output_root}/audits/{Vendor}_{Module}-closure-{date}.sarif   # --compare: still-open + regressed + not comparable
{output_root}/findings/history.jsonl                          # one line per audit, appended by consolidate.sh
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

Per-dimension artifacts remain under their own category dirs (`reviews/`, `audits/`, `quality/`,
`accessibility/`, `marketplace/`, `breeze-compat/`) so a dimension can be re-read in isolation.

## Reference Files

- `references/dimensions.md` — Phase 1: what each dimension needs, its output kind and model tier.
- `references/parallel-dispatch.md` — Phase 2, `agents` mode: models, failure isolation.
- `references/consolidation.md` — Phase 3, to explain a merge, verdict or score.
- `references/findings-history.md` — only for a question about the history, the trend or a CI job.
- `context/references/finding-shape.md` — Phase 2, to save the findings of the judgement dimensions.

## Scripts

In `${CLAUDE_SKILL_DIR}/scripts/`: `consolidate.sh` (Phase 3), `findings-history.sh` (Phases 4 and 5),
`compare-findings.sh` (Phase 5), `check-threshold.sh` (Phase 6). `audit-verdict.sh` is called by the others.

## Acceptance Criteria

- One consolidated document set exists under `{output_root}/audits/`, and its JSON has
  `outputKind=audit`, `audit_verdict`, `audit_score` and `dimension_coverage`.
- The report names every dimension that ran and every dimension that was skipped, with the reason.
- An issue raised by several dimensions appears once, at its highest severity, with all of them
  named.
- Every finding has an owner from `route-finding.sh` or is reported as unrouted.
- With `--compare`, every identifiable baseline finding is in one bucket, and nothing from a
  crashed, `degraded` or `skipped` scanner is in `closed`.
- With `--fail-on`, the answer ends with the `AUDIT GATE:` line that the script printed.
- No code was changed.

## Related Skills

| Need | Skill |
|------|-------|
| One dimension only | `review`, `security`, `perf-audit`, `a11y-audit`, `lint`, `marketplace`, `breeze-compat` |
| Build / change behaviour | `feature` |
| Act on the WHOLE report | `triage` (plan), then `remediate` (execute) |
| Fix ONE routed finding | `fix`, `upgrade`, `test-generate` |
| Verify the fixes closed | `audit --compare` |
| Environment context | `context` |
