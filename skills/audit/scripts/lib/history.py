"""history.py — the findings history: one JSON line per audit. Started by findings-history.sh.

A line holds facts about the run (which dimensions, score, counts, report path), never finding texts.
"""
import fcntl
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import closure  # noqa: E402
from closure import clean  # noqa: E402

SEVERITIES = ('critical', 'high', 'medium', 'low', 'info')


def log(level, message):
    print(f'{level}: findings-history: {message}', file=sys.stderr)


def history_file(root):
    return os.path.join(root, 'findings', 'history.jsonl')


def read_lines(root):
    """All readable entries, oldest first. A broken line is counted and named, never fatal."""
    entries, broken = [], 0
    try:
        with open(history_file(root), encoding='utf-8', errors='replace') as fh:
            for line in fh:
                if not line.strip():
                    continue
                try:
                    entry = json.loads(line)
                except ValueError:
                    entry = None
                if isinstance(entry, dict) and entry.get('module'):
                    entries.append(entry)
                else:
                    broken += 1
    except FileNotFoundError:
        pass
    if broken:
        log('WARN', f'{broken} unreadable line(s) in {history_file(root)} left out')
    return entries


def age(doc, path):
    """Sort key: the time of the run, then the number that a second run of the day gets in its name."""
    number = re.search(r'-\d{4}-\d{2}-\d{2}-(\d+)\.json$', path)
    return str(doc.get('runAt') or ''), int(number.group(1)) if number else 1


def last(root, module, scope, current=None):
    """(path, document) of the newest audit of this target before `current`, or None."""
    folders = {os.path.join(root, 'audits')}
    limit = None
    if current:
        folders.add(os.path.dirname(current) or '.')
        limit = age(closure.load(current), current)
    paths = [p for folder in folders for p in glob.glob(os.path.join(glob.escape(folder), '*.json'))]
    paths += [os.path.join(root, str(e.get('report') or '')) for e in read_lines(root)]
    best, seen = None, {os.path.realpath(current)} if current else set()
    for path in paths:
        real = os.path.realpath(path)
        if real in seen or not os.path.isfile(real) or os.path.getsize(real) == 0:
            continue
        seen.add(real)
        try:
            doc = closure.load(path)
        except closure.Unsupported:
            continue
        if doc.get('outputKind') != 'audit' or closure.target_of(doc) != (module, scope):
            continue
        key = age(doc, path)
        if (limit is None or key < limit) and (best is None or key > best[0]):
            best = (key, path, doc)
    return best and best[1:]


def entry_for(root, path, doc):
    module, scope = closure.target_of(doc)
    ran = closure.dimensions_run(doc)
    counts = (doc.get('summary') or {}).get('bySeverity') or {}
    inside = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    entry = {
        'schemaVersion': '1.0',
        'runAt': doc.get('runAt'),
        'runId': doc.get('runId'),
        'module': module,
        'scope': scope,
        'dimensions': None if ran is None else sorted(ran),
        'failedDimensions': sorted({e.get('dimension') or e.get('scanner') or '?'
                                    for e in closure.errors_of(doc) if closure.is_failure(e)}),
        'score': doc.get('audit_score'),
        'verdict': doc.get('audit_verdict'),
        'bySeverity': {s: counts.get(s, 0) for s in SEVERITIES},
        'report': os.path.abspath(path) if inside.startswith('..') else inside,
        'new': None, 'closed': None, 'unverified': None, 'notComparable': 'first recorded audit',
    }
    previous = last(root, module, scope, path)
    if previous:
        result = closure.compare(previous[1], doc, closure.waived_from_env())
        comparison, buckets = result['comparison'], result['closure']
        if comparison['same_dimensions']:
            entry.update(new=len(buckets['regressed']), closed=len(buckets['closed']),
                         unverified=len(buckets['skipped']) + len(buckets['not_comparable']), notComparable=None)
        else:
            entry['notComparable'] = '; '.join(closure.describe(
                dict(comparison, failed_in_baseline=[], failed_now=[])))
    return entry


def add(root, path):
    doc = closure.load(path)
    if doc.get('outputKind') != 'audit' or not closure.target_of(doc)[0]:
        raise closure.Unsupported(f'{path} is not an audit report')
    target = history_file(root)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    # O_NOFOLLOW: a symlink planted under either name must not reach another file.
    lock = os.open(f'{target}.lock', os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        entry = entry_for(root, path, doc)
        if any((e.get('report'), e.get('runAt')) == (entry['report'], entry['runAt']) for e in read_lines(root)):
            log('INFO', f'{entry["report"]} is already in the history')
            return
        out = os.open(target, os.O_RDWR | os.O_CREAT | os.O_APPEND | os.O_NOFOLLOW, 0o644)
        try:
            size = os.fstat(out).st_size
            # A line that an interrupted writer cut off must not swallow this one.
            torn = size > 0 and os.pread(out, 1, size - 1) != b'\n'
            line = ('\n' if torn else '') + json.dumps(entry, ensure_ascii=False) + '\n'
            data = line.encode('utf-8', 'replace')
            if os.write(out, data) != len(data):
                raise OSError('the line was not written completely')
        finally:
            os.close(out)
    finally:
        os.close(lock)
    log('INFO', f'added {entry["report"]} to {target}')


def trend(root, module, scope, limit):
    """Markdown for the audit report."""
    entries = [e for e in read_lines(root) if (e.get('module'), e.get('scope') or 'module') == (module, scope)]
    shown = entries[-limit:]
    if not shown:
        print(f'No audit of {clean(module)} in the history yet.')
        return

    def cell(value):
        return '-' if value is None else clean(value, 40).replace('|', '/')

    print(f'Last {len(shown)} of {len(entries)} recorded audits of {clean(module)}, newest last:\n')
    print('| Run (UTC) | Verdict | Score | ' + ' | '.join(s.capitalize() for s in SEVERITIES) + ' | New | Closed |')
    print('|---|---' + '|---:' * (len(SEVERITIES) + 3) + '|')
    notes = []
    for e in shown:
        when = cell(str(e.get('runAt') or '?')[:16].replace('T', ' '))
        counts = e.get('bySeverity') if isinstance(e.get('bySeverity'), dict) else {}
        row = [when, e.get('verdict'), e.get('score'), *(counts.get(s) for s in SEVERITIES),
               e.get('new'), e.get('closed')]
        print('| ' + ' | '.join(cell(v) for v in row) + ' |')
        if e.get('notComparable'):
            notes.append(f'{when}: new and closed not counted: {clean(e["notComparable"], 300)}.')
        if e.get('unverified'):
            notes.append(f'{when}: {cell(e["unverified"])} finding(s) neither new nor closed: a scanner failed in one '
                         'of the two runs.')
        if isinstance(e.get('failedDimensions'), list) and e['failedDimensions']:
            names = ', '.join(clean(d, 40) for d in e['failedDimensions'])
            notes.append(f'{when}: incomplete, failed: {names}.')
    if notes:
        print('\n' + '\n'.join(f'- {n}' for n in notes))


def main(argv):
    command, root, path, module, scope, limit = argv
    try:
        if command == 'add':
            add(root, path)
        elif command == 'trend':
            trend(root, module, scope, int(limit))
        else:
            found = last(root, module, scope, path or None)
            if not found:
                log('INFO', f'no earlier audit of {clean(module)} ({clean(scope)}) in {root}')
                return 3
            print(found[0])
            ran = closure.dimensions_run(found[1])
            log('INFO', 'its dimensions: ' + ('not recorded' if ran is None else clean(' '.join(sorted(ran)))))
    except (closure.Unsupported, OSError) as exc:
        log('FAIL', clean(exc, 400))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
