#!/usr/bin/env bash
# run-manifest.sh — create and append to a run manifest: the JSON record of what one skill run did.
# Field reference: context/references/run-manifest.md.
#
# Usage:
#   run-manifest.sh start <skill> [--with=<skill,…>] [--target=<text>] [--mode=inline|agents] [--parent=<run id>]
#                                                     creates the manifest, prints the run id
#   run-manifest.sh phase <run id> <phase id> <started|completed|skipped|failed> [--name=<text>] [--reason=<text>]
#   run-manifest.sh approval <run id> <gate> <approved|rejected|auto>
#   run-manifest.sh subagent <run id> <type> [--model=<model>] [--purpose=<text>]
#   run-manifest.sh artifact <run id> <path> [--kind=<kind>]
#   run-manifest.sh skip <run id> <check> --reason=<text>
#   run-manifest.sh finish <run id> <completed|partial|failed|aborted> [--reason=<text>]
#   run-manifest.sh show <run id>                     prints the manifest
#
# Inputs (env vars):
#   DOCS_ROOT   default: .docs. Manifests are written to {DOCS_ROOT}/runs/{run id}.json.
#
# Every write is locked and atomic, so parallel subagents can append to one manifest.
# A skipped or failed phase needs --reason. A finished manifest rejects further writes.
#
# Exits: 0 ok; 1 the manifest is missing, unreadable or already finished; 2 usage error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"
[ "$#" -gt 0 ] || m2_usage_error "name a command, see --help"

PLUGIN_VERSION=""
VERSIONS="[]"
if [ "$1" = start ]; then
    PLUGIN_VERSION="$(m2_plugin_version)" || exit 1
    WITH=""
    for arg in "$@"; do case "$arg" in --with=*) WITH="${arg#--with=}" ;; esac; done
    case "${2:-}" in ''|--*) m2_usage_error "start needs a skill name" ;; esac
    IFS=',' read -r -a SKILLS <<<"$2${WITH:+,${WITH}}"
    VERSIONS="$(bash "${SCRIPT_DIR}/skill-version.sh" --json "${SKILLS[@]}")" || exit 1
fi

M2_PLUGIN_VERSION="$PLUGIN_VERSION" M2_SKILL_VERSIONS="$VERSIONS" DOCS_ROOT="${DOCS_ROOT:-.docs}" \
python3 -I - "$@" <<'PY'
import fcntl
import json
import os
import re
import secrets
import sys
from datetime import datetime, timezone

COMMANDS = {
    # command: (positional names, allowed options)
    'start': (['skill'], {'with', 'target', 'mode', 'parent'}),
    'phase': (['run', 'id', 'status'], {'name', 'reason'}),
    'approval': (['run', 'gate', 'decision'], set()),
    'subagent': (['run', 'type'], {'model', 'purpose'}),
    'artifact': (['run', 'path'], {'kind'}),
    'skip': (['run', 'check'], {'reason'}),
    'finish': (['run', 'outcome'], {'reason'}),
    'show': (['run'], set()),
}
CHOICES = {
    'status': ('started', 'completed', 'skipped', 'failed'),
    'decision': ('approved', 'rejected', 'auto'),
    'outcome': ('completed', 'partial', 'failed', 'aborted'),
    'mode': ('inline', 'agents'),
}
RUN_ID = re.compile(r'^\d{8}T\d{6}Z-[a-z0-9-]+-[0-9a-f]{6}$')
FORMAT = '%Y-%m-%dT%H:%M:%SZ'


def stop(code, message):
    print(f'FAIL: run-manifest: {message}', file=sys.stderr)
    sys.exit(code)


def parse(argv):
    command, rest = argv[0], argv[1:]
    if command not in COMMANDS:
        stop(2, f'unknown command: {command}')
    names, allowed = COMMANDS[command]
    values, options = [], {}
    for arg in rest:
        if arg.startswith('--'):
            key, sep, value = arg[2:].partition('=')
            if key not in allowed or not sep:
                stop(2, f'{command}: unexpected option {arg}')
            options[key] = value
        else:
            values.append(arg)
    if len(values) != len(names):
        stop(2, f'{command} needs: {" ".join(names)}')
    args = dict(zip(names, values))
    for key, choices in CHOICES.items():
        value = args.get(key, options.get(key))
        if value is not None and value not in choices:
            stop(2, f'{key} must be one of {", ".join(choices)}, got {value!r}')
    for key in ('run', 'parent'):
        value = args.get(key, options.get(key))
        if value is not None and not RUN_ID.match(value):
            stop(2, f'not a run id: {value!r}')
    return command, args, options


def write(path, doc):
    tmp = f'{path}.tmp.{secrets.token_hex(6)}'
    with open(tmp, 'x', encoding='utf-8') as fh:
        json.dump(doc, fh, indent=2, ensure_ascii=False)
        fh.write('\n')
    os.replace(tmp, path)


def seconds(start, end):
    return int((datetime.strptime(end, FORMAT) - datetime.strptime(start, FORMAT)).total_seconds())


command, args, options = parse(sys.argv[1:])
runs = os.path.join(os.environ['DOCS_ROOT'], 'runs')
moment = datetime.now(timezone.utc)
now = moment.strftime(FORMAT)

if command == 'start':
    run_id = f"{moment.strftime('%Y%m%dT%H%M%SZ')}-{args['skill']}-{secrets.token_hex(3)}"
    os.makedirs(runs, exist_ok=True)
    write(os.path.join(runs, f'{run_id}.json'), {
        'schemaVersion': '1.0',
        'runId': run_id,
        'parentRunId': options.get('parent'),
        'skill': args['skill'],
        'skillVersions': json.loads(os.environ['M2_SKILL_VERSIONS']),
        'pluginVersion': os.environ['M2_PLUGIN_VERSION'],
        'target': options.get('target'),
        'executionMode': options.get('mode', 'inline'),
        'startedAt': now,
        'endedAt': None,
        'durationSeconds': None,
        'outcome': 'running',
        'outcomeReason': None,
        'phases': [],
        'approvals': [],
        'subagents': [],
        'artifacts': [],
        'skipped': [],
    })
    print(run_id)
    sys.exit(0)

path = os.path.join(runs, f"{args['run']}.json")
if not os.path.isfile(path):
    stop(1, f'no manifest at {path}')

# The lock is a separate file: os.replace swaps the manifest's inode, so a lock held on the
# manifest itself would not exclude a writer that opened it after the swap.
# O_NOFOLLOW and no truncation: a symlink planted at .lock must not reach another file.
try:
    lock = os.open(os.path.join(runs, '.lock'), os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
except OSError as exc:
    stop(1, f'cannot lock {runs}: {exc}')
fcntl.flock(lock, fcntl.LOCK_EX)
try:
    with open(path, encoding='utf-8') as fh:
        doc = json.load(fh)
except (OSError, ValueError) as exc:
    stop(1, f'cannot read {path}: {exc}')

if command == 'show':
    print(json.dumps(doc, indent=2, ensure_ascii=False))
    sys.exit(0)
if doc['outcome'] != 'running':
    stop(1, f"{args['run']} already finished as {doc['outcome']}")

if command == 'phase':
    status, reason = args['status'], options.get('reason')
    if status in ('skipped', 'failed') and not reason:
        stop(2, f'a {status} phase needs --reason')
    phase = next((p for p in doc['phases'] if p['id'] == args['id']), None)
    if phase is None:
        phase = {'id': args['id'], 'name': None, 'status': None, 'startedAt': None,
                 'endedAt': None, 'reason': None}
        doc['phases'].append(phase)
    phase['status'], phase['reason'] = status, reason
    phase['name'] = options.get('name', phase['name'])
    if status == 'started':
        phase['startedAt'], phase['endedAt'] = now, None
    else:
        phase['endedAt'] = now
elif command == 'approval':
    doc['approvals'].append({'gate': args['gate'], 'decision': args['decision'], 'at': now})
elif command == 'subagent':
    doc['subagents'].append({'type': args['type'], 'model': options.get('model'),
                             'purpose': options.get('purpose'), 'at': now})
elif command == 'artifact':
    entry = {'path': args['path'], 'kind': options.get('kind')}
    if entry not in doc['artifacts']:
        doc['artifacts'].append(entry)
elif command == 'skip':
    if not options.get('reason'):
        stop(2, 'skip needs --reason')
    doc['skipped'].append({'check': args['check'], 'reason': options['reason']})
elif command == 'finish':
    if args['outcome'] != 'completed' and not options.get('reason'):
        stop(2, f"outcome {args['outcome']} needs --reason")
    doc['outcome'], doc['outcomeReason'] = args['outcome'], options.get('reason')
    doc['endedAt'], doc['durationSeconds'] = now, seconds(doc['startedAt'], now)
write(path, doc)
PY
