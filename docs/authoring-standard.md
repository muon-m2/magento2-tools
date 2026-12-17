# Authoring standard

For people changing this plugin. Three sets of rules, each enforced by a contract test.

## SKILL.md

Enforced by `tests/test-doc-conventions.sh`.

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
| Subagents | `execution-modes.md` | Names the dimension and the `model` of each dispatch |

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
