#!/usr/bin/env bash
# The documented flow audit -> triage -> remediate, with the real scripts: every confirmed finding of a
# consolidated audit that has a route reaches a batch, under the skill that found it, not under "audit".
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
ROOT="$PWD"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/m2-flow.XXXXXX")"; trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/app/code/Acme/Shop"; cd "$WORK" || exit 1

python3 -I - <<'PY'
import json
def doc(skill, kind, findings):
    json.dump({'schemaVersion': '1.2', 'skill': skill, 'outputKind': kind, 'scanner_errors': [],
               'findings': [{'id': f'{skill}-{n}', 'severity': 'high', 'confidence': 'confirmed', 'category': category,
                             'subcategory': sub, 'title': title, 'description': 'd', 'recommendation': 'r',
                             'verification': 'v', 'evidence': [{'file': file, 'line': 3, 'snippet': title}]}
                            for n, (category, sub, title, file) in enumerate(findings)]}, open(skill + '.json', 'w'))
doc('review', 'review', [('security', 'xss', 'Unescaped note', 'view/frontend/templates/note.phtml'),
                         ('architecture', 'layering', 'Logic in a block', 'Block/Note.php')])
doc('perf-audit', 'performance', [('n_plus_one', 'n_plus_one_repo', 'Load in a loop', 'Model/Loop.php')])
PY
INPUT_JSONS="review.json perf-audit.json" TARGET_MODULE=Acme_Shop TARGET_PATH=app/code/Acme/Shop RUN_DATE=2026-01-02 \
    bash "$ROOT/skills/audit/scripts/consolidate.sh" > out 2>&1 || { echo "FAIL: consolidate"; cat out; exit 1; }
REPORT="$(ls .docs/audits/Acme_Shop-audit-*.json)"
INPUT_JSON="$REPORT" TARGET_MODULE=Acme_Shop TARGET_PATH=app/code/Acme/Shop \
    RUN_DATE=2026-01-02 bash "$ROOT/skills/triage/scripts/build-plan.sh" > out 2>&1 || { echo "FAIL: build-plan"; cat out; exit 1; }

python3 -I - <<'PY'
import glob, json, sys
plan = json.load(open(glob.glob('.docs/remediation/Acme_Shop-plan-*.json')[0]))
bad = [f"unrouted: {u['producer']}/{u['category']}" for u in plan['unrouted']]
got = {f['source_finding']['producer'] for f in plan['findings']}
if got != {'review', 'perf-audit'}:
    bad.append(f'producers are {sorted(got)}, expected perf-audit and review')
if len(plan['findings']) != 3:
    bad.append(f"{len(plan['findings'])} of 3 findings are in the plan")
for b in bad:
    print('FAIL:', b)
if bad:
    sys.exit(1)
print('PASS: the findings of an audit reach the plan under the skill that found them')
PY
