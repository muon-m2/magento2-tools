#!/usr/bin/env bash
# coverage-gap.sh — find source classes without a corresponding test.
#
# Usage:
#   coverage-gap.sh <module-path>
#
# Emits JSON to stdout:
#   {
#     "module": "src/app/code/Acme/Catalog",
#     "untested": [
#       {"source": "Service/PriceCalculator.php", "expected_test": "Test/Unit/Service/PriceCalculatorTest.php", "type": "service"}
#     ]
#   }
#
# Exits: 0 ok; 2 usage error; 3 python3 not available.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

MODULE_PATH="${1:-}"
[ -n "$MODULE_PATH" ] || m2_usage_error "usage: coverage-gap.sh <module-path>"
[ -d "$MODULE_PATH" ] || m2_usage_error "not a directory: $MODULE_PATH"

if ! command -v python3 >/dev/null 2>&1; then
    m2_fail "python3 required"
    exit 3
fi

python3 -I - "$MODULE_PATH" <<'PY'
import json
import os
import sys

module_path = sys.argv[1].rstrip('/')

TYPE_DIRS = [
    ('Api', 'api'),
    ('Service', 'service'),
    ('Model/Resolver', 'resolver'),
    ('Model', 'model'),
    ('Plugin', 'plugin'),
    ('Observer', 'observer'),
    ('Cron', 'cron'),
    ('Queue', 'consumer'),
    ('Controller', 'controller'),
    ('ViewModel', 'viewmodel'),
    ('Block', 'block'),
]

untested = []
# os.walk recurses, so a nested type dir (e.g. Model/Resolver) is also walked when its parent
# (Model) is processed. TYPE_DIRS lists the more-specific dir first; `seen` keeps each source
# file classified once under that first match instead of being emitted twice with two types.
seen = set()

for subdir, kind in TYPE_DIRS:
    src_root = os.path.join(module_path, subdir)
    if not os.path.isdir(src_root):
        continue
    # The module's own Test/ is not in TYPE_DIRS. A directory of that name further down, such as
    # Controller/Adminhtml/Test, holds production classes.
    for root, dirs, files in os.walk(src_root):
        for name in files:
            if not name.endswith('.php'):
                continue
            full = os.path.join(root, name)
            if full in seen:
                continue
            seen.add(full)
            rel = os.path.relpath(full, module_path)
            base = name[:-4]
            test_rel = os.path.join('Test', 'Unit', os.path.relpath(root, module_path), base + 'Test.php')
            test_full = os.path.join(module_path, test_rel)
            if not os.path.exists(test_full):
                untested.append({
                    'source': rel,
                    'expected_test': test_rel,
                    'type': kind,
                })

print(json.dumps({'module': module_path, 'untested': untested}, indent=2))
PY
