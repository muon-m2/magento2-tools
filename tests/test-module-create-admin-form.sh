#!/usr/bin/env bash
# test-module-create-admin-form.sh — materialise module-create's admin_ui surface exactly as
# references/surfaces.md maps it (path -> template) and check the result holds together.
#
# The form template named four button classes, a data provider and routes that the surface map never
# told anyone to generate, so the edit form died with a class-not-found error. php -l and xmllint
# cannot see that: each file is valid alone.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

python3 - <<'PY' || exit 1
import os
import re
import sys

SKILL = 'skills/module-create'
TOKENS = {
    '{Vendor}': 'Acme', '{ModuleName}': 'Blog', '{EntityName}': 'Post', '{entity}': 'post',
    '{entities}': 'posts', '{vendor_lower}': 'acme', '{module_lower}': 'blog',
}
problems = []


surfaces = open(f'{SKILL}/references/surfaces.md', encoding='utf-8').read()
section = re.search(r'^## Admin UI\n(.*?)^---$', surfaces, re.M | re.S).group(1)

# The owners' templates use names that a new module does not: surfaces.md lists what to write instead.
# Apply exactly that table, so a name it forgets shows up below as a broken page.
RENAMES = re.findall(r'^\| `([^`]+)` \| `([^`]+)` \|$', section, re.M)
if len(RENAMES) < 4:
    sys.exit(f'FAIL: the rename table of the Admin UI surface has {len(RENAMES)} rows')
TOKENS['{Module}'] = TOKENS['{ModuleName}']
TOKENS['{Entity}'] = TOKENS['{EntityName}']


def fill(text):
    for old, new in RENAMES:
        text = text.replace(old, new)
    for token, value in TOKENS.items():
        text = text.replace(token, value)
    return text


def target_path(target):
    for token, value in TOKENS.items():
        target = target.replace(token, value)
    return target


# "- `target`[ (note)] — `[skill/]templates/x`[ (adapt)]", possibly wrapped over two lines.
module = {}
for target, tpl in re.findall(r'^- `([^`]+)`[^`]*?—\s+`([^`]+)`', section, re.M):
    path = f'{SKILL}/{tpl}' if tpl.startswith('templates/') else f'skills/{tpl}'
    if not os.path.isfile(path):
        problems.append(f'surfaces.md maps {target} to missing template {path}')
        continue
    module[target_path(target)] = fill(open(path, encoding='utf-8').read())

ui = {p: t for p, t in module.items() if '/ui_component/' in p}
if len(ui) != 2:
    sys.exit(f'FAIL: expected listing + form UI components in the Admin UI map, got {sorted(ui)}')

# 1. Every module class the UI components name is generated, at its PSR-4 path.
for path, text in ui.items():
    live = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    for fqcn in sorted(set(re.findall(r'class="Acme\\Blog\\([^"]+)"', live))):
        php = fqcn.replace('\\', '/') + '.php'
        if php not in module:
            problems.append(f'{path} references {fqcn}, but no {php} is generated')

# 2. Non-adapted PHP files declare the class their path promises; parents are generated too.
for path, text in module.items():
    if not path.endswith('.php'):
        continue
    for parent in re.findall(r'^class \w+ extends (\w+Button)\b', text, re.M):
        sibling = os.path.join(os.path.dirname(path), parent + '.php')
        if sibling not in module:
            problems.append(f'{path} extends {parent}, but no {sibling} is generated')
    if path.startswith(('Block/', 'Ui/', 'Model/', 'Controller/')):
        ns = 'Acme\\Blog\\' + os.path.dirname(path).replace('/', '\\')
        cls = os.path.basename(path)[:-4]
        if f'namespace {ns};' not in text or not re.search(rf'^class {cls}\b', text, re.M):
            problems.append(f'{path} does not declare {ns}\\{cls}')

# 3. Every controller URL the surface links to has a controller.
for path, text in module.items():
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    actions = re.findall(r'\*/\*/(\w+)', text) + re.findall(r"'acme_blog/post/(\w+)'", text)
    for action in sorted(set(actions)):
        cls = 'NewAction' if action == 'new' else action[0].upper() + action[1:]
        if f'Controller/Adminhtml/Post/{cls}.php' not in module:
            problems.append(f'{path} links to */*/{action}, but no {cls} controller is generated')

# 4. One id request parameter across the form, its buttons and the grid's row actions. When they
#    disagree the edit form opens empty and the Delete button never shows.
form = next(t for p, t in ui.items() if p.endswith('_form.xml'))
request_field = re.search(r'<requestFieldName>(\w+)<', form).group(1)


def same_param(suffix, pattern):
    text = next((t for p, t in module.items() if p.endswith(suffix)), '')
    found = set(re.findall(pattern, text))
    if found != {request_field}:
        problems.append(f'{suffix} uses id param {sorted(found)}, the form reads {request_field!r}')


same_param('Edit/GenericButton.php', r"getParam\('(\w+)'\)")
same_param('Edit/DeleteButton.php', r"delete', \['(\w+)' =>")
same_param('Post/Edit.php', r"getParam\('(\w+)'\)")
same_param('Post/Delete.php', r"getParam\('(\w+)'\)")
same_param('PostActions.php', r"URL_\w+, \['(\w+)' =>")
same_param('Post/Save.php', r"edit', \['(\w+)' =>")

# 5. Delete is POST-only by the surface rules, so the button must hand deleteConfirm() post data.
delete = next((t for p, t in module.items() if p.endswith('Edit/DeleteButton.php')), '')
if delete and not re.search(r"deleteConfirm\('%s', '%s', \{", delete):
    problems.append('DeleteButton navigates with GET, but the Delete controller is POST-only')

# 6. "Save and Continue Edit" posts back/edit; Save must honour it.
if "getParam('back')" not in module['Controller/Adminhtml/Post/Save.php']:
    problems.append('Save ignores the `back` parameter sent by Save and Continue Edit')

# 7. The entity model loads. AbstractModel::setEntityId($entityId) is untyped and PHP forbids a
#    subclass from narrowing it, so a typed override is a fatal error that php -l does not report.
model = open(f'{SKILL}/templates/model-entity.php', encoding='utf-8').read()
if not re.search(r'function setEntityId\(\$entityId\)', model):
    problems.append('model-entity.php narrows AbstractModel::setEntityId($entityId): fatal on load')

# 8. ui_configuration.xsd takes sortOrder as a column attribute; as a <settings> child the grid XML
#    fails schema validation. xmllint without the core XSD cannot see it.
listing = next(t for p, t in ui.items() if p.endswith('_listing.xml'))
if '<sortOrder>' in listing:
    problems.append('listing XML has <sortOrder> inside column settings; it must be an attribute')

# 9. No orphans: every template is named somewhere the skill reads.
docs = open(f'{SKILL}/SKILL.md', encoding='utf-8').read()
for name in os.listdir(f'{SKILL}/references'):
    docs += open(f'{SKILL}/references/{name}', encoding='utf-8').read()
for name in sorted(os.listdir(f'{SKILL}/templates')):
    if name not in docs:
        problems.append(f'{SKILL}/templates/{name} is referenced by no SKILL.md or reference')

# 6b. A failed save returns to the form, and a failed *new* record is keyed by '' (the form looks its
#     data up by a request parameter that does not exist yet).
save = module['Controller/Adminhtml/Post/Save.php']
if not re.search(r"dataPersistor->set\([^;]+;\s*return \$redirect->setPath\('\*/\*/edit'", save):
    problems.append('a failed save does not return to the edit form')
provider = next((t for p, t in module.items() if p == 'Model/Post/DataProvider.php'), '')
if not re.search(r"\? \$id : ''\]", provider):
    problems.append("the form data provider does not key a failed new record by ''")

# 6c. Both pages have a layout, and the grid's row delete posts to the POST-only controller.
for page in ('index', 'edit'):
    if f'view/adminhtml/layout/acme_blog_post_{page}.xml' not in module:
        problems.append(f'no layout is generated for the {page} page')
actions = next((t for p, t in module.items() if p.endswith('PostActions.php')), '')
if "'post' => true" not in actions:
    problems.append('the grid row delete does not POST')

# 6d. Everything that exists only for CRUD is marked so; a read-only grid must not get mutators.
for cls in ('NewAction', 'Edit', 'Save', 'Delete', 'MassDelete'):
    if not re.search(rf'/{cls}\.php` \(if CRUD\)', section):
        problems.append(f'surfaces.md does not mark {cls}.php "(if CRUD)"')

# 6e. A null id must stay null: AbstractDb treats any other value as an existing row.
model = open(f'{SKILL}/templates/model-entity.php', encoding='utf-8').read()
if '$entityId === null ? null : (int) $entityId' not in model:
    problems.append('model-entity.php setEntityId() turns null into 0')

# 10. One ACL resource, one route and one persistor key for the whole page. The menu, the controllers and
#     the grid come from two skills that name them differently.
acl_ids = set(re.findall(r'<resource id="(Acme_Blog::\w+)"', module['etc/acl.xml']))
menu_ids = set(re.findall(r'<add id="(Acme_Blog::\w+)"', module['etc/adminhtml/menu.xml']))
route = re.search(r'<route id="(\w+)"', module['etc/adminhtml/routes.xml']).group(1)
for path, text in module.items():
    for res in re.findall(r"ADMIN_RESOURCE = '([^']+)'|<aclResource>([^<]+)<|resource=\"([^\"]+)\"", text):
        if ''.join(res) not in acl_ids:
            problems.append(f'{path} needs the ACL resource {"".join(res)}, which acl.xml does not declare')
    for menu in re.findall(r"setActiveMenu\('([^']+)'\)", text):
        if menu not in menu_ids:
            problems.append(f'{path} activates the menu item {menu}, which menu.xml does not have')
    for url in re.findall(r"""['"](\\w+)/post/\\w+['"]""", text):
        if url != route:
            problems.append(f'{path} links to the route {url}, the module has {route}')
keys = set(re.findall(r"dataPersistor->\w+\('([^']+)'", save + provider))
if keys != {'acme_blog_post'}:
    problems.append(f'Save and the form data provider use the persistor keys {sorted(keys)}')

if problems:
    print('FAIL: module-create admin_ui surface is incomplete')
    for p in problems:
        print('  ' + p)
    sys.exit(1)
print(f'admin_ui surface is self-consistent ({len(module)} files)')
PY

# create-dirs.sh pulls in what the surface depends on.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
MODULE_DIR="$WORK" bash skills/module-create/scripts/create-dirs.sh Acme Blog admin_ui >/dev/null || {
    echo "FAIL: create-dirs.sh admin_ui exited non-zero"; exit 1; }
for dir in Block/Adminhtml Controller/Adminhtml Ui/DataProvider Model/ResourceModel Api/Data; do
    [ -d "$WORK/Acme/Blog/$dir" ] || { echo "FAIL: create-dirs.sh admin_ui did not create $dir"; exit 1; }
done
