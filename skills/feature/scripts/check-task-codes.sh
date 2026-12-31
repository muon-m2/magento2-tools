#!/usr/bin/env bash
# check-task-codes.sh — check that a feature plan uses only the task codes of the closed list, and explains them.
#
# Usage: check-task-codes.sh <feature-folder>
#
# <feature-folder> holds plan.md and the task records (tasks.md or tasks/*.md), e.g. .docs/OrderExport.
# The allowed prefixes, their Type and their skills are read from the table in
# references/task-breakdown-guide.md §"Task ID Format".
#
# Checks:
#   - every line of "## Current State" has an ID with a known prefix, and no ID twice
#   - "## Task Codes" explains every prefix in use, with the Type of the table
#   - every task has one record (smoke suites may get theirs in Phase 6B)
#   - every record has "Type:", equal to the Type of its prefix, and "Skill:", which names no skill that
#     belongs to another prefix
#   - a file in tasks/ carries the same ID in its name and in its heading
# A record that starts with "Dropped:" is not checked.
#
# Prints one FAIL line per problem on stderr, or one PASS line on stdout.
# Exits: 0 ok; 1 problems found; 2 usage or environment error, or no readable plan.md.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

[ "$#" -eq 1 ] || m2_usage_error "usage: check-task-codes.sh <feature-folder>"
[ -r "$1/plan.md" ] || m2_usage_error "no readable plan.md in $1"
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found"

python3 -I - "$1" "${SCRIPT_DIR}/../references/task-breakdown-guide.md" <<'PY'
import glob, os, re, sys

folder, guide = sys.argv[1:3]
problems = []
def bad(message): problems.append(message)
def read(path):
    with open(path, encoding='utf-8') as handle:
        return re.sub(r'<!--.*?-->', '', handle.read(), flags=re.S)
def section(text, title):
    match = re.search(rf'^## {re.escape(title)}[ \t]*\n(.*?)(?=^## |\Z)', text, re.M | re.S)
    return match.group(1) if match else None
def rows(text):
    for line in text.splitlines():
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if line.lstrip().startswith('|') and len(cells) > 1 and re.fullmatch(r'`?[A-Z]+`?', cells[0]):
            yield cells[0].strip('`'), cells[1:]

try:
    table = {code: cells for code, cells in rows(section(read(guide), 'Task ID Format') or '')}
    plan = read(os.path.join(folder, 'plan.md'))
except (OSError, UnicodeDecodeError) as error:
    print(f'FAIL: check-task-codes: {error}', file=sys.stderr)
    sys.exit(2)
types = {code: cells[0] for code, cells in table.items()}
skills = {code: set(re.findall(r'`([a-z0-9-]+)`', cells[-1])) - {'manual'} for code, cells in table.items()}
if len(types) < 10:
    print('FAIL: check-task-codes: the table of prefixes was not found in task-breakdown-guide.md', file=sys.stderr)
    sys.exit(2)

ID = r'([A-Z]+)(\d+)'

# --- the checklist
ids = []
state = section(plan, 'Current State')
if state is None:
    bad('plan.md: no "## Current State"')
for line in re.findall(r'^- \[[ xX]\] *(.*)$', state or '', re.M):
    match = re.match(rf'[*`]*{ID}\b', line)
    if not match:
        bad(f'plan.md: task without an ID: "{line[:60]}"')
        continue
    task = match.group(1) + match.group(2)
    if task in ids:
        bad(f'{task}: twice in the checklist')
    ids.append(task)
    if match.group(1) not in types:
        bad(f'{task}: unknown prefix "{match.group(1)}", allowed are {" ".join(types)}')
if state is not None and not ids:
    bad('plan.md: "## Current State" lists no task')

# --- the legend
legend = section(plan, 'Task Codes')
if legend is None:
    bad('plan.md: no "## Task Codes"')
else:
    explained = {code: cells[0] for code, cells in rows(legend)}
    for code in sorted({re.match('[A-Z]+', task).group() for task in ids} & set(types)):
        if code not in explained:
            bad(f'plan.md: "## Task Codes" does not explain {code}')
    for code, name in explained.items():
        if code not in types:
            bad(f'plan.md: "## Task Codes" has the unknown prefix {code}')
        elif name != types[code]:
            bad(f'plan.md: "## Task Codes" calls {code} "{name}", the table says "{types[code]}"')

# --- the records
records = []   # (task, where, text)
flat = os.path.join(folder, 'tasks.md')
try:
    if os.path.isfile(flat):
        parts = re.split(rf'^#{{1,4}} +(?={ID}\b)', read(flat), flags=re.M)
        # split() returns the two groups of ID between the parts
        for i in range(1, len(parts), 3):
            records.append((parts[i] + parts[i + 1], 'tasks.md', parts[i + 2]))
    for path in sorted(glob.glob(os.path.join(glob.escape(folder), 'tasks', '*.md'))):
        name, text = os.path.basename(path), read(path)
        named = re.match(rf'\d+-{ID}-', name)
        headed = re.search(rf'^#{{1,4}} +{ID}\b', text, re.M)
        if not named and not headed:
            bad(f'tasks/{name}: no task ID in the name or the heading')
            continue
        task = ''.join((headed or named).groups())
        if named and headed and named.groups() != headed.groups():
            bad(f'tasks/{name}: the heading says {task}')
        records.append((task, f'tasks/{name}', text))
except (OSError, UnicodeDecodeError) as error:
    print(f'FAIL: check-task-codes: {error}', file=sys.stderr)
    sys.exit(2)

seen = set()
for task, where, text in records:
    if re.search(r'^\W*Dropped:', text, re.M):
        continue
    if task in seen:
        bad(f'{task}: more than one record ({where})')
    seen.add(task)
    code = re.match('[A-Z]+', task).group()
    if code not in types:
        if task not in ids:   # else the checklist has reported it
            bad(f'{task}: unknown prefix "{code}" ({where})')
        continue
    field = {}
    for key in ('Type', 'Skill'):
        match = re.search(rf'^\W*{key}:[* \t]*([^\s*].*)$', text, re.M)
        field[key] = match.group(1).strip() if match else ''
        if not field[key]:
            bad(f'{task}: no "{key}:" ({where})')
    if field['Type'] and field['Type'].strip('*` ') != types[code]:
        bad(f'{task}: Type is "{field["Type"]}", but {code} means "{types[code]}" ({where})')
    first = re.match(r'[*`]*(?:magento2-tools:)?([a-z0-9-]+)', field['Skill'])
    if first:
        owners = [c for c in types if first.group(1) in skills[c]]
        if owners and code not in owners:
            bad(f'{task}: the work of `{first.group(1)}` has the prefix {" or ".join(owners)}, not {code} ({where})')
for task in ids:
    code = re.match('[A-Z]+', task).group()
    if task not in seen and code != 'S':
        bad(f'{task}: no task record')

for message in problems:
    print(f'FAIL: check-task-codes: {message}', file=sys.stderr)
if problems:
    sys.exit(1)
print(f'PASS: {len(ids)} tasks use known codes: {" ".join(sorted({re.match("[A-Z]+", t).group() for t in ids}))}')
PY
