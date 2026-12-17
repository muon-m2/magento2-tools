#!/usr/bin/env bash
# run-all.sh — entry point for the skill-pack contract test suite.
#
# Usage: tests/run-all.sh [--jobs=<n>] [--junit=<file>] [<test-name.sh>…]
#
# Runs each test-*.sh script in this directory, several at a time, and reports pass/fail/skip counts and the
# slowest tests. A test exits 0 to PASS, 77 to SKIP (missing interpreter/tool), anything else to FAIL.
# Tests run side by side, so a test must not change the repository: work in a mktemp directory.
#
#   --jobs=<n>       tests at a time (default: the number of processors, at most 8; 1 runs one by one)
#   --junit=<file>   also write the results as JUnit XML
#
# Exit 0 if no test failed (skips are allowed); 1 otherwise; 2 usage error.

set -uo pipefail

if [ "${1:-}" = --one ]; then   # internal: --one <result directory> <test>
    start=$SECONDS; rc=0
    bash "$3" > "$2/$3.out" 2>&1 < /dev/null || rc=$?
    case "$rc" in 0) state=PASS ;; 77) state=SKIP ;; *) state=FAIL ;; esac
    line="$(printf '==> %-44s %s %4ss' "$3" "$state" "$((SECONDS - start))")"
    [ "$state" = PASS ] || line="$line
$(sed 's/^/    /' "$2/$3.out")"
    printf '%s\n' "$line"
    printf '%s %s %s\n' "$state" "$((SECONDS - start))" "$3" > "$2/$3.result"
    exit 0
fi

JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"
[ "$JOBS" -le 8 ] 2>/dev/null || JOBS=8
JUNIT=""
TESTS=()
for arg in "$@"; do
    case "$arg" in
        --jobs=*)  JOBS="${arg#*=}" ;;
        --junit=*) JUNIT="${arg#*=}" ;;
        -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        -*)        echo "FAIL: run-all: unknown argument '$arg'" >&2; exit 2 ;;
        *)         TESTS+=("$(basename "$arg")") ;;
    esac
done
case "$JOBS" in ''|*[!0-9]*|0) echo "FAIL: run-all: --jobs needs a number above 0" >&2; exit 2 ;; esac
case "$JUNIT" in ''|/*) ;; *) JUNIT="$PWD/$JUNIT" ;; esac

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 2
[ "${#TESTS[@]}" -gt 0 ] || TESTS=(test-*.sh)
for t in "${TESTS[@]}"; do
    [ -f "$t" ] || { echo "FAIL: run-all: no test $t" >&2; exit 2; }
done

RESULTS="$(mktemp -d "${TMPDIR:-/tmp}/m2-test-run.XXXXXX")"
trap 'rm -rf "$RESULTS"' EXIT
START=$SECONDS
printf '%s\0' "${TESTS[@]}" | xargs -0 -n 1 -P "$JOBS" bash ./run-all.sh --one "$RESULTS"

names() { cat "$RESULTS"/*.result 2>/dev/null | awk -v s="$1" '$1 == s { print "  - " $3 }' | sort; }
count() { names "$1" | grep -c .; }
PASS="$(count PASS)"; SKIP="$(count SKIP)"; FAIL="$(count FAIL)"
# A test that left no result was killed. That is a failure, never a smaller total.
LOST=""
for t in "${TESTS[@]}"; do [ -f "$RESULTS/$t.result" ] || { LOST="$LOST  - $t (no result)
"; FAIL=$((FAIL + 1)); }; done

if [ -n "$JUNIT" ]; then
    if ! python3 -I - "$RESULTS" "$JUNIT" "${TESTS[@]}" <<'PY'
import os, re, sys
from xml.sax.saxutils import escape, quoteattr
results, target, tests = sys.argv[1], sys.argv[2], sys.argv[3:]
cases, totals = [], {'FAIL': 0, 'SKIP': 0}
for test in tests:
    try:
        state, seconds, _ = open(os.path.join(results, test + '.result')).read().split()
    except OSError:
        state, seconds = 'FAIL', '0'
    try:
        text = open(os.path.join(results, test + '.out'), encoding='utf-8', errors='replace').read()[-20000:]
    except OSError:
        text = 'no result'
    text = escape(re.sub('[^\t\n\x20-\ud7ff\ue000-\ufffd]', '?', text))
    body = {'PASS': '', 'SKIP': f'<skipped/><system-out>{text}</system-out>',
            'FAIL': f'<failure message="test failed">{text}</failure>'}[state]
    if state in totals:
        totals[state] += 1
    cases.append(f'  <testcase classname="contract" name={quoteattr(test)} time="{seconds}">{body}</testcase>')
with open(target, 'w', encoding='utf-8') as fh:
    fh.write(f'<?xml version="1.0" encoding="UTF-8"?>\n<testsuite name="contract-tests" tests="{len(tests)}" '
             f'failures="{totals["FAIL"]}" skipped="{totals["SKIP"]}">\n' + '\n'.join(cases) + '\n</testsuite>\n')
PY
    then echo "FAIL: run-all: $JUNIT was not written" >&2; JUNIT=failed; fi
fi

echo
echo "Slowest tests:"
cat "$RESULTS"/*.result 2>/dev/null | sort -k2,2nr -k3 | awk 'NR <= 5 { printf "  %4ss  %s\n", $2, $3 }'
echo "============================================"
echo "  PASS: ${PASS}    FAIL: ${FAIL}    SKIP: ${SKIP}    in $((SECONDS - START))s, ${JOBS} at a time"
echo "============================================"
if [ "$SKIP" -gt 0 ]; then echo "Skipped tests:"; names SKIP; fi
if [ "$FAIL" -gt 0 ]; then echo "Failed tests:"; names FAIL; printf '%s' "$LOST"; exit 1; fi
[ "$JUNIT" != failed ] || exit 1
exit 0
