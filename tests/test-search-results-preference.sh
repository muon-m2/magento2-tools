#!/usr/bin/env bash
# The class the SearchResults preference names must implement the search-results interface.
#
# module-create and webapi pointed the preference at Magento\Framework\Api\SearchResults. It
# implements only the framework interface, so the generated repository's getList(), which declares the
# module's own interface as its return type, failed with a TypeError on the first call. php -l and
# setup:di:compile do not see that.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

# The framework types, reduced to the signatures that matter (2.4.x: untyped getItems/setItems).
cat > "$WORK/framework.php" <<'PHP'
<?php
namespace Magento\Framework\Api;
interface SearchResultsInterface
{
    public function getItems();
    public function setItems(array $items);
}
class SearchResults implements SearchResultsInterface
{
    private $data = [];
    public function getItems() { return $this->data['items'] ?? []; }
    public function setItems(array $items) { $this->data['items'] = $items; return $this; }
}
PHP

cat > "$WORK/check.php" <<'PHP'
<?php
[, $framework, $interface, $class, $type] = $argv;
require $framework;
require $interface;
if (is_file($class)) {
    require $class;
}
$getList = function () use ($type): \Acme\Blog\Api\Data\PostSearchResultsInterface {
    return (new $type())->setItems(['a']);
};
exit($getList()->getItems() === ['a'] ? 0 : 1);
PHP

fill() { sed -e 's/{Vendor}/Acme/g; s/{ModuleName}/Blog/g; s/{EntityName}/Post/g; s/{entities}/posts/g' "$1"; }

# Both skills generate the interface and the class from webapi's templates; each has its own di.xml.
tpl="skills/webapi/templates"
fill "$tpl/search-results-interface.php" > "$WORK/interface.php"
fill "$tpl/search-results.php" > "$WORK/class.php"
for file in search-results-interface.php search-results.php; do
    grep -qF "\`webapi/templates/$file\`" skills/module-create/references/surfaces.md \
        || { echo "FAIL: module-create does not generate from webapi's $file"; FAIL=1; }
done
for skill in module-create webapi; do
    type="$(fill "skills/$skill/templates/di.xml" | tr '\n' ' ' \
        | sed -n 's/.*for="Acme\\Blog\\Api\\Data\\PostSearchResultsInterface"[[:space:]]*type="\([^"]*\)".*/\1/p')"
    [ -n "$type" ] || { echo "FAIL: $skill: di.xml has no SearchResults preference"; FAIL=1; continue; }
    if ! php "$WORK/check.php" "$WORK/framework.php" "$WORK/interface.php" "$WORK/class.php" "$type" > "$WORK/out" 2>&1; then
        echo "FAIL: $skill: $type cannot be returned as PostSearchResultsInterface:"
        head -3 "$WORK/out" | sed 's/^/    /'
        FAIL=1
    fi
done

[ "$FAIL" = "0" ] || exit 1
echo "PASS: the SearchResults preference satisfies the generated interface"
