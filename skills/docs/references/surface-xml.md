# Surface Recipes: Configuration, Cron, Database

What `scripts/extract-surface.sh` reads for these surfaces, and the fields it writes. The numbers are the
order in which the script works.

## 7. Admin Config Paths (`etc/adminhtml/system.xml`)

**Source files:** `etc/adminhtml/system.xml`.

**Recipe:**

```
grep -n '<section\|<group\|<field' etc/adminhtml/system.xml
```

Or parse via xmllint to extract the full config path hierarchy.

**Output fields per entry:**
- `config_path` — full path: `{section_id}/{group_id}/{field_id}`
- `label` — human-readable label from `<label>` child element
- `type` — field type (text, select, multiselect, obscure, etc.)
- `file` — `etc/adminhtml/system.xml` relative to module root

## 8. Cron Jobs (`etc/crontab.xml`)

**Source files:** `etc/crontab.xml`.

**Recipe:**

```
grep -n '<job\|<schedule\|<config_path' etc/crontab.xml
```

**Output fields per entry:**
- `job_name` — value of `name` attribute on `<job>`
- `instance` — value of `instance` attribute on `<job>`
- `method` — value of `method` attribute on `<job>`
- `schedule` — cron expression from `<schedule>`, or config path from `<config_path>`
- `group` — cron group id from the parent `<group>` element
- `file` — `etc/crontab.xml` relative to module root

## 11. DB Schema (`etc/db_schema.xml`)

**Source files:** `etc/db_schema.xml`.

**Recipe:**

```
grep -n '<table\|<column\|<index\|<constraint' etc/db_schema.xml
```

**Output fields per entry:**
- `table_name` — value of `name` attribute on `<table>`
- `engine` — value of `engine` attribute (default: innodb)
- `columns` — list of column names + types from `<column>` elements
- `indexes` — list of index names + types
- `constraints` — primary/foreign/unique constraints
- `file` — `etc/db_schema.xml` relative to module root

## 12. Extension Attributes (`etc/extension_attributes.xml`)

**Source files:** `etc/extension_attributes.xml`.

**Recipe:**

```
grep -n '<extension_attributes\|<attribute' etc/extension_attributes.xml
```

**Output fields per entry:**
- `for` — value of `for` attribute on `<extension_attributes>`
- `attribute_code` — value of `code` attribute on `<attribute>`
- `type` — value of `type` attribute
- `file` — `etc/extension_attributes.xml` relative to module root
