#!/usr/bin/env bash
# lint/scripts/apply-fixes.sh: stdout is the JSON result and nothing else.
#
# Its progress lines went through `tee` to stdout ahead of the JSON, so a caller could not parse it.
# The counts in it are real, or null.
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

# The counts. A count that could not be made is null: 0 would say that nothing is left to fix.
cat > "$WORK/phpcs" <<'P'
#!/usr/bin/env bash
[ -z "${STUB_DIES:-}" ] || { echo 'ERROR: the "Magento2" coding standard is not installed.'; exit 3; }
echo 'DEPRECATED: a notice ahead of the JSON'
if [ -e "$STATE" ]; then echo '{"totals":{"errors":1,"warnings":0}}'; exit 1; fi
echo '{"totals":{"errors":5,"warnings":2}}'; exit 2
P
printf '#!/usr/bin/env bash\ntouch "$STATE"\nexit 1\n' > "$WORK/phpcbf"
chmod +x "$WORK/phpcs" "$WORK/phpcbf"
# counts <label> <before after resolved> [VAR=value…]. The stand-in for php fails: the host may have none.
mkdir -p "$WORK/nophp" "$WORK/vendor/bin"; printf '#!/bin/sh\nexit 127\n' > "$WORK/nophp/php"; chmod +x "$WORK/nophp/php"
counts() {
    local label="$1" want="$2" got; shift 2
    rm -f "$WORK/state"
    (cd "$WORK" && env PATH="$WORK/nophp:$PATH" STATE="$WORK/state" TARGET_PATH=src PHPCBF="$WORK/phpcbf" PHP_CS_FIXER= "$@" \
        bash "$SCRIPT") > "$WORK/out" 2> "$WORK/err"
    got="$(python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); print(d["before"], d["after"], d["resolved"])' "$WORK/out")"
    [ "$got" = "$want" ] || { echo "FAIL: $label: counts '$got', expected '$want'"; sed 's/^/    /' "$WORK/err"; FAIL=1; }
}
counts "without phpcs" "None None None"
cp "$WORK/phpcs" "$WORK/vendor/bin/phpcs"
counts "fixed" "7 1 6"
counts "dry run" "7 7 0" DRY_RUN=1
[ ! -e "$WORK/state" ] || { echo "FAIL: a dry run started the fixer"; FAIL=1; }
counts "phpcs fails" "None None None" STUB_DIES=1
grep -q 'WARN: apply-fixes: phpcs' "$WORK/err" || { echo "FAIL: nothing says that phpcs failed"; FAIL=1; }

[ "$FAIL" = "0" ] || exit 1
echo "PASS: apply-fixes.sh prints only JSON on stdout, with counts it made"
