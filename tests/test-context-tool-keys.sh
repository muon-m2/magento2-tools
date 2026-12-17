#!/usr/bin/env bash
# Every {ctx.tools.<key>} in a skill is a key that resolve-context.sh writes. Another key reads as "tool not
# found", so the check it stands for is skipped without a word: lint named a phpcbf and a php_cs_fixer key
# that never existed.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
FAIL=0
keys="$(awk '/^  "tools": \{/{t=1;next} t&&/^  \}/{exit} t' skills/context/scripts/resolve-context.sh | sed -n 's/^ *"\([^"]*\)".*/\1/p')"
[ "$(printf '%s\n' "$keys" | wc -l)" -gt 10 ] || { echo "FAIL: cannot read the tool keys from resolve-context.sh"; exit 1; }

while IFS=: read -r file line ref; do
    key="${ref#ctx.tools.}"
    printf '%s\n' "$keys" | grep -qxF -- "$key" || { echo "FAIL: $file:$line uses $ref, which the context does not have"; FAIL=1; }
done < <(grep -rnoE 'ctx\.tools\.[a-z0-9_-]+' skills commands agents)

# The same for the sample of the map in the tool matrix of lint.
while IFS= read -r key; do
    printf '%s\n' "$keys" | grep -qxF -- "$key" || { echo "FAIL: tool-matrix.md shows the key \"$key\", which the context does not have"; FAIL=1; }
done < <(awk '/^```json/{j=1;next} /^```/{j=0} j' skills/lint/references/tool-matrix.md | sed -n 's/^ *"\([^"]*\)": *"vendor.*/\1/p')

[ "$FAIL" = 0 ] && echo "PASS: every tool key in the skills exists in the context"
exit "$FAIL"
