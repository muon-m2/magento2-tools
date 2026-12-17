---
name: feature
version: 2.16.0
description: >-
  Build, add, change or implement Magento 2 functionality end to end, from one change to a
  multi-module integration: blueprint, plan, code, review, tests, report. Also resumes a
  `.docs/{FeatureName}` folder. One surface only: its own skill, e.g. cli-command, admin-form,
  graphql, eav-attribute.
---

# Magento 2 Feature Implement

Drives a Magento 2 feature or change from analysis to tested, reviewed, reported delivery in 7 phases.

## Core Rules

`references/core-rules-detail.md` has the long form of a rule, for an edge case.

- **Mode-driven.** Phase 1 picks `feature` (default), `hotfix` (no Phases 3-4), `extend` (no 3) or `spike` (`references/modes.md`).
- **Two approval gates.** Do not write any code until the user approves both the feature blueprint
  (after Phase 2) and the task plan (after Phase 4), per `context/references/approval-gate.md`.
  In `hotfix` and `extend` mode only the blueprint gate applies.
- **Dry run.** `--dry-run` ends the run before any code: the plan is saved and shown, nothing is asked (`references/modes.md`).
- **Blueprint first.** Save the blueprint before building the module schema, which derives from it.
- **Save before present.** Write `blueprint.md`, `plan.md` and task records to disk and read them back before presenting; cite the path, never present from memory.
- **Ask once.** One batch of questions in Phase 1. Later only for a blocking ambiguity.
- **Continuous execution.** After the plan gate, Phases 5-7 run without check-ins; a finished task cues the next. Stop only for: a blocking ambiguity, an unobtainable input, the smoke cap, 7B done.
- **Review every module** that was created or modified with `review`. Fix every Critical and High finding before the next task.
- **Tests must pass.** All unit tests pass before Phase 7. Never finish with a failing test.
- **Test-first for behaviour (opt-in).** TDD on (`--tdd`, CLAUDE.md, `MAGENTO2_FI_TDD=1`): behaviour-bearing `M*`/`X*` tasks run red → green → refactor; `spike` exempt (`references/tdd-mode.md`).
- **Smoke before report.** Phase 6 runs **6A** (unit tests + coverage) then **6B** (smoke battery); Phase 7 waits until no Critical/High smoke finding is open.
- **Smoke tooling is policy, not preference.** `curl` for REST/GraphQL; **headless** browser for admin/storefront, never headed or a browser-automation MCP server; no browser ⇒ curl tier + Medium finding. A user directive outranks every probe (`context/references/runtime-test-tooling.md`).
- **Smoke loop is bounded.** Critical/High smoke findings go to the owning sub-skill, then Phase 6 re-runs from 6A. After
  **5 iterations** stop and ask the user (`retry` / `accept-known-issues <IDs>` / `abort`).
- **No empty implementations.** Never report a stub class with a `// TODO` body as done.
- **All diagrams are Mermaid.** No ASCII art or external image links.
- **Document before report (required).** 7B may not start until the 7A documentation set is on disk and current (`references/documentation-guide.md`).
- **Guides and user docs are HTML.** One shared inline CSS color schema; each HTML file declares `<meta charset="utf-8">` first in `<head>`.
- **Per-task git commits (opt-in).** `--per-task-commits`, CLAUDE.md or `MAGENTO2_FI_PER_TASK_COMMITS=1` ⇒ one commit per Phase 5 task (`references/per-task-commits.md`).
- **Model tiering.** Advisory `Model tier` per task. Every `Agent` call sets `model` and gets the task brief; comprehension/findings go to `explorer`/`reviewer`, never `Explore`/`general-purpose` (`context/references/execution-modes.md` §"Subagent dispatch").
- **Delegate by probing, never by assumption.** Attempt the sub-skill's `Skill` call; fall back inline only on a real failure, and record it. Never pre-declare one unreachable.
- **Deploy delegation.** D* tasks delegate to `deploy` (module list + environment); `feature` never runs `bin/magento` itself.
- **One artifact home.** Never invoke a sub-skill without `--docs-root=.docs/{FeatureName}`: all reports of the run belong
  in the feature folder (`context/references/artifact-layout.md`).
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.
- **Source of truth.** Never scan unrelated modules under `app/code`, `vendor/` or Magento core to learn how something is
  done. Read only the target of the change and the contracts of modules it depends on.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **After a context compaction,** re-read the reference for the phase in progress before continuing.

## Workflow

### Phase 0 — Resume Check

Only when the user names a feature folder in the request. Never scan `.docs/` for one: without an explicit path the
request is a new feature.

1. Look for a path `.docs/{FeatureName}` in the request. A leading `./`, `docs/` without the dot, and a trailing `/`,
   `/plan.md` or `/blueprint.md` count too. Unclear wording: `references/feature-folder-structure.md` §"Which requests
   resume a folder".
2. If no such path is present in the request: skip Phase 0 entirely and start Phase 1.
3. If a path is present:
    1. Verify `.docs/{FeatureName}/plan.md` exists. If not, tell the user the folder has
       no plan and stop — do NOT fall back to Phase 1, a restart would destroy work.
    2. Verify `.docs/{FeatureName}/blueprint.md` exists and read its `Status:` line.
        - `Status: Complete` — say that the feature is done and ask whether to extend it (another mode) first.
        - `Status: Awaiting Approval` — present the existing blueprint + plan and go to the Phase 4 approval prompt.
        - `Status: Approved` or `Status: In Progress` — proceed to step 3 below.
    3. Announce the feature: name, mode (from blueprint), and a summary of completed vs
       pending tasks from `plan.md`'s **Current State** checklist (`[x]` vs `[ ]`,
       and the next unchecked task).
    4. Jump directly to **Phase 5 "Resuming a partial run"**. Do NOT re-elicit, re-plan or ask again for the blueprint
       and plan approvals. All Phase 5 rules apply unchanged.

### Phase 1 — Elicit and Analyze

Pick the mode, resolve `{Vendor}` (`{ctx.vendor}`, never hardcoded), ask in one batch, state your understanding.
**Read `references/phase1-4-design.md` before starting this phase.**

**Multi-spec requests.** If the request names more than one spec or feature, run the first only (say which; list the rest). After Phase 7B, `AskUserQuestion`: "N specs remain: `<list>`. Continue here, or `/clear` and start the next fresh? (each feature adds ~150–300k tokens of context)" Options: **`/clear` and start fresh (Recommended)** — print `/magento2-tools:feature <remaining specs>` to run after `/clear`; **Continue here** — proceed to the next spec in place. Never hard-stop; no queue file.

### Phase 2 — Feature Blueprint (APPROVAL GATE)

**Read `references/phase1-4-design.md` before starting this phase** (steps 1–3).

4. Create the feature folder `{ctx.docs_root}/{FeatureName}/` if it does not exist (anchored at the
   project root per the **Artifact location** rule — never under `{ctx.magento_root}`). Read
   `references/feature-folder-structure.md` first.
   **Write** the blueprint to `.docs/{FeatureName}/blueprint.md` with `Status: Awaiting Approval`
   as the first line. Never present a blueprint that has not been saved. Fill `{skill_versions}`, here and in
   `plan.md`, with the output of
   `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh feature context`.
5. **Confirm the file is on disk** (read it back), then present the complete blueprint to the user
   and cite its path: *"Blueprint saved to `.docs/{FeatureName}/blueprint.md` — review there or below."*
6. Before accepting approval, scan section 12 (Open Questions). Present a blocking, unresolved question with the blueprint
   and wait for the answer, the one exception to "ask once".
7. **Wait for explicit approval.** Do not proceed to Phase 3 until the user approves the blueprint.
   If the user requests changes, revise, save again, and re-confirm on disk before presenting.

### Phase 3 — Module Schema

New-vs-modify matrix, surfaces, Mermaid `graph TD` schema. **No approval pause** — present it with the Phase 4 plan.
**Read `references/phase1-4-design.md` before starting this phase.**

### Phase 4 — Task Breakdown (APPROVAL GATE)

**Read `references/phase1-4-design.md` before starting this phase** — steps 1–7 in full. Condensed:

6. **Write `plan.md` (`Status: Awaiting Approval`) AND the detailed task records to disk before
   presenting.** Records go to `tasks.md` (≤ 5) or `tasks/`, never into `plan.md`.
7. **Confirm `plan.md` and the task records are on disk** (read them back), then present the plan
   inline, citing the paths.
8. Print the approval block from `references/task-breakdown-guide.md` §"Approval Gate".
9. **Wait for explicit approval.** Do not write any code until the user approves. If the
   user requests changes, revise **both** `plan.md` and the affected task records, keep them in
   sync, re-confirm on disk, and present again. Once approved, set `Status: Approved` in both
   `blueprint.md` and `plan.md`.

### Phase 5 — Execute

**At Phase 5 start:** set `Status: In Progress` in both `blueprint.md` and `plan.md`.

**Resuming a partial run:** if `.docs/{FeatureName}/plan.md` exists with `Status: In Progress`,
read it and the task records (`tasks.md` or `tasks/`), and resume from the first unchecked item in Current State. Never
re-run a task marked `[x]`.

**Read `references/phase5-task-types.md` before starting this phase** (env context, fallback, task types in full).

#### Environment context (resolve once, before Phase 5 tool steps)

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). `{runner}` = `{ctx.runner}`, `{magento}` = `{ctx.magento_cli}` (null ⇒ manual next steps), tools = `{ctx.tools.*}` (null ⇒ skip and report). Never hardcode a runner.

Work through the approved tasks in dependency order; `Parallel: yes` tasks may run as sub-agents (`references/task-breakdown-guide.md`).

#### Per-task completion protocol (mandatory — closes every task type below)

A task is **not done until its checkbox is flipped in `plan.md`.** Never defer this to Phase 6 or 7: an unchecked
completed task breaks resume. Once a task's acceptance criteria are met, **before the next task**, in this order:

1. In `.docs/{FeatureName}/plan.md`, change `- [ ] {ID}: …` to `- [x] {ID}: …` in `## Current State` (no such line:
   add it), and `{ID}: …` to `✅ {ID}: …` in the node's label in `## Task Dependency Graph` (no such node: skip).
2. Save both in one edit, then read them back to confirm they landed.
3. If per-task commits are on, make the commit now.
4. Do **not** begin the next task until `plan.md` shows `[x]` for the task just finished.
5. **Immediately begin the next unchecked task**, in the same turn, with no progress summary and no check-in; after the
   last, Phase 6.

**"→ run the Per-task completion protocol"** in the task types means these five steps. Parallel tasks: once per task as
each one finishes, not once for the wave.

#### Fallback discipline (applies to every delegating task below)

Fall back inline only when the `Skill` call actually fails; then keep the type prefix (never relabel to `X`), generate from the skill's own `references/`, and record the failure on the `Skill:` line. `D*` never runs inline.

#### Task types (M*, X*, R*, T*, E*, G*, I*, C*, L*, Q*, V*, D*)

Each delegates with `--docs-root=.docs/{FeatureName}`.

### Phase 6 — Test

Refuse to run against production unless `CLAUDE.md` contains `Allow smoke on production: true`.
**Read `references/phase6-test.md` before starting this phase.**

### Phase 7 — Documentation and Final Report

**7A** documentation is **required** — on disk and current before **7B**, the final report.
**Read `references/phase7-docs-report.md` before starting this phase.** Fill
`{skill_versions}` as in Phase 2, for `feature module-create review context`.
After 7B, if specs remain, run the **Multi-spec requests** ask (Phase 1).

## Inputs

```
/feature "<feature request(s)>" | resume ./.docs/<FeatureName>
         [--mode=hotfix|extend|spike] [--tdd|--no-tdd] [--per-task-commits] [--dry-run]
```

Without `--mode`, the request's wording picks the mode (`references/modes.md`).
Shared flags and old spellings: `context/references/cli-contract.md`. This skill takes no `--yes`.

## Outputs

Each feature lives in `.docs/{FeatureName}/` at the project root: `blueprint.md`, `plan.md`, the task
records, the Phase 7A documents and `report.md`, which is also printed. Sub-skill reports nest by
category, e.g. `.docs/{FeatureName}/reviews/`. Full tree: `references/feature-folder-structure.md`.

## Reference Files

Besides the files each phase names:

- `references/core-rules-detail.md` — the long form of a Core Rule.
- `references/mode-hotfix.md`, `mode-extend.md`, `mode-spike.md` — only the chosen mode.
- `references/feature-blueprint-format.md` — Phase 2; `references/module-schema-guide.md` — Phase 3.
- `references/tdd-mode.md`, `references/per-task-commits.md` — only when that option is on.
- `references/smoke-test-guide.md`, `smoke-runner.md` — Phase 6B; `smoke-browser-suites.md` if S3–S7 run,
  `error-signal-baseline.md` if S8 exits non-zero.
- `references/documentation-guide.md` — Phase 7A.
- `references/final-report-format.md` — Phase 7B; `tradeoffs-catalog.md`, only the entries met.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/feature-blueprint.md` — Phase 2; `templates/plan.md`, `templates/task-record.md` — Phase 4.
- `templates/smoke-scenarios.md`, `smoke-findings.md`, `smoke-run-report.md` — Phase 6B; `templates/final-report.md` — 7B.

## Scripts

`${CLAUDE_SKILL_DIR}/scripts/smoke-baseline.sh` (S1), `smoke-browser.mjs` (S3–S7) and
`smoke-tail-since.sh` (S8) run in Phase 6B. Usage and exit codes: `references/smoke-runner.md`.

## Acceptance Criteria

`references/modes.md` lists what `hotfix`, `extend` and `spike` leave out.

- No code was written before the user approved the blueprint and the task plan.
- Every task in `plan.md` is checked `[x]`.
- Every created or modified module was reviewed, with no Critical or High finding open.
- All unit tests pass, and no Critical or High smoke finding is open unless the user accepted it.
- The 7A documentation set is on disk and current, and `report.md` links it.
- Every sub-skill report is under `.docs/{FeatureName}/`.

## Related Skills

Invoke them with the `Skill` tool, never through a separate agent, which would lose the conversation.

Task types: `module-create` M*, `review` R* (`--diff`), `test-generate` T* and 6A, `eav-attribute` E*, `graphql` G*,
`extension-point` I*, `system-config` C*, `cli-command` L*, `message-queue` Q*, `lint` V*, `deploy` D* and 6B fixes.

Smoke findings (6B S9): `fix` by default, `debug` for error signals, `perf-audit` for slow or N+1, `security` for ACL and
CSRF, `frontend` for storefront changes, `data-migration` for patches. Phase 7A: `docs`, per module.
