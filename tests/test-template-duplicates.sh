#!/usr/bin/env bash
# One source per template: no two templates may hold the same content. A copy drifts, and then the same
# file comes out differently depending on which skill wrote it.
#
# Comments, blank space and the two spellings of the same token ({Module}/{ModuleName},
# {Entity}/{EntityName}) do not make a difference. To use another skill's template, point to it as
# `{skill}/templates/{file}`, see module-create/references/surfaces.md.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

python3 -I - <<'PY'
import glob
import os
import re
import sys

# Waiting for the pointers in breeze-theme/SKILL.md. Remove the line together with the copy.
PENDING = {
    'skills/breeze-theme/templates/theme-registration.php': 'skills/frontend/templates/theme-registration.php',
    'skills/breeze-theme/templates/theme.xml': 'skills/frontend/templates/theme.xml',
}


def content(path):
    with open(path, encoding='utf-8', errors='replace') as fh:
        text = fh.read()
    if path.endswith(('.xml', '.html', '.md')):
        text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    elif path.endswith(('.php', '.phtml', '.js', '.less')):
        text = re.sub(r'/\*.*?\*/', '', text, flags=re.S)
        text = re.sub(r'^\s*//.*$', '', text, flags=re.M)
    elif path.endswith('.graphqls'):
        text = re.sub(r'^\s*#.*$', '', text, flags=re.M)
    text = text.replace('{Module}', '{ModuleName}').replace('{Entity}', '{EntityName}')
    return re.sub(r'\s+', '', text)


problems, seen, found = [], {}, set()
paths = sorted(p for p in glob.glob('skills/*/templates/**', recursive=True) if os.path.isfile(p))
for path in paths:
    key = content(path)
    if not key:
        continue
    if key in seen:
        pair = (path, seen[key])
        if PENDING.get(path) == seen[key] or PENDING.get(seen[key]) == path:
            found.add(path if path in PENDING else seen[key])
        else:
            problems.append(f'{pair[1]} and {pair[0]} are the same template')
    else:
        seen[key] = path
for path in sorted(set(PENDING) - found):
    problems.append(f'{path} is no longer a copy: remove it from PENDING in this test')

if len(paths) < 100:
    problems.append(f'only {len(paths)} templates found, the glob is wrong')
if problems:
    print('FAIL: a template has more than one source')
    for p in problems:
        print('  ' + p)
    sys.exit(1)
print(f'PASS: {len(paths)} templates, each with one source ({len(PENDING)} copies pending)')
PY
