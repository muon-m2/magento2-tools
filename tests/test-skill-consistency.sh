#!/usr/bin/env bash
# One way to spell a flag, ask for approval, name a report and brief a reviewer, in every skill.
# Rules: the table "Flags, gates and reports" in docs/authoring-standard.md.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, os, re, sys
REFS = 'skills/context/references/'
read = lambda p: open(p, encoding='utf-8').read()
bad, skills = [], {p.split('/')[1]: read(p) for p in sorted(glob.glob('skills/*/SKILL.md'))}

def section(text, name):
    m = re.search(rf'^## {re.escape(name)}\s*\n(.*?)(?=^## |\Z)', text, re.M | re.S)
    return m.group(1) if m else ''

GENERATORS = {'admin-form', 'admin-listing', 'breeze-adapt', 'breeze-theme', 'cli-command', 'data-migration',
              'eav-attribute', 'extension-point', 'frontend', 'graphql', 'indexer', 'message-queue',
              'module-create', 'system-config', 'webapi', 'widget'}
WRITERS = GENERATORS | {'deploy', 'docs', 'feature', 'fix', 'i18n', 'lint', 'release', 'remediate',
                        'test-generate', 'upgrade'}
# breeze-*, data-migration, frontend and module-create start from the request alone; module-create
# confirms only large modules.
GATED = WRITERS - {'breeze-adapt', 'breeze-theme', 'data-migration', 'frontend', 'i18n', 'module-create'}
# No target module: the resolver, a feature request, a theme name.
NO_MODULE = {'context', 'feature', 'breeze-theme'}
READ_ONLY = {'context', 'debug', 'review', 'audit', 'triage', 'security', 'perf-audit', 'a11y-audit',
             'marketplace', 'breeze-compat'}
for name in sorted(set(skills) ^ (WRITERS | READ_ONLY)):
    bad.append(f'{name}: list it in this test as a writer or as read-only, or remove it')

# Flags
OLD = {
    r'--yes-auto\b': '--yes', r'--auto-fix\b': '--yes', r'--auto(?![-\w])': '--yes',
    r'--scan-only\b': '--dry-run', r'--validate-only\b': '--dry-run',
    r'--diff\s+(?:\[?<|origin/|main\b|HEAD)': '--diff=<ref>', r'\]\s+\[?quick\]?(?=\s|$)': '--quick',
}
# The contract is the list of old spellings; docs/superpowers holds local, historical plans.
EXEMPT = {REFS + 'cli-contract.md'}
pages = [p for pat in ('skills/*/SKILL.md', 'skills/*/references/*.md', 'skills/*/templates/*.md', 'commands/*.md',
                       'docs/*.md', 'README.md') for p in glob.glob(pat)]
for page in sorted(set(pages) - EXEMPT):
    for n, line in enumerate(read(page).splitlines(), 1):
        if 'deprecated' in line.lower():
            continue
        for old, new in OLD.items():
            if re.search(old, line):
                bad.append(f'{page}:{n}: old spelling, use {new}')
SCOPES, FORMATS = {'module', 'site', 'vendor', 'theme'}, {'markdown', 'json', 'sarif'}
for name, text in skills.items():
    inputs = section(text, 'Inputs')
    if name != 'context' and 'context/references/cli-contract.md' not in inputs:
        bad.append(f'{name}: Inputs does not cite context/references/cli-contract.md')
    if name not in NO_MODULE and '--module=' not in inputs:
        bad.append(f'{name}: Inputs does not take --module=')
    if name in WRITERS and '--dry-run' not in inputs:
        bad.append(f'{name}: changes files but Inputs has no --dry-run')
    if name in READ_ONLY and '--dry-run' in inputs:
        bad.append(f'{name}: read-only, so --dry-run means nothing')
    for values in re.findall(r'--scope=([a-z|]+)', inputs):
        if set(values.split('|')) - SCOPES: bad.append(f'{name}: --scope={values} is outside the contract')
    for values in re.findall(r'--format=([a-z|]+)', inputs):
        extra = set(values.split('|')) - FORMATS - ({'html'} if name == 'review' else set())
        if extra: bad.append(f'{name}: --format={values} is outside the contract')

if '--min-severity=' not in section(skills['triage'], 'Inputs'): bad.append('triage: Inputs does not take --min-severity=')

# Approval gates
REPLY = re.compile(r'["\'`“*](yes|approved|go|ok)["\'`”*]', re.I)
for name, text in skills.items():
    heads = re.findall(r'^### .*$', text, re.M)
    marked = [h for h in heads if h.endswith('(APPROVAL GATE)')]
    cites = 'context/references/approval-gate.md' in text
    if (name in GATED) != bool(marked): bad.append(f'{name}: gate heading "(APPROVAL GATE)" expected: {name in GATED}')
    if name in GATED and not cites: bad.append(f'{name}: does not cite context/references/approval-gate.md')
    for h in heads:
        if re.search(r'\bgate\)?$', h, re.I) and h not in marked: bad.append(f'{name}: other gate marker in "{h}"')
for page in glob.glob('skills/*/SKILL.md') + glob.glob('skills/*/references/*.md') + glob.glob('skills/*/templates/*.md'):
    if page == REFS + 'approval-gate.md': continue
    for n, line in enumerate(read(page).splitlines(), 1):
        words = {w.lower() for w in REPLY.findall(line)}
        # "yes" alone is also an attribute or config value.
        if len(words) > 1 and {'approved', 'go'} & words: bad.append(f'{page}:{n}: lists its own reply words')

# Report names
rows = re.findall(r'^\| ([a-z0-9-]+)(?: \(`--compare`\))? \| `([^`]+)` \| ([^|]+) \|', read(REFS + 'artifact-layout.md'), re.M)
seen = set()
for name, category, kind in rows:
    seen.add(name)
    kind = kind.strip().strip('`')
    if name not in skills: bad.append(f'artifact-layout.md: {name} is not a skill'); continue
    if kind == '(dossier)': continue
    outputs = section(skills[name], 'Outputs')
    owner = r'\{Vendor\}_\{(?:Module|ModuleName|Theme)\}-'
    if not re.search(rf'/{re.escape(category)}/(?:{owner})?{re.escape(kind)}[-.]', outputs):
        bad.append(f'{name}: Outputs has no {category}/…{kind}-… report as artifact-layout.md names it')
for name in sorted(set(skills) - seen - {'context', 'feature'}):
    bad.append(f'artifact-layout.md: no row for {name}')
OLD_NAMES = [r'\{Vendor\}_\{Module\}-\{date\}', r'\{Module\}-\{Version\}\.md', r'deployments/\{(?:ts|timestamp)\}',
             r'deployments/\{YYYY', r'/migrations/\{name\}', r'/debug/\{mode\}']
for page in pages:
    for n, line in enumerate(read(page).splitlines(), 1):
        if any(re.search(o, line) for o in OLD_NAMES): bad.append(f'{page}:{n}: old report name')
for name in sorted(GENERATORS):
    if 'context/references/run-report.md' not in skills[name]: bad.append(f'{name}: does not cite context/references/run-report.md')

# Reviewer dimensions: the agent defines each one a dispatch may name.
agent = read('agents/reviewer.md')
for dim in ('Architecture/API', 'Security', 'Frontend/admin', 'Testing/tooling', 'Performance/operations',
            'Accessibility', 'Marketplace readiness'):
    if f'- **{dim}:**' not in agent: bad.append(f'agents/reviewer.md: no scope for {dim}')
    if not re.search(rf'`reviewer` \|.*{re.escape(dim)}', read(REFS + 'execution-modes.md')):
        bad.append(f'execution-modes.md: no model tier for {dim}')
for name in ('security', 'perf-audit', 'a11y-audit', 'marketplace'):
    mode = section(skills[name], 'Execution Mode')
    if not re.search(r'model: ?"?(opus|sonnet)', mode): bad.append(f'{name}: Execution Mode names no model for the reviewer')
for n, line in enumerate(read('skills/audit/references/dimensions.md').splitlines(), 1):
    if '`reviewer` agent' in line and re.search(r'\| haiku', line): bad.append(f'audit dimensions.md:{n}: reviewer tier differs from execution-modes.md')

for b in bad: print('FAIL:', b)
if len(skills) < 30: sys.exit(f'FAIL: only {len(skills)} skills found')
if bad: sys.exit(1)
print(f'PASS: {len(skills)} skills share flags, gates, report names and reviewer dimensions')
PY
