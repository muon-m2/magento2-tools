# Phase 0 — Resume a Feature Folder

Part of the `feature` skill — read at Phase 0, only when the request names a feature folder that has a `plan.md`.

1. Verify `.docs/{FeatureName}/blueprint.md` exists and read its `Status:` line.
    - `Status: Complete` — say the feature is done and ask whether to extend it (another mode).
    - `Status: Awaiting Approval` — present the existing blueprint + plan and go to the Phase 4 approval prompt.
    - `Status: Approved` or `Status: In Progress` — go on to step 2.
2. Announce the feature: name, mode, the done and pending tasks of the **Current State**
   checklist in `plan.md`, and the next unchecked task.
3. Write on to the folder's open run manifest (`run-manifest.sh open feature` with `DOCS_ROOT=.docs/{FeatureName}`),
   else start one there. Its absence never blocks a resume.
4. Jump to **Phase 5 "Resuming a partial run"** in SKILL.md. Do NOT re-elicit, re-plan or ask again for the two
   approvals.

With `--dry-run`, `references/modes.md` §"Dry run" says where to stop.
