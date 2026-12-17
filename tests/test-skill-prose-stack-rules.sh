#!/usr/bin/env bash
# What the skills and agents tell the model about a command behind the runner, and what the user docs say about a
# recognised stack. The rules are in skills/context/references/stack-profile.md; they hold for every container
# runner, not only for docker-magento:
#   - a path behind the runner has no {ctx.magento_root}/ prefix: the runner works in the Magento root
#   - an environment variable behind the runner goes through `env`
#   - no command is written with a fixed container, service or user
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

python3 -I - <<'PY'
import glob, re, sys
read = lambda p: open(p, encoding='utf-8').read()
bad = []
prose = sorted(glob.glob('skills/*/SKILL.md') + glob.glob('skills/*/references/*.md') + glob.glob('agents/*.md'))

RUNNER = r'\{(?:ctx\.)?(?:runner|magento_cli|magento|composer)\}'
# The runner, then a command in the same code span, then a path with the root prefix. A quote ends the search: a
# script that gets RUNNER="{ctx.runner}" beside a host path is something else.
PREFIXED = re.compile(RUNNER + r' [^`"|]*\{ctx\.magento_root\}/')
BARE_ENV = re.compile(r'(?:' + RUNNER + r'|<prefix>|\{xdebug\}) +[A-Z][A-Z0-9_]*=')
FIXED = re.compile(r'docker(?: compose|-compose)? exec\b[^`\n]*-u magento\b')

for path in prose:
    for no, line in enumerate(read(path).splitlines(), 1):
        where = f'{path}:{no}'
        if PREFIXED.search(line):
            bad.append(f'{where}: a path behind the runner has the {{ctx.magento_root}}/ prefix')
        if BARE_ENV.search(line):
            bad.append(f'{where}: a variable behind the runner without `env`')
        # The resolver's own documents describe what it emits.
        if FIXED.search(line) and not path.startswith('skills/context/'):
            bad.append(f'{where}: a fixed "docker … exec -u magento" instead of the runner of the context')

# Coverage is not always where the runner is: whoever writes a coverage command names the Xdebug service.
for path in prose:
    text = read(path)
    if 'XDEBUG_MODE=coverage' in text and 'xdebug_runner' not in text:
        bad.append(f'{path}: a coverage command, but no word about stack_profile.xdebug_runner')

# The agents read with host tools. They must know that the host may not have the code.
for path in sorted(glob.glob('agents/*.md')):
    if 'skills/context/references/stack-profile.md' not in read(path):
        bad.append(f'{path}: does not point to stack-profile.md')

# The one place for running tests exists and is what the other skills point to.
running = 'skills/test-generate/references/running-tests.md'
text = read(running)
for word in ('{ctx.stack_profile.xdebug_runner}', '{ctx.stack_profile.sync_to}', '{ctx.runner} test -e', 'stack-profile.md'):
    if word not in text:
        bad.append(f'{running}: lacks {word}')
for path in ('skills/feature/references/phase6-test.md', 'skills/widget/references/phase3-generate.md',
             'skills/webapi/references/webapi-testing.md', 'skills/test-generate/references/coverage-rules.md',
             'skills/test-generate/references/integration-patterns.md', 'skills/test-generate/references/api-test-patterns.md'):
    if 'running-tests.md' not in read(path):
        bad.append(f'{path}: does not point to running-tests.md')

# User docs: one section, and the short texts link to it.
config = read('docs/configuration.md')
heading = '### docker-magento: nothing to configure'
anchor = '#docker-magento-nothing-to-configure'
if heading not in config:
    bad.append(f'docs/configuration.md: no section "{heading}"')
section = config.split(heading, 1)[-1].split('\n## ', 1)[0]
for word in ('bin/clinotty', 'bin/start', 'bin/copytocontainer', 'bin/copyfromcontainer', 'phpfpm-xdebug', 'Limits:',
             'doctor', 'M2_PHP_CONTAINER'):
    if word not in section:
        bad.append(f'docs/configuration.md: the docker-magento section lacks {word}')
for path in ('README.md', 'docs/getting-started.md', 'docs/new-project-guide.md'):
    if anchor not in read(path):
        bad.append(f'{path}: no link to the docker-magento section')

for line in bad:
    print('FAIL:', line)
if bad:
    sys.exit(1)
print(f'PASS: runner and stack rules in {len(prose)} skill and agent documents, and in the user docs')
PY
