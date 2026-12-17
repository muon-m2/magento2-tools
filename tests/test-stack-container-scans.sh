#!/usr/bin/env bash
# The scanners and probes of security, perf-audit, breeze-compat and debug on a project whose PHP container
# shares only part of the Magento root with the host (markshust/docker-magento with its default mounts):
#   * advisory-scan asks the container for vendor/bin/patch-status and for `composer audit`, and starts the
#     runner from the project root, without `cd`;
#   * the Magento root is the one of the context, not a guess from the folders of the host;
#   * the Redis probe goes through PHP behind the runner when the host has no redis-cli;
#   * the debug snapshot reads runner_kind: a stack that is down has no PHP, whatever the host has.
# The container is a stand-in, see the fixture.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source "$ROOT/tests/lib/stack-skill-fixture.sh"
stack_fixture "$WORK"
mkdir -p "$WORK/tmp" "$WORK/hostbin"
export TMPDIR="$WORK/tmp"

# A host without composer, php and redis-cli of its own: only what the tests need.
for tool in test chmod bash sh python3 cat head tr awk sed grep mktemp rm dirname basename timeout env date printf mkdir ls sort tail cut wc cp mv du find xargs tee uname; do
    path="$(command -v "$tool" 2>/dev/null)" && ln -s "$path" "$WORK/hostbin/$tool"
done
HOST_PATH="$WORK/hostbin"

sed -e 's/"runner_kind": "docker-compose"/"runner_kind": "null"/' -e 's/"runner": "bin\/clinotty"/"runner": ""/' \
    -e 's/"magento_cli": "[^"]*"/"magento_cli": null/' -e 's/"composer": "[^"]*"/"composer": null/' \
    "$SHOP/.claude/.cache/context.json" > "$WORK/down.json"

# --- advisory-scan ------------------------------------------------------------------------------------
echo '{"packages": []}' > "$SHOP/src/composer.lock"
cat > "$BOX/vendor/bin/patch-status" <<'STUB'
#!/usr/bin/env bash
echo '{"vulnerability_status": {"CVE-2099-0001": {"status": "VULNERABLE"}}}'
STUB
chmod +x "$BOX/vendor/bin/patch-status"
cat > "$BOX_BIN/composer" <<'STUB'
#!/usr/bin/env bash
echo '{"advisories": {"acme/lib": [{"title": "Box advisory", "severity": "high", "cve": "CVE-2099-0002", "reportedAt": "2099-01-01"}]}}'
exit 1
STUB
chmod +x "$BOX_BIN/composer"
# The host has no vendor/ at all, as after `bin/setup` with the default mounts.
[ -e "$SHOP/src/vendor" ] && fail "fixture: the host has a vendor/"

out="$(cd "$SHOP" && PATH="$HOST_PATH" bash "$ROOT/skills/security/scripts/advisory-scan.sh" </dev/null 2>"$WORK/adv.err")"
case "$out" in
    *"CVE-2099-0001"*) ;;
    *) fail "patch-status in the container's vendor/ was not run: $(cat "$WORK/adv.err")" ;;
esac
case "$out" in
    *"Box advisory"*) ;;
    *) fail "composer audit did not run behind the runner: $(cat "$WORK/adv.err")" ;;
esac
grep -q '"file": "src/composer.lock"' <<< "$out" || fail "the lock file is not the one of the context's Magento root"
grep -q 'not in the project root' "$WORK/adv.err" && fail "the runner was started after a cd"
grep -qx 'vendor/bin/patch-status --format json' "$BOX_LOG" || fail "patch-status call: $(cat "$BOX_LOG")"

# The stack is down: not "not installed", and no finding. The reason is on stderr for scanner_errors.
out="$(cd "$SHOP" && CONTEXT_FILE="$WORK/down.json" RUNNER=bin/clinotty RUNNER_KIND=docker-compose BOX=/nonexistent PATH="$HOST_PATH" \
    bash "$ROOT/skills/security/scripts/advisory-scan.sh" </dev/null 2>"$WORK/adv2.err")"
grep -q 'not installed' "$WORK/adv2.err" && fail "a runner that did not answer was read as 'patch-status not installed'"
grep -q 'did not answer' "$WORK/adv2.err" || fail "no word that the runner did not answer: $(cat "$WORK/adv2.err")"
grep -q 'NOT checked' "$WORK/adv2.err" || fail "no word that the advisories were not checked: $(cat "$WORK/adv2.err")"

# --- the Magento root comes from the context -------------------------------------------------------------
# A root that no guess finds ("shop"), next to a decoy app/code in the project root.
ODD="$WORK/odd"
mkdir -p "$ODD/.claude/.cache" "$ODD/shop/app/code/Acme/One/etc" "$ODD/shop/app/code/Acme/Two/etc" "$ODD/shop/app/etc" \
    "$ODD/app/code/Decoy/Mod/etc"
printf '{"magento_root": "shop", "runner": "", "runner_kind": "bare"}\n' > "$ODD/.claude/.cache/context.json"
for m in One Two; do
    printf '<config><preference for="Acme\\Api\\FooInterface" type="Acme\\%s\\Foo"/></config>\n' "$m" \
        > "$ODD/shop/app/code/Acme/$m/etc/di.xml"
done
out="$(cd "$ODD" && bash "$ROOT/skills/security/scripts/cross-module-scan.sh" 2>&1)"
grep -q 'shop/app/code/Acme/One/etc/di.xml' <<< "$out" \
    || fail "cross-module-scan did not scan the context's Magento root: $out"
(cd "$ODD" && PATH="$HOST_PATH" bash -x "$ROOT/skills/security/scripts/secret-scan.sh" >/dev/null 2>"$WORK/trace-secret")
grep -q 'SCAN_PATH=shop/app$' "$WORK/trace-secret" || fail "secret-scan did not scan the app/ tree of the context's Magento root"
for skill in security perf-audit breeze-compat; do
    (cd "$ODD" && TARGET_MODULE=site TARGET_PATH=. SCOPE=site DOCS_ROOT="$WORK/docs-$skill" PATCH_STATUS=0 \
        bash -x "$ROOT/skills/$skill/scripts/build-findings.sh" >/dev/null 2>"$WORK/trace-$skill")
    grep -q 'shop/app/code' "$WORK/trace-$skill" || fail "$skill build-findings.sh did not take the root from the context"
    grep -Eq '(static-perf|static-scan|cross-module-scan)\.sh (src/)?app/code' "$WORK/trace-$skill" \
        && fail "$skill build-findings.sh scanned a guessed root"
done

# --- Redis through PHP behind the runner -----------------------------------------------------------------
cat > "$BOX/app/etc/env.php" <<'PHP'
<?php return ['cache' => ['frontend' => ['default' => ['backend_options' => ['server' => 'redis', 'port' => '6379']]]]];
PHP
cat > "$BOX_BIN/php" <<'STUB'
#!/usr/bin/env bash
case "$1" in
    -v) echo "PHP 8.4.1 (cli) BOX" ;;
    -m) printf 'Core\nredis\n' ;;
    -r) [ -f "$3" ] && grep -q "'server' => 'redis'" "$3" && printf 'keyspace_hits:90\nkeyspace_misses:10\n' ;;
esac
STUB
chmod +x "$BOX_BIN/php"
printf '#!/usr/bin/env bash\necho "Magento CLI"\n' > "$BOX/bin/magento"; chmod +x "$BOX/bin/magento"
out="$(cd "$SHOP" && PATH="$HOST_PATH" bash "$ROOT/skills/perf-audit/scripts/runtime-checks.sh" </dev/null 2>"$WORK/rt.err")"
grep -q 'keyspace_hits:90' <<< "$out" || fail "no Redis stats through the runner: $(cat "$WORK/rt.err")"
grep -q '^php -r .* app/etc/env.php$' <(tr '\n' ' ' < "$BOX_LOG" | sed 's/ php -r /\nphp -r /g; s/ *$/\n/') \
    || fail "PHP did not get env.php relative to the Magento root: $(grep -c . "$BOX_LOG") calls"
# No answer is said, never a finding.
: > "$BOX_BIN/php"
out="$(cd "$SHOP" && PATH="$HOST_PATH" bash "$ROOT/skills/perf-audit/scripts/runtime-checks.sh" </dev/null 2>"$WORK/rt2.err")"
grep -q 'runtime-redis' <<< "$out" && fail "a Redis probe without an answer became a finding"
grep -q 'SKIP: runtime-checks: runtime-redis' "$WORK/rt2.err" || fail "the missing Redis probe is not on stderr: $(cat "$WORK/rt2.err")"

# --- debug snapshot ----------------------------------------------------------------------------------------
cat > "$BOX_BIN/php" <<'STUB'
#!/usr/bin/env bash
case "$1" in -v) echo "PHP 8.4.1 (cli) BOX" ;; -m) printf 'Core\nredis\n' ;; esac
STUB
printf '#!/usr/bin/env bash\necho "composer in the box: $*"\n' > "$BOX_BIN/composer"
# PHP and composer of the host are another environment.
printf '#!/usr/bin/env bash\necho "PHP 5.6 HOST"\n' > "$WORK/hostbin/php"
printf '#!/usr/bin/env bash\necho "composer of the host"\n' > "$WORK/hostbin/composer"
chmod +x "$WORK/hostbin/php" "$WORK/hostbin/composer"

out="$(cd "$SHOP" && PATH="$HOST_PATH" bash "$ROOT/skills/debug/scripts/snapshot.sh" </dev/null 2>&1)"
grep -q 'PHP 8.4.1 (cli) BOX' <<< "$out" || fail "the snapshot does not show PHP of the container"
grep -q 'composer in the box: outdated --direct' <<< "$out" || fail "composer outdated did not run behind the runner"
grep -q 'HOST\|of the host' <<< "$out" && fail "the snapshot shows PHP or composer of the host"

out="$(cd "$SHOP" && CONTEXT_FILE="$WORK/down.json" PATH="$HOST_PATH" bash "$ROOT/skills/debug/scripts/snapshot.sh" </dev/null 2>&1)"
grep -q 'HOST\|of the host' <<< "$out" && fail "with the stack down, the snapshot shows PHP or composer of the host"
grep -q "no PHP: the context found no runner" <<< "$out" || fail "with the stack down, the snapshot does not say that there is no PHP"

# Bare PHP with Magento in src/: PHP of the host, and Composer is told where the root is.
BARE="$WORK/bare"
mkdir -p "$BARE/.claude/.cache" "$BARE/src"
printf '{"magento_root": "src", "runner": "", "runner_kind": "bare", "composer": "composer", "magento_cli": null}\n' \
    > "$BARE/.claude/.cache/context.json"
printf '#!/usr/bin/env bash\necho "composer of the host: $*"\n' > "$WORK/hostbin/composer"
out="$(cd "$BARE" && PATH="$HOST_PATH" bash "$ROOT/skills/debug/scripts/snapshot.sh" </dev/null 2>&1)"
grep -q 'PHP 5.6 HOST' <<< "$out" || fail "bare PHP: the snapshot does not show PHP of the host"
grep -q 'composer of the host: --working-dir=src outdated --direct' <<< "$out" \
    || fail "bare PHP: composer did not get the Magento root: $(grep composer <<< "$out")"

grep -q 'STDIN' "$BOX_LOG" && fail "a runner call got the caller's stdin"

[ "$FAIL" = 0 ] && echo "PASS: scanners and probes ask the container, start the runner from the project root and say what they could not read"
exit "$FAIL"
