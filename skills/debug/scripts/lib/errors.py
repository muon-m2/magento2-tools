"""errors.py — groups the errors in var/log and var/report. Started by errors.sh."""
import functools
import json
import os
import re
import sys
import time
from datetime import datetime, timedelta, timezone

sys.path.insert(0, sys.argv[1])
import magento_logs as logs  # noqa: E402
import wiring  # noqa: E402
from magento_logs import clean, normalise  # noqa: E402

MAX_GROUPS = 5000
MAX_REPORTS = 5000
MAX_FILES = 2000
MAX_SECONDS = 90
KEEP_FRAMES = 60

OBJECT_RE = re.compile(r'\[object\] \((?P<class>[\w\\]+)(?:@anonymous[^(]{0,300})?\(code: [^)]{0,40}\): '
                       r'(?P<msg>.*?) at (?P<file>\S{1,500}):(?P<line>\d+)\)', re.S)
PREFIX_RE = re.compile(r"(?:PHP )?(?:[A-Z][a-z]+ )?(?:[Ff]atal|[Pp]arse|[Cc]ompile|[Cc]ore) [Ee]rror:\s*'?(?:Uncaught )?|Uncaught ")
CLASS_RE = re.compile(r'(?P<class>\\?(?:[A-Za-z_]\w*\\)+[A-Za-z_]\w*|[A-Z]\w*(?:Exception|Error|Fault)|Exception|Error)'
                      r'(?:@anonymous\S{0,300})?: ')
PLACE_RE = re.compile(r" in '?(?P<file>[^\s']{1,500}\.(?:php|phtml))'?(?: on line |:)(?P<line>\d+)")
FRAME_RE = re.compile(r'#\d+ (?P<file>.{1,500}?\.(?:php|phtml))\((?P<line>\d+)\)[^\n]{0,60}?: (?P<call>.*)')
# Magento\Framework\Debug::trace()
FRAME2_RE = re.compile(r'#\d+ (?P<call>.*) called at \[(?P<file>.{1,500}?\.(?:php|phtml)):(?P<line>\d+)\]')
CALL_RE = re.compile(r'(?:#\d+ (?:\[internal function\]: )?)?(?:(?P<class>[\w\\]+)(?:->|::))?(?P<method>[\w\\]+|\{closure[^}]{0,200}\})\(')
# What an exception was made from: its place is often the real one.
NEXT_RE = re.compile(r'Next (?P<class>[\w\\]+): .{0,2000}? in (?P<file>\S{1,500}?\.(?:php|phtml)):(?P<line>\d+)')
SLOW_RE = re.compile(r'Allowed memory size|Out of memory|Maximum execution time|Lock wait timeout|Deadlock found'
                     r'|Too many connections|server has gone away|execution was interrupted', re.I)


# --- where code belongs ------------------------------------------------------------------------------

class Project:
    """Maps the paths and class names of a stack trace to modules. A trace may come from a container."""

    def __init__(self, doc):
        self.root, self.modules = doc['root'], doc['modules']
        real_root = os.path.realpath(self.root)
        own = wiring.context_value('vendor')
        self.dirs, self.local = {}, {}
        for name, m in self.modules.items():
            real = os.path.realpath(m['path'])
            shown = os.path.relpath(m['path'], self.root)
            in_vendor = real.startswith(os.path.join(real_root, 'vendor') + os.sep)
            if name.startswith('Magento_'):
                kind = 'core'
            else:
                # Composer links packages that are developed here. A copy of an own package counts too.
                kind = 'vendor' if in_vendor and not (own and name.startswith(own + '_')) else 'project'
            for d in (shown, os.path.relpath(real, real_root), real):
                d = d.strip('/')
                if d and not d.startswith('.'):
                    self.dirs[d] = name
            self.local[name] = (shown, kind)
        self.wired = {}
        for entry in doc['files'].values():
            if entry.get('skip'):
                continue
            for r in entry['records']:
                text = {'plugin': lambda: 'plugin on %s' % wiring.cls(r.get('on')),
                        'observer': lambda: 'observer of %s' % r.get('event'),
                        'job': lambda: 'cron job %s' % r.get('name'),
                        'topic': lambda: 'queue %s %s' % (r.get('role'), r.get('name') or r.get('topic'))
                        }.get(r['k'])
                if text and r.get('type'):
                    found = self.wired.setdefault(wiring.cls(r['type']).split('::')[0], [])
                    if text() not in found:
                        found.append(text())

    @functools.lru_cache(maxsize=8192)
    def place(self, path):
        """(kind, module or package, path from the Magento root, class) of a file in a trace."""
        path = re.sub(r'[\\/]+', '/', path)
        parts = path.strip('/').split('/')
        if 'generated' in parts[:-1] or len(parts) > 60:
            return None
        for length in range(len(parts) - 1, 0, -1):
            for start in range(0, len(parts) - length):
                name = self.dirs.get('/'.join(parts[start:start + length]))
                if name:
                    rest = parts[start + length:]
                    shown, kind = self.local[name]
                    return kind, name, '/'.join([shown] + rest), class_of(name, rest)
        joined = '/' + '/'.join(parts)
        m = re.search(r'/(vendor/([\w.-]+/[\w.-]+)/.+)$', joined)
        if m:
            return 'core' if m.group(2).startswith('magento/') else 'library', m.group(2), m.group(1), None
        m = re.search(r'/(app/code/(\w+)/(\w+)/(.+))$', joined)
        if m:
            name = '%s_%s' % (m.group(2), m.group(3))
            return 'core' if m.group(2) == 'Magento' else 'project', name, m.group(1), class_of(name, m.group(4).split('/'))
        m = re.search(r'/(app/design/\w+/([\w.-]+)/[\w.-]+/.+)$', joined)
        if m:
            return 'core' if m.group(2) == 'Magento' else 'project', 'theme', m.group(1), None
        return None

    def module_of_class(self, name):
        parts = re.sub(r'\\+', r'\\', name).strip('\\').split('\\')
        module = '_'.join(parts[:2])
        return module if len(parts) > 2 and module in self.modules else None

    def is_here(self, path):
        return os.path.isfile(os.path.join(self.root, path))


def class_of(module, rest):
    """The class by Magento's naming rule, None for a template or a file outside the rule."""
    if not rest[-1].endswith('.php') or not re.match(r'[A-Z]\w*$', rest[-1][:-4]) or rest[0] in ('src', 'view'):
        return None
    return '\\'.join(module.split('_', 1) + rest)[:-4]


# --- one error -------------------------------------------------------------------------------------------

def parse(text):
    """(class or None, message, [(file, line, method)]), the place that threw first, then the callers."""
    frames, calls = [], []
    name = None
    at = text.find('[object] (')
    m = OBJECT_RE.match(text, at) if at >= 0 else None
    body = text.replace('\\n#', '\n#').replace('\\/', '/')
    if m:
        name, message = m.group('class'), m.group('msg')
        frames.append((m.group('file').replace('\\/', '/'), m.group('line')))
    else:
        start = PREFIX_RE.match(body)
        rest = body[start.end():] if start else body
        c = CLASS_RE.match(rest)
        if c:
            name, rest = c.group('class'), rest[c.end():]
        head = rest.split('\nStack trace:', 1)[0]
        place = PLACE_RE.search(head) if c or start else None
        message = head
        if place:
            message = head[:place.start()]
            frames.append((place.group('file'), place.group('line')))
        if start:
            message = message.rstrip().rstrip("'")
    calls = [None] * len(frames)
    count = 0
    for line in body.split('\n'):
        if not line.startswith('#'):
            at = line.find('[previous exception] [object] (')
            p = OBJECT_RE.match(line, at + 21) if at >= 0 else NEXT_RE.match(line) if line.startswith('Next ') else None
            if p:
                frames.append((p.group('file'), p.group('line')))
                calls.append(None)
            continue
        f = FRAME_RE.match(line) or FRAME2_RE.match(line)
        call = CALL_RE.match(f.group('call') if f else line)
        method = call.group('method') if call else None
        # The function named in a frame is the one in which the frame above it stands.
        if calls and calls[-1] is None:
            calls[-1] = method
        if f:
            frames.append((f.group('file'), f.group('line')))
            calls.append(None)
        elif calls:
            calls[-1] = calls[-1] or method
        count += 1
        if count >= KEEP_FRAMES:
            break
    if name:
        name = re.sub(r'\\+', r'\\', name).strip('\\')
    return name, message, [(f, int(n[:9]), c) for (f, n), c in zip(frames, calls)]


class Finder:
    """Turns the text of an error into its group key. Equal texts are common, so results are kept."""

    def __init__(self, project):
        self.project = project
        self.locate = functools.lru_cache(maxsize=2048)(self._locate)

    def _locate(self, text):
        name, message, frames = parse(text)
        places = []
        for path, line, method in frames:
            place = self.project.place(path)
            if place:
                places.append(place + (line, method))
        best = next((p for p in places if p[0] == 'project'), None) \
            or next((p for p in places if p[0] == 'vendor'), None) \
            or next((p for p in places if p[0] == 'core' and '_' in p[1]), None) \
            or (places[0] if places else None)
        modules = {p[1] for p in places}
        mentioned = []
        for c in [name or ''] + re.findall(r'[A-Z]\w*(?:\\+[A-Z]\w*){2,}', message[:logs.MAX_MESSAGE]):
            module = self.project.module_of_class(c)
            if module:
                modules.add(module)
                mentioned.append((module, re.sub(r'\\+', r'\\', c)))
        # A module that the message names says more than a trace that only passes through the core.
        own = next((x for x in mentioned if self.project.local[x[0]][1] != 'core'), None)
        if mentioned and (best is None or (own and best[0] in ('core', 'library'))):
            module, cls = own or mentioned[0]
            cls = re.sub(r'\\(?:Interceptor|Proxy)$', '', cls)
            shown, kind = self.project.local[module]
            path = '/'.join([shown] + cls.split('\\')[2:]) + '.php'
            # The file of an exception class is not where the problem is.
            useful = self.project.is_here(path) and not cls.endswith('Exception')
            best = (kind, module, path if useful else '', cls if useful else '', None, None)
        return name, normalise(message), best, frozenset(modules), bool(frames), \
            bool(SLOW_RE.search(message[:logs.MAX_MESSAGE])), tuple(p[2:3] + p[4:5] for p in places[:KEEP_FRAMES])


class Group:
    def __init__(self, found):
        self.name, self.message, self.best, self.modules, self.traced, self.slow, self.places = found
        self.first = self.last = None
        self.counts = {'logs': 0, 'debug.log': 0, 'var/report': 0}
        self.files = {}

    def add(self, source, label, when):
        self.counts[source] += 1
        self.files[label] = self.files.get(label, 0) + 1
        if when:
            self.first = min(self.first or when, when)
            self.last = max(self.last or when, when)

    @property
    def count(self):
        return max(self.counts.values())

    def absorb(self, other):
        for k, v in other.counts.items():
            self.counts[k] += v
        for k, v in other.files.items():
            self.files[k] = self.files.get(k, 0) + v
        self.modules = self.modules | other.modules
        for when in (other.first, other.last):
            if when:
                self.first, self.last = min(self.first or when, when), max(self.last or when, when)

    def next_step(self):
        kind, owner = (self.best[0], self.best[1]) if self.best else (None, None)
        if self.slow:
            return 'perf-audit%s: a limit of memory, time or the database was reached' % (
                ' --module=' + owner if kind in ('project', 'vendor') and '_' in owner else '')
        if kind == 'project':
            if (self.best[2] or '').startswith('vendor/'):
                return 'fix, in the repository of this package: vendor/ is replaced by Composer'
            return 'fix, with this place as the start' if self.best[2] else 'fix, after a search for the message in this module'
        if kind == 'vendor':
            package = re.match(r'vendor/([\w.-]+/[\w.-]+)/', self.best[2] or '')
            return 'look for an update of %s or report it to its vendor, do not edit vendor/' % (
                'package ' + package.group(1) if package else owner)
        if kind in ('core', 'library'):
            return 'no project code in the trace: check data and configuration, then debug trace for plugins on the class'
        return 'no known code in the entry: search the code for the message, then fix'


# --- reading all sources ------------------------------------------------------------------------------------

class Errors:
    def __init__(self, project, since, max_bytes):
        self.finder, self.since = Finder(project), since
        self.budget, self.per_file = max_bytes, max(max_bytes // 4, 1)
        self.deadline = time.monotonic() + MAX_SECONDS
        self.groups, self.not_read, self.notes = {}, [], []
        self.files_read = self.reports_read = self.older = self.undated = self.beyond = 0

    def late(self):
        return time.monotonic() > self.deadline

    def add(self, text, source, label, when):
        found = self.finder.locate(text[:logs.MAX_ENTRY])
        best = found[2]
        key = (found[0], found[1], best[1:3] + best[4:5] if best else None)
        group = self.groups.get(key)
        if group is None:
            if len(self.groups) >= MAX_GROUPS:
                self.beyond += 1
                return
            group = self.groups[key] = Group(found)
        group.add(source, label, when)

    def list_files(self, top):
        """[(path, stat)] below a directory, newest first."""
        out = []

        def failed(exc):
            if not isinstance(exc, FileNotFoundError):
                self.not_read.append((exc.filename, exc.strerror or 'cannot read'))
        for directory, _dirs, names in os.walk(top, onerror=failed):
            for name in names:
                path = os.path.join(directory, name)
                try:
                    out.append((path, os.stat(path)))
                except OSError as exc:
                    self.not_read.append((path, exc.strerror or 'cannot read'))
        out.sort(key=lambda x: -x[1].st_mtime)
        return out

    def too_old(self, st):
        return self.since and datetime.fromtimestamp(st.st_mtime, timezone.utc) < self.since

    def read_logs(self, top):
        found, other = [], 0
        for path, st in self.list_files(top):
            name = os.path.basename(path)
            if not logs.LOG_NAME_RE.search(name):
                other += 1
            elif logs.PACKED_RE.search(name):
                self.not_read.append((path, 'this compression is not supported, only .gz'))
            elif self.too_old(st):
                self.older += 1
            else:
                found.append(path)
        if other:
            self.notes.append('%d files in var/log without .log in the name were left out' % other)

        def rank(path):
            name = os.path.basename(path)
            return 0 if name == 'exception.log' else 1 if name == 'system.log' else 3 if name.startswith('debug.log') else 2
        found.sort(key=rank)                     # stable, so newest first within a rank
        if len(found) > MAX_FILES:
            self.not_read.append((top, '%d more log files' % (len(found) - MAX_FILES)))
        for path in found[:MAX_FILES]:
            self.read_log(path)

    def read_log(self, path):
        if self.budget <= 0 or self.late():
            self.not_read.append((path, 'time limit reached' if self.late() else 'size limit reached, see --max-mb'))
            return
        name = os.path.basename(path)
        label = re.sub(r'(\.log).*', r'\1', name)
        source = 'debug.log' if label == 'debug.log' else 'logs'
        everything = label == 'exception.log'
        log = logs.LogFile(path, min(self.per_file, self.budget), self.late)
        try:
            for entry in log:
                if not entry.level:
                    continue
                if logs.LEVEL_RANK[entry.level] < logs.LEVEL_RANK['ERROR'] and not everything:
                    continue
                when = logs.parse_ts(entry.ts)
                if when is None:
                    self.undated += 1
                    if self.since:
                        continue
                elif self.since and when < self.since:
                    continue
                self.add(entry.body(), source, label, when)
        except logs.Unreadable as exc:
            self.not_read.append((path, str(exc)))
            return
        self.budget -= log.read
        if log.gap:
            self.not_read.append((path, log.gap))
        if log.lines and not log.headers:
            self.not_read.append((path, 'not in the format of a Magento log, try debug logs'))
        else:
            self.files_read += 1

    def read_reports(self, top):
        found = []
        for path, st in self.list_files(top):
            if os.path.basename(path).startswith('.'):
                continue
            if self.too_old(st):
                self.older += 1
            else:
                found.append((path, st))
        if len(found) > MAX_REPORTS:
            self.not_read.append((top, '%d older report files, only the newest %d read'
                                  % (len(found) - MAX_REPORTS, MAX_REPORTS)))
        for i, (path, st) in enumerate(found[:MAX_REPORTS]):
            if self.late():
                self.not_read.append((top, '%d report files, time limit reached' % (min(len(found), MAX_REPORTS) - i)))
                break
            try:
                message, trace = logs.read_report(path)
            except logs.Unreadable as exc:
                self.not_read.append((path, str(exc)))
                continue
            self.reports_read += 1
            when = datetime.fromtimestamp(st.st_mtime, timezone.utc)
            self.add('%s\nStack trace:\n%s' % (message, trace) if trace else message, 'var/report', 'var/report', when)

    def merge(self):
        """A report file holds neither the exception class nor the line that threw. Find its log entry."""
        for key, group in list(self.groups.items()):
            if group.name or not group.counts['var/report'] or group.counts['logs'] or group.counts['debug.log']:
                continue
            same = [g for g in self.groups.values() if g is not group and g.name and g.message == group.message
                    and (group.places[0] in g.places if group.places else not g.places)]
            if len(same) == 1:
                same[0].absorb(group)
                del self.groups[key]


# --- output --------------------------------------------------------------------------------------------------

def stamp(when):
    return when.astimezone(timezone.utc).strftime('%Y-%m-%d %H:%M') if when else 'unknown time'


def as_dict(group, project):
    kind, owner, path, cls, line, method = group.best or (None,) * 6
    if method:
        method = method.split('\\')[-1] if method[0] != '{' else '{closure}'
    return {
        'count': group.count, 'exception': group.name and clean(group.name), 'message': group.message,
        'owner': kind, 'module': owner and clean(owner), 'class': cls and clean(cls), 'method': method,
        'file': clean(path, 300) if path else None, 'line': line,
        'fileExists': project.is_here(path) if path else None,
        'wiring': [clean(w) for w in project.wired.get(cls, [])[:3]],
        'first': group.first and group.first.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'last': group.last and group.last.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'sources': {clean(k, 80): v for k, v in sorted(group.files.items())}, 'next': clean(group.next_step(), 300),
    }


def show(number, d, group):
    print('%d. **%dx** %s%s' % (number, d['count'], d['exception'] + ': ' if d['exception'] else '',
                                d['message'] or '(empty message)'))
    if d['module']:
        code = d['class'] or ''
        if code and d['method']:
            code += '::' + d['method']
        where = '%s:%s' % (d['file'], d['line']) if d['file'] and d['line'] else d['file']
        print('   - %s' % ', '.join(x for x in (
            d['module'], code, where, 'file is not in this tree' if d['fileExists'] is False else '',
            '; '.join(d['wiring'])) if x))
    else:
        print('   - %s' % ('trace names no known code' if group.traced else 'no stack trace'))
    print('   - %s%s, in %s' % (stamp(group.first), '' if group.first == group.last else ' to ' + stamp(group.last),
                              ', '.join('%s %d' % kv for kv in d['sources'].items())))
    print('   - next: %s' % d['next'])


def since_time(text):
    m = re.match(r'(\d{1,6})([mhdw])$', text)
    if m:
        unit = {'m': 'minutes', 'h': 'hours', 'd': 'days', 'w': 'weeks'}[m.group(2)]
        try:
            return datetime.now(timezone.utc) - timedelta(**{unit: int(m.group(1))})
        except OverflowError:
            return None
    return logs.parse_ts(text)


def main(since_text, module, limit, order, fmt, root, max_mb):
    sys.stdout.reconfigure(encoding='utf-8', errors='backslashreplace')
    since = since_time(since_text) if since_text else None
    if since_text and since is None:
        print('FAIL: errors: --since takes 30m, 24h, 7d or a date such as 2026-01-31', file=sys.stderr)
        return 2
    # No write: this call leaves nothing on disk.
    doc = wiring.refresh(root or None, write=False)
    if doc is None:
        print('FAIL: errors: no Magento root here, pass --root=<dir>', file=sys.stderr)
        return 2
    project = Project(doc)
    errors = Errors(project, since, max_mb * 1024 * 1024)
    errors.read_logs(os.path.join(doc['root'], 'var', 'log'))
    errors.read_reports(os.path.join(doc['root'], 'var', 'report'))
    errors.merge()
    groups = [g for g in errors.groups.values() if not module or module in g.modules]
    if order == 'newest':
        groups.sort(key=lambda g: (g.last is None, -(g.last.timestamp() if g.last else 0), -g.count))
    else:
        groups.sort(key=lambda g: (-g.count, -(g.last.timestamp() if g.last else 0)))
    shown = groups[:limit] if limit else groups
    nothing = not (errors.files_read or errors.reports_read or errors.older)

    notes = errors.notes
    if module and module not in project.modules:
        notes.append('%s is not a module of this tree' % module)
    if errors.undated:
        notes.append('%d entries without a readable time%s' % (errors.undated, ', left out' if since else ''))
    if errors.beyond:
        notes.append('%d entries of further groups are not counted' % errors.beyond)
    unmapped = sum(1 for p in doc['problems'] if p.get('kind') == 'module' and 'skip' not in p)
    if unmapped:
        notes.append('%d module.xml files could not be read, their errors may lack the module' % unmapped)
    read = '%d log and %d report files read%s' % (
        errors.files_read, errors.reports_read, ', %d older than --since' % errors.older if errors.older else '')
    skipped = [(clean(os.path.relpath(p, doc['root']), 200), clean(why, 120)) for p, why in errors.not_read]
    incomplete = bool(skipped or nothing or errors.beyond)

    if fmt == 'json':
        print(json.dumps({'status': 'nothing to read' if nothing else 'incomplete' if incomplete else 'complete',
                          'since': since and since.strftime('%Y-%m-%dT%H:%M:%SZ'), 'module': module or None,
                          'groups': [as_dict(g, project) for g in shown], 'groupsTotal': len(groups),
                          'logFilesRead': errors.files_read, 'reportFilesRead': errors.reports_read,
                          'filesOlderThanSince': errors.older,
                          'notRead': [{'path': p, 'reason': why} for p, why in skipped], 'notes': notes},
                         indent=2, ensure_ascii=False))
        return 1 if incomplete else 0

    scope = (' of %s' % module if module else '') + (' since %s UTC' % stamp(since) if since else '')
    if nothing:
        print('nothing to read: no readable log or report file in %s/var. This does not mean that there are no errors. '
              'The logs may be in the container or on another server.' % clean(doc['root']))
    elif not groups:
        print('no errors%s in what was read: %s' % (scope, read))
    else:
        print('%d different errors%s, times in UTC. %s.' % (len(groups), scope, read))
        for i, group in enumerate(shown, 1):
            show(i, as_dict(group, project), group)
        if len(shown) < len(groups):
            print('%d more, add --limit=0' % (len(groups) - len(shown)))
    for note in notes:
        print('note: ' + note)
    if skipped:
        print('NOT READ: %d' % len(skipped))
        for path, why in skipped[:8]:
            print('  %s: %s' % (path, why))
        if len(skipped) > 8:
            print('  … %d more, --format=json lists all' % (len(skipped) - 8))
    return 1 if incomplete else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5], sys.argv[6], sys.argv[7], int(sys.argv[8])))
