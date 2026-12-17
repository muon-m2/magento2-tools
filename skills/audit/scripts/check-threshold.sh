#!/usr/bin/env bash
# check-threshold.sh — does a saved audit stay below a severity? For a CI job and for `--fail-on`.
#
# It reads the saved JSON and runs no scan, so it needs no Claude and no Magento.
#
# Usage: check-threshold.sh --fail-on=critical|high|medium|low|info [--new-only] [--baseline=<audit.json>]
#                           [--require=<dimension,…>] <audit.json | directory>
#
#   <directory>   the one audit report in it. Several targets in one directory are a usage error
#   --new-only    count only findings that the last audit of the same target did not have, or had with a
#                 lower severity. Without an earlier audit every finding counts
#   --baseline    compare with this report instead; implies --new-only
#   --require     the dimensions that must have a result. Default for an audit: review,security,
#                 perf-audit,lint. Pass the shorter list when the audit left one out on purpose
#
# Inputs (env vars):
#   DOCS_ROOT     default: .docs. Where the earlier audits and the waivers are
#   WAIVERS_FILE  default: as in compare-findings.sh. A waived finding does not count, and is named
#
# Output: the first line is "AUDIT GATE: PASS|FAIL|UNKNOWN (exit N): reason". Then the findings that
#   count, each FAILED CHECK, and each check that did NOT run because its tool is missing.
#
# Exits: 0 nothing at that severity or above, and no scanner failed; 1 findings at that severity or
#        above; 2 usage or environment error, also when there is no report; 3 unknown: the report is not
#        readable, a scanner failed, or a required dimension has no result.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"
# shellcheck source=lib/waived.sh
source "${SCRIPT_DIR}/lib/waived.sh"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

LEVEL="" NEW_ONLY=0 BASELINE="" REQUIRE=default REPORT=""
for arg in "$@"; do
    case "$arg" in
        --fail-on=*)  LEVEL="${arg#*=}" ;;
        --new-only)   NEW_ONLY=1 ;;
        --baseline=*) BASELINE="${arg#*=}"; NEW_ONLY=1
                      [ -f "$BASELINE" ] || m2_usage_error "baseline not found: $BASELINE" ;;
        --require=*)  REQUIRE="${arg#*=}" ;;
        -*)           m2_usage_error "unknown argument '$arg'" ;;
        *)            [ -z "$REPORT" ] || m2_usage_error "name one report, got also '$arg'"
                      REPORT="$arg" ;;
    esac
done
case "$LEVEL" in
    critical|high|medium|low|info) ;;
    *) m2_usage_error "--fail-on must be critical, high, medium, low or info, got '$LEVEL'" ;;
esac
m2_require REPORT "the saved audit JSON, or its directory"

if [ -d "$REPORT" ]; then
    FOUND="$(bash "${SCRIPT_DIR}/../../context/scripts/latest-reports.sh" --kind=audit "$REPORT")" || exit 2
    [ -n "$FOUND" ] || m2_usage_error "no audit report in $REPORT"
    [ "$(printf '%s\n' "$FOUND" | wc -l)" -eq 1 ] \
        || m2_usage_error "$REPORT holds audits of several targets, name one file"
    REPORT="$FOUND"
fi
[ -f "$REPORT" ] || m2_usage_error "not found: $REPORT"

DOCS_ROOT="${DOCS_ROOT:-.docs}"
WAIVED_FPS="$(audit_waived_fps "$DOCS_ROOT" "$(date -u +%Y-%m-%d)")" \
python3 -I -B "${SCRIPT_DIR}/lib/threshold.py" "$REPORT" "$LEVEL" "$NEW_ONLY" "$BASELINE" "$REQUIRE" "$DOCS_ROOT"
