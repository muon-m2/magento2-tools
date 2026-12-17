#!/usr/bin/env bash
# Documentation conventions: the SKILL.md skeleton from docs/authoring-standard.md, and one
# screenshots directory.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }
FAIL=0

DS=skills/docs/references/doc-user-guide.md
grep -q 'docs/screenshots/' "$DS" || { echo "FAIL: $DS does not use docs/screenshots/"; FAIL=1; }
grep -rn 'docs/images/' skills/docs/references && { echo "FAIL: the docs references still name the old docs/images/ path"; FAIL=1; }

python3 - <<'PY' || FAIL=1
import glob, os, re, sys
ORDER = ['Core Rules', 'Workflow', 'Inputs', 'Outputs', 'Reference Files', 'Templates', 'Scripts',
         'Acceptance Criteria', 'Related Skills']
CONDITIONAL = {'Templates': 'templates', 'Scripts': 'scripts'}
# Skills whose first phase is something other than resolving the context; reasons in the standard.
NO_CONTEXT_PHASE = {'context', 'feature'}
bad, files = [], sorted(glob.glob('skills/*/SKILL.md'))
for path in files:
    skill = path.split('/')[1]
    _, front, body = open(path, encoding='utf-8').read().split('---\n', 2)
    if not re.search(r'^description: >-$', front, re.M):
        bad.append(f'{skill}: description is not written as "description: >-"')
    body = re.sub(r'^```.*?^```', '', body, flags=re.M | re.S)
    heads = re.findall(r'^## (.+?)\s*$', body, re.M)
    for head in {h for h in heads if heads.count(h) > 1}:
        bad.append(f'{skill}: "{head}" appears twice')
    for section in ORDER:
        folder = CONDITIONAL.get(section)
        if folder is None:
            if section not in heads:
                bad.append(f'{skill}: no "## {section}"')
        elif os.path.isdir(f'skills/{skill}/{folder}') != (section in heads):
            bad.append(f'{skill}: "## {section}" and the {folder}/ directory must come together')
    known = [h for h in heads if h in ORDER]
    if known != [s for s in ORDER if s in known]:
        bad.append(f'{skill}: sections out of order: {" > ".join(known)}')
    # Own sections sit in one of the two places the standard names.
    last = None
    for head in heads:
        if head in ORDER:
            last = head
        elif last not in ('Workflow', 'Acceptance Criteria'):
            bad.append(f'{skill}: "## {head}" belongs after Workflow or after Acceptance Criteria')
    if 'Workflow' in heads and skill not in NO_CONTEXT_PHASE:
        flow = re.search(r'^## Workflow\s*\n(.*?)(?=^## |\Z)', body, re.M | re.S).group(1)
        first = re.search(r'^### (.+)$', flow, re.M)
        if not first or not re.match(r'Phase 0 — Context', first.group(1)):
            bad.append(f'{skill}: Workflow does not open with "### Phase 0 — Context Resolution"')
for b in bad: print('FAIL:', b)
if len(files) < 30: sys.exit(f'FAIL: only {len(files)} skills found')
sys.exit(bool(bad))
PY

[ "$FAIL" -eq 0 ] && echo "PASS: documentation conventions"
exit "$FAIL"
