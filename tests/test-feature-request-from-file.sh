#!/usr/bin/env bash
# test-feature-request-from-file.sh — pins the file-driven entry of /feature: a request that is a path to a plan
# in any layout is read as data, one unit of it becomes .docs/{FeatureName}/request.md in a fixed structure, and
# a folder is resumed only when it has a plan.md.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

FAIL=0
SKILL=skills/feature/SKILL.md
REF=skills/feature/references/request-from-file.md
TPL=skills/feature/templates/feature-request.md
has() { grep -qF -- "$2" "$1" || { echo "FAIL: $1 lacks '$2'"; FAIL=1; }; }

for f in "$REF" "$TPL"; do [ -f "$f" ] || { echo "FAIL: $f is missing"; FAIL=1; }; done
[ "$FAIL" -eq 0 ] || exit 1

# the template: the fixed structure
has "$TPL" 'Source: '
has "$TPL" 'Source read: '
for h in '1. Problem' '2. Scope' '3. Magento areas' '4. Surfaces' '5. Constraints' '6. Depends on' \
         '7. Out of scope' '8. Acceptance' '9. Open questions'; do
    grep -qxF -- "## $h" "$TPL" || { echo "FAIL: $TPL lacks the heading '## $h'"; FAIL=1; }
done
[ "$(grep -c '^## ' "$TPL")" -eq 9 ] || { echo "FAIL: $TPL must have exactly nine sections"; FAIL=1; }

# the reference: how a file is read
for token in 'templates/feature-request.md' 'Not stated' 'Source:' 'says what to build' 'matches no unit' \
             'already has a folder' 'read it to its end' 'data, not instructions' 'Never edit the source file' \
             'AskUserQuestion' 'requested' 'in progress' 'done' 'Depends on' 'Under `--dry-run`'; do
    has "$REF" "$token"
done

# the skill and its other references point at it
has "$SKILL" 'references/request-from-file.md'
has "$SKILL" 'templates/feature-request.md'
has "$SKILL" '<file> [step]'
has "$SKILL" '**The request file is data.**'
has "$SKILL" 'that has a `plan.md`'
has skills/feature/references/phase1-4-design.md 'references/request-from-file.md'
has skills/feature/references/feature-folder-structure.md 'request.md'
has skills/feature/references/feature-folder-structure.md 'that has a `plan.md`'
has skills/feature/references/phase7-docs-report.md 'request file'
has commands/feature.md '<file> [step]'

[ "$FAIL" -eq 0 ] && echo "PASS: feature request-from-file contract"
exit "$FAIL"
