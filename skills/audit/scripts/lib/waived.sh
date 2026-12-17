#!/usr/bin/env bash
# waived.sh — the waivers of a project as a list of fingerprints. Source it, do not run it.
#
#   audit_waived_fps <docs-root> <YYYY-MM-DD> [--check-ignored]
#       prints the fingerprints that an unexpired waiver suppresses, one per line. WAIVERS_FILE names
#       another file. --check-ignored also warns when git ignores the file.
#
# Expiry and the choice of the file live in context/scripts/waivers-lib.sh. Call it in $( ), so that the
# arrays of that library stay out of the caller.

_AUDIT_CONTEXT_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../context/scripts" && pwd)"

audit_waived_fps() {
    local root="$1" day="$2" file="${WAIVERS_FILE:-}" fp
    # shellcheck source=../../../context/scripts/waivers-lib.sh
    source "${_AUDIT_CONTEXT_SCRIPTS}/waivers-lib.sh"
    [ -n "$file" ] || file="$(waivers_default_file "$root")"
    [ -f "$file" ] || return 0
    waivers_load "$file"
    if [ "${3:-}" = --check-ignored ]; then waivers_check_ignored "$file" >&2; fi
    for fp in "${!WAIVER_VERDICT[@]}"; do
        if [ "$(waivers_status "$fp" "$day")" = active ]; then printf '%s\n' "$fp"; fi
    done
}
