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
# It looks at every class of the module except its own Test/. A file that only declares an interface needs no test.
# A setup patch counts as tested with a test below Test/Integration/ or Test/Unit/. `type` follows the directory;
# it is "other" for one that has no type of its own.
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
import re
import sys

module_path = sys.argv[1].rstrip('/')

# The more specific directory first: the first match gives the type.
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
    ('Console', 'command'),
    ('Ui', 'ui'),
    ('Setup', 'setup'),
    ('Helper', 'helper'),
]
# Directories of the module itself that hold no classes to test. One of these names further down, such as
# Controller/Adminhtml/Test, holds production classes.
SKIP = {'Test', 'etc', 'view', 'i18n', 'vendor', 'node_modules'}
DECLARES = re.compile(r'^[ \t]*(?:(?:abstract|final|readonly)[ \t]+)*(class|trait|enum|interface)[ \t]+\w', re.M)


def only_interface(path):
    with open(path, encoding='utf-8', errors='replace') as fh:
        return set(DECLARES.findall(fh.read())) == {'interface'}


def kind_of(folder):
    return next((kind for name, kind in TYPE_DIRS if (folder + '/').startswith(name + '/')), 'other')


untested = []
for root, dirs, files in os.walk(module_path):
    top = root == module_path
    dirs[:] = sorted(d for d in dirs if not d.startswith('.') and not (top and d in SKIP))
    if top:
        continue  # registration.php and tool configuration
    folder = os.path.relpath(root, module_path)
    for name in sorted(files):
        if not name.endswith('.php') or only_interface(os.path.join(root, name)):
            continue
        kind = kind_of(folder)
        places = [os.path.join('Test', suite, folder, name[:-4] + 'Test.php')
                  for suite in (('Integration', 'Unit') if kind == 'setup' else ('Unit',))]
        if not any(os.path.exists(os.path.join(module_path, p)) for p in places):
            untested.append({
                'source': os.path.join(folder, name),
                'expected_test': places[0],
                'type': kind,
            })

print(json.dumps({'module': module_path, 'untested': untested}, indent=2))
PY
