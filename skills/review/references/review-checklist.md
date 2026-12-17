# Magento 2 Module Review Checklist

The checklist is split by review dimension. Read a file when you start its dimension, not before. Keep
findings evidence-based and cite files/lines.

| File | Tier 1 | Tier 2 | Tier 3 |
|------|--------|--------|--------|
| `checklist-security.md` | Security · Controllers, routing, CSRF · API access | Admin configuration and ACL | PCI scope · GDPR data retention |
| `checklist-architecture.md` | Persistence and setup · Dependency injection · Service contracts | Registration and packaging | Plugin / preference collision |
| `checklist-performance.md` | Data growth · Resolver loading | Performance and scalability | — |
| `checklist-frontend.md` | — | Frontend, layout, templates · Admin fields | Internationalisation · Content Security Policy |
| `checklist-testing.md` | — | Testing | — |
| `checklist-accessibility.md` | — | — | Accessibility (WCAG) |

- **Full review:** the files of every dimension the module has code for.
- **Quick review:** only the Tier 1 sections of the first three files, plus Registration and packaging as a
  sanity check.
- **Diff:** only the files whose areas the changed files touch.

## Tiers

Work in tier order. Report a Critical or High finding from an earlier tier immediately rather than
holding it until the checklist is done.

- **Tier 1, must review first.** Failures can cause exploitable vulnerabilities, data loss, broken
  deployments, or irrecoverable schema damage. Always covered, including in Quick Review mode.
- **Tier 2, should review.** Failures cause maintainability debt, subtle runtime errors, admin exposure, or
  performance degradation. Cover in full reviews; skip in Quick Review mode unless a Tier 1 finding points here.
- **Tier 3, review when present.** Failures are Low or Medium unless they break a release gate. Skip areas
  that are structurally absent from the module (e.g. no frontend assets → CSP not applicable). Always
  verify applicability before marking Pass. When it runs and how to suppress a hit: `tier3-checks.md`.
