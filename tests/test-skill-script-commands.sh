#!/usr/bin/env bash
# test-skill-script-commands.sh — a SKILL.md shows the exact command of a script, so that nobody has to
# read the script. Pins that the command fits it: the script exists, and it knows every variable set
# before it and every --option after it (directly, or in a library or script it calls).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, os, re, sys

fail = checked = 0
ROOT = {'${CLAUDE_PLUGIN_ROOT}/': '', '${CLAUDE_SKILL_DIR}/': None}
shared = ''.join(open(p, encoding='utf-8').read()
                 for p in glob.glob('skills/context/scripts/**/*.sh', recursive=True))
CALL = re.compile(
    r'((?:\b[A-Z][A-Z0-9_]+=(?:"[^"\n]*"|<[^>\n]*>|\{[^}\n]*\}\S*|[^\s`]*)\s+)*)'
    r'(?:bash )?"?(\$\{CLAUDE_(?:PLUGIN_ROOT|SKILL_DIR)\}/[\w./<>-]+\.(?:sh|mjs))"?([^`\n]*)')
for path in sorted(glob.glob('skills/*/SKILL.md')):
    skill = os.path.dirname(path)
    text = open(path, encoding='utf-8').read().replace('\\\n', ' ')
    text = re.sub(r'"\$\([^\n]*?\)"', '"x"', text)   # a nested command is not an argument
    for env, script, rest in CALL.findall(text):
        rel = script.replace('${CLAUDE_PLUGIN_ROOT}/', '').replace('${CLAUDE_SKILL_DIR}/', skill + '/')
        # <skill> stands for each scanner; a variable must then be known to at least one of them
        files = glob.glob(rel.replace('<skill>', '*'))
        if not files:
            print(f'FAIL: {path} calls {rel}, which does not exist'); fail = 1; continue
        src = ''.join(open(f, encoding='utf-8').read() for f in files)
        src += ''.join(open(f, encoding='utf-8').read() for d in {os.path.dirname(f) for f in files}
                       for f in glob.glob(d + '/*.sh') if os.path.basename(f) in src)
        checked += 1
        for var in re.findall(r'\b([A-Z][A-Z0-9_]+)=', env):
            if not re.search(r'\b' + var + r'\b', src + ('' if 'context/scripts' in rel else shared)):
                print(f'FAIL: {path}: {rel} does not know the variable {var}'); fail = 1
        for opt in re.findall(r'(?<![\w-])(--[a-z][\w-]*)', rest.split(' # ')[0].split(',')[0]):
            if opt not in src:
                print(f'FAIL: {path}: {rel} does not know the option {opt}'); fail = 1
if checked < 60:
    print(f'FAIL: only {checked} script commands found'); fail = 1
if not fail:
    print(f'{checked} script commands in SKILL.md files fit their scripts')
sys.exit(fail)
PY
