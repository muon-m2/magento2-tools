"""run_manifest.py: the work behind run-manifest.sh, which documents the commands and exit codes."""
import fcntl
import hashlib
import json
import os
import re
import secrets
import subprocess
import sys
import unicodedata
from datetime import datetime, timezone

SCHEMA_VERSION = '1.1'
COMMANDS = {
    # command: (positional names, allowed options)
    'start': (['skill'], {'with', 'target', 'mode', 'parent'}),
    'phase': (['run', 'id', 'status'], {'name', 'reason', 'next'}),
    'state': (['run'], {'done', 'next'}),
    'approval': (['run', 'gate', 'decision'], {'file', 'next'}),
    'subagent': (['run', 'type'], {'model', 'purpose'}),
    'artifact': (['run', 'path'], {'kind'}),
    'skip': (['run', 'check'], {'reason'}),
    'finish': (['run', 'outcome'], {'reason'}),
    'show': (['run'], set()),
    'open': ([], {'target'}),
    'resume': (['run'], set()),
}
CHOICES = {
    'status': ('started', 'completed', 'skipped', 'failed'),
    'decision': ('approved', 'rejected', 'auto'),
    'outcome': ('completed', 'partial', 'failed', 'aborted'),
    'mode': ('inline', 'agents'),
}
RUN_ID = re.compile(r'\d{8}T\d{6}Z-[a-z0-9-]+-[0-9a-f]{6}')
FORMAT = '%Y-%m-%dT%H:%M:%SZ'
MAX_TEXT = 300        # characters of a free text: a manifest holds facts, not content
MAX_FILES = 200       # uncommitted files whose content is recorded
GIT_SECONDS = 10
BUSY_SECONDS = 900    # a run written to this recently may still be working elsewhere


def warn(message):
    print(f'WARN: run-manifest: {clean(message)}', file=sys.stderr)


def stop(code, message):
    print(f'FAIL: run-manifest: {clean(message)}', file=sys.stderr)
    sys.exit(code)


def clean(value):
    """One printable line: no control, format (bidi) or line separator characters."""
    return ''.join(' ' if unicodedata.category(c) in ('Cc', 'Cf', 'Cs', 'Zl', 'Zp') else c for c in str(value))


def text(value):
    if value is None:
        return None
    value = clean(value).strip()
    return value if len(value) <= MAX_TEXT else value[:MAX_TEXT - 1] + '…'


def split(value):
    return [part.strip() for part in (value or '').split(',') if part.strip()]


def parse(argv):
    command, rest = argv[0], argv[1:]
    if command not in COMMANDS:
        stop(2, f'unknown command: {command}')
    names, allowed = COMMANDS[command]
    values, options = [], {'file': []}
    for arg in rest:
        if arg.startswith('--'):
            key, sep, value = arg[2:].partition('=')
            if key not in allowed or not sep:
                stop(2, f'{command}: unexpected option {arg}')
            if key == 'file':
                options['file'].append(value)
            else:
                options[key] = value
        else:
            values.append(arg)
    if command == 'open' and len(values) == 1:
        names = ['skill']
    if len(values) != len(names):
        stop(2, f'{command} needs: {" ".join(names) or "at most one skill"}')
    args = dict(zip(names, values))
    for key, choices in CHOICES.items():
        value = args.get(key, options.get(key))
        if value is not None and value not in choices:
            stop(2, f'{key} must be one of {", ".join(choices)}, got {value!r}')
    for key in ('run', 'parent'):
        value = args.get(key, options.get(key))
        if value is not None and not RUN_ID.fullmatch(value):
            stop(2, f'not a run id: {value!r}')
    return command, args, options


def write(path, doc):
    tmp = f'{path}.tmp.{secrets.token_hex(6)}'
    try:
        with open(tmp, 'x', encoding='utf-8') as fh:
            json.dump(doc, fh, indent=2, ensure_ascii=False)
            fh.write('\n')
        os.replace(tmp, path)
    except (OSError, ValueError) as exc:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        stop(1, f'cannot write {path}: {exc}')


def seconds(start, end):
    return int((datetime.strptime(end, FORMAT) - datetime.strptime(start, FORMAT)).total_seconds())


def digest(path):
    """sha256 of a regular file, or None when there is none or it cannot be read."""
    if not os.path.isfile(path):
        return None
    sha = hashlib.sha256()
    try:
        with open(path, 'rb') as fh:
            for block in iter(lambda: fh.read(1 << 20), b''):
                sha.update(block)
    except OSError:
        return None
    return sha.hexdigest()


# --- the state of the code ------------------------------------------------------------------------

def git(*args):
    env = dict(os.environ, GIT_OPTIONAL_LOCKS='0', LC_ALL='C')
    return subprocess.run(['git', '-c', 'core.fsmonitor=false', *args], env=env, timeout=GIT_SECONDS,
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)


def code_state():
    """Branch, commit and the hash of each uncommitted file. `reason` says why a part is missing.

    The plugin's own output and cache are left out: they change while a run works."""
    state = {'branch': None, 'commit': None, 'uncommitted': None, 'reason': None}
    try:
        top = git('rev-parse', '--show-toplevel')
        if top.returncode != 0:
            state['reason'] = 'not a git repository'
            return state
        root = os.fsdecode(top.stdout).rstrip('\n')
        state['branch'] = os.fsdecode(git('symbolic-ref', '-q', '--short', 'HEAD').stdout).strip() or None
        state['commit'] = os.fsdecode(git('rev-parse', '-q', '--verify', 'HEAD').stdout).strip() or None
        pathspec = ['.', ':(exclude,literal).claude/.cache']
        docs = os.path.realpath(os.environ['DOCS_ROOT'])
        if docs.startswith(os.path.realpath(os.getcwd()) + os.sep):
            pathspec.append(':(exclude,literal)' + os.path.relpath(docs))
        status = git('status', '--porcelain', '-z', '-uall', '--', *pathspec)
        if status.returncode != 0:
            state['reason'] = 'git status failed'
            return state
    except subprocess.TimeoutExpired:
        state['reason'] = f'git took more than {GIT_SECONDS} seconds'
        return state
    except OSError:
        state['reason'] = 'git is not available'
        return state
    paths, entries = [], iter(status.stdout.split(b'\0'))
    for entry in entries:
        if not entry:
            continue
        paths.append(os.fsdecode(entry[3:]))
        if entry[:1] in b'RC' or entry[1:2] in b'RC':
            next(entries, None)  # the old name of a rename
    if len(paths) > MAX_FILES:
        state['reason'] = f'more than {MAX_FILES} uncommitted files'
        return state
    # A file name that is not valid UTF-8 cannot be stored as it is.
    state['uncommitted'] = {p.encode('utf-8', 'replace').decode(): digest(os.path.join(root, p)) for p in paths}
    return state


def code_changes(old, new):
    """(what changed, what could not be compared), both as lists of text."""
    if not isinstance(old, dict):
        return [], ['the run recorded no git state']
    changed, unknown = [], []
    for key in ('branch', 'commit'):
        if old.get(key) != new[key]:
            changed.append(f'{key} {str(old.get(key) or "none")[:60]} -> {str(new[key] or "none")[:60]}')
    before, after = old.get('uncommitted'), new['uncommitted']
    if isinstance(before, dict) and isinstance(after, dict):
        names = sorted(n for n in before.keys() | after.keys()
                       if n not in before or n not in after or before[n] != after[n])
        if names:
            more = f' and {len(names) - 10} more' if len(names) > 10 else ''
            changed.append('uncommitted files: ' + ', '.join(names[:10]) + more)
    else:
        unknown.append(old.get('reason') or new['reason'] or 'no file list')
    return changed, unknown


# --- reading runs ---------------------------------------------------------------------------------

def load(path):
    with open(path, encoding='utf-8') as fh:
        doc = json.load(fh)
    if not isinstance(doc, dict):
        raise ValueError('not a JSON object')
    return doc


def rows(doc, key):
    """The entries of a list field; a file written by another version may lack it."""
    value = doc.get(key)
    return [r for r in value if isinstance(r, dict)] if isinstance(value, list) else []


def age(stamp):
    try:
        passed = max(0, seconds(stamp, now))
    except (TypeError, ValueError):
        return 'at an unknown time', None
    for size, unit in ((86400, 'd'), (3600, 'h'), (60, 'min')):
        if passed >= size:
            return f'{passed // size} {unit} ago', passed
    return 'just now', passed


def describe(doc):
    state = doc.get('state') if isinstance(doc.get('state'), dict) else {}
    phase = next((p for p in rows(doc, 'phases') if p.get('id') == state.get('phase')), None)
    finished = [str(r.get('id')) for r in rows(state, 'finished')]
    written, passed = age(doc.get('updatedAt'))
    lines = [f"target:   {doc.get('target') or 'not recorded'}",
             f"started:  {age(doc.get('startedAt'))[0]}, last entry {written}"
             + (' (it may still be working in another session)' if passed is not None and passed < BUSY_SECONDS else '')]
    if doc.get('parentRunId'):
        lines.append(f"part of:  {doc['parentRunId']}")
    if phase:
        lines.append(f"phase:    {phase.get('id')} {phase.get('status')}" + (f" ({phase['name']})" if phase.get('name') else ''))
    else:
        lines.append('phase:    not recorded')
    if finished:
        lines.append(f"finished: {len(finished)}: " + ('… ' if len(finished) > 20 else '') + ', '.join(finished[-20:]))
    lines.append(f"next:     {state.get('next') or 'not recorded'}")
    return lines


def list_open(skill, targets):
    found = []
    for name in (os.listdir(runs) if os.path.isdir(runs) else []):
        run_id, ext = os.path.splitext(name)
        if ext != '.json' or not RUN_ID.fullmatch(run_id):
            continue
        try:
            doc = load(os.path.join(runs, name))
        except (OSError, ValueError) as exc:
            warn(f'cannot read {os.path.join(runs, name)}: {exc}')
            continue
        if doc.get('outcome') != 'running' or (skill and doc.get('skill') != skill):
            continue
        if targets and not set(targets) & {str(doc.get('target')), *split(str(doc.get('target')))}:
            continue
        # A run started by another one ended with it, also when nobody closed its manifest.
        parent = doc.get('parentRunId')
        if isinstance(parent, str) and RUN_ID.fullmatch(parent):
            try:
                if load(os.path.join(runs, f'{parent}.json')).get('outcome') != 'running':
                    continue
            except (OSError, ValueError):
                pass
        found.append((str(doc.get('startedAt')), run_id, doc))
    for _, run_id, doc in sorted(found, key=lambda item: item[:2], reverse=True):
        print(run_id)
        for line in describe(doc):
            print('  ' + clean(line))


def file_state(entry):
    recorded = entry.get('sha256')
    current = digest(str(entry.get('path')))
    if current is None:
        return 'missing'
    if not recorded:
        return 'not compared, no hash was recorded'
    return 'unchanged' if recorded == current else 'CHANGED'


def approval_state(entry):
    """(holds, why). Only an approval whose content is provably the same still holds."""
    files = rows(entry, 'files')
    if entry.get('decision') == 'rejected':
        return False, 'it was rejected'
    if entry.get('decision') != 'approved':
        return False, '--yes counts only for the call that had it'
    if not files:
        return False, 'the run did not record what was approved'
    for item in files:
        state = file_state(item)
        if state != 'unchanged':
            return False, f"{item.get('path')}: {state}"
    return True, 'unchanged: ' + ', '.join(str(f.get('path')) for f in files)


def resume(doc):
    """Print where the run stopped and what no longer fits. Returns True when everything fits."""
    fits, out = True, [args['run']] + ['  ' + line for line in describe(doc)]
    if doc.get('pluginVersion') != os.environ['M2_PLUGIN_VERSION']:
        fits = False
        out.append(f"  plugin:   {doc.get('pluginVersion')} -> {os.environ['M2_PLUGIN_VERSION']}, the steps may differ")
    for entry in rows(doc, 'artifacts'):
        state = file_state(entry)
        fits = fits and state == 'unchanged'
        out.append(f"  file:     {entry.get('path')}: {state}")
    for gate, entry in {str(a.get('gate')): a for a in rows(doc, 'approvals')}.items():
        holds, why = approval_state(entry)
        fits = fits and holds
        out.append(f"  approval: {gate}: {'holds' if holds else 'ASK AGAIN'}, {why}")
    changed, unknown = code_changes(doc.get('code'), code_state())
    fits = fits and not changed and not unknown
    out += [f'  code:     CHANGED since the last entry: {c}' for c in changed]
    out += [f'  code:     not compared: {u}' for u in unknown]
    if not changed and not unknown:
        out.append('  code:     unchanged since the last entry')
    print('\n'.join(clean(line) for line in out))
    return fits


# --- commands -------------------------------------------------------------------------------------

command, args, options = parse(sys.argv[1:])
runs = os.path.join(os.environ['DOCS_ROOT'], 'runs')
moment = datetime.now(timezone.utc)
now = moment.strftime(FORMAT)

if command == 'open':
    list_open(args.get('skill'), split(options.get('target')))
    sys.exit(0)

if command == 'start':
    run_id = f"{moment.strftime('%Y%m%dT%H%M%SZ')}-{args['skill']}-{secrets.token_hex(3)}"
    try:
        os.makedirs(runs, exist_ok=True)
    except OSError as exc:
        stop(1, f'cannot create {runs}: {exc}')
    write(os.path.join(runs, f'{run_id}.json'), {
        'schemaVersion': SCHEMA_VERSION,
        'runId': run_id,
        'parentRunId': options.get('parent'),
        'skill': args['skill'],
        'skillVersions': json.loads(os.environ['M2_SKILL_VERSIONS']),
        'pluginVersion': os.environ['M2_PLUGIN_VERSION'],
        'target': text(options.get('target')),
        'executionMode': options.get('mode', 'inline'),
        'startedAt': now,
        'updatedAt': now,
        'endedAt': None,
        'durationSeconds': None,
        'outcome': 'running',
        'outcomeReason': None,
        'state': {'phase': None, 'finished': [], 'next': None},
        'code': code_state(),
        'phases': [],
        'approvals': [],
        'subagents': [],
        'artifacts': [],
        'skipped': [],
        'resumes': [],
    })
    print(run_id)
    sys.exit(0)

path = os.path.join(runs, f"{args['run']}.json")
if not os.path.isfile(path):
    stop(1, f'no manifest at {path}')

# Only these change what `resume` compares with. Taken before the lock: git can be slow.
snapshot = code_state() if command in ('phase', 'state', 'approval') else None

# The lock is a separate file: os.replace swaps the manifest's inode, so a lock held on the
# manifest itself would not exclude a writer that opened it after the swap.
# O_NOFOLLOW and no truncation: a symlink planted at .lock must not reach another file.
if command != 'show':
    try:
        lock = os.open(os.path.join(runs, '.lock'), os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    except OSError as exc:
        stop(1, f'cannot lock {runs}: {exc}')
    fcntl.flock(lock, fcntl.LOCK_EX)
try:
    doc = load(path)
except (OSError, ValueError) as exc:
    stop(1, f'cannot read {path}: {exc}')

if command == 'show':
    print(json.dumps(doc, indent=2, ensure_ascii=False))
    sys.exit(0)
if doc.get('outcome') != 'running':
    stop(1, f"{args['run']} already finished as {doc.get('outcome')}")

# A 1.0 manifest lacks these.
for key in ('phases', 'approvals', 'subagents', 'artifacts', 'skipped', 'resumes'):
    doc.setdefault(key, [])
state = doc.setdefault('state', {'phase': None, 'finished': [], 'next': None})
doc['schemaVersion'] = SCHEMA_VERSION
reason = text(options.get('reason'))
exit_code = 0

if command == 'phase':
    status = args['status']
    if status in ('skipped', 'failed') and not reason:
        stop(2, f'a {status} phase needs --reason')
    phase = next((p for p in doc['phases'] if p['id'] == args['id']), None)
    if phase is None:
        phase = {'id': args['id'], 'name': None, 'status': None, 'startedAt': None,
                 'endedAt': None, 'reason': None}
        doc['phases'].append(phase)
    phase['status'], phase['reason'] = status, reason
    phase['name'] = text(options.get('name', phase['name']))
    if status == 'started':
        phase['startedAt'], phase['endedAt'] = now, None
    else:
        phase['endedAt'] = now
    if status != 'skipped':
        state['phase'] = args['id']
elif command == 'state':
    done = split(options.get('done'))
    if not done and options.get('next') is None:
        stop(2, 'state needs --done or --next')
    known = {entry['id'] for entry in state['finished']}
    for item in map(text, done):
        if item not in known:
            known.add(item)
            state['finished'].append({'id': item, 'at': now})
elif command == 'approval':
    files = [{'path': p, 'sha256': digest(p)} for p in options['file']]
    for entry in files:
        if entry['sha256'] is None:
            warn(f"{entry['path']} cannot be read, so this approval will not hold when the run is resumed")
    doc['approvals'].append({'gate': args['gate'], 'decision': args['decision'], 'at': now, 'files': files})
elif command == 'subagent':
    doc['subagents'].append({'type': args['type'], 'model': options.get('model'),
                             'purpose': text(options.get('purpose')), 'at': now})
elif command == 'artifact':
    entry = next((a for a in doc['artifacts'] if a['path'] == args['path']), None)
    if entry is None:
        entry = {'path': args['path'], 'kind': None}
        doc['artifacts'].append(entry)
    entry['kind'] = options.get('kind', entry['kind'])
    entry['sha256'] = digest(args['path'])
elif command == 'skip':
    if not reason:
        stop(2, 'skip needs --reason')
    doc['skipped'].append({'check': args['check'], 'reason': reason})
elif command == 'finish':
    if args['outcome'] != 'completed' and not reason:
        stop(2, f"outcome {args['outcome']} needs --reason")
    doc['outcome'], doc['outcomeReason'] = args['outcome'], reason
    doc['endedAt'], doc['durationSeconds'] = now, seconds(doc['startedAt'], now)
elif command == 'resume':
    fits = resume(doc)
    doc['resumes'].append({'at': now, 'unchanged': fits})
    exit_code = 0 if fits else 3

if options.get('next') is not None:
    state['next'] = text(options['next']) or None
if snapshot is not None:
    doc['code'] = snapshot
doc['updatedAt'] = now
write(path, doc)
sys.exit(exit_code)
