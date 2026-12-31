#!/usr/bin/env bash
# Task codes of a feature plan come from one closed table: every generator and audit skill has a code, the templates
# pass the check, and the check refuses invented codes, codes with another meaning and incomplete records.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }
CHECK="$PWD/skills/feature/scripts/check-task-codes.sh"
F=skills/feature
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

# expect <exit code> <text in the output> <folder> <what>
expect() {
    local out rc
    out="$(bash "$CHECK" "$3" 2>&1)"; rc=$?
    [ "$rc" -eq "$1" ] || fail "$4: exit $rc, expected $1: $out"
    grep -qF -- "$2" <<< "$out" || fail "$4: no \"$2\" in: $out"
}
fresh() { rm -rf "$WORK/f"; mkdir "$WORK/f"; cp "$F/templates/plan.md" "$WORK/f/plan.md"; cp "$F/templates/task-record.md" "$WORK/f/tasks.md"; }
edit() { python3 -I -c '
import sys
path, old, new = sys.argv[1:]
text = open(path, encoding="utf-8").read()
assert old in text, old
open(path, "w", encoding="utf-8").write(text.replace(old, new, 1))' "$@" || fail "fixture: $2"; }

# R3 is in the plan template, its record is not in the record template
fresh; expect 1 'R3: no task record' "$WORK/f" 'missing record'
OUT="$(bash "$CHECK" "$WORK/f" 2>&1)"
[ "$(grep -c . <<< "$OUT")" -eq 1 ] || fail "the templates have other problems: $OUT"
good() { fresh; edit "$WORK/f/plan.md" '- [ ] R3: Review `{Vendor}_{ExistingModule}`' ''; }
good; expect 0 'PASS: 19 tasks' "$WORK/f" 'templates'

good; edit "$WORK/f/plan.md" '- [ ] P1:' $'- [ ] J1: Odd work\n- [ ] P1:'
expect 1 'J1: unknown prefix "J"' "$WORK/f" 'invented prefix'
good; edit "$WORK/f/plan.md" '- [ ] P1:' $'- [ ] no code\n- [ ] P1:'
expect 1 'task without an ID' "$WORK/f" 'no ID'
good; edit "$WORK/f/plan.md" '- [ ] P1:' $'- [x] M1: again\n- [ ] P1:'
expect 1 'M1: twice' "$WORK/f" 'double ID'
good; edit "$WORK/f/plan.md" '| `X` | Modify Module | A change to an existing module |' ''
expect 1 'does not explain X' "$WORK/f" 'legend gap'
good; edit "$WORK/f/plan.md" '| `X` | Modify Module |' '| `X` | Extra |'
expect 1 'calls X "Extra"' "$WORK/f" 'legend with another meaning'
good; edit "$WORK/f/plan.md" '## Task Codes' '## Codes'
expect 1 'no "## Task Codes"' "$WORK/f" 'no legend'

# a guide typed as GraphQL, by its Type or by its skill; an empty field must not take the next line as its value
good; edit "$WORK/f/tasks.md" 'Type: Modify Module' 'Type: Documentation'
expect 1 'X1: Type is "Documentation"' "$WORK/f" 'type of another code'
good; edit "$WORK/f/tasks.md" 'Skill: manual' 'Skill: `docs`'
expect 1 'X1: the work of `docs` has the prefix H, not X' "$WORK/f" 'skill of another code'
good; edit "$WORK/f/tasks.md" 'Type: Modify Module' 'Type:'
expect 1 'X1: no "Type:"' "$WORK/f" 'empty Type'
good; edit "$WORK/f/tasks.md" $'Skill: manual\n' ''
expect 1 'X1: no "Skill:"' "$WORK/f" 'no Skill'

# records in a folder
good; rm "$WORK/f/tasks.md"; mkdir "$WORK/f/tasks"
cat > "$WORK/f/plan.md" <<'MD'
## Task Codes

| Code | Type | Meaning |
|---|---|---|
| `H` | Documentation | Guides |

## Current State

- [x] **H1**: Merchant guide
- [ ] S1: Smoke
MD
printf '# H1: Merchant guide\n\nType: Documentation\nSkill: manual\n' > "$WORK/f/tasks/001-H1-merchant-guide.md"
printf '# G1: Old\n\nDropped: see CH1 in plan.md\n' > "$WORK/f/tasks/001-G1-old.md"
expect 1 'does not explain S' "$WORK/f" 'folder: legend gap'
edit "$WORK/f/plan.md" '| `H` |' $'| `S` | Smoke | Suites |\n| `H` |'
expect 0 'PASS: 2 tasks' "$WORK/f" 'folder of records, a dropped one, a suite without a record'
mv "$WORK/f/tasks/001-H1-merchant-guide.md" "$WORK/f/tasks/001-H2-merchant-guide.md"
expect 1 'the heading says H1' "$WORK/f" 'name and heading differ'
expect 2 'no readable plan.md' "$WORK/none" 'no folder'

# every skill that a plan can delegate to has a code; the others are named here with the reason
python3 -I - <<'PY' || FAIL=1
import glob, os, re, sys
bad = []
guide = open('skills/feature/references/task-breakdown-guide.md', encoding='utf-8').read()
table = re.findall(r'^\| `([A-Z])` \|(.*)\|$', guide.split('## Task ID Format', 1)[1].split('\n### ', 1)[0], re.M)
codes = [c for c, _ in table]
if len(codes) != len(set(codes)): bad.append(f'a prefix has two rows: {codes}')
listed = {s for _, row in table for s in re.findall(r'`([a-z0-9-]+)`', row.rsplit('|', 1)[1])}
skills = {os.path.basename(os.path.dirname(p)) for p in glob.glob('skills/*/SKILL.md')}
# context: resolver; scaffold: dispatcher; debug, triage, remediate: work on reports, not planned as feature tasks
none = {'context', 'scaffold', 'debug', 'triage', 'remediate'}
for s in sorted(skills - listed - none): bad.append(f'{s}: no task code in task-breakdown-guide.md')
for s in sorted(listed - skills - {'manual'}): bad.append(f'{s}: in the table, but not a skill')
phase5 = open('skills/feature/references/phase5-task-types.md', encoding='utf-8').read()
heads = ' '.join(re.findall(r'^## .*tasks? \((.*)\)$', phase5, re.M))
for c in set(codes) - {'S', 'P'}:      # Phases 6 and 7
    if f'{c}*' not in heads: bad.append(f'phase5-task-types.md: no section for {c}*')
# the numbers of smoke findings and of order changes must not look like a task
for p in glob.glob('skills/feature/**/*.md', recursive=True):
    text = open(p, encoding='utf-8').read()
    clash = re.findall(r'^\| (?:F\d) \|.*|^ *### C\d .*|see C\d in plan\.md|`F\{N\}`', text, re.M)
    if clash: bad.append(f'{p}: an ID that is also a task code: {clash[0][:60]}')
for f, need in {'SKILL.md': 'check-task-codes.sh', 'references/phase1-4-design.md': 'scripts/check-task-codes.sh',
                'references/plan-changes.md': 'scripts/check-task-codes.sh'}.items():
    if need not in open('skills/feature/' + f, encoding='utf-8').read(): bad.append(f'{f}: does not run {need}')
for b in bad: print('FAIL:', b)
sys.exit(bool(bad))
PY

[ "$FAIL" -eq 0 ] && echo "PASS: task codes come from one closed, checked list"
exit "$FAIL"
