#!/usr/bin/env bash
# resolve-dep-constraint.sh asks the Composer of the context, which runs where vendor/ is.
#
# It used the host's composer first, and else a hardcoded `docker compose exec -T -u magento php`. On a
# docker-magento project the host has no vendor/ (or an old copy), the PHP service is not called `php`
# and the image has no `magento` user, so the installed version was never read.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPT="$PWD/skills/context/scripts/resolve-dep-constraint.sh"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source tests/lib/stack-skill-fixture.sh
stack_fixture "$WORK"

# Composer in the container knows the installed version. The host's composer and a `docker` on PATH
# must not be asked: each leaves a mark.
printf '#!/usr/bin/env bash\n[ "$1" = show ] && printf "name     : %%s\\nversions : * 103.0.7\\n" "$2"\n' > "$BOX_BIN/composer"
mkdir -p "$WORK/path"
printf '#!/usr/bin/env bash\necho "host composer $*" >> "%s/host.log"\nexit 1\n' "$WORK" > "$WORK/path/composer"
printf '#!/usr/bin/env bash\necho "docker $*" >> "%s/host.log"\necho running\n' "$WORK" > "$WORK/path/docker"
chmod +x "$BOX_BIN/composer" "$WORK/path/"*

resolve() { (cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$SCRIPT" "$@") 2>"$WORK/err"; }

[ "$(resolve magento/framework </dev/null)" = ">=103.0.0" ] || fail "the installed version was not read behind the runner: $(cat "$WORK/err" "$BOX_LOG")"
grep -q '^composer show magento/framework$' "$BOX_LOG" || fail "the runner was not asked: $(cat "$BOX_LOG")"
[ -e "$WORK/host.log" ] && fail "the host was asked: $(cat "$WORK/host.log")"

# A package list on stdin: the runner must not eat it.
seen="$(printf 'a/one\nb/two\n' | while read -r name; do resolve "$name" >/dev/null; echo "$name"; done | tr '\n' ' ')"
[ "$seen" = "a/one b/two " ] || fail "the caller's stdin was read, the loop saw: $seen"

# The stack is down (no composer in the context): the lock file in the Magento root still answers.
python3 -I - "$SHOP/.claude/.cache/context.json" <<'PY'
import json, sys
ctx = json.load(open(sys.argv[1]))
ctx.update(runner='', runner_kind='null', composer=None, magento_root='shop-root')
json.dump(ctx, open(sys.argv[1], 'w'))
PY
mkdir -p "$SHOP/shop-root"
echo '{"packages": [{"name": "acme/locked", "version": "2.5.1"}]}' > "$SHOP/shop-root/composer.lock"
[ "$(resolve acme/locked </dev/null)" = ">=2.5.0" ] || fail "the lock file of the context's Magento root was not read: $(cat "$WORK/err")"
[ -e "$WORK/host.log" ] && fail "with the stack down the host was asked: $(cat "$WORK/host.log")"

[ "$FAIL" = 0 ] && echo "PASS: resolve-dep-constraint uses the Composer of the context"
exit "$FAIL"
