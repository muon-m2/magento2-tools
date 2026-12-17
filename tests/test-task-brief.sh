#!/usr/bin/env bash
# task-brief.sh: one page with the facts a subagent needs, and the same honesty about gaps as the index.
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

brief() {
    local want="$1" rc; shift
    bash "$ROOT/skills/context/scripts/task-brief.sh" "$@" > "$WORK/out" 2> "$WORK/err"; rc=$?
    [ "$rc" = "$want" ] || { fail "$* exits $rc, expected $want"; sed 's/^/    /' "$WORK/err"; }
}
has()    { grep -qF -- "$1" "$WORK/out" || { fail "missing: $1"; sed 's/^/    /' "$WORK/out"; }; }
has_not() { if grep -qF -- "$1" "$WORK/out"; then fail "unexpected: $1"; fi; }

make_wiring_project "$WORK/p"
cd "$WORK/p" || exit 1
printf '{"name":"acme/module-shop","version":"1.2.0"}\n' > app/code/Acme/Shop/composer.json
printf '{"require":{"acme/module-shop":"^1.0"}}\n' > app/code/Acme/Audit/composer.json

brief 0 Acme_Shop Thing 'Acme\Shop\Plugin\PricePlugin' Nope
has 'app/code/Acme/Shop, enabled, load order 2 of 5, after: Magento_Catalog'
has 'composer: acme/module-shop 1.2.0'
has 'Plugin/: PricePlugin'
has 'Acme\Shop\Plugin\AdminPricePlugin on Magento\Catalog\Model\Thing sortOrder=5 [adminhtml] app/code/Acme/Shop/etc/adminhtml/di.xml:3'
has 'plugin Acme\Audit\Plugin\Missing on Acme\Shop\Model\One [global] Acme_Audit app/code/Acme/Audit/etc/di.xml:7'
has 'load after it (module.xml): Acme_Audit'
has 'require it (composer.json): Acme_Audit'
has 'PHP of Acme_Audit names its classes in 1 files, e.g. app/code/Acme/Audit/Model/Thing.php'
has 'not complete: PHP of Magento_* modules was not searched'
has 'replaces Magento\Catalog\Api\ThingInterface in the whole [global] area, but Acme_Audit overrides that'
has 'around plugin Acme\Shop\Plugin\PricePlugin::aroundGetPrice on Magento\Catalog\Model\Thing app/code/Acme/Shop/Plugin/PricePlugin.php:6'
has 'changes table catalog_thing of Magento_Catalog'
has 'job names Acme\Shop\Cron\Clean, but app/code/Acme/Shop/Cron/Clean.php does not exist'
has 'the module has no PHP tests'
has 'app/code/Acme/Shop/Model/Thing.php:7 extends \Magento\Catalog\Model\Thing implements'
has 'public methods: __construct:9, make:11'
has 'no such class in this module'
has_not 'hidden'
has_not 'Fake'
[ "$(wc -l < "$WORK/out")" -le 90 ] || fail "the brief has $(wc -l < "$WORK/out") lines"
cp "$WORK/out" "$WORK/by-name"
brief 0 app/code/Acme/Shop Thing 'Acme\Shop\Plugin\PricePlugin' Nope
cmp -s "$WORK/out" "$WORK/by-name" || fail "a path and a module name give different briefs"
[ "$(find . -newer app/code/Acme/Audit/composer.json -type f)" = ./.claude/.cache/wiring.json ] || fail "writes more than the index"

# The table belongs to Magento_Catalog, which sees the change from outside.
brief 0 Magento_Catalog; has 'table catalog_thing columns: shop_note Acme_Shop'
brief 0 Acme_Off; has 'the module is disabled or not installed, none of its wiring is active'
# Two modules set one preference and nothing orders them.
mod app/code/Acme/Rival Acme_Rival
printf '<config><preference for="Magento\\Catalog\\Api\\ThingInterface" type="R"/></config>\n' > app/code/Acme/Rival/etc/di.xml
sed -i.bak "s/'Acme_Off' => 0/'Acme_Off' => 0, 'Acme_Rival' => 1/" app/etc/config.php
brief 0 Acme_Shop; has 'no <sequence> fixes the order with Acme_Rival, which sets the same preference'

brief 2 Acme_Sho; grep -q 'similar: Acme_Shop' "$WORK/err" || fail "no similar module named"
brief 2; brief 2 Acme_Shop --nope
break_wiring_project "$WORK/p"; brief 1 Acme_Shop; has 'INCOMPLETE: 2 not fully read'

[ "$FAIL" = 0 ] || exit 1
echo "PASS: the task brief names files, extension points, dependents and risks"
