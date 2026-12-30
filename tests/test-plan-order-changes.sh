#!/usr/bin/env bash
# The plan's Task Dependency Graph follows the real task order: the template has a place to record a change, the
# rule asks for what and why, and each step that starts, closes or checks tasks leads to the rule.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
python3 -I - <<'PY'
import re, sys
bad = []
read = lambda f: open('skills/feature/' + f, encoding='utf-8').read()
def section(text, start, end):
    if start not in text:
        return ''
    return text.split(start, 1)[1].split(end, 1)[0]

heads = re.findall(r'^## (.+)$', read('templates/plan.md'), re.M)
want = ['Task Dependency Graph', 'Execution Order Changes', 'Current State']
if [h for h in heads if h in want] != want:
    bad.append(f'templates/plan.md: sections are {heads}, expected {want} in this order')

rule = read('references/plan-changes.md')
entry = section(rule, '```markdown', '```')
for field in ('Planned', 'Actual', 'What changed', 'Why', 'Effect'):
    if f'**{field}:**' not in entry:
        bad.append(f'plan-changes.md: the entry has no "{field}"')
for part in ('**Graph.**', '**`## Current State`.**', '**Task records.**', '## The order had already changed'):
    if part not in rule:
        bad.append(f'plan-changes.md: no "{part}"')

skill, ref = read('SKILL.md'), 'references/plan-changes.md'
for name, text in {
    'SKILL.md, start of a task': section(skill, '**The graph shows the real order.**', '####'),
    'SKILL.md, completion protocol': section(skill, '#### Per-task completion protocol', '####'),
    'phase5-task-types.md, Files': section(read('references/phase5-task-types.md'), '## Files', '\n## '),
    'phase6-test.md, reconcile': section(read('references/phase6-test.md'), '**Reconcile `## Current State`.**', '\n2. '),
    'templates/plan.md': section(read('templates/plan.md'), '## Execution Order Changes', '\n## '),
}.items():
    if ref not in text:
        bad.append(f'{name}: does not lead to {ref}')
if '## Execution Order Changes' not in read('references/final-report-format.md'):
    bad.append('final-report-format.md: the report does not list the order changes')
for b in bad: print('FAIL:', b)
sys.exit(bool(bad))
PY
rc=$?; [ "$rc" -eq 0 ] && echo "PASS: the plan graph follows the real task order"; exit "$rc"
