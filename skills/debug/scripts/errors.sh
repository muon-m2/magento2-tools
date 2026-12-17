#!/usr/bin/env bash
# errors.sh — which errors a Magento store has: equal ones grouped, counted and mapped to module and code.
#
# Usage: errors.sh [--since=<30m|24h|7d|date>] [--module=Vendor_Module] [--limit=<groups, default 10, 0 = all>]
#          [--sort=count|newest] [--format=markdown|json] [--root=<magento-root>] [--max-mb=<n, default 200>]
#
# Reads var/log, also rotated and .gz files, and var/report. Takes entries of level ERROR and above and all
# of exception.log.
#
# Output: per group the count, the exception with its message, the first stack frame in project code with its
#   module and wiring, first and last time, and the next step. Values in a message are replaced: EMAIL, IP, URL,
#   PATH, ID, N, '…'. Context arrays and stack trace arguments are never printed. What was not read is listed.
#   The count is that of the file kind with most entries, because debug.log and var/report repeat the others.
#
# Writes nothing. The saved wiring index is used when there is one.
#
# Inputs (env vars, optional): CONTEXT_FILE, for the Magento root.
# Exits: 0 everything was read; 1 answered, but something was not read or there was nothing to read;
#   2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

SINCE="" MODULE="" LIMIT=10 SORT=count FORMAT=markdown ROOT="" MAX_MB=200
for arg in "$@"; do
    case "$arg" in
        --since=*)  SINCE="${arg#*=}" ;;
        --module=*) MODULE="${arg#*=}" ;;
        --limit=*)  LIMIT="${arg#*=}" ;;
        --sort=*)   SORT="${arg#*=}" ;;
        --format=*) FORMAT="${arg#*=}" ;;
        --root=*)   ROOT="${arg#*=}" ;;
        --max-mb=*) MAX_MB="${arg#*=}" ;;
        *)          m2_usage_error "unknown argument '$arg', see --help" ;;
    esac
done
case "$LIMIT" in ''|*[!0-9]*) m2_usage_error "--limit takes a number" ;; esac
case "$MAX_MB" in ''|*[!0-9]*|0) m2_usage_error "--max-mb takes a number above 0" ;; esac
case "$SORT" in count|newest) ;; *) m2_usage_error "--sort takes count or newest" ;; esac
case "$FORMAT" in markdown|json) ;; *) m2_usage_error "--format takes markdown or json" ;; esac
case "$MODULE" in
    '') ;;
    *[!A-Za-z0-9_]*|_*|*_) m2_usage_error "--module takes one Vendor_Module" ;;
    *_*) ;;
    *) m2_usage_error "--module takes one Vendor_Module" ;;
esac
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

python3 -I -B "${SCRIPT_DIR}/lib/errors.py" "${SCRIPT_DIR}/../../context/scripts/lib" \
    "$SINCE" "$MODULE" "$LIMIT" "$SORT" "$FORMAT" "$ROOT" "$MAX_MB"
