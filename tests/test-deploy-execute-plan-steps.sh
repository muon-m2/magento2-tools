#!/usr/bin/env bash
# execute-plan.sh runs a deployment: it stops at the first failed step, hands on that step's code, never
# drops a step without a word, and every line of its log is JSON. How it treats stdin:
# test-deploy-execute-plan-stdin.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

SCRIPT="$PWD/skills/deploy/scripts/execute-plan.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { PLAN_FILE="$1" OUTPUT_FILE="$WORK/log" bash "$SCRIPT" >out 2>err </dev/null; rc=$?; }
# field <step> <key> — from the log, which must be JSON line by line
field() {
    python3 -I - "$WORK/log" "$1" "$2" <<'PY'
import json, sys
rows = [json.loads(line) for line in open(sys.argv[1], encoding='utf-8')]
print(repr(rows[int(sys.argv[2]) - 1][sys.argv[3]]))
PY
}

# --- a failed step ends the deployment
printf '%s\n' 'echo one > one' 'echo broken >&2; exit 7' 'echo three > three' > plan
run plan
[ "$rc" = 7 ] || fail "the failed step exits 7, the script $rc"
[ -f one ] || fail "the first step did not run"
[ ! -e three ] || fail "a step ran after the failed one"
[ "$(wc -l < log | tr -d ' ')" = 2 ] || fail "log has $(wc -l < log) lines, expected 2"
[ "$(field 2 exit)" = 7 ] && [ "$(field 2 stderr)" = "'broken '" ] || fail "the failed step is not in the log: $(cat log)"
grep -q 'FAIL: execute-plan: step 2 exited 7' err || fail "stderr does not name the failed step: $(cat err)"
grep -q 'completed' err && fail "a failed plan is called completed"

# --- an editor may leave out the last newline: that step is a step too
printf 'true\necho last > last' > plan
run plan
[ "$rc" = 0 ] && [ -f last ] || fail "the last line without a newline did not run (exit $rc): $(cat err)"
grep -q 'completed 2 steps' err || fail "expected 2 steps: $(cat err)"

# --- whatever a step prints, the log stays JSON
cat > plan <<'P'
printf 'tab\there \033[32mgreen\033[0m "quoted" Acme\\Shop\n'
P
printf 'true\t# "a" \\b\n' >> plan
# 600 two-byte characters after one byte: the limit of 1000 bytes cuts one in half
echo 'printf x; printf "\303\244%.0s" $(seq 1 600)' >> plan
run plan
[ "$rc" = 0 ] || fail "output with control characters: exit $rc"
for n in 1 2 3; do field "$n" stdout >parsed 2>&1 || fail "line $n of the log is not JSON: $(tail -1 parsed)"; done
field 1 stdout 2>/dev/null | grep -F '"quoted" Acme' >/dev/null || fail "the output is lost: $(field 1 stdout 2>&1)"
[ "$(field 2 command 2>/dev/null)" = "'true # \"a\" \\\\b'" ] || fail "the command is changed: $(field 2 command 2>&1 | tail -1)"

# --- nothing to run is not a successful deployment
printf '# only a comment\n\n' > plan
run plan
[ "$rc" = 2 ] || fail "a plan without a step exits $rc, expected 2"
run none
[ "$rc" = 2 ] || fail "a missing plan exits $rc, expected 2"
(unset PLAN_FILE; bash "$SCRIPT" >/dev/null 2>&1); [ $? = 2 ] || fail "no PLAN_FILE does not exit 2"

[ "$FAIL" = 0 ] && echo "PASS: execute-plan stops at a failure, runs every step and logs JSON"
exit "$FAIL"
