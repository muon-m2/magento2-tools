#!/usr/bin/env bash
# test-source-of-truth-reference.sh — the shared source-of-truth reference must exist and
# hold the allowed-reads cases, the live-doc protocol and the report line. The order of the sources, the
# no-scan rule and the host allowlist are in shared-rules.md: checked there, not twice.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

REF="skills/context/references/source-of-truth.md"
SHARED="skills/context/references/shared-rules.md"
FAIL=0

if [ ! -f "$REF" ]; then
    echo "FAIL: $REF not found"
    exit 1
fi

require() {
    # require <file> <text> <human description>
    grep -qiF -- "$2" "$1" 2>/dev/null || { echo "FAIL: $1 missing $3"; FAIL=1; }
}
require "$REF"    "Source of Truth"        "heading"
require "$REF"    "shared-rules.md"        "pointer to the order of the sources"
require "$REF"    "Allowed reads"          "allowed-reads (exceptions) section"
require "$REF"    "is banned"              "the no-scan prohibition"
require "$REF"    "never a code host"      "the limit of a live-doc fetch"
require "$REF"    "Sources:"               "the report-affirmation line"
require "$SHARED" "developer.adobe.com"    "Adobe Commerce docs allowlist host"
require "$SHARED" "devdocs.magento.com"    "DevDocs allowlist host"
require "$SHARED" "Never read, grep or"    "the no-scan rule"
require "$SHARED" "stop at the first that answers" "the order of the sources"

[ "$FAIL" -eq 0 ] && echo "PASS: source-of-truth reference is complete"
exit "$FAIL"
