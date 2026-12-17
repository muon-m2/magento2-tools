#!/usr/bin/env bash
# build-wiring.sh — build or update the index of the project's wiring XML, .claude/.cache/wiring.json.
#
# Usage: build-wiring.sh [--root=<magento-root>] [--check] [--no-cache]
#
#   --check     write nothing, only say whether the saved index matches the files
#   --no-cache  read every file again
#
# Nobody has to call it first: wiring-query.sh and task-brief.sh update the index themselves.
# Holds preferences, plugins, virtual types, arguments, observers, REST and page routes, cron jobs, tables,
# queue and layout declarations with file, line, area and module, and the module load order.
#
# Output: the counts, then one "not fully read" line for each file that could not be used.
# Inputs (env vars, optional): CONTEXT_FILE, for the Magento root.
# Exits: 0 ok; 1 with --check, the index is missing or old; 2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

ROOT="" CHECK=0 REBUILD=0
for arg in "$@"; do
    case "$arg" in
        --root=*)   ROOT="${arg#*=}" ;;
        --check)    CHECK=1 ;;
        --no-cache) REBUILD=1 ;;
        *)          m2_usage_error "unknown argument '$arg', see --help" ;;
    esac
done
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

python3 -I -B - "${SCRIPT_DIR}/lib" "$ROOT" "$CHECK" "$REBUILD" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
import wiring  # noqa: E402
from wiring_query import clean  # noqa: E402

root, check, rebuild = sys.argv[2], sys.argv[3] == '1', sys.argv[4] == '1'
sys.stdout.reconfigure(encoding='utf-8', errors='backslashreplace')
doc = wiring.refresh(root or None, rebuild=rebuild, write=not check)
if doc is None:
    print('FAIL: build-wiring: no Magento root here, pass --root=<dir>', file=sys.stderr)
    sys.exit(2)
records = sum(len(e['records']) for e in doc['files'].values())
print('%s: %d files, %d declarations, %d modules, %d files changed' % (
    ('fresh' if doc['fresh'] else 'old or missing') if check else wiring.INDEX_PATH,
    len(doc['files']), records, len(doc['modules']), doc['changed']))
for p in doc['problems']:
    print('not fully read: %s: %s%s' % (clean(p['path'], 300), clean(p['reason']), ' (%s)' % p['skip'] if 'skip' in p else ''))
sys.exit(1 if check and not doc['fresh'] else 0)
PY
