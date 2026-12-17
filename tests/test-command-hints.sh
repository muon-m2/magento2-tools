#!/usr/bin/env bash
# test-command-hints.sh — a command's argument-hint must not contradict the skill it forwards to.
# Arguments are forwarded verbatim, so a flag the skill does not document is silently ignored.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

python3 - <<'PY'
import glob
import os
import re
import sys

problems = []
commands = {}
for path in sorted(glob.glob('commands/*.md')):
    text = open(path, encoding='utf-8').read()
    name = os.path.basename(path)[:-3]
    hint = re.search(r'^argument-hint:\s*(.+)$', text, re.M).group(1)
    commands[name] = (text, hint)
    script = re.search(r'\$\{CLAUDE_PLUGIN_ROOT\}/(\S+\.sh)', text)
    skill = re.search(r'magento2-tools:([a-z0-9-]+)`', text)
    if not skill and script:  # runs one script: its header comment is the documentation
        header = re.match(r'(?:#.*\n)+', open(script.group(1), encoding='utf-8').read()).group(0)
        for flag in sorted(set(re.findall(r'--[a-z][a-z-]*', hint))):
            if not re.search(re.escape(flag) + r'(?![a-z-])', header):
                problems.append(f'{path}: hint offers {flag}, which {script.group(1)} does not document')
        continue
    skill = skill.group(1)
    if name == 'scaffold':  # dispatcher: "--flags" is a placeholder for the target skill's own
        continue
    docs = ''.join(open(p, encoding='utf-8').read() for p in
                   [f'skills/{skill}/SKILL.md', *glob.glob(f'skills/{skill}/references/*.md')])
    if 'context/references/execution-modes.md' in docs:  # owns --agents / --inline
        docs += open('skills/context/references/execution-modes.md', encoding='utf-8').read()
    for flag in sorted(set(re.findall(r'--[a-z][a-z-]*', hint))):
        if not re.search(re.escape(flag) + r'(?![a-z-])', docs):
            problems.append(f'{path}: hint offers {flag}, which the {skill} skill does not document')

# Defaults and targets the skills state explicitly.
text, hint = commands['test']
if '--missing-only' in hint or 'only when --missing-only' in text:
    problems.append('commands/test.md: --missing-only is the default; the opt-in is --overwrite')
if '<Vendor>_<Module>' not in commands['release'][1]:
    problems.append('commands/release.md: hint omits the module the skill releases')
for name in ('docs', 'lint'):
    if '--module=<Vendor>_<Module>' not in commands[name][1]:
        problems.append(f'commands/{name}.md: the skill takes the module as --module=')

if problems:
    print('FAIL: command hints contradict their skills')
    for p in problems:
        print('  ' + p)
    sys.exit(1)
print(f'{len(commands)} command hints match their skills')
PY
