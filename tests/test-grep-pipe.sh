#!/usr/bin/env bash
# `tool | grep -q x` under pipefail is wrong when x comes early: grep stops reading, the writer dies of
# SIGPIPE, and the pipe counts as "not found". So phpcs with many errors read as clean, and a module at the
# top of a long list as not enabled. Scripts take the output first, then `grep -q x <<< "$out"`.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

S="$PWD/skills"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

# In a test the same pipe fails now and then, or passes when it should not.
piped() {
    grep -nE '(^|[^|])\|[[:space:]]*([A-Z_]+=[^ ]* +)*grep +(-[a-zA-Z]+ +)*(-[a-zA-Z]*q|--quiet|--silent)' "$@" \
        | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#'
}
for line in 'x | grep -q y' 'x |grep -i -Eq y' 'x | LC_ALL=C grep -q y' 'a || b | grep -qF y' '| grep --quiet y'; do
    printf '%s\n' "$line" > "$WORK/line"
    [ -n "$(piped "$WORK/line" /dev/null)" ] || fail "the check does not see: $line"
done
for line in 'x || grep -q y f' 'grep -q y <<< "$x"' 'x | grep y' '# x | grep -q y'; do
    printf '%s\n' "$line" > "$WORK/line"
    [ -z "$(piped "$WORK/line" /dev/null)" ] || fail "the check wrongly reports: $line"
done
bad="$(piped skills/*/scripts/*.sh skills/*/scripts/lib/*.sh hooks/*.sh scripts/*.sh tests/*.sh tests/lib/*.sh \
    | grep -v '^tests/test-grep-pipe.sh:')"
[ -z "$bad" ] || fail "a pipe into grep -q:
$bad"

cd "$WORK" || exit 1
# --- verify-created.sh: the tools report a lot, with the error at the top
mkdir -p bin vendor/bin app/code/Acme/Note/etc
tool() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$1"; chmod +x "$1"; }
tool bin/docker 'exit 1'
tool bin/composer 'case "$*" in *--version*) ;; *) echo "./composer.json is valid"; seq 1 40000 ;; esac'
echo '{}' > app/code/Acme/Note/composer.json
verify() { PATH="$WORK/bin:$PATH" VERBOSE=1 bash "$S/module-create/scripts/verify-created.sh" app/code/Acme/Note >out 2>&1 </dev/null; }
tool vendor/bin/phpcs 'echo "FOUND 1 ERROR"; seq 1 40000; exit 2'
tool vendor/bin/phpstan 'echo "Error: boom"; seq 1 40000; exit 1'
verify
grep -q 'phpcs errors found' out || fail "verify-created: phpcs with errors reads as: $(grep -i phpcs out)"
grep -q 'phpstan errors found' out || fail "verify-created: phpstan with errors reads as: $(grep -i phpstan out)"
grep -q 'composer validate passed' out || fail "verify-created: a valid composer.json reads as: $(grep -i composer out | cut -c1-200)"
# A clean run, in the words of the tools. "No errors" is not an error.
tool vendor/bin/phpcs 'exit 0'
tool vendor/bin/phpstan 'echo " [OK] No errors"'
verify
grep -q 'phpcs Magento2 standard — no errors' out || fail "verify-created: a clean phpcs reads as: $(grep -i phpcs out)"
grep -q 'phpstan analysis passed' out || fail "verify-created: a clean phpstan reads as: $(grep -i phpstan out)"
# A tool that died has not found the module clean.
for t in phpcs phpstan; do tool "vendor/bin/$t" 'echo Killed; exit 137'; done
verify
grep -qE '✓ .*(phpcs|phpstan)' out && fail "verify-created: a tool that died reads as clean: $(grep -E 'phpcs|phpstan' out)"

# --- smoke.sh: a false "not enabled" would start a rollback
tool bin/curl 'printf 200'
tool bin/magento 'case "$1" in
    module:status) echo Acme_First; seq -f "Vendor_Module%g" 1 5000; echo Acme_Last ;;
    setup:db:status) echo "All modules are up to date."; seq 1 40000 ;;
esac'
smoke() {
    PATH="$WORK/bin:$PATH" MODULES="$1" MAGENTO_CLI="$WORK/bin/magento" MAGENTO_ROOT="$WORK" BASE_URL=http://127.0.0.1:9 \
        bash "$S/deploy/scripts/smoke.sh" >out 2>err </dev/null
}
smoke "Acme_First Acme_Last"
grep -q '"name":"module-status","result":"pass"' out || fail "smoke: enabled modules read as: $(grep -o '"name":"module-status[^}]*' out)"
grep -q '"name":"db-status","result":"pass"' out || fail "smoke: a current schema reads as: $(grep -o '"name":"db-status[^}]*' out)"
smoke "Acme_First Acme_Gone"
grep -q 'not in enabled list: Acme_Gone"' out || fail "smoke: a module that is off reads as: $(grep -o '"name":"module-status[^}]*' out)"

[ "$FAIL" = 0 ] && echo "PASS: no result depends on how much a tool prints"
exit "$FAIL"
