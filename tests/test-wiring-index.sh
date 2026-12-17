#!/usr/bin/env bash
# The wiring index: right answers about a known tree, never from an old state, never silent about a gap,
# and safe with hostile XML. Fixture: tests/lib/wiring-fixture.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
# shellcheck source=lib/wiring-fixture.sh
source "$ROOT/tests/lib/wiring-fixture.sh"
BUILD="$ROOT/skills/context/scripts/build-wiring.sh"
QUERY="$ROOT/skills/context/scripts/wiring-query.sh"
INDEX=.claude/.cache/wiring.json

# ask <expected exit code> <args…>: the answer goes to $WORK/out
ask() {
    local want="$1" rc; shift
    bash "$QUERY" "$@" > "$WORK/out" 2> "$WORK/err"; rc=$?
    [ "$rc" = "$want" ] || { fail "$* exits $rc, expected $want"; sed 's/^/    /' "$WORK/err"; }
}
has()    { grep -qF -- "$1" "$WORK/out" || { fail "missing: $1"; sed 's/^/    /' "$WORK/out"; }; }
has_not() { if grep -qF -- "$1" "$WORK/out"; then fail "unexpected: $1"; fi; }

make_wiring_project "$WORK/p"
cd "$WORK/p" || exit 1
THING='Magento\Catalog\Model\Thing'

# --- answers -----------------------------------------------------------------------------------------
ask 0 "--class=$THING"
has 'core_second: (no class) disabled=true [global] Acme_Shop app/code/Acme/Shop/etc/di.xml:5'
has '=> everywhere: disabled'
has '=> adminhtml: runs Acme\Shop\Plugin\AdminPricePlugin sortOrder=5; frontend: disabled; all other areas: runs Acme\Shop\Plugin\PricePlugin sortOrder=15'
# A disabled module disables nothing.
has 'audit: (no class) disabled=true [global] Acme_Off (module disabled)'
has '=> everywhere: runs Acme\Audit\Plugin\Missing sortOrder=0'
has 'linked: Acme\Linked\Plugin sortOrder=30 [global] Acme_Linked vendor/acme/module-linked/etc/di.xml:1'
has 'Acme\Shop\VirtualThing extends Magento\Catalog\Model\Thing'
has '$logger = Acme\Logger (object)'
has_not 'on_virtual'
has_not 'Fake'
has '1 more in test fixtures'
has 'not covered: PHP code'
has_not 'INCOMPLETE'
[ "$(grep -c 'shop_price: ' "$WORK/out")" = 3 ] || fail "a linked copy of a module is counted twice"
cp "$WORK/out" "$WORK/first"
ask 0 '--class=\\Magento\\Catalog\\Model\\Thing'
cmp -s "$WORK/out" "$WORK/first" || fail "doubled and leading backslashes change the answer"
ask 0 "--class=$THING" --all
has 'fake: Fake\P [global] Example_Module (test fixture)'

# Acme_Audit sorts first by name and wins through its sequence. Acme_Off comes last and is disabled.
ask 0 '--class=Magento\Catalog\Api\ThingInterface'
has 'Acme\Audit\Model\Thing [global] used, Acme_Audit'
has 'Acme\Shop\Model\Thing [global] overridden by Acme_Audit, Acme_Shop'
has 'Acme\Off\Model\Thing [global] not used, Acme_Off (module disabled)'
has 'GET /V1/things/:id -> Magento\Catalog\Api\ThingInterface::get acl=Magento_Catalog::things'
ask 0 '--class=Acme\Logger'
has 'Acme\PrimaryLogger [global] used, app/etc app/etc/di.xml:1'
has 'Magento\Catalog\Model\Thing $logger'
ask 0 '--class=Acme\Shop\Model\One';      has 'Magento\Catalog\Model\Thing $pool'
ask 0 '--class=Acme\Shop\Block\Price';    has 'block price [frontend] Magento_Catalog'
ask 0 '--class=Acme\Shop\Cron\Clean';     has 'default/acme_clean Acme\Shop\Cron\Clean::execute 0 * * * *'
ask 0 '--class=Acme\Shop\Model\Consumer'; has 'consumer name=acme.thing queue=acme.things'
ask 0 '--class=Acme\Shop\Observer\Log';   has 'thing_save_after as shop_log'
ask 0 --event=thing_save_after
has '=> frontend: disabled; all other areas: runs Acme\Shop\Observer\Log'
ask 0 --table=catalog_thing
has 'catalog_thing columns: shop_note Acme_Shop app/code/Acme/Shop/etc/db_schema.xml:2'
has 'acme_note.thing_id Acme_Shop'
ask 0 --route=/V1/things/7;      has '/V1/things/:id'; has_not '/V1/things/search'
ask 0 --route=/rest/default/V1/things; has 'REST routes below it'; has '/V1/things/search'
ask 0 --route=catalog/thing/view; has 'frontName=catalog id=catalog Magento_Catalog [frontend]'
ask 0 --handle=catalog_thing_view; has '[frontend] 1 blocks Magento_Catalog'
ask 0 --topic=acme.things;       has 'class=Acme\Shop\Model\Consumer::process'
ask 0 --module=Acme_Audit;       has 'enabled, load order 4 of 5, after: Acme_Shop'
ask 0 --class=Thing;             has 'nothing declares or uses it in XML. Similar names: '
ask 0 "--class=$THING" --limit=2; has 'more lines, add --limit=0'
ask 2; ask 2 --event=a --table=b; ask 2 --event=a --nope; ask 2 --event=a --limit=x; ask 2 --event=

# --- freshness: every kind of change is noticed without a rebuild ----------------------------------------
state() { bash "$BUILD" --check > "$WORK/state" 2>&1; echo $?; }
[ "$(state)" = 0 ] || fail "--check after a query: $(cat "$WORK/state")"

SHOP=app/code/Acme/Shop/etc
cp -p "$SHOP/events.xml" "$WORK/keep"
# Same size, same date: only ctime differs. Waiting moves the file out of the window that compares content.
sleep 3.2; rm -f "$INDEX"; ask 0 --event=thing_save_after
grep -q '"sha"' "$INDEX" && fail "old files are still compared by content"
# Only now: an index of new files is written once more when they leave that window.
before="$(cat "$INDEX")"; ask 0 --event=x; [ "$(cat "$INDEX")" = "$before" ] || fail "the index is rewritten without a change"
sed 's/Observer\\Log/Observer\\Lag/' "$WORK/keep" > "$SHOP/events.xml"; touch -r "$WORK/keep" "$SHOP/events.xml"
[ "$(state)" = 1 ] || fail "--check misses a change that keeps size and date"
ask 0 --event=thing_save_after; has 'Acme\Shop\Observer\Lag'; has_not 'Observer\Log'

# A write at the same moment as the read: make every time equal and let only the content differ.
python3 -I -B - "$ROOT/skills/context/scripts/lib" "$SHOP/events.xml" <<'PY' || fail "a write right after the read is not noticed"
import os
import sys
sys.path.insert(0, sys.argv[1])
import wiring
path = sys.argv[2]
os.utime(path)  # "just now", however slow this machine is
entry = wiring.entry_for(path, 'events')
assert 'sha' in entry, 'a file changed just now is not marked'
with open(path, 'r+b') as fh:
    data = fh.read()
    fh.seek(0)
    fh.write(data.replace(b'Lag', b'Lug'))
entry['sig'] = wiring.signature(os.stat(path))
assert not wiring.unchanged(path, entry)
PY

mkdir -p app/code/Acme/New/etc
mod app/code/Acme/New Acme_New Acme_Audit
printf '<config><preference for="Magento\\Catalog\\Api\\ThingInterface" type="Acme\\New\\T"/></config>\n' > app/code/Acme/New/etc/di.xml
ask 0 '--class=Magento\Catalog\Api\ThingInterface'
has 'Acme\New\T [global] not used, Acme_New (module disabled)'
sed -i.bak "s/'Acme_Off' => 0/'Acme_Off' => 0, 'Acme_New' => 1/" app/etc/config.php
ask 0 '--class=Magento\Catalog\Api\ThingInterface'
has 'Acme\New\T [global] used, Acme_New'
has 'Acme\Audit\Model\Thing [global] overridden by Acme_New'
rm -r app/code/Acme/New
ask 0 '--class=Magento\Catalog\Api\ThingInterface'
has_not 'Acme\New'; has 'Acme\Audit\Model\Thing [global] used'
mv vendor/acme/module-linked "$WORK/link"; ask 0 "--class=$THING"; has_not 'Acme\Linked'; mv "$WORK/link" vendor/acme/module-linked

# Another version of the parser, another root, junk: never used.
for change in 's/"code":"[0-9a-f]*"/"code":"0"/' 's/"root":"."/"root":"other"/' 's/^./[/'; do
    ask 0 --event=thing_save_after; cp "$WORK/out" "$WORK/good"
    sed -e "$change" -e 's/Acme\\\\Shop\\\\Observer\\\\Old/Planted/' "$INDEX" > "$WORK/i" && cp "$WORK/i" "$INDEX"
    ask 0 --event=thing_save_after
    cmp -s "$WORK/out" "$WORK/good" || fail "an index changed by '$change' is trusted"
done

# No write access costs time, not the answer. Nothing but the index is written.
chmod a-w .claude/.cache; printf '\n' >> "$SHOP/events.xml"
if ! touch .claude/.cache/probe 2>/dev/null; then
    ask 0 --event=thing_save_after; has 'shop_old'
    grep -q 'WARN: wiring: index not saved' "$WORK/err" || fail "no warning about the index that was not saved"
fi
chmod u+w .claude/.cache; rm -f .claude/.cache/probe
[ "$(find .claude -type f)" = "$INDEX" ] || fail "other files in .claude: $(find .claude -type f)"

# --- gaps are reported, for the questions they matter to -----------------------------------------------------
break_wiring_project "$WORK/p"
ask 1 "--class=$THING"
has 'INCOMPLETE: 2 not fully read'
has 'app/code/Acme/Shop/etc/graphql/di.xml: not well-formed'
has 'app/code/Acme/Shop/etc/webapi_rest/di.xml: a value is an XML entity, which is not expanded'
has_not 'aaaaaaaaaa'
ask 0 --table=catalog_thing; has_not 'INCOMPLETE'
bash "$BUILD" > "$WORK/out"; has 'not fully read: app/code/Acme/Shop/etc/graphql/di.xml: not well-formed'
rm -r "$SHOP/graphql" "$SHOP/webapi_rest"

mkdir "$SHOP/graphql"; mkfifo "$SHOP/graphql/di.xml"
ask 1 "--class=$THING"; has 'graphql/di.xml: not a regular file'
rm "$SHOP/graphql/di.xml"; head -c 11000000 /dev/zero > "$SHOP/graphql/di.xml"
ask 1 "--class=$THING"; has 'graphql/di.xml: larger than 10 MB'
rm "$SHOP/graphql/di.xml"; ln -s /nonexistent/di.xml "$SHOP/graphql/di.xml"
ask 1 "--class=$THING"; has 'graphql/di.xml: No such file'
rm -r "$SHOP/graphql"
# A link to a directory above the project would index the whole disk.
ln -s / vendor/acme/everything
ask 1 --event=thing_save_after; has 'vendor/acme/everything: symbolic link not followed'
rm vendor/acme/everything
if [ "$(id -u)" != 0 ]; then
    chmod 000 "$SHOP/frontend"; ask 1 "--class=$THING"; has 'app/code/Acme/Shop/etc/frontend: Permission denied'
    chmod 755 "$SHOP/frontend"
fi
mod app/code/Acme/Loop Acme_Loop Acme_Loop2; mod app/code/Acme/Loop2 Acme_Loop2 Acme_Loop
ask 1 '--class=Magento\Catalog\Api\ThingInterface'
has 'circular <sequence>'; has 'are guesses'
rm -r app/code/Acme/Loop app/code/Acme/Loop2
mv app/etc/config.php "$WORK/config.php"; ask 0 --event=thing_save_after
has 'disabled modules are not recognised'; mv "$WORK/config.php" app/etc/config.php

# --- hostile XML -------------------------------------------------------------------------------------------------
python3 -I -B - "$ROOT/skills/context/scripts/lib" <<'PY' || fail "hostile XML"
import signal
import sys
import time
sys.path.insert(0, sys.argv[1])
import wiring

signal.alarm(60)  # without its limits the parser is busy for hours


def verdict(data):
    started = time.time()
    try:
        out = ''.join(n.text + ''.join(n.attrs.values()) for n in wiring.parse_xml(data).walk())
    except wiring.Unreadable as exc:
        out = 'REFUSED ' + str(exc)
    assert time.time() - started < 20, 'too slow: %r' % data[:60]
    return out


def doctype(inner, body):
    return b'<!DOCTYPE a [' + inner + b']>' + body


assert verdict(doctype(b'<!ENTITY x "boom">', b'<a b="&x;">&x;</a>')) == '&x;&x;'
assert verdict(doctype(b'<!ENTITY x SYSTEM "file:///etc/hostname">', b'<a>&x;</a>')) == '&x;'
assert verdict(b'<!DOCTYPE a SYSTEM "x.dtd"><a b="&x;"/>') == '&x;'
assert verdict(doctype(b'<!ENTITY % p "x">', b'<a/>')).startswith('REFUSED')
utf16 = '<?xml version="1.0" encoding="utf-16"?><!DOCTYPE a [<!ENTITY x "boom">]><a>&x;</a>'.encode('utf-16')
assert verdict(utf16).startswith('REFUSED')
assert verdict(doctype(b'<!ATTLIST b c CDATA "' + b'x' * 10 ** 6 + b'">', b'<a>' + b'<b/>' * 10 ** 5 + b'</a>')).startswith('REFUSED')
assert verdict(b'<a xmlns:p="' + b'x' * 10 ** 6 + b'">' + b'<p:b/>' * 10 ** 5 + b'</a>').startswith('REFUSED')
assert verdict(b'<a/>' * 2).startswith('REFUSED') and verdict(b'').startswith('REFUSED')
assert verdict(b'<a>' * 10 ** 5 + b'</a>' * 10 ** 5) == ''
assert verdict(b'<a>' + b'<b/>' * 400000 + b'</a>').startswith('REFUSED')
PY
# A line break in an attribute cannot forge a line of the answer.
printf '<config><event name="forge"><observer name="a&#10;INCOMPLETE: x" instance="B&#x9b;2J"/></event></config>\n' > "$SHOP/events.xml"
ask 0 --event=forge
grep -q '^INCOMPLETE' "$WORK/out" && fail "an attribute forges a line"
grep -q "$(printf '\302\233')" "$WORK/out" && fail "an escape sequence is printed"

# --- no project, src layout, and the context --------------------------------------------------------------------------
mkdir "$WORK/empty"; cd "$WORK/empty" || exit 1
ask 2 --event=x; grep -q 'no Magento root' "$WORK/err" || fail "no message about the missing root"
[ -z "$(ls -A)" ] || fail "files written where there is no project"
mkdir "$WORK/outer"; mv "$WORK/p" "$WORK/outer/src"; rm -rf "$WORK/outer/src/.claude"; cd "$WORK/outer" || exit 1
ask 0 "--class=$THING"; has 'vendor/magento/module-catalog'; has 'Acme_Shop src/app/code/Acme/Shop/etc/di.xml:4'
mv src web; mkdir -p .claude/.cache; printf '{"magento_root":"web","module_dir":"web/app/code"}' > .claude/.cache/context.json
ask 0 "--class=$THING"; has 'Acme_Shop web/app/code/Acme/Shop/etc/di.xml:4'

[ "$FAIL" = 0 ] || exit 1
echo "PASS: the wiring index answers right, notices every change and names every gap"
