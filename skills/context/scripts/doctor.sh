#!/usr/bin/env bash
# doctor.sh — one page about the setup of this plugin in a project: what works, what is missing and what to do.
#
# Usage: doctor.sh [--json] [--baseline | --check]
#
#   --json      print the page as one JSON document
#   --baseline  accept the problems of now: write them to .claude/m2/doctor-baseline.json
#   --check     for CI: exit 1 when there is a problem that is not in that file. No file means no known problem
#
# Run it from the project root. It looks at the plugin, the runner, every tool, the context cache, .claude/m2.json,
# .claude/m2/ and the hooks, which it starts with sample input in a temporary folder. It changes nothing in the
# project, except the one file of --baseline. It also leaves the context cache as it is.
#
# A "problem" makes results worse or stops a skill. A "note" is for information and never fails --check.
# A problem from the baseline stays on the page, marked as known.
#
# Inputs (env vars): M2_CHECK_TIMEOUT  seconds per command (default: 60)
#                    M2_MAGENTO_ROOT, M2_PHP_CONTAINER, M2_CACHE_TTL: see resolve-context.sh
# Exits: 0 the page is printed, also with problems; 1 with --check: a new problem; 2 usage or environment
#        error, also when the project could not be examined or the baseline is broken.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

FORMAT=text
MODE=show
for arg in "$@"; do
    case "$arg" in
        --json) FORMAT=json ;;
        --baseline|--check)
            [ "$MODE" = show ] || m2_usage_error "--baseline and --check do not go together"
            MODE="${arg#--}" ;;
        *) m2_usage_error "unknown argument '$arg', see --help" ;;
    esac
done
VERSION="$(m2_plugin_version)" || VERSION=unknown

if ! command -v python3 >/dev/null 2>&1; then
    # Everything else here needs python3, so this is the whole page.
    TEXT="python3 is not on the PATH. Most scripts of this plugin stop without it, and both hooks do nothing."
    FIX="Install Python 3 with the package manager of your system, then run this again."
    if [ "$FORMAT" = json ]; then
        printf '{"schemaVersion":"1.0","pluginVersion":"%s","complete":false,"problems":[{"id":"tool.python3","text":"%s","fix":"%s"}]}\n' \
            "$VERSION" "$TEXT" "$FIX"
    else
        printf 'magento2-tools %s\n\nPROBLEM  %s\n         -> %s\n\nNothing else was checked.\n' "$VERSION" "$TEXT" "$FIX"
    fi
    if [ "$MODE" = show ]; then exit 0; fi
    m2_usage_error "--${MODE} needs python3"
fi

python3 -I -B "${SCRIPT_DIR}/lib/doctor.py" "${SCRIPT_DIR}/../../.." "$VERSION" "$FORMAT" "$MODE"
