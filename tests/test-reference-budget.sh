#!/usr/bin/env bash
# A run reads the references of its own dimension, document or phase, and no others.
# The lists come from the files that tell the model what to read, so the numbers are what it reads.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, os, re, sys
bad = []
def read(p):
    if os.path.isfile(p): return open(p, encoding='utf-8').read()
    bad.append(f'{p}: missing')
    return ''
def size(paths):
    total = 0
    for p in paths:
        if os.path.isfile(p): total += os.path.getsize(p)
        else: bad.append(f'{p}: listed, but not a file')
    return total
def section(text, name):
    m = re.search(rf'^## {re.escape(name)}.*?\n(.*?)(?=^## |\Z)', text, re.M | re.S)
    return m.group(1) if m else ''
def cells(line): return [c.strip() for c in re.split(r'(?<!\\)\|', line)[1:-1]]

# --- reviewer: what every dimension reads, plus its own files, under 20 KB
CAP = 20000
agent = read('agents/reviewer.md')
paths = lambda t: re.findall(r'\$\{CLAUDE_PLUGIN_ROOT\}/(skills/[^`\s]+)', t)
common = paths(section(agent, 'Authoritative references'))
scopes = dict(re.findall(r'^- \*\*(.+?):\*\*(.*?)(?=^- \*\*|\Z)', section(agent, 'Dimension scopes'), re.M | re.S))
if len(scopes) != 7: bad.append(f'agents/reviewer.md: {len(scopes)} dimensions, expected 7')
if len(common) < 3: bad.append('agents/reviewer.md: the common references are missing')
used, line = set(), []
for dim, text in scopes.items():
    own = paths(text)
    if not own: bad.append(f'reviewer {dim}: names no file to read')
    used |= set(own)
    total = size(common + own)
    line.append(f'{dim} {total}')
    if total >= CAP: bad.append(f'reviewer {dim}: reads {total} bytes of references, limit {CAP}')
checklists = set(glob.glob('skills/review/references/checklist-*.md'))
for p in checklists - used: bad.append(f'{p}: no reviewer dimension reads it')
index = read('skills/review/references/review-checklist.md')
for p in checklists:
    if f'`{os.path.basename(p)}`' not in index: bad.append(f'review-checklist.md does not list {os.path.basename(p)}')

# --- the finding shape and the full schema share no field row and no category list
R = 'skills/context/references/'
shape, schema = read(R + 'finding-shape.md'), read(R + 'findings-schema.md')
rows = lambda t: {cells(l)[0] for l in t.splitlines() if re.match(r'\| \w+ \| (Yes|No) ', l)}
callers = lambda t: set(re.findall(r'^### ([a-z0-9-]+)$', section(t, 'Per-Skill Category Vocabulary'), re.M))
for name in rows(shape) & rows(schema): bad.append(f'field "{name}" is described in both schema files')
for name in callers(shape) & callers(schema): bad.append(f'categories of "{name}" are in both schema files')
need = {'id', 'severity', 'category', 'title', 'evidence', 'recommendation', 'verification'}
if not need <= rows(shape): bad.append(f'finding-shape.md misses {sorted(need - rows(shape))}')
for skill in ('review', 'security', 'perf-audit', 'a11y-audit', 'marketplace'):
    if skill not in callers(shape): bad.append(f'finding-shape.md has no categories for {skill}, which dispatches the reviewer')

# --- docs: one file per document type, the recipes per surface
D = 'skills/docs/references/'
structure, listed = read(D + 'doc-structure.md'), set()
types = {}
for l in structure.splitlines():
    if l.startswith('| `'):
        c = cells(l)
        for t in re.findall(r'`([a-z][a-z-]*)`', c[0]): types[t] = ' '.join(c[1:])
wanted = set(re.findall(r'^   - `([a-z-]+)`\s+→', read(D + 'phase1-scope.md'), re.M))
if not wanted or set(types) != wanted: bad.append(f'doc-structure.md rows differ from phase1-scope.md: {sorted(set(types) ^ wanted)}')
for t, text in types.items():
    files = [D + f for f in re.findall(r'`((?:doc)-[a-z-]+\.md)`', text)]
    listed |= set(files)
    total = os.path.getsize(D + 'doc-structure.md') + size(files)
    cap = 11000 if 'doc-api-artifacts.md' in text else 7000
    if total > cap: bad.append(f'docs {t}: reads {total} bytes of structure rules, limit {cap}')
for p in set(glob.glob(D + 'doc-*.md')) - listed - {D + 'doc-structure.md'}: bad.append(f'{p}: no document type reads it')
surface = read(D + 'surface-extraction.md')
for p in glob.glob(D + 'surface-*.md'):
    if not p.endswith('extraction.md') and f'`{os.path.basename(p)}`' not in surface: bad.append(f'{p}: surface-extraction.md does not list it')
if len(surface) > 4000: bad.append(f'surface-extraction.md is {len(surface)} characters, it should only point to the recipes')

# --- feature: each phase names its files, and reads only a part of them
F = 'skills/feature/references/'
everything, phases = sum(map(os.path.getsize, glob.glob(F + '*.md'))), {}
for f in ('phase1-4-design.md', 'phase5-task-types.md', 'phase6-test.md', 'phase7-docs-report.md'):
    for l in section(read(F + f), 'Files').splitlines():
        m = re.match(r'\| (\d[AB]?) \|', l)
        if not m: continue
        c = cells(l)
        own = ['skills/feature/' + p for p in re.findall(r'`(references/[a-z0-9-]+\.md)`', c[1])]
        size(['skills/feature/' + p for p in re.findall(r'`(references/[a-z0-9-]+\.md)`', c[2])])
        phases[m.group(1)] = os.path.getsize(F + f) + size(own)
if set(phases) != {'1', '2', '3', '4', '5', '6A', '6B', '7A', '7B'}: bad.append(f'feature: phases with a Files row: {sorted(phases)}')
for phase, total in phases.items():
    if total > 28000: bad.append(f'feature phase {phase}: reads {total} bytes, limit 28000')
    if total > everything / 4: bad.append(f'feature phase {phase}: reads more than a quarter of all references')

for b in bad: print('FAIL:', b)
if bad: sys.exit(1)
print('reviewer: ' + ', '.join(line))
print('feature: ' + ', '.join(f'{k} {v}' for k, v in sorted(phases.items())))
print('PASS: references are read per dimension, document and phase')
PY
