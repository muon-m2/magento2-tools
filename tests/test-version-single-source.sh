#!/usr/bin/env bash
# A skill version is written in SKILL.md frontmatter and in the generated table, nowhere else.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }
python3 - <<'PY'
import os, re, sys
skills = '|'.join(sorted(s for s in os.listdir('skills') if os.path.isfile(f'skills/{s}/SKILL.md')))
V = r'\d+\.\d+\.\d+'
RULES = [
    ('skill@version', re.compile(rf'(?<![\w/.-])(?:{skills})@{V}')),
    ('SKILL_VERSION literal', re.compile(rf'SKILL_VERSION=["\']?(?:\$\{{SKILL_VERSION:-)?{V}')),
    ('SKILL_VERSION default in a comment', re.compile(rf'SKILL_VERSION\s+default:\s*{V}')),
    ('skillVersion literal', re.compile(rf'["\']skillVersion["\']\s*:\s*["\']{V}')),
    ('Python fallback', re.compile(rf'get\(\s*["\']SKILL_VERSION["\']\s*,\s*["\']{V}')),
]
# The guard must see the forms that were really in the tree before it can vouch for their absence.
for sample in ('- review@2.5.1', 'SKILL_VERSION="${SKILL_VERSION:-1.4.2}"', '#   SKILL_VERSION  default: 2.1.1',
               '"skillVersion": "1.16.1",', "os.environ.get('SKILL_VERSION', '1.0.0')", "'context@1.16.1',"):
    if not any(r.search(sample) for _, r in RULES):
        sys.exit(f'FAIL: the guard no longer recognises {sample!r}')
bad, seen = [], 0
for top in ('skills', 'agents', 'commands'):
    for root, dirs, files in os.walk(top):
        dirs[:] = [d for d in dirs if not d.startswith('.')]  # local caches, never shipped
        for name in files:
            path = os.path.join(root, name)
            if path == 'skills/context/references/skill-versioning.md':
                continue  # holds the generated table, checked by test-version-table-generated.sh
            seen += 1
            for n, line in enumerate(open(path, encoding='utf-8', errors='replace'), 1):
                bad += [f'{path}:{n} {label}: {line.strip()[:90]}' for label, r in RULES if r.search(line)]
for b in bad: print('FAIL:', b)
if seen < 200: sys.exit(f'FAIL: only {seen} files scanned')
if bad: sys.exit(1)
print('PASS: no hard-coded skill version')
PY
