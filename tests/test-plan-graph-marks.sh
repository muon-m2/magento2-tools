#!/usr/bin/env bash
# The plan's Task Dependency Graph shows finished tasks: every task node carries its ID in a label that can take
# the check mark, the label edit keeps the graph intact, and each place that ticks a checkbox names the mark and the
# model that did the task.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
python3 -I - <<'PY'
import re, sys
bad = []
plan = open('skills/feature/templates/plan.md', encoding='utf-8').read()
graph = plan.split('## Task Dependency Graph', 1)[1].split('```mermaid', 1)[1].split('```', 1)[0]
tasks = re.findall(r'^- \[ \] ([A-Z]\d+):', plan.split('## Current State', 1)[1], re.M)
shape = lambda g: re.sub(r'✅ ', '', g)
found = 0
for t in tasks:
    labels = re.findall(r'\b%s([\[{(]+"?)%s: ' % (t, t), graph)
    if len(labels) > 1:
        bad.append(f'plan.md: {t} has {len(labels)} labels, the mark would need several edits')
    if labels:
        found += 1
        marked = re.sub(r'\b%s([\[{(]+"?)%s: ' % (t, t), r'%s\1✅ %s: ' % (t, t), graph)
        if marked.count('✅') != 1 or shape(marked) != graph:
            bad.append(f'plan.md: marking {t} changes more than its label')
if found < 5:
    bad.append(f'plan.md: only {found} task nodes found in the graph')
if '✅' in graph:
    bad.append('plan.md: the template graph starts with a finished task')
for f, near in {
    'SKILL.md': '#### Per-task completion protocol',
    'templates/plan.md': '## Task Dependency Graph',
    'references/task-breakdown-guide.md': '**Marking a finished task.**',
    'references/phase6-test.md': '**Reconcile `## Current State`.**',
    'references/phase7-docs-report.md': 'mark all remaining checkboxes',
    'references/feature-folder-structure.md': 'After each task completes',
    'references/per-task-commits.md': '## Plan.md Synchronization',
}.items():
    text = open('skills/feature/' + f, encoding='utf-8').read()
    if near not in text or '✅' not in text.split(near, 1)[1][:1900]:
        bad.append(f'{f}: "{near}" does not name the graph mark')
for f, near in {
    'SKILL.md': '#### Per-task completion protocol',
    'templates/plan.md': '## Current State',
    'references/task-breakdown-guide.md': '(Mark each task [x]',
    'references/phase6-test.md': '**Reconcile `## Current State`.**',
    'references/phase7-docs-report.md': 'mark all remaining checkboxes',
    'references/feature-folder-structure.md': 'A **Current State** section',
}.items():
    text = open('skills/feature/' + f, encoding='utf-8').read()
    if near not in text or '— {model}' not in text.split(near, 1)[1][:1100]:
        bad.append(f'{f}: "{near}" does not name the model of a finished task')
if '(abc1234) — {model}' not in open('skills/feature/references/per-task-commits.md', encoding='utf-8').read():
    bad.append('per-task-commits.md: the example has no model after the commit')
if '`model unknown`' not in open('skills/feature/SKILL.md', encoding='utf-8').read():
    bad.append('SKILL.md: does not say what to write when the model is not known')
for b in bad: print('FAIL:', b)
sys.exit(bool(bad))
PY
rc=$?; [ "$rc" -eq 0 ] && echo "PASS: finished tasks are marked in the plan graph and name their model"; exit "$rc"
