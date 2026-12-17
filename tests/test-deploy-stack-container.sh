#!/usr/bin/env bash
# The deploy scripts on a project whose PHP container shares only part of the Magento root with the host
# (markshust/docker-magento with its default mounts): the runner is started from the project root and gets
# paths without the root, vendor/ is read in the container and never from an old copy on the host, the
# database dump runs behind the runner and lands on the host, and the smoke tests ask the store for its
# address. What cannot be read is said, not passed. The container is a stand-in, see the fixture.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source "$ROOT/tests/lib/stack-skill-fixture.sh"
stack_fixture "$WORK"
mkdir -p "$WORK/tmp" "$WORK/out"
export TMPDIR="$WORK/tmp"

check() { python3 -I -c 'import json, sys
doc = json.load(open(sys.argv[1]))
rows = doc.get("preflight", doc.get("smoke", {})).get("checks") or doc.get("smoke", {}).get("results")
for row in rows:
    if row["name"] == sys.argv[2]:
        print(row["result"] + " " + row.get("note", row.get("detail", "")))' "$1" "$2"; }

# --- The project: one module in app/code (shared), one only in the container's vendor/ ----------------
module() {  # <dir> <Name> [<sequence target>]
    mkdir -p "$1/etc" "$1/Test/Unit"
    echo '<?php' > "$1/registration.php"
    printf '<config><module name="%s">%s</module></config>\n' "$2" \
        "${3:+<sequence><module name=\"$3\"/></sequence>}" > "$1/etc/module.xml"
}
module "$BOX/app/code/Acme/Shop" Acme_Shop Acme_Lib
module "$BOX/vendor/acme/module-lib" Acme_Lib
cat > "$BOX/vendor/acme/module-lib/etc/queue_consumer.xml" <<'XML'
<config><consumer name="acme.lib.sync" queue="acme.lib.sync"/></config>
XML
# What upstream's setup leaves on the host: an old vendor/, without the package and with another one.
module "$SHOP/src/vendor/acme/module-gone" Acme_Gone
printf '#!/usr/bin/env bash\necho "phpunit %s"\nfor p in "$@"; do case "$p" in -*) ;; *) [ -e "$p" ] || { echo "no such path: $p"; exit 2; } ;; esac; done\n' '$*' \
    > "$BOX/vendor/bin/phpcs"
# PHPUnit as on a current store: every test passes, and it exits with 1 for a warning of its own.
cat > "$BOX/vendor/bin/phpunit" <<'STUB'
#!/usr/bin/env bash
for p in "$@"; do case "$p" in -*) ;; *) [ -e "$p" ] || { echo "no such path: $p"; exit 2; } ;; esac; done
[ -n "${PHPUNIT_BROKEN:-}" ] && { printf 'FAILURES!\nTests: 2, Assertions: 3, Failures: 1.\n'; exit 1; }
[ -n "${PHPUNIT_EMPTY:-}" ] && { printf 'There was 1 PHPUnit test runner warning:\n\nNo tests executed!\n'; exit 1; }
printf 'OK, but there were issues!\nTests: 2, Assertions: 3, PHPUnit Warnings: 1.\n'
exit 1
STUB
chmod +x "$BOX/vendor/bin/phpunit" "$BOX/vendor/bin/phpcs"
# Magento's unit-test config, only in the container. A tool's output with a PHP class name and a quote.
mkdir -p "$BOX/dev/tests/unit" && echo '<phpunit/>' > "$BOX/dev/tests/unit/phpunit.xml.dist"
cat > "$BOX/vendor/bin/phpstan" <<'STUB'
#!/usr/bin/env bash
printf '\033[31mClass "Acme\\Shop\\Foo" not found\033[0m\n'
exit 1
STUB
chmod +x "$BOX/vendor/bin/phpstan"
cat > "$BOX/bin/magento" <<'STUB'
#!/usr/bin/env bash
case "$1" in
    setup:db:status) echo "All modules are up to date." ;;
    app:config:status) echo "Config files are up to date." ;;
    queue:consumers:list) echo "async.operations.all" ;;
    deploy:mode:show) echo "Current application mode: developer." ;;
    module:status) printf 'Acme_Shop\nAcme_Lib\n' ;;
    config:show) [ "$2" = web/secure/base_url ] && echo "https://127.0.0.1:9/" ;;
esac
STUB
chmod +x "$BOX/bin/magento"

# --- preflight ------------------------------------------------------------------------------------------
(cd "$SHOP" && MODULES="Acme_Shop Acme_Lib" STRICT=1 OUTPUT_FILE="$WORK/pre.json" \
    bash "$ROOT/skills/deploy/scripts/preflight.sh" </dev/null >/dev/null 2>"$WORK/pre.err")
[ -s "$WORK/pre.json" ] || fail "preflight wrote no result: $(cat "$WORK/pre.err")"

case "$(check "$WORK/pre.json" phpstan)" in
    'fail '*'Class "Acme\Shop\Foo" not found'*) ;;
    *) fail "a backslash in a tool's output broke the result: $(check "$WORK/pre.json" phpstan)" ;;
esac
case "$(check "$WORK/pre.json" phpunit-unit)" in
    "pass all tests passed; exit 1 is"*"Tests: 2, Assertions: 3, PHPUnit Warnings: 1."*) ;;
    *) fail "the unit tests of a module in src/app/code did not run behind the runner: $(check "$WORK/pre.json" phpunit-unit)" ;;
esac
grep -q '^vendor/bin/phpunit -c dev/tests/unit/phpunit.xml.dist --no-coverage --colors=never app/code/Acme/Shop/Test/Unit vendor/acme/module-lib/Test/Unit$' "$BOX_LOG" \
    || fail "phpunit did not get paths relative to the Magento root: $(grep phpunit "$BOX_LOG")"
grep -q '^vendor/bin/phpcs --standard=Magento2 app/code/Acme/Shop vendor/acme/module-lib$' "$BOX_LOG" \
    || fail "phpcs did not get paths relative to the Magento root: $(grep phpcs "$BOX_LOG")"
grep -q 'src/app/code' "$BOX_LOG" && fail "a host path went through the runner: $(grep 'src/app/code' "$BOX_LOG")"

# A failed test stays a failure.
(cd "$SHOP" && PHPUNIT_BROKEN=1 MODULES="Acme_Shop" OUTPUT_FILE="$WORK/broken.json" \
    bash "$ROOT/skills/deploy/scripts/preflight.sh" </dev/null >/dev/null 2>&1)
case "$(check "$WORK/broken.json" phpunit-unit)" in
    "fail "*) ;;
    *) fail "failed unit tests did not fail the check: $(check "$WORK/broken.json" phpunit-unit)" ;;
esac

# A Test/Unit folder without a test, as create-dirs.sh leaves it, does not block the deploy.
(cd "$SHOP" && PHPUNIT_EMPTY=1 MODULES="Acme_Shop" OUTPUT_FILE="$WORK/empty.json" \
    bash "$ROOT/skills/deploy/scripts/preflight.sh" </dev/null >/dev/null 2>&1)
case "$(check "$WORK/empty.json" phpunit-unit)" in
    "skipped "*) ;;
    *) fail "a Test/Unit folder without tests was not skipped: $(check "$WORK/empty.json" phpunit-unit)" ;;
esac

case "$(check "$WORK/pre.json" module-registration:Acme_Lib)" in
    "pass "*container*) ;;
    *) fail "a module that is only in the container's vendor/ was not found there: $(check "$WORK/pre.json" module-registration:Acme_Lib)" ;;
esac
case "$(check "$WORK/pre.json" dependency-graph)" in
    "pass "*) ;;
    *) fail "a <sequence> target in the container's vendor/ counted as missing: $(check "$WORK/pre.json" dependency-graph)" ;;
esac

# The old vendor/ of the host is not an answer: a module that only it has is not installed.
(cd "$SHOP" && MODULES="Acme_Gone" OUTPUT_FILE="$WORK/gone.json" \
    bash "$ROOT/skills/deploy/scripts/preflight.sh" </dev/null >/dev/null 2>&1)
case "$(check "$WORK/gone.json" module-registration:Acme_Gone)" in
    "fail "*) ;;
    *) fail "a module of the host's old vendor/ passed: $(check "$WORK/gone.json" module-registration:Acme_Gone)" ;;
esac

# The stack is down: vendor/ was not looked up, and the result says so instead of "no package declares it".
sed -e 's/"runner_kind": "docker-compose"/"runner_kind": "null"/' -e 's/"runner": "bin\/clinotty"/"runner": ""/' \
    "$SHOP/.claude/.cache/context.json" > "$WORK/down.json"
(cd "$SHOP" && CONTEXT_FILE="$WORK/down.json" MODULES="Acme_Lib" OUTPUT_FILE="$WORK/predown.json" \
    bash "$ROOT/skills/deploy/scripts/preflight.sh" </dev/null >/dev/null 2>&1)
case "$(check "$WORK/predown.json" module-registration:Acme_Lib)" in
    "fail "*"NOT looked up"*) ;;
    *) fail "with the stack down, the result does not say that vendor/ was not looked up: $(check "$WORK/predown.json" module-registration:Acme_Lib)" ;;
esac

# --- pending: the queue consumer of the vendor module comes from the container ----------------------------
(cd "$SHOP" && MODULES="Acme_Lib" bash "$ROOT/skills/deploy/scripts/pending.sh" </dev/null >"$WORK/pending.txt" 2>&1)
grep -q 'acme.lib.sync (Acme_Lib)' "$WORK/pending.txt" \
    || fail "pending.sh did not read the module in the container's vendor/: $(cat "$WORK/pending.txt")"

# --- snapshot ---------------------------------------------------------------------------------------------
# generated/ is shared: a real directory on the host (tar does not follow the fixture's links).
mkdir -p "$SHOP/src/generated/code"
echo good > "$SHOP/src/generated/code/Proxy.php"
cat > "$BOX/app/etc/env.php" <<'PHP'
<?php return ['db' => ['connection' => ['default' => [
    'host' => 'db', 'dbname' => 'magento', 'username' => 'magento', 'password' => 'p w$1']]]];
PHP
# The client exists only in the container, and tells what it got.
cat > "$BOX_BIN/mysqldump" <<'STUB'
#!/usr/bin/env bash
case " $* " in *"p w"*) echo "PASSWORD IN ARGV" ;; esac
echo "-- dump of ${!#} from $* with [$MYSQL_PWD]"
STUB
chmod +x "$BOX_BIN/mysqldump"
echo real > "$BOX/vendor/acme/module-lib/real.txt"

out="$(cd "$SHOP" && OUTPUT_BASENAME=run bash "$ROOT/skills/deploy/scripts/snapshot.sh" "$WORK/out" \
    --include-db --include-vendor </dev/null 2>"$WORK/snap.err")" || fail "snapshot failed: $(cat "$WORK/snap.err")"
[ "$out" = "$WORK/out/run-snapshot.tar.gz" ] || fail "snapshot printed '$out'"
listing="$(tar -tzf "$WORK/out/run-snapshot.tar.gz" 2>/dev/null)"
grep -q '^generated/code/Proxy.php$' <<< "$listing" \
    || fail "the archive lacks generated/ with paths relative to the Magento root"
dump="$(gunzip < "$WORK/out/run-db.sql.gz" 2>/dev/null)"
case "$dump" in
    *"-h db -P 3306 -u magento magento with [p w\$1]"*) ;;
    *) fail "the dump did not run in the container with the connection of env.php: '$dump' $(cat "$WORK/snap.err")" ;;
esac
case "$dump" in *"PASSWORD IN ARGV"*) fail "the password was an argument of the dump tool" ;; esac
grep -q 'restore with:.*bin/clinotty env MYSQL_PWD=<pass> mysql -h db' "$WORK/snap.err" \
    || fail "the restore command does not go through the runner: $(grep restore "$WORK/snap.err")"
# vendor/ is not shared: it comes from the container, not from the old copy on the host.
grep -q '^vendor/acme/module-lib/real.txt$' <<< "$(tar -tzf "$WORK/out/run-snapshot-vendor.tar.gz" 2>/dev/null)" \
    || fail "--include-vendor did not archive the container's vendor/"
grep -q 'module-gone' <<< "$listing" && fail "the old vendor/ of the host was archived"

# A failed dump is no snapshot, and the tool's message survives.
printf '#!/usr/bin/env bash\necho "stub: access denied" >&2\nexit 2\n' > "$BOX_BIN/mysqldump"
(cd "$SHOP" && OUTPUT_BASENAME=bad bash "$ROOT/skills/deploy/scripts/snapshot.sh" "$WORK/out" --include-db \
    </dev/null >/dev/null 2>"$WORK/bad.err") && fail "a failed dump behind the runner exited 0"
grep -q 'stub: access denied' "$WORK/bad.err" || fail "the message of the dump tool was lost: $(cat "$WORK/bad.err")"
[ -e "$WORK/out/bad-db.sql.gz" ] && fail "a failed dump left a file"

# generated/ that the container does not share: the host copy is not the store's, so no snapshot.
sed 's/"generated", //' "$SHOP/.claude/.cache/context.json" > "$WORK/nogen.json"
(cd "$SHOP" && CONTEXT_FILE="$WORK/nogen.json" bash "$ROOT/skills/deploy/scripts/snapshot.sh" "$WORK/out2" \
    </dev/null >/dev/null 2>"$WORK/nogen.err") && fail "a snapshot of a generated/ that is not shared exited 0"
grep -q 'generated/ is not shared' "$WORK/nogen.err" || fail "no reason given: $(cat "$WORK/nogen.err")"

# The stack is down: PHP of the host must not dump "the" database.
(cd "$SHOP" && CONTEXT_FILE="$WORK/down.json" PATH="$BOX_BIN:$PATH" bash "$ROOT/skills/deploy/scripts/snapshot.sh" \
    "$WORK/out3" --include-db </dev/null >/dev/null 2>"$WORK/dbdown.err") && fail "--include-db with the stack down exited 0"
grep -q 'does not run' "$WORK/dbdown.err" || fail "no reason given: $(cat "$WORK/dbdown.err")"

# --- smoke: the address is the store's --------------------------------------------------------------------
(cd "$SHOP" && MODULES="Acme_Shop" OUTPUT_FILE="$WORK/smoke.json" bash "$ROOT/skills/deploy/scripts/smoke.sh" \
    </dev/null >/dev/null 2>&1)
grep -q '"base_url":"https://127.0.0.1:9/"' "$WORK/smoke.json" \
    || fail "smoke.sh did not take the base URL from the store: $(head -c 200 "$WORK/smoke.json")"
case "$(check "$WORK/smoke.json" base-url)" in
    "pass "*web/secure/base_url*) ;;
    *) fail "the result does not say where the base URL came from: $(check "$WORK/smoke.json" base-url)" ;;
esac
# No answer from the store: the guess is named as one.
sed 's/config:show) .*/config:show) ;;/' "$BOX/bin/magento" > "$WORK/magento" && cat "$WORK/magento" > "$BOX/bin/magento"
(cd "$SHOP" && MODULES="Acme_Shop" OUTPUT_FILE="$WORK/smoke2.json" bash "$ROOT/skills/deploy/scripts/smoke.sh" \
    </dev/null >/dev/null 2>&1)
case "$(check "$WORK/smoke2.json" base-url)" in
    "skipped "*guess*) ;;
    *) fail "a guessed base URL is not named as a guess: $(check "$WORK/smoke2.json" base-url)" ;;
esac

grep -q 'STDIN' "$BOX_LOG" && fail "a runner call got the caller's stdin"

[ "$FAIL" = 0 ] && echo "PASS: deploy reads and runs in the container what only the container has"
exit "$FAIL"
