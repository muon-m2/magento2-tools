#!/usr/bin/env bash
# pending.sh — report what the installation still has to do, such as setup:upgrade, and do nothing of it.
#
# Usage: pending.sh [--json]
#
# Asks Magento with read-only commands, each with a time limit: setup:db:status, app:config:status,
# queue:consumers:list and deploy:mode:show. In production mode it also looks whether the compiled code and the
# static content exist. With magerun2 in the context it adds the indexers that need a reindex.
#
# It looks at the installation that the Magento CLI of the context reaches, and names that CLI in the first line.
# Each item is PENDING, none or UNKNOWN. UNKNOWN says why, and the message of the failed command goes to stderr.
# What cannot be told from outside is listed under "Not checked", never reported as fine.
#
# Inputs (env vars, all optional):
#   MODULES          modules of the deploy, separated by spaces: their queue consumers are looked up
#   MAGENTO_CLI, RUNNER, RUNNER_KIND, MAGENTO_ROOT   default: from CONTEXT_FILE
#   CONTEXT_FILE     default: .claude/.cache/context.json
#   M2_CHECK_TIMEOUT seconds per command (default: 60)
#
# Exits: 0 nothing pending; 1 nothing pending was found, but an item is unknown; 2 usage or environment
#        error; 3 something is pending. 3 is no failure: it is the usual state before a deploy.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

case "$#:${1:-}" in
    0:|1:--json) ;;
    *) m2_usage_error "unknown arguments: $*" ;;
esac
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found"

m2_context_default MAGENTO_CLI
m2_context_default RUNNER
m2_context_default RUNNER_KIND
m2_context_default MAGENTO_ROOT

MODULES="${MODULES:-}" MAGENTO_CLI="$MAGENTO_CLI" RUNNER="$RUNNER" RUNNER_KIND="$RUNNER_KIND" \
MAGENTO_ROOT="${MAGENTO_ROOT:-.}" python3 -I -B - "${SCRIPT_DIR}/../../context/scripts" "${1:-}" <<'PY'
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(sys.argv[1], 'lib'))
from limited import clean, run, seconds  # noqa: E402

CLI, RUNNER = os.environ['MAGENTO_CLI'].split(), os.environ['RUNNER'].split()
ROOT, LIMIT = os.environ['MAGENTO_ROOT'], seconds()
IN_RUNNER = bool(RUNNER) and os.environ['RUNNER_KIND'] != 'bare'
MARKS = {'pending': 'PENDING', 'none': 'none', 'unknown': 'UNKNOWN'}
items, info, not_checked = [], [], []


def item(name, state, detail):
    items.append({'name': name, 'state': state, 'detail': clean(detail, 500)})


def magento(command):
    """(exit code, output, why there is no answer). The message of a failure may hold host and user names of the
    database, so it goes to stderr and not into the result, which ends up in a report."""
    if not CLI:
        return None, '', 'there is no Magento CLI in the context'
    code, out, err = run(CLI + [command, '--no-interaction', '--no-ansi'], LIMIT)
    if code is None:
        return None, '', f'{command} did not finish within {LIMIT} seconds'
    if code not in (0, 2):
        line = next((text for text in (err + '\n' + out).splitlines() if text.strip()), 'no message')
        print(f'WARN: pending: {command}: {clean(line)}', file=sys.stderr)
    return code, out, f'{command} ended with exit code {code}'


def status(name, command, marker, action):
    """Both status commands exit with 2 when there is work. The marker tells that apart from another program's 2."""
    code, out, why = magento(command)
    if code == 0:
        item(name, 'none', f'{command}: up to date')
    elif code == 2 and marker in out:
        detail = f'{command} asks for {action}'
        if re.search(r'newer or older than the database', out):
            detail += '. Magento names versions that do not match: where the code is older than the database, setup:upgrade does not help'
        item(name, 'pending', detail)
    else:
        item(name, 'unknown', why)


def exists(path):
    """True, False or None. Asked inside the runner, because generated/ and pub/ may live only there."""
    if not IN_RUNNER:
        return os.path.exists(os.path.join(ROOT, path))
    code, out, err = run(RUNNER + ['test', '-e', path], LIMIT)
    if code == 0:
        return True
    return False if code == 1 and not (out + err).strip() else None


def module_dir(name):
    """The folder of a module in app/code, vendor/ or dev-packages/, else None."""
    if not re.fullmatch(r'[A-Za-z0-9]+_[A-Za-z0-9]+', name):
        return None
    for root in dict.fromkeys((ROOT, '.')):
        for pattern in ('app/code/' + name.replace('_', '/'), 'vendor/*/*', 'vendor/*/*/src', 'dev-packages/*',
                        'dev-packages/*/src'):
            for path in sorted(glob.glob(os.path.join(root, pattern, 'etc/module.xml'))):
                declared = re.search(r'<module\s[^>]*?\bname\s*=\s*["\']([^"\']+)', xml(path))
                if declared and declared.group(1) == name:
                    return os.path.dirname(os.path.dirname(path))
    return None


def xml(path):
    try:
        with open(path, encoding='utf-8', errors='replace') as fh:
            return re.sub(r'<!--.*?-->', '', fh.read(), flags=re.S)
    except OSError:
        return ''


def consumers():
    code, out, why = magento('queue:consumers:list')
    modules, declared, lost = os.environ['MODULES'].split(), {}, []
    for module in modules:
        path = module_dir(module)
        if path is None:
            lost.append(module)
            continue
        for name in re.findall(r'<consumer\s[^>]*?\bname\s*=\s*["\']([^"\']+)', xml(os.path.join(path, 'etc/queue_consumer.xml'))):
            declared[name] = module
    if code != 0:
        item('queue consumers', 'unknown', why)
        return
    listed = {line.strip() for line in out.splitlines() if re.fullmatch(r'\S+', line.strip())}
    new = sorted(set(declared) - listed)
    if new:
        item('queue consumers', 'pending', 'Magento does not know these yet, start them after the deploy: '
             + ', '.join(f'{clean(n, 80)} ({declared[n]})' for n in new))
    elif lost:
        item('queue consumers', 'unknown', f'module not found: {", ".join(lost)}')
    elif modules:
        item('queue consumers', 'none', 'the modules of this deploy bring no new one')
    else:
        not_checked.append('new queue consumers, because MODULES is not set')
    if listed:
        info.append(f'{len(listed)} queue consumers are configured. One that runs keeps the old code until it is restarted')
        not_checked.append('whether the consumers run and whether messages wait')


def built_files():
    code, out, why = magento('deploy:mode:show')
    mode = re.search(r'application mode:\s*(\w+)', out)
    names = ('generated code', 'static content')
    if code != 0 or not mode:
        for name in names:
            item(name, 'unknown', why if code != 0 else 'deploy:mode:show named no mode')
        return
    if mode.group(1) != 'production':
        for name in names:
            item(name, 'none', f'{clean(mode.group(1), 20)} mode: Magento creates it when it is needed')
        return
    on_demand = re.search(r'static_content_on_demand_in_production["\']\s*=>\s*(1|true)\b',
                          xml(os.path.join(ROOT, 'app/etc/env.php')), re.I)
    for name, path, command in zip(names, ('generated/metadata/global.php', 'pub/static/deployed_version.txt'),
                                   ('setup:di:compile', 'setup:static-content:deploy')):
        there = exists(path)
        if there is None:
            item(name, 'unknown', f'the runner did not say whether {path} exists')
        elif there:
            item(name, 'none', f'{path} exists')
            not_checked.append(f'whether the {name} matches the code of now')
        elif name == 'static content' and on_demand:
            item(name, 'none', 'app/etc/env.php lets Magento create it when it is needed')
        else:
            item(name, 'pending', f'production mode without {path}: {command} is needed')


def indexers():
    """Extra information, only when magerun2 is there."""
    code, out, _err = run(['bash', os.path.join(sys.argv[1], 'magerun.sh'), '--json', 'indexer:list'], LIMIT + 10)
    if code == 0:
        rows = json.loads(out)
        invalid = sorted(clean(r.get('code', ''), 60) for r in rows if r.get('status') == 'invalid')
        info.append('magerun2: ' + (f'indexers that need a reindex: {", ".join(invalid)}' if invalid
                                    else f'none of {len(rows)} indexers needs a reindex'))


status('database', 'setup:db:status', 'setup:upgrade', 'setup:upgrade')
status('configuration', 'app:config:status', 'app:config:import', 'app:config:import, which setup:upgrade includes')
consumers()
built_files()
if CLI:
    indexers()

states = [i['state'] for i in items]
result = 'pending' if 'pending' in states else 'unknown' if 'unknown' in states else 'none'
if sys.argv[2] == '--json':
    print(json.dumps({'schemaVersion': '1.0', 'checkedThrough': clean(' '.join(CLI), 300) or None, 'result': result,
                      'items': items, 'info': info, 'notChecked': not_checked}, indent=2))
else:
    print(f'Pending work, read through: {clean(" ".join(CLI), 300) or "no Magento CLI"}')
    for i in items:
        print(f'  {MARKS[i["state"]]:8}{i["name"]}: {i["detail"]}')
    for text in info:
        print(f'  info    {text}')
    if not_checked:
        print(f'Not checked: {"; ".join(not_checked)}')
    print(f'Result: {states.count("pending")} pending, {states.count("unknown")} unknown')
sys.exit({'none': 0, 'unknown': 1, 'pending': 3}[result])
PY
