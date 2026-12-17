#!/usr/bin/env bash
# build-findings.sh — aggregate performance scanner output into one findings document
# (skill-labelled as perf-audit, output kind "performance"). Thin wrapper
# over the shared engine context/scripts/findings-lib.sh.
#
# Inputs (env vars):
#   TARGET_MODULE       e.g. "Acme_OrderS3Export" or "site"
#   TARGET_PATH         e.g. "src/app/code/Acme/OrderS3Export" or "."
#   SCOPE               "module" | "site"  (default: module)
#   SCAN_ROOT           default: {magento_root of the context}/app/code, else app/code or src/app/code.
#                       Site scope also scans the app/design next to it.
#   INCLUDE_RUNTIME     "1" to include runtime-checks.sh output (default: off)
#   FPC_URLS            public pages for fpc-probe.sh, comma-separated. Needs INCLUDE_RUNTIME=1
#   FPC_INSECURE        "1": fpc-probe.sh accepts a certificate that is not trusted
#   DOCS_ROOT           default: .docs — project-root artifact dir ({ctx.docs_root}).
#   OUTPUT_DIR          default: {DOCS_ROOT}/audits
#   SKILL_VERSION       default: the version in SKILL.md
#
# Output:
#   Writes {OUTPUT_DIR}/{TARGET_MODULE}-perf-{YYYY-MM-DD}.json (module scope) or
#   {OUTPUT_DIR}/perf-{SCOPE}-{YYYY-MM-DD}.json (site scope) + .sarif. Stdout echoes the JSON.
#
# Exits: 0 ok; 2 usage or environment error; 4 the findings document could not be written.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

SCOPE="${SCOPE:-module}"
# The context knows the Magento root. The guess is for a run without one.
CTX_ROOT=""
m2_context_default CTX_ROOT magento_root
if [ -n "$CTX_ROOT" ]; then
    CTX_ROOT="${CTX_ROOT%/}/"; CTX_ROOT="${CTX_ROOT#./}"
    SCAN_ROOT="${SCAN_ROOT:-${CTX_ROOT}app/code}"
fi
SCAN_ROOT="${SCAN_ROOT:-$([[ -d app/code ]] && echo app/code || echo src/app/code)}"
INCLUDE_RUNTIME="${INCLUDE_RUNTIME:-0}"
DOCS_ROOT="${DOCS_ROOT:-.docs}"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/audits}"
SKILL_VERSION="${SKILL_VERSION:-$(m2_skill_version)}" || exit 2

# shellcheck source=../../context/scripts/findings-lib.sh
source "${SCRIPT_DIR}/../../context/scripts/findings-lib.sh"

findings_init

# Scan the module subtree when scoped to a single module; only widen to SCAN_ROOT for a
# site-wide audit, together with the themes in app/design. Scanning all of SCAN_ROOT for a single-module run would both slow the
# scan and attribute other modules' findings to this target.
if [ "$SCOPE" = "site" ]; then
    STATIC_SCAN_TARGETS=("$SCAN_ROOT")
    DESIGN_ROOT="$(dirname "$SCAN_ROOT")/design"
    if [ "$(basename "$SCAN_ROOT")" = code ] && [ -d "$DESIGN_ROOT" ]; then
        STATIC_SCAN_TARGETS+=("$DESIGN_ROOT")
    fi
else
    STATIC_SCAN_TARGETS=("$TARGET_PATH")
fi
findings_scan static-perf "${SCRIPT_DIR}/static-perf.sh" "${STATIC_SCAN_TARGETS[@]}" || true

if [ "$INCLUDE_RUNTIME" = "1" ]; then
    if [ -f "${SCRIPT_DIR}/runtime-checks.sh" ]; then
        findings_scan runtime-checks "${SCRIPT_DIR}/runtime-checks.sh" || true
        # Distinguish "ran but produced no findings" (e.g. every probe tool absent) from
        # "found problems" so the report never conflates "scanner didn't run" with
        # "scanner found nothing".
        if ! python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if isinstance(d,list) and d else 1)" "${TMP_DIR}/runtime-checks.json" 2>/dev/null; then
            echo "runtime-checks: INCLUDE_RUNTIME=1 but no runtime findings were produced (probe tools likely unavailable — this is not the same as a clean result)" >> "${TMP_DIR}/runtime-checks.err"
        fi
    else
        echo "[]" > "${TMP_DIR}/runtime-checks.json"
        echo "runtime-checks: INCLUDE_RUNTIME=1 but ${SCRIPT_DIR}/runtime-checks.sh not found" > "${TMP_DIR}/runtime-checks.err"
        findings_register runtime-checks "${TMP_DIR}/runtime-checks.json" "${TMP_DIR}/runtime-checks.err"
    fi
fi

# The only check that sends requests to a store: never without both --runtime and --url.
if [ "$INCLUDE_RUNTIME" = "1" ] && [ -n "${FPC_URLS:-}" ]; then
    findings_scan fpc-probe "${SCRIPT_DIR}/fpc-probe.sh" "$FPC_URLS" || true
elif [ "$INCLUDE_RUNTIME" = "1" ] || [ -n "${FPC_URLS:-}" ]; then
    echo "[]" > "${TMP_DIR}/fpc-probe.json"
    if [ "$INCLUDE_RUNTIME" = "1" ]; then
        m2_skip "fpc-probe did NOT run, no page was given (--url)" 2> "${TMP_DIR}/fpc-probe.err"
    else
        m2_warn "fpc-probe did NOT run, --url needs --runtime" 2> "${TMP_DIR}/fpc-probe.err"
    fi
    findings_register fpc-probe "${TMP_DIR}/fpc-probe.json" "${TMP_DIR}/fpc-probe.err"
fi

SKILL_NAME="perf-audit"
OUTPUT_KIND="performance"
BASENAME_KIND="perf"
findings_emit
