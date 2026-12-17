#!/usr/bin/env bash
# lint/scripts/apply-fixes.sh: stdout is the JSON result and nothing else.
#
# Its progress lines went through `tee` to stdout ahead of the JSON, so a caller could not parse it.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPT="$PWD/skills/lint/scripts/apply-fixes.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
mkdir -p "$WORK/src"
printf '#!/usr/bin/env bash\necho "fixer output"\nexit 0\n' > "$WORK/fixer"
chmod +x "$WORK/fixer"

# check <label> <line expected on stderr and in the log> [VAR=value…]
check() {
    local label="$1" want="$2"; shift 2
    (cd "$WORK" && env TARGET_PATH=src "$@" bash "$SCRIPT") > "$WORK/out" 2> "$WORK/err"
    if ! python3 -I - "$WORK/out" "$want" <<'PY'
import json
import sys

doc = json.load(open(sys.argv[1], encoding='utf-8'))
assert {'before', 'after', 'resolved', 'log'} <= set(doc), doc
assert sys.argv[2] in doc['log'], doc['log']
PY
    then
        echo "FAIL: $label: stdout is not only the JSON, or its log lacks '$want':"
        sed 's/^/    /' "$WORK/out"
        FAIL=1
    fi
    grep -q "$want" "$WORK/err" || { echo "FAIL: $label: '$want' is not on stderr"; FAIL=1; }
}
TOOLS=(PHPCBF="$WORK/fixer" PHP_CS_FIXER="$WORK/fixer")
check "run" "running phpcbf" "${TOOLS[@]}"
check "run" "running php-cs-fixer" "${TOOLS[@]}"
check "dry run" "would run" DRY_RUN=1 "${TOOLS[@]}"
check "no tools" "phpcbf not found" PHPCBF= PHP_CS_FIXER=

[ "$FAIL" = "0" ] || exit 1
echo "PASS: apply-fixes.sh prints only JSON on stdout"
