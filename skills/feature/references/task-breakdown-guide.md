# Task Breakdown Guide

Use this file during Phase 4 to decompose a feature into ordered tasks, assign dependencies,
and produce diagrams the user can review before approving implementation.

---

## Task ID Format

Tasks use a two-part ID: `{TypePrefix}{Number}`

| Prefix | Type | Work | Skill |
|--------|------|------|-------|
| `M` | Create Module | A new module | `module-create` |
| `X` | Modify Module | A change to an existing module that no other row covers, including fixes of findings. `explorer` may map the module first | `manual`, `module-create` (augment), `indexer`, `i18n`, `fix`, `upgrade` |
| `E` | EAV Attribute | A product, customer, address or category attribute | `eav-attribute` |
| `G` | GraphQL | A query, mutation, type or batch loader | `graphql` |
| `B` | REST API | REST endpoints for an entity | `webapi` |
| `F` | Frontend | A storefront asset, theme, component or CMS widget | `frontend`, `widget`, `breeze-theme`, `breeze-adapt` |
| `U` | Admin UI | An admin grid, form or other admin screen | `admin-listing`, `admin-form` |
| `I` | Extension Point | A plugin, observer or preference on existing code | `extension-point` |
| `C` | Store Configuration | Fields in Stores > Configuration | `system-config` |
| `L` | CLI or Cron | A console command or a cron job | `cli-command` |
| `Q` | Message Queue | An asynchronous queue | `message-queue` |
| `N` | Data | A data patch, an import or a data transformation | `data-migration` |
| `T` | Test | Writing or expanding tests, or running a named suite | `test-generate` |
| `R` | Review | The review of one created or modified module | `review` |
| `A` | Audit | A read-only check beyond that review: security, performance, accessibility, Marketplace | `audit`, `security`, `perf-audit`, `a11y-audit`, `marketplace`, `breeze-compat` |
| `V` | Validate | The quality gate | `lint` |
| `K` | Package | Composer packages, archives, install checks. Publishing only when the user asked for it | `manual`, `release` |
| `H` | Documentation | Guides and documents that the request itself asks for, and following a guide to test it | `docs` |
| `D` | Deploy | A deployment | `deploy` |
| `W` | Wait | An input that only a person can give: an account, a key, a decision | `manual` |
| `S` | Smoke | A suite of Phase 6B, emitted by the skill, not planned by hand | `feature` |
| `P` | Report | The final report, with the documentation of Phase 7A | `manual` |

**The list is closed.** Use only these prefixes, each only with the meaning in its row: a guide is `H`, never `G`, and
fixing findings is `X`, never `F`. Never invent a prefix. Work that seems to fit no row is `X` when it changes a
module; otherwise take the nearest row and say in the task's description what is special about it. When two rows fit,
take the one whose skill does the work.

**Type by work, not by tool availability.** The Skill column names each task's *default delegate*, not a
precondition for the type. `manual` is allowed in every row. Admin config is always `C`, an extension point always `I`,
even when the skill is absent and the work is generated inline (`references/phase5-task-types.md` §"Fallback discipline"). Never
downgrade such a task to `X` because its generator did not run: that loses the routing the prefix exists for.

`scripts/check-task-codes.sh` reads this table, so a new prefix is added here and nowhere else.

### `S*` smoke tasks

Smoke tasks are emitted automatically when Phase 6B starts, not by the planner during Phase 4.
They are still recorded in `plan.md`'s `## Current State` checklist (so resume can pick them
up mid-loop) and in either `tasks.md` or `tasks/` so each suite's scope is documented. IDs are
the fixed suite numbers from `references/smoke-test-guide.md` (`S1` baseline & probe, `S2` REST,
`S3` admin login, `S4` Stores Config, `S5` admin grids, `S6` new/changed routes, `S7` customer
flows, `S8` exception.log diff, `S9` triage). Suites that do not apply to the feature are
omitted, not left unchecked.

---

## Task Record Format

Each task must contain:

```
### {ID}: {Short Title}

Type: {the Type of the prefix, from the table above}
Target: {module name or file path}
Depends on: {comma-separated IDs, or "none"}
Skill: {a skill of that row, or "manual"}
Model tier (advisory): {opus | sonnet | haiku}
Estimate: {S = <30 min | M = 30–90 min | L = >90 min}

Description:
{One to three sentences. What is done, not how.}

Included changes:
- {File path} — {what changes and why}
- {File path} — {what changes and why}

Risks:
- {Potential risk and mitigation, or "None identified"}

Acceptance criteria:
- {Specific, verifiable outcome}
- {Another criterion}
```

Estimate is informational only. Do not block execution on estimates.

---

## Model tier (advisory)

Each task record carries a `Model tier (advisory)` field — the model tier the task would ideally
run on. For a task run through the `Skill` tool it is **advisory**: no sub-skill of this plugin
pins a `model:`, so the task runs on the session model and the field guides manual `/model`
switching (see SKILL.md §"Model tiering"). It takes live effect whenever the work is dispatched to
a subagent — the `Agent` tool's `model` parameter pins the tier (rules:
`context/references/execution-modes.md` §"Subagent dispatch").

Default tier by task type:

| Tier | Task types | Why |
|------|-----------|-----|
| `opus` | `X`, `R`, `A`, `S9` triage | edits to unfamiliar code, review judgment, and security/perf triage — a weaker model here misses findings or mis-wires DI |
| `sonnet` | `M`, `T`, `I`, `G`, `B`, `F`, `U`, `N`, `H`, `K`, `S2`/`S4`/`S6`/`S7`, `P` | scaffolding, tests, extension points, scenario-bearing smoke, and report synthesis — correctness matters but the shape is known |
| `haiku` | `C`, `L`, `Q`, `E`, `V`, `D`, `S1`/`S3`/`S5`/`S8` | mechanical admin config, tool-running, and script-driven smoke |

The planner may raise a specific task above its default, recording a one-line reason on the task's
`Model tier (advisory)` line: a `G` surface with batch loaders / auth / schema migration → `opus`;
an architecturally novel `M` module → `opus`. Never downgrade `R` reviews or `S9` triage below
`opus`. A `W` task runs on no model: write `none`.

---

## Task Structure: Single File vs Folder

Task records are written **before the Phase 4 approval gate** (Phase 4 step 6), alongside
`plan.md`, so the user can review the full task detail before approving. They are still kept
**out** of `plan.md` itself — the plan stays an index; the detail lives only in the files below.
On a change-request, revise both `plan.md` and the affected records and keep them in sync.

**≤ 5 tasks** — save all task records to a single flat file: `.docs/{FeatureName}/tasks.md`.

**> 5 tasks** — save each task to its own file inside `.docs/{FeatureName}/tasks/`, named
`{NNN}-{ID}-{kebab-title}.md` (e.g. `001-M1-create-xyz-core.md`, `002-R1-review-xyz-core.md`).
The folder allows individual tasks to be read and updated in isolation during long-running
implementations, and the `{NNN}` prefix sorts them into execution order.

`{NNN}` is the **zero-padded execution-order index** (`001`, `002`, `003`, …) taken from the
dependency order: the first wave of tasks (no unmet dependencies) is `001`, the next wave `002`,
and so on. Tasks expected to run **in parallel** (same wave — marked `Parallel: yes`, with no
dependency between them) share the **same** `{NNN}`. Two tasks with index `003` are a parallel
group; index `004` only starts after every `003` task completes. The index encodes the same
ordering as the dependency graph in `plan.md` — keep them in sync.

```
tasks/
├── 001-M1-create-xyz-core.md
├── 002-R1-review-xyz-core.md
├── 003-X1-extend-checkout.md     # 003-X1 and 003-X2 run in parallel
├── 003-X2-extend-customer.md
├── 004-T1-test-xyz-core.md
└── ...
```

---

## Execution Plan Format (plan.md)

Save the execution plan to `.docs/{FeatureName}/plan.md` **for review before the approval gate**
(Phase 4 step 6), with `Status: Awaiting Approval`; flip it to `Status: Approved` once the user
approves. This file is the single source of truth for resuming interrupted runs. Its path is
anchored at the project root (`{ctx.docs_root}`), never under `{ctx.magento_root}`.

Required structure:

```markdown
# {Feature Name} — Execution Plan

Date: {YYYY-MM-DD}
Status: Awaiting Approval | Approved | In Progress | Complete
Blueprint: .docs/{FeatureName}/blueprint.md

---

## Implementation Flow

{Mermaid flowchart TD diagram — phases and approval gates}

---

## Module Schema

{Mermaid graph TD diagram — modules and their relationships from Phase 3}

---

## Task Dependency Graph

{Mermaid graph LR diagram — task-level dependency graph}

---

## Task Codes

{table: each prefix this plan uses, once, with its Type and one short phrase}

---

## Execution Order Changes

None. {after approval: one entry per change, `references/plan-changes.md`}

---

## Current State

- [ ] {ID}: {Short Title}
- [ ] {ID}: {Short Title}
- [ ] ...

(Mark each task [x], with the model that did it, immediately after it completes: `- [x] {ID}: {Short Title} — {model}`.
This section drives resume logic.)

---

## Smoke Iterations

Count: 0 / 5
Last run: —
Outcome: —

(The skill maintains this block during Phase 6B. Increment Count BEFORE each Phase 6 entry.
At Count == 5 with unresolved Critical/High, halt and prompt the user per
`smoke-test-guide.md` §Halt Prompt.)
```

Update the `Status:` line to `In Progress` at the start of Phase 5 and to `Complete` at the end
of Phase 7. After every completed task, mark it `[x]` with its model, put ✅ in front of its
ID in the Task Dependency Graph, and save `plan.md`. When the order of the tasks changes, update the
graph and record what changed and why (`references/plan-changes.md`).

---

## Execution Ordering Rules

1. Module creation tasks (`M*`) for a dependency must complete before the module that depends on it.
2. Review tasks (`R*`) must immediately follow their corresponding creation or modification task.
3. Test tasks (`T*`) may run in parallel with other creation tasks when they are for different modules.
4. A single validate task (`V1`) runs after all module and test tasks are complete.
5. Deploy (`D1`) runs after `V1`.
6. Smoke suites (`S1`–`S9`) run as Phase 6B, after D1 and Phase 6A unit tests pass. Within
   Phase 6B the order is strict: **S1 → S2 → S3 → S4 → S5 → S6 → S7 → S8 → S9**. S1 and S8
   are always present; S2–S7 are emitted only when applicable.
7. Report (`P1`) is always last and only runs once S9 records 0 Critical / 0 High findings (or
   the user has chosen `accept-known-issues` at the iteration cap).

Default ordering template:

```
M1 → R1 → M2 → R2 → X1 → R3 → T* → V1 → D1 → (6A unit) → S1 → S2..S7 → S8 → S9 → P1
                                                              ↑               │
                                                              └─ fix loop ────┘  (max 5 iterations)
```

---

## Mermaid Dependency Graph

Produce a dependency graph showing which tasks block others. Use `graph LR` (left to right).

```mermaid
graph LR
    M1[M1: Create {Vendor}_XyzCore] --> R1[R1: Review {Vendor}_XyzCore]
    M2[M2: Create {Vendor}_XyzAdmin] --> R2[R2: Review {Vendor}_XyzAdmin]
    R1 --> M2
    R1 --> T1[T1: Unit tests XyzCore]
    R2 --> T2[T2: Unit tests XyzAdmin]
    T1 --> V1[V1: Validate all]
    T2 --> V1
    V1 --> D1[D1: Deploy]
    D1 --> S1[S1: Baseline & probe]
    S1 --> S2[S2: REST scenarios]
    S2 --> S3[S3: Admin login]
    S3 --> S4[S4: Stores Config]
    S4 --> S5[S5: Admin grids]
    S5 --> S6[S6: New routes]
    S6 --> S7[S7: Customer flows]
    S7 --> S8[S8: exception.log diff]
    S8 --> S9{S9: Critical/High?}
    S9 -- No --> P1[P1: Final report]
    S9 -- Yes / iter<5 --> FIX[Fix via delegated skill]
    FIX --> D1
    S9 -- Yes / iter==5 --> HALT([Halt: ask user])
```

Rules:

- Every task appears as a node with both ID and short title in the label.
- Arrows show blocking direction (A → B means B cannot start until A is done).
- Parallel tasks have no arrow between them.
- No legend inside the graph. The prefixes are explained in `## Task Codes` of `plan.md`.

**Marking a finished task.** When a task's checkbox becomes `[x]`, put ✅ in front of the ID in that
node's label, in the same edit:

```mermaid
graph LR
    M1[✅ M1: Create {Vendor}_XyzCore] --> R1[R1: Review {Vendor}_XyzCore]
```

- Change only the label. The node ID before the bracket, the brackets, quotes and arrows stay as they are.
- Mark each node once, where its label is defined. Nodes without a task (`FIX`, `HALT`) get no mark.
- A graph without that node, such as a short `extend` plan, needs no change.
- If a task is opened again (`[ ]`), remove its ✅ and its model too.
- `## Current State` decides what is done. When the marks differ, correct the graph to match it; resume picks the
  next task from the checklist, not from the graph.
- A mark changes only the label. The arrows change when the order does (`references/plan-changes.md`).

---

## Mermaid Flow Diagram

Produce a sequential flow diagram for the human reader. Use `flowchart TD` (top to bottom).
This shows phases, not individual tasks.

```mermaid
flowchart TD
    A([Start: User request]) --> B[Phase 1: Elicit & Analyze]
    B --> C[Phase 2: Feature Blueprint]
    C --> D{User approves blueprint?}
    D -- No --> C
    D -- Yes --> E[Phase 3: Module Schema]
    E --> F[Phase 4: Task Breakdown]
    F --> G{User approves plan?}
    G -- No --> F
    G -- Yes --> H[Phase 5: Execute tasks]
    H --> I[Phase 6A: Unit + Coverage]
    I --> I2{Unit tests pass?}
    I2 -- No --> K1[Fix unit failures]
    K1 --> I
    I2 -- Yes --> SM[Phase 6B: Smoke battery S1..S9]
    SM --> SM2{Critical or High?}
    SM2 -- No --> L[Phase 7: Final report]
    SM2 -- Yes --> CNT{Iteration < 5?}
    CNT -- Yes --> FIX[Delegate fixes via matching skill]
    FIX --> I
    CNT -- No --> HALT([Halt: ask user — retry / accept / abort])
    L --> M([Done])
```

Include this flow diagram verbatim in the task breakdown output; it provides high-level orientation.

---

## Parallel Execution

Tasks with no dependency between them may be executed in parallel using sub-agents. Apply these rules:

- Only parallelize when the user has explicitly authorized parallel execution, or when there are
  ≥ 3 independent creation tasks and the user has not said "sequential".
- Never parallelize a review task with the creation task it reviews.
- Never parallelize two tasks that write to the same module.
- When parallelizing, note in the task record: `Parallel: yes` and list which tasks run together.

---

## Approval Gate

After producing the task breakdown, print this block (rules: `context/references/approval-gate.md`):

> **Approval needed: implement {Feature Name}**
>
> - **Changes:** {count} tasks, {count} modules to create, {count} to modify; estimate {sum of estimates}.
>   Then missing unit tests and the documentation set
> - **Cannot be undone:** {what a rollback does not restore, such as dropped columns, or "nothing"}
> - **Left out:** {what was found but is not part of this, or "nothing"}
> - **Full plan:** `.docs/{FeatureName}/plan.md`
>
> Reply **proceed** to start, or say what to change.

Do not write any code or invoke any sub-skill until the user approves.
