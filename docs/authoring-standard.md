# Authoring standard

For people changing this plugin. Three sets of rules, each enforced by a contract test.

## SKILL.md

The sections are enforced by `tests/test-doc-conventions.sh`.

Frontmatter writes the description as `description: >-`, so a colon in the text stays valid YAML.

Sections, in this order:

| Section | Required | Holds |
|---------|----------|-------|
| `## Core Rules` | yes | What always or never happens |
| `## Workflow` | yes | The phases. The first one resolves the project context |
| `## Inputs` | yes | Arguments, flags, defaults |
| `## Outputs` | yes | Files written and what is printed |
| `## Reference Files` | yes | Each file, and when to read it |
| `## Templates` | if it has any | |
| `## Scripts` | if it has any | |
| `## Acceptance Criteria` | yes | Checkable statements that are true when the run is done |
| `## Related Skills` | yes | What to use instead, and what comes next |

Sections only one skill needs go between Workflow and Inputs, or between Acceptance Criteria and
Related Skills.

Size limits. The description sits in the listing of every session, the body is paid for by every run:

| Limit | Characters | Test |
|-------|-----------:|------|
| One description | 300 | `tests/test-frontmatter-yaml.sh` |
| All skill descriptions together | 10,000 | `tests/test-frontmatter-yaml.sh` |
| One SKILL.md body | 16,000, warning above 15,000 | `tests/test-skill-body-budget.sh` |

Over the limit: move explanation to a file in `references/`. A gate, a safety rule or a "never" stays in the body.

Write for a model that reads only what it is told to read:

- **Shared rules.** A rule that many skills share lives in `skills/context/references/shared-rules.md`. A SKILL.md keeps
  the short form in Core Rules and the pointer. Enforced by `tests/test-shared-rules.sh`.
- **Scripts.** Show the exact command with its variables, say what it prints and what each exit code means. Otherwise the
  model prints the whole script first. No inline program of more than a line or two: make it a script.
- **References.** Name the one file a phase needs, at that phase, with the condition: "Read X before generating",
  "only when the gate blocked a file". Never "see `references/`".
- **Tool paths.** `{ctx.tools.<key>}` only with a key that the context has. Enforced by `tests/test-context-tool-keys.sh`.

Two exceptions: `context` does not resolve the context, it is the resolver. `feature` starts
with its resume check, because a resumed run already has a context.

## Flags, gates and reports

Enforced by `tests/test-skill-consistency.sh`. The rules themselves are in
`skills/context/references/`; a skill cites them and writes down only what is special about it.

| Topic | Rule | What a SKILL.md does |
|-------|------|----------------------|
| Flags | `cli-contract.md` | Cites it in Inputs and uses its spellings. Old spellings appear only on a line that says "deprecated" |
| Dry run | `cli-contract.md` | Lists `--dry-run` if the skill changes project files or runs commands against the project |
| Approval | `approval-gate.md` | Cites it, ends the phase heading with `(APPROVAL GATE)`, lists no reply words of its own |
| Report name | `artifact-layout.md` | Has a registry row and uses that name in Outputs |
| Run report | `run-report.md` | Cites it, if the skill is a generator |
| Severity | `severity.md` | Uses the five shared levels. Another grading, such as the Marketplace tier, is a tag |
| Finding | `finding-shape.md` | Points there to write a finding, to `findings-schema.md` only for an emitter. A new category or rule id needs a row in `fix-routing.md` and an entry in `context/rules/{skill}.json` |
| Subagents | `execution-modes.md` | Names the dimension and the `model` of each dispatch. The task brief step is only there |

## Shell scripts

Enforced by `tests/test-script-standard.sh` for `skills/*/scripts/*.sh` and `scripts/*.sh`.

```bash
#!/usr/bin/env bash
# name.sh — what it does, in one line.
#
# Usage: name.sh <module-path> [--flag]
#
# Inputs (env vars): …
# Exits: 0 ok; 1 findings or failure; 2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"
```

- **Options line:** `set -uo pipefail`. Use `set -euo pipefail` only where any failing command must
  end the script. Nothing else.
- **`--help`:** prints the header comment and exits 0, before any input is checked.
- **Exit codes:** 0 ok, 1 findings or failure, 2 usage or environment error. A higher code is
  allowed when a caller acts on it, and the header then says what it means.
- **Streams:** data on stdout, messages on stderr through `m2_info`, `m2_warn`, `m2_fail` and
  `m2_skip`. Python inside a script prints the same form: `FAIL: name: message`.
- **Names:** `TARGET_MODULE` is `Vendor_Module`, `TARGET_PATH` is its directory.
- **Required input:** `m2_require TARGET_PATH`, not `${TARGET_PATH:?}`, which exits 1.
- **Python:** always `python3 -I`. Without it Python imports from the current directory, so a
  `json.py` in the project being reviewed would run. Enforced by `tests/test-python-isolated.sh`.

Files that are sourced (`lib/*.sh`, `*-lib.sh`) set no shell options and take no `--help`.

## Versions

Enforced by `tests/test-version-single-source.sh`.

A skill's version is written once, in its SKILL.md frontmatter. The table in
`skill-versioning.md` is generated from it.

- Scripts call `m2_skill_version`. `SKILL_VERSION` may still be set from outside, for tests.
- Templates hold `{skill_versions}`. The skill fills it with the output of
  `context/scripts/skill-version.sh <skill>…`.
- Examples in documentation use `{version}`.
