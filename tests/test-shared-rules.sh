#!/usr/bin/env bash
# test-shared-rules.sh — the rules that many skills share live once, in
# context/references/shared-rules.md. Pins that the file holds them, that every skill points to it and
# reuses the context document, and that no paragraph is copied into several SKILL.md files again.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import collections, glob, os, re, sys

fail = 0
def bad(msg):
    global fail
    print('FAIL: ' + msg)
    fail = 1

SHARED = 'skills/context/references/shared-rules.md'
try:
    shared = ' '.join(open(SHARED, encoding='utf-8').read().split())
except OSError:
    shared = ''
    bad(f'{SHARED} is missing')
for rule in ('Run scripts, do not read them', '`--help` shows the inputs', '{output_root}', 'never under `{ctx.magento_root}`',
             'Source of truth', 'PER-CS 3.0', '--standard=Magento2', 'add-license-headers.sh',
             'resolve-dep-constraint.sh', 'never `"*"`', 'without asking for approval',
             'docs --module='):
    if rule not in shared:
        bad(f'{SHARED} lost the rule {rule!r}')

# source-of-truth.md adds the doubtful cases to the "Source of truth" section. It repeats no rule of it:
# no run of eight words is in both files, and each names the other.
SOT = 'skills/context/references/source-of-truth.md'
def runs(text, n=8):
    words = re.findall(r'[a-z0-9_]+', text.lower())
    return {' '.join(words[i:i + n]) for i in range(len(words) - n + 1)}
sot = open(SOT, encoding='utf-8').read()
for twice in sorted(runs(sot) & runs(shared))[:5]:
    bad(f'{SOT} repeats {SHARED}: "{twice}"')
for order in ('stop at the first that answers', '.claude/m2/rules.md', 'Skill templates'):
    if order in sot:
        bad(f'{SOT} states the order of the sources again ({order!r}); it is in {SHARED}')
if 'shared-rules.md' not in sot or 'source-of-truth.md' not in shared:
    bad('shared-rules.md and source-of-truth.md must point to each other')

# A block (bullet or paragraph) of 180+ characters may appear in at most three skills. The pointers to
# the shared file are the exception: each is the one line that keeps a gate or safety rule in view.
POINTERS = ('**Source of truth.**', '**Dry run.**', '**Shared rules.**', 'Stamp the license header')
seen = collections.defaultdict(set)
for path in sorted(glob.glob('skills/*/SKILL.md')):
    name = os.path.basename(os.path.dirname(path))
    body = open(path, encoding='utf-8').read().split('---', 2)[2]
    if name != 'context':
        core = body.partition('## Core Rules')[2].partition('\n## ')[0]
        if 'context/references/shared-rules.md' not in core:
            bad(f'{name}: Core Rules must name context/references/shared-rules.md')
        if 'do not read them' not in core:
            bad(f'{name}: Core Rules must say that scripts are run, not read')
        # the generators rely on the file for the source order, the headers and the dry run
        if '**Dry run.** `--dry-run` asks for no approval' in core and 'Read `context/references/shared-rules.md` before' not in core:
            bad(f'{name}: a generator must read shared-rules.md before Phase 1')
        if 'Use the context document already in this conversation' not in body or '"Reusing the context"' not in body:
            bad(f'{name}: must reuse the context document of the conversation ("Reusing the context")')
        if re.search(r'^#+ Output root', body, re.M):
            bad(f'{name}: the output root is one line in Outputs, not a section')
    for block in re.split(r'\n\s*\n|\n(?=- )', re.sub(r'```.*?```', '', body, flags=re.S)):
        text = ' '.join(block.split())
        if len(text) >= 180 and not any(p in text[:60] for p in POINTERS):
            seen[text].add(name)
for text, names in seen.items():
    if len(names) > 3:
        bad(f'{len(names)} skills repeat a block ({", ".join(sorted(names))}): {text[:90]}...')

if not fail:
    print('shared rules: one text, every skill points to it')
sys.exit(fail)
PY
