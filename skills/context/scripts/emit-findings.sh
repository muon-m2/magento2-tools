#!/usr/bin/env bash
# emit-findings.sh — shared emission tail for the audit build-findings.sh wrappers.
#
# Owns the JSON→(optional post-JSON hook)→SARIF pipeline that the six audit skills
# (security / performance / static-analysis / marketplace-prep / accessibility /
# breeze-compat) previously each inlined verbatim. Lives in the context hub
# alongside emit-json.sh / emit-sarif.sh / resolve-basename.sh so every findings skill
# reaches one canonical emitter instead of a sibling skill's scripts dir.
#
# A caller assembles its findings + scanner_errors JSON, sets the labelling env, and
# invokes this once. It:
#   1. runs emit-json.sh  → writes {OUTPUT_DIR}/{OUTPUT_BASENAME}.json
#   2. runs POST_JSON_HOOK (if set) with the JSON path — lets a skill inject extra
#      top-level fields (marketplace readiness score, security cve-status) BEFORE SARIF
#      so the injected fields land in JSON only, matching the prior per-skill behaviour.
#   3. runs emit-sarif.sh → writes the .sarif sibling, appending a `scanner_errors`
#      record when SARIF emission fails (never aborts the run).
#   4. echoes the final JSON document to stdout for callers that read it.
#
# Inputs (env vars):
#   FINDINGS_FILE        JSON array of findings (required; forwarded to emit-json.sh).
#   SCANNER_ERRORS_FILE  Optional JSON array of scanner errors (forwarded to emit-json.sh).
#   TARGET_MODULE        required (forwarded).
#   TARGET_PATH          required (forwarded).
#   SCOPE                "module" (default) | "site" | "diff" | "vendor" | "theme".
#   OUTPUT_DIR           required — destination dir for both .json and .sarif.
#   SKILL_NAME, SKILL_VERSION, OUTPUT_KIND, SKILL_VERSIONS_JSON   labelling (forwarded).
#   BASENAME_KIND        audit token for resolve-basename.sh (e.g. security, perf, quality,
#                        readiness, a11y, breeze-compat). Required unless OUTPUT_BASENAME is set.
#   OUTPUT_BASENAME      explicit basename; overrides BASENAME_KIND/resolve-basename.
#   DATE                 default: today (UTC); passed to resolve-basename.sh.
#   POST_JSON_HOOK       optional script path, invoked as `bash $POST_JSON_HOOK $JSON_FILE`.
#
# Exits: 0 ok; 2 usage or environment error; 4 the JSON document could not be produced.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

m2_require FINDINGS_FILE
m2_require TARGET_MODULE
m2_require TARGET_PATH
m2_require OUTPUT_DIR

EMIT_JSON="${SCRIPT_DIR}/emit-json.sh"
EMIT_SARIF="${SCRIPT_DIR}/emit-sarif.sh"
RESOLVE_BASENAME="${SCRIPT_DIR}/resolve-basename.sh"

if [ ! -f "$EMIT_JSON" ]; then
    m2_usage_error "shared JSON emitter not found at $EMIT_JSON"
fi

SCOPE="${SCOPE:-module}"
DATE="${DATE:-$(date -u +%Y-%m-%d)}"

# Resolve the output basename (explicit wins; else derive from the audit kind).
if [ -z "${OUTPUT_BASENAME:-}" ]; then
    m2_require BASENAME_KIND "or OUTPUT_BASENAME"
    if [ -f "$RESOLVE_BASENAME" ]; then
        OUTPUT_BASENAME="$(DATE="$DATE" SCOPE="$SCOPE" TARGET_MODULE="$TARGET_MODULE" \
            bash "$RESOLVE_BASENAME" "$BASENAME_KIND")"
    elif [ "$SCOPE" = "module" ]; then
        OUTPUT_BASENAME="${TARGET_MODULE}-${BASENAME_KIND}-${DATE}"
    else
        OUTPUT_BASENAME="${BASENAME_KIND}-${SCOPE}-${DATE}"
    fi
fi

export FINDINGS_FILE TARGET_MODULE TARGET_PATH SCOPE OUTPUT_DIR OUTPUT_BASENAME
[ -n "${SCANNER_ERRORS_FILE:-}" ] && export SCANNER_ERRORS_FILE
# SKILL_NAME / SKILL_VERSION / OUTPUT_KIND / SKILL_VERSIONS_JSON are exported by the caller.

# JSON emission is fatal: if emit-json.sh fails (missing python3, invalid findings file, …) abort
# now with a clear cause rather than continuing and cat-ing a file that was never written. SARIF
# emission below stays non-fatal by design.
if ! bash "$EMIT_JSON" > /dev/null; then
    m2_fail "emit-json.sh failed for '${OUTPUT_BASENAME}'"
    exit 4
fi

OUTPUT_FILE="${OUTPUT_DIR}/${OUTPUT_BASENAME}.json"
if [ ! -f "$OUTPUT_FILE" ]; then
    m2_fail "expected JSON document not produced at $OUTPUT_FILE"
    exit 4
fi

# Per-skill post-JSON injection (runs before SARIF so injected fields propagate to JSON only).
if [ -n "${POST_JSON_HOOK:-}" ] && [ -f "$POST_JSON_HOOK" ] && [ -f "$OUTPUT_FILE" ]; then
    bash "$POST_JSON_HOOK" "$OUTPUT_FILE" || true
fi

# SARIF alongside JSON; on failure, record it under scanner_errors rather than aborting.
SARIF_OUTPUT="${OUTPUT_DIR}/${OUTPUT_BASENAME}.sarif"
if [ -f "$EMIT_SARIF" ] && [ -f "$OUTPUT_FILE" ]; then
    SARIF_ERR="$(mktemp)"
    if ! bash "$EMIT_SARIF" "$OUTPUT_FILE" > "$SARIF_OUTPUT" 2> "$SARIF_ERR"; then
        python3 -I - "$OUTPUT_FILE" "$SARIF_ERR" <<'PY'
import json, os, sys
doc_path, err_path = sys.argv[1], sys.argv[2]
try:
    with open(doc_path) as fh:
        doc = json.load(fh)
    err = open(err_path).read().strip() if os.path.exists(err_path) else ""
    doc.setdefault("scanner_errors", []).append({
        "scanner": "emit-sarif",
        "stderr": err or "emit-sarif.sh failed with non-zero exit",
    })
    with open(doc_path, "w") as fh:
        json.dump(doc, fh, indent=2)
except Exception:
    pass
PY
    fi
    rm -f "$SARIF_ERR"
fi

# Echo the final JSON document for callers that read stdout.
cat "$OUTPUT_FILE"
