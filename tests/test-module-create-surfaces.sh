#!/usr/bin/env bash
# Build a module from references/surfaces.md alone: write every `path` — `template` pair of every surface,
# fill the tokens, and check that the files fit together.
#
# Most templates belong to another skill (admin-form, webapi, graphql, message-queue, …), so a rename there
# can break a new module without any file of module-create changing. php -l and xmllint see one file at a
# time; a class that nothing generates is found only here. The queue surface had one for a long time: its
# consumer used a message interface that no template created.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

python3 -I - "$WORK/Blog" <<'PY' || exit 1
import os
import re
import sys

out = sys.argv[1]
SKILL = 'skills/module-create'
text = open(f'{SKILL}/references/surfaces.md', encoding='utf-8').read()
BASE = {
    'Vendor': 'Acme', 'ModuleName': 'Blog', 'Module': 'Blog', 'EntityName': 'Post', 'Entity': 'Post',
    'entity': 'post', 'entities': 'posts', 'vendor_lower': 'acme', 'module_lower': 'blog', 'route': 'posts',
    'VENDOR_UPPER': 'ACME', 'MODULE_UPPER': 'BLOG', 'ENTITY_UPPER': 'POST', 'DESC': 'STATUS', 'action': 'index',
    'parent_id_key': 'blog_id', 'ParentIdAccessor': 'BlogId', 'CronJobName': 'SyncPosts',
    'cron_job_name': 'acme_blog_sync_posts', 'CronGroup': 'default', 'Schedule': '0 2 * * *',
    'ConsumerName': 'PostExportConsumer', 'PublisherName': 'PostExportPublisher',
    'TopicName': 'acme.blog.post.export', 'QueueName': 'acme.blog.post_export', 'ConnectionName': 'db',
    'ExchangeName': 'magento', 'MessageName': 'PostExportMessage', 'FeatureName': 'PostExport',
    'ServiceName': 'PostExport', 'ControllerName': 'View', 'ActionName': 'Index', 'description': 'post job',
    'Name': 'Post', 'name': 'post', 'module-kebab-case': 'blog', 'php_constraint': '~8.3.0',
    'framework_constraint': '103.0.*', 'author': 'A', 'author_email': 'a@example.com',
}
problems = []
module = {}


def fill(body, values, path):
    def token(match):
        if match.group(1) in values:
            return values[match.group(1)]
        problems.append(f'{path}: no value for {match.group(0)}')
        return 'Unfilled'
    return re.sub(r'\{([A-Za-z][A-Za-z0-9_-]*)\}', token, body)


def bullets(section):
    """- `target`[, `sibling`] — text `[skill/]templates/x` (adapt: …), over several lines."""
    for item in re.findall(r'^- (.*?)(?=^\S|^$|\Z)', section, re.M | re.S):
        tpl = re.search(r'`((?:[a-z0-9-]+/)?templates/[^`]+)`', item)
        targets = re.findall(r'`([^`\s]+\.[a-zA-Z]+)`', item.split('—')[0])
        if not tpl or not targets or 'templates/' in targets[0]:
            continue
        for target in targets:
            yield (target if '/' in target else os.path.join(os.path.dirname(targets[0]), target)), \
                tpl.group(1), '(adapt' in item


for title, section in re.findall(r'^## ([^\n]+)\n(.*?)(?=^## |\Z)', text, re.M | re.S):
    values = dict(BASE)
    if title == 'Queue':
        values['EntityName'] = BASE['MessageName']     # as the section says
    acl_ids, acl_refs = set(), {}
    renames = re.findall(r'^\| `([^`]+)` \| `([^`]+)` \|$', section, re.M) if title == 'Admin UI' else []
    for target, tpl, adapt in bullets(section):
        src = f'{SKILL}/{tpl}' if tpl.startswith('templates/') else f'skills/{tpl}'
        if not os.path.isfile(src):
            problems.append(f'{title}: {target} maps to {src}, which does not exist')
            continue
        path = fill(target, values, target)
        body = open(src, encoding='utf-8').read()
        # What surfaces.md tells the model to leave out: EXAMPLE blocks. They end at the next member.
        if 'EXAMPLE' in body and path.endswith('.php'):
            end = r';\n' if re.search(r'^interface ', body, re.M) else r'\n    \}\n'
            body = re.sub(r'\n    /\*\*\n     \* EXAMPLE(?:(?!\*/).)*\*/.*?' + end, '\n', body, flags=re.S)
        elif 'EXAMPLE' in body and src.startswith('skills/webapi/'):
            body = re.sub(r'\s*<!--\s*EXAMPLE.*?-->\s*<route .*?</route>', '', body, flags=re.S)
        body = re.sub(r'<!--.*?-->', '', body, flags=re.S) if path.endswith('.xml') else body
        for old, new in renames:
            body = body.replace(old, new)
        if path in module and path not in ('etc/acl.xml', 'etc/di.xml'):
            problems.append(f'{title}: {path} is generated twice')
        body = re.sub(r'\{(Short|Describe)[^}]*\}', 'Text', body)
        # The model adapts these. Do here what their note says about the name; the body is not checked.
        if adapt:
            ns = os.path.dirname(path).replace('/', '\\')
            body = re.sub(r'^namespace .*;', lambda m: f'namespace Acme\\Blog\\{ns};', body, flags=re.M)
            body = re.sub(r'^class \S+', f'class {os.path.basename(path)[:-4]}', body, flags=re.M)
            values = dict(values, EntityName='Post')
        filled = fill(body, values, path)
        if path == 'etc/acl.xml':
            acl_ids |= set(re.findall(r'<resource id="(Acme_Blog::\w+)"', filled))
            # "if not already present": an earlier surface wrote it.
            if path in module:
                continue
        else:
            for ref in re.findall(r'(?:\bresource="|\bref="|<(?:aclR|r)esource>|ADMIN_RESOURCE = \')(Acme_Blog::\w+)', filled):
                acl_refs.setdefault(ref, path)
        module[path] = filled
        values = dict(values, EntityName=BASE['MessageName']) if title == 'Queue' else values

    # A surface may be declared without any other, so it brings the ACL resources that its files name. One that
    # is not declared cannot be granted to a role or an integration.
    for ref, path in sorted(acl_refs.items()):
        if ref not in acl_ids:
            problems.append(f'{title}: {path} uses {ref}, which no acl.xml of this surface declares')

# The Tests section names templates without a path. These three test classes that are generated above.
for tpl, name in (('module-create/templates/test-repository.php', 'Test/Unit/Model/PostRepositoryTest.php'),
                  ('module-create/templates/test-resolver.php', 'Test/Unit/Model/Resolver/GetPostTest.php'),
                  ('message-queue/templates/test-consumer-unit.php',
                   'Test/Unit/Model/Consumer/PostExportConsumerTest.php')):
    if os.path.basename(tpl) not in text:
        problems.append(f'surfaces.md does not name {tpl}')
    queue = {'EntityName': BASE['MessageName']} if 'consumer' in tpl else {}
    module[name] = fill(open(f'skills/{tpl}', encoding='utf-8').read(), dict(BASE, **queue), name)

for need in ('Model/Post.php', 'Api/PostRepositoryInterface.php', 'Model/PostRepository.php', 'etc/webapi.xml',
             'Controller/Adminhtml/Post/Save.php', 'Model/Resolver/ListPost.php', 'Cron/SyncPosts.php',
             'Model/Consumer/PostExportConsumer.php', 'Api/Data/PostExportMessageInterface.php'):
    if need not in module:
        problems.append(f'{need} is not generated; is the list in surfaces.md still "- `path` — `template`"?')

defined = {p[:-4].replace('/', '\\') for p in module if p.endswith('.php')}
for path, body in sorted(module.items()):
    if 'EXAMPLE' in body or re.search(r'\bactivate\b', body):
        problems.append(f'{path}: the `activate` example is left in')
    if path.endswith('.php'):
        ns, cls = 'Acme\\Blog\\' + os.path.dirname(path).replace('/', '\\'), os.path.basename(path)[:-4]
        if f'namespace {ns};' not in body or not re.search(rf'^(?:class|interface) {cls}\b', body, re.M):
            problems.append(f'{path} does not declare {ns}\\{cls}')
        code = re.sub(r'/\*.*?\*/|//[^\n]*', '', body, flags=re.S)
    elif path.endswith(('.xml', '.graphqls')):
        code = re.sub(r'^#.*$', '', body, flags=re.M).replace('\\\\', '\\')
    else:
        continue
    for ref in sorted(set(re.findall(r'\bAcme\\Blog\\([A-Za-z\\]+)', code))):
        if path.endswith('.php') and f'namespace Acme\\Blog\\{ref};' in code:
            continue
        # Magento generates factories and extension interfaces.
        base = re.sub(r'Factory$', '', ref)
        if ref.endswith('ExtensionInterface') or base in defined:
            continue
        problems.append(f'{path} uses Acme\\Blog\\{ref}, which no surface generates')

if problems:
    print('FAIL: a module built from surfaces.md does not hold together')
    for p in problems:
        print('  ' + p)
    sys.exit(1)
for path, body in module.items():
    os.makedirs(os.path.dirname(f'{out}/{path}') or out, exist_ok=True)
    open(f'{out}/{path}', 'w', encoding='utf-8').write(body)
print(f'{len(module)} files from surfaces.md fit together')
PY

# The same files through the linters, and through the parts of the creation gate that look at content.
FAIL=0
bash skills/context/scripts/add-license-headers.sh "$WORK/Blog" Acme >/dev/null
bash skills/module-create/scripts/verify-created.sh "$WORK/Blog" > "$WORK/gate" 2>&1 </dev/null
# Whole-module files that this test does not write.
bad="$(grep '^  ✗' "$WORK/gate" | grep -vE ' (registration\.php|composer\.json|etc/module\.xml|README\.md|CHANGELOG\.md) missing|LICENSE file missing|db_schema_whitelist|etc/di\.xml missing')"
if [ -n "$bad" ]; then echo "FAIL: verify-created.sh rejects the generated files:"; echo "$bad"; FAIL=1; fi

# The gate stops a file whose template was not finished, and an error it must still see. A docblock tag
# is not the @ operator: the gate rejected every class with @SuppressWarnings(…).
hits() { bash skills/module-create/scripts/verify-created.sh "$WORK/Blog" 2>&1 </dev/null | grep -c "$1"; }
[ "$(hits 'Unfilled template text')" = 0 ] || { echo "FAIL: finished files are reported as unfilled"; FAIL=1; }
for left in 'class {EntityName}Copy {}' '// EXAMPLE custom action' "const ID = '{entity}_id';"; do
    printf '<?php\n%s\n' "$left" > "$WORK/Blog/Model/Left.php"
    [ "$(hits 'Unfilled template text.*Model/Left.php:2')" = 1 ] || { echo "FAIL: the gate accepts: $left"; FAIL=1; }
done
printf '<?php\n/** @SuppressWarnings(PHPMD) */\nclass Left {}\n' > "$WORK/Blog/Model/Left.php"
[ "$(hits 'Forbidden constructs found')" = 0 ] || { echo "FAIL: a docblock tag counts as a forbidden construct"; FAIL=1; }
printf '<?php\n/**\n * Text.\n */\n$a = @unlink($b);\n' > "$WORK/Blog/Model/Left.php"
[ "$(hits 'Forbidden constructs found.*Model/Left.php')" = 1 ] || { echo "FAIL: the gate misses the @ operator"; FAIL=1; }

[ "$FAIL" = 0 ] && echo "PASS: the surfaces of module-create build one consistent module"
exit "$FAIL"
