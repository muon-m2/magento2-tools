---
name: triage
version: 1.0.0
description: >-
  Turn a Magento 2 audit, review, security or performance report into an ordered fix plan that
  names the skill for each finding. Use to plan fixes, triage a report, or ask who should fix
  what. Read-only. To carry out the plan use remediate; one bug: fix; fresh findings: audit or
  review.
---

# Magento 2 Findings Triage

`audit` and its sibling findings skills answer *what is wrong*. This skill answers
**what to do about it, in what order, and who does it** — and it answers with a document
a human can approve rather than a conversation that has to be re-held every run.

It is the read-only half of the remediation cycle:

```
audit / review / security / perf-audit  ──►  triage  ──►  remediate  ──►  audit --compare
        (what is wrong)                     (the plan)    (the work)      (what closed)
```

## Core Rules

- **Read-only.** Never edits a module, never writes to `vendor/`, never runs a fix. The only
  thing it writes is its own plan and run manifest under the output root.
- **JSON is the contract; Markdown is never parsed.** The Markdown report is for humans. Every
  decision is made from the JSON findings document (`context/references/findings-schema.md`).
- **Never guess an owner.** `build-plan.sh` resolves it with `context/scripts/route-finding.sh`. A finding with no matching
  row is reported in `unrouted[]` — it is never quietly defaulted to `fix`.
- **A waived finding is reported, never dropped.** It lands in `waived[]` with its verdict,
  reason and author, and is never counted as closed. An **expired** waiver resurfaces the
  finding instead of continuing to suppress it.
- **Only `confidence: confirmed` is schedulable.** A `candidate` or `needs-triage` finding is
  evidence to re-check, not work to book, so it is held in `verify_first[]`.
- **Nothing is silently discarded.** A finding filtered out by `--min-severity` or an owner filter
  is recorded in `skipped[]` with the reason.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `vendor`, `docs_root`, and `theme.breeze`
(the Breeze predicate changes who owns a frontend finding).

Phases 1–6 describe what one script does. Run it once, in Phase 7, with the values that these phases settle.

### Phase 1 — Ingest

Resolve the input document:

| `--from` value | Behaviour |
|---|---|
| *omitted* | The newest audit of the module in `{output_root}/audits/`. `build-plan.sh` finds it. |
| a findings `.json` | That document. |
| a directory | The newest `*.json` of each skill in it, merged (per-dimension reports from one run). Superseded runs, closures and plans are left out. A `*.sarif` is read only when it has no `.json` sibling — the JSON is strictly richer. |
| a `.sarif` log | Its results, including SARIF produced by CI or a third-party scanner. |

Validate `schemaVersion`: a **major** mismatch is a hard error (exit 4) — the field semantics
are not ours to guess; a **minor** one warns, is recorded in `scanner_errors[]`, and the run
continues.

**Markdown is never an input** — it is the human view; JSON is the contract.

**SARIF is a degraded input.** It carries no `confidence`, `recommendation` or `verification`, so every finding from one is
`needs-triage` and held in `verify_first[]`: it can be routed and reported, but **never** enter a batch or drive an
automated patch. Findings of a third-party SARIF do not match a waiver that was written against a JSON report.

### Phase 2 — Fingerprint

Each finding's `fingerprint` identifies it; a pre-1.1 document gets one on the fly. Findings sharing a fingerprint across input
documents collapse into one entry that keeps the **highest** severity and records every
producer that raised it.

### Phase 3 — Waivers

Load `{output_root}/findings/waivers.yml` and apply it. When that file does not exist, load
`.claude/m2/waivers.yml` from the project root, if present. `--waivers=<path>` replaces both. The plan
names the file that was used.

| Waiver state | Result |
|---|---|
| active | `waived[]`, with verdict / reason / author. Never counted closed. |
| expired | `verify_first[]`, noted `waiver expired <date>`. |
| matches no current finding | reported in `stale_waivers[]` so dead entries get pruned. |

If the waivers file is gitignored or untracked, the run warns that the suppressions are local
only and will reset — commit the file or move it to `.claude/m2/waivers.yml`.

### Phase 4 — Confidence filter

`confirmed` → routable. Anything else → `verify_first[]` with the reason.

### Phase 5 — Route

One route per finding, from producer, category, subcategory, severity, evidence file and the Breeze theme. No match →
`unrouted[]`.

### Phase 6 — Batch

Group routable findings by owner **and gate**, order the groups per
`references/plan-format.md`, and sort within a group by severity descending.
`--include` / `--exclude` filter batches without changing their relative order.

### Phase 7 — Emit and present

```bash
TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> INPUT_JSON=<--from value, or leave it out> DOCS_ROOT=<output_root> \
M2_RUN_ID=<run id> bash ${CLAUDE_SKILL_DIR}/scripts/build-plan.sh > /dev/null
```

Add the variables of the other flags (see Inputs). It saves the plan as JSON and SARIF and prints the path on stderr. Then
present the plan for approval: batch order, owner and
gate per batch, the counts in each bucket, and the `gate: manual` items called out as human
actions (a burned credential needs rotation, not just a patch). Approval is what turns a
plan into work — this skill stops here.

## Inputs

```
/triage [--module=<Vendor>_<Module>] [--from=<path>] [--waivers=<path>] [--min-severity=<min>]
        [--include=<owner,…>] [--exclude=<owner,…>] [--docs-root=<path>] [--parent=<run id>]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.
Deprecated: `--severity=<min>`, use `--min-severity=<min>`. Start the reply with `WARN: … is deprecated, use …`.

Flags map onto `scripts/build-plan.sh` env vars:

| Flag | Env var |
|---|---|
| `--from=` | `INPUT_JSON` |
| `--waivers=` | `WAIVERS_FILE` |
| `--min-severity=` | `MIN_SEVERITY` |
| `--include=` | `INCLUDE_OWNERS` |
| `--exclude=` | `EXCLUDE_OWNERS` |
| `--docs-root=` | `DOCS_ROOT` |
| `--module=` | `TARGET_MODULE` + `TARGET_PATH` |

## Outputs

`{output_root}/remediation/{Vendor}_{Module}-plan-{YYYY-MM-DD}.{json,sarif}` with
`outputKind=remediation`, plus a Markdown plan under the base name that `build-plan.sh` prints — the approval
artifact. Shape and buckets: `references/plan-format.md`.

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/plan-format.md` — Phase 7, before you write the Markdown plan: buckets and batch order.
- `context/references/fix-routing.md` — only to explain why a finding has its owner.

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/build-plan.sh` — ingest, waive, filter, route, batch, save. Calls `inject-plan-sections.sh`.

## Acceptance Criteria

- Produces `{Vendor}_{Module}-plan-{date}.json` with `outputKind=remediation`, per-finding
  `owner` / `gate` / `batch` / `routing_rationale` / `status` / `source_finding`, and the
  top-level `batches[]`, `waived[]`, `verify_first[]`, `unrouted[]`, `stale_waivers[]`.
- Every ingested finding appears in exactly one bucket; none is dropped.
- `lint` is always the last batch, and `upgrade` (when present) the first.
- No file outside `{output_root}/remediation/` is created or modified, except the run manifest in `{output_root}/runs/`.

## Related Skills

- `audit` — produces the consolidated findings document this skill triages.
  *audit finds; triage decides who fixes.*
- `remediate` — executes the plan batch by batch and reports what closed.
- `review` / `security` / `perf-audit` / `lint` / `a11y-audit` /
  `marketplace` / `breeze-compat` — the individual dimensions; run one directly when
  only that dimension is wanted.
