"""wiring.py — reads Magento wiring XML and keeps it in an index that checks itself.

Used by build-wiring.sh, wiring-query.sh and task-brief.sh, and by the scripts of the debug skill.
Start it as `python3 -I -B`. Standard library only, no PHP, no network.

What makes the index safe to trust:
  - refresh() walks the tree on every call. A file that is new, gone or changed is noticed even when
    nobody asked for a rebuild. Only the parsing of unchanged files is saved.
  - A file counts as unchanged when size, mtime, ctime and inode agree. ctime cannot be set back, so a
    copy that keeps the date is still noticed. A file changed within RACY_NS of the moment it was read
    is compared by content, because the next write can carry the same time.
  - The key holds a hash of this file, so a new plugin version never reads records of an old one.
  - Whatever could not be read is listed under "problems".

XML of the project is untrusted: entities are not expanded, nothing external is loaded, and size and
element count are limited.
"""
import hashlib
import json
import os
import re
import stat
import sys
import tempfile
import time
import xml.parsers.expat as expat

INDEX_PATH = '.claude/.cache/wiring.json'
MAX_BYTES = 10 * 1024 * 1024
MAX_ELEMENTS = 300000
MAX_NAME = 1000
MAX_DIRS = 500000
RACY_NS = 3 * 10 ** 9
PRUNE = {'.git', 'node_modules'}
TEST_DIRS = {'Test', 'Tests', 'test', 'tests', '_files'}
XSI_TYPE = 'http://www.w3.org/2001/XMLSchema-instance}type'

KINDS = {
    'di.xml': 'di', 'events.xml': 'events', 'webapi.xml': 'webapi', 'crontab.xml': 'crontab',
    'db_schema.xml': 'db_schema', 'module.xml': 'module', 'routes.xml': 'routes',
    'communication.xml': 'communication', 'queue.xml': 'queue',
    'queue_consumer.xml': 'queue_consumer', 'queue_publisher.xml': 'queue_publisher',
    'queue_topology.xml': 'queue_topology', 'theme.xml': 'theme',
}
QUEUE_KINDS = {'communication', 'queue', 'queue_consumer', 'queue_publisher', 'queue_topology'}


class Unreadable(Exception):
    """The file cannot be used. The message says why."""


# --- XML ---------------------------------------------------------------------------------------------

class Node:
    __slots__ = ('tag', 'attrs', 'text', 'children', 'line')

    def __init__(self, tag, attrs, line):
        self.tag, self.attrs, self.line = tag, attrs, line
        self.text, self.children = '', []

    def get(self, name, default=None):
        return self.attrs.get(name, default)

    def walk(self):
        """This element and everything below it, in document order. Not recursive: depth is untrusted."""
        stack = [self]
        while stack:
            node = stack.pop()
            yield node
            stack.extend(reversed(node.children))

    def below(self, *tags):
        return (n for n in self.walk() if n.tag in tags and n is not self)

    def kids(self, *tags):
        return (n for n in self.children if n.tag in tags)


def read_bytes(path):
    """(content, signature). The signature belongs to the content: both come from one open file."""
    try:
        fd = os.open(path, os.O_RDONLY | getattr(os, 'O_NONBLOCK', 0))
    except OSError as exc:
        raise Unreadable(exc.strerror or 'cannot open')
    with os.fdopen(fd, 'rb') as fh:
        st = os.fstat(fh.fileno())
        if not stat.S_ISREG(st.st_mode):
            raise Unreadable('not a regular file')
        if st.st_size > MAX_BYTES:
            raise Unreadable('larger than %d MB' % (MAX_BYTES // 1024 // 1024))
        try:
            data = fh.read(MAX_BYTES + 1)
        except OSError as exc:
            raise Unreadable(exc.strerror or 'cannot read')
        if len(data) > MAX_BYTES:
            raise Unreadable('larger than %d MB' % (MAX_BYTES // 1024 // 1024))
        return data, signature(st)


ENTITY_REF = re.compile(rb'&(?!(?:amp|lt|gt|quot|apos);)([^\s;&#<]+);')


def parse_xml(data):
    """The root Node. Raises Unreadable for anything that is not plain, well-formed XML.

    Entities are never expanded: in a file with a DOCTYPE, "&name;" stays as that text.
    """
    literal = b'<!DOCTYPE' in data
    if literal:
        data = ENTITY_REF.sub(rb'&amp;\1;', data)
    parser = expat.ParserCreate(namespace_separator='}')
    root, stack, count = [], [], [0]

    def start(name, attrs):
        count[0] += 1
        if count[0] > MAX_ELEMENTS:
            raise Unreadable('more than %d elements' % MAX_ELEMENTS)
        if len(name) > MAX_NAME or any(len(a) > MAX_NAME for a in attrs):
            raise Unreadable('a name or namespace longer than %d characters' % MAX_NAME)
        node = Node(name.split('}')[-1], attrs, parser.CurrentLineNumber)
        (stack[-1].children if stack else root).append(node)
        stack.append(node)

    def end(_name):
        stack.pop()

    def text(chars):
        if stack and not stack[-1].children:
            stack[-1].text += chars

    def declared(_name, is_parameter, *_rest):
        # Not literal: an encoding in which the references above were not found.
        if is_parameter or not literal:
            raise Unreadable('declares an XML entity in a way that is refused')

    def default(_element, _attribute, _type, value, _required):
        # A long default value repeats in every element, which is an expansion too.
        if value is not None:
            raise Unreadable('declares default attribute values, refused')

    parser.StartElementHandler, parser.EndElementHandler = start, end
    parser.CharacterDataHandler = text
    parser.buffer_text = True
    parser.EntityDeclHandler = declared
    parser.AttlistDeclHandler = default
    try:
        parser.Parse(data, True)
    except expat.ExpatError as exc:
        raise Unreadable('not well-formed: %s' % exc)
    except (LookupError, ValueError) as exc:
        raise Unreadable('cannot decode: %s' % exc)
    return root[0]


# --- what is taken from each kind of file --------------------------------------------------------------

def cls(name):
    """A class name without the leading backslash, None when absent."""
    return name.strip().lstrip('\\') if name else name


def from_di(root):
    out = []
    for el in root.walk():
        if el.tag == 'preference':
            out.append({'k': 'preference', 'l': el.line, 'for': el.get('for'), 'type': el.get('type')})
        elif el.tag in ('type', 'virtualType'):
            on = el.get('name')
            first = len(out)
            if el.tag == 'virtualType':
                out.append({'k': 'virtualType', 'l': el.line, 'name': on, 'type': el.get('type')})
            for child in el.children:
                if child.tag == 'plugin':
                    out.append({'k': 'plugin', 'l': child.line, 'on': on, 'name': child.get('name'),
                                'type': child.get('type'), 'sort': child.get('sortOrder'),
                                'disabled': child.get('disabled')})
                elif child.tag == 'arguments':
                    for arg in child.kids('argument'):
                        out.append({'k': 'arg', 'l': arg.line, 'on': on, 'name': arg.get('name'),
                                    'xsi': arg.get(XSI_TYPE), 'value': arg.text.strip()})
                        for item in arg.below('item'):
                            if item.get(XSI_TYPE) == 'object':
                                out.append({'k': 'item', 'l': item.line, 'on': on, 'name': arg.get('name'),
                                            'item': item.get('name'), 'type': item.text.strip()})
            if el.tag == 'virtualType':
                for rec in out[first + 1:]:
                    rec['virtual'] = True
    return out


def from_events(root):
    return [{'k': 'observer', 'l': o.line, 'event': ev.get('name'), 'name': o.get('name'),
             'type': o.get('instance'), 'disabled': o.get('disabled')}
            for ev in root.below('event') for o in ev.kids('observer')]


def from_webapi(root):
    out = []
    for route in root.below('route'):
        service = next(route.kids('service'), None)
        out.append({'k': 'webapi', 'l': route.line, 'http': route.get('method'), 'url': route.get('url'),
                    'type': service.get('class') if service else None,
                    'method': service.get('method') if service else None,
                    'acl': [r.get('ref') for r in route.below('resource')]})
    return out


def from_crontab(root):
    out = []
    for group in root.below('group'):
        for job in group.kids('job'):
            when = next(job.kids('schedule', 'config_path'), None)
            out.append({'k': 'job', 'l': job.line, 'group': group.get('id'), 'name': job.get('name'),
                        'type': job.get('instance'), 'method': job.get('method'),
                        'when': (when.text.strip() if when.tag == 'schedule' else 'config ' + when.text.strip())
                        if when else None})
    return out


def from_db_schema(root):
    out = []
    for table in root.below('table'):
        out.append({'k': 'table', 'l': table.line, 'name': table.get('name'), 'comment': table.get('comment'),
                    'disabled': table.get('disabled'), 'columns': [c.get('name') for c in table.kids('column')]})
        for con in table.kids('constraint'):
            if con.get('referenceTable'):
                out.append({'k': 'foreignKey', 'l': con.line, 'name': con.get('table') or table.get('name'),
                            'column': con.get('column'), 'ref': con.get('referenceTable'),
                            'refColumn': con.get('referenceColumn'), 'disabled': con.get('disabled')})
    return out


def from_module(root):
    return [{'k': 'module', 'l': m.line, 'name': m.get('name'),
             'sequence': [d.get('name') for s in m.kids('sequence') for d in s.kids('module')]}
            for m in root.below('module') if m.get('name') and m in root.children]


def from_routes(root):
    return [{'k': 'route', 'l': m.line, 'router': router.get('id'), 'id': route.get('id'),
             'front': route.get('frontName'), 'name': m.get('name'),
             'before': m.get('before'), 'after': m.get('after')}
            for router in root.below('router') for route in router.kids('route')
            for m in (list(route.kids('module')) or [Node('module', {}, route.line)])]


def from_queue(root):
    """communication.xml, queue.xml, queue_consumer.xml, queue_publisher.xml and queue_topology.xml."""
    out = []
    for el in root.walk():
        if el.tag == 'topic' and el.get('name'):
            out.append({'k': 'topic', 'l': el.line, 'topic': el.get('name'), 'role': 'topic',
                        'type': el.get('request') or el.get('schema'), 'response': el.get('response')})
            out += [{'k': 'topic', 'l': h.line, 'topic': el.get('name'), 'role': 'handler', 'name': h.get('name'),
                     'type': h.get('type'), 'method': h.get('method'), 'disabled': h.get('disabled')}
                    for h in el.kids('handler')]
        elif el.tag == 'broker':
            out += [{'k': 'topic', 'l': q.line, 'topic': el.get('topic'), 'role': 'consumer',
                     'name': q.get('consumer'), 'queue': q.get('name'), 'type': q.get('type'),
                     'method': q.get('method')} for q in el.kids('queue')]
        elif el.tag == 'consumer':
            out.append({'k': 'topic', 'l': el.line, 'topic': None, 'role': 'consumer', 'name': el.get('name'),
                        'queue': el.get('queue'), 'type': el.get('handler') or el.get('consumerInstance')})
        elif el.tag == 'publisher':
            out.append({'k': 'topic', 'l': el.line, 'topic': el.get('topic'), 'role': 'publisher',
                        'disabled': el.get('disabled')})
        elif el.tag == 'exchange':
            out += [{'k': 'topic', 'l': b.line, 'topic': b.get('topic'), 'role': 'binding',
                     'name': el.get('name'), 'queue': b.get('destination'), 'disabled': b.get('disabled')}
                    for b in el.kids('binding')]
    return out


def from_layout(root):
    out = []
    for el in root.walk():
        if el.tag == 'update' and el.get('handle'):
            out.append({'k': 'update', 'l': el.line, 'handle': el.get('handle')})
        elif el.tag == 'block':
            out.append({'k': 'block', 'l': el.line, 'name': el.get('name'), 'type': el.get('class'),
                        'template': el.get('template')})
        elif el.tag in ('argument', 'item') and el.get(XSI_TYPE) == 'object':
            out.append({'k': 'layoutObject', 'l': el.line, 'name': el.get('name'), 'type': el.text.strip()})
    return out


EXTRACT = {'di': from_di, 'events': from_events, 'webapi': from_webapi, 'crontab': from_crontab,
           'db_schema': from_db_schema, 'module': from_module, 'routes': from_routes,
           'layout': from_layout, 'theme': lambda root: []}
EXTRACT.update({kind: from_queue for kind in QUEUE_KINDS})


def parse_file(path, kind):
    """(records, signature, content, note). Raises Unreadable. The note says what the records do not show."""
    data, sig = read_bytes(path)
    # Absent attributes are dropped, the records are read with .get().
    records = [{k: v for k, v in r.items() if v is not None} for r in EXTRACT[kind](parse_xml(data))]
    unexpanded = b'<!DOCTYPE' in data and any(
        ENTITY_REF.search(str(v).encode('utf-8', 'replace')) for r in records for v in r.values())
    return records, sig, data, 'a value is an XML entity, which is not expanded' if unexpanded else None


# --- freshness -----------------------------------------------------------------------------------------

def signature(st):
    return [st.st_size, st.st_mtime_ns, st.st_ctime_ns, st.st_ino]


def unchanged(path, entry, st=None):
    """True when the file is the one that the entry was made from."""
    try:
        if not isinstance(entry, dict) or entry.get('sig') != signature(st or os.stat(path)):
            return False
        return 'sha' not in entry or entry['sha'] == hashlib.sha256(read_bytes(path)[0]).hexdigest()
    except (OSError, Unreadable):
        return False


def entry_for(path, kind):
    entry = {'kind': kind}
    try:
        st = os.stat(path)
        entry['sig'] = signature(st)
        entry['records'], entry['sig'], data, note = parse_file(path, kind)
        if note:
            entry['note'] = note
    except Unreadable as exc:
        entry['records'], entry['error'] = [], str(exc)
        data = b''
        try:
            data = read_bytes(path)[0]
        except Unreadable:
            pass
    except OSError as exc:
        return {'kind': kind, 'sig': None, 'records': [], 'error': exc.strerror or 'cannot read'}
    # The clock of the file system can run ahead, so a time in the future counts as recent too.
    if max(entry['sig'][1], entry['sig'][2]) > time.time_ns() - RACY_NS:
        entry['sha'] = hashlib.sha256(data).hexdigest()
    return entry


_CODE_HASH = None


def code_hash():
    global _CODE_HASH
    if _CODE_HASH is None:
        with open(os.path.abspath(__file__), 'rb') as fh:
            _CODE_HASH = hashlib.sha256(fh.read()).hexdigest()[:16]
    return _CODE_HASH


def load_index(path=INDEX_PATH):
    """The saved index, or None when there is none that this version can read."""
    try:
        with open(path, encoding='utf-8') as fh:
            doc = json.load(fh)
    except (OSError, ValueError, RecursionError):
        return None
    if isinstance(doc, dict) and doc.get('code') == code_hash() and isinstance(doc.get('files'), dict):
        return doc
    return None


class Records:
    """Records of single files: from the index where the file is unchanged, else parsed now.

    Every file is checked by itself, so an old or partial index costs time, never correctness.
    """

    def __init__(self, index_path=INDEX_PATH):
        doc = load_index(index_path)
        self.files = doc['files'] if doc else {}

    def get(self, path, kind):
        entry = self.files.get(os.path.normpath(path))
        if isinstance(entry, dict) and entry.get('kind') == kind and unchanged(path, entry):
            if 'error' in entry:
                raise Unreadable(entry['error'])
            return entry['records'], entry.get('note')
        records, _sig, _data, note = parse_file(path, kind)
        return records, note

    def get_or_warn(self, path, kind, script):
        try:
            records, note = self.get(path, kind)
        except Unreadable as exc:
            records, note = [], str(exc)
        if note:
            print('WARN: %s: not fully read: %r: %s' % (script, path, note), file=sys.stderr)
        return records


# --- finding the files ------------------------------------------------------------------------------------

def context_value(name):
    try:
        with open(os.environ.get('CONTEXT_FILE') or '.claude/.cache/context.json', encoding='utf-8') as fh:
            value = json.load(fh).get(name)
    except (OSError, ValueError, AttributeError):
        return None
    return value if isinstance(value, str) else None


def find_roots(given=None):
    """(Magento root, directories to index), relative to the working directory."""
    def is_root(d):
        return any(os.path.isdir(os.path.join(d, s)) for s in ('app/code', 'app/etc', 'vendor/magento'))
    candidates = [given] if given else [context_value('magento_root'), '.', 'src']
    root = next((os.path.normpath(c) for c in candidates if c and is_root(c)), None)
    if root is None:
        return None, []
    wanted = [os.path.join(root, d) for d in ('app/etc', 'app/code', 'app/design', 'vendor')]
    if not given:
        wanted += [context_value('module_dir'), 'vendor']
    roots = []
    for d in wanted:
        d = os.path.normpath(d) if d else None
        if d and os.path.isdir(d) and not any((d + os.sep).startswith(r + os.sep) or r.startswith(d + os.sep)
                                              or d == '.' for r in roots):
            roots.append(d)
    return root, roots


def kind_of(path):
    name = os.path.basename(path)
    parts = path.split(os.sep)
    if 'layout' in parts[2:-1]:
        i = len(parts) - 1 - parts[::-1].index('layout')
        below = parts[i + 1:-1]
        if (parts[i - 2] == 'view' and not below) or ('_' in parts[i - 1] and (not below or below[0] == 'override')):
            return 'layout'
    return KINDS.get(name)


def scan(root, roots):
    """({path: (kind, stat)}, problems). Follows symlinked modules, once each."""
    found, problems, links = {}, [], []
    budget = [MAX_DIRS]
    walked = []
    top = os.path.realpath(root)

    def walk(start, level, following):
        stack = [(start, level)]
        while stack:
            directory, depth = stack.pop()
            budget[0] -= 1
            if budget[0] < 0:
                problems.append({'path': start, 'reason': 'more than %d directories, stopped' % MAX_DIRS})
                return
            try:
                with os.scandir(directory) as it:
                    entries = list(it)
            except OSError as exc:
                problems.append({'path': directory, 'reason': exc.strerror or 'cannot read the directory'})
                continue
            for e in entries:
                path = os.path.join(directory, e.name)
                if e.is_dir(follow_symlinks=False):
                    if e.name not in PRUNE and not (following and os.path.realpath(path) in walked):
                        stack.append((path, depth + 1))
                    continue
                if e.is_symlink() and os.path.isdir(path):
                    if e.name not in PRUNE:
                        links.append((path, depth + 1))
                    continue
                if e.name.endswith('.xml'):
                    kind = kind_of(path)
                    if kind:
                        try:
                            found[path] = (kind, os.stat(path))
                        except OSError as exc:
                            problems.append({'path': path, 'reason': exc.strerror or 'cannot read'})

    def inside(path, parent):
        return path == parent or path.startswith(parent.rstrip(os.sep) + os.sep)

    for r in roots:
        walked.append(os.path.realpath(r))
        walk(r, 0, False)
    while links:
        path, depth = links.pop(0)
        target = os.path.realpath(path)
        if any(inside(target, w) for w in walked):
            continue
        # vendor/a/b, app/code/A/B and app/design/area/A/b: where Composer and developers link packages.
        package = depth <= (3 if '/app/design/' in '/' + path else 2)
        if inside(top, target) or any(inside(w, target) for w in walked) or not (package or inside(target, top)):
            problems.append({'path': path, 'reason': 'symbolic link not followed'})
            continue
        walked.append(target)
        walk(path, depth, True)
    return found, problems


# --- module, area, theme, load order ------------------------------------------------------------------------

THEME_RE = re.compile(r"THEME\s*,\s*['\"](\w+)/([^'\"]+)['\"]")


def theme_of(directory):
    """(area, Vendor/name) of the theme in a directory."""
    parts = directory.split(os.sep)
    if 'design' in parts[:-3]:
        i = len(parts) - 1 - parts[::-1].index('design')
        if len(parts) - i == 4:
            return parts[i + 1], '/'.join(parts[i + 2:])
    try:
        match = THEME_RE.search(read_bytes(os.path.join(directory, 'registration.php'))[0].decode('utf-8', 'replace'))
    except Unreadable:
        match = None
    return (match.group(1), match.group(2)) if match else (None, directory)


def annotate(files, roots):
    """Set module, area, theme and skip on every entry."""
    module_at, theme_at = {}, {}
    for path, entry in files.items():
        if entry['kind'] == 'module' and path.endswith(os.sep + os.path.join('etc', 'module.xml')):
            base = os.path.dirname(os.path.dirname(path))
            module_at[base] = entry['records'][0]['name'] if entry['records'] else None
        elif entry['kind'] == 'theme':
            theme_at[os.path.dirname(path)] = theme_of(os.path.dirname(path))

    cache = {}

    def owner(directory):
        chain = []
        while directory not in cache:
            chain.append(directory)
            if directory in module_at or directory in theme_at:
                cache[directory] = directory
                break
            parent = os.path.dirname(directory)
            if parent == directory or not directory:
                cache[directory] = None
                break
            directory = parent
        for d in chain:
            cache[d] = cache[directory]
        return cache[directory]

    for path, entry in files.items():
        for key in ('module', 'area', 'theme', 'skip'):
            entry.pop(key, None)
        root = next(r for r in sorted(roots, key=len, reverse=True) if path.startswith(r + os.sep) or r == '.')
        inner = os.path.relpath(path, root).split(os.sep)
        primary = root.endswith(os.path.join('app', 'etc'))
        base = owner(os.path.dirname(path))
        parts = os.path.relpath(path, base).split(os.sep) if base else inner
        # The first two parts name the package, which may itself be called Test.
        if not primary and (TEST_DIRS & set(inner[2:-1]) or 'dev' in inner[2:3]):
            entry['skip'] = 'test fixture'
        if base in theme_at:
            entry['area'], entry['theme'] = theme_at[base]
        if base in module_at:
            if module_at[base]:
                entry['module'] = module_at[base]
        elif base is None and not primary:
            entry.setdefault('skip', 'not part of a module')
        if entry['kind'] == 'layout':
            if base in module_at:
                if parts[0] == 'view' and len(parts) == 4 and parts[2] == 'layout':
                    entry['area'] = parts[1]
                else:
                    entry.setdefault('skip', 'not where Magento reads it')
            elif base in theme_at and len(parts) > 2:
                entry['module'] = parts[0]
        elif entry['kind'] != 'theme':
            place = parts[1:-1] if not primary and parts[0] == 'etc' else parts[:-1]
            entry['area'] = place[0] if place and not primary else 'global'
            if not primary and (parts[0] != 'etc' or len(place) > 1):
                entry.setdefault('skip', 'not where Magento reads it')


def enabled_map(root):
    """{module: bool} from app/etc/config.php, None when that file cannot be read."""
    try:
        text = read_bytes(os.path.join(root, 'app/etc/config.php'))[0].decode('utf-8', 'replace')
    except Unreadable:
        return None
    text = re.sub(r'(?m)^\s*(//|#).*$', '', text)
    block = re.search(r"['\"]modules['\"]\s*=>\s*(?:\[|array\s*\()([^\])]*)", text)
    if not block:
        return None
    return {m.group(1): m.group(2) == '1'
            for m in re.finditer(r"['\"](\w+)['\"]\s*=>\s*([01])\b", block.group(1))}


def load_order(sequences):
    """Module names in the order in which Magento loads them, None for a circular sequence.

    The same steps as Magento\\Framework\\Module\\ModuleList\\Loader::sortBySequence, with its pairwise swap:
    another valid topological order would name another winner.
    """
    names = sorted(sequences)
    names = [n for n in names if 'Magento_' in n] + [n for n in names if 'Magento_' not in n]
    done = {}
    for first in names:
        stack, active = [(first, iter(sequences[first]))], {first}
        while stack and first not in done:
            name, rest = stack[-1]
            child = next((c for c in rest if c not in done), None)
            if child is None:
                done[name] = set(sequences.get(name, ())).union(*(done[c] for c in sequences.get(name, ())))
                active.discard(name)
                stack.pop()
            elif child in active:
                return None
            else:
                active.add(child)
                stack.append((child, iter(sequences.get(child, ()))))
    for i in range(len(names) - 1):
        for j in range(i, len(names)):
            if names[j] in done[names[i]]:
                names[i], names[j] = names[j], names[i]
    return names


def module_table(files, root, problems):
    modules = {}
    for path in sorted(files):
        entry = files[path]
        if entry['kind'] != 'module' or entry.get('skip') or not entry['records']:
            continue
        rec = entry['records'][0]
        if rec['name'] in modules:
            problems.append({'path': path, 'reason': '%s is declared twice, also in %s'
                             % (rec['name'], modules[rec['name']]['file'])})
            continue
        modules[rec['name']] = {'path': os.path.dirname(os.path.dirname(path)), 'file': path, 'line': rec['l'],
                                'sequence': [s for s in rec['sequence'] if s]}
    enabled = enabled_map(root)
    order = load_order({n: m['sequence'] for n, m in modules.items()})
    if order is None:
        problems.append({'path': 'module.xml', 'reason': 'circular <sequence>, load order unknown'})
    for i, name in enumerate(order or []):
        modules[name]['order'] = i + 1
    for name, m in modules.items():
        # A module that config.php does not list is not installed yet, which Magento treats as disabled.
        m['enabled'] = None if enabled is None else enabled.get(name, False)
    return modules


# --- the index ------------------------------------------------------------------------------------------------

def refresh(given_root=None, index_path=INDEX_PATH, rebuild=False, write=True):
    """The current index, or None when there is no Magento root. Saves it when anything changed.

    doc['changed'] says how many files were added, changed or removed since the saved index.
    """
    root, roots = find_roots(given_root)
    if root is None:
        return None
    old = None if rebuild else load_index(index_path)
    if old and (old.get('roots') != roots or old.get('root') != root):
        old = None
    before = old['files'] if old else {}
    found, problems = scan(root, roots)
    extra = context_value('module_dir') if not given_root else None
    if extra and os.path.isdir(extra) and not any((os.path.normpath(extra) + os.sep).startswith(r + os.sep) for r in roots):
        problems.append({'path': extra, 'reason': 'module_dir contains the other directories, not indexed as a whole'})
    files, changed = {}, 0
    for path, (kind, st) in found.items():
        entry = before.get(path)
        if isinstance(entry, dict) and entry.get('kind') == kind and unchanged(path, entry, st):
            files[path] = entry
            if 'sha' in entry and max(entry['sig'][1], entry['sig'][2]) <= time.time_ns() - RACY_NS:
                files[path] = {k: v for k, v in entry.items() if k != 'sha'}
        else:
            files[path] = entry_for(path, kind)
            changed += 1
    changed += len(set(before) - set(files))
    labels = {p: [e.get(k) for k in ('module', 'area', 'theme', 'skip')] for p, e in files.items()}
    annotate(files, roots)
    same = all(labels[p] == [e.get(k) for k in ('module', 'area', 'theme', 'skip')] for p, e in files.items())
    modules = module_table(files, root, problems)
    for path, entry in files.items():
        if 'error' in entry or 'note' in entry:
            problems.append({'path': path, 'reason': entry.get('error') or entry['note'], 'kind': entry['kind'],
                             **({'skip': entry['skip']} if 'skip' in entry else {})})
    doc = {'code': code_hash(), 'root': root, 'roots': roots, 'problems': problems, 'modules': modules,
           'files': files}
    fresh = bool(old) and not changed and same and old.get('modules') == modules and old.get('problems') == problems
    if write and not (fresh and all(files[p] is before[p] for p in files)):
        save(doc, index_path)
    doc.update(changed=changed, fresh=fresh)
    return doc


def save(doc, index_path):
    """Replace the index in one step. Without write access the answer is still right, only slower next time."""
    directory = os.path.dirname(index_path) or '.'
    temp = None
    try:
        os.makedirs(directory, exist_ok=True)
        fd, temp = tempfile.mkstemp(prefix='wiring.', suffix='.tmp', dir=directory)
        with os.fdopen(fd, 'w', encoding='utf-8') as fh:
            json.dump(doc, fh, separators=(',', ':'))
        os.replace(temp, index_path)
    except OSError as exc:
        print('WARN: wiring: index not saved: %s' % exc, file=sys.stderr)
        if temp and os.path.exists(temp):
            os.unlink(temp)
