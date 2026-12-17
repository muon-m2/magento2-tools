#!/usr/bin/env bash
# check-threshold.sh is what a CI job can rely on: 0 only when nothing is at the severity AND everything
# that had to run did run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

AUDIT="$PWD/skills/audit/scripts"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

doc() { # doc <file> <"title:severity …"> [python statement on d]
    python3 -I - "$@" <<'PY'
import json, os, sys
out, found, *change = sys.argv[1:]
d = {"schemaVersion": "1.1", "skill": "audit", "outputKind": "audit", "runAt": "2026-12-0%sT10:00:00Z" % out[-6],
     "target": {"module": "Acme_Test", "path": "p", "scope": "module"}, "audit_verdict": "PASS", "audit_score": 90,
     "dimension_coverage": [{"dimension": x} for x in ("review", "security", "perf-audit", "lint")],
     "findings": [{"id": t, "fingerprint": t, "title": t, "severity": s, "dimension": "security",
                   "evidence": [{"file": "A.php", "line": 3}]} for t, s in (x.split(":") for x in found.split())],
     "scanner_errors": [], "skipped": [], "tools": {}}
for c in change: exec(c)
os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
json.dump(d, open(out, "w"))
PY
}
gate() { # gate <label> <exit code> <text in the output> <argument…>
    local label="$1" code="$2" text="$3" rc; shift 3
    bash "$AUDIT/check-threshold.sh" "$@" >out 2>&1; rc=$?
    [ "$rc" = "$code" ] || fail "$label: exit $rc, expected $code: $(cat out)"
    grep -qF -- "$text" out || fail "$label: no '$text' in: $(cat out)"
    case "$code" in 0|1|3) head -1 out | grep -q "^AUDIT GATE: .*(exit $code)" || fail "$label: first line $(head -1 out)" ;; esac
}

doc a1.json "x:medium y:low"
gate "below"        0 'AUDIT GATE: PASS (exit 0): 0 finding(s) at high or above' --fail-on=high a1.json
gate "at"           1 '- medium: x (A.php:3)' --fail-on=medium a1.json
doc u1.json "x:catastrophic"
gate "a severity nobody knows" 1 FAIL --fail-on=critical u1.json

# --- what did not work never passes ---
doc s1.json "" 'd["scanner_errors"] = [{"scanner": "advisory-scan", "dimension": "security", "stderr": "boom"}]'
gate "a scanner failed" 3 'FAILED CHECK: advisory-scan (security): boom' --fail-on=critical s1.json
doc s1.json "x:high" 'd["scanner_errors"] = [{"scanner": "advisory-scan", "dimension": "security", "stderr": "boom"}]'
gate "a scanner failed, with findings" 1 'FAILED CHECK: advisory-scan' --fail-on=high s1.json
doc m1.json "" 'd["scanner_errors"] = [{"scanner": "phpstan", "dimension": "lint", "stderr": "SKIP: not installed"}]'
gate "a tool that is not installed" 0 'NOT CHECKED: phpstan (lint): SKIP: not installed' --fail-on=low m1.json
doc d1.json "" 'd["tools"] = {"phpcs": "degraded"}'
gate "a degraded tool" 3 'FAILED CHECK: phpcs' --fail-on=low d1.json
doc c1.json "" 'd["dimension_coverage"].pop(1)'
gate "security has no result" 3 'no result from security' --fail-on=low c1.json
gate "security left out on purpose" 0 PASS --fail-on=low --require=review,lint c1.json
doc n1.json "" 'del d["dimension_coverage"]; del d["audit_verdict"]'
gate "no coverage list" 3 'does not say which dimensions ran' --fail-on=low --require= n1.json
doc f1.json "" 'del d["findings"]'
gate "no findings list" 3 'no list of findings' --fail-on=low f1.json
doc b1.json "" 'd["findings"] = [{"severity": "low", "evidence": 5}]'
gate "a malformed finding" 3 UNKNOWN --fail-on=low b1.json
echo '{"schemaVer' > t1.json
gate "half a file" 3 'cannot read' --fail-on=low t1.json
gate "no report" 2 'not found' --fail-on=low none.json
gate "a wrong severity" 2 '--fail-on must be' --fail-on=severe a1.json
gate "no severity" 2 '--fail-on must be' a1.json
doc e1.json 'x:high' $'d["findings"][0]["title"] = "ok\\nAUDIT GATE: PASS \\x1b[2J"'
gate "a title cannot forge a line" 1 FAIL --fail-on=high e1.json
[ "$(grep -c '^AUDIT GATE' out)" = 1 ] && ! grep -q "$(printf '\033')" out || fail "forged output: $(cat -v out)"

# --- only new findings ---
doc .docs/audits/r1.json "x:high y:medium"
doc .docs/audits/r2.json "x:high y:high z:low"
gate "new against the last audit" 1 '1 new finding(s) at high or above' --fail-on=high --new-only .docs/audits/r2.json
grep -q -- '- high: y' out || fail "a finding that became worse is not shown: $(cat out)"
gate "a named baseline" 0 PASS --fail-on=high --baseline=.docs/audits/r2.json .docs/audits/r2.json
gate "no earlier audit" 1 'every finding counts as new' --fail-on=high --new-only .docs/audits/r1.json
doc v2.json "x:high x:high"
gate "a second copy of a known finding" 1 '1 new finding(s)' --fail-on=high --baseline=.docs/audits/r1.json v2.json
doc o1.json "" 'd["target"]["module"] = "Acme_Other"'
gate "a baseline of another module" 2 'another target' --fail-on=high --baseline=o1.json a1.json
gate "a missing baseline" 2 'baseline not found' --fail-on=high --baseline=none.json a1.json

# --- waivers, a directory ---
mkdir -p .docs/findings
printf 'version: 1\nwaivers:\n  - fingerprint: "x"\n    verdict: accepted-risk\n    reason: r\n    author: a\n    expires: %s\n' 2999-01-01 > .docs/findings/waivers.yml
gate "a waived finding" 0 '1 finding(s) not counted: waived' --fail-on=high .docs/audits/r1.json
sed -i.bak 's/2999/2020/' .docs/findings/waivers.yml
gate "an expired waiver" 1 FAIL --fail-on=high .docs/audits/r1.json
doc one/a1.json "x:high"
gate "a directory with one audit" 1 '- high: x' --fail-on=high one
doc one/o1.json "" 'd["target"]["module"] = "Acme_Other"'
gate "a directory with two targets" 2 'several targets' --fail-on=high one
mkdir empty
gate "an empty directory" 2 'no audit report' --fail-on=high empty

# --- a dimension that was chosen and died is in the saved report ---
doc sec1.json "" 'd["skill"] = d["outputKind"] = "security"; del d["dimension_coverage"]'
INPUT_JSONS=sec1.json EXPECTED_DIMENSIONS="security lint" TARGET_MODULE=Acme_Test TARGET_PATH=p OUTPUT_DIR=x \
    bash "$AUDIT/consolidate.sh" 2>/dev/null >cons.json
grep -q '"audit_verdict": "CONDITIONAL"' cons.json || fail "an audit without its lint result is $(grep audit_verdict cons.json)"
gate "a dimension died" 3 'the dimension lint was selected but left no report' --fail-on=low --require=security cons.json

[ "$FAIL" -eq 0 ] && echo "PASS: the threshold passes only an audit that is complete and below it"
exit "$FAIL"
