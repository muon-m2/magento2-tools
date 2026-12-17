# CLI contract

One spelling and one meaning for every flag that more than one skill takes.

A skill supports a shared flag only when its own Inputs section lists it. When a user passes one that
is not listed, say so, do not guess.

## Shared flags

| Flag | Meaning | Deprecated spelling |
|------|---------|---------------------|
| `--module=Vendor_Module` | Target module. Comma-separated where a skill takes several. A bare `Vendor_Module` argument means the same and is not deprecated | — |
| `--scope=module\|site\|vendor\|theme` | What to look at. A skill lists the values it supports | — |
| `--diff[=<ref>]` | Only what changed since `<ref>`, or since the default base | `--diff <ref>` |
| `--format=markdown\|json\|sarif` | What to print. Saved files do not change. `review` also takes `html` | — |
| `--yes` | Pre-approve this run's gates, within the limits below | `--auto` (deploy), `--yes-auto` (remediate), `--auto-fix` (upgrade) |
| `--dry-run` | Plan everything, change nothing, see below | `--validate-only` (deploy), `--scan-only` (upgrade) |
| `--quick` | The skill's reduced pass. The report names what was left out | the bare word `quick` (review, module-create) |
| `--min-severity=<level>` | Leave out findings below this level | `--severity` (triage) |
| `--verbose` | Print detail that otherwise goes only to the log file | — |
| `--agents`, `--inline` | Execution mode, see `execution-modes.md` | — |
| `--docs-root=<path>` | Output root, see `artifact-layout.md` | — |
| `--parent=<run id>` | Passed by a calling skill, not by a user: the run that this one belongs to, see `run-manifest.md`. It carries no approval | — |

A flag that only one skill takes stays in that skill's Inputs section. `--mode=` picks a skill's
variant, so its values differ by skill and each skill lists them.

## Rules

- **Unknown flag:** stop and name it. Never ignore it, and never read it as free text.
- **Unsupported value:** stop and list the values the skill accepts.
- **Old spelling:** accepted for all of 3.x. Print one line,
  `WARN: --yes-auto is deprecated, use --yes`, and continue.
- **Both spellings with different values:** stop and ask which one is meant.

## Approval and `--yes`

`--yes` never approves:

- a deploy to production, unless `--i-know-what-im-doing` is given as well;
- the push in `release`, which needs the typed word `release`;
- a finding marked `gate: manual`, or a `remediate` batch whose gate is `batch`;
- an upgrade change outside the known-safe Rector rules;
- deleting or overwriting data.

A gate passed by `--yes` is recorded as `auto` in the run manifest, not as `approved`.

## Dry run

Every skill that writes project files or runs commands against the project takes `--dry-run`.

- It does all the reading, checks and planning of a real run, so it finds the same errors.
- It changes no project file and runs no command that changes state. It asks for no approval.
- It prints each file it would create or change, and each command. It shows the diff of a changed
  file, unless the code is only written after the plan is approved, as in `feature` and `fix`.
- It may save its own report under the output root, titled `Dry run`.
- It passes `--dry-run` to every skill it calls, and does not call one that does not support it.
  Read-only skills may be called.

## Project overrides

House rules belong in the project, in version control:

| Path | Holds | Read by |
|------|-------|---------|
| `.claude/m2.json` | Settings, see `docs/configuration.md` | `context` |
| `.claude/m2/rules.md` | House rules in prose | generators and `review` |
| `.claude/m2/templates/{skill}/` | Replacement templates, same file name as the plugin's | generators |
| `.claude/m2/themes/` | Facts of the storefront theme: stack, build command, conventions. Format: `theme-detection.md`, "Theme presets" | `theme-preset.sh` |
| `.claude/m2/doctor-baseline.json` | Known setup problems, written by `doctor.sh --baseline` | `doctor.sh --check` |
| `.claude/m2/waivers.yml` | Waivers, when the output root is not in version control | `triage`, `audit --compare` |

- Order when they disagree: command-line flag, environment variable, `.claude/m2.json`,
  `.claude/m2/rules.md`, `CLAUDE.md` hint, detected value.
- An override changes what is generated or checked. It never opens an approval gate, skips a
  security check or allows a write outside the target.
- The report names each override that was used.
