# Theme Patterns

Magento 2 themes inherit from a parent and override its assets.

## Parent

The family, the parent theme codes and their packages come from the `theme-preset.sh` output of Phase 0.

```xml
<!-- theme.xml -->
<theme xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
       xsi:noNamespaceSchemaLocation="urn:magento:framework:Config/etc/theme.xsd">
    <title>{Vendor} {Theme}</title>
    <parent>{ParentVendor}/{ParentTheme}</parent>
</theme>
```

For a custom theme, ask the user for the parent.

## File Layout

On Hyva there is no `web/css/source/`: the child theme has a full copy of the parent's `web/tailwind/` instead, and
`web/tailwind/hyva.config.json` names the parent theme's path, so that its templates are scanned too. Details, also
for Tailwind 3: `hyva-tailwind.md`.

```
app/design/frontend/{Vendor}/{Theme}/
├── theme.xml
├── registration.php
├── composer.json
├── etc/
│   └── view.xml
├── Magento_Theme/
│   └── layout/
│       └── default.xml
├── web/
│   ├── css/
│   │   └── source/
│   │       ├── _theme.less
│   │       └── _extend.less
│   ├── fonts/
│   ├── images/
│   │   └── logo.svg
│   └── js/
└── media/
    └── preview.jpg
```

## Activating the Theme

The `design/theme/theme_id` config value is the **numeric** `theme_id` row from the `theme`
table — NOT the `{Vendor}/{Theme}` path. Passing the path does nothing. Activate one of two
ways:

- **Admin (simplest):** Content → Design → Configuration → edit the store-view scope → pick
  the theme → Save. Magento writes the correct numeric id.
- **CLI:** look up the numeric id first, then set it:

```bash
# Find the numeric theme_id for the path (query the theme table via the DB client), e.g.:
#   SELECT theme_id FROM theme WHERE theme_path = '{Vendor}/{Theme}' AND area = 'frontend';
{ctx.magento_cli} config:set design/theme/theme_id <numeric-theme-id>
{ctx.magento_cli} setup:static-content:deploy -f --theme={Vendor}/{Theme}
{ctx.magento_cli} cache:flush
```

## Theme Versions in composer.json

```json
{
    "name": "{vendor-lower}/theme-frontend-{theme-lower}",
    "type": "magento2-theme",
    "version": "1.0.0",
    "require": {
        "magento/framework": "^103.0",
        "magento/theme-frontend-luma": "^100.4"
    }
}
```

Require the package of the parent theme that was chosen.

## Multi-Store Theme Assignment

```bash
# Same rule: the value is the numeric theme_id, not the {Vendor}/{Theme} path.
{ctx.magento_cli} config:set design/theme/theme_id <numeric-theme-id> --scope=stores --scope-code=default
```

## Common Mistakes

- Forgetting `registration.php` — theme never registers, falls back silently to parent.
- Wrong `composer.json` `type` — must be `magento2-theme`, not `magento2-module`.
- Editing parent theme files instead of overriding in child — changes lost on update.
