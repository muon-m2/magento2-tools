#!/usr/bin/env bash
# review's static-tool-probe.sh on a docker-magento project: the tools are in the container.
#
# It tested vendor/bin and bin/magento on the host, in the project root. On this stack the host has none
# of them (or an old copy in src/), so every tool read as MISSING and the review skipped its tool passes.
# It now asks the runner of the context and prints each command as it runs there.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPT="$PWD/skills/review/scripts/static-tool-probe.sh"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source tests/lib/stack-skill-fixture.sh
stack_fixture "$WORK"
stack_php_stub
printf '#!/usr/bin/env bash\nexit 0\n' > "$BOX/vendor/bin/phpcs"
chmod +x "$BOX/vendor/bin/phpcs"
mkdir -p "$BOX/app/code/Acme/Foo"

probe() { (cd "$SHOP" && bash "$SCRIPT" src/app/code/Acme/Foo) >"$WORK/out" 2>"$WORK/err" </dev/null; }

probe || fail "exit $?: $(cat "$WORK/err")"
grep -qxF 'AVAILABLE vendor/bin/phpcs   bin/clinotty vendor/bin/phpcs --standard=Magento2 app/code/Acme/Foo' "$WORK/out" \
    || fail "phpcs of the container, with the runner and its path: $(grep phpcs "$WORK/out")"
grep -q '^MISSING   vendor/bin/phpstan ' "$WORK/out" || fail "phpstan, which the container does not have: $(grep phpstan "$WORK/out")"
grep -q '^AVAILABLE php  *bin/clinotty php -l' "$WORK/out" || fail "php of the container: $(grep 'php -l' "$WORK/out")"
grep -qxF 'AVAILABLE bin/magento        bin/clinotty bin/magento setup:di:compile' "$WORK/out" \
    || fail "the Magento CLI of the context: $(grep bin/magento "$WORK/out")"
grep -q "rg -n '<pattern>' src/app/code/Acme/Foo" "$WORK/out" || fail "a host tool lost the host path: $(grep 'rg ' "$WORK/out")"

# An old copy on the host does not count.
mkdir -p "$SHOP/src/vendor/bin" "$SHOP/vendor/bin"
touch "$SHOP/src/vendor/bin/phpstan" "$SHOP/vendor/bin/phpstan"
probe
grep -q '^MISSING   vendor/bin/phpstan ' "$WORK/out" || fail "an old host copy of phpstan counts as available: $(grep phpstan "$WORK/out")"

# The stack is down: nothing that needs PHP is available, and the host's php is not offered.
python3 -I - "$SHOP/.claude/.cache/context.json" <<'PY'
import json, sys
ctx = json.load(open(sys.argv[1]))
ctx.update(runner='', runner_kind='null', magento_cli=None, composer=None)
json.dump(ctx, open(sys.argv[1], 'w'))
PY
probe
grep -qE '^AVAILABLE +(php|composer|vendor/bin/|bin/magento)' "$WORK/out" && fail "with the stack down: $(grep -E '^AVAILABLE' "$WORK/out")"

[ "$FAIL" = 0 ] && echo "PASS: review's tool probe asks the runner and prints runner commands"
exit "$FAIL"
