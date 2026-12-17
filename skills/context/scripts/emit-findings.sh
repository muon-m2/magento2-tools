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
#   1. reserves the name: when a report called {OUTPUT_BASENAME} exists, the run gets "-2", "-3" …
#      (artifact-layout.md, "Several runs on one day"), and runs emit-json.sh, which writes
#      {OUTPUT_DIR}/{that name}.json and prints the path on stderr
#   2. runs POST_JSON_HOOK (if set) with the JSON path — lets a skill inject extra
#      top-level fields (marketplace readiness score, security cve-status) BEFORE SARIF
#      so the injected fields land in JSON only, matching the prior per-skill behaviour.
#      A failed hook does not stop the run: the document is put back as it was before the hook,
#      and the exit code says so.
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
#   M2_RUN_ID            optional; the run this report belongs to, written as runId (forwarded).
#   POST_JSON_HOOK       optional script path, invoked as `bash $POST_JSON_HOOK $JSON_FILE`.
#
# Exits: 0 ok; 2 usage or environment error; 4 the JSON document could not be produced; 5 the
#   document was written, but POST_JSON_HOOK failed, so the fields the hook adds are missing. The
#   failure is also in the document's scanner_errors, as `post-json-hook`.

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

mkdir -p "$OUTPUT_DIR"
OUTPUT_BASENAME="$(m2_claim_basename "$OUTPUT_DIR" "$OUTPUT_BASENAME" json)" || exit 4
OUTPUT_FILE="${OUTPUT_DIR}/${OUTPUT_BASENAME}.json"

export FINDINGS_FILE TARGET_MODULE TARGET_PATH SCOPE OUTPUT_DIR OUTPUT_BASENAME
[ -n "${SCANNER_ERRORS_FILE:-}" ] && export SCANNER_ERRORS_FILE
# SKILL_NAME / SKILL_VERSION / OUTPUT_KIND / SKILL_VERSIONS_JSON are exported by the caller.

# JSON emission is fatal: if emit-json.sh fails (missing python3, invalid findings file, …) abort
# now with a clear cause rather than continuing and cat-ing a file that was never written. SARIF
# emission below stays non-fatal by design.
if ! M2_BASENAME_CLAIMED=1 bash "$EMIT_JSON" > /dev/null; then
    rm -f "$OUTPUT_FILE"
    m2_fail "emit-json.sh failed for '${OUTPUT_BASENAME}'"
    exit 4
fi

if [ ! -f "$OUTPUT_FILE" ]; then
    m2_fail "expected JSON document not produced at $OUTPUT_FILE"
    exit 4
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# record_error <scanner> <stderr-file> <fallback-message> — append to the document's scanner_errors.
record_error() {
    python3 -I - "$OUTPUT_FILE" "$@" <<'PY' || m2_warn "could not record the $1 failure in $OUTPUT_FILE"
import json
import sys

doc_path, scanner, err_path, fallback = sys.argv[1:5]
with open(err_path, encoding="utf-8", errors="replace") as fh:
    err = fh.read().strip()
with open(doc_path, encoding="utf-8") as fh:
    doc = json.load(fh)
doc.setdefault("scanner_errors", []).append({"scanner": scanner, "stderr": err or fallback})
with open(doc_path, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=2, ensure_ascii=False)
PY
}

# Per-skill post-JSON injection (runs before SARIF so injected fields propagate to JSON only).
# The hook rewrites the document in place, so keep a copy: one that dies half way must not take the
# findings with it.
EXIT_CODE=0
if [ -n "${POST_JSON_HOOK:-}" ]; then
    HOOK_ERR="${TMP_DIR}/hook.err"
    cp "$OUTPUT_FILE" "${TMP_DIR}/before-hook.json"
    bash "$POST_JSON_HOOK" "$OUTPUT_FILE" 2> "$HOOK_ERR"
    hook_rc=$?
    cat "$HOOK_ERR" >&2
    if [ "$hook_rc" -ne 0 ]; then
        EXIT_CODE=5
        cp "${TMP_DIR}/before-hook.json" "$OUTPUT_FILE"
        m2_fail "POST_JSON_HOOK $(basename "$POST_JSON_HOOK") failed (exit ${hook_rc}): ${OUTPUT_FILE}" \
            "was written without the fields it adds"
        record_error post-json-hook "$HOOK_ERR" "$(basename "$POST_JSON_HOOK") exited ${hook_rc}"
    fi
fi

# SARIF alongside JSON; on failure, record it under scanner_errors rather than aborting.
SARIF_OUTPUT="${OUTPUT_DIR}/${OUTPUT_BASENAME}.sarif"
if [ -f "$EMIT_SARIF" ] && [ -f "$OUTPUT_FILE" ]; then
    SARIF_ERR="${TMP_DIR}/sarif.err"
    if ! bash "$EMIT_SARIF" "$OUTPUT_FILE" > "$SARIF_OUTPUT" 2> "$SARIF_ERR"; then
        record_error emit-sarif "$SARIF_ERR" "emit-sarif.sh failed with non-zero exit"
    fi
fi

# Echo the final JSON document for callers that read stdout.
cat "$OUTPUT_FILE"
exit "$EXIT_CODE"
