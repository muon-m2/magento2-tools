#!/usr/bin/env bash
# compare-findings.sh — diff a re-run against its baseline and emit the closure document.
#
# `verification` has always been a required field on every finding that nothing ever executed.
# This is the run-level counterpart: re-audit, then diff by fingerprint so "we fixed it" is a
# measured claim rather than an optimistic one.
#
# Read-only with respect to the codebase: it reads two findings documents and writes a report.
# It never edits code — `audit` stays an auditor (see its Core Rules).
#
# Inputs (env vars):
#   BASELINE_JSON   findings document from BEFORE the remediation; default: the last audit of this
#                   target before CURRENT_JSON (findings-history.sh last)
#   CURRENT_JSON    findings document from the re-run AFTER it (required)
#   TARGET_MODULE   e.g. "Acme_OrderExport" (required)
#   TARGET_PATH     e.g. "app/code/Acme/OrderExport" (required)
#   SCOPE           module (default) | site | vendor
#   DOCS_ROOT       artifact root; default .docs
#   OUTPUT_DIR      default {DOCS_ROOT}/audits
#   WAIVERS_FILE    default {DOCS_ROOT}/findings/waivers.yml, or .claude/m2/waivers.yml when only
#                   that one exists
#   RUN_DATE        override the YYYY-MM-DD stamp (tests pin this)
#   SKILL_VERSION   default: the version in SKILL.md
#
# Output:
#   {OUTPUT_DIR}/{TARGET_MODULE}-closure-{date}.json   outputKind=closure
#   {OUTPUT_DIR}/{TARGET_MODULE}-closure-{date}.sarif
#   The next run of the day gets "-2"; the path written is printed on stderr.
#
# Buckets (keyed by fingerprint):
#   closed      in baseline, absent now
#   still_open  in baseline, present now
#   waived      suppressed by waivers.yml — never counted as closed
#   regressed   absent from baseline, present now — introduced by the remediation
#   skipped     raised by a scanner that could not be trusted on the re-run; NEVER closed
#   not_comparable  present now, but its dimension did not run or failed in the baseline: nobody knows
#               whether it is new
# The rules are in lib/closure.py. `comparison` in the document names the dimensions that differ.
#
# Exits: 0 ok; 1 an input could not be read while looking for the baseline; 2 usage or environment
#        error; 3 no BASELINE_JSON and no earlier audit; 4 the diff step failed or the document could not be
#        written. An input with an unsupported schemaVersion also ends in 4, logged as rc=3;
#        5 the document was written without the closure lists (audit-verdict.sh failed).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

CONTEXT_SCRIPTS="${SCRIPT_DIR}/../../context/scripts"

m2_require CURRENT_JSON
m2_require TARGET_MODULE
m2_require TARGET_PATH
[ -f "$CURRENT_JSON" ] || m2_usage_error "not found: $CURRENT_JSON"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

SCOPE="${SCOPE:-module}"
DOCS_ROOT="${DOCS_ROOT:-.docs}"

if [ -z "${BASELINE_JSON:-}" ]; then
    BASELINE_JSON="$(DOCS_ROOT="$DOCS_ROOT" bash "${SCRIPT_DIR}/findings-history.sh" last \
        --module="$TARGET_MODULE" --scope="$SCOPE" --before="$CURRENT_JSON")"
    last_rc=$?
    if [ "$last_rc" -eq 3 ]; then m2_fail "there is no earlier audit to compare with, name one in BASELINE_JSON"; fi
    [ "$last_rc" -eq 0 ] || exit "$last_rc"
    m2_info "baseline: $BASELINE_JSON"
fi
[ -f "$BASELINE_JSON" ] || m2_usage_error "not found: $BASELINE_JSON"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/audits}"
DATE="${RUN_DATE:-$(date -u +%Y-%m-%d)}"

EMIT_FINDINGS="${CONTEXT_SCRIPTS}/emit-findings.sh"
[ -f "$EMIT_FINDINGS" ] || m2_usage_error "emitter not found at $EMIT_FINDINGS"

SKILL_VERSION="${SKILL_VERSION:-$(m2_skill_version)}" || exit 2
CONTEXT_VERSION="$(m2_skill_version context)" || exit 2

# shellcheck source=lib/waived.sh
source "${SCRIPT_DIR}/lib/waived.sh"
WAIVED_FPS="$(audit_waived_fps "$DOCS_ROOT" "$DATE" --check-ignored)"

# The caller reads these after we return, so they must NOT live under a trap-cleaned dir.
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
FINDINGS_FILE="${TMP_DIR}/findings.json"
META_FILE="${TMP_DIR}/meta.json"
SCANNER_ERRORS_FILE="${TMP_DIR}/scanner_errors.json"

BASELINE_JSON="$BASELINE_JSON" CURRENT_JSON="$CURRENT_JSON" WAIVED_FPS="$WAIVED_FPS" \
FINDINGS_FILE="$FINDINGS_FILE" META_FILE="$META_FILE" SCANNER_ERRORS_FILE="$SCANNER_ERRORS_FILE" \
python3 -I -B "${SCRIPT_DIR}/lib/closure.py"

diff_rc=$?
if [ "$diff_rc" -ne 0 ] || [ ! -f "$FINDINGS_FILE" ]; then
    # Fatal on purpose: a partial or empty closure document would read as "everything closed".
    m2_fail "diff step failed (rc=$diff_rc)"
    exit 4
fi

export FINDINGS_FILE SCANNER_ERRORS_FILE META_FILE
export TARGET_MODULE TARGET_PATH SCOPE OUTPUT_DIR
export SKILL_NAME="audit"
export SKILL_VERSION
export OUTPUT_KIND="closure"
export SKILL_VERSIONS_JSON="[\"audit@${SKILL_VERSION}\",\"context@${CONTEXT_VERSION}\"]"

DATE="$DATE" BASENAME_KIND="closure" \
POST_JSON_HOOK="${SCRIPT_DIR}/audit-verdict.sh" \
    bash "$EMIT_FINDINGS"
