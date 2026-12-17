#!/usr/bin/env bash
# magerun.sh — run one of a few read-only n98-magerun2 commands, and refuse every other command.
#
# Usage: magerun.sh [--json] <command>
#        magerun.sh --list
#
#   --json   print the rows as a JSON list instead of a table
#   --list   print the allowed commands and what each one adds, run nothing
#
# The command must be exactly one name from that list, without arguments. The options that magerun2 gets are
# fixed here. It starts with --skip-config: a project or user configuration could give an allowed name another
# meaning. No shell is involved. sys:info is not on the list because it prints the encryption key.
#
# Which magerun2 and where it runs comes from the context: `tools.magerun2` and its source. A table ends after
# 60 lines.
#
# Inputs (env vars): CONTEXT_FILE (default: .claude/.cache/context.json)
#                    M2_CHECK_TIMEOUT  seconds (default: 60)
# Exits: 0 ok; 1 magerun2 failed, gave no JSON or took too long; 2 the command is not allowed, usage or
#        environment error; 3 the context has no magerun2, so go on without it.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found"

python3 -I -B - "${SCRIPT_DIR}/lib" "${CONTEXT_FILE:-.claude/.cache/context.json}" "$@" <<'PY'
import json
import re
import sys

sys.path.insert(0, sys.argv[1])
from limited import clean, run, seconds  # noqa: E402

ALLOWED = {
    'sys:check': 'environment faults that bin/magento does not check: folders, PHP extensions, MySQL, base URLs',
    'sys:cron:list': 'the cron jobs that Magento knows, with their schedule',
    'sys:cron:history': 'the last cron runs with their result, without a database query',
    'indexer:list': 'the indexers with state and time of the last update',
}
BINARY = re.compile(r'(/?([\w.-]+/)*)?(n98-)?magerun2(\.phar)?')


def stop(message, code):
    print(f'FAIL: magerun: {message}', file=sys.stderr)
    sys.exit(code)


context_file, args = sys.argv[2], sys.argv[3:]
if args == ['--list']:
    for name, use in ALLOWED.items():
        print(f'{name:18} {use}')
    sys.exit(0)
as_json = args[:1] == ['--json']
args = args[as_json:]
if len(args) != 1 or args[0] not in ALLOWED:
    stop(f'refused: "{clean(" ".join(args), 80)}". Allowed, without arguments: {", ".join(ALLOWED)}', 2)

try:
    with open(context_file, encoding='utf-8') as fh:
        context = json.load(fh)
    binary = context['tools'].get('magerun2')
    source = context['resolution_source'].get('tools.magerun2') or ''
except (OSError, ValueError, KeyError, TypeError, AttributeError):
    stop(f'no usable context at {clean(context_file)}. Run the context skill first', 2)
if not binary:
    print('SKIP: magerun: magerun2 is not installed, or the context is older than its installation', file=sys.stderr)
    sys.exit(3)
if not isinstance(binary, str) or not BINARY.fullmatch(binary):
    stop(f'the context names something else than magerun2: {clean(binary, 80)}', 2)

options = ['--no-interaction', '--no-ansi', '--skip-config', '--skip-root-check']
if source.startswith('runner:'):
    prefix = (context.get('runner') or '').split()   # its working directory is the Magento root
else:
    prefix = []
    options.append('--root-dir=' + str(context.get('magento_root') or '.'))
argv = prefix + [binary, args[0]] + options + (['--format=json'] if as_json else [])
limit = seconds()
code, out, err = run(argv, limit)
if code is None:
    stop(f'{args[0]} did not finish within {limit} seconds', 1)
if code != 0:
    reason = next((line for line in (err + '\n' + out).splitlines() if line.strip()), 'no message')
    stop(f'{args[0]} ended with exit code {code}: {clean(reason)}', 1)
if as_json:
    # A warning of magerun2 may stand before the document. Its rows are an object with the keys 0, 1, 2 …
    start = re.search(r'^[\[{]', out, re.M)
    try:
        rows = json.loads(out[start.start():]) if start else None
    except ValueError:
        rows = None
    rows = list(rows.values()) if isinstance(rows, dict) else rows
    if not isinstance(rows, list) or not all(isinstance(row, dict) for row in rows):
        stop(f'{args[0]} printed no JSON rows', 1)
    print(json.dumps(rows, ensure_ascii=True))
    sys.exit(0)
lines = [clean(line.rstrip(), 300) if line.strip() else '' for line in out.splitlines()]
print('\n'.join(lines[:60]))
if len(lines) > 60:
    print(f'… {len(lines) - 60} more lines')
PY
