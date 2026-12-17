# Parallel Dispatch

How `audit` fans the dimensions out, and the model tiers it applies.

## When

`agents` is the default of `audit`: dispatch without asking first. The agents are read-only, so there is
nothing to approve. Run the dimensions **sequentially** in the main conversation only when the mode is
`inline`: by `--inline`, by plain language, or by `execution_mode` in `.claude/m2.json`
(`context/references/execution-modes.md`). When the harness cannot start subagents, do the same and say
so in the report. The Phase 3 consolidation is identical either way.

## What runs as an agent vs a script

- **`reviewer` subagents** — one per review dimension (Architecture/API, Security,
  Frontend/admin, Testing/tooling, Performance/operations). Each gets a self-contained brief (module
  path + dimension scope + the path of the task brief, see `context/references/execution-modes.md`) per
  `review/references/parallel-review.md`, and returns its findings, which you save as `SKILL.md` Phase 2 shows. Launch them in a single batch so they run concurrently.
- **Scripted scanners** — the specialist `build-findings.sh` scripts run directly via Bash and can
  be backgrounded; they do not consume an agent slot.

## Model tiers

Pin each subagent's tier with the `Agent` tool's `model` parameter, on **every** dispatch — it
overrides the agent's frontmatter default (`reviewer` defaults to `sonnet`), and a dispatch with
no `model` silently runs on whatever the agent or session default happens to be. The tier table in
`context/references/execution-modes.md` decides; `dimensions.md` lists the result per row:

- **opus** — the Security and Architecture/API review dimensions: they weigh cross-cutting
  evidence (auth/ACL, DI wiring) and are never downgraded.
- **sonnet** — the Frontend/admin, Testing/tooling and Performance/operations review dimensions.
- **haiku** — the scripted scanners' wrapper turns.

The Phase 3 consolidation judgement runs in the main conversation on the session model. If the
harness cannot pin a subagent's model, dispatch on the session model and note it.

## Failure isolation

A dimension that errors (agent dies, scanner returns non-zero) must not abort the audit. Capture its
failure, exclude its (absent) document from consolidation but keep its name in `EXPECTED_DIMENSIONS`, and surface it in the report's coverage
table as **errored** — distinct from **skipped** (not applicable) and **clean** (ran, no findings).
