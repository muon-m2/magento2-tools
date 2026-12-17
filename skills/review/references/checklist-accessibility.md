# Review Checklist: Accessibility

## Tier 3 — Accessibility (category: `wcag`)

Apply when the module has a `frontend_ui` or `admin_ui` surface, that is, templates, layout XML or LESS.
Detection: grep over `.phtml`, `.html` and `_*.less`. When `a11y-audit` is the caller, its categories apply,
and for a check that its `wcag-rules.md` also lists, the severity there.

| Check | Severity |
|-------|----------|
| Auto-play media without controls | High |
| `<img>` without `alt` (`alt=""` is right for decorative images) | Medium |
| `<button>` with empty text and no `aria-label` | Medium |
| Form input without an associated `<label>` | Medium |
| `<html>` without `lang` (theme-level) | Medium |
| Click handler on a non-interactive element (div, span) instead of `<button>` or `<a>` | Medium |
| Color contrast in LESS variables below WCAG AA (heuristic; confirm by hand or with a tool) | Low |
| `<a>` with `href="#"` and no `role="button"` | Low |
| Heading-level skip (h1 → h3, missing h2) | Low |
| Missing focus indicators (LESS without `:focus`) | Low |
