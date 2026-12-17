# Feature-Implement Modes

`feature` has four modes. The mode is chosen during Phase 1 from the
user's request, with `feature` as the default.

## Mode Selection Algorithm

1. Look for explicit mode flag: `--mode=hotfix`, `--mode=extend`, `--mode=spike`.
2. Else scan user request for keywords (table below).
3. Else default to `feature`.

| User says | Mode |
|-----------|------|
| "hotfix" / "quick fix" / "small change" / "one-liner" / "tiny", **and** the change touches ≤ 3 files in ≤ 1 module | hotfix |
| "add a plugin to X" / "add an observer to X": one surface on an existing module, no new module | extend |
| "spike" / "prototype" / "proof of concept" / "experiment" | spike |
| (anything else) | feature |

State the chosen mode at the start of Phase 1 explicitly:

> Mode: `hotfix`. Skipping Phases 3-4 — small change scope.

| Mode | What it leaves out | Read after choosing it |
|------|--------------------|------------------------|
| `feature` | nothing | nothing more; see below |
| `hotfix` | Phases 3-4; reduced blueprint, smoke, docs and report | `references/mode-hotfix.md` |
| `extend` | Phase 3; minimal Phase 4, reduced smoke | `references/mode-extend.md` |
| `spike` | Phases 3, 4, 6, 7, the review gates, coverage targets and deploy | `references/mode-spike.md` |

## Mode: `feature` (default)

The full 7-phase pipeline as described in `SKILL.md`. Choose when the user describes
**new functionality** — a new module, a new surface, a meaningful behaviour change.

All gates apply (Phase 2 blueprint approval, Phase 4 plan approval).

**Smoke scope (Phase 6B):** full battery — every applicable suite from S1 to S9.

**Documentation scope (Phase 7A):** full set — per-module docs via `docs`,
`spec.md`, developer + user HTML guides with screenshots, API payload examples when a REST/GraphQL
surface exists, plus applicable artifacts. See `documentation-guide.md`.

## Dry run

`--dry-run` works in every mode. It writes only the feature folder, and shows what it wrote.

| Mode | Last phase | Files saved |
|------|------------|-------------|
| `feature` | 4, after the plan is shown | `blueprint.md`, `plan.md`, task records |
| `extend` | 4, after the task list is shown | `blueprint.md`, `plan.md` |
| `hotfix`, `spike` | 2, after the blueprint is shown | `blueprint.md` |

- At each gate, print the block without the question and go on. Blocking open questions are listed,
  not asked.
- Title the summary `Dry run` and keep `Status: Awaiting Approval` in each file. No approval was
  given, so `resume .docs/{FeatureName}` asks for it. A `hotfix` or `spike` has no plan to resume:
  run it again without the flag.
- With `resume`, print the unfinished tasks and stop.
