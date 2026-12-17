#!/usr/bin/env bash
# build-findings.sh — aggregate marketplace readiness checker outputs into one findings
# document (skill-labelled as marketplace, output kind "marketplace").
# Thin wrapper over the shared engine context/scripts/findings-lib.sh.
#
# Inputs (env vars):
#   TARGET_MODULE       e.g. "Acme_OrderExport"
#   TARGET_PATH         e.g. "src/app/code/Acme/OrderExport". Must be a directory.
#   SCOPE               only "module" (the default): the checks cover one module
#   DOCS_ROOT           default: .docs — project-root artifact dir ({ctx.docs_root}).
#   OUTPUT_DIR          default: {DOCS_ROOT}/marketplace
#   SKILL_VERSION       default: the version in SKILL.md
#   EQP_FINDINGS_FILE   optional: path to a JSON array of EQP static findings produced by
#                       security's EQP pass (SKILL.md Phase 2.2). When set and
#                       readable, those findings are merged into the combined findings list.
#   PRIVATE_PACKAGE     default: 0 — "1" for a private (non-Marketplace) package: missing MFTF is info, not medium.
#
# Output:
#   Writes {OUTPUT_DIR}/{TARGET_MODULE}-readiness-{YYYY-MM-DD}.json + .sarif. Stdout echoes JSON.
#
# Exits: 0 ok; 2 usage or environment error; 4 the findings document could not be written;
#   5 it was written without the readiness score and verdict (compute-readiness-score.sh failed).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

SCOPE="${SCOPE:-module}"
[ "$SCOPE" = "module" ] || m2_usage_error "SCOPE=$SCOPE is not supported: the readiness checks cover one module"
m2_require TARGET_PATH
# A document without findings would score 100 and read as ready for submission.
[ -d "$TARGET_PATH" ] || m2_usage_error "module directory not found: $TARGET_PATH"
DOCS_ROOT="${DOCS_ROOT:-.docs}"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/marketplace}"
SKILL_VERSION="${SKILL_VERSION:-$(m2_skill_version)}" || exit 2
EQP_FINDINGS_FILE="${EQP_FINDINGS_FILE:-}"

# shellcheck source=../../context/scripts/findings-lib.sh
source "${SCRIPT_DIR}/../../context/scripts/findings-lib.sh"

findings_init
findings_scan check-readiness "${SCRIPT_DIR}/check-readiness.sh" || true

# The delegated security EQP findings (SKILL.md Phase 2.2) are merged in
# when EQP_FINDINGS_FILE is provided. The readiness score/verdict is injected between
# JSON and SARIF by the POST_JSON_HOOK.
EXTRA=()
if [ -n "$EQP_FINDINGS_FILE" ] && [ -f "$EQP_FINDINGS_FILE" ]; then
    EXTRA+=("$EQP_FINDINGS_FILE")
fi

SKILL_NAME="marketplace"
OUTPUT_KIND="marketplace"
BASENAME_KIND="readiness"
POST_JSON_HOOK="${SCRIPT_DIR}/compute-readiness-score.sh" findings_emit ${EXTRA[@]+"${EXTRA[@]}"}
