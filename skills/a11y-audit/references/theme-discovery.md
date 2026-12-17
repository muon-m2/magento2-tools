# Theme Discovery for Accessibility Audit

Where storefront templates live and how to find them. How the theme families differ: the Phase 0 command.

Cross-references:
- Active theme resolution: `context/references/theme-detection.md`
- Template scan script: `../scripts/scan-templates.sh`

---

## Template Locations

### Module-scoped templates

```
{magento_root}/app/code/{Vendor}/{Module}/view/frontend/templates/**/*.phtml
{magento_root}/app/code/{Vendor}/{Module}/view/frontend/templates/**/*.html
```

These are the primary templates for a module's storefront output.

### Theme-level overrides

```
{magento_root}/app/design/frontend/{Vendor}/{Theme}/{Module}/templates/**/*.phtml
{magento_root}/app/design/frontend/{Vendor}/{Theme}/**/*.html
```

Theme overrides take precedence over module templates at render time. Always scan both
locations when a theme override directory exists for the target module.

### Layout XML (not scanned for a11y)

Layout XML files (`.xml`) in `view/frontend/layout/` control which templates render and
their container structure. The scan does not parse layout XML for a11y findings, but
`references/wcag-rules.md` rule K1 (skip-link) checks root layout templates by name.

### LESS / CSS

```
{magento_root}/app/code/{Vendor}/{Module}/view/frontend/web/css/**/*.less
{magento_root}/app/code/{Vendor}/{Module}/view/frontend/web/css/**/*.css
{magento_root}/app/design/frontend/{Vendor}/{Theme}/web/css/**/*.less
{magento_root}/app/design/frontend/{Vendor}/{Theme}/web/css/**/*.css
```

Scanned only for color-contrast heuristics (WCAG SC 1.4.3). See
`references/wcag-rules.md` rule C1.

---

## Theme overrides of a module

When `{ctx.theme.frontend}` is a code such as `Acme/store`, its directory is
`{magento_root}/app/design/frontend/Acme/store/`. Scan the module and its overrides in one run: the scan commands take
`{magento_root}/app/design/frontend/{ctx.theme.frontend}/{Vendor}_{Module}/templates` as `EXTRA_SCAN_ROOTS`. Separate
several roots with the path separator of the system or a newline.

When `{ctx.theme.frontend}` is `null` or only `hyva`, there is no such directory to name: scan the module templates
only, and say so in the report.

---

## Scan Priority Order

When both module and theme templates exist:

1. Scan module `view/frontend/templates/` first.
2. Scan theme overrides for the same module second.
3. A finding in a theme override file takes precedence (it is the template that actually
   renders); note the override path in the finding's `evidence[].file`.

---

## Root Layout Template Detection (Skip-Link Rule K1)

The skip-link check (WCAG 2.4.1) only applies to files whose name matches a root layout
pattern:

```
**/page/html/root.phtml
**/1column.phtml
**/2columns-left.phtml
**/2columns-right.phtml
**/3columns.phtml
**/empty.phtml
**/page-layout-*.phtml
```

Module-level partial templates are excluded from this check.
