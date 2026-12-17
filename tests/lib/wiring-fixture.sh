# shellcheck shell=bash
# wiring-fixture.sh — sourced by the tests of the wiring index. make_wiring_project <dir> writes a small
# Magento tree whose answers are known: sequences, a disabled module, area overrides, a broken file, an
# entity bomb, a test fixture module and a package linked from outside vendor/.

# mod <dir> <Vendor_Module> [<sequence>…]
mod() {
    local dir="$1" name="$2" s; shift 2
    mkdir -p "$dir/etc"
    printf '<?php\n' > "$dir/registration.php"
    { printf '<config>\n<module name="%s">\n<sequence>\n' "$name"
      for s in "$@"; do printf '<module name="%s"/>\n' "$s"; done
      printf '</sequence>\n</module>\n</config>\n'; } > "$dir/etc/module.xml"
}

make_wiring_project() {
    local p="$1"
    local core="$p/vendor/magento/module-catalog" shop="$p/app/code/Acme/Shop" audit="$p/app/code/Acme/Audit"
    local off="$p/app/code/Acme/Off" linked="$p/packages/linked"
    mkdir -p "$p/app/etc" "$p/vendor/acme"
    # Acme_Audit sorts before Acme_Shop, but its sequence puts it after. Acme_Off is switched off.
    cat > "$p/app/etc/config.php" <<'X'
<?php
return [
    'modules' => [
        'Magento_Catalog' => 1,
        'Acme_Linked' => 1,
        'Acme_Shop' => 1,
        'Acme_Audit' => 1,
        'Acme_Off' => 0
    ]
];
X
    printf '<config><preference for="Acme\\Logger" type="Acme\\PrimaryLogger"/></config>\n' > "$p/app/etc/di.xml"
    mod "$core" Magento_Catalog
    mod "$shop" Acme_Shop Magento_Catalog
    mod "$audit" Acme_Audit Acme_Shop
    mod "$off" Acme_Off Acme_Audit
    mod "$linked" Acme_Linked
    ln -s ../../packages/linked "$p/vendor/acme/module-linked"
    ln -s ../../../app/code/Acme/Shop "$p/vendor/acme/loop"
    ln -s ../.. "$core/up"

    mkdir -p "$core"/etc/{adminhtml,frontend} "$core/view/frontend/layout"
    cat > "$core/etc/di.xml" <<'X'
<?xml version="1.0"?>
<config xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
    <preference for="Magento\Catalog\Api\ThingInterface" type="Magento\Catalog\Model\Thing"/>
    <type name="Magento\Catalog\Model\Thing">
        <plugin name="core_first" type="Magento\Catalog\Plugin\First" sortOrder="10"/>
        <plugin name="core_second" type="Magento\Catalog\Plugin\Second" sortOrder="20"/>
        <arguments>
            <argument name="logger" xsi:type="object">Acme\<!-- split -->Logger</argument>
            <argument name="pool" xsi:type="array">
                <item name="one" xsi:type="object">Acme\Shop\Model\One</item>
            </argument>
        </arguments>
    </type>
</config>
X
    cat > "$core/etc/webapi.xml" <<'X'
<routes>
    <route url="/V1/things/:id" method="GET">
        <service class="Magento\Catalog\Api\ThingInterface" method="get"/>
        <resources><resource ref="Magento_Catalog::things"/></resources>
    </route>
    <route url="/V1/things/search" method="GET">
        <service class="Magento\Catalog\Api\ThingInterface" method="search"/>
        <resources><resource ref="anonymous"/></resources>
    </route>
</routes>
X
    cat > "$core/etc/db_schema.xml" <<'X'
<schema><table name="catalog_thing"><column name="id"/><column name="sku"/></table></schema>
X
    printf '<config><router id="standard"><route id="catalog" frontName="catalog"><module name="Magento_Catalog"/></route></router></config>\n' \
        > "$core/etc/frontend/routes.xml"
    printf '<page><body><block class="Acme\\Shop\\Block\\Price" name="price" template="a.phtml"/></body></page>\n' \
        > "$core/view/frontend/layout/catalog_thing_view.xml"

    mkdir -p "$shop"/etc/{adminhtml,frontend} "$shop"/{Plugin,Model,Test/Unit/_files/Fake/etc}
    cat > "$shop/etc/di.xml" <<'X'
<config xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
    <preference for="Magento\Catalog\Api\ThingInterface" type="Acme\Shop\Model\Thing"/>
    <type name="\Magento\Catalog\Model\Thing">
        <plugin name="shop_price" type="Acme\Shop\Plugin\PricePlugin" sortOrder="15"/>
        <plugin name="core_second" disabled="true"/>
    </type>
    <virtualType name="Acme\Shop\VirtualThing" type="Magento\Catalog\Model\Thing">
        <plugin name="on_virtual" type="Acme\Shop\Plugin\PricePlugin"/>
        <arguments><argument name="size" xsi:type="number">3</argument></arguments>
    </virtualType>
</config>
X
    cat > "$shop/etc/frontend/di.xml" <<'X'
<config>
    <type name="Magento\Catalog\Model\Thing">
        <plugin name="shop_price" disabled="true"/>
    </type>
</config>
X
    cat > "$shop/etc/adminhtml/di.xml" <<'X'
<config>
    <type name="Magento\Catalog\Model\Thing">
        <plugin name="shop_price" type="Acme\Shop\Plugin\AdminPricePlugin" sortOrder="5"/>
    </type>
</config>
X
    cat > "$shop/etc/events.xml" <<'X'
<config>
    <event name="thing_save_after">
        <observer name="shop_log" instance="Acme\Shop\Observer\Log"/>
        <observer name="shop_old" instance="Acme\Shop\Observer\Old" disabled="true"/>
    </event>
</config>
X
    cat > "$shop/etc/db_schema.xml" <<'X'
<schema>
    <table name="catalog_thing"><column name="shop_note"/></table>
    <table name="acme_note"><column name="id"/>
        <constraint referenceId="F" table="acme_note" column="thing_id" referenceTable="catalog_thing" referenceColumn="id"/>
    </table>
</schema>
X
    cat > "$shop/etc/crontab.xml" <<'X'
<config><group id="default"><job name="acme_clean" instance="Acme\Shop\Cron\Clean" method="execute"><schedule>0 * * * *</schedule></job></group></config>
X
    cat > "$shop/etc/queue_consumer.xml" <<'X'
<config><consumer name="acme.thing" queue="acme.things" handler="Acme\Shop\Model\Consumer::process"/></config>
X
    cat > "$shop/Plugin/PricePlugin.php" <<'X'
<?php
namespace Acme\Shop\Plugin;

class PricePlugin
{
    public function aroundGetPrice($subject, callable $proceed)
    {
        return $proceed();
    }
}
X
    cat > "$shop/Model/Thing.php" <<'X'
<?php
namespace Acme\Shop\Model;

/**
 * class Wrong in a comment
 */
final class Thing extends \Magento\Catalog\Model\Thing implements \Magento\Catalog\Api\ThingInterface
{
    public function __construct(private readonly string $a) {}

    public static function make(): self { return new self('a'); }

    private function hidden() {}
}
X
    printf '<config><module name="Example_Module"/></config>\n' > "$shop/Test/Unit/_files/Fake/etc/module.xml"
    printf '<config><type name="Magento\\Catalog\\Model\\Thing"><plugin name="fake" type="Fake\\P"/></type></config>\n' \
        > "$shop/Test/Unit/_files/Fake/etc/di.xml"

    mkdir -p "$audit/etc/frontend" "$audit/Model"
    cat > "$audit/etc/di.xml" <<'X'
<config>
    <preference for="Magento\Catalog\Api\ThingInterface" type="Acme\Audit\Model\Thing"/>
    <type name="Magento\Catalog\Model\Thing">
        <plugin name="audit" type="Acme\Audit\Plugin\Missing"/>
    </type>
    <type name="Acme\Shop\Model\One">
        <plugin name="audit_one" type="Acme\Audit\Plugin\Missing"/>
    </type>
</config>
X
    cat > "$audit/etc/frontend/events.xml" <<'X'
<config><event name="thing_save_after"><observer name="shop_log" disabled="true"/></event></config>
X
    printf '<?php\nnamespace Acme\\Audit\\Model;\n\nuse Acme\\Shop\\Model\\Thing as Base;\n\nclass Thing extends Base {}\n' \
        > "$audit/Model/Thing.php"

    cat > "$off/etc/di.xml" <<'X'
<config>
    <preference for="Magento\Catalog\Api\ThingInterface" type="Acme\Off\Model\Thing"/>
    <type name="Magento\Catalog\Model\Thing"><plugin name="audit" disabled="true"/></type>
</config>
X
    cat > "$linked/etc/di.xml" <<'X'
<config><type name="Magento\Catalog\Model\Thing"><plugin name="linked" type="Acme\Linked\Plugin" sortOrder="30"/></type></config>
X
}

# break_wiring_project <dir>: adds the files that cannot be read.
break_wiring_project() {
    mkdir -p "$1/app/code/Acme/Shop/etc/graphql" "$1/app/code/Acme/Shop/etc/webapi_rest"
    printf '<config><type name="Magento\\Catalog\\Model\\Thing">\n' > "$1/app/code/Acme/Shop/etc/graphql/di.xml"
    cat > "$1/app/code/Acme/Shop/etc/webapi_rest/di.xml" <<'X'
<!DOCTYPE config [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;"><!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;">]>
<config><type name="Magento\Catalog\Model\Thing"><plugin name="bomb" type="&c;"/></type></config>
X
}
