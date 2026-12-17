#!/usr/bin/env bash
# Every audit leaves one line in {docs_root}/findings/history.jsonl, `--compare` finds its baseline there,
# and neither calls something new or closed that the two audits cannot both know.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

AUDIT="$PWD/skills/audit/scripts"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
H=.docs/findings/history.jsonl

dim() { # dim <file> <skill> <"title title…"> [scanner stderr]
    python3 -I - "$@" <<'PY'
import json, sys
out, skill, titles, *err = sys.argv[1:]
json.dump({"schemaVersion": "1.1", "skill": skill, "outputKind": skill,
    "findings": [{"id": t, "severity": "high", "category": "csrf", "title": t, "recommendation": "r",
                  "evidence": [{"file": f"{skill}.php", "line": 1, "snippet": "SECRET_SNIPPET"}],
                  "verification": "v"} for t in titles.split()],
    "scanner_errors": [{"scanner": "advisory-scan", "stderr": e} for e in err]}, open(out, "w"))
PY
}
audit() { # audit <runAt> <dimension.json>… → path. The time is set afterwards, as if the runs were days apart
    local at="$1"; shift
    INPUT_JSONS="$*" TARGET_MODULE=Acme_Test TARGET_PATH=p DOCS_ROOT=.docs bash "$AUDIT/consolidate.sh" \
        2>err >/dev/null || fail "consolidate: $(cat err)"
    sed -n 's/.*emit-json: wrote //p' err | tee path
    python3 -I - "$(cat path)" "$H" "$at" <<'PY'
import json, sys
path, history, at = sys.argv[1:]
doc = json.load(open(path)); doc["runAt"] = at; json.dump(doc, open(path, "w"))
lines = open(history).read().splitlines()
last = json.loads(lines[-1]); last["runAt"] = at; lines[-1] = json.dumps(last)
open(history, "w").write("\n".join(lines) + "\n")
PY
}
field() { tail -1 "$H" | python3 -I -c 'import json,sys; d=json.loads(sys.stdin.read()); print(*[json.dumps(d[k]) for k in sys.argv[1:]])' "$@"; }
want() { local got; got="$(field "${@:3}")"; [ "$got" = "$2" ] || fail "$1: '$got', expected '$2'"; }

dim sec.json security "A B";  dim sec2.json security "B C";  dim perf.json perf-audit P
dim secX.json security "" "composer: command not found"

ONE="$(audit 2026-12-01T10:00:00Z sec.json perf.json)"
want "first audit" '"Acme_Test" "module" ["perf-audit", "security"] "FAIL" null null null' \
    module scope dimensions verdict new closed runId
[ "$(field report)" = "\"${ONE#.docs/}\"" ] || fail "the report path is not relative to the output root: $(field report)"
TWO="$(audit 2026-12-02T10:00:00Z sec2.json perf.json)"
want "same dimensions" '1 1 0 null' new closed unverified notComparable
THREE="$(audit 2026-12-03T10:00:00Z secX.json perf.json)"
want "a scanner failed" '0 0 2 ["security"]' new closed unverified failedDimensions
FOUR="$(audit 2026-12-04T10:00:00Z perf.json)"
want "another dimension set" 'null null' new closed
case "$(field notComparable)" in *security*"earlier audit"*) ;; *) fail "no reason given: $(field notComparable)" ;; esac
[ "$(wc -l < "$H" | tr -d ' ')" = 4 ] || fail "four audits left $(wc -l < "$H") lines"
grep -qE 'SECRET_SNIPPET|advisory|not found' "$H" && fail "the history holds finding or log text"

# --- with a run record: the run id is in the report and the history, the version is one line ---
RUN=20261216T181500Z-audit-a1b2c3
M2_RUN_ID="$RUN" INPUT_JSONS=perf.json TARGET_MODULE=Acme_Run TARGET_PATH=p DOCS_ROOT=.run bash "$AUDIT/consolidate.sh" >run.json 2>err \
    || fail "consolidate with a run id: $(cat err)"
grep -q "\"runId\": \"$RUN\"" run.json && grep -q "\"runId\": \"$RUN\"" .run/findings/history.jsonl || fail "the run id is lost: $(cat err)"
# The command in SKILL.md that fills SKILL_VERSION of the review findings.
version="$(sed -n 's/^.*SKILL_VERSION="$(\(bash .*\))".*$/\1/p' "$AUDIT/../SKILL.md" | CLAUDE_PLUGIN_ROOT="$AUDIT/../../.." bash)"
printf '%s' "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' && [ "$(printf '%s\n' "$version" | wc -l)" -eq 1 ] \
    || fail "SKILL.md passes SKILL_VERSION='$version'"

# --- last and the default baseline ---
last() { DOCS_ROOT=.docs bash "$AUDIT/findings-history.sh" last "$@" 2>/dev/null; }
got="$(last --module=Acme_Test)";                 [ "$got" = "$FOUR" ] || fail "last: $got"
got="$(last --module=Acme_Test --before="$TWO")"; [ "$got" = "$ONE" ]  || fail "last before the second: $got"
last --module=Acme_Other >/dev/null; rc=$?;       [ "$rc" = 3 ] || fail "last without an audit: exit $rc"

closure() { # closure <label> <want> VAR=value…
    local label="$1" want="$2" got; shift 2
    env TARGET_MODULE=Acme_Test TARGET_PATH=p DOCS_ROOT=.docs "$@" bash "$AUDIT/compare-findings.sh" 2>cmp.err >c.json
    got="$(python3 -I -c 'import json
d = json.load(open("c.json"))
print(d["baseline_report"], *(f"{k}={len(v)}" for k, v in d["closure"].items() if v))' 2>&1 | tail -1)"
    [ "$got" = "$want" ] || { fail "$label: '$got', expected '$want'"; cat cmp.err; }
}
closure "no baseline named" "$ONE closed=1 still_open=2 regressed=1" CURRENT_JSON="$TWO"
closure "a dimension that only the new audit ran" "$FOUR still_open=1 not_comparable=2" BASELINE_JSON="$FOUR" CURRENT_JSON="$TWO"
grep -q 'not comparable: security ran only in this audit' cmp.err || fail "the difference is not named: $(cat cmp.err)"
closure "a scanner that failed only before" "$THREE still_open=1 not_comparable=2" BASELINE_JSON="$THREE" CURRENT_JSON="$TWO"
TARGET_MODULE=Acme_Test TARGET_PATH=p DOCS_ROOT=.docs CURRENT_JSON="$ONE" bash "$AUDIT/compare-findings.sh" >/dev/null 2>&1
rc=$?; [ "$rc" = 3 ] || fail "compare without an earlier audit: exit $rc, expected 3"

# --- damaged history, trend ---
printf '\033[31mnot json\n{"module": "Acme_Test", "runAt": "2026' >> "$H"
audit 2026-12-05T10:00:00Z perf.json >/dev/null
want "after a line that was cut off" '0 0 null' new closed notComparable
trend="$(DOCS_ROOT=.docs bash "$AUDIT/findings-history.sh" trend --module=Acme_Test 2>trend.err)" || fail "trend fails"
[ "$(printf '%s\n' "$trend" | grep -c '^| 2026-12-0')" = 5 ] || fail "trend: $trend"
printf '%s\n' "$trend" | grep -qF '| 2026-12-02 10:00 | FAIL | 55 | 0 | 3 | 0 | 0 | 0 | 1 | 1 |' || fail "trend row: $trend"
printf '%s\n' "$trend" | grep -q '2026-12-03.*incomplete, failed: security' || fail "trend hides the failed scanner"
grep -q '2 unreadable line' trend.err || fail "broken lines are not mentioned: $(cat trend.err)"

# --- waived findings are neither new nor closed ---
mkdir w
python3 -I -c 'import json,sys
f = json.load(open(sys.argv[1]))["findings"]
print("version: 1\nwaivers:"); [print("  - fingerprint: \"%s\"\n    verdict: accepted-risk" % x["fingerprint"]) for x in f]' "$ONE" > w/waivers.yml
WAIVERS_FILE=w/waivers.yml; export WAIVERS_FILE
audit 2026-12-06T10:00:00Z sec.json perf.json >/dev/null; audit 2026-12-07T10:00:00Z sec2.json perf.json >/dev/null
want "waived A, new C" '1 0' new closed
unset WAIVERS_FILE

# --- parallel writers, a symlink, and an audit that does not ask for a history ---
for _ in 1 2 3 4 5 6; do
    INPUT_JSONS=perf.json TARGET_MODULE=Acme_Par TARGET_PATH=p DOCS_ROOT=.par bash "$AUDIT/consolidate.sh" >/dev/null 2>&1 &
done
wait
python3 -I -c 'import json; n=[json.loads(l) for l in open(".par/findings/history.jsonl")]; assert len({e["report"] for e in n}) == 6, n' \
    || fail "six audits at once"
mkdir -p .sym/findings; echo keep > target; ln -s "$WORK/target" .sym/findings/history.jsonl
INPUT_JSONS=perf.json TARGET_MODULE=Acme_Test TARGET_PATH=p DOCS_ROOT=.sym bash "$AUDIT/consolidate.sh" >/dev/null 2>sym.err
rc=$?
[ "$rc" = 0 ] && [ "$(cat target)" = keep ] && grep -q 'WARN.*missing from the findings history' sym.err \
    || fail "a history that cannot be written: exit $rc, $(cat sym.err)"
rm -rf .docs
INPUT_JSONS=perf.json TARGET_MODULE=Acme_Test TARGET_PATH=p OUTPUT_DIR=only bash "$AUDIT/consolidate.sh" >/dev/null 2>&1
[ ! -e .docs ] || fail "an audit with only OUTPUT_DIR wrote to .docs"

[ "$FAIL" -eq 0 ] && echo "PASS: history, trend and default baseline count only what both audits checked"
exit "$FAIL"
