# Mode: `hotfix`

Skip Phases 3-4 (Module Schema, Task Breakdown). Use when the request is **small and
already understood**: a one-file bug fix, a single config tweak, a small text or label
change. The blueprint is reduced to a 3-section variant (problem, change, verification).

If after Phase 1 the change is bigger than that, escalate to `feature` mode and notify
the user: "Change is larger than initial estimate — switching to full mode."

## Hotfix Pipeline

| Phase | Action |
|-------|--------|
| 0 | `context` invocation |
| 1 | Collect: symptom + intended change + verification |
| 2 | Mini-blueprint (3 sections): problem, change, verification. Save to `.docs/{slug}/blueprint.md`. |
| 3 | **SKIPPED** |
| 4 | **SKIPPED** |
| 5 | Execute: apply the change as a single task; commit; run `php -l` + `xmllint` on touched files. |
| 6 | Test: 6A unit tests for affected modules; 6B reduced smoke — S1 + S8 + only the suites for surfaces the hotfix actually touched. |
| 7 | Documentation (7A, reduced) + Report (7B): refresh the touched module's docs; short report (3 sections — what was changed, why, verification) + abbreviated Section 10 smoke summary. |

**Hotfix still invokes `review` after the change** (diff mode). It still
requires test coverage for the change. The only things skipped are the schema and detailed
breakdown phases — there is one logical task.

**Smoke scope (Phase 6B):**

- Always run: `S1` baseline & probe, `S8` exception.log diff, `S9` triage.
- Run conditionally on what the hotfix touched:
  - REST handler edited → `S2` (only the affected endpoints).
  - Admin controller / layout / config XML edited → `S3` + `S4` (only changed sections) + `S6`.
  - Frontend page / template / JS edited → `S6` (the affected route) + `S7` (only the affected
    My Account tab if any).
  - Grid declaration edited → `S5` (only the affected grid).
- The loop and 5-iteration cap apply identically.

**Documentation scope (Phase 7A):** reduced — refresh the touched module's `technical-reference.md`
+ add a `CHANGELOG.md` note. No full guide set unless the hotfix changed admin/API behaviour a user
or developer relies on. See `documentation-guide.md`.

## Phase 5 Hotfix Loop

Hotfix mode collapses Phase 5 to a single task. The execute loop is:

1. Identify the file(s) to change.
2. Apply the change.
3. Run `php -l` / `xmllint` on touched files.
4. Invoke `review --diff` on the touched module(s).
5. Fix Critical/High; log Medium.
6. Commit with prefix `[hotfix]`.

No M*, R*, T* task breakdown — the change is a single unit. `hotfix` skips Phase 4, so there is
no `plan.md` / `## Current State` to maintain and no resume bookkeeping applies; the Per-task
completion protocol is an `extend`/`feature`-mode concern. (If a hotfix grows past 3 files or
needs a new module, escalate to `feature` mode per Escalation below — that mode does write
`plan.md`.)

## Escalation

| Trigger | Action |
|---------|--------|
| Hotfix change touches > 3 files | Escalate to `feature` mode, notify user |
| Hotfix change requires a new module | Escalate to `feature` mode, notify user |
