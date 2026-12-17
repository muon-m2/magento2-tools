# Surface Extraction

Run the script, do not read it. It extracts every surface in one pass, read-only, and prints one line: the
path of the surface JSON.

```bash
TARGET_PATH={module path} bash ${CLAUDE_SKILL_DIR}/scripts/extract-surface.sh
```

Print the number of entries per surface for the doc plan, with the path it printed as the last argument:

```bash
python3 -I -c 'import json,sys
for k, v in json.load(open(sys.argv[1]))["surfaces"].items(): print(k, len(v) if isinstance(v, list) else list(v) or "none")' {surface file}
```

The field names in the JSON speak for themselves. **Read a recipe file only when** a surface in the JSON looks
wrong or incomplete, or the script cannot run. Then read the one file that covers it.

| Surface key | Source files | Recipe |
|-------------|--------------|--------|
| `api`, `api_methods` | all `*.php` with `@api` | `surface-php.md` |
| `events_observed` | `etc/events.xml` and its area variants | `surface-php.md` |
| `events_fired` | `dispatch(` in all `*.php` | `surface-php.md` |
| `plugins`, `preferences` | `etc/di.xml` and its area variants | `surface-php.md` |
| `cli_commands` | `etc/di.xml`, `Console/Command/*.php` | `surface-php.md` |
| `config_paths` | `etc/adminhtml/system.xml` | `surface-xml.md` |
| `cron_jobs` | `etc/crontab.xml` | `surface-xml.md` |
| `db_schema` | `etc/db_schema.xml` | `surface-xml.md` |
| `extension_attributes` | `etc/extension_attributes.xml` | `surface-xml.md` |
| `rest_routes`, `rest_warnings` | `etc/webapi.xml`, the service classes and their DTOs | `surface-rest.md` |
| `graphql`, `graphql_operations` | `etc/schema.graphqls` | `surface-graphql.md` |
| `user_surface` | `system.xml`, `menu.xml`, `acl.xml`, routes, `view/`, `etc/email_templates.xml` | `surface-user.md` |

## Output

One JSON object: `{ "module_path": "<absolute path>", "surfaces": { "<key>": [entries] } }`.

- Every entry has a `file`, the path from the module root, so that the documentation can cite it.
- A source file that does not exist is skipped silently.
- Empty arrays are included for completeness, but a surface with zero entries must be **omitted** from the
  documentation: no empty table, no placeholder row.
- `user_surface` is always present and is `{}` when the module has no user-facing surface. Its sub-keys
  (`admin_config`, `admin_ui`, `storefront`, `emails`) are omitted when empty.
