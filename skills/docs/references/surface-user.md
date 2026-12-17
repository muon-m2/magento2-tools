# Surface Recipes: User-Facing Surface

What `scripts/extract-surface.sh` reads for these surfaces, and the fields it writes. The numbers are the
order in which the script works.

## 16. User-Facing Surface

**Source files:** `etc/adminhtml/system.xml`, `etc/adminhtml/routes.xml`, `view/adminhtml/`,
`view/frontend/`, `etc/frontend/routes.xml`, `view/adminhtml/ui_component/`,
`etc/adminhtml/menu.xml`, `etc/acl.xml`, `etc/email_templates.xml`.

**Recipe:** This surface aggregates multiple sub-extractors. It is emitted only when at
least one sub-key is non-empty. A module **presents a user surface** iff `user_surface`
is non-empty.

### 16a. Admin Config (`admin_config`)

Parse `etc/adminhtml/system.xml` for section/group/field hierarchy. For each field,
record:
- `config_path` — `{section_id}/{group_id}/{field_id}` (the section and group *ids* live here)
- `section_label` — human-readable label from `<label>` on the `<section>` element
- `group_label` — human-readable label from `<label>` on the `<group>` element
- `tab` — `<tab>` id referenced by the section (nav label context)
- `field_label` — `<label>` text of the `<field>` element
- `comment` — `<comment>` text if present
- `file` — `etc/adminhtml/system.xml` relative to module root

### 16b. Admin UI (`admin_ui`)

- `components` — list of `{ "name": "<component-name>", "file": "<path>" }` objects for `*.xml` files under `view/adminhtml/ui_component/`
- `menu` — list of menu entries from `etc/adminhtml/menu.xml`: `{ id, title, parent, action, resource, file }`
- `acl` — list of ACL resource entries from `etc/acl.xml`: `{ id, title, file }`
- `admin_routes` — list of `{ id, frontName, file }` from `etc/adminhtml/routes.xml`

Note: Adminhtml controllers (`Controller/Adminhtml/`) are **excluded** from the
`storefront` sub-key; they belong to `admin_ui` only.

### 16c. Storefront (`storefront`)

- `routes` — list of `{ id, frontName, file }` from `etc/frontend/routes.xml` (no `area` field)
- `controllers` — list of `{ class, file }` objects for PHP files under `Controller/` (excluding `Controller/Adminhtml/`)
- `layouts` — list of `{ handle, file }` objects for layout XMLs under `view/frontend/layout/`
- `templates` — list of `{ file }` objects for `.phtml` files under `view/frontend/templates/`

### 16d. Emails (`emails`)

Parse `etc/email_templates.xml`:
- `id` — template id
- `label` — human-readable label
- `file_attr` — template file name (the `file` attribute on the `<template>` element, e.g. `notify.html`)
- `module` — module name attribute value
- `file` — source XML path (`etc/email_templates.xml`) relative to module root

## Example

```json
"user_surface": {
  "admin_config": [
    {
      "config_path": "acme_sample/general/enabled",
      "section_label": "Sample",
      "group_label": "General",
      "tab": "acme",
      "field_label": "Enabled",
      "comment": "Turns the feature on.",
      "file": "etc/adminhtml/system.xml"
    }
  ],
  "admin_ui": {
    "components": [ { "name": "acme_sample_listing", "file": "view/adminhtml/ui_component/acme_sample_listing.xml" } ],
    "menu": [ { "id": "Acme_Sample::list", "title": "Samples", "parent": "Magento_Backend::content", "action": "acme_sample/index/index", "resource": "Acme_Sample::view", "file": "etc/adminhtml/menu.xml" } ],
    "acl": [ { "id": "Acme_Sample::view", "title": "View Samples", "file": "etc/acl.xml" } ],
    "admin_routes": [ { "id": "acme_sample", "frontName": "acme_sample", "file": "etc/adminhtml/routes.xml" } ]
  },
  "storefront": {
    "routes": [ { "id": "acme_sample", "frontName": "acme_sample", "file": "etc/frontend/routes.xml" } ],
    "controllers": [ { "class": "View", "file": "Controller/Index/View.php" } ],
    "layouts": [ { "handle": "acme_sample_index_index", "file": "view/frontend/layout/acme_sample_index_index.xml" } ],
    "templates": [ { "file": "view/frontend/templates/view.phtml" } ]
  },
  "emails": [
    { "id": "acme_sample_notify", "label": "Sample Notification", "file_attr": "notify.html", "module": "Acme_Sample", "file": "etc/email_templates.xml" }
  ]
}
```
