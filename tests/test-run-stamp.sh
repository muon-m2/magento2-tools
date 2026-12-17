#!/usr/bin/env bash
# Every report says which plugin version made it and, inside a recorded run, which run:
# the findings JSON, its SARIF, and the {skill_versions} block of the Markdown reports.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

CTX=skills/context/scripts
RUN=20261216T181500Z-review-a1b2c3
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unset M2_RUN_ID
PLUGIN="$(python3 -I -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])')"
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }
emit() { # emit <name>, with M2_RUN_ID from the caller
    FINDINGS_FILE=tests/golden/fixtures/findings.json TARGET_MODULE=Acme_Stamp TARGET_PATH=x SKILL_NAME=review \
    SKILL_VERSION=1.0.0 OUTPUT_KIND=review OUTPUT_DIR="$WORK" OUTPUT_BASENAME="$1" \
    bash "$CTX/emit-findings.sh" >/dev/null 2>"$WORK/$1.err" || fail "$1: emit-findings.sh failed: $(cat "$WORK/$1.err")"
}
stamps() { # stamps <name> <expected run id, or None>
    python3 -I - "$WORK/$1" "$PLUGIN" "$2" <<'PY' || fail "$1: wrong stamp"
import json, sys
base, plugin, run = sys.argv[1:]
want = {'pluginVersion': plugin, 'runId': None if run == 'None' else run}
doc, sarif = (json.load(open(f'{base}.{ext}')) for ext in ('json', 'sarif'))
got = {k: doc.get(k, 'absent') for k in want}
one = sarif['runs'][0]
if got != want: sys.exit(f'JSON has {got}, expected {want}')
if one.get('properties') != want: sys.exit(f"SARIF has {one.get('properties')}, expected {want}")
if one['tool']['driver']['version'] != '1.0.0': sys.exit('the SARIF driver version is no longer the skill version')
PY
}

emit alone;                  stamps alone None
M2_RUN_ID="$RUN" emit inrun; stamps inrun "$RUN"
M2_RUN_ID='x"; rm -rf /' emit bad; stamps bad None
grep -q '^WARN: .*run id' "$WORK/bad.err" || fail "a malformed run id is dropped without a word"

# A document from before 1.2 converts, and its missing stamp is null, not invented.
python3 -I - "$WORK" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1] + '/alone.json'))
del doc['pluginVersion'], doc['runId']; doc['schemaVersion'] = '1.1'
json.dump(doc, open(sys.argv[1] + '/old.json', 'w'))
PY
bash "$CTX/emit-sarif.sh" "$WORK/old.json" 2>/dev/null | python3 -I -c '
import json, sys
p = json.load(sys.stdin)["runs"][0].get("properties")
sys.exit(p != {"pluginVersion": None, "runId": None})' || fail "an old document gets an invented stamp in SARIF"

# triage reads old and new documents without a schema warning.
for doc in alone old; do
    TARGET_MODULE=Acme_Stamp TARGET_PATH=x INPUT_JSON="$WORK/$doc.json" DOCS_ROOT="$WORK/docs" \
    bash skills/triage/scripts/build-plan.sh >"$WORK/plan.json" 2>"$WORK/plan.err" || fail "triage of $doc.json failed: $(cat "$WORK/plan.err")"
    grep -q 'newer than' "$WORK/plan.err" && fail "triage warns about $doc.json: $(cat "$WORK/plan.err")"
done

# Markdown: the block that fills {skill_versions}.
OUT="$(bash "$CTX/skill-version.sh" fix context)"
printf '%s\n' "$OUT" | grep -qxF -- "- magento2-tools@$PLUGIN" || fail "no plugin version in: $OUT"
printf '%s\n' "$OUT" | grep -q 'run ' && fail "a run id outside a run: $OUT"
M2_RUN_ID="$RUN" bash "$CTX/skill-version.sh" fix context | grep -qxF -- "- run $RUN" || fail "no run id in the version block"
[ "$(M2_RUN_ID="$RUN" bash "$CTX/skill-version.sh" --json fix | grep -c .)" = 1 ] || fail "--json changed"
M2_RUN_ID="$RUN" bash "$CTX/skill-version.sh" --json fix | grep -q 'magento2-tools\|run' && fail "--json is the shape of skillVersions[]"
for t in fix remediate upgrade release feature; do
    grep -rqF '{skill_versions}' "skills/$t/templates" || fail "$t: no report template with {skill_versions}"
done

[ "$FAIL" -eq 0 ] && echo "PASS: reports name the plugin version and the run"
exit "$FAIL"
