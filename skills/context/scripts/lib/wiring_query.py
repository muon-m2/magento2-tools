"""wiring_query.py — answers questions from the index of wiring.py. Started by wiring-query.sh."""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wiring  # noqa: E402
from wiring import cls  # noqa: E402

CLASS_NOT_COVERED = ('not covered: PHP code (new, extends, type hints) and plugins declared on a parent class or an '
                     'interface of it; query those names too')
KINDS_FOR = {
    'class': {'di', 'events', 'webapi', 'crontab', 'layout', 'module'} | wiring.QUEUE_KINDS,
    'event': {'events', 'module'}, 'table': {'db_schema', 'module'}, 'route': {'routes', 'webapi', 'module'},
    'handle': {'layout', 'module', 'theme'}, 'topic': wiring.QUEUE_KINDS | {'module'}, 'module': None,
}


def clean(value, limit=160):
    """Project text on one line. Control characters could forge a line of the answer."""
    text = re.sub(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]+', ' ', str(value))
    return text if len(text) <= limit else text[:limit] + '…'


class Hit:
    """One declaration together with the file that holds it."""

    def __init__(self, path, entry, record, module):
        self.path, self.rec = path, record
        self.module = entry.get('module')
        self.area = entry.get('area') or 'global'
        self.theme = entry.get('theme')
        self.skip = entry.get('skip')
        # app/etc belongs to no module and is loaded first.
        self.order = (module or {}).get('order', 0)
        self.enabled = not self.skip and (module is None or module.get('enabled') is not False)

    def get(self, key, default=''):
        value = self.rec.get(key)
        return default if value is None else value

    @property
    def where(self):
        owner = self.module or ''
        if self.theme:
            owner = ('%s in theme %s' % (owner, self.theme)).strip()
        note = ' (%s)' % self.skip if self.skip else '' if self.enabled else ' (module disabled)'
        return '%s%s %s:%s' % (clean(owner or 'app/etc'), note, clean(self.path, 300), self.rec['l'])


def is_true(value):
    return str(value).strip().lower() in ('1', 'true')


class Wiring:
    def __init__(self, doc, show_all=False):
        self.doc, self.show_all = doc, show_all
        self.modules = doc['modules']
        self.hits = []
        for path in sorted(doc['files']):
            entry = doc['files'][path]
            for rec in entry['records']:
                self.hits.append(Hit(path, entry, rec, self.modules.get(entry.get('module'))))
        self.hits.sort(key=lambda h: (bool(h.skip), h.order))

    def find(self, kind, **want):
        """Hits of one kind. Class names match without the leading backslash."""
        for h in self.hits:
            if h.rec['k'] == kind and all(cls(h.rec.get(k)) == v for k, v in want.items()):
                yield h

    def problems(self, kinds=None):
        """What could have hidden an answer about these kinds of file."""
        return [p for p in self.doc['problems'] if 'skip' not in p
                and (kinds is None or 'kind' not in p or p['kind'] in kinds)]

    def unknown_state(self):
        return any(m.get('enabled') is None for m in self.modules.values())


# --- merged result ------------------------------------------------------------------------------------------

def effective(hits, attributes):
    """{area: merged attributes} for declarations of one name, the way Magento merges its configuration.

    Inside an area a later module replaces the attributes it sets. An area then goes on top of global.
    For plugins the area always brings a sortOrder, 0 when it sets none (ObjectManager Mapper\\Dom).
    """
    scopes = {}
    for h in hits:
        if h.enabled:
            scope = scopes.setdefault(h.area, {})
            scope.update({a: h.rec[a] for a in attributes if h.rec.get(a) is not None})
    for scope in scopes.values():
        if 'sort' in attributes:
            scope.setdefault('sort', '0')
    base = scopes.get('global', {})
    return {area: {**base, **scope} for area, scope in scopes.items()}


def state_text(merged):
    if is_true(merged.get('disabled')):
        return 'disabled'
    if not merged.get('type'):
        return 'no class, ignored'
    return 'runs %s%s' % (clean(cls(merged['type'])), ' sortOrder=%s' % clean(merged['sort']) if 'sort' in merged else '')


def merged_lines(hits, attributes):
    """Lines of one plugin or observer name. The outcome is spelled out when declarations add up."""
    lines = []
    for h in hits:
        parts = [cls(h.get('type')) or '(no class)']
        if h.get('sort') != '':
            parts.append('sortOrder=%s' % h.get('sort'))
        if h.get('disabled') != '':
            parts.append('disabled=%s' % h.get('disabled'))
        lines.append('%s: %s [%s] %s' % (clean(h.get('name', '?')), clean(' '.join(parts)), clean(h.area), h.where))
    if len(hits) > 1:
        result = effective(hits, attributes)
        areas = sorted(result, key=lambda a: (a == 'global', a))
        lines.append('   => ' + ('; '.join('%s: %s' % (
            'everywhere' if areas == ['global'] else 'all other areas' if a == 'global' else clean(a),
            state_text(result[a])) for a in areas) or 'all declaring modules are disabled'))
    return lines


def by_name(hits):
    """Declarations grouped by name, the groups in the order in which Magento runs plugins."""
    groups = {}
    for h in hits:
        groups.setdefault(h.get('name'), []).append(h)

    def rank(group):
        merged = effective(group, ('type', 'sort'))
        return sort_order((merged.get('global') or next(iter(merged.values()), {})).get('sort'))
    return sorted(groups.values(), key=rank)


def sort_order(value):
    match = re.match(r'\s*[+-]?\d+', str(value))
    return int(match.group()) if match else 0


def preference_winners(hits):
    """{area: the declaration that counts}. The last enabled module wins, for each area on its own."""
    return {h.area: h for h in hits if h.enabled}


def preference_lines(hits):
    winner = preference_winners(hits)
    lines = []
    for h in hits:
        won = winner.get(h.area)
        status = 'not used' if not h.enabled else 'used' if won is h \
            else 'overridden by %s' % clean(won.module or 'app/etc')
        lines.append('%s [%s] %s, %s' % (clean(cls(h.get('type'))), clean(h.area), status, h.where))
    return lines


# --- answers -------------------------------------------------------------------------------------------------

def names_class(value, name):
    """True for a class, Class::method and Class[]."""
    return bool(value) and re.sub(r'(::.*|\[\])$', '', cls(value)) == name


def about_class(w, name):
    plugins = list(w.find('plugin', on=name))
    layout = [h for h in w.hits if h.rec['k'] in ('block', 'layoutObject') and names_class(h.rec.get('type'), name)]
    queue = [h for h in w.hits if h.rec['k'] == 'topic' and (names_class(h.rec.get('type'), name)
                                                             or names_class(h.rec.get('response'), name))]
    return [
        ('preferences for it', preference_lines(list(w.find('preference', **{'for': name})))),
        ('is the implementation of', ['%s [%s] %s' % (clean(cls(h.get('for'))), clean(h.area), h.where)
                                      for h in w.find('preference', type=name)]),
        ('plugins on it', [line for g in by_name(plugins) for line in merged_lines(g, ('type', 'sort', 'disabled'))]),
        ('is a plugin on', ['%s as %s%s [%s] %s' % (
            clean(cls(h.get('on'))), clean(h.get('name')), ' disabled' if is_true(h.get('disabled')) else '',
            clean(h.area), h.where) for h in w.find('plugin', type=name)]),
        ('virtual type', ['%s extends %s [%s] %s' % (clean(cls(h.get('name'))), clean(cls(h.get('type'))), clean(h.area), h.where)
                          for h in w.hits if h.rec['k'] == 'virtualType' and name in (cls(h.get('name')), cls(h.get('type')))]),
        ('constructor arguments set', ['$%s = %s (%s) [%s] %s' % (
            clean(h.get('name')), clean(cls(h.get('value')) or '…', 80), clean(h.get('xsi', '?')), clean(h.area), h.where)
            for h in w.find('arg', on=name)]),
        ('injected by di.xml into', ['%s $%s [%s] %s' % (clean(cls(h.get('on'))), clean(h.get('name')), clean(h.area), h.where)
                                     for h in w.hits if (h.rec['k'] == 'item' and cls(h.get('type')) == name)
                                     or (h.rec['k'] == 'arg' and h.get('xsi') == 'object' and cls(h.get('value')) == name)]),
        ('observes', ['%s as %s%s [%s] %s' % (
            clean(h.get('event')), clean(h.get('name')), ' disabled' if is_true(h.get('disabled')) else '', clean(h.area), h.where)
            for h in w.find('observer', type=name)]),
        ('REST routes', [webapi_line(h) for h in w.find('webapi', type=name)]),
        ('cron jobs', [job_line(h) for h in w.find('job', type=name)]),
        ('message queue', [topic_line(h) for h in queue]),
        ('layout', ['%s %s [%s] %s' % ('block' if h.rec['k'] == 'block' else 'argument',
                                       clean(h.get('name', '(no name)')), clean(h.area), h.where) for h in layout]),
    ]


def webapi_line(h):
    return '%s %s -> %s::%s acl=%s %s' % (clean(h.get('http')), clean(h.get('url')), clean(cls(h.get('type'))), clean(h.get('method')),
                                          clean(','.join(str(a) for a in h.get('acl', [])) or 'none'), h.where)


def job_line(h):
    return '%s/%s %s::%s %s %s' % (clean(h.get('group')), clean(h.get('name')), clean(cls(h.get('type'))), clean(h.get('method')),
                                   clean(h.get('when', 'no schedule')), h.where)


def topic_line(h):
    detail = [('topic', 'topic'), ('name', 'name'), ('queue', 'queue'), ('type', 'class'), ('method', 'method'),
              ('response', 'response')]
    return '%s %s%s %s' % (h.get('role'), ' '.join('%s=%s' % (label, clean(cls(h.get(k)))) for k, label in detail if h.get(k)),
                           ' disabled' if is_true(h.get('disabled')) else '', h.where)


def about_event(w, name):
    return [('observers', [line for g in by_name(list(w.find('observer', event=name)))
                           for line in merged_lines(g, ('type', 'disabled'))])]


def table_line(h):
    columns = [str(c) for c in h.get('columns', [])]
    return '%s%s columns: %s %s' % (clean(h.get('name')), ' disabled' if is_true(h.get('disabled')) else '',
                                    clean(', '.join(columns) or 'none', 200), h.where)


def about_table(w, name):
    return [
        ('declared or extended by', [table_line(h) for h in w.find('table', name=name)]),
        ('its foreign keys', ['%s -> %s.%s %s' % (clean(h.get('column')), clean(h.get('ref')), clean(h.get('refColumn')), h.where)
                              for h in w.find('foreignKey', name=name)]),
        ('referenced by', ['%s.%s %s' % (clean(h.get('name')), clean(h.get('column')), h.where)
                           for h in w.find('foreignKey', ref=name)]),
    ]


def about_route(w, term):
    segments = [s for s in re.sub(r'^.*?(?=/V\d)', '', term.split('?')[0]).split('/') if s]

    def matches(url, prefix):
        parts = [s for s in str(url).split('/') if s]
        if len(parts) < len(segments) if prefix else len(parts) != len(segments):
            return False
        # A literal in the question also meets a parameter of the route: /V1/orders/12 is /V1/orders/:id.
        return all(a == b or a.startswith(':') for a, b in zip(parts, segments))

    rest = [h for h in w.hits if h.rec['k'] == 'webapi']
    exact = [h for h in rest if matches(h.get('url'), False)]
    below = [] if exact or not re.match(r'/?V\d', '/'.join(segments)) else [h for h in rest if matches(h.get('url'), True)]
    front = segments[0] if segments else ''
    return [
        ('REST routes', [webapi_line(h) for h in exact]),
        ('REST routes below it', [webapi_line(h) for h in below]),
        ('page routes', ['%s frontName=%s id=%s %s%s [%s] %s' % (
            clean(h.get('router')), clean(h.get('front', '-')), clean(h.get('id')), clean(h.get('name', '-')),
            ''.join(' %s=%s' % (k, clean(h.get(k))) for k in ('before', 'after') if h.get(k)), clean(h.area), h.where)
            for h in w.hits if h.rec['k'] == 'route' and front and front in (h.get('front'), h.get('id'))]),
    ]


def about_handle(w, name):
    files = {}
    for path in sorted(w.doc['files']):
        entry = w.doc['files'][path]
        if entry['kind'] == 'layout' and os.path.basename(path) == name + '.xml' and (w.show_all or not entry.get('skip')):
            files[path] = Hit(path, entry, {'l': 1, 'k': 'file'}, w.modules.get(entry.get('module')))
    ordered = sorted(files.values(), key=lambda h: (bool(h.skip), bool(h.theme), h.order))
    lines = []
    for h in ordered:
        records = w.doc['files'][h.path]['records']
        blocks = sum(1 for r in records if r['k'] == 'block')
        updates = [r['handle'] for r in records if r['k'] == 'update']
        lines.append('[%s] %d blocks%s %s' % (clean(h.area), blocks, ', includes ' + clean(', '.join(updates)) if updates else '',
                                              h.where))
    return [('files', lines), ('included by', ['[%s] %s' % (clean(h.area), h.where) for h in w.find('update', handle=name)])]


def about_topic(w, name):
    direct = [h for h in w.hits if h.rec['k'] == 'topic' and name in (h.get('topic'), h.get('name'), h.get('queue'))]
    queues = {h.get('queue') for h in direct if h.get('queue')}
    more = [h for h in w.hits if h.rec['k'] == 'topic' and h.get('queue') in queues and h not in direct]
    return [('declarations', [topic_line(h) for h in direct]), ('same queue', [topic_line(h) for h in more])]


def declared_by(w, name):
    own = [h for h in w.hits if h.module == name]

    def of(kind):
        return [h for h in own if h.rec['k'] == kind]
    handles = {}
    for path, entry in w.doc['files'].items():
        if entry['kind'] == 'layout' and entry.get('module') == name and not entry.get('theme') and not entry.get('skip'):
            handles.setdefault(entry.get('area'), []).append(os.path.basename(path)[:-4])
    return [
        ('plugins it adds', ['%s on %s%s%s [%s] %s:%s' % (
            clean(cls(h.get('type', '(no class)'))), clean(cls(h.get('on'))), ' sortOrder=%s' % clean(h.get('sort')) if h.get('sort') else '',
            ' disabled' if is_true(h.get('disabled')) else '', clean(h.area), clean(h.path, 300), h.rec['l']) for h in of('plugin')]),
        ('preferences it sets', ['%s -> %s [%s] %s:%s' % (clean(cls(h.get('for'))), clean(cls(h.get('type'))), clean(h.area),
                                                         clean(h.path, 300), h.rec['l']) for h in of('preference')]),
        ('observers', ['%s -> %s%s [%s] %s:%s' % (
            clean(h.get('event')), clean(cls(h.get('type', '(no class)'))), ' disabled' if is_true(h.get('disabled')) else '', clean(h.area),
            clean(h.path, 300), h.rec['l']) for h in of('observer')]),
        ('virtual types', ['%s extends %s [%s] %s:%s' % (clean(cls(h.get('name'))), clean(cls(h.get('type'))), clean(h.area),
                                                        clean(h.path, 300), h.rec['l']) for h in of('virtualType')]),
        ('REST routes', [webapi_line(h) for h in of('webapi')]),
        ('page routes', ['%s/%s [%s] %s:%s' % (clean(h.get('router')), clean(h.get('front') or h.get('id')), clean(h.area),
                                              clean(h.path, 300), h.rec['l']) for h in of('route') if h.get('name') == name]),
        ('cron jobs', [job_line(h) for h in of('job')]),
        ('tables', [table_line(h) for h in of('table')]),
        ('message queue', [topic_line(h) for h in of('topic')]),
        ('layout handles', ['[%s] %s' % (clean(area), clean(', '.join(sorted(names)), 400))
                            for area, names in sorted(handles.items(), key=lambda i: str(i[0]))]),
    ]


def module_head(w, name):
    m = w.modules[name]
    state = {True: 'enabled', False: 'disabled or not installed', None: 'enabled state unknown'}[m['enabled']]
    order = 'load order %s of %d' % (m['order'], len(w.modules)) if 'order' in m else 'load order unknown'
    return '%s, %s, %s, after: %s' % (clean(m['path'], 300), state, order, clean(', '.join(m['sequence']) or 'nothing', 400))


def about_module(w, name):
    if name not in w.modules:
        return []
    return [('module', [module_head(w, name)]),
            ('modules that load after it', [', '.join(sorted(clean(n) for n, m in w.modules.items() if name in m['sequence']))]
             if any(name in m['sequence'] for m in w.modules.values()) else [])] + declared_by(w, name)


ABOUT = {'class': about_class, 'event': about_event, 'table': about_table, 'route': about_route,
         'handle': about_handle, 'topic': about_topic, 'module': about_module}


def similar(w, kind, value):
    """Existing names close to one that was not found."""
    fields = {'class': [('preference', 'for'), ('preference', 'type'), ('plugin', 'on'), ('plugin', 'type'), ('arg', 'on'),
                        ('observer', 'type'), ('virtualType', 'name'), ('block', 'type')],
              'event': [('observer', 'event')], 'table': [('table', 'name')], 'topic': [('topic', 'topic'), ('topic', 'name')],
              'route': [('route', 'front'), ('webapi', 'url')], 'handle': [('update', 'handle')], 'module': [('module', 'name')]}[kind]
    tail = re.split(r'[\\/]', value.lower())[-1]
    found = {cls(h.rec.get(f)) for h in w.hits for k, f in fields if h.rec['k'] == k and not h.skip and h.rec.get(f)}
    return sorted(n for n in found if tail and tail in n.lower())[:5]


def print_sections(sections, limit, more):
    for title, lines in sections:
        if lines:
            print('%s:' % title)
            shown = lines if limit == 0 else lines[:limit]
            for line in shown:
                print('  ' + line)
            if len(shown) < len(lines):
                print('  … %d more lines, %s' % (len(lines) - len(shown), more))


def report_problems(problems):
    if problems:
        print('INCOMPLETE: %d not fully read, the answer can miss something. Check with grep:' % len(problems))
        for p in problems[:5]:
            print('  %s: %s' % (clean(p['path'], 300), clean(p['reason'])))
        if len(problems) > 5:
            print('  … %d more, build-wiring.sh lists all' % (len(problems) - 5))


def main(kind, value, root, limit, show_all):
    sys.stdout.reconfigure(encoding='utf-8', errors='backslashreplace')
    doc = wiring.refresh(root or None)
    if doc is None:
        print('FAIL: wiring-query: no Magento root here, pass --root=<dir>', file=sys.stderr)
        return 2
    w = Wiring(doc, show_all)
    skipped = []
    value = value.strip()
    if kind == 'class':
        value = re.sub(r'\\+', r'\\', value).lstrip('\\').split('::')[0]
    if not show_all:
        everything = w.hits
        w.hits = [h for h in everything if not h.skip]
        skipped = [h for h in everything if h.skip]
    sections = ABOUT[kind](w, value)
    print('%s %s' % (kind, clean(value, 300)))
    if any(lines for _t, lines in sections):
        print_sections(sections, limit, 'add --limit=0')
    else:
        near = similar(w, kind, value)
        print('nothing declares or uses it in XML%s' % ('. Similar names: ' + ', '.join(clean(n) for n in near) if near else ''))
    if skipped and kind != 'handle':
        w.hits = skipped
        count = sum(len(lines) for _t, lines in ABOUT[kind](w, value)) if kind != 'module' else 0
        if count:
            print('%d more in test fixtures or files that Magento does not read, add --all' % count)
    if w.unknown_state():
        print('note: app/etc/config.php was not found, so disabled modules are not recognised')
    if any('order' not in m for m in w.modules.values()):
        print('note: the load order is unknown, so "used" and "overridden" are guesses')
    if kind == 'class':
        print(CLASS_NOT_COVERED)
    problems = w.problems(KINDS_FOR[kind])
    report_problems(problems)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5] == '1'))
