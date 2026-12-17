#!/usr/bin/env bash
# review: discover-module.sh, static-tool-probe.sh and collect-evidence.sh. They tell the reviewer what is
# there. Something they miss is never reviewed, and a tool they call present or a check that did not run
# makes a module look better than it is.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

S="$PWD/skills/review/scripts"
. tests/lib/no-python-path.sh
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { "$@" >out 2>err </dev/null; rc=$?; }
has() { grep -qF -- "$1" out || fail "$2: no '$1' in: $(cat out)"; }
hasnt() { if grep -qF -- "$1" out; then fail "$2: unexpected '$1'"; fi; }
section() { awk -v t="== $1 ==" '$0 == t {on = 1; next} /^== /{on = 0} on' out; }

make_no_python_path "$WORK/plain"; rm -f plain/php
for t in xargs tee; do ln -s "$(command -v "$t")" "plain/$t"; done
mkdir with-rg; RG="$(command -v rg 2>/dev/null || true)"; [ -z "$RG" ] || ln -s "$RG" with-rg/rg

M=app/code/Acme/Note
mkdir -p $M/{etc/adminhtml,Model,view/frontend/templates,Test/Unit}
echo '<?php' > $M/registration.php
echo '<config><preference for="A" type="B"/></config>' > $M/etc/di.xml
echo '<config/>' > $M/etc/adminhtml/system.xml
printf '<?php\nfinal readonly class Note {\n  // TODO tidy\n  function a() { var_dump($_GET); }\n}\n' > $M/Model/Note.php
printf '<?php\ninterface Thing {}\n' > $M/Model/Thing.php
echo '<?php echo $block->escapeHtml(unserialize($x)) ?>' > $M/view/frontend/templates/a.phtml
echo '<?php class NoteTest {}' > $M/Test/Unit/NoteTest.php

# --- with ripgrep and without it the answer is the same
for tools in grep rg; do
    if [ "$tools" = rg ]; then [ -n "$RG" ] || continue; P="$WORK/with-rg:$WORK/plain"; else P="$WORK/plain"; fi

    run env PATH="$P" bash "$S/discover-module.sh" "$M"
    [ "$rc" = 0 ] || fail "discover-module ($tools): exit $rc, $(cat err)"
    for line in 'FOUND registration.php' 'FOUND etc/di.xml' 'FOUND etc/adminhtml/system.xml' \
        'FOUND view/frontend/templates (1 files)' 'FOUND Test/Unit (1 files)' 'files: 7' 'php: 4' 'xml: 2' 'phtml: 1'; do
        grep -qxF "$line" out || fail "discover-module ($tools): no line '$line' in: $(cat out)"
    done
    hasnt 'FOUND etc/acl.xml' "discover-module ($tools)"
    has 'final readonly class Note' "discover-module ($tools)"; has 'interface Thing' "discover-module ($tools)"
    section 'Magento XML surfaces' | grep -F '<preference' >/dev/null || fail "discover-module ($tools): di.xml is not listed"

    run env PATH="$P" bash "$S/collect-evidence.sh" "$M"
    [ "$rc" = 0 ] || fail "collect-evidence ($tools): exit $rc, $(cat err)"
    [ "$(section 'PHP parse check' | grep .)" = 'SKIPPED php lint: php not found' ] \
        || fail "collect-evidence ($tools): without php: $(section 'PHP parse check')"
    section 'Risk patterns' | grep 'Note.php:4' | grep -F var_dump >/dev/null || fail "collect-evidence ($tools): var_dump is missed"
    section 'Risk patterns' | grep 'a.phtml' >/dev/null || fail "collect-evidence ($tools): a template is missed"
    section 'Suppressions and TODOs' | grep 'Note.php:3' >/dev/null || fail "collect-evidence ($tools): the TODO is missed"
    section 'Magento DI and event surfaces' | grep '<preference' >/dev/null || fail "collect-evidence ($tools): the preference is missed"
    section 'Input and request access' | grep -F '$_GET' >/dev/null || fail "collect-evidence ($tools): \$_GET is missed"
    section 'Output and escaping' | grep escapeHtml >/dev/null || fail "collect-evidence ($tools): escapeHtml is missed"
done

# --- every file is parsed, also after a broken one. A stand-in for PHP, which exits 255 as php -l does.
mkdir php; cat > php/php <<'P'
#!/usr/bin/env bash
if grep -q BROKEN "$2"; then echo "Errors parsing $2"; exit 255; fi
echo "No syntax errors detected in $2"
P
chmod +x php/php
echo '<?php BROKEN' > $M/Model/A.php; echo '<?php BROKEN' > "$M/Model/Z z.php"
run env PATH="$WORK/php:$WORK/plain" bash "$S/collect-evidence.sh" "$M"
[ "$(section 'PHP parse check' | grep -c 'Errors parsing')" = 2 ] || fail "collect-evidence: broken files: $(section 'PHP parse check')"
hasnt 'No syntax errors' "collect-evidence"

# --- the probe lists tools and starts none
mkdir -p tools vendor/bin bin
for t in php xmllint composer semgrep; do printf '#!/usr/bin/env bash\necho "%s" >> "%s/started"\n' "$t" "$WORK" > "tools/$t"; done
cp tools/php vendor/bin/phpcs; cp tools/php bin/magento; chmod +x tools/* vendor/bin/phpcs bin/magento
run env PATH="$WORK/tools:$WORK/plain" bash "$S/static-tool-probe.sh" "$M"
[ "$rc" = 0 ] || fail "static-tool-probe: exit $rc"
for t in php composer semgrep vendor/bin/phpcs bin/magento; do grep -qE "^AVAILABLE $t " out || fail "static-tool-probe: $t is not found: $(cat out)"; done
for t in rg vendor/bin/phpstan vendor/bin/phpunit; do grep -qE "^MISSING +$t " out || fail "static-tool-probe: $t is not missing: $(cat out)"; done
has "vendor/bin/phpcs --standard=Magento2 $M" static-tool-probe
[ ! -e started ] || fail "static-tool-probe started $(cat started)"
mkdir bare
(cd bare && PATH="$WORK/plain" bash "$S/static-tool-probe.sh" "$WORK/$M") >out 2>err
hasnt AVAILABLE "static-tool-probe on a machine with nothing"

for s in discover-module collect-evidence static-tool-probe; do
    run bash "$S/$s.sh"; [ "$rc" = 2 ] || fail "$s without a path: exit $rc"
    run bash "$S/$s.sh" nowhere; [ "$rc" = 2 ] && [ ! -s out ] || fail "$s, a missing path: exit $rc"
done

[ "$FAIL" = 0 ] && echo "PASS: the review scripts name what is there, what is missing and what was not checked"
exit "$FAIL"
