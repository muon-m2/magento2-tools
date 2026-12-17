#!/usr/bin/env bash
# verify-created.sh checks the syntax of EVERY PHP file, with one `docker compose exec` for all of them.
#
# `docker compose exec -T` reads stdin. The check used to start one exec per file inside a loop that
# read the file list from stdin, so the first exec swallowed the rest of the list and "All PHP files
# pass syntax check" was printed after one file. Same defect class as deploy's execute-plan.sh
# (tests/test-deploy-execute-plan-stdin.sh).
#
# A runner that stops early must never read as a pass either: files it did not reach are failures.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

SCRIPT="$PWD/skills/module-create/scripts/verify-created.sh"
[ -f "$SCRIPT" ] || { echo "FAIL: $SCRIPT not found"; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

# A `docker` stand-in: a php compose service is running, and `compose exec -T` behaves like the real
# one — it drains its stdin — before it runs the command with the container's own php.
BIN="$WORK/bin"; INSIDE="$WORK/inside"; mkdir -p "$BIN" "$INSIDE"
cat > "$BIN/docker" <<'SH'
#!/usr/bin/env bash
case "$*" in
    "compose ps php") echo "acme-php   php   running"; exit 0 ;;
    "compose exec -T -u magento php "*) ;;
    *) exit 1 ;;
esac
cat >/dev/null
shift 6
case "$*" in *-l*) echo exec >> "$EXEC_LOG" ;; esac
PATH="$INSIDE:$PATH" exec "$@"
SH
cat > "$INSIDE/php" <<'SH'
#!/usr/bin/env bash
[ "$1" = -v ] && { echo "PHP 8.5.0 (cli)"; exit 0; }
[ "$1" = -l ] || exit 1
shift
# Before PHP 8.3 `php -l a b` checks only the first file.
printf '%s\n' "$1" >> "$LINT_LOG"
if [ "${DIE_AT:-}" = "$(basename "$1")" ]; then kill -9 "$PPID"; sleep 1; exit 137; fi
if grep -q BROKEN "$1"; then
    echo "PHP Parse error:  syntax error, unexpected end of file in $1 on line 3"
    echo "Errors parsing $1"
    exit 255
fi
echo "No syntax errors detected in $1"
SH
chmod +x "$BIN/docker" "$INSIDE/php"

MOD="$WORK/app/code/Acme/Probe"
mkdir -p "$MOD/Model" "$MOD/etc"
for f in registration.php Model/Alpha.php "Model/With Space.php" Model/Gamma.php; do
    printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/$f"
done

check() { # check [VAR=value]
    : > "$WORK/lint.log"; : > "$WORK/exec.log"
    env PATH="$BIN:$PATH" INSIDE="$INSIDE" LINT_LOG="$WORK/lint.log" EXEC_LOG="$WORK/exec.log" VERBOSE=1 "$@" \
        bash "$SCRIPT" "$MOD" >"$WORK/out.txt" 2>&1 </dev/null
}
count() { wc -l < "$1" | tr -d ' '; }

check
expected="$(find "$MOD" -type f -name '*.php' | wc -l | tr -d ' ')"
[ "$(count "$WORK/lint.log")" = "$expected" ] \
    || fail "$(count "$WORK/lint.log") of $expected PHP files were syntax-checked through the Docker runner"
[ "$(count "$WORK/exec.log")" = 1 ] || fail "$(count "$WORK/exec.log") docker exec calls for $expected files, expected 1"
grep -q '✓  All PHP files pass syntax check' "$WORK/out.txt" || fail "good files did not pass: $(grep -i syntax "$WORK/out.txt")"

# Two broken files, neither first nor last only: both are named, with PHP's own message.
printf '<?php\nBROKEN {\n' > "$MOD/Model/Alpha.php"
printf '<?php\nBROKEN {\n' > "$MOD/Model/With Space.php"
check && fail "a module with syntax errors exits 0"
grep -qxF '  ✗  PHP syntax error: Model/Alpha.php' "$WORK/out.txt" || fail "Model/Alpha.php is not reported"
grep -qxF '  ✗  PHP syntax error: Model/With Space.php' "$WORK/out.txt" || fail "'Model/With Space.php' is not reported"
grep -qF "     PHP Parse error:  syntax error, unexpected end of file in $MOD/Model/Alpha.php on line 3" "$WORK/out.txt" \
    || fail "PHP's message is not shown"
[ "$(grep -c 'PHP syntax error' "$WORK/out.txt")" = 2 ] || fail "expected 2 syntax errors, got: $(grep 'PHP syntax error' "$WORK/out.txt")"
grep -q 'All PHP files pass syntax check' "$WORK/out.txt" && fail "a pass was printed next to the errors"
printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/Model/Alpha.php"
printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/Model/With Space.php"

# The container stops half way: the files it did not reach are failures.
check DIE_AT=Gamma.php && fail "a runner that stopped early exits 0"
grep -q 'PHP syntax error: Model/Gamma.php' "$WORK/out.txt" || fail "a file the runner did not finish is not reported"
grep -q 'All PHP files pass syntax check' "$WORK/out.txt" && fail "a pass was printed although the runner stopped early"

[ "$FAIL" = 0 ] && echo "PASS: verify-created syntax-checks all $expected PHP files in one docker exec"
exit "$FAIL"
