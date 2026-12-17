#!/usr/bin/env bash
# PASS needs scanners that did not fail. When one did, an empty findings list proves nothing, so the
# verdict of audit and of marketplace is CONDITIONAL at best. Messages that only inform, and a failed
# SARIF copy, do not count, nor does a tool that is not installed (SKIP), which the report lists.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

doc() { # doc <severity or ""> <scanner errors JSON>
    python3 -I -c 'import json, sys
sev, errors = sys.argv[1:]
print(json.dumps({"schemaVersion": "1.1", "skill": "marketplace", "outputKind": "marketplace",
    "findings": [{"id": "x", "severity": sev, "category": "c", "title": "t", "evidence": [{"file": "A.php", "line": 1}]}] if sev else [],
    "scanner_errors": json.loads(errors)}))' "$1" "$2" > "$WORK/in.json"
}
check() { # check <label> <want> <severity> <scanner errors JSON>
    local got
    doc "$3" "$4"
    cp "$WORK/in.json" "$WORK/m.json"
    bash skills/marketplace/scripts/compute-readiness-score.sh "$WORK/m.json"
    got="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["readiness_verdict"])' "$WORK/m.json")"
    [ "$got" = "$2" ] || { echo "FAIL: marketplace, $1: $got, expected $2"; FAIL=1; }
    got="$(INPUT_JSONS="$WORK/in.json" TARGET_MODULE=Acme_Test TARGET_PATH=app/code/Acme/Test OUTPUT_DIR="$WORK/out" \
        bash skills/audit/scripts/consolidate.sh 2>/dev/null \
        | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["audit_verdict"])')"
    [ "$got" = "$2" ] || { echo "FAIL: audit, $1: $got, expected $2"; FAIL=1; }
}

check "everything ran" PASS "" '[]'
check "a scanner failed" CONDITIONAL "" '[{"scanner": "check-readiness", "stderr": "scanner returned non-zero exit"}]'
check "only information" PASS "" '[{"scanner": "advisory-scan", "stderr": "INFO: advisory-scan: used the audit of composer"}]'
check "a tool that is not installed" PASS "" '[{"scanner": "run-analysis", "stderr": "SKIP: run-analysis: phpcs not found"}]'
check "information and a failure" CONDITIONAL "" '[{"scanner": "s", "stderr": "INFO: s: started\ns: produced invalid JSON"}]'
check "only the SARIF copy failed" PASS "" '[{"scanner": "emit-sarif", "stderr": "x"}]'
check "a blocker and a failed scanner" FAIL critical '[{"scanner": "s", "stderr": "x"}]'

[ "$FAIL" -eq 0 ] && echo "PASS: no PASS verdict when a scanner failed"
exit "$FAIL"
