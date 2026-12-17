#!/usr/bin/env bash
# The skills that write a run manifest say so in one line and take --parent; the three that can be
# continued look for an unfinished run and never carry an approval over.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import re, sys
RECORDS = ['feature', 'fix', 'remediate', 'upgrade', 'release', 'triage', 'module-create', 'review', 'deploy', 'audit']
RESUMES = ['fix', 'remediate', 'upgrade']
REF = 'skills/context/references/'
bad = []
read = lambda p: open(p, encoding='utf-8').read()
def section(text, name):
    m = re.search(rf'^## {re.escape(name)}.*?\n(.*?)(?=^## |\Z)', text, re.M | re.S)
    return m.group(1) if m else ''

manifest, resume = read(REF + 'run-manifest.md'), read(REF + 'run-resume.md')
use = section(manifest, 'Use in a skill')
for name in RECORDS:
    text = read(f'skills/{name}/SKILL.md')
    if '`context/references/run-manifest.md` §"Use in a skill"' not in section(text, 'Core Rules'):
        bad.append(f'{name}: Core Rules do not send the reader to run-manifest.md')
    if re.search(r'run-manifest\.sh"? subagent', text): bad.append(f'{name}: records subagents by hand, the hook does that')
    if '--parent=<run id>' not in section(text, 'Inputs'): bad.append(f'{name}: Inputs do not take --parent')
    if not re.search(rf'^\| [^|]*`{name}`[^|]*\|', use, re.M): bad.append(f'run-manifest.md: no target and gates for {name}')
if '`--parent=<run id>`' not in read(REF + 'cli-contract.md'): bad.append('cli-contract.md: no --parent')
if not re.search(r'failed write never stops the work', use): bad.append('run-manifest.md: a failed write must not stop the work')

if 'dry run writes no run record' not in use: bad.append('run-manifest.md: "Use in a skill", the part that skills read, does not rule out a dry run')
if 'hooks/run-tracker.sh' not in use or re.search(r'^\|.*`subagent ', use, re.M):
    bad.append('run-manifest.md: subagents are recorded by the hook, not by hand')

for name in RESUMES:
    phase0 = re.search(r'^### Phase 0.*?(?=^### )', read(f'skills/{name}/SKILL.md'), re.M | re.S).group(0)
    if '§"Find an unfinished run"' not in phase0: bad.append(f'{name}: Phase 0 does not look for an unfinished run')
    for word in ('continue', 'start fresh', 'stop'):
        if word not in phase0: bad.append(f'{name}: Phase 0 does not offer "{word}"')
    if not re.search(r'names each gate that "continue" would confirm\. Nothing else', phase0): bad.append(f'{name}: Phase 0 does not say how a gate is carried over')
    if f'| `{name}` |' not in resume: bad.append(f'run-resume.md: no row for {name}')
if 'Nothing that was approved in the old run' not in resume: bad.append('run-resume.md: a fresh start must not inherit approvals')
if 'ASK AGAIN' not in resume: bad.append('run-resume.md: does not say what ASK AGAIN means')

# The rule itself is in one place, the others point to it.
gate = section(read(REF + 'approval-gate.md'), 'Continued runs')
for part in ('never the approval', 'asked again', 'outside the working tree', 'called by another skill'):
    if part not in ' '.join(gate.split()): bad.append(f'approval-gate.md, "Continued runs": nothing about "{part}"')
for name, text in (('run-manifest.md', manifest), ('run-resume.md', resume)):
    if '`approval-gate.md`, "Continued runs"' not in ' '.join(text.split()): bad.append(f'{name}: does not point to the rule')

for b in bad: print('FAIL:', b)
if bad: sys.exit(1)
print(f'PASS: {len(RECORDS)} skills write a run record, {len(RESUMES)} can be continued')
PY
