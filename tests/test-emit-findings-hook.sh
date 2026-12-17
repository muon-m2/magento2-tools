#!/usr/bin/env bash
# A failing POST_JSON_HOOK must be visible, and must not cost the caller the document.
#
# emit-findings.sh ran the hook with `|| true`. The hook adds the audit verdict, the closure lists,
# the readiness score or the plan batches, so a document without them went out with exit 0.
# Contract: exit 5, a message, a scanner_errors entry, JSON (and SARIF) still written and printed.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

echo '[{"id":"x-1","severity":"low","category":"style","title":"t","evidence":[{"file":"a.php","line":1}],"recommendation":"r","verification":"v"}]' \
    > "$WORK/findings.json"

# run <case> <hook> → rc
run() {
    (cd "$WORK" && FINDINGS_FILE="$WORK/findings.json" TARGET_MODULE=Acme_Probe TARGET_PATH=p \
        OUTPUT_DIR="$WORK/$1" OUTPUT_BASENAME=doc SKILL_NAME=audit SKILL_VERSION=0 OUTPUT_KIND=audit \
        POST_JSON_HOOK="$2" bash "$ROOT/skills/context/scripts/emit-findings.sh") \
        > "$WORK/$1.out" 2> "$WORK/$1.err"
}

# check_failed <case> — the document survived with its finding and says what happened.
check_failed() {
    grep -q 'FAIL: .*POST_JSON_HOOK' "$WORK/$1.err" || fail "$1: no FAIL line on stderr"
    [ -s "$WORK/$1/doc.sarif" ] || fail "$1: no SARIF was written"
    cmp -s "$WORK/$1.out" "$WORK/$1/doc.json" || fail "$1: stdout is not the written document"
    python3 -I - "$WORK/$1/doc.json" <<'PY' || fail "$1: the document was lost or does not record the failure"
import json
import sys

doc = json.load(open(sys.argv[1], encoding='utf-8'))
assert len(doc['findings']) == 1, doc['findings']
assert 'half' not in doc, 'a field from the failed hook was kept'
entry = [e for e in doc['scanner_errors'] if e['scanner'] == 'post-json-hook']
assert len(entry) == 1 and entry[0]['stderr'], doc['scanner_errors']
PY
}

printf 'echo "hook: cannot read meta" >&2\nexit 1\n' > "$WORK/fails.sh"
run fails "$WORK/fails.sh"; rc=$?
[ "$rc" = 5 ] || fail "failing hook: exit $rc, expected 5"
check_failed fails
grep -q 'cannot read meta' "$WORK/fails.err" || fail "the hook's own message was lost"

# A hook that dies while it rewrites the document.
printf 'printf "{\\"half\\": " > "$1"\nexit 1\n' > "$WORK/truncates.sh"
run truncates "$WORK/truncates.sh"; rc=$?
[ "$rc" = 5 ] || fail "truncating hook: exit $rc, expected 5"
check_failed truncates

run missing "$WORK/no-such-hook.sh"; rc=$?
[ "$rc" = 5 ] || fail "missing hook file: exit $rc, expected 5"
check_failed missing

printf 'python3 -I -c "import json,sys; p=sys.argv[1]; d=json.load(open(p)); d[\\"half\\"]=1; json.dump(d, open(p, \\"w\\"))" "$1"\n' > "$WORK/works.sh"
run works "$WORK/works.sh"; rc=$?
[ "$rc" = 0 ] || fail "working hook: exit $rc, expected 0"
grep -q '"half": 1' "$WORK/works/doc.json" || fail "a working hook's field is missing"

# The audit scripts pass the status on: their verdict and closure lists come from the hook.
cp -r skills "$WORK/skills"
printf '#!/usr/bin/env bash\necho "hook broke" >&2\nexit 1\n' > "$WORK/skills/audit/scripts/audit-verdict.sh"
(cd "$WORK" && TARGET_MODULE=Acme_Probe TARGET_PATH=p INPUT_JSONS="$WORK/works/doc.json" \
    OUTPUT_DIR="$WORK/cons" bash "$WORK/skills/audit/scripts/consolidate.sh") > /dev/null 2>&1
rc=$?
[ "$rc" = 5 ] || fail "consolidate.sh with a failing verdict hook: exit $rc, expected 5"
(cd "$WORK" && TARGET_MODULE=Acme_Probe TARGET_PATH=p BASELINE_JSON="$WORK/works/doc.json" \
    CURRENT_JSON="$WORK/works/doc.json" OUTPUT_DIR="$WORK/clos" \
    bash "$WORK/skills/audit/scripts/compare-findings.sh") > /dev/null 2>&1
rc=$?
[ "$rc" = 5 ] || fail "compare-findings.sh with a failing hook: exit $rc, expected 5"

[ "$FAIL" = "0" ] || { for c in fails truncates missing works; do sed "s/^/    $c: /" "$WORK/$c.err"; done; exit 1; }
echo "PASS: a failing POST_JSON_HOOK exits 5 and keeps the document"
