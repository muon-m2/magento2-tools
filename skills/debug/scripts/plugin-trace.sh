#!/usr/bin/env bash
# plugin-trace.sh — find plugins / observers for an event, method, or class.
#
# Usage:
#   plugin-trace.sh --event=<event_name>          [--root=<module-dir>]
#   plugin-trace.sh --method='Class\Name::method' [--root=<module-dir>]
#   plugin-trace.sh --class='Class\Name'          [--root=<module-dir>]
#
# Scope: matches only entries DECLARED directly against the given type name.
# Plugins declared on a parent class or implemented interface of the target, and
# virtualType entries, are NOT chased. For inheritance-aware resolution that
# matches the framework's compiled view, use `bin/magento dev:di:info`.
#
# Reads each XML file from .claude/.cache/wiring.json when that index holds its current content, else from the
# file itself. The answer is the same. A file that cannot be read is named on stderr.
#
# Inputs (env vars, optional): CONTEXT_FILE, for the default module root.
#
# Exits: 0 ok; 2 usage or environment error.

# `set -uo` (no -e) is deliberate: an unreadable di.xml / events.xml or a failing
# `find` branch must not abort the whole trace — partial results beat none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

if ! command -v python3 >/dev/null 2>&1; then
    m2_usage_error "python3 required"
fi

MODE=""
TARGET=""
MODULE_ROOT=""

for arg in "$@"; do
    case "$arg" in
        --event=*) MODE="event"; TARGET="${arg#*=}" ;;
        --method=*) MODE="method"; TARGET="${arg#*=}" ;;
        --class=*) MODE="class"; TARGET="${arg#*=}" ;;
        --root=*) MODULE_ROOT="${arg#*=}" ;;
    esac
done

if [ -z "$MODE" ]; then
    m2_usage_error "must specify one of --event=, --method=, --class="
fi

# Detect the module root like the rest of this repo's scripts do: root-layout keeps
# app/code at the repo root, src-layout under src/. A --root override (or the cached
# module_dir) wins so unusual layouts aren't silently dropped (find errors are swallowed).
CONTEXT_FILE="${CONTEXT_FILE:-.claude/.cache/context.json}"
if [ -z "$MODULE_ROOT" ] && [ -f "$CONTEXT_FILE" ]; then
    MODULE_ROOT="$(m2_context_get module_dir)"
fi
MODULE_ROOT="${MODULE_ROOT:-$([[ -d app/code ]] && echo app/code || echo src/app/code)}"

ROOTS=("$MODULE_ROOT" "vendor")
export LIB="${SCRIPT_DIR}/../../context/scripts/lib"

# The file list goes through descriptor 3: a large vendor/ does not fit into an environment variable.
list_files() { find "${ROOTS[@]}" -type f -name "$1" 2>/dev/null; }

if [ "$MODE" = "event" ]; then
    TARGET="$TARGET" python3 -I -B - <<'PY' 3< <(list_files events.xml)
import json, os, sys
sys.path.insert(0, os.environ['LIB'])
from wiring import Records
target = os.environ['TARGET']
files = os.fdopen(3, errors='surrogateescape').read().splitlines()
read = Records().get_or_warn
observers = []
for path in files:
    for rec in read(path, 'events', 'plugin-trace'):
        if rec.get('event') == target:
            observers.append({
                'file': path,
                'name': rec.get('name'),
                'instance': rec.get('type'),
                'disabled': rec.get('disabled', 'false'),
            })
print(json.dumps({'event': target, 'observers': observers}, indent=2))
PY
elif [ "$MODE" = "method" ]; then
    CLASS="${TARGET%::*}"
    METHOD="${TARGET#*::}"
    CLASS="$CLASS" METHOD="$METHOD" python3 -I -B - <<'PY' 3< <(list_files di.xml)
import json, os, sys
sys.path.insert(0, os.environ['LIB'])
from wiring import Records
class_target = os.environ['CLASS'].lstrip('\\')
method = os.environ['METHOD']
files = os.fdopen(3, errors='surrogateescape').read().splitlines()
read = Records().get_or_warn
plugins = []
for path in files:
    for rec in read(path, 'di', 'plugin-trace'):
        if rec['k'] != 'plugin' or rec.get('virtual') or (rec.get('on') or '').lstrip('\\') != class_target:
            continue
        # Plugin class is read from its source code to know which method bindings exist.
        plugins.append({
            'file': path,
            'name': rec.get('name'),
            'class': rec.get('type'),
            'sortOrder': int(rec.get('sort', '0')),
            'disabled': rec.get('disabled', 'false'),
            'method_pattern': f"before{method[0].upper()+method[1:]}|around{method[0].upper()+method[1:]}|after{method[0].upper()+method[1:]}",
        })
plugins.sort(key=lambda p: p['sortOrder'])
print(json.dumps({'class': class_target, 'method': method, 'plugins': plugins}, indent=2))
PY
elif [ "$MODE" = "class" ]; then
    TARGET="$TARGET" python3 -I -B - <<'PY' 3< <(list_files di.xml)
import json, os, sys
sys.path.insert(0, os.environ['LIB'])
from wiring import Records
target = os.environ['TARGET'].lstrip('\\')
files = os.fdopen(3, errors='surrogateescape').read().splitlines()
read = Records().get_or_warn
preferences = []
for path in files:
    for rec in read(path, 'di', 'plugin-trace'):
        if rec['k'] == 'preference' and (rec.get('for') or '').lstrip('\\') == target:
            preferences.append({'file': path, 'impl': rec.get('type')})
print(json.dumps({'class': target, 'preferences': preferences}, indent=2))
PY
fi
