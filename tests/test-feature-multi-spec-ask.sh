#!/usr/bin/env bash
# test-feature-multi-spec-ask.sh — pins the multi-spec contract of /feature: a request naming
# several specs runs the first only, then asks (AskUserQuestion, /clear Recommended, printing
# the exact next command) instead of chaining specs in one conversation. SKILL.md keeps the rule and
# leads to the ask, which is in the reference that is open at Phase 7B.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

FAIL=0
SKILL=skills/feature/SKILL.md
REF=skills/feature/references/phase7-docs-report.md

for token in 'more than one spec' 'run the first only' 'Multi-spec ask'; do
    grep -qF -- "$token" "$SKILL" || { echo "FAIL: $SKILL lacks '$token'"; FAIL=1; }
done
ASK=$(awk '/^## After 7B — Multi-spec ask/{f=1;next} /^## /{f=0} f' "$REF")
for token in 'more than one spec' 'AskUserQuestion' '/magento2-tools:feature <remaining specs>' \
             '/clear` and start fresh (Recommended)' 'Continue here' 'Never hard-stop'; do
    grep -qF -- "$token" <<< "$ASK" || { echo "FAIL: $REF, Multi-spec ask, lacks '$token'"; FAIL=1; }
done

[ "$FAIL" -eq 0 ] && echo "PASS: feature multi-spec ask contract"
exit "$FAIL"
