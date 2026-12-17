"""project_read.py — read composer.json, composer.lock and the theme files of a project for resolve-context.sh.

Usage: python3 -I project_read.py <command> <argument…>

  get <json file> <dot.path>                    the scalar at that path
  lock <composer.lock> <package> <dot.path>     the scalar at that path of the named package
  vendor <composer.json>                        the most frequent vendor of the required <vendor>/module-* packages;
                                                nothing when two share the first place
  has-package <composer.json> <preset.json>     "yes" when a required package starts with a `detect.packages` entry
  packages <composer.json> <preset.json>        JSON list of the required packages that do
  themes <magento root> <known theme> <preset.json> <vendor source>
                                                the frontend themes and the parent chain of the active one.
                                                <vendor source>: `host` reads <magento root>/vendor, `none` reads no
                                                vendor themes, any other value is a file with a JSON map
                                                {"<theme code>": "<parent code>"} that the runner printed.
                                                Prints five lines: the pick, the number of leaf themes, the number
                                                of themes, the chain as JSON (or null), the first ancestor whose
                                                code has a `detect.theme_code` entry.
  mounts <listing> <compose model> <service> <container root> <host root>
                                                the paths that the PHP container of a stack shares with the host:
                                                see mounts() below

Prints nothing for a value that is not there or a file that cannot be read. Always exits 0: the resolver
turns a missing value into null. It needs no PHP, so a project whose PHP is only in a container resolves
the same values as one with PHP on the host.
"""
import glob
import json
import os
import re
import sys

# Theme names come from files of third parties and are printed later. Only a plain code counts, so that text
# with a line break cannot pass as a line of our own output.
CODE = re.compile(rb'[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*')
PARENT = re.compile(rb'<parent>\s*([^<]+?)\s*</parent>')
# Matches both the single-line and the multi-line (trailing-comma) registration call.
FRONTEND = re.compile(rb'''['"]frontend/([^'"]+)['"]''')
TRIM = b' \t\n\r\0\x0b'


def _refuse(_name):
    raise ValueError('not JSON')


def load(path):
    """The JSON document, or None. A BOM, invalid UTF-8 and NaN are refused, as a strict parser does."""
    try:
        with open(path, 'rb') as fh:
            return json.loads(fh.read().decode('utf-8'), parse_constant=_refuse)
    except (OSError, ValueError, RecursionError):
        return None


def walk(value, path):
    """Follow a dot path through objects, and through lists by index. Returns (found, value)."""
    for key in path.split('.'):
        if isinstance(value, dict) and key in value:
            value = value[key]
        elif isinstance(value, list) and key.isascii() and key.isdigit() and str(int(key)) == key and int(key) < len(value):
            value = value[int(key)]
        else:
            return False, None
    return True, value


def scalar(value):
    """A scalar as text, in the form the resolver has always printed it: true is 1, false is empty."""
    if isinstance(value, bool):
        return '1' if value else ''
    if isinstance(value, float) and value.is_integer() and abs(value) < 1e15:
        return str(int(value))
    if isinstance(value, (str, int, float)):
        return str(value)
    return ''


def get(path, dotted):
    data = load(path)
    if not isinstance(data, (dict, list)):
        return ''
    found, value = walk(data, dotted)
    return scalar(value) if found else ''


def lock(path, package, dotted):
    data = load(path)
    if not isinstance(data, dict):
        return ''
    for section in ('packages', 'packages-dev'):
        entries = data.get(section)
        if isinstance(entries, dict):
            entries = list(entries.values())
        if not isinstance(entries, list):
            continue
        for entry in entries:
            if not isinstance(entry, dict) or entry.get('name', '') != package:
                continue
            found, value = walk(entry, dotted)
            if not found:
                return ''
            if isinstance(value, (str, int, float, bool)):
                return scalar(value)
    return ''


def required(path):
    """The names in `require`, in file order. None when `require` is there but is no object or list."""
    data = load(path)
    require = data.get('require') if isinstance(data, dict) else None
    if require is None:
        return []
    if isinstance(require, dict):
        return list(require)
    if isinstance(require, list):
        return [str(i) for i in range(len(require))]
    return None


def marks(preset, key):
    data = load(preset)
    found, value = walk(data, 'detect.' + key) if isinstance(data, dict) else (False, None)
    return [m for m in value if isinstance(m, str)] if found and isinstance(value, list) else None


def vendor(path):
    counts = {}
    for name in required(path) or []:
        match = re.match(r'([a-z]+)/module-', name)
        if match:
            counts[match.group(1)] = counts.get(match.group(1), 0) + 1
    ranked = sorted(counts.items(), key=lambda item: -item[1])   # stable: file order within one count
    if not ranked or (len(ranked) > 1 and ranked[0][1] == ranked[1][1]):
        return ''
    return ranked[0][0]


def matching_packages(path, preset):
    names, prefixes = required(path), marks(preset, 'packages')
    if names is None or prefixes is None:
        return None
    return [name for name in names if any(name.startswith(p) for p in prefixes)]


def has_package(path, preset):
    return 'yes' if matching_packages(path, preset) else ''


def packages(path, preset):
    names = required(path)
    if names is None:
        return ''   # the resolver puts [] in its place
    prefixes = marks(preset, 'packages') or []
    hit = [name for name in names if any(name.startswith(p) for p in prefixes)]
    # The form the resolver has always printed: no spaces, and "/" written as "\/".
    return json.dumps(hit, separators=(',', ':')).replace('/', '\\/')


def is_code(raw):
    return bool(CODE.fullmatch(raw))


def read(path):
    try:
        with open(path, 'rb') as fh:
            return fh.read()
    except OSError:
        return b''


def parent_of(xml):
    if not os.path.isfile(xml):
        return ''
    match = PARENT.search(read(xml))
    if not match:
        return ''
    parent = match.group(1).strip(TRIM)
    return parent.decode('ascii') if is_code(parent) else ''


def vendor_themes(source, root):
    """{theme code: parent} of the themes that Composer installed, from the host or from what the runner printed."""
    found = {}
    if source == 'none':
        return found
    if source != 'host':
        data = load(source)
        for code, parent in (data.items() if isinstance(data, dict) else ()):
            parent = parent if isinstance(parent, str) else ''
            if is_code(code.encode('utf-8', 'replace')):
                found.setdefault(code, parent if is_code(parent.encode('utf-8', 'replace')) else '')
        return found
    for registration in sorted(glob.glob(os.path.join(glob.escape(root), 'vendor', '*', '*', 'registration.php'))):
        content = read(registration)
        if b'componentregistrar::theme' not in content.lower():
            continue
        match = FRONTEND.search(content)
        if not match:
            continue
        code = match.group(1).strip(TRIM)
        if not is_code(code) or code.decode('ascii') in found:
            continue
        found[code.decode('ascii')] = parent_of(os.path.join(os.path.dirname(registration), 'theme.xml'))
    return found


def themes(root, known, preset, source):
    root = root.rstrip('/')
    found = {}
    for xml in sorted(glob.glob(os.path.join(glob.escape(root), 'app', 'design', 'frontend', '*', '*', 'theme.xml'))):
        folder = os.path.dirname(xml)
        code = (os.path.basename(os.path.dirname(folder)) + '/' + os.path.basename(folder)).encode('utf-8', 'replace')
        if is_code(code):
            found[code.decode('ascii')] = parent_of(xml)
    for code, parent in vendor_themes(source, root).items():
        found.setdefault(code, parent)

    # A theme something else inherits from is a base, not the storefront theme. The active theme is a LEAF of
    # the parent chain: still unverified without the database, but a far better guess than the first one.
    parents = {parent for parent in found.values() if parent}
    leaves = sorted(code for code in found if not code.lower().startswith('magento/') and code not in parents)
    pick = known if is_code(known.encode('utf-8', 'replace')) else (leaves[0] if leaves else '')

    # Walk the chain over the WHOLE map, so that an ancestor from a vendor package resolves too.
    words = [m.lower() for m in marks(preset, 'theme_code') or []]
    ancestor, current, chain = '', pick, []
    for _hop in range(10):
        if current == '' or current in chain:
            break
        chain.append(current)
        if ancestor == '' and any(word in current.lower() for word in words):
            ancestor = current
        current = found.get(current, '')
    return '\n'.join([pick, str(len(leaves)), str(len(found)),
                      json.dumps(chain, separators=(',', ':')) if chain else 'null', ancestor])


# Docker Desktop puts one of these before a host path, or replaces the path by an opaque one below
# .../docker-desktop-bind-mounts/, which says nothing about the host.
DESKTOP_PREFIXES = ('/host_mnt', '/run/desktop/mnt/host')
OPAQUE = '/docker-desktop-bind-mounts/'


def same_path(source, expected):
    """A mount source as docker reports it names this host path."""
    if not source or OPAQUE in source:
        return False
    candidates = [source]
    for prefix in DESKTOP_PREFIXES:
        if source.startswith(prefix + '/'):
            rest = source[len(prefix):]
            candidates += [rest, '/mnt' + rest]   # a Windows drive is /c/… there and /mnt/c/… in WSL
    return any(os.path.realpath(c) == expected for c in candidates)


def mounts(listing, model, service, container_root, host_root):
    """Which paths below the Magento root the PHP container shares with the host.

    <listing>: lines `Type|Source|Destination` of the running container (docker inspect), the truth about what
    is mounted. <model>: the output of `docker compose config --format json`, or a file that is not there. It
    names the real host source of each mount, which docker inspect on Docker Desktop may hide.
    A mount counts only when its source is <host root>/<the same path>: a file mounted under another name
    (nginx.conf.sample as nginx.conf) and a folder from outside the Magento root are not shared paths.
    When neither the listing nor the model names the source, the path counts if the host has it.
    Prints the JSON list on the first line (["."] for the whole root), then one path a line.
    """
    container_root = container_root.rstrip('/')
    host_root = os.path.realpath(host_root)
    wanted = {}
    data = load(model)
    found, volumes = walk(data, 'services') if isinstance(data, dict) else (False, None)
    volumes = ((volumes or {}).get(service) or {}).get('volumes') if found and isinstance(volumes, dict) else None
    known = isinstance(volumes, list)
    for volume in volumes if known else ():
        if isinstance(volume, dict) and volume.get('type') == 'bind' and isinstance(volume.get('source'), str):
            wanted[str(volume.get('target') or '').rstrip('/')] = os.path.realpath(volume['source'])
    shared = set()
    for line in read(listing).decode('utf-8', 'replace').splitlines():
        kind, _, rest = line.partition('|')
        source, _, target = rest.rpartition('|')
        target = target.rstrip('/')
        if kind != 'bind' or not (target == container_root or target.startswith(container_root + '/')):
            continue
        relative = target[len(container_root):].lstrip('/') or '.'
        expected = os.path.realpath(os.path.join(host_root, relative))
        if same_path(source.rstrip('/'), expected) or wanted.get(target) == expected:
            shared.add(relative)
        elif OPAQUE in source and not known and os.path.lexists(expected):
            shared.add(relative)
    paths = ['.'] if '.' in shared else sorted(shared)
    return '\n'.join([json.dumps(paths)] + paths)


COMMANDS = {'mounts': (mounts, 5), 'get': (get, 2), 'lock': (lock, 3), 'vendor': (vendor, 1), 'has-package': (has_package, 2),
            'packages': (packages, 2), 'themes': (themes, 4)}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS or len(argv) - 2 != COMMANDS[argv[1]][1]:
        print('FAIL: project_read: usage: project_read.py <%s> <argument…>' % '|'.join(COMMANDS), file=sys.stderr)
        return 2
    try:
        text = COMMANDS[argv[1]][0](*argv[2:])
    except Exception:   # a file of a third party never stops the resolver
        text = ''
    sys.stdout.write(text)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
