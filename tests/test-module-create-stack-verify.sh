#!/usr/bin/env bash
# module-create on a docker-magento project: the gate and create-dirs follow the context.
#
# verify-created.sh looked for a Compose service called `php` and ran `docker compose exec -T -u magento
# php`, whatever the context said; this stack's service is `phpfpm` and its image has no `magento` user.
# It gave PHP and Composer the host path with the src/ prefix, which the container does not have, and it
# ran phpcs and phpstan from the host's vendor/bin, which is missing or old there. Now PHP, Composer,
# phpcs and phpstan run behind the context's runner, with the path as the runner sees it.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

S="$PWD/skills/module-create/scripts"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source tests/lib/stack-skill-fixture.sh
stack_fixture "$WORK"
stack_php_stub

# In the container: composer, phpcs and phpstan. Each fails for a path that is not there.
cat > "$BOX_BIN/composer" <<'STUB'
#!/usr/bin/env bash
[ "$1" = --version ] && { echo "Composer version 2.8.0"; exit 0; }
[ "$1" = validate ] && [ -f "${!#}" ] && { echo "${!#} is valid"; exit 0; }
echo "file not found: ${!#}"; exit 1
STUB
for tool in phpcs phpstan; do
    printf '#!/usr/bin/env bash\n[ -d "${!#}" ] || exit 3\nexit 0\n' > "$BOX/vendor/bin/$tool"
done
chmod +x "$BOX_BIN/composer" "$BOX/vendor/bin/"*
# On the host: an old vendor/ in both places it could be, a php and a docker. None may be used.
mkdir -p "$WORK/path" "$SHOP/vendor/bin" "$SHOP/src/vendor/bin"
for tool in docker php composer; do
    printf '#!/usr/bin/env bash\necho "host %s $*" >> "%s/host.log"\necho running\n' "$tool" "$WORK" > "$WORK/path/$tool"
done
for dir in "$SHOP/vendor/bin" "$SHOP/src/vendor/bin"; do
    for tool in phpcs phpstan; do
        printf '#!/usr/bin/env bash\necho "host %s" >> "%s/host.log"\nexit 1\n' "$tool" "$WORK" > "$dir/$tool"
    done
done
chmod +x "$WORK/path/"* "$SHOP/vendor/bin/"* "$SHOP/src/vendor/bin/"*

# create-dirs.sh takes the module directory from the context.
(cd "$SHOP" && bash "$S/create-dirs.sh" Acme Probe core) >"$WORK/dirs.out" 2>&1 || fail "create-dirs: $(cat "$WORK/dirs.out")"
[ -d "$BOX/app/code/Acme/Probe/etc" ] || fail "create-dirs did not create the module under src/app/code"
python3 -I - "$SHOP/.claude/.cache/context.json" "$WORK/other.json" <<'PY'
import json, sys
ctx = json.load(open(sys.argv[1]))
ctx['module_dir'] = 'magento/app/code'
json.dump(ctx, open(sys.argv[2], 'w'))
PY
mkdir -p "$SHOP/magento/app/code"
(cd "$SHOP" && CONTEXT_FILE="$WORK/other.json" bash "$S/create-dirs.sh" Acme Other core) >"$WORK/dirs.out" 2>&1
[ -d "$SHOP/magento/app/code/Acme/Other" ] || fail "create-dirs ignores the context's module_dir: $(cat "$WORK/dirs.out")"

MOD="$BOX/app/code/Acme/Probe"
mkdir -p "$MOD/Model"
for f in registration.php Model/Alpha.php; do printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/$f"; done
echo '{"name": "acme/module-probe"}' > "$MOD/composer.json"

verify() {
    : > "$BOX_LOG"; rm -f "$WORK/host.log"
    (cd "$SHOP" && PATH="$WORK/path:$PATH" VERBOSE=1 bash "$S/verify-created.sh" src/app/code/Acme/Probe) >"$WORK/out" 2>&1 </dev/null
}

verify
for want in 'All PHP files pass syntax check' 'composer validate passed' 'phpcs Magento2 standard — no errors' 'phpstan analysis passed'; do
    grep -q "✓  $want" "$WORK/out" || fail "missing '✓  $want': $(grep -iE 'php|composer' "$WORK/out")"
done
[ -e "$WORK/host.log" ] && fail "the host was used: $(sort -u "$WORK/host.log" | tr '\n' ';')"
grep -q 'src/' "$BOX_LOG" && fail "a path with the host's root prefix reached the container: $(grep 'src/' "$BOX_LOG")"
grep -q ' app/code/Acme/Probe/Model/Alpha.php' "$BOX_LOG" || fail "php -l did not get the runner path: $(cat "$BOX_LOG")"

# A syntax error is reported under the name the host has.
printf '<?php\nBROKEN {\n' > "$MOD/Model/Alpha.php"
verify && fail "a module with a syntax error exits 0"
grep -qxF '  ✗  PHP syntax error: Model/Alpha.php' "$WORK/out" || fail "the broken file is not named: $(grep -i syntax "$WORK/out")"
printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/Model/Alpha.php"

# The stack is down: the PHP checks are skipped with a warning, and the host's PHP does not stand in.
python3 -I - "$SHOP/.claude/.cache/context.json" <<'PY'
import json, sys
ctx = json.load(open(sys.argv[1]))
ctx.update(runner='', runner_kind='null', magento_cli=None, composer=None)
json.dump(ctx, open(sys.argv[1], 'w'))
PY
verify
grep -q 'no PHP runner' "$WORK/out" || fail "a stack that is down is not mentioned: $(grep -iE 'php|composer' "$WORK/out")"
grep -qE '✓ .*(syntax|composer validate|phpcs|phpstan)' "$WORK/out" && fail "with the stack down a PHP check passed: $(grep '✓' "$WORK/out")"
[ -e "$WORK/host.log" ] && fail "with the stack down the host was used: $(sort -u "$WORK/host.log" | tr '\n' ';')"

[ "$FAIL" = 0 ] && echo "PASS: module-create's gate runs PHP, Composer, phpcs and phpstan behind the context's runner"
exit "$FAIL"
