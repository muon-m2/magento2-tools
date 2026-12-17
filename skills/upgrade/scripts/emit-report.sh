#!/usr/bin/env bash
# emit-report.sh — emit the module-upgrade findings document (JSON + SARIF) via the shared
# context hub emitter.
#
# The upgrade report's Markdown is authored by the skill in-conversation; this script produces
# the schema-conforming JSON + SARIF siblings so upgrade findings (deprecations, BC-breaks)
# feed CI / GitHub Code Scanning like every other findings-emitting skill. Replaces the prior
# inline JSON-only emitter, which produced no SARIF.
#
# Inputs (env vars):
#   FINDINGS_FILE     JSON array of upgrade findings assembled by the skill (required).
#                     Each finding's category ∈ deprecation | bc_break | magento_compat | php_compat.
#   TARGET_MODULE     e.g. "Acme_Foo" (required).
#   TARGET_PATH       e.g. "src/app/code/Acme/Foo" (required).
#   OUTPUT_BASENAME   e.g. "Acme_Foo-upgrade-2.4.5-to-2.4.7-2026-07-04" (required — the upgrade report
#                     adds the version range to the resolve-basename.sh scheme).
#   DOCS_ROOT         default: .docs — project-root artifact dir ({ctx.docs_root}).
#   OUTPUT_DIR        default: {DOCS_ROOT}/upgrades.
#   SKILL_VERSION     default: the version in this skill's SKILL.md.
#
# Output:
#   Writes {OUTPUT_DIR}/{OUTPUT_BASENAME}.json and .sarif; echoes the JSON to stdout. When a report
#   with that name exists, the new one gets "-2", "-3" …; the path written is printed on stderr.
#
# Exits: 0 ok; 1 the emitter failed; 2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

m2_require FINDINGS_FILE
m2_require TARGET_MODULE
m2_require TARGET_PATH
m2_require OUTPUT_BASENAME

SCOPE="${SCOPE:-module}"
DOCS_ROOT="${DOCS_ROOT:-.docs}"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/upgrades}"
SKILL_VERSION="${SKILL_VERSION:-$(m2_skill_version)}" || exit 1
CONTEXT_VERSION="$(m2_skill_version context)" || exit 1

EMIT_FINDINGS="${SCRIPT_DIR}/../../context/scripts/emit-findings.sh"

if [ ! -f "$EMIT_FINDINGS" ]; then
    m2_usage_error "shared emitter not found at $EMIT_FINDINGS"
fi

export FINDINGS_FILE TARGET_MODULE TARGET_PATH SCOPE OUTPUT_DIR OUTPUT_BASENAME
export SKILL_NAME="upgrade"
export SKILL_VERSION
export OUTPUT_KIND="upgrade"
export SKILL_VERSIONS_JSON="[\"upgrade@${SKILL_VERSION}\",\"context@${CONTEXT_VERSION}\"]"

bash "$EMIT_FINDINGS"
