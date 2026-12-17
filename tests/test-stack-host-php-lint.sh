#!/usr/bin/env bash
# PHP syntax checks on a docker-magento project use the PHP of the container, not the host's.
#
# verify-form.sh, verify-listing.sh and review's collect-evidence.sh called the host's `php -l`. A host
# without PHP skipped the check, and a host with another PHP version judged the code by the wrong
# rules. Now they take the runner of the context, give it the path as the container sees it, and
# report the path on the host.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source tests/lib/stack-skill-fixture.sh
stack_fixture "$WORK"
stack_php_stub

# On the host: a php that must not be used.
mkdir -p "$WORK/path"
printf '#!/usr/bin/env bash\necho "host php $*" >> "%s/host.log"\necho "No syntax errors detected"\n' "$WORK" > "$WORK/path/php"
chmod +x "$WORK/path/php"

MOD="$BOX/app/code/Acme/Faq"
mkdir -p "$MOD/Controller/Adminhtml/Faq" "$MOD/Model/Faq" "$MOD/etc" "$MOD/view/adminhtml/ui_component"
printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/Controller/Adminhtml/Faq/Save.php"
printf '<?php\ndeclare(strict_types=1);\n' > "$MOD/Model/Faq/DataProvider.php"
echo '<config/>' > "$MOD/etc/acl.xml"
echo '<form/>' > "$MOD/view/adminhtml/ui_component/acme_faq_form.xml"
echo '<listing/>' > "$MOD/view/adminhtml/ui_component/acme_faq_listing.xml"

run() { # <script> → OUT, RC
    : > "$BOX_LOG"; rm -f "$WORK/host.log"
    OUT="$(cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$ROOT/$1" src/app/code/Acme/Faq 2>&1 </dev/null)"; RC=$?
}
in_container() { # <label>
    [ ! -e "$WORK/host.log" ] || fail "$1 used the host's php: $(cat "$WORK/host.log")"
    grep -q 'app/code/Acme/Faq/Controller/Adminhtml/Faq/Save.php' "$BOX_LOG" || fail "$1 did not lint in the container: $(cat "$BOX_LOG")"
    if grep -q 'src/app/code' "$BOX_LOG"; then fail "$1 gave the container a host path: $(cat "$BOX_LOG")"; fi
}

for script in skills/admin-form/scripts/verify-form.sh skills/admin-listing/scripts/verify-listing.sh; do
    run "$script"
    [ "$RC" = 0 ] || fail "$script fails on good files: $OUT"
    grep -q 'PHP lints clean' <<< "$OUT" || fail "$script does not say that PHP was checked: $OUT"
    in_container "$script"
done
run skills/review/scripts/collect-evidence.sh
in_container collect-evidence.sh
if grep -q 'SKIPPED php lint' <<< "$OUT"; then fail "collect-evidence.sh skipped the PHP check"; fi

# A broken file is reported with the path on the host.
printf '<?php\nBROKEN\n' > "$MOD/Controller/Adminhtml/Faq/Save.php"
run skills/admin-form/scripts/verify-form.sh
[ "$RC" = 1 ] || fail "verify-form.sh passes a broken controller (rc $RC): $OUT"
grep -q 'PHP INVALID: src/app/code/Acme/Faq/Controller/Adminhtml/Faq/Save.php' <<< "$OUT" || fail "verify-form.sh does not name the host path: $OUT"
run skills/review/scripts/collect-evidence.sh
grep -q '^src/app/code/Acme/Faq/Controller/Adminhtml/Faq/Save.php: .*syntax error' <<< "$OUT" || fail "collect-evidence.sh does not report the parse error: $(head -5 <<< "$OUT")"

# Without a context the host's PHP is used, as before.
rm "$SHOP/.claude/.cache/context.json"
printf '<?php\n' > "$MOD/Controller/Adminhtml/Faq/Save.php"
run skills/admin-form/scripts/verify-form.sh
[ "$RC" = 0 ] && grep -q 'host php -l' "$WORK/host.log" 2>/dev/null || fail "verify-form.sh without a context does not use the host's php: $OUT"

[ "$FAIL" -eq 0 ] && echo "PASS: admin verify scripts and review evidence lint PHP in the container of the stack"
exit "$FAIL"
