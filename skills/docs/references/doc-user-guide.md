# User Guide Structure

Rendered from `templates/user-guide.md`.
Target file: `{module}/docs/user-guide.md`.

Generated only when `user_surface` is non-empty (i.e. the module presents at least one
admin config field, admin UI component, storefront route, or email template).

## Sections (each omitted when the relevant surface has zero entries)

| Section | Heading | Token | Omit when |
|---------|---------|-------|-----------|
| Introduction | `## Introduction` | `{USER_GUIDE_INTRO}` | Never omitted |
| Configuration | `## Configuration` | `{USER_GUIDE_CONFIG}` | `user_surface.admin_config` is empty |
| Admin UI | `## Admin Interface` | `{USER_GUIDE_ADMIN_UI}` | `user_surface.admin_ui` is empty |
| Storefront | `## Storefront Features` | `{USER_GUIDE_STOREFRONT}` | `user_surface.storefront` is empty |
| Emails | `## Email Templates` | `{USER_GUIDE_EMAILS}` | `user_surface.emails` is empty |
| Screenshots | `## Screenshots` | `{USER_GUIDE_SCREENSHOTS}` | See screenshot capture-guidance appendix below |

## Screenshot Capture-Guidance Appendix

The `{USER_GUIDE_SCREENSHOTS}` section in the User Guide is a **Markdown checklist** — never an
`![]()` image embed. Each checklist item gives:
1. A human-navigable path to the UI element.
2. A suggested filename for the screenshot file under `docs/screenshots/`.

**Navigation path derivation:**

| Source | Navigation path format |
|--------|----------------------|
| `user_surface.admin_config` entry | `Admin → Stores → Configuration → {tab} → {section} → {group}` |
| `user_surface.admin_ui.menu` entry | The `title` breadcrumb chain from the menu `parent` hierarchy |
| `user_surface.storefront.routes` entry | `/{frontName}/...` (the storefront URL prefix) |

**Checklist item format:**

```
- [ ] **{Label}** — navigate to `{navigation_path}`; save as `docs/screenshots/{name}.png`
```

Where `{name}` is a lowercase, hyphenated slug derived from the navigation path
(e.g. `admin-stores-config-acme-general.png`).

The `{USER_GUIDE_SCREENSHOTS}` section is omitted when `user_surface` is entirely empty.
