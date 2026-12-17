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
#   BASELINE_JSON   findings document from BEFORE the remediation (required)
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
#
# Exits: 0 ok; 2 usage or environment error; 4 the diff step failed or the document could not be
#        written. An input with an unsupported schemaVersion also ends in 4, logged as rc=3;
#        5 the document was written without the closure lists (audit-verdict.sh failed).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

CONTEXT_SCRIPTS="${SCRIPT_DIR}/../../context/scripts"

m2_require BASELINE_JSON
m2_require CURRENT_JSON
m2_require TARGET_MODULE
m2_require TARGET_PATH

for f in "$BASELINE_JSON" "$CURRENT_JSON"; do
    [ -f "$f" ] || m2_usage_error "not found: $f"
done

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

SCOPE="${SCOPE:-module}"
DOCS_ROOT="${DOCS_ROOT:-.docs}"
OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/audits}"
DATE="${RUN_DATE:-$(date -u +%Y-%m-%d)}"

EMIT_FINDINGS="${CONTEXT_SCRIPTS}/emit-findings.sh"
[ -f "$EMIT_FINDINGS" ] || m2_usage_error "emitter not found at $EMIT_FINDINGS"

SKILL_VERSION="${SKILL_VERSION:-$(m2_skill_version)}" || exit 2
CONTEXT_VERSION="$(m2_skill_version context)" || exit 2

# Resolve active waivers into a plain fingerprint list the python step can read. Sourced
# rather than reimplemented so suppression semantics (expiry, verdicts) live in one place.
WAIVED_FPS=""
# shellcheck source=/dev/null
if [ -f "${CONTEXT_SCRIPTS}/waivers-lib.sh" ]; then
    source "${CONTEXT_SCRIPTS}/waivers-lib.sh"
    WAIVERS_FILE="${WAIVERS_FILE:-$(waivers_default_file "$DOCS_ROOT")}"
    waivers_load "$WAIVERS_FILE"
    waivers_check_ignored "$WAIVERS_FILE"
    for _fp in "${!WAIVER_VERDICT[@]}"; do
        if [ "$(waivers_status "$_fp" "$DATE")" = "active" ]; then
            WAIVED_FPS="${WAIVED_FPS}${_fp}"$'\n'
        fi
    done
fi

# The caller reads these after we return, so they must NOT live under a trap-cleaned dir.
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
FINDINGS_FILE="${TMP_DIR}/findings.json"
META_FILE="${TMP_DIR}/meta.json"
SCANNER_ERRORS_FILE="${TMP_DIR}/scanner_errors.json"

BASELINE_JSON="$BASELINE_JSON" CURRENT_JSON="$CURRENT_JSON" \
WAIVED_FPS="$WAIVED_FPS" FINDINGS_FILE="$FINDINGS_FILE" META_FILE="$META_FILE" \
FINDINGS_LIB="${CONTEXT_SCRIPTS}/findings-lib.sh" \
SCANNER_ERRORS_FILE="$SCANNER_ERRORS_FILE" python3 -I <<'PY'
import json
import os
import subprocess
import sys


def load(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


base = load(os.environ["BASELINE_JSON"])
cur = load(os.environ["CURRENT_JSON"])

for name, doc in (("baseline", base), ("current", cur)):
    major = str(doc.get("schemaVersion", "1.0")).split(".")[0]
    if major != "1":
        sys.stderr.write(
            f"FAIL: compare-findings: {name} document is schemaVersion "
            f"{doc.get('schemaVersion')!r}; only major version 1 is supported\n")
        sys.exit(3)


scanner_errors = []


def producer(finding, doc):
    for tag in finding.get("tags") or []:
        if isinstance(tag, str) and tag.startswith("producer:"):
            return tag.split(":", 1)[1]
    return doc.get("skill", "")


def fingerprint_of(producer, f):
    """Recompute identity for a finding that carries none (a pre-1.1 document).

    Shelling out to findings-lib.sh's finding_fingerprint is deliberate: a second
    normalizer written here would diverge from the emitter's on exactly the whitespace
    and trailing-separator cases the fingerprint exists to survive.
    """
    lib = os.environ.get("FINDINGS_LIB", "")
    if not lib or not os.path.exists(lib):
        return ""
    ev = (f.get("evidence") or [{}])[0]
    proc = subprocess.run(
        ["bash", "-c",
         'source "$1"; finding_fingerprint "$2" "$3" "$4" "$5" "$6" "$7"',
         "compare-findings", lib, producer,
         f.get("category", ""), f.get("subcategory", "") or "",
         f.get("title", ""), ev.get("file", ""), ev.get("snippet", "") or ""],
        capture_output=True, text=True, stdin=subprocess.DEVNULL,
    )
    return proc.stdout.strip()


def by_fp(doc):
    """Index findings by fingerprint, recomputing it when absent.

    Indexing ONLY on a present fingerprint would make a pre-1.1 baseline look like zero
    findings, so every one of them would silently read as `closed`. Absence of identity
    is not evidence of a fix.
    """
    out = {}
    for f in doc.get("findings") or []:
        fp = f.get("fingerprint") or fingerprint_of(producer(f, doc), f)
        if fp:
            out[fp] = f
        else:
            # Still not identifiable: report it rather than dropping it, so the count
            # never silently shrinks.
            unidentifiable.append(f.get("id", "<no id>"))
    return out


unidentifiable = []

base_f = by_fp(base)
cur_f = by_fp(cur)

if unidentifiable:
    scanner_errors.append({
        "scanner": "closure-diff",
        "stderr": "findings with no computable fingerprint were excluded from the diff: "
                  + ", ".join(unidentifiable),
    })

# A dimension is untrustworthy on this run if it did not run, if one of its scanners failed, or if
# `tools` marks one as not executed. Its findings can never be reported closed: absence of a result
# is not a result. A failure that the baseline has as well does not count, because the findings were
# raised in spite of it.
ANY = "*"
BAD_STATUS = ("degraded", "skipped", "unavailable")
# Steps that write or merge reports. Their failure hides no finding.
NOT_SCANNERS = {"emit-sarif", "post-json-hook", "consolidate", "closure-diff"}


def dimensions_of(finding, doc):
    tagged = {t.split(":", 1)[1] for t in finding.get("tags") or []
              if isinstance(t, str) and t.startswith("producer:")}
    merged = set(finding.get("dimensions") or []) | {finding.get("dimension")}
    return tagged or (merged - {None}) or {doc.get("skill", "")}


def failures(doc):
    errors = [e for e in doc.get("scanner_errors") or [] if isinstance(e, dict) and e.get("scanner")]
    return [e for e in errors if e["scanner"] not in NOT_SCANNERS]


def owner_of(scanner, dimension):
    """The dimension that a failed scanner or tool belongs to; ANY when nothing says so."""
    if dimension:
        return dimension
    if cur.get("skill") != "audit":
        return cur.get("skill", "")
    return scanner if scanner in known else ANY


known = set()
for doc in (base, cur):
    known |= {c.get("dimension") for c in doc.get("dimension_coverage") or []}
    for f in doc.get("findings") or []:
        known |= dimensions_of(f, doc)

old_failures = {(e["scanner"], e.get("stderr")) for e in failures(base)}
untrusted = {owner_of(e["scanner"], e.get("dimension")) for e in failures(cur)
             if (e["scanner"], e.get("stderr")) not in old_failures}
for tool, status in (cur.get("tools") or {}).items():
    if status in BAD_STATUS and (base.get("tools") or {}).get(tool) != status:
        untrusted.add(owner_of(tool, None))

# The dimensions that ran now. None, for "unknown", is only for an older audit document without the
# list. An empty list, or one that is missing because its hook failed, means that nothing is proven.
if cur.get("skill") != "audit":
    ran = {cur.get("skill", "")}
elif "dimension_coverage" in cur or any(
        isinstance(e, dict) and e.get("scanner") in ("post-json-hook", "consolidate")
        for e in cur.get("scanner_errors") or []):
    ran = {c.get("dimension") for c in cur.get("dimension_coverage") or []}
else:
    ran = None


def rerun_is_trusted(finding):
    dims = dimensions_of(finding, base)
    return ANY not in untrusted and not dims & untrusted and (ran is None or dims <= ran)


waived = {fp for fp in os.environ.get("WAIVED_FPS", "").split("\n") if fp}

closure = {"closed": [], "still_open": [], "waived": [], "regressed": [], "skipped": []}
actionable = []

for fp, f in base_f.items():
    if fp in waived:
        closure["waived"].append(fp)
    elif fp in cur_f:
        closure["still_open"].append(fp)
        actionable.append(dict(cur_f[fp], closure_state="still_open"))
    elif not rerun_is_trusted(f):
        closure["skipped"].append(fp)
    else:
        closure["closed"].append(fp)

for fp, f in cur_f.items():
    if fp in base_f or fp in waived:
        continue
    closure["regressed"].append(fp)
    actionable.append(dict(f, closure_state="regressed"))

for k in closure:
    closure[k].sort()

with open(os.environ["FINDINGS_FILE"], "w", encoding="utf-8") as fh:
    json.dump(actionable, fh, indent=2)

with open(os.environ["SCANNER_ERRORS_FILE"], "w", encoding="utf-8") as fh:
    json.dump((cur.get("scanner_errors") or []) + scanner_errors, fh, indent=2)

with open(os.environ["META_FILE"], "w", encoding="utf-8") as fh:
    json.dump({
        "closure": closure,
        "verdict_delta": {"from": base.get("audit_verdict"), "to": cur.get("audit_verdict")},
        "score_delta": {"from": base.get("audit_score"), "to": cur.get("audit_score")},
        "baseline_report": os.environ["BASELINE_JSON"],
    }, fh, indent=2)
PY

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
