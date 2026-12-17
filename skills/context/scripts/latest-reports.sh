#!/usr/bin/env bash
# latest-reports.sh — list the findings documents in a directory, newest first, without superseded ones.
#
# Runs of one day stay side by side as name.json, name-2.json … name-10.json, so neither "the file of
# today" nor the order of the names finds the newest one.
#
# Usage:
#   latest-reports.sh [--kind=<outputKind,…>] [--not-kind=<outputKind,…>]
#                     [--module=<Vendor>_<Module>] [--scope=<scope>] <dir>
#
#   --module   only reports on that module (scope module or diff)
#   --scope    only reports with that scope, e.g. site
#
# Output: one path per line, newest first. Two reports are runs of the same thing when skill,
#   outputKind, module, scope, mode and diffRef agree; only the newer one is listed. "Newer" is runAt,
#   then the date and the run number in the name. An empty file belongs to a run that has not finished
#   and is left out. A file that is not a findings document is listed last, and only without a filter,
#   so that the caller can report it.
#
# Exits: 0 ok, also when nothing matches; 2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

KIND="" NOT_KIND="" MODULE="" SCOPE="" DIR=""
for arg in "$@"; do
    case "$arg" in
        --kind=*)     KIND="${arg#*=}" ;;
        --not-kind=*) NOT_KIND="${arg#*=}" ;;
        --module=*)   MODULE="${arg#*=}" ;;
        --scope=*)    SCOPE="${arg#*=}" ;;
        -*)           m2_usage_error "unknown argument '$arg'" ;;
        *)            DIR="$arg" ;;
    esac
done
m2_require DIR "usage: latest-reports.sh [--kind=…] [--module=…] [--scope=…] <dir>"
[ -d "$DIR" ] || m2_usage_error "directory not found: $DIR"
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

python3 -I - "$DIR" "$KIND" "$NOT_KIND" "$MODULE" "$SCOPE" <<'PY'
import glob
import json
import os
import re
import sys

directory, kind, not_kind, module, scope = sys.argv[1:6]
kinds, not_kinds = (set(filter(None, v.split(','))) for v in (kind, not_kind))

entries, unreadable = [], []
for path in sorted(glob.glob(os.path.join(glob.escape(directory), '*.json'))):
    if os.path.getsize(path) == 0:
        continue
    try:
        with open(path, encoding='utf-8') as fh:
            doc = json.load(fh)
    except (OSError, ValueError):
        doc = None
    if not isinstance(doc, dict) or not doc.get('skill'):
        unreadable.append(path)
        continue
    target = doc.get('target') if isinstance(doc.get('target'), dict) else {}
    doc_kind, doc_scope = doc.get('outputKind'), target.get('scope') or 'module'
    if (kinds and doc_kind not in kinds) or doc_kind in not_kinds or (scope and doc_scope != scope):
        continue
    if module and (target.get('module') != module or doc_scope not in ('module', 'diff')):
        continue
    stem = os.path.splitext(os.path.basename(path))[0]
    m = re.search(r'-(\d{4}-\d{2}-\d{2})(?:-(\d+))?$', stem)
    age = (str(doc.get('runAt') or ''), m.group(1) if m else '', int(m.group(2) or 1) if m else 0)
    # A document that does not say what it is about is never taken for a run of another one.
    same = (doc['skill'], doc_kind, target.get('module') or path, doc_scope, doc.get('mode'), target.get('diffRef'))
    entries.append((age, path, json.dumps(same)))

entries.sort(reverse=True)
listed = set()
for _age, path, same in entries:
    if same not in listed:
        listed.add(same)
        print(path)
if not (kinds or module or scope):
    for path in unreadable:
        print(path)
PY
