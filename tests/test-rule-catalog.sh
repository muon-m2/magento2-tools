#!/usr/bin/env bash
# The rule catalog (skills/context/rules/*.json) explains what our findings report, and only that:
# every category and every rule id that a script or checklist of this plugin uses has an entry, no entry
# names an id that nothing uses, and every example is valid code. Plus the contract of explain-rule.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, json, os, re, shutil, subprocess, sys, tempfile

bad = []
def read(p): return open(p, encoding='utf-8').read()
def explain(*args, cwd=None):
    r = subprocess.run(['bash', os.path.abspath('skills/context/scripts/explain-rule.sh'), *args],
                       capture_output=True, text=True, cwd=cwd)
    return r.returncode, r.stdout, r.stderr

# --- the catalog
entries, owner_of = {}, {}
for path in sorted(glob.glob('skills/context/rules/*.json')):
    producer = os.path.basename(path)[:-5]
    if not os.path.isdir(f'skills/{producer}'):
        bad.append(f'{path}: no skill of that name')
    for e in json.loads(read(path)):
        rid = e.get('id', '')
        if not re.fullmatch(re.escape(producer) + r'/[a-z][\w-]*(/[\w.-]+)?', rid):
            bad.append(f'{path}: id {rid!r} is not {producer}/category[/subcategory]')
        if rid in entries:
            bad.append(f'{rid}: two entries')
        entries[rid] = e
        unknown = set(e) - {'id', 'title', 'rule', 'why', 'examples', 'covers', 'tool', 'same_as'}
        if unknown:
            bad.append(f'{rid}: unknown fields {sorted(unknown)}')
        if 'same_as' in e:
            if set(e) & {'title', 'rule', 'why', 'examples'}:
                bad.append(f'{rid}: same_as and a text of its own')
        elif not all(isinstance(e.get(k), str) and e[k].strip() for k in ('title', 'rule', 'why')) or not e.get('examples'):
            bad.append(f'{rid}: needs title, rule, why and examples')
        ids = [rid] + ['/'.join(rid.split('/')[:2]) + '/' + i for c in e.get('covers', []) for i in c['ids']]
        for i in ids:
            if i in owner_of:
                bad.append(f'{i}: in {owner_of[i]} and in {rid}')
            owner_of[i] = rid
for rid, e in entries.items():
    if 'same_as' in e and 'same_as' in entries.get(e['same_as'], {'same_as': 1}):
        bad.append(f'{rid}: same_as must name an entry that has the text')
if len(entries) < 80:
    bad.append(f'only {len(entries)} entries')

# --- the ids in use, derived from the files that use them
used = set()
def use(where, ids, at_least):
    ids = set(ids)
    if len(ids) < at_least:
        bad.append(f'{where}: found {len(ids)} ids, expected {at_least} or more')
    used.update(ids)

cats = {}
for path in ('finding-shape', 'findings-schema'):
    vocab = re.search(r'## Per-Skill Category Vocabulary(.*?)(?:\n## |\Z)', read(f'skills/context/references/{path}.md'), re.S).group(1)
    for block in re.split(r'\n### ', vocab)[1:]:
        name, _, body = block.partition('\n')
        for term in body.split('|'):
            m = re.match(r'^`([a-z][\w-]*)`', term.strip())
            if m: cats.setdefault(name.strip(), set()).add(m.group(1))
for skill in ('review', 'security'):   # headings such as "Logging (category: `logging`)"
    for p in glob.glob(f'skills/{skill}/references/*checklist*.md'):
        cats[skill] |= set(re.findall(r'\(category: `([a-z][\w-]*)`', read(p)))
cats['lint'].discard('surface')   # such a finding always carries its SI id
for producer, names in cats.items():
    use(producer + ' categories', {f'{producer}/{c}' for c in names}, 5)

S = lambda p: read(f'skills/{p}')
use('surface-invariants.sh', {f'lint/surface/{i}' for i in re.findall(r"add\('(SI-\d\d)'", S('lint/scripts/surface-invariants.sh'))}, 12)
use('secret-scan.sh', {f'security/secret/{i}' for i in re.findall(r"\('([a-z0-9-]+)', '(?:critical|high|medium|low)'", S('security/scripts/secret-scan.sh'))}, 17)
cross = S('security/scripts/cross-module-scan.sh')
use('cross-module-scan.sh', {f'security/{c}/{s}' for c, s in re.findall(r"'category': '([\w-]+)',\s*'subcategory': '([\w-]+)'", cross)}, 2)
pair = r"'([\w-]+)',\s*'(" + '|'.join(cats['perf-audit']) + r")',"
use('perf-audit scripts', {f'perf-audit/{c}/{s}' for p in ('static-perf', 'runtime-checks', 'fpc-probe')
                           for s, c in re.findall(pair, S(f'perf-audit/scripts/{p}.sh'))}, 16)
ready = S('marketplace/scripts/check-readiness.sh')
use('check-readiness.sh', {f'marketplace/{c}/{s}' for c, s in re.findall(
    r'finding\(\s*(?:"\w+"|severity), "(\w+)",.*?subcategory="([\w-]+)"', ready, re.S)}, 17)
AREA = {'M': 'metadata', 'D': 'documentation', 'S': 'packaging', 'P': 'packaging', 'T': 'testing', 'L': 'documentation'}
eqp = re.findall(r'^\| ([A-Z])(\d+) \|', S('marketplace/references/eqp-checklist.md'), re.M)
use('eqp-checklist.md', {f'marketplace/{AREA[a]}/{a}{n}' for a, n in eqp}, 26)
wcag = re.findall(r'\*\*Rule (\w+) .*?Subcategory: `([\w-]+)`', S('a11y-audit/references/wcag-rules.md'), re.S)
use('wcag-rules.md', {f'a11y-audit/{c}/{r}' for r, c in wcag}, 12)

for i in sorted(used - set(owner_of)):
    bad.append(f'{i}: in use, but the catalog has no text for it')
tools = {r for r, e in entries.items() if e.get('tool')}
for i in sorted(set(owner_of) - used):
    # a rule of an external tool for which we do hold text
    if not re.match(r'(' + '|'.join(map(re.escape, tools)) + r')/', i):
        bad.append(f'{i}: in the catalog, but nothing reports it')

# --- what the scripts print for each id
for i in sorted(used):
    rc, out, err = explain(i)
    if rc or 'Rule: ' not in out or 'Why: ' not in out or 'Example (' not in out or 'Fixed by: ' not in out:
        bad.append(f'explain-rule.sh {i}: exit {rc}, incomplete: {err.strip() or out[:80]!r}')
    if len(out) > 2600:
        bad.append(f'explain-rule.sh {i}: {len(out)} characters, the answer must stay short')
    parts = i.split('/')
    route = subprocess.run(['bash', 'skills/context/scripts/route-finding.sh', f'--skill={parts[0]}', f'--category={parts[1]}']
                           + [f'--subcategory={s}' for s in parts[2:]], capture_output=True, text=True).stdout.split('\t')
    want = f'Fixed by: {route[0]} ({route[1]})' if route[0] != 'unrouted' else 'Fixed by: not routed'
    if want not in out:
        bad.append(f'{i}: route-finding.sh says {route[:2]}, explain-rule.sh does not')

# --- examples are valid code
tmp = tempfile.mkdtemp()
CHECK = {'.php': ['php', '-l'], '.phtml': ['php', '-l'], '.xml': ['xmllint', '--noout'], '.js': ['node', '--check']}
checked = 0
for rid, e in entries.items():
    for n, ex in enumerate(e.get('examples', [])):
        code, ext = '\n'.join(ex['code']) + '\n', os.path.splitext(ex['file'])[1]
        if ext == '.json':
            try: json.loads(code)
            except ValueError as x: bad.append(f"{rid}: {ex['file']}: {x}")
            continue
        if ext in ('.php', '.phtml') and '<?php' not in code and '<?=' not in code and ext == '.php':
            bad.append(f"{rid}: {ex['file']}: no <?php")
        if ext not in CHECK:
            if ext not in ('.less', '.graphqls', '.csv', '.diff', '') : bad.append(f"{rid}: {ex['file']}: unknown type")
            continue
        if not shutil.which(CHECK[ext][0]): continue
        f = os.path.join(tmp, f'x{ext}')
        open(f, 'w', encoding='utf-8').write(code)
        r = subprocess.run(CHECK[ext] + [f], capture_output=True, text=True)
        checked += 1
        if r.returncode or 'Deprecated' in r.stdout + r.stderr:
            bad.append(f"{rid}: {ex['file']}: {(r.stdout + r.stderr).strip()[:200]}")
shutil.rmtree(tmp)

# --- the command
def want(args, rc, *texts, **kw):
    got, out, err = explain(*args, **kw)
    for t in texts:
        if t not in out + err: bad.append(f'explain-rule.sh {args}: no {t!r} in {(out + err)[:200]!r}')
    if got != rc: bad.append(f'explain-rule.sh {args}: exit {got}, expected {rc}')
    return out
want([], 2, 'FAIL')
want(['a', 'b'], 2, 'FAIL')
want(['--nope'], 2, 'FAIL')
want(['SI-07'], 0, 'lint/surface/SI-07', 'admin-form')
want(['si-07'], 0, 'lint/surface/SI-07', cwd='/')
want(['M3'], 0, 'marketplace/metadata/type-invalid', 'M3')
want(['security/secret/jwt'], 0, 'security/secret/jwt')
want(['L1'], 1, 'a11y-audit/aria/L1', 'marketplace/documentation/license-file-missing')   # two skills use it
want(['lint/surface/SI-99'], 1, 'lint/surface/SI-')                                       # nearest
want(['perf-audit/n_plus_on'], 1, 'perf-audit/n_plus_one')
want(['no-such-thing-at-all'], 1, '--list')
want(['a11y-audit/aria'], 0, 'AR1', 'L2')                                                  # a category shows its rules
want(['lint/surface'], 0, 'lint/surface/SI-01', 'lint/surface/SI-12')
if 'security/encryption' in want(['review/security/csrf'], 0, 'review/security/csrf', 'form key', 'Fixed by: fix'):  # the text of security/csrf
    bad.append('review/security/csrf: shows the general text')
want(['review/security/csrf-token'], 0, 'review/security', "no text of its own for 'csrf-token'")  # reviewers write free subcategories
want(['marketplace-0004'], 1, 'number of one finding')
want(['review-2026-05-23-001'], 1, 'number of one finding')
# a rule of an external tool: our text when we have it, else the tool that owns it
want(['Magento2.Security.InsecureFunction.Found'], 0, 'phpcs', 'Rule: ')
want(['security/eqp/Magento2.Security.InsecureFunction'], 0, 'phpcs', 'Rule: ')
for i in ('Squiz.PHP.Eval.Discouraged', 'lint/style/Squiz.PHP.Eval.Discouraged'):
    if 'Rule: ' in want([i], 0, 'phpcs'): bad.append(f'{i}: text invented for a foreign rule')
want(['lint/complexity/CyclomaticComplexity'], 0, 'phpmd')
want(['lint/type/phpstan'], 0, 'phpstan')
want(['review/api'], 0, 'webapi', 'graphql')                                               # owner depends on the file
full = want(['--list'], 0)
if len(full.splitlines()) != len(entries): bad.append(f'--list: {len(full.splitlines())} lines for {len(entries)} entries')
part = want(['--list', 'lint/surface'], 0)
if len(part.splitlines()) != 12: bad.append(f'--list lint/surface: {len(part.splitlines())} lines')
want(['--list', 'nope'], 1, 'FAIL')

for b in bad: print('FAIL: ' + b)
if bad: sys.exit(1)
print(f'{len(entries)} entries explain the {len(used)} ids in use, {checked} examples linted')
PY
