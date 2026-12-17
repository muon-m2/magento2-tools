# CLI contract

One spelling and one meaning for every flag that more than one skill takes.

**Status (3.0.0 phase 1):** this is the target. Skills adopt it in the 3.0.0 rollout. Until a
skill's own Inputs section lists a flag, that skill does not support it: say so, do not guess.

## Shared flags

| Flag | Meaning | Replaces |
|------|---------|----------|
| `--module=Vendor_Module` | Target module. A bare `Vendor_Module` argument means the same and is not deprecated | — |
| `--scope=module\|site\|vendor\|diff` | What to look at. A skill lists the values it supports | — |
| `--diff[=<ref>]` | Short for `--scope=diff`, against `<ref>` or the default base | `--diff <ref>` |
| `--format=markdown\|json\|sarif` | What to print. Saved files do not change | — |
| `--yes` | Pre-approve this run's gates, within the limits below | `--auto` (deploy), `--yes-auto` (remediate), `--auto-fix` (upgrade) |
| `--dry-run` | Show the file list and the diffs or commands. Write nothing, run nothing | `--scan-only` (upgrade) |
| `--quick` | The skill's reduced pass. The report names what was left out | the bare word `quick` (review) |
| `--verbose` | Print detail that otherwise goes only to the log file | — |
| `--agents`, `--inline` | Execution mode, see `execution-modes.md` | — |
| `--docs-root=<path>` | Output root, see `artifact-layout.md` | — |

A flag that only one skill takes stays in that skill's Inputs section.

## Rules

- **Unknown flag:** stop and name it. Never ignore it, and never read it as free text.
- **Unsupported value:** stop and list the values the skill accepts.
- **Old spelling:** accepted for all of 3.x. Print one line,
  `WARN: --yes-auto is deprecated, use --yes`, and continue.
- **Both spellings with different values:** stop and ask which one is meant.

## Approval and `--yes`

`--yes` never approves:

- a deploy to production, which keeps its interactive confirmation;
- the push and tag in `release`, which need the typed word `release`;
- a finding marked `gate: manual`;
- deleting or overwriting data.

A gate passed by `--yes` is recorded as `auto` in the run manifest, not as `approved`.

## Dry run

Every skill that writes files or runs commands against the project takes `--dry-run`. It does
all the reading and planning of a real run, so it also finds the errors a real run would stop on.

## Project overrides

House rules belong in the project, in version control:

| Path | Holds |
|------|-------|
| `.claude/m2.json` | Settings, see `docs/configuration.md`. Works today |
| `.claude/m2/rules.md` | House rules in prose, read by generators and by review |
| `.claude/m2/templates/{skill}/` | Replacement templates, same file name as the plugin's |
| `.claude/m2/waivers.yml` | Waivers, when the output root is not in version control |

Order when they disagree: command-line flag, environment variable, `.claude/m2.json`,
`CLAUDE.md` hint, detected value. Only `m2.json` is read today; the `m2/` folder arrives with the
rollout.
