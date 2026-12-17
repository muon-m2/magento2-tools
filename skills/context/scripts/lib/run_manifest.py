"""run_manifest.py: the work behind run-manifest.sh, which documents the commands and exit codes."""
import fcntl
import hashlib
import json
import os
import re
import secrets
import stat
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
ABSENT = 'absent'     # in place of a hash: the file is gone
# The only gates that Continue can confirm. All others, such as a deploy or a push, are asked every time.
CARRIES = {'fix': r'rca', 'remediate': r'batch-\d+', 'upgrade': r'plan'}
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


def open_regular(path):
    """Descriptor of a regular file. Never follows a link in the last part, never waits for a pipe."""
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise OSError('not a regular file')
    return fd


def inside(path, root):
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def digest(path, root=None):
    """sha256 of a file, ABSENT when there is none, None when it exists but cannot be hashed.

    None never means "unchanged": a directory, a nested repository, a pipe, an unreadable file, or a path that
    leads out of `root` through a link. Without `root`: the project, or the output root when the caller put that
    outside the project."""
    if not os.path.lexists(path):
        return ABSENT
    real, sha = os.path.realpath(path), hashlib.sha256()
    if root:
        roots = [os.path.realpath(root)]
    else:
        roots = [os.path.realpath(os.getcwd())]
        if not inside(os.path.abspath(os.environ['DOCS_ROOT']), os.getcwd()):
            roots.append(os.path.realpath(os.environ['DOCS_ROOT']))
    if not any(inside(real, r) for r in roots):
        return None
    try:
        if os.path.islink(path):
            sha.update(b'link\0' + os.fsencode(os.readlink(path)) + b'\0')
        with os.fdopen(open_regular(real), 'rb') as fh:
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
    state['uncommitted'] = {p.encode('utf-8', 'replace').decode(): digest(os.path.join(root, p), root) for p in paths}
    return state


def some(names):
    return ', '.join(names[:10]) + (f' and {len(names) - 10} more' if len(names) > 10 else '')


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
        both = before.keys() & after.keys()
        unsure = sorted(n for n in both if before[n] is None or after[n] is None)
        names = sorted((before.keys() ^ after.keys()) | {n for n in both if before[n] != after[n]} - set(unsure))
        if names:
            changed.append('uncommitted files: ' + some(names))
        if unsure:
            unknown.append('cannot be hashed (a directory, nested repository, link or unreadable file): ' + some(unsure))
    else:
        unknown.append(old.get('reason') or new['reason'] or 'no file list')
    return changed, unknown


# --- reading runs ---------------------------------------------------------------------------------

def load(path):
    with os.fdopen(open_regular(path), encoding='utf-8') as fh:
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
        name = f" ({phase['name']})" if phase.get('name') else ''
        lines.append(f"phase:    {phase.get('id')} {phase.get('status')}{name}")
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
        for line in describe(doc) + approvals(os.path.join(runs, f'{run_id}.json'), doc)[1]:
            print('  ' + clean(line))


def file_state(entry):
    recorded = entry.get('sha256')
    current = digest(str(entry.get('path')))
    if current == ABSENT:
        return 'missing'
    if current is None:
        return 'not compared, it cannot be hashed'
    if not recorded or recorded == ABSENT:
        return 'not compared, no hash was recorded'
    return 'unchanged' if recorded == current else 'CHANGED'


def distrust(path):
    """Why the approvals in this manifest cannot even be offered, or None. A repository can bring a made-up one."""
    try:
        if os.lstat(path).st_uid != os.getuid():
            return 'the manifest belongs to another user'
        folder = os.path.dirname(os.path.realpath(path))
        if git('-C', folder, 'rev-parse', '--show-toplevel').returncode != 0:
            while not os.path.lexists(os.path.join(folder, '.git')):
                if folder == os.path.dirname(folder):
                    return None  # no repository
                folder = os.path.dirname(folder)
            return 'git cannot tell whether the manifest came with the repository'
        tracked = git('-C', folder, 'ls-files', '--error-unmatch', '--', os.path.basename(path)).returncode
        if tracked == 0:
            return 'the manifest is tracked by git, so it may come from somebody else'
        return None if tracked == 1 else 'git cannot tell whether the manifest came with the repository'
    except (OSError, subprocess.SubprocessError):
        return 'it cannot be checked whether the manifest came with the repository'


def approval_state(skill, gate, entry, doubt):
    """(can be confirmed, why). The manifest is never the approval: the user's Continue is, approval-gate.md."""
    files = rows(entry, 'files')
    if entry.get('decision') == 'rejected':
        return False, 'it was rejected'
    if entry.get('decision') != 'approved':
        return False, '--yes counts only for the call that had it'
    if not re.fullmatch(CARRIES.get(skill, r'(?!)'), gate):
        return False, 'this gate is asked every time'
    if doubt:
        return False, doubt
    if not files:
        return False, 'the run did not record what was approved'
    for item in files:
        state = file_state(item)
        if state != 'unchanged':
            return False, f"{item.get('path')}: {state}"
    return True, f"approved {entry.get('at')}, covers " + ', '.join(f"{f.get('path')} (unchanged)" for f in files)


def approvals(path, doc):
    """(every approval can be confirmed, one line per gate). The last answer of a gate counts."""
    gates = {str(a.get('gate')): a for a in rows(doc, 'approvals')}
    doubt, fits, lines = distrust(path) if gates else None, True, []
    for gate, entry in gates.items():
        good, why = approval_state(str(doc.get('skill')), gate, entry, doubt)
        fits = fits and good
        lines.append(f"approval: {gate}: {'Continue confirms it' if good else 'ASK AGAIN'}, {why}")
    return fits, lines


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
    good, lines = approvals(path, doc)
    fits = fits and good
    out += ['  ' + line for line in lines]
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
        if entry['sha256'] in (None, ABSENT):
            warn(f"{entry['path']} cannot be hashed, so this gate will be asked again when the run is resumed")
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
    if args['outcome'] == 'completed':
        for phase in rows(doc, 'phases'):
            if phase.get('status') == 'started':
                phase['status'], phase['endedAt'], phase['reason'] = 'completed', now, 'closed by finish'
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
