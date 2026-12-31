# Mode: `extend`

For adding a single surface (plugin / observer / patch / data patch) to an existing
module without creating new modules. Reuses Phase 2-4 in a shortened form (no module
schema; one task block).

Pipeline:

| Phase | Action |
|-------|--------|
| 0 | `context` |
| 1 | Collect: target module + surface + intent |
| 2 | Mini-blueprint: surface, files added, interactions |
| 3 | **SKIPPED** |
| 4 | Task list (minimal): one task for the surface, typed by its work (`I` for an observer, `C` for configuration, else `X`) + R* + T* + V*, **written to `plan.md` with a `## Current State` checklist**. Phase 4 is **not** skipped in `extend` — only Phase 3 is. |
| 5 | Execute via `module-create --augment` for the new files; mark each task `[x]` in `plan.md` `## Current State` on completion — SKILL.md Phase 5 *Per-task completion protocol*. |
| 6 | Test: 6A unit tests; 6B reduced smoke — S1 + S8 + only the suites for the added surface. |
| 7 | Documentation (7A) + Report (7B) |

**Smoke scope (Phase 6B):** same shape as `hotfix` — always S1/S8/S9, plus suite(s) matching
the added surface (e.g. observer added → S6 of the controller that dispatches the event;
plugin on a public service → S2 + S3/S5 of the affected admin surface).

**Documentation scope (Phase 7A):** update the affected module's docs and refresh the developer/user
guide sections the new surface touches; add API examples if the surface is REST/GraphQL; `spec.md`
only if the design changed. See `documentation-guide.md`.

## Escalation

| Trigger | Action |
|---------|--------|
| Extend change requires a new surface not in scope | Re-plan and notify |
