#!/usr/bin/env bash
# task-brief.sh — one page about a module for a subagent, so that it starts without reading the module.
#
# Usage: task-brief.sh <Vendor_Module | module-path> [<class>…] [--root=<magento-root>]
#
#   <class>  full name, short name or path inside the module: adds its file, public methods with lines,
#            tests and everything in XML that touches it
#
# Output: files, extension points the module adds, what other modules hang on it, who depends on it, and known
#   risks, each with file:line. Put the output into the brief of the subagent. An INCOMPLETE line names files
#   that could not be read. Updates .claude/.cache/wiring.json like wiring-query.sh, no other file is written.
#
# Inputs (env vars, optional): CONTEXT_FILE, for the Magento root.
# Exits: 0 ok; 1 printed, but INCOMPLETE; 2 usage or environment error, or no such module.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

ROOT="" TARGET="" CLASSES=()
for arg in "$@"; do
    case "$arg" in
        --root=*) ROOT="${arg#*=}" ;;
        -*)       m2_usage_error "unknown argument '$arg', see --help" ;;
        *)        if [ -z "$TARGET" ]; then TARGET="$arg"; else CLASSES+=("$arg"); fi ;;
    esac
done
m2_require TARGET "task-brief.sh <Vendor_Module | module-path> [<class>…]"
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

python3 -I -B "${SCRIPT_DIR}/lib/task_brief.py" "$ROOT" "$TARGET" ${CLASSES[@]+"${CLASSES[@]}"}
