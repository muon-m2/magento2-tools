# Caching Rules

## Full-Page Cache

What keeps a page out of it:

| Cause | Effect |
|-------|--------|
| `<block cacheable="false">` that is present on the page | The whole page, not only the block. Only `<block>` with exactly `false` counts: on `<referenceBlock>`, or as `0`, it has no effect |
| `setNoCacheHeaders()`, or `Cache-Control` with `no-store` or `no-cache` | The whole response. `Pragma` alone changes nothing, neither the built-in cache nor Varnish reads it |

Severity of a layout finding, by handle. A prefix `hyva_` or `breeze_` is ignored:

| Handle | Severity |
|--------|----------|
| `default`, `default_head_blocks` | Critical, every page |
| `catalog_product_view*`, `catalog_category_view*`, `cms_index_index*`, `cms_page_view*`, `catalogsearch_result_index*` | High |
| Checkout, customer account, orders, wishlist, compare, payment, email and similar, or a file with `<update handle="customer_account"/>` | No finding: private or not a page |
| Any other | Medium. Decide first whether the page is public |

The scan reads one file. Before you report it as confirmed, look for a `<referenceBlock … remove="true">` in the theme and
for an `ifconfig` that is off.

Fix: remove `cacheable="false"` and load what belongs to one visitor as private content, see below. A page that is
private stays uncached. Do not "fix" it.

### Reading the live check

`X-Magento-Cache-Debug` says what the store did. The built-in cache sends it only in developer mode, and Varnish may
be set up to remove it: a missing header proves nothing.

| Answer | Meaning |
|--------|---------|
| `HIT` | From the cache |
| `UNCACHEABLE` | Varnish was told not to keep the page. Causes: the table above |
| `MISS` every time | Maybe the page. A switched-off cache, a first visit after a flush or a missing Vary cookie looks the same |

The check sends no cookies. When a store gives every new visitor an `X-Magento-Vary` cookie, such requests are never served
from the cache: `MISS` with the built-in cache, `UNCACHEABLE` with Varnish. Check that in a browser before you blame the page.

## Block-Level FPC

Every Block that renders cacheable content must declare:

| Method | Returns |
|--------|---------|
| `getIdentities()` | Array of cache tags this block depends on |
| `getCacheKeyInfo()` | Array of key parts that uniquely identify the rendered output |
| `getCacheLifetime()` | Lifetime in seconds (default: 86400; `null` for forever) |

### Identities

```php
public function getIdentities(): array
{
    return [
        Product::CACHE_TAG . '_' . $product->getId(),
        Category::CACHE_TAG . '_' . $this->getCategoryId(),
    ];
}
```

When any tag is invalidated (e.g. product save), the FPC entry is purged.

### Cache Key Info

```php
public function getCacheKeyInfo(): array
{
    return array_merge(
        parent::getCacheKeyInfo(),
        [
            'store' => $this->_storeManager->getStore()->getId(),
            'customer_group' => $this->customerSession->getCustomerGroupId(),
            'currency' => $this->_storeManager->getStore()->getCurrentCurrencyCode(),
        ]
    );
}
```

Missing key parts → cached entry is wrong for some users (e.g. wrong currency).

### Lifetime

| Block type | Recommended lifetime |
|------------|---------------------|
| Catalog product page | 7200 (2 hours) |
| Static content (CMS) | 86400 (1 day) |
| User-specific cart/wishlist | 0 (never cache server-side; cache fragment via private content) |

## Private Content (Customer-Specific)

For per-customer fragments inside a cached page, use **Magento_PageCache** sections:

```xml
<!-- view/frontend/sections.xml -->
<config>
    <action name="customer/account/createPost">
        <section name="customer" />
    </action>
</config>
```

The JS layer fetches private sections via `/customer/section/load` after the page is
served — keeping the page itself cacheable.

## Layered Cache Hierarchy

```
Varnish → Magento FPC → ORM cache → DB
```

Each layer has a different invalidation domain. A finding mentions which layer is
mishit:

- "FPC bypass" — `cacheable="false"` in the layout, or `setNoCacheHeaders()` is called
- "Block cache bypass" — the block has no cache lifetime. The page around it can still be in the FPC
- "FPC stale" — `getIdentities()` is missing tags
- "Varnish bypass" — `Cache-Control: no-store` header set explicitly

## Common Mistakes

| Mistake | Symptom | Severity |
|---------|---------|---------|
| `getCacheKeyInfo()` doesn't include store/currency | Wrong rendered output for some users | High |
| `setData('cache_lifetime', 0)` | The block is rendered again whenever the page is built | Medium |
| Block calling `setNoCacheHeaders()` | FPC bypass | High |
| Missing tag on category change | Stale category listing | High |

## Tag Audit Pattern

```bash
grep -rE 'getIdentities|CACHE_TAG' {ctx.magento_root}/app/code/{Vendor}/{Module}/Block
```

Cross-reference with Magento core tags from `vendor/magento/module-*/Model/*::CACHE_TAG`.
