#!/usr/bin/env bash
# log-triage.sh — the most frequent entries of one log file, of any level, as JSON.
#
# Usage: log-triage.sh <log-file> [<pattern>] [--since=<ISO date>]
#
#   <pattern>   only entries that contain this text, also in the lines below the entry's first line
#
# Any text log works, also one that Magento did not write: then each line is an entry. Values in the text are
# replaced (EMAIL, ID, N, '…'), so a signature can be shown. For errors of all logs together use errors.sh.
#
# Exits: 0 ok; 2 usage error or log file not found; 3 python3 is not available.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

LOG_FILE="" PATTERN="" SINCE=""
for arg in "$@"; do
    case "$arg" in
        --since=*) SINCE="${arg#*=}" ;;
        --*) m2_usage_error "unknown argument '$arg', see --help" ;;
        *) if [ -z "$LOG_FILE" ]; then LOG_FILE="$arg"
           elif [ -z "$PATTERN" ]; then PATTERN="$arg"
           else m2_usage_error "one log file and one pattern per call"; fi ;;
    esac
done
[ -n "$LOG_FILE" ] || m2_usage_error "usage: log-triage.sh <log-file> [<pattern>] [--since=<ISO date>]"
[ -f "$LOG_FILE" ] || m2_usage_error "file not found: $LOG_FILE"

if ! command -v python3 >/dev/null 2>&1; then
    m2_fail "python3 required"
    exit 3
fi

python3 -I -B - "${SCRIPT_DIR}/../../context/scripts/lib" "$LOG_FILE" "$PATTERN" "$SINCE" <<'PY'
import json
import sys

sys.path.insert(0, sys.argv[1])
import magento_logs as logs  # noqa: E402

path, pattern, since_text = sys.argv[2:5]
since = logs.parse_ts(since_text) if since_text else None
if since_text and since is None:
    print('FAIL: log-triage: --since takes a date such as 2026-01-31 or 2026-01-31T10:00:00', file=sys.stderr)
    sys.exit(2)

groups = {}
beyond = undated = 0
log = logs.LogFile(path, 200 * 1024 * 1024)
try:
    for entry in log:
        if pattern and pattern not in entry.body():
            continue
        when = logs.parse_ts(entry.ts) if entry.ts else None
        if since and when is None:
            undated += 1
            continue
        if since and when < since:
            continue
        signature = '%s%s' % (entry.level + ': ' if entry.level else '', logs.normalise(entry.msg))
        if signature not in groups and len(groups) >= 20000:
            beyond += 1
            continue
        group = groups.setdefault(signature, {'signature': signature, 'count': 0, 'first': None, 'last': None})
        group['count'] += 1
        if when:
            stamp = when.isoformat()
            group['first'] = group['first'] or stamp
            group['last'] = stamp
except logs.Unreadable as exc:
    print('FAIL: log-triage: %s: %s' % (logs.clean(path), exc), file=sys.stderr)
    sys.exit(2)

print(json.dumps({
    'total_distinct_signatures': len(groups),
    'not_read': log.gap,
    'entries_without_time_left_out': undated,
    'entries_not_grouped': beyond,
    'top_20': sorted(groups.values(), key=lambda g: -g['count'])[:20],
}, indent=2, ensure_ascii=False))
PY
