# Tier 3 Checks

Tier 3 runs by default in a full review, in every area the module has code for. Quick review and
`--no-tier-3` skip it: leave out the Tier 3 sections of the checklist files.

| Area | Category | Section in |
|------|----------|------------|
| Accessibility (WCAG) | `wcag` | `checklist-accessibility.md` |
| Plugin / preference collision | `preference-collision` | `checklist-architecture.md` |
| PCI scope | `pci` | `checklist-security.md` |
| GDPR data retention | `gdpr` | `checklist-security.md` |
| Internationalisation, Content Security Policy | `i18n`, `csp` | `checklist-frontend.md` |

## Reporting

Findings have the same shape as Tier 1/2 (`context/references/finding-shape.md`), cite a specific
`file:line`, use the severities of the tables, and carry the `tier: 3` tag for filtering.

## False-Positive Suppression

Use the inline comment:

```
// @review-ignore reason="..."
```

Above the line that triggers the false positive. Reason text is required.
