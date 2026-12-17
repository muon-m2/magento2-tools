#!/usr/bin/env bash
# slow-query-parse.sh — parse MySQL slow log, group by signature.
#
# Usage:
#   slow-query-parse.sh <slow-log-path>
#
# Exits: 0 ok; 2 usage error, log file not found, or the file is no MySQL slow query log; 3 python3 is not available.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

LOG="${1:-}"
[ -n "$LOG" ] || m2_usage_error "usage: slow-query-parse.sh <slow-log-path>"
[ -f "$LOG" ] || m2_usage_error "file not found: $LOG"

if ! command -v python3 >/dev/null 2>&1; then
    m2_fail "python3 required"
    exit 3
fi

python3 -I - "$LOG" <<'PY'
import json
import re
import sys
from collections import defaultdict

path = sys.argv[1]

queries = []  # (query_time, query_text)
current = []
qtime = 0.0
in_entry = False    # the server writes a header of its own when it starts: that is not part of a query
is_slow_log = any_line = False

with open(path, encoding='utf-8', errors='replace') as fh:
    for line in fh:
        if line.strip():
            is_slow_log = is_slow_log or line.startswith('# Query_time') or line.rstrip().endswith('started with:')
            any_line = True
        if line.startswith('# Query_time'):
            in_entry = True
            current = []
            m = re.search(r'Query_time:\s*([0-9.]+)', line)
            if m:
                qtime = float(m.group(1))
        elif line.startswith('#') or not in_entry:
            continue
        elif line.strip().lower().startswith(('use ', 'set timestamp', '--')):
            continue
        elif line.strip().endswith(';'):
            current.append(line.strip())
            text = ' '.join(current)
            queries.append((qtime, text))
            current = []
            qtime = 0.0
            in_entry = False
        else:
            current.append(line.strip())

if any_line and not is_slow_log:
    print(f'FAIL: slow-query-parse: not a MySQL slow query log: {path}', file=sys.stderr)
    sys.exit(2)


def signature(q: str) -> str:
    s = re.sub(r"'[^']*'", "?", q)
    s = re.sub(r"\b\d+\b", "?", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s[:300]


groups = defaultdict(lambda: {'count': 0, 'total_time': 0.0, 'max_time': 0.0, 'sample': ''})

for qtime, text in queries:
    sig = signature(text)
    g = groups[sig]
    g['count'] += 1
    g['total_time'] += qtime
    g['max_time'] = max(g['max_time'], qtime)
    if not g['sample']:
        g['sample'] = text[:500]

top = sorted(groups.items(), key=lambda kv: kv[1]['total_time'], reverse=True)[:20]

out = {
    'total_distinct_queries': len(groups),
    'total_logged': len(queries),
    'top_20_by_total_time': [
        {
            'signature': sig,
            'count': g['count'],
            'total_time_seconds': round(g['total_time'], 3),
            'avg_time_seconds': round(g['total_time'] / g['count'], 3) if g['count'] else 0,
            'max_time_seconds': round(g['max_time'], 3),
            'sample': g['sample'],
        }
        for sig, g in top
    ],
}
print(json.dumps(out, indent=2))
PY
