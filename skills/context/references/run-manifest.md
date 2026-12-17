# Run manifest

One JSON file per skill run: what ran, what was skipped and why, what was approved, what was
written. Location: `{output_root}/runs/{run id}.json`. Always write it with
`context/scripts/run-manifest.sh` (`--help` lists the commands), never by hand.

**Status (3.0.0 phase 1):** the schema and the helper exist. A skill writes a manifest only when
its own SKILL.md says so.

## Use

```bash
RUN="$(DOCS_ROOT={output_root} bash {scripts}/run-manifest.sh start fix --with=context --target=Acme_Checkout)"
DOCS_ROOT={output_root} bash {scripts}/run-manifest.sh phase "$RUN" 3 started --name="Root cause"
DOCS_ROOT={output_root} bash {scripts}/run-manifest.sh approval "$RUN" rca approved
DOCS_ROOT={output_root} bash {scripts}/run-manifest.sh finish "$RUN" completed
```

Shell variables do not survive between Bash calls, so keep the printed run id in the conversation
and pass it, and `DOCS_ROOT`, on every call.

## Fields

| Field | Meaning |
|-------|---------|
| `schemaVersion` | `1.0`. New fields are a minor bump, a changed meaning is a major one |
| `runId` | `{UTC start}-{skill}-{6 hex}`, e.g. `20261216T181500Z-fix-a1b2c3`. Also the file name |
| `parentRunId` | Run id of the orchestrator that started this run, else `null` |
| `skill` | The skill that owns the run |
| `skillVersions` | `skill@version` for the owner, then each `--with` skill |
| `pluginVersion` | From `.claude-plugin/plugin.json` |
| `target` | Module, path or scope, as given. Else `null` |
| `executionMode` | `inline` or `agents` |
| `startedAt` | UTC, `YYYY-MM-DDTHH:MM:SSZ`, as are all times |
| `endedAt` | `null` while running |
| `durationSeconds` | `null` while running. Includes time spent waiting for approval |
| `outcome` | `running`, `completed`, `partial`, `failed` or `aborted` |
| `outcomeReason` | Required for `partial`, `failed` and `aborted` |
| `phases` | `{id, name, status, startedAt, endedAt, reason}`. Status is `started`, `completed`, `skipped` or `failed`; the last two need a reason |
| `approvals` | `{gate, decision, at}`. Decision is `approved`, `rejected` or `auto` (a flag pre-approved it) |
| `subagents` | `{type, model, purpose, at}`, one per dispatch |
| `artifacts` | `{path, kind}`, each path once |
| `skipped` | `{check, reason}` for checks that did not run |

## Rules

- A check that could not run goes in `skipped`. Never leave it out and never report it as clean.
- `running` in an old file means the run was interrupted. Do not read it as success.
- Record facts about the run, not content: no prompts, code, log lines, credentials or customer data.
- Parallel subagents may append to one manifest; the helper locks it.
