#!/usr/bin/env bash
# consolidate.sh — merge the per-dimension findings documents produced by an audit run into
# ONE consolidated `audit` document (JSON + SARIF) via the shared context hub emitter.
#
# Each audit dimension (review, security, perf-audit, lint, a11y-audit, marketplace,
# breeze-compat) emits its own
# findings-schema JSON. This script reads them all, tags each finding with its source dimension,
# de-duplicates by (file, line, category, title) keeping the highest severity, merges
# scanner_errors, computes an overall readiness verdict + score + per-dimension coverage, and
# emits the merged document so a whole-module audit collapses to a single ranked report + one
# SARIF for CI / GitHub Code Scanning.
#
# Inputs (env vars):
#   INPUT_DIR       Directory scanned (non-recursively) for *.json dimension documents. Of several
#                   reports of one dimension only the newest is read; audit, closure and plan
#                   documents are left out (latest-reports.sh).
#                   Either INPUT_DIR or INPUT_JSONS is required.
#   INPUT_JSONS     Newline- or space-separated explicit list of dimension JSON paths.
#   EXPECTED_DIMENSIONS  The dimensions chosen for this audit, by skill name, e.g. "review security lint".
#                   One without a document is recorded in scanner_errors, so the verdict is not PASS.
#   TARGET_MODULE   e.g. "Acme_Foo" (required).
#   TARGET_PATH     e.g. "src/app/code/Acme/Foo" (required).
#   SCOPE           "module" (default) | "site".
#   DOCS_ROOT       default: .docs — project-root artifact dir ({ctx.docs_root}).
#   OUTPUT_DIR      default: {DOCS_ROOT}/audits.
#   SKILL_VERSION   default: the version in SKILL.md.
#
# Output:
#   Writes {OUTPUT_DIR}/{TARGET_MODULE}-audit-{date}.json (+ .sarif; site scope: audit-site-...).
#   Never replaces an earlier report: the next one of the day gets "-2". The path is printed on stderr.
#   Echoes the consolidated JSON to stdout.
#   Adds one line to {DOCS_ROOT}/findings/history.jsonl (findings-history.sh), not when only OUTPUT_DIR is
#   given. A failed history write is a warning and does not change the exit code.
#
# Exits: 0 ok; 2 usage or environment error; 3 no dimension document found; 4 the merge step failed
#        or the document could not be written; 5 the document was written without the verdict, the
#        score and the coverage (audit-verdict.sh failed).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

m2_require TARGET_MODULE
m2_require TARGET_PATH

SCOPE="${SCOPE:-module}"
HISTORY=1
if [ -n "${OUTPUT_DIR:-}" ] && [ -z "${DOCS_ROOT:-}" ]; then HISTORY=0; fi
DOCS_ROOT="${DOCS_ROOT:-.docs}"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/audits}"
SKILL_VERSION="${SKILL_VERSION:-$(m2_skill_version)}" || exit 2
CONTEXT_VERSION="$(m2_skill_version context)" || exit 2
INPUT_DIR="${INPUT_DIR:-}"
INPUT_JSONS="${INPUT_JSONS:-}"

if ! command -v python3 >/dev/null 2>&1; then
    m2_usage_error "python3 required"
fi

EMIT_FINDINGS="${SCRIPT_DIR}/../../context/scripts/emit-findings.sh"
if [ ! -f "$EMIT_FINDINGS" ]; then
    m2_usage_error "shared emitter not found at $EMIT_FINDINGS"
fi

# Resolve the list of dimension JSON documents.
INPUTS=()
if [ -n "$INPUT_JSONS" ]; then
    # shellcheck disable=SC2206
    INPUTS=($INPUT_JSONS)
elif [ -n "$INPUT_DIR" ] && [ -d "$INPUT_DIR" ]; then
    while IFS= read -r f; do INPUTS+=("$f"); done \
        < <(bash "${SCRIPT_DIR}/../../context/scripts/latest-reports.sh" \
                --not-kind=audit,closure,remediation "$INPUT_DIR" | sort)
fi

if [ "${#INPUTS[@]}" -eq 0 ]; then
    m2_fail "no dimension JSON documents found (set INPUT_DIR or INPUT_JSONS)"
    exit 3
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FINDINGS_FILE="${TMP_DIR}/findings.json"
SCANNER_ERRORS_FILE="${TMP_DIR}/scanner_errors.json"
META_FILE="${TMP_DIR}/audit-meta.json"

# Merge + dedup + verdict, emitting three files: findings, scanner_errors, meta.
FINDINGS_FILE="$FINDINGS_FILE" \
SCANNER_ERRORS_FILE="$SCANNER_ERRORS_FILE" \
META_FILE="$META_FILE" \
python3 -I -B - "${SCRIPT_DIR}/lib" "${EXPECTED_DIMENSIONS:-}" "${INPUTS[@]}" <<'PY'
import json, os, sys

sys.path.insert(0, sys.argv[1])
from closure import scanner_failed

SEV_RANK = {'critical': 4, 'high': 3, 'medium': 2, 'low': 1, 'info': 0}
SEV_WEIGHT = {'critical': 25, 'high': 15, 'medium': 5, 'low': 1, 'info': 0}

def load(path):
    try:
        with open(path, encoding='utf-8') as fh:
            return json.load(fh)
    except Exception:
        return None

merged = {}          # dedup key -> finding
scanner_errors = []
coverage = []
no_ev = 0            # counter guaranteeing unique keys for evidence-less findings

for path in sys.argv[3:]:
    doc = load(path)
    if not isinstance(doc, dict):
        scanner_errors.append({'scanner': 'consolidate',
                               'stderr': f'unreadable or non-object dimension document: {path}'})
        continue
    dimension = doc.get('skill') or os.path.basename(path)
    kind = doc.get('outputKind')
    findings = doc.get('findings') or []
    coverage.append({
        'dimension': dimension,
        'outputKind': kind,
        'findings': len(findings),
        'source': os.path.basename(path),
    })
    for e in (doc.get('scanner_errors') or []):
        # Scanner names are script names; compare-findings.sh needs to know whose findings to distrust.
        scanner_errors.append({'dimension': dimension, **e} if isinstance(e, dict) else e)
    for f in findings:
        if not isinstance(f, dict):
            continue
        ev = f.get('evidence') or []
        first = ev[0] if (ev and isinstance(ev[0], dict)) else None
        if not first or not first.get('file'):
            # The shared schema requires >=1 {file,line} evidence entry. A finding without it is
            # malformed; keep it (dropping a finding in an audit is riskier than surfacing it) but
            # give it a UNIQUE key so distinct evidence-less findings never collapse into one, and
            # flag the schema violation as a consolidate scanner_error.
            no_ev += 1
            key = ('__no_evidence__', dimension, f.get('id') or no_ev)
            scanner_errors.append({'scanner': 'consolidate',
                'stderr': "finding without evidence kept un-deduped: "
                          f"{dimension} {f.get('id', '?')} \"{(f.get('title') or '')[:60]}\""})
        else:
            key = (first.get('file', ''), first.get('line', 0),
                   f.get('category', ''), (f.get('title') or '').strip().lower())
        existing = merged.get(key)
        # tag provenance; when the same issue surfaces in several dimensions, record all.
        f = dict(f)
        f.setdefault('dimension', dimension)
        if existing is None:
            f['dimensions'] = [dimension]
            merged[key] = f
        else:
            dims = existing.get('dimensions', [existing.get('dimension')])
            if dimension not in dims:
                dims.append(dimension)
            existing['dimensions'] = dims
            # keep the higher-severity representative
            if SEV_RANK.get(f.get('severity', 'info'), 0) > SEV_RANK.get(existing.get('severity', 'info'), 0):
                f['dimensions'] = dims
                merged[key] = f

if not coverage:
    sys.exit('FAIL: consolidate: none of the dimension documents could be read')

# A dimension that died leaves no document, so without this its absence would look like a choice.
for name in sys.argv[2].replace(',', ' ').split():
    if name not in {c['dimension'] for c in coverage}:
        scanner_errors.append({'scanner': 'consolidate', 'dimension': name,
                               'stderr': f'FAIL: the dimension {name} was selected but left no report'})

findings = sorted(merged.values(),
                  key=lambda f: SEV_RANK.get(f.get('severity', 'info'), 0), reverse=True)

# Overall readiness score/verdict from the deduped findings.
score, blockers = 100, 0
for f in findings:
    sev = f.get('severity', 'info')
    score -= SEV_WEIGHT.get(sev, 0)
    if sev in ('critical', 'high'):
        blockers += 1
score = max(score, 0)
# PASS also says that everything was looked at.
passed = score >= 85 and not scanner_failed(scanner_errors)
verdict = 'FAIL' if blockers else ('PASS' if passed else 'CONDITIONAL')

with open(os.environ['FINDINGS_FILE'], 'w', encoding='utf-8') as fh:
    json.dump(findings, fh, indent=2)
with open(os.environ['SCANNER_ERRORS_FILE'], 'w', encoding='utf-8') as fh:
    json.dump(scanner_errors, fh, indent=2)
with open(os.environ['META_FILE'], 'w', encoding='utf-8') as fh:
    json.dump({'audit_verdict': verdict, 'audit_score': score,
               'dimension_coverage': coverage}, fh, indent=2)
PY
# The merge/dedup step is fatal: if it fails, abort now rather than emitting a partial or
# empty document downstream (which would read as "audited, nothing found").
merge_rc=$?
if [ "$merge_rc" -ne 0 ] || [ ! -f "$FINDINGS_FILE" ]; then
    m2_fail "merge/dedup step failed (rc=$merge_rc)"
    exit 4
fi

DATE="$(date -u +%Y-%m-%d)"
export FINDINGS_FILE SCANNER_ERRORS_FILE
export TARGET_MODULE TARGET_PATH SCOPE OUTPUT_DIR
export SKILL_NAME="audit"
export SKILL_VERSION
export OUTPUT_KIND="audit"
export SKILL_VERSIONS_JSON="[\"audit@${SKILL_VERSION}\",\"context@${CONTEXT_VERSION}\"]"
export META_FILE

DATE="$DATE" BASENAME_KIND="audit" \
POST_JSON_HOOK="${SCRIPT_DIR}/audit-verdict.sh" \
    bash "$EMIT_FINDINGS" 2> "${TMP_DIR}/emit.err"
emit_rc=$?
cat "${TMP_DIR}/emit.err" >&2

# 5: the report exists but has no verdict. The history says so too.
if [ "$HISTORY" = 1 ] && { [ "$emit_rc" -eq 0 ] || [ "$emit_rc" -eq 5 ]; }; then
    REPORT="$(sed -n 's/^INFO: .*emit-json: wrote //p' "${TMP_DIR}/emit.err" | tail -1)"
    DOCS_ROOT="$DOCS_ROOT" bash "${SCRIPT_DIR}/findings-history.sh" add "$REPORT" > /dev/null \
        || m2_warn "this audit is missing from the findings history; the report itself is complete"
fi
exit "$emit_rc"
