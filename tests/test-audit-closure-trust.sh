#!/usr/bin/env bash
# A finding may be reported closed only when the dimension that raised it ran again and did not fail.
# The documents here come from the real consolidate.sh, because its findings carry no `producer:` tag
# and its scanner errors name scripts (advisory-scan), not skills (security).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

REPO="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

dim() { # dim <file> <skill> <title or ""> [scanner stderr]
    python3 -I - "$@" <<'PY'
import json, sys
out, skill, title, *err = sys.argv[1:]
json.dump({"schemaVersion": "1.1", "skill": skill, "outputKind": skill,
    "findings": [{"id": title, "severity": "high", "category": "csrf", "title": title,
                  "evidence": [{"file": f"{skill}.php", "line": 1}], "recommendation": "r",
                  "verification": "v"}] if title else [],
    "scanner_errors": [{"scanner": s, "stderr": t} for s, t in (e.split("=", 1) for e in err)]},
    open(out, "w"))
PY
}
audit() { # audit <name> <dimension.json>… — prints nothing, writes $WORK/<name>.json
    local name="$1"; shift
    INPUT_JSONS="$*" TARGET_MODULE=Acme_Test TARGET_PATH=app/code/Acme/Test OUTPUT_DIR="$WORK/$name" \
        bash "$REPO/skills/audit/scripts/consolidate.sh" >/dev/null 2>"$WORK/$name.err" \
        || { echo "FAIL: consolidate $name: $(cat "$WORK/$name.err")"; exit 1; }
    cp "$WORK/$name"/*.json "$WORK/$name.json"
}
closure() { # closure <label> <want> <baseline> <current> — want: "<title>:<state> …", sorted by title
    local got
    rm -rf "$WORK/out"
    BASELINE_JSON="$3" CURRENT_JSON="$4" DOCS_ROOT="$WORK/out" TARGET_MODULE=Acme_Test \
        TARGET_PATH=app/code/Acme/Test RUN_DATE=2026-12-16 \
        bash "$REPO/skills/audit/scripts/compare-findings.sh" >/dev/null 2>"$WORK/cmp.err"
    got="$(python3 -I - "$3" "$WORK/out/audits/Acme_Test-closure-2026-12-16.json" <<'PY'
import json, sys
base, doc = (json.load(open(p)) for p in sys.argv[1:3])
title = {f["fingerprint"]: f["title"] for f in base["findings"]}
print(" ".join(sorted(f"{title[fp]}:{state}" for state, fps in doc["closure"].items() for fp in fps if fp in title)))
PY
)"
    [ "$got" = "$2" ] || { echo "FAIL: $1: '$got', expected '$2'"; cat "$WORK/cmp.err"; FAIL=1; }
}

dim "$WORK/sec.json" security S;        dim "$WORK/perf.json" perf-audit P
dim "$WORK/sec0.json" security "";      dim "$WORK/perf0.json" perf-audit ""
dim "$WORK/secX.json" security "" "advisory-scan=composer: command not found"
dim "$WORK/secSX.json" security S "advisory-scan=composer: command not found"
dim "$WORK/secF.json" security "" "emit-sarif=no SARIF"
audit base  "$WORK/sec.json" "$WORK/perf.json"
audit clean "$WORK/sec0.json" "$WORK/perf0.json"
audit crash "$WORK/secX.json" "$WORK/perf0.json"
audit part  "$WORK/perf0.json"
audit baseX "$WORK/secSX.json" "$WORK/perf.json"
audit still "$WORK/secSX.json" "$WORK/perf0.json"
audit sarif "$WORK/secF.json" "$WORK/perf0.json"

closure "both dimensions re-ran" "P:closed S:closed" "$WORK/base.json" "$WORK/clean.json"
closure "a security scanner failed" "P:closed S:skipped" "$WORK/base.json" "$WORK/crash.json"
closure "security was not re-run" "P:closed S:skipped" "$WORK/base.json" "$WORK/part.json"
closure "found again although a scanner failed" "P:closed S:still_open" "$WORK/base.json" "$WORK/still.json"
closure "the same scanner already failed in the baseline" "P:closed S:closed" "$WORK/baseX.json" "$WORK/crash.json"
closure "only the SARIF copy failed" "P:closed S:closed" "$WORK/base.json" "$WORK/sarif.json"

# The coverage list is written by a hook. When that failed, or the list is empty, nothing proves a re-run.
cover() { # cover <name> <python statement on d>
    python3 -I -c 'import json, sys
d = json.load(open(sys.argv[1])); exec(sys.argv[2]); json.dump(d, open(sys.argv[3], "w"))' \
        "$WORK/clean.json" "$2" "$WORK/$1.json"
}
cover empty 'd["dimension_coverage"] = []'
cover nohook 'del d["dimension_coverage"]; d["scanner_errors"] = [{"scanner": "post-json-hook", "stderr": "x"}]'
cover old 'del d["dimension_coverage"]'
closure "an empty coverage list" "P:skipped S:skipped" "$WORK/base.json" "$WORK/empty.json"
closure "the coverage hook failed" "P:skipped S:skipped" "$WORK/base.json" "$WORK/nohook.json"
closure "an older document without the list" "P:closed S:closed" "$WORK/base.json" "$WORK/old.json"

# An audit that could read none of its inputs must not pass.
echo 'not json' > "$WORK/broken.json"
INPUT_JSONS="$WORK/broken.json" TARGET_MODULE=Acme_Test TARGET_PATH=app/code/Acme/Test \
    OUTPUT_DIR="$WORK/unreadable" bash "$REPO/skills/audit/scripts/consolidate.sh" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 4 ] || { echo "FAIL: consolidate exited $rc with no readable input, expected 4"; FAIL=1; }
[ -z "$(ls "$WORK/unreadable" 2>/dev/null)" ] || { echo "FAIL: consolidate wrote a report from no input"; FAIL=1; }

[ "$FAIL" -eq 0 ] && echo "PASS: no finding is closed by a scan that did not run"
exit "$FAIL"
