#!/usr/bin/env bash
# log-triage.sh — group log entries by signature, top 20 by count.
#
# Usage:
#   log-triage.sh <log-file> [<pattern>]
#
# Exits: 0 ok; 2 usage error or log file not found; 3 python3 is not available.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

LOG_FILE="${1:-}"
[ -n "$LOG_FILE" ] || m2_usage_error "usage: log-triage.sh <log-file> [<pattern>]"
PATTERN="${2:-}"

[ -f "$LOG_FILE" ] || m2_usage_error "file not found: $LOG_FILE"

if ! command -v python3 >/dev/null 2>&1; then
    m2_fail "python3 required"
    exit 3
fi

python3 -I - "$LOG_FILE" "$PATTERN" <<'PY'
import json
import re
import sys
from collections import defaultdict

path, pattern = sys.argv[1], sys.argv[2]

groups = defaultdict(lambda: {'count': 0, 'first': None, 'last': None, 'sample': ''})

# Normalize: replace numbers, paths, IDs with placeholders to compute signature.
def signature(line: str) -> str:
    s = re.sub(r'[0-9a-f]{8,}', 'HEX', line)
    s = re.sub(r'\d{2,}', 'N', s)
    s = re.sub(r'/\S+', '/PATH', s)
    s = re.sub(r'\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Z|a-z]{2,}\b', 'EMAIL', s)
    return s[:200]

with open(path, encoding='utf-8', errors='replace') as fh:
    for line in fh:
        if pattern and pattern not in line:
            continue
        sig = signature(line.strip())
        entry = groups[sig]
        entry['count'] += 1
        ts_match = re.match(r'\[([0-9T:\- ]+)\]', line)
        ts = ts_match.group(1) if ts_match else None
        if ts:
            entry['last'] = ts
            if entry['first'] is None:
                entry['first'] = ts
        if not entry['sample']:
            entry['sample'] = line.strip()[:300]

top = sorted(groups.items(), key=lambda kv: kv[1]['count'], reverse=True)[:20]

out = {
    'total_distinct_signatures': len(groups),
    'top_20': [
        {
            'signature': sig,
            'count': entry['count'],
            'first': entry['first'],
            'last': entry['last'],
            'sample': entry['sample'],
        }
        for sig, entry in top
    ],
}
print(json.dumps(out, indent=2))
PY
