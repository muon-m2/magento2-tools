"""scan_walk.py — the file walk of the scanners: one rule for what they skip.

Used by a11y-audit, i18n, marketplace and security. Standard library only. Start it as `python3 -I -B`.

What is skipped is decided by the place inside the target, never by the path to it: the target may be a
package below vendor/, a module named Test, or lie below a directory of that name. What is left out
although it could hold findings is named on stderr: a scan that skipped it must not read as clean.
"""
import os
import sys

THIRD_PARTY = ('vendor', 'node_modules', '.git')
GENERATED = ('var', 'generated', 'pub/static')
SHOWN = 10


def say(level, tool, text, paths):
    """One line for all paths. Names come from the project: they may not control the terminal."""
    if paths:
        more = f' and {len(paths) - SHOWN} more' if len(paths) > SHOWN else ''
        line = f"{level}: {tool}: {text}: {', '.join(paths[:SHOWN])}{more}"
        print(''.join(c if c.isprintable() else '?' for c in line), file=sys.stderr)


def is_module(directory):
    return (os.path.isfile(os.path.join(directory, 'registration.php'))
            or os.path.isfile(os.path.join(directory, 'etc', 'module.xml')))


def is_test_root(parent, name, target):
    """The test code of a module. Controller/Adminhtml/Test/ holds production classes, and a module may
    itself be named Test."""
    return (name in ('Test', 'test') and not is_module(os.path.join(parent, name))
            and (os.path.normpath(parent) == os.path.normpath(target) or is_module(parent)))


def is_generated(parent, name):
    """var/, generated/ and pub/static/ of a Magento root. A module may have directories of these names."""
    parent = os.path.abspath(parent)
    if name == 'static' and os.path.basename(parent) == 'pub':
        parent, name = os.path.dirname(parent), 'pub/static'
    return name in GENERATED and (os.path.isdir(os.path.join(parent, 'app', 'etc'))
                                  or os.path.isfile(os.path.join(parent, 'bin', 'magento')))


def walk(top, tool, target=None, skip=THIRD_PARTY, tests=True):
    """Yield (directory, file names) below top. tests=False leaves out the test code of modules, below
    `target` too when it has no registration.php."""
    target = top if target is None else target
    real_top = os.path.realpath(top)
    left_out, links, failed = [], [], []
    for directory, dirs, files in os.walk(top, onerror=lambda e: failed.append(str(e.filename))):
        keep = []
        for name in sorted(dirs):
            path = os.path.join(directory, name)
            if name in skip or is_generated(directory, name):
                if name != '.git':
                    left_out.append(path)
            elif os.path.islink(path):
                # A link to a place that this walk reaches anyway leaves nothing out.
                inside = os.path.relpath(os.path.realpath(path), real_top).split(os.sep)
                if inside[0] == '..' or set(inside) & set(skip):
                    links.append(path)
            elif tests or not is_test_root(directory, name, target):
                keep.append(name)
        dirs[:] = keep
        yield directory, sorted(files)
    say('INFO', tool, 'left out, third-party or generated code', left_out)
    say('WARN', tool, 'NOT scanned, these are links. Scan the directories they point to', links)
    say('WARN', tool, 'NOT scanned, no access', failed)


def name_links(top, tool):
    """For a scanner of somebody else that does not follow links, neither to directories nor to files."""
    links = []
    for directory, dirs, files in os.walk(top):
        dirs[:] = [d for d in sorted(dirs) if d not in THIRD_PARTY and not is_generated(directory, d)]
        links += [os.path.join(directory, n) for n in dirs + sorted(files) if os.path.islink(os.path.join(directory, n))]
    say('WARN', tool, 'NOT scanned, these are links. Scan what they point to', links)
