#!/usr/bin/env bash
# di-walk.sh and plugin-trace.sh give the same answer with the wiring index, without it, and with an index
# that is older than the files. tests/golden/debug-wiring.expected.txt holds the answers of the scripts as
# they were before the index existed: a disabled plugin, sortOrder, area overrides, a virtual type.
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
DEBUG="$ROOT/skills/debug/scripts"

QUESTIONS=(
    'di-walk.sh Magento\Catalog\Model\Thing'
    'di-walk.sh \Magento\Catalog\Api\ThingInterface'
    'di-walk.sh Acme\Shop\VirtualThing'
    'plugin-trace.sh --method=Magento\Catalog\Model\Thing::getPrice'
    'plugin-trace.sh --class=Magento\Catalog\Api\ThingInterface'
    'plugin-trace.sh --event=thing_save_after'
    'plugin-trace.sh --event=nothing_here'
)
# ask <out>: the raw answers, one after the other
ask() {
    local q
    for q in "${QUESTIONS[@]}"; do
        echo "### $q"
        bash "$DEBUG/${q%% *}" "${q#* }" || echo "exit $?"
    done > "$1" 2> "$1.err"
}
# The scripts list files in the order of the file system. normalise sorts entries of one sortOrder, after
# checking that the sortOrder itself is respected.
normalise() {
    python3 -I - "$1" <<'PY'
import json
import re
import sys
for part in re.split(r'(?m)^(?=### )', open(sys.argv[1], encoding='utf-8').read())[1:]:
    title, body = part.split('\n', 1)
    doc = json.loads(body)
    for value in doc.values():
        if isinstance(value, list):
            orders = [v.get('sortOrder', 0) for v in value]
            assert orders == sorted(orders), title
            value.sort(key=lambda v: (v.get('sortOrder', 0), json.dumps(v)))
    print(title + '\n' + json.dumps(doc, indent=1))
PY
}

make_wiring_project "$WORK/p"
cd "$WORK/p" || exit 1
ask "$WORK/direct"
[ ! -e .claude ] || fail "the debug scripts wrote an index"
normalise "$WORK/direct" > "$WORK/direct.norm" || fail "answers are not in sortOrder"
diff -u "$ROOT/tests/golden/debug-wiring.expected.txt" "$WORK/direct.norm" || fail "answers differ from the recorded ones"

bash "$ROOT/skills/context/scripts/build-wiring.sh" > /dev/null || fail "build-wiring.sh failed"
ask "$WORK/indexed"
cmp -s "$WORK/direct" "$WORK/indexed" || fail "the answer from the index differs from the direct one"

# The index is really read: a record altered in it, with the file unchanged, shows up.
sed 's/Acme\\\\Shop\\\\Observer\\\\Log/FromTheIndex/' .claude/.cache/wiring.json > "$WORK/altered"
cp "$WORK/altered" .claude/.cache/wiring.json
bash "$DEBUG/plugin-trace.sh" --event=thing_save_after | grep -q FromTheIndex || fail "the index is not used"

# An index that is older than the files: changed, added and removed files are all answered from the files.
bash "$ROOT/skills/context/scripts/build-wiring.sh" --no-cache > /dev/null
sed -i.bak 's/sortOrder="15"/sortOrder="16"/' app/code/Acme/Shop/etc/di.xml && rm app/code/Acme/Shop/etc/di.xml.bak
mkdir -p app/code/Acme/Shop/etc/webapi_soap
cp app/code/Acme/Shop/etc/adminhtml/di.xml app/code/Acme/Shop/etc/webapi_soap/di.xml
rm app/code/Acme/Off/etc/di.xml
ask "$WORK/stale"
mv .claude "$WORK/saved"
ask "$WORK/now"
cmp -s "$WORK/stale" "$WORK/now" || fail "an old index changes the answer"
grep -q '"sortOrder": 16' "$WORK/stale" || fail "the changed sortOrder is missing"
grep -q 'webapi_soap/di.xml' "$WORK/stale" || fail "the added file is missing"
grep -q 'Acme/Off' "$WORK/stale" && fail "the removed file is still there"

# A damaged index is the same as none.
for junk in '' '[]' '{"files":{"a":1}}' '{"code":'; do
    mkdir -p .claude/.cache; printf '%s' "$junk" > .claude/.cache/wiring.json
    ask "$WORK/junk"
    cmp -s "$WORK/junk" "$WORK/now" || fail "a damaged index ($junk) changes the answer"
done

# Files that cannot be read are named, with and without the index, and an entity is not expanded.
break_wiring_project "$WORK/p"
for with in none index; do
    rm -rf .claude
    [ "$with" = none ] || bash "$ROOT/skills/context/scripts/build-wiring.sh" > /dev/null
    ask "$WORK/broken"
    grep -q "WARN: di-walk: .*graphql/di.xml.*not well-formed" "$WORK/broken.err" || fail "$with: broken file not named"
    grep -q "WARN: di-walk: .*webapi_rest/di.xml.*entity" "$WORK/broken.err" || fail "$with: entity not named"
    grep -q 'aaaaaaaaaa' "$WORK/broken" && fail "$with: an XML entity was expanded"
done

# More files than fit into one environment variable (128 KiB).
for i in $(seq 1 700); do
    d="vendor/acme/module-$(printf '%0180d' "$i")/etc"
    mkdir -p "$d"; printf '<config/>' > "$d/di.xml"
done
bash "$DEBUG/di-walk.sh" 'Magento\Catalog\Model\Thing' 2>/dev/null | grep -q core_first || fail "a long file list breaks di-walk"
bash "$DEBUG/plugin-trace.sh" '--class=Magento\Catalog\Api\ThingInterface' 2>/dev/null | grep -q impl \
    || fail "a long file list breaks plugin-trace"

[ "$FAIL" = 0 ] || exit 1
echo "PASS: the debug scripts answer the same with and without the index"
