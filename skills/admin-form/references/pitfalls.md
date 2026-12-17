# Pitfalls — the silent admin-form failures

Admin forms fail *quietly*: they render but do nothing. This table is the diagnostic checklist; each
row is a real failure mode (community + core issue tracker [S16]) the templates are built to avoid.

| Symptom | Root cause | Fix |
|---------|-----------|-----|
| **Blank form** (fields render, no data on Edit) | The five-name **naming contract** disagrees, or `getData()` not keyed by id | Make namespace / provider / dataSource / dataProvider / `<uiComponent>` all `{entity}_form*`; return `[$id => [...]]`. See form-xml-anatomy.md, dataprovider-patterns.md |
| **Save creates empty/garbage rows** | Posted data unwrapped wrongly, or empty id not nulled | UI form posts **flat**: read the keys directly, and create a new entity when `{entity}_id` is empty. See controllers-and-routing.md |
| **One field never saves**, no error | It is not in `EDITABLE_FIELDS` of `Save.php` | Add it. The list holds exactly the form's fields, without the id. See controllers-and-routing.md |
| **Page error on load** | Form `<button>` references a Block class that doesn't exist | Generate `GenericButton` + every referenced button block |
| **New screen / failed save loses input** | No data persistor | Inject `DataPersistorInterface`; Save `set()` on error, DataProvider `get()`+`clear()` |
| **`xmllint` fails on acl.xml** | `translate` attribute on `<resource>` | Remove it; `translate` is valid only on `menu.xml` `<add>` |
| **Blank content area (no form at all)** | Wrong layout handle file name | Name it `<route_id>_<controller>_edit.xml` = `{vendor_lower}_{entity}_{entity}_edit.xml` |
| **WYSIWYG is a plain textarea** | Missing `<wysiwyg>true</wysiwyg>` / `wysiwygConfigData` | Use the canonical wysiwyg field. See uploaders-wysiwyg.md |
| **Uploader shows a path, not a thumbnail** | DataProvider didn't convert path → `{name,url,...}` | Map stored path to the uploader array on load |
| **Field renders but won't bind/save** | `formElement` vs `dataType` mismatch, or missing `dataScope` | Match the pair; set `dataScope` to the column. See field-types.md |
| **Modifier field flickers / wrong order** | `sortOrder` collision in the pool | Give each modifier a distinct `sortOrder` |
| **dynamicRows empty** | Data supplied as associative, not indexed, array | Re-index the rows array |
| **403/404 on Save or Delete** | ACL resource missing or `ADMIN_RESOURCE` mismatch | Declare the resource in `acl.xml`; match the constant |
| **404 on Delete only** | The request is a GET and `Delete` accepts only POST | Pass `{"data": {}}` as the third `deleteConfirm()` argument; set `'post' => true` on the grid row action |
| **`deleteById`/`getById` fatal** | Repository uses `delete()`/`get()` instead | Verify the real `{Entity}RepositoryInterface` method names |
| **Commerce features break on Open Source** | Staging/B2B/Page Builder wiring emitted unconditionally | Gate on `{ctx.edition}`. See edition-differences.md |

Check the first two rows first. They cause most "my form is empty" and "save writes nulls" reports.

## Sources
- [S16] magento2 issue #22859 (blank form / data provider): https://github.com/magento/magento2/issues/22859
