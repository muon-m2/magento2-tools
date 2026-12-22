#!/usr/bin/env bash
# Hyva's own skills (context/references/hyva-skills.md) are preferred when present and never required, and what this
# plugin generates without them runs in the CSP build of Alpine.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, os, re, sys
bad = []
read = lambda p: open(p, encoding='utf-8').read()
MAP = 'skills/context/references/hyva-skills.md'
# the skills of hyva-themes/hyva-ai-tools, 2026-12
KNOWN = {'hyva-' + n for n in '''alpine-component child-theme cms-component cms-components-dump cms-custom-field
    compile-tailwind-css create-module exec-shell-cmd playwright-test register-module-tailwind render-media-image
    tailwind-include-exclude theme-list ui-component'''.split()}
text = read(MAP)
for name in sorted(KNOWN):
    if f'`{name}`' not in text: bad.append(f'{MAP}: does not say what happens with {name}')

# every row has a baseline that exists, or says "none"
rows = [[c.strip() for c in l.split('|')[1:-1]] for l in text.splitlines() if re.match(r'\|[^|]+\| `hyva-', l)]
if len(rows) < 12: bad.append(f'{MAP}: {len(rows)} rows with a Hyva skill, expected 12')
for work, skill, base in rows:
    if skill.strip('`') not in KNOWN: bad.append(f'{MAP}: unknown skill {skill}')
    if not base: bad.append(f'{MAP}: {skill} has no baseline and does not say "none"')
    for ref in re.findall(r'`(?:frontend/references/)?([a-z-]+\.md)`', base):
        if not os.path.isfile('skills/frontend/references/' + ref): bad.append(f'{MAP}: baseline {ref} is missing')

# a Hyva skill named elsewhere exists, and its file points to the rules
OPERATIONS = {'hyva-ui-component', 'hyva-cms-component', 'hyva-cms-field'}   # of the frontend skill
for path in glob.glob('skills/**/*.md', recursive=True):
    t = read(path)
    names = set(re.findall(r'`(hyva-[a-z-]+)`', t))
    for n in names - KNOWN - OPERATIONS: bad.append(f'{path}: {n} is no Hyva skill')
    if names & KNOWN and path != MAP and 'hyva-skills.md' not in t: bad.append(f'{path}: names a Hyva skill, but not hyva-skills.md')
for skill in ('frontend', 'test-generate'):
    if 'hyva-skills.md' not in read(f'skills/{skill}/SKILL.md'): bad.append(f'{skill}/SKILL.md: does not point to hyva-skills.md')

# --- generated Alpine code: an attribute holds a name, a loop is "x in xs"
NAME = r'[A-Za-z_$][\w$]*(\.[A-Za-z_$][\w$]*)*'
def check(where, html):
    n = 0
    html = re.sub(r'<\?(?:php|=).*?\?>', lambda m: 'CSP' if 'registerInlineScript' in m.group(0) else '', html, flags=re.S)
    html = re.sub(r'\{[A-Z]\w*\}', 'X', html)
    for attr, value in re.findall(r'\s((?:x-|@|:)[\w.:-]+)=(?:"([^"]*)")', html):
        n += 1
        ok = re.fullmatch(r'(\w+|\(\w+, \w+\)) in ' + NAME, value) if attr == 'x-for' else re.fullmatch(NAME, value)
        if attr == 'x-model' or not ok: bad.append(f'{where}: {attr}="{value}" does not run in the CSP build')
    if len(re.findall(r'</script>', html)) != len(re.findall(r'</script>\s*CSP', html)):
        bad.append(f'{where}: a script without registerInlineScript()')
    return n
seen = check('alpine-component.phtml', read('skills/frontend/templates/alpine-component.phtml'))
patterns = read('skills/frontend/references/alpine-patterns.md')
for block in re.findall(r'```html\n(.*?)```', patterns, re.S): seen += check('alpine-patterns.md', block)
if seen < 8: bad.append(f'only {seen} Alpine attributes found: the check sees nothing')
# the check itself finds what it must find
before = len(bad)
check('control', '<div x-data="card(1)" x-show="!open" x-model="a"></div><script></script>')
if len(bad) - before != 4: bad.append('control: a broken template passes')
else: del bad[before:]

for b in bad: print('FAIL:', b)
if bad: sys.exit(1)
print(f'PASS: {len(rows)} Hyva skills mapped, {seen} Alpine attributes are CSP safe')
PY
