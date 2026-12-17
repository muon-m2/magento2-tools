#!/usr/bin/env bash
# "Runner: php" in CLAUDE.md means PHP on the host. A runner is put in front of `php …`, so taking the hint
# literally gave `php php …`. Also: no SKILL.md cuts a version out of the output of skill-version.sh, which has
# more than one line; --bare prints the version alone.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }
ROOT="$PWD"; FAIL=0
WORK="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/shop/app/etc"
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/bin/docker"
chmod +x "$WORK/bin/docker"; echo '{}' > "$WORK/shop/composer.json"

PHP="$(php -r "echo PHP_VERSION;")"

check() { # check <hint> <expected>
    printf '# Shop\n\nRunner: %s\n' "$1" > "$WORK/shop/CLAUDE.md"
    got="$(cd "$WORK/shop" && PATH="$WORK/bin:$PATH" bash "$ROOT/skills/context/scripts/resolve-context.sh" --no-cache 2>/dev/null \
        | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(repr(d["runner"]), d["runner_kind"], d["php_version"], d["resolution_source"]["runner"])')"
    [ "$got" = "$2" ] || { echo "FAIL: Runner: $1: got $got, expected $2"; FAIL=1; }
}
check php "'' bare $PHP CLAUDE.md hint"
check '`php`' "'' bare $PHP CLAUDE.md hint"
check "env X=1" "'env X=1' custom $PHP CLAUDE.md hint"

if grep -rnE 'skill-version\.sh[^|]*\|[^|]*(sed|cut|awk)' skills --include=SKILL.md; then
    echo "FAIL: use skill-version.sh --bare for the version alone"; FAIL=1
fi
[ "$FAIL" -eq 0 ] && echo "PASS: a php runner hint is the host, and versions are read with --bare"
exit "$FAIL"
