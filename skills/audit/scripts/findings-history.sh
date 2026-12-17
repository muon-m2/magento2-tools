#!/usr/bin/env bash
# findings-history.sh — the record of all audits: one line per audit, the last one, and the trend.
#
# Usage:
#   findings-history.sh add <audit.json>      adds the audit to the history (consolidate.sh does this)
#   findings-history.sh last --module=<Vendor>_<Module> [--scope=module|site] [--before=<audit.json>]
#                                             prints the path of the newest audit, or of the newest one
#                                             before that report. Its dimensions are on stderr
#   findings-history.sh trend --module=<Vendor>_<Module> [--scope=module|site] [--limit=5]
#                                             prints a Markdown table for the audit report
#
# Inputs (env vars):
#   DOCS_ROOT   default: .docs. The history is {DOCS_ROOT}/findings/history.jsonl; `last` also looks
#               at the reports in {DOCS_ROOT}/audits, which finds audits from before the history.
#
# Writes are locked. A broken line is left out with a warning. Fields: references/findings-history.md.
#
# Exits: 0 ok; 1 a file could not be read or written; 2 usage or environment error; 3 last: there is
#        no earlier audit.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"
# shellcheck source=lib/waived.sh
source "${SCRIPT_DIR}/lib/waived.sh"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

COMMAND="${1:-}"
case "$COMMAND" in
    add|last|trend) shift ;;
    *) m2_usage_error "name a command: add, last or trend" ;;
esac

DOCS_ROOT="${DOCS_ROOT:-.docs}"
REPORT="" MODULE="" SCOPE=module LIMIT=5 BEFORE=""
for arg in "$@"; do
    case "$COMMAND $arg" in
        'last --module='*|'trend --module='*) MODULE="${arg#*=}" ;;
        'last --scope='*|'trend --scope='*)   SCOPE="${arg#*=}" ;;
        'last --before='*)                    BEFORE="${arg#*=}" ;;
        'trend --limit='*)                    LIMIT="${arg#*=}" ;;
        *' -'*)                               m2_usage_error "$COMMAND: unexpected option $arg" ;;
        add*)                                 REPORT="$arg" ;;
        *)                                    m2_usage_error "$COMMAND: unexpected argument $arg" ;;
    esac
done
case "$LIMIT" in ''|*[!0-9]*|0*) m2_usage_error "--limit must be a number above 0" ;; esac

export WAIVED_FPS=""
if [ "$COMMAND" = add ]; then
    m2_require REPORT "add <audit.json>"
    [ -f "$REPORT" ] || m2_usage_error "not found: $REPORT"
    WAIVED_FPS="$(audit_waived_fps "$DOCS_ROOT" "$(date -u +%Y-%m-%d)")"
else
    m2_require MODULE "--module=<Vendor>_<Module>"
    if [ -n "$BEFORE" ] && [ ! -f "$BEFORE" ]; then m2_usage_error "not found: $BEFORE"; fi
    REPORT="$BEFORE"
fi

python3 -I -B "${SCRIPT_DIR}/lib/history.py" "$COMMAND" "$DOCS_ROOT" "$REPORT" "$MODULE" "$SCOPE" "$LIMIT"
