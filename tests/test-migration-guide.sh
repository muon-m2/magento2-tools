#!/usr/bin/env bash
# MIGRATION.md against the plugin: what it names as current exists, what it names as removed or renamed
# does not, and each old flag is one that the skill still accepts.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, os, re, sys
read = lambda p: open(p, encoding='utf-8').read()
guide, bad = read('MIGRATION.md'), []
skills = {p.split('/')[1]: read(p) for p in glob.glob('skills/*/SKILL.md')}
scripts = [p for pat in ('skills/*/scripts/*.sh', 'scripts/*.sh', 'hooks/*.sh') for p in glob.glob(pat)]

def section(text, name):
    m = re.search(rf'^#+ {re.escape(name)}\s*\n(.*?)(?=^#|\Z)', text, re.M | re.S)
    return m.group(1) if m else ''

def table(name):
    """The rows below the header, as lists of cells. An empty table would make this test pass for nothing."""
    rows = [[c.strip() for c in line.strip('|').split('|')]
            for line in section(guide, name).splitlines() if line.startswith('|')][2:]
    if not rows: bad.append(f'no table under "{name}"')
    return rows

code = lambda cell: re.findall(r'`([^`]+)`', cell)

# Scripts
removed = [code(row[0])[0] for row in table('Removed scripts')]
for path in removed:
    if os.path.exists('skills/' + path): bad.append(f'{path}: named as removed, but it exists')
for name in set(re.findall(r'[\w/-]*[\w-]+\.sh\b', guide)) - set(removed):
    if not any(('/' + s).endswith('/' + name.lstrip('/')) for s in scripts): bad.append(f'{name}: no such script')

# Flags
documented = ''.join(section(t, 'Inputs') + section(t, 'Scripts') for t in skills.values())
documented += ''.join(re.match(r'(?:#.*\n)+', read(p)).group(0) for p in scripts) + read('skills/context/references/cli-contract.md')
has = lambda flag, text: re.search(re.escape(flag) + r'(?![\w-])', text)
old_flags = set()
for old, new, owners in table('Flags'):
    old, new = code(old)[0], code(new)[0]
    old_flags.add(old)
    for owner in code(owners):
        inputs = section(skills[owner], 'Inputs')
        if not any(has(old, l) and 'deprecated' in l.lower() for l in inputs.splitlines()):
            bad.append(f'{owner}: does not say that it still accepts {old}')
        if not has(new.split('=<')[0], inputs): bad.append(f'{owner}: does not take {new}')
EXTERNAL = {'--include', '--help'}  # of grep, and of every script
for flag in set(re.findall(r'(?<![\w-])--[a-z][a-z-]*', guide)) - old_flags - EXTERNAL:
    if not has(flag, documented): bad.append(f'{flag}: no skill or script documents it')

# Report names. release wrote {Module}-{Version}; its tag {Vendor}_{Module}-{Version} is no report.
registry = read('skills/context/references/artifact-layout.md')
for owner, old, new in table('Report file names'):
    owner = re.match(r'`([a-z0-9-]+)', owner).group(1)
    outputs = section(skills[owner], 'Outputs')
    for name in code(new):
        if '/' + name not in outputs: bad.append(f'{owner}: Outputs has no report {name}')
    for name in code(old):
        if '/' + name + '.' in outputs: bad.append(f'{owner}: Outputs still has the old report {name}')
for name in re.findall(r'`([a-z0-9-]+)`', re.search(r'\n(`audit`, .*?)keep their names', guide, re.S).group(1)):
    if name not in skills or f'| {name} |' not in registry: bad.append(f'{name}: no report in artifact-layout.md')

# Skills, commands, links and variables
for name in re.findall(r'/magento2-tools:([a-z0-9-]+)', guide):
    if name not in skills and not os.path.exists(f'commands/{name}.md'): bad.append(f'{name}: no such skill or command')
for target, anchor in re.findall(r'\]\(([^)#\s]*)(?:#([^)]+))?\)', guide):
    page = target or 'MIGRATION.md'
    if not os.path.exists(page): bad.append(f'link to {page}: no such file'); continue
    slugs = {re.sub(r'[^\w\- ]', '', h.lower()).replace(' ', '-') for h in re.findall(r'^#+ (.+)$', read(page), re.M)}
    if anchor and anchor not in slugs: bad.append(f'link to {page}#{anchor}: no such heading')
for field in ('not_comparable', 'diffRef', 'pluginVersion', 'runId'):
    if field not in guide or field not in read('skills/context/references/findings-schema.md'):
        bad.append(f'{field}: not in the guide or not in findings-schema.md')
for name in ('README.md', 'docs/README.md', 'docs/getting-started.md', 'CHANGELOG.md'):
    if 'MIGRATION.md' not in read(name): bad.append(f'{name}: no link to MIGRATION.md')

print('\n'.join('FAIL: ' + b for b in sorted(set(bad))) or 'OK')
sys.exit(1 if bad else 0)
PY
