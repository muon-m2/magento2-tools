#!/usr/bin/env bash
# triage/scripts/inject-plan-sections.sh changes the plan that the emitter wrote. It adds the buckets and
# touches nothing else, and a bad input leaves the document as it was.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

SCRIPT="$PWD/skills/triage/scripts/inject-plan-sections.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { TRIAGE_PLAN_SECTIONS="$2" bash "$SCRIPT" "$1" >out 2>err </dev/null; rc=$?; }

echo '{"skill": "triage", "findings": [{"title": "Grüße"}], "batches": "old"}' > doc.json
cp doc.json before.json
echo '{"batches": [{"order": 1}], "waived": [{"fingerprint": "x"}], "other": 1}' > sections.json
run doc.json sections.json
[ "$rc" = 0 ] || fail "exit $rc: $(cat err)"
python3 -I - <<'PY' || fail "wrong document: $(cat doc.json)"
import json
d = json.load(open('doc.json', encoding='utf-8'))
assert d == {'skill': 'triage', 'findings': [{'title': 'Grüße'}], 'inputs': [], 'batches': [{'order': 1}],
             'waived': [{'fingerprint': 'x'}], 'verify_first': [], 'unrouted': [], 'stale_waivers': []}, d
PY

echo '{"batches": [' > half.json
echo '["batches"]' > list.json
for bad in half.json list.json none.json; do
    cp before.json doc.json
    run doc.json "$bad"
    [ "$rc" = 1 ] || fail "sections in $bad: exit $rc, expected 1"
    cmp -s doc.json before.json || fail "sections in $bad changed the document: $(cat doc.json)"
done
run half.json sections.json
[ "$rc" = 1 ] && [ "$(cat half.json)" = '{"batches": [' ] || fail "half a document: exit $rc, $(cat half.json)"
run '' sections.json; [ "$rc" = 2 ] || fail "no document: exit $rc"
run doc.json ''; [ "$rc" = 2 ] || fail "no sections: exit $rc"

[ "$FAIL" = 0 ] && echo "PASS: inject-plan-sections adds the buckets and keeps a document it cannot change"
exit "$FAIL"
