# Changes to the Task Order

Part of the `feature` skill — read in Phase 5 when the order of the work changes, or is found to differ from the
Task Dependency Graph in `plan.md`. The graph always shows the order that is really followed, and
`## Execution Order Changes` says what changed and why.

## What counts as a change

- A task starts, or was finished, while a task with an arrow into it is not done.
- A task waits for another one that the graph does not name.
- A task is added, dropped, split or merged, or a dependency turns out to be missing or wrong.

No change: tasks without an arrow between them run one after another or in any order, a smoke suite that does not
apply is skipped, and the fix loop from `S9` back to `D1` runs, which the graph already draws.

## May the order change?

- The "Execution Ordering Rules" in `references/task-breakdown-guide.md` still hold: no review before the work it
  reviews, no deploy before `V1`, no report before `S9`.
- A new order for the approved tasks needs no new approval. Record it, name it in one line, and go on.
- A task added, dropped or changed so that the result differs from what the user approved: ask before doing it.
  A task that only splits, or fixes, approved work does not need this.

## Update the plan

Before the first task of the new order starts, in one edit of `plan.md`:

1. **Graph.** Redraw the arrows to the new order. Put a short reason on each new or moved arrow, without quotes or
   brackets: `X1 -->|CH1: needs the new column| M2`. `CH1` is the number of the entry in step 3 (`C1` would be a
   store configuration task; a plan that already has entries `C1`, `C2`, … keeps that form). Add a node for a new
   task and remove the node of a dropped one. Keep the ✅ marks. The graph must stay free of cycles.
2. **`## Current State`.** Move the lines of the open tasks into the new order, because a resume starts at the first
   unchecked one. Add a line for a new task and remove the line of a dropped one. Never uncheck finished work.
3. **`## Execution Order Changes`.** Replace "None." with an entry, or add one at the end. Never rewrite an old entry.
   A plan without this section gets it before `## Current State`.

   ```markdown
   ### CH1 — {YYYY-MM-DD} — {short title}

   - **Planned:** R1 → M2 → R2 → X1
   - **Actual:** R1 → X1 → M2 → R2
   - **What changed:** {tasks moved, added, dropped or split, and the arrows that changed}
   - **Why:** {the fact that forced it, with the file, error or finding that showed it}
   - **Effect:** {what now waits, runs earlier or must be checked again, or "none"}
   ```

   "Why" is a cause, not "a better order". If the cause is not known any more, write that and do not invent one.
4. **Task records.** Correct `Depends on:` and `Parallel:` of each affected task. In `tasks/`, rename the affected files
   so that `{NNN}` follows the new order. Write a record for a new task. Keep the record of a dropped one, with
   `Dropped: see CH1 in plan.md` as its first line and without a new number.
5. **Codes.** A new task takes its prefix from the table in `references/task-breakdown-guide.md`; one that is new to the
   plan gets a line in `## Task Codes`. Then run `bash ${CLAUDE_SKILL_DIR}/scripts/check-task-codes.sh .docs/{FeatureName}`
   and correct what it names. A plan without `## Task Codes` is older than this rule: skip the check, and keep its IDs.

Read `plan.md` back, then start the task.

## The order had already changed

When a finished task has an open task before it in the graph, or the check at the start of Phase 6 finds a difference,
do the same update at once. Draw what really happened, not what was planned, and add
`- **Recorded:** after the fact` to the entry.

A plan without a graph, such as a short `extend` plan, needs steps 2 to 5 only.
