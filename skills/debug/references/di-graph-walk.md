# DI Graph Walk

How to read the answer of `wiring-query.sh`, and what it does not cover.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/wiring-query.sh" --class='Magento\Catalog\Api\ProductRepositoryInterface'
```

It covers every `di.xml` of Magento core, Composer packages and `app/code`, also in `src/` and in linked packages.

## Areas

`etc/di.xml` is `global`. `etc/frontend`, `etc/adminhtml`, `etc/webapi_rest`, `etc/webapi_soap`, `etc/graphql` and
`etc/crontab` hold the `di.xml` of one area, which goes on top of the global one. So the answer can differ per area.

## Preferences

Every declaration is listed in load order. The last enabled module wins, for each area on its own: its line says `used`,
the others `overridden by`. The load order follows `<sequence>` in `module.xml`.

## Plugins

Sorted by `sortOrder`. A later module can change or disable a plugin by its name: then a `=>` line gives the result per
area. The plugin's methods are in its PHP class:

- `beforeFoo()` → fires before `Foo`
- `aroundFoo()` → wraps `Foo`
- `afterFoo()` → fires after `Foo`

## Arguments

`constructor arguments set` lists the `<argument>` values from every `di.xml`. With several for one name the last-loaded
module wins; an array is merged item by item.

## Not covered

Plugins declared on a parent class or an interface, and PHP that uses a class by itself (`new`, type hints). Query the
parent and interface names too.

## Output Format

```markdown
## DI Resolution: Magento\Catalog\Api\ProductRepositoryInterface

### Preferences (1 active, 0 overridden)

| Module | Implementation | Status |
|--------|---------------|--------|
| Magento_Catalog | Magento\Catalog\Model\ProductRepository | Active (default) |

### Plugins on Magento\Catalog\Model\ProductRepository

| sortOrder | Name | Class | Method | Type |
|-----------|------|-------|--------|------|
| 10 | acme_audit | Acme\Audit\Plugin\ProductRepositoryAuditPlugin | beforeSave | before |
| 20 | acme_export | Acme\OrderExport\Plugin\ProductRepositoryExportPlugin | afterSave | after |
| 30 | acme_metrics | Acme\Metrics\Plugin\ProductRepositoryMetricsPlugin | aroundSave | around |

### Argument Overrides

(none found)
```

## CLI Equivalent

When the CLI is available, the canonical answer is:

```
{ctx.magento_cli} dev:di:info "Magento\Catalog\Api\ProductRepositoryInterface"
```

This output is authoritative. Static analysis can diverge if the developer cache hasn't
been recompiled — note the limitation in the output.

## Useful Patterns

- "Why is this class being instantiated?" — walk preferences for the interface and any
  parent interfaces.
- "Why is this plugin running?" — query the plugin's own class: `is a plugin on` names its targets.
- "Why is this NOT working?" — look for `disabled` in the `=>` line, `(module disabled)`, or a preference that is
  `overridden by` another module.
