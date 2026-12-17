#!/usr/bin/env bash
# emit-json.sh — write a findings JSON document to the output path.
#
# Skill-agnostic: the calling skill controls labelling and output naming via env vars.
# The other defaults preserve the original review behaviour for back-compat.
#
# Inputs (env vars):
#   FINDINGS_FILE   Path to a JSON file containing the `findings` array (required).
#   TARGET_MODULE   e.g. "Acme_OrderS3Export" (required)
#   TARGET_PATH     e.g. "src/app/code/Acme/OrderS3Export" (required)
#   MODE            "full" | "quick" | "diff" (default: full)
#   DIFF_REF        The git ref a diff run compares with. Written as target.diffRef when MODE or SCOPE
#                   is "diff"; without it a diff run prints a warning.
#   SCOPE           "module" (default) | "site" | "diff" | "vendor"
#   SKILL_NAME      default: review
#   SKILL_VERSION   The calling skill's version, from its SKILL.md frontmatter (required).
#   SKILL_VERSIONS_JSON  Optional JSON array string (e.g. '["foo@1","bar@2"]')
#                  When set, used verbatim as skillVersions[]; otherwise auto-built.
#   OUTPUT_KIND     "review" | "security" | "performance" | "upgrade" | "quality" |
#                   "marketplace" | "accessibility" | "compatibility" | "remediation" |
#                   "closure" (default: review)
#                   Not exhaustive — see findings-schema.md `outputKind` for the full set.
#   OUTPUT_BASENAME default: "{TARGET_MODULE}-{OUTPUT_KIND}-{YYYY-MM-DD}". When a report with that
#                   name exists, "-2", "-3" … is added: an earlier report is never replaced.
#   M2_BASENAME_CLAIMED  "1" when the caller has reserved OUTPUT_BASENAME with m2_claim_basename
#                   (emit-findings.sh does). It is then used as it is.
#   CONTEXT_FILE    default: .claude/.cache/context.json
#   SKIPPED_FILE    Optional JSON array of skipped checks
#   TOOLS_FILE      Optional JSON object of executed/unavailable tools
#   DOCS_ROOT       default: .docs — project-root artifact dir ({ctx.docs_root}).
#                   Pass an absolute or project-root path so an in-`src/` cwd cannot
#                   redirect output into the Magento tree. See the "Artifact location"
#                   rule in context/SKILL.md.
#   OUTPUT_DIR      default: {DOCS_ROOT}/reviews
#   M2_RUN_ID       The run this report belongs to (run-manifest.sh). Written as runId, null without it.
#
# Output:
#   Writes {OUTPUT_DIR}/{OUTPUT_BASENAME}.json to stdout AND saves to file. The path is printed on
#   stderr: "INFO: emit-json: wrote <path>". A failed run leaves no file.
#
# Exits: 0 ok; 2 usage or environment error; 3 findings file not found; 4 findings file is not a
#        JSON array; 5 SKILL_VERSIONS_JSON is not a JSON array.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

m2_require FINDINGS_FILE
m2_require TARGET_MODULE
m2_require TARGET_PATH
m2_require SKILL_VERSION

MODE="${MODE:-full}"
SCOPE="${SCOPE:-module}"
if [ "$MODE" = "diff" ] || [ "$SCOPE" = "diff" ]; then
    DIFF_REF="${DIFF_REF:-}"
    [ -n "$DIFF_REF" ] || m2_warn "DIFF_REF is not set: the report will not say what the diff is against"
else
    DIFF_REF=""
fi
SKILL_NAME="${SKILL_NAME:-review}"
SKILL_VERSIONS_JSON="${SKILL_VERSIONS_JSON:-}"
OUTPUT_KIND="${OUTPUT_KIND:-review}"
CONTEXT_FILE="${CONTEXT_FILE:-.claude/.cache/context.json}"
SKIPPED_FILE="${SKIPPED_FILE:-}"
TOOLS_FILE="${TOOLS_FILE:-}"
DOCS_ROOT="${DOCS_ROOT:-.docs}"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/reviews}"

[ -f "$FINDINGS_FILE" ] || { m2_fail "findings file not found: $FINDINGS_FILE"; exit 3; }

mkdir -p "$OUTPUT_DIR"
DATE="$(date -u +%Y-%m-%d)"
OUTPUT_BASENAME="${OUTPUT_BASENAME:-${TARGET_MODULE}-${OUTPUT_KIND}-${DATE}}"

if ! command -v python3 >/dev/null 2>&1; then
    m2_usage_error "python3 required"
fi

CONTEXT_SKILL_VERSION="$(m2_skill_version context)" || exit 2
PLUGIN_VERSION="$(m2_plugin_version)" || PLUGIN_VERSION=""

if [ "${M2_BASENAME_CLAIMED:-0}" != "1" ]; then
    OUTPUT_BASENAME="$(m2_claim_basename "$OUTPUT_DIR" "$OUTPUT_BASENAME" json)" || exit 2
fi
OUTPUT_FILE="${OUTPUT_DIR}/${OUTPUT_BASENAME}.json"
# The name is taken from here on, so a run that fails gives it back.
trap 'rc=$?; [ "$rc" -eq 0 ] || rm -f "$OUTPUT_FILE"' EXIT

CONTEXT_SKILL_VERSION="$CONTEXT_SKILL_VERSION" \
PLUGIN_VERSION="$PLUGIN_VERSION" \
M2_RUN_ID="${M2_RUN_ID:-}" \
FINDINGS_FILE="$FINDINGS_FILE" \
TARGET_MODULE="$TARGET_MODULE" \
TARGET_PATH="$TARGET_PATH" \
MODE="$MODE" \
SCOPE="$SCOPE" \
DIFF_REF="$DIFF_REF" \
SKILL_NAME="$SKILL_NAME" \
SKILL_VERSION="$SKILL_VERSION" \
SKILL_VERSIONS_JSON="$SKILL_VERSIONS_JSON" \
OUTPUT_KIND="$OUTPUT_KIND" \
CONTEXT_FILE="$CONTEXT_FILE" \
SKIPPED_FILE="$SKIPPED_FILE" \
TOOLS_FILE="$TOOLS_FILE" \
OUTPUT_FILE="$OUTPUT_FILE" \
python3 -I <<'PY' | tee "$OUTPUT_FILE"
import hashlib
import json
import os
import re
import sys
from datetime import datetime, timezone


def read_json(path: str, default):
    if not path or not os.path.exists(path):
        return default
    try:
        with open(path, encoding='utf-8') as fh:
            return json.load(fh)
    except (OSError, ValueError) as exc:
        print(f"WARN: emit-json: failed to read {path}: {exc}", file=sys.stderr)
        return default


def project_context(ctx: dict) -> dict:
    if not isinstance(ctx, dict):
        return {}
    keys = ('vendor', 'magento_version', 'edition', 'b2b_version', 'php_version', 'runner')
    return {k: ctx.get(k) for k in keys}


def summarize(findings: list) -> dict:
    by_severity = {k: 0 for k in ('critical', 'high', 'medium', 'low', 'info')}
    by_category: dict = {}
    for f in findings:
        sev = f.get('severity', 'info')
        cat = f.get('category', 'uncategorized')
        by_severity[sev] = by_severity.get(sev, 0) + 1
        by_category[cat] = by_category.get(cat, 0) + 1
    return {
        'total': len(findings),
        'bySeverity': by_severity,
        'byCategory': by_category,
    }


findings = read_json(os.environ['FINDINGS_FILE'], [])
if not isinstance(findings, list):
    print("FAIL: emit-json: findings file must contain a JSON array", file=sys.stderr)
    sys.exit(4)

context = project_context(read_json(os.environ.get('CONTEXT_FILE', ''), {}))
skipped = read_json(os.environ.get('SKIPPED_FILE', ''), [])
tools = read_json(os.environ.get('TOOLS_FILE', ''), {})
# scanner_errors is a required top-level field in findings-schema.md. module-review emits it
# here (default empty) so its document is schema-valid without relying on a downstream
# build-findings.sh re-write the way security/perf-audit do.
scanner_errors = read_json(os.environ.get('SCANNER_ERRORS_FILE', ''), [])


def cap_stderr(entries, limit=16000):
    """Bound each scanner_errors entry, and collapse the repetition that makes them huge.

    A scanner that fails per-rule or per-file can emit the same stack frame thousands of times.
    Measured: rector on PHP 8.5 produced 495 MB of stderr, which the emitter faithfully wrote into
    a 526 MB findings JSON — large enough that reading the artifact to find out what went wrong was
    itself the problem, and large enough to be useless to CI.

    Identical lines (modulo digits, so numbered stack frames collapse) are folded into one with an
    occurrence count, then the whole blob is capped head-and-tail. The diagnostic value is in the
    first and last lines; the middle is repetition.
    """
    import re as _re

    for entry in entries:
        if not isinstance(entry, dict):
            continue
        text = entry.get('stderr')
        if not isinstance(text, str) or len(text) <= limit:
            continue

        original = len(text)
        counts, order = {}, []
        for line in text.split('\n'):
            key = _re.sub(r'\d+', 'N', line.strip())
            if key not in counts:
                order.append((key, line))
                counts[key] = 0
            counts[key] += 1
        folded = '\n'.join(
            sample if counts[key] == 1 else f'{sample}   [x{counts[key]:,d} occurrences]'
            for key, sample in order
        )

        if len(folded) > limit:
            # Budget the marker BEFORE splitting, or head+marker+tail overshoots `limit` by the
            # marker's own length — which is the one thing a cap must not do.
            elided = len(folded) - limit
            marker = f"\n\n[... {elided:,d} chars elided by emit-json ...]\n\n"
            budget = max(0, limit - len(marker))
            head, tail = budget * 3 // 4, budget - (budget * 3 // 4)
            folded = folded[:head] + marker + (folded[-tail:] if tail else '')

        entry['stderr'] = folded
        entry['stderr_truncated'] = {
            'original_chars': original,
            'retained_chars': len(folded),
            'note': 'Identical lines folded with occurrence counts, then capped. A scanner that '
                    'fails per-rule can otherwise emit hundreds of megabytes.',
        }

    return entries


scanner_errors = cap_stderr(scanner_errors)

skill_name = os.environ.get('SKILL_NAME', 'review')
skill_version = os.environ['SKILL_VERSION']
output_kind = os.environ.get('OUTPUT_KIND', 'review')

raw_versions = os.environ.get('SKILL_VERSIONS_JSON', '').strip()
if raw_versions:
    try:
        skill_versions = json.loads(raw_versions)
        if not isinstance(skill_versions, list):
            print("FAIL: emit-json: SKILL_VERSIONS_JSON must decode to a JSON array", file=sys.stderr)
            sys.exit(5)
    except ValueError as exc:
        print(f"FAIL: emit-json: invalid SKILL_VERSIONS_JSON: {exc}", file=sys.stderr)
        sys.exit(5)
else:
    skill_versions = [
        f'{skill_name}@{skill_version}',
        f"context@{os.environ['CONTEXT_SKILL_VERSION']}",
    ]


def _fingerprint(producer, finding):
    ev = (finding.get("evidence") or [{}])[0]
    # Strip trailing whitespace AGAIN after removing trailing separators: dropping a
    # trailing ';' otherwise orphans the space that preceded it, so 'execute()  ;' and
    # 'execute()' would hash differently - defeating the whole point. Must stay
    # byte-identical to finding_fingerprint's sed chain in findings-lib.sh.
    snippet = re.sub(r"[,;]*$", "", re.sub(r"\s+", " ", ev.get("snippet", "")).strip()).strip()
    parts = [
        producer,
        finding.get("category", ""),
        finding.get("subcategory", ""),
        finding.get("title", ""),
        ev.get("file", ""),
        snippet,
    ]
    return hashlib.sha256("|".join(parts).encode("utf-8")).hexdigest()


for f in findings:
    # A producer that already computed one wins, so a merged document (audit) keeps
    # the fingerprint the originating dimension assigned.
    f.setdefault("fingerprint", _fingerprint(skill_name, f))

run_id = os.environ['M2_RUN_ID'] or None
if run_id and not re.fullmatch(r'\d{8}T\d{6}Z-[a-z0-9-]+-[0-9a-f]{6}', run_id):
    print("WARN: emit-json: M2_RUN_ID is not a run id, so the report names no run", file=sys.stderr)
    run_id = None

document = {
    'schemaVersion': '1.2',
    'pluginVersion': os.environ['PLUGIN_VERSION'] or None,
    'runId': run_id,
    'skill': skill_name,
    'skillVersion': skill_version,
    'skillVersions': skill_versions,
    'outputKind': output_kind,
    'target': {
        'module': os.environ['TARGET_MODULE'],
        'path': os.environ['TARGET_PATH'],
        'scope': os.environ.get('SCOPE', 'module'),
    },
    'runAt': datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
    'mode': os.environ.get('MODE', 'full'),
    'context': context,
    'summary': summarize(findings),
    'findings': findings,
    'skipped': skipped,
    'tools': tools,
    'scanner_errors': scanner_errors,
}

if os.environ['DIFF_REF']:
    document['target']['diffRef'] = os.environ['DIFF_REF']

print(json.dumps(document, indent=2, ensure_ascii=False))
PY

m2_info "wrote $OUTPUT_FILE"
