"""task_brief.py — one page about a module for a subagent. Started by task-brief.sh."""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wiring  # noqa: E402
import wiring_query as q  # noqa: E402
from wiring import cls  # noqa: E402
from wiring_query import clean  # noqa: E402

ROWS = 8
MAX_PHP = 30000
GENERATED = re.compile(r'(Factory|\\Proxy|\\Interceptor|Extension|ExtensionInterface|ExtensionInterfaceFactory|SearchResults)$')
METHOD = re.compile(r'^[ \t]*(?:(?:final|abstract|static)\s+)*public\s+(?:(?:static|final|abstract)\s+)*function\s+&?(\w+)', re.M)
CLASS = re.compile(r'^[ \t]*(?:(?:final|abstract|readonly)\s+)*(class|interface|trait|enum)\s+(\w+)([^{;]*)', re.M)
NAMESPACE = re.compile(r'^\s*namespace\s+([\w\\]+)\s*;', re.M)


def read_text(path):
    try:
        return wiring.read_bytes(path)[0].decode('utf-8', 'replace')
    except wiring.Unreadable:
        return ''


def read_composer(path):
    try:
        doc = json.loads(read_text(path) or 'null')
    except (ValueError, RecursionError):
        doc = None
    return doc if isinstance(doc, dict) else {}


def line_of(text, pos):
    return text.count('\n', 0, pos) + 1


def package_dir(path):
    """The directory of the module, or the one above it for packages that keep the module in src/."""
    if not os.path.exists(os.path.join(path, 'composer.json')) and os.path.basename(path) == 'src':
        return os.path.dirname(path)
    return path


def module_files(path):
    out = []
    for directory, dirs, names in os.walk(path):
        dirs[:] = sorted(d for d in dirs if d not in wiring.PRUNE and d != 'vendor')
        out += [os.path.relpath(os.path.join(directory, n), path) for n in sorted(names)]
    return out


def is_test(rel):
    return bool(wiring.TEST_DIRS & set(rel.split(os.sep)[:-1]))


class Brief:
    def __init__(self, w, name):
        self.w, self.name = w, name
        self.path = w.modules[name]['path']
        self.files = module_files(self.path)
        self.composer = read_composer(os.path.join(package_dir(self.path), 'composer.json'))
        autoload = self.composer.get('autoload')
        psr4 = autoload.get('psr-4') if isinstance(autoload, dict) else None
        self.spaces = {name.replace('_', '\\', 1) + '\\': self.path}
        if isinstance(psr4, dict):
            declared = {ns: os.path.normpath(os.path.join(package_dir(self.path), d)) for ns, d in psr4.items()
                        if isinstance(d, str) and ns.endswith('\\')}
            self.spaces = declared or self.spaces
        self.own = [h for h in w.hits if h.module == name]
        self.foreign = [h for h in w.hits if h.module != name]
        # The first module in load order that declares columns created the table, the others change it.
        self.table_owner = {}
        for h in w.hits:
            if h.rec['k'] == 'table' and h.get('columns'):
                self.table_owner.setdefault(h.get('name'), h.module)

    def owns(self, class_name):
        return any((cls(class_name) or '').startswith(ns) for ns in self.spaces)

    def file_of(self, class_name):
        """The PHP file that PSR-4 expects for a class of this module."""
        name = re.sub(r'::.*', '', cls(class_name) or '')
        for ns, directory in self.spaces.items():
            if name.startswith(ns):
                return os.path.join(directory, *name[len(ns):].split('\\')) + '.php'
        return None

    # --- sections ------------------------------------------------------------------------------------

    def file_lines(self):
        groups = {'PHP': 0, 'tests': 0, 'XML': 0, 'templates': 0, 'JS': 0, 'styles': 0, 'other': 0}
        kinds = {'.php': 'PHP', '.xml': 'XML', '.phtml': 'templates', '.html': 'templates', '.js': 'JS', '.less': 'styles',
                 '.css': 'styles'}
        by_dir = {}
        for rel in self.files:
            kind = 'tests' if is_test(rel) else kinds.get(os.path.splitext(rel)[1], 'other')
            groups[kind] += 1
            if kind == 'PHP' and rel != 'registration.php':
                by_dir.setdefault(os.path.dirname(rel) or '.', []).append(os.path.basename(rel)[:-4])
        lines = [', '.join('%d %s' % (n, k) for k, n in groups.items() if n)]
        lines += ['%s/: %s%s' % (clean(d), clean(', '.join(names[:12]), 400), ' … %d more' % (len(names) - 12) if len(names) > 12 else '')
                  for d, names in sorted(by_dir.items())]
        config = [rel for rel in self.files if rel.startswith('etc' + os.sep) and rel.endswith('.xml')]
        return lines + (['etc/: ' + clean(', '.join(c[4:] for c in config), 500)] if config else [])

    def touched_by_others(self):
        lines = []
        tables = {name for name, module in self.table_owner.items() if module == self.name}
        for h in self.foreign:
            kind = h.rec['k']
            if kind == 'plugin' and self.owns(h.get('on')):
                lines.append('plugin %s on %s%s [%s] %s' % (clean(cls(h.get('type', '(no class)'))), clean(cls(h.get('on'))),
                                                            ' disabled' if q.is_true(h.get('disabled')) else '', clean(h.area), h.where))
            elif kind == 'preference' and self.owns(h.get('for')):
                lines.append('preference %s -> %s [%s] %s' % (clean(cls(h.get('for'))), clean(cls(h.get('type'))), clean(h.area), h.where))
            elif kind == 'arg' and self.owns(h.get('on')):
                lines.append('argument $%s of %s [%s] %s' % (clean(h.get('name')), clean(cls(h.get('on'))), clean(h.area), h.where))
            elif kind == 'table' and h.get('name') in tables:
                lines.append('table ' + q.table_line(h))
            elif kind == 'foreignKey' and h.get('ref') in tables:
                lines.append('foreign key %s.%s -> %s %s' % (clean(h.get('name')), clean(h.get('column')), clean(h.get('ref')), h.where))
        return lines

    def dependents(self):
        """(lines, what was not looked at)."""
        lines = []
        after = sorted(n for n, m in self.w.modules.items() if self.name in m['sequence'])
        if after:
            lines.append('load after it (module.xml): ' + clean(', '.join(after), 400))
        package = self.composer.get('name')
        requires, uses, note, budget = [], {}, '', MAX_PHP
        needles = [ns.encode() for ns in self.spaces] + [ns.replace('\\', '\\\\').encode() for ns in self.spaces]
        for other, m in sorted(self.w.modules.items()):
            if other == self.name:
                continue
            needed = read_composer(os.path.join(package_dir(m['path']), 'composer.json')).get('require')
            if isinstance(needed, dict) and package in needed:
                requires.append(other)
            if other.startswith('Magento_'):
                note = 'PHP of Magento_* modules was not searched'
                continue
            for rel in module_files(m['path']):
                if rel.endswith(('.php', '.phtml')) and budget > 0:
                    budget -= 1
                    try:
                        data = wiring.read_bytes(os.path.join(m['path'], rel))[0]
                    except wiring.Unreadable:
                        continue
                    if any(n in data for n in needles):
                        uses.setdefault(other, []).append(os.path.join(m['path'], rel))
        if requires:
            lines.append('require it (composer.json): ' + clean(', '.join(requires), 400))
        lines += ['PHP of %s names its classes in %d files, e.g. %s' % (clean(o), len(f), clean(f[0], 300)) for o, f in sorted(uses.items())]
        if budget <= 0:
            note = 'the PHP search stopped after %d files' % MAX_PHP
        return lines, note

    def before(self, name):
        """Every module that <sequence> puts before this one."""
        seen, todo = set(), [name]
        while todo:
            for n in self.w.modules.get(todo.pop(), {}).get('sequence', []):
                if n not in seen:
                    seen.add(n)
                    todo.append(n)
        return seen

    def risks(self):
        out = []
        m = self.w.modules[self.name]
        if m['enabled'] is False:
            out.append('the module is disabled or not installed, none of its wiring is active')
        earlier = self.before(self.name)
        virtual = {cls(h.get('name')) for h in self.w.hits if h.rec['k'] == 'virtualType'}
        for h in self.own:
            at = '%s:%s' % (clean(h.path, 300), h.rec['l'])
            kind, target, impl = h.rec['k'], cls(h.get('on') or h.get('for')), cls(h.get('type'))
            if kind == 'preference' and not self.owns(target):
                same = [o for o in self.w.find('preference', **{'for': target}) if o.area == h.area]
                winner = q.preference_winners(same).get(h.area)
                out.append('replaces %s in the whole [%s] area%s %s' % (clean(target), clean(h.area), '' if winner is None
                           or winner.module == self.name else ', but %s overrides that' % clean(winner.module or 'app/etc'), at))
                # Magento puts its own modules first, so only the order among the others can be open.
                rivals = sorted({o.module for o in same if o.enabled and o.module in self.w.modules and o.module != self.name
                                 and 'Magento_' not in o.module and 'Magento_' not in self.name})
                open_order = [r for r in rivals if r not in earlier and self.name not in self.before(r)]
                if open_order:
                    out.append('no <sequence> fixes the order with %s, which sets the same preference %s'
                               % (clean(', '.join(open_order)), at))
            if kind == 'plugin' and impl and self.owns(impl) and not q.is_true(h.get('disabled')):
                source = read_text(self.file_of(impl) or '')
                for match in re.finditer(r'function\s+(around\w+)', source):
                    out.append('around plugin %s::%s on %s %s:%d' % (clean(impl), clean(match.group(1)), clean(target),
                                                                     clean(self.file_of(impl), 300), line_of(source, match.start())))
            if kind == 'table' and self.table_owner.get(h.get('name')) not in (None, self.name):
                out.append('changes table %s of %s %s' % (clean(h.get('name')), clean(self.table_owner[h.get('name')]), at))
            if kind in ('plugin', 'preference', 'observer', 'job', 'webapi', 'block') and impl and self.owns(impl) \
                    and impl not in virtual and not GENERATED.search(impl) and not os.path.exists(self.file_of(impl)):
                out.append('%s names %s, but %s does not exist %s' % (kind, clean(impl), clean(self.file_of(impl), 300), at))
        if not any(is_test(rel) and rel.endswith('Test.php') for rel in self.files):
            out.append('the module has no PHP tests')
        return out

    # --- one class -------------------------------------------------------------------------------------

    def locate(self, wanted):
        wanted = re.sub(r'\\+', r'\\', wanted).lstrip('\\')
        path = self.file_of(wanted)
        if path and os.path.isfile(path):
            return path
        tail = wanted.replace('\\', os.sep)
        tail = tail if tail.endswith('.php') else tail + '.php'
        hits = [rel for rel in self.files if rel == tail or rel.endswith(os.sep + tail)]
        exact = [rel for rel in hits if not is_test(rel)]
        if len(exact) == 1:
            return os.path.join(self.path, exact[0])
        return [os.path.join(self.path, rel) for rel in exact]

    def class_lines(self, wanted):
        path = self.locate(wanted)
        if isinstance(path, list):
            print('\n## %s\n%s' % (clean(wanted), 'several files: ' + clean(', '.join(path), 600) if path else 'no such class in this module'))
            return
        source = read_text(path)
        space, decl = NAMESPACE.search(source), CLASS.search(source)
        name = '%s\\%s' % (space.group(1), decl.group(2)) if space and decl else wanted
        head = re.sub(r'\s+', ' ', decl.group(3)).strip() if decl else ''
        print('\n## %s\n%s:%d %s' % (clean(name), clean(path, 300), line_of(source, decl.start()) if decl else 1,
                                    clean(head, 300)))
        methods = ['%s:%d' % (m.group(1), line_of(source, m.start(1))) for m in METHOD.finditer(source)]
        print('public methods: ' + clean(', '.join(methods) or 'none', 600))
        short = os.path.basename(path)[:-4]
        tests = [rel for rel in self.files if is_test(rel) and os.path.basename(rel) == short + 'Test.php']
        print('tests: ' + clean(', '.join(tests) or 'none named %sTest.php' % short, 300))
        q.print_sections(q.about_class(self.w, name), ROWS, "wiring-query.sh --class='%s' --limit=0" % clean(name))


def section(title, lines, more):
    print('\n## %s' % title)
    for line in lines[:ROWS * 2] or ['none found']:
        print(line)
    if len(lines) > ROWS * 2:
        print('… %d more%s' % (len(lines) - ROWS * 2, more))


def main(target, classes, root):
    sys.stdout.reconfigure(encoding='utf-8', errors='backslashreplace')
    doc = wiring.refresh(root or None)
    if doc is None:
        print('FAIL: task-brief: no Magento root here, pass --root=<dir>', file=sys.stderr)
        return 2
    w = q.Wiring(doc)
    w.hits = [h for h in w.hits if not h.skip]
    name = target
    if name not in w.modules:
        real = os.path.realpath(target)
        name = next((n for n, m in w.modules.items() if os.path.realpath(m['path']) == real), None) if os.path.isdir(target) else None
    if name is None:
        near = [n for n in sorted(w.modules) if target.split('_')[-1].lower() in n.lower()][:5]
        print('FAIL: task-brief: module %s not found%s' % (clean(target), ', similar: ' + ', '.join(near) if near else ''),
              file=sys.stderr)
        return 2
    b = Brief(w, name)
    print('# %s\n%s' % (clean(name), q.module_head(w, name)))
    if b.composer.get('name'):
        print('composer: %s %s' % (clean(b.composer['name']), clean(b.composer.get('version') or '')))
    section('Files', b.file_lines(), ', list the directory')
    print('\n## Extension points it adds')
    q.print_sections(q.declared_by(w, name), ROWS, 'wiring-query.sh --module=%s --limit=0' % clean(name))
    section('Extended by other modules', b.touched_by_others(), ', wiring-query.sh --class=<one of them>')
    lines, note = b.dependents()
    section('Who depends on it', lines + (['not complete: ' + note] if note else []), '')
    section('Known risks', b.risks(), '')
    for wanted in classes:
        b.class_lines(wanted)
    print('\nnot covered: plugins on parent classes and interfaces, class names built at run time, code quality')
    problems = w.problems()
    q.report_problems(problems)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[2], sys.argv[3:], sys.argv[1]))
