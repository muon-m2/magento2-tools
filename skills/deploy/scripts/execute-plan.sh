#!/usr/bin/env bash
# execute-plan.sh — run a deploy plan step by step, log each result.
#
# Inputs (env vars):
#   PLAN_FILE     Path to a text file with one shell command per non-blank, non-comment line.
#   OUTPUT_FILE   Where to append per-step JSON results.
#
# Behaviour:
#   - Runs each command in order, with stdin from /dev/null — a step that reads stdin (e.g.
#     `docker compose exec -T`) must not be able to consume the rest of the plan.
#   - Captures exit code, stdout (head 1000 chars), stderr (head 1000 chars), duration.
#   - On non-zero exit: stops and exits non-zero — caller should invoke rollback.
#
# Output format (line per step):
#   {"step":1,"command":"...","exit":0,"duration_ms":N,"stdout":"...","stderr":"..."}
#
# Exits: 0 every step succeeded; 2 PLAN_FILE is missing or holds no step; otherwise the exit code of the step
#   that failed.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

m2_require PLAN_FILE
[ -r "$PLAN_FILE" ] || m2_usage_error "plan file not found: $PLAN_FILE"
OUTPUT_FILE="${OUTPUT_FILE:-/dev/null}"

# Portable epoch-milliseconds. GNU `date +%s%3N` is not supported on BSD/macOS date (no %N),
# where it would emit a non-numeric string and corrupt the duration arithmetic. Fall back to
# python3, then to whole-second precision.
now_ms() {
    local t
    t="$(date +%s%3N 2>/dev/null)"
    if [[ "$t" =~ ^[0-9]+$ ]]; then
        printf '%s' "$t"
    elif command -v python3 >/dev/null 2>&1; then
        python3 -I -c 'import time; print(int(time.time()*1000))'
    else
        printf '%s000' "$(date +%s)"
    fi
}

# json_text — stdin as the inside of a JSON string, on one line. No control character is valid there: a tab
# or the colour codes of bin/magento made the log unreadable. Backslashes go BEFORE quotes (DEP-6).
json_text() {
    LC_ALL=C tr '\000-\037\177' ' ' | LC_ALL=C sed 's/\\/\\\\/g; s/"/\\"/g'
}
# json_head <file> — its first 1000 bytes. The limit can cut a character in half: iconv drops the rest of it.
json_head() {
    if command -v iconv >/dev/null 2>&1; then
        head -c 1000 "$1" | iconv -c -f UTF-8 -t UTF-8 2>/dev/null | json_text
    else
        head -c 1000 "$1" | json_text
    fi
}

: > "$OUTPUT_FILE"
n=0

# The test of $line: `read` fails on a last line without a newline, but that line is a step.
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
        ''|'#'*) continue ;;
    esac
    n=$((n + 1))
    start_ms="$(now_ms)"
    out_file="$(mktemp)"; err_file="$(mktemp)"
    # Each step gets an empty stdin. Inheriting the loop's stdin meant inheriting the PLAN FILE:
    # `docker compose exec -T` (the default Docker {ctx.runner}) reads stdin, so the first runner step
    # drained every remaining plan line, the next `read` hit EOF, and the plan ended "completed 1
    # steps" with exit 0 — setup:upgrade, cache:flush and everything after them silently skipped.
    bash -c "$line" >"$out_file" 2>"$err_file" </dev/null
    exit_code=$?
    end_ms="$(now_ms)"
    duration=$((end_ms - start_ms))
    stdout="$(json_head "$out_file")"
    stderr="$(json_head "$err_file")"
    rm -f "$out_file" "$err_file"
    cmd_esc="$(printf '%s' "$line" | json_text)"
    json=$(printf '{"step":%d,"command":"%s","exit":%d,"duration_ms":%d,"stdout":"%s","stderr":"%s"}' \
        "$n" "$cmd_esc" "$exit_code" "$duration" "$stdout" "$stderr")
    echo "$json" | tee -a "$OUTPUT_FILE"
    if [ "$exit_code" -ne 0 ]; then
        m2_fail "step $n exited $exit_code — stopping"
        exit "$exit_code"
    fi
done < "$PLAN_FILE"

[ "$n" -gt 0 ] || m2_usage_error "no step in $PLAN_FILE, nothing was run"
m2_info "completed $n steps"
