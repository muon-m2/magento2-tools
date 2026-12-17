#!/usr/bin/env bash
# admin-listing and admin-form generate two halves of one admin page: the halves must fit.
#
#   - The grid's row delete sends a POST, but the form skill's Delete controller accepted only GET, so
#     the row delete got a 404. The form's own button sent a GET, which must not change data.
#   - ui_configuration.xsd takes sortOrder as a column attribute. Inside <settings> the listing fails
#     schema validation, and xmllint without the core XSD cannot see it.
#   - The same XSD takes <wysiwyg> only inside <formElements>, not in the <settings> of the field.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

python3 -I - <<'PY'
import glob
import re
import sys

problems = []


def read(path):
    with open(path, encoding='utf-8') as fh:
        return fh.read()


FORM, LISTING = 'skills/admin-form', 'skills/admin-listing'

delete = read(f'{FORM}/templates/controller-delete.php')
if not re.search(r'^class Delete\b.* implements HttpPostActionInterface\b', delete, re.M):
    problems.append('admin-form: the Delete controller is not POST-only')
if 'HttpGetActionInterface' in delete:
    problems.append('admin-form: the Delete controller accepts GET')
if not re.search(r'formKeyValidator->validate\(\$this->getRequest\(\)\)', delete):
    problems.append('admin-form: the Delete controller does not check the form key')
elif delete.index('formKeyValidator->validate(') > delete.index('->deleteById('):
    problems.append('admin-form: the Delete controller checks the form key after the delete')

button = read(f'{FORM}/templates/delete-button.php')
if not re.search(r"deleteConfirm\('%s', '%s', \{", button):
    problems.append('admin-form: DeleteButton passes deleteConfirm() no post data, so it sends a GET')

actions = read(f'{LISTING}/templates/column-actions.php')
if not re.search(r"'delete' => \[.*?'post' => true", actions, re.S):
    problems.append('admin-listing: the row delete does not POST')

routing = read(f'{FORM}/references/controllers-and-routing.md')
if not re.search(r'^\| `delete` \|.*HttpPostActionInterface', routing, re.M):
    problems.append('admin-form: controllers-and-routing.md does not describe Delete as POST')

for path in glob.glob('skills/*/templates/*.xml') + glob.glob(f'{LISTING}/references/*.md'):
    text = read(path)
    for block in re.findall(r'<(?:column|actionsColumn|selectionsColumn)\b.*?</(?:column|actionsColumn|selectionsColumn)>', text, re.S):
        if '<sortOrder>' in block:
            problems.append(f'{path}: <sortOrder> element in a column; it must be an attribute')

for path in glob.glob('skills/*/templates/*.xml') + glob.glob(f'{FORM}/references/*.md'):
    for block in re.findall(r'<field\b[^>]*[^/]>.*?</field>', read(path), re.S):
        if '<wysiwyg>' in re.sub(r'<formElements>.*?</formElements>', '', block, flags=re.S):
            problems.append(f'{path}: <wysiwyg> outside <formElements>')

if problems:
    print('FAIL: admin-listing and admin-form do not fit together')
    for p in problems:
        print('  ' + p)
    sys.exit(1)
print('PASS: the listing and the form fit together')
PY
