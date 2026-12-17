#!/usr/bin/env bash
# di-walk.sh — find DI preferences, plugins, argument bindings for a type.
#
# Usage:
#   di-walk.sh <fqcn> [--root=<module-dir>]
#
# Scope: lists DECLARED preferences/plugins/argument-bindings whose <preference for>
# / <type name> matches <fqcn> exactly. It does NOT resolve plugins inherited from
# parent classes or implemented interfaces, and does NOT expand virtualType entries.
# For authoritative inheritance-aware resolution use `bin/magento dev:di:info`.
#
# Reads each XML file from .claude/.cache/wiring.json when that index holds its current content, else from the
# file itself. The answer is the same. A file that cannot be read is named on stderr.
#
# Inputs (env vars, optional): CONTEXT_FILE, for the default module root.
#
# Exits: 0 ok; 2 usage or environment error.

# `set -uo` (no -e) is deliberate: a single unreadable di.xml or a failing `find`
# branch must not abort the whole walk — partial results are more useful than none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

# Detect the module root like the rest of this repo's scripts do: root-layout
# projects keep app/code at the repo root, src-layout projects under src/. A
# --root override (or the cached module_dir) takes precedence so callers on an
# unusual layout aren't silently dropped.
MODULE_ROOT=""
for arg in "$@"; do
    case "$arg" in
        --root=*) MODULE_ROOT="${arg#*=}" ;;
    esac
done

FQCN="${1:-}"
[ -n "$FQCN" ] || m2_usage_error "usage: di-walk.sh <fqcn> [--root=<module-dir>]"

CONTEXT_FILE="${CONTEXT_FILE:-.claude/.cache/context.json}"
if [ -z "$MODULE_ROOT" ] && [ -f "$CONTEXT_FILE" ] && command -v python3 >/dev/null 2>&1; then
    MODULE_ROOT="$(m2_context_get module_dir)"
fi
MODULE_ROOT="${MODULE_ROOT:-$([[ -d app/code ]] && echo app/code || echo src/app/code)}"

ROOTS=("$MODULE_ROOT" "vendor")

if ! command -v python3 >/dev/null 2>&1; then
    m2_usage_error "python3 required"
fi

# Collect candidate di.xml paths. Only search roots that exist so a missing
# vendor/ (or src-vs-root mismatch) degrades gracefully instead of erroring out.
EXISTING_ROOTS=()
for r in "${ROOTS[@]}"; do
    [ -d "$r" ] && EXISTING_ROOTS+=("$r")
done
if [ "${#EXISTING_ROOTS[@]}" -eq 0 ]; then
    m2_usage_error "no DI roots found (looked in: ${ROOTS[*]})"
fi

# The list goes through descriptor 3: a large vendor/ does not fit into an environment variable.
FQCN="$FQCN" LIB="${SCRIPT_DIR}/../../context/scripts/lib" python3 -I -B - <<'PY' \
    3< <(find "${EXISTING_ROOTS[@]}" -type f -name 'di.xml' 2>/dev/null)
import json
import os
import sys

sys.path.insert(0, os.environ['LIB'])
from wiring import Records  # noqa: E402

fqcn = os.environ['FQCN']
files = os.fdopen(3, errors='surrogateescape').read().splitlines()
read = Records().get_or_warn

preferences = []
plugins = []
args = []


def normalize(s: str) -> str:
    return s.lstrip('\\').strip() if s else s


target = normalize(fqcn)

for path in files:
    for rec in read(path, 'di', 'di-walk'):
        kind = rec['k']
        if kind == 'preference' and normalize(rec.get('for') or '') == target:
            preferences.append({'file': path, 'impl': rec.get('type')})
        if rec.get('virtual') or normalize(rec.get('on') or '') != target:
            continue
        if kind == 'plugin':
            plugins.append({
                'file': path,
                'name': rec.get('name'),
                'class': rec.get('type'),
                'sortOrder': int(rec.get('sort', '0')),
                'disabled': rec.get('disabled', 'false'),
            })
        if kind == 'arg':
            args.append({
                'file': path,
                'arg': rec.get('name'),
                'type': rec.get('xsi'),
                'value': rec['value'],
            })

plugins.sort(key=lambda p: (p['sortOrder'], p['name'] or ''))

print(json.dumps({
    'target': fqcn,
    'scope': ('declared entries matching this exact type only; '
              'plugins on parent classes/interfaces and virtualType expansion '
              'are NOT resolved — use bin/magento dev:di:info for those'),
    'preferences': preferences,
    'plugins': plugins,
    'argument_overrides': args,
}, indent=2))
PY
