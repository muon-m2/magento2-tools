# Review Checklist: Frontend/Admin

## Tier 2 — Frontend, Layout, And Templates

- PHTML output is escaped with `$escaper` for HTML, attributes, URLs, and JS contexts.
- Blocks/templates avoid business logic and service lookups.
- View models implement `Magento\Framework\View\Element\Block\ArgumentInterface`.
- Layout XML uses extension points before overrides.
- JS follows Magento RequireJS conventions where applicable.
- Email templates escape variables and declare template vars.
- Translatable phrases are wrapped consistently.
- CSS/LESS/JS assets are scoped to avoid storefront-wide side effects.

## Tier 2 — Admin Fields

- `system.xml` fields have labels, scope flags, validation, source/backend models where needed.
- Config paths are named consistently and read through scoped config APIs.

## Tier 3 — Internationalisation

- All user-facing strings use `__('text')` for translation.
- Template output combines translation and escaping: `$escaper->escapeHtml(__('text'))`.
- `i18n/en_US.csv` exists and covers all translatable phrases in the module.
- No user-facing strings are hardcoded in PHP or PHTML without `__()`.
- Translation keys are stable identifiers; dynamic string interpolation avoids breaking key extraction.

## Tier 3 — Content Security Policy

- `etc/csp_whitelist.xml` exists when the module loads external JS, CSS, fonts, images, or makes browser-initiated API
  calls.
- All external origins are whitelisted by explicit `<value type="host">` entries under the appropriate policy directive.
- `unsafe-inline` and `unsafe-eval` are absent; violations are reported as High findings.
- Inline scripts or styles in PHTML are replaced with RequireJS modules or external files where CSP compliance is
  required.
- File is absent only when the module has no external resource dependencies; justify in a comment when omitted
  deliberately.
