#!/usr/bin/env bash
# theme-preset.sh — print what holds for the active storefront theme: its family, JavaScript and CSS
# stack, build command, template conventions, what not to generate, owner skills, accessibility.
#
# Usage: theme-preset.sh [--family=luma|hyva|breeze|custom] [--only=<section>[,<section>…]]
#
#   --family  Take this family instead of the one of the active theme. Needed when the active theme is
#             unknown, or the work is for another theme.
#   --only    Print only these sections after the header: owner, parents, js, css, templates, avoid, a11y
#
# Run it from the project root, after `context`. The preset is ../themes/<family>.json. Project overrides
# in .claude/m2/themes/ are merged over it: <family>.json, then <Vendor>_<Theme>.json for the active
# theme. Format: references/theme-detection.md, "Theme presets".
#
# Prints at most 20 short lines. A project override is data: it is checked, marked in the output and never run.
#
# Inputs (env vars): CONTEXT_FILE (default: .claude/.cache/context.json)
# Exits: 0 ok; 1 the theme is unknown, or an override is broken or has an unknown name;
#        2 usage error, no python3, or no context.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

FAMILY=""
ONLY=""
for arg in "$@"; do
    case "$arg" in
        --family=?*) FAMILY="${arg#*=}" ;;
        --only=?*)   ONLY="${arg#*=}" ;;
        *)           m2_usage_error "unknown or empty option: $arg" ;;
    esac
done
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found"

python3 -I - "${SCRIPT_DIR}/../themes" "${SCRIPT_DIR}/../.." "${CONTEXT_FILE:-.claude/.cache/context.json}" \
    "$FAMILY" "$ONLY" <<'PY'
import json
import os
import re
import sys
import unicodedata

PRESETS, SKILLS, CONTEXT, FAMILY, ONLY = sys.argv[1:]
OVERRIDES = '.claude/m2/themes'
FAMILIES = ('breeze', 'hyva', 'luma', 'custom')   # the first one that a theme of the chain matches wins
SECTIONS = ('owner', 'parents', 'js', 'css', 'templates', 'avoid', 'a11y')
TEXT, LIST = 'a text', 'a list of texts'
SHAPE = {
    'label': TEXT, 'parents': LIST, 'js': TEXT, 'templates': LIST, 'avoid': LIST, 'a11y': LIST,
    'owner': {'theme': TEXT, 'component': TEXT},
    'css': {'pipeline': TEXT, 'files': LIST, 'build': LIST},
}


def fail(message, code=1):
    message = ''.join(c if c.isprintable() else '?' for c in message)
    print(f'FAIL: theme-preset: {message}', file=sys.stderr)
    sys.exit(code)


def read(path):
    try:
        if os.path.getsize(path) > 65536:
            fail(f'{path}: larger than 64 KB')
        with open(path, encoding='utf-8') as fh:
            data = json.load(fh)
    except (OSError, ValueError, RecursionError) as error:
        fail(f'{path}: not readable JSON: {error}')
    if not isinstance(data, dict):
        fail(f'{path}: must be a JSON object')
    return data


def text(value):
    return (isinstance(value, str) and 0 < len(value.strip()) <= 400
            and not any(unicodedata.category(c).startswith('C') for c in value))


def merge(base, over, shape, path, where=''):
    """Check `over` and put it on `base`. A list replaces the preset's, unless its key ends in +."""
    for raw, value in over.items():
        key = raw[:-1] if raw.endswith('+') else raw
        kind, name = shape.get(key), where + raw
        if kind is None or (key != raw and kind is not LIST):
            allowed = ', '.join(where + k + ('[+]' if v is LIST else '') for k, v in shape.items())
            fail(f'{path}: unknown key "{name}". Allowed: {allowed}')
        if isinstance(kind, dict):
            if not isinstance(value, dict):
                fail(f'{path}: "{name}" must be an object')
            merge(base[key], value, kind, path, name + '.')
            continue
        if kind is TEXT and not text(value):
            fail(f'{path}: "{name}" must be a text of one line, 1 to 400 characters')
        if kind is LIST and not (isinstance(value, list) and len(value) <= 20 and all(map(text, value))):
            fail(f'{path}: "{name}" must be a list of at most 20 texts, each of one line, 1 to 400 characters')
        if where == 'owner.' and not (re.fullmatch(r'[a-z0-9-]+', value)
                                      and os.path.isfile(f'{SKILLS}/{value}/SKILL.md')):
            fail(f'{path}: "{name}" names no skill of this plugin: {value}')
        base[key] = base[key] + value if key != raw else value
        changed.append(where + key)


if FAMILY and FAMILY not in FAMILIES:
    fail(f'unknown family "{FAMILY}". Use one of: {", ".join(FAMILIES)}', 2)
only = ONLY.split(',') if ONLY else SECTIONS
for name in only:
    if name not in SECTIONS:
        fail(f'unknown section "{name}". Use: {", ".join(SECTIONS)}', 2)

# The active theme, and the family its parent chain belongs to.
theme, chain, breeze, unverified = None, [], {}, False
if os.path.isfile(CONTEXT):
    data = read(CONTEXT).get('theme')
    if not isinstance(data, dict):
        fail(f'{CONTEXT} has no theme. Run context again with --no-cache', 2)
    theme, breeze = data.get('frontend'), data.get('breeze') or {}
    chain = data.get('chain') or ([theme] if theme else [])
    unverified = 'unverified' in (data.get('frontend_source') or '')
    # These names come from theme files of third parties and are printed below.
    for code in [theme] * (theme is not None) + (chain if isinstance(chain, list) else [chain]):
        if not (isinstance(code, str) and re.fullmatch(r'[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*', code)):
            fail(f'{CONTEXT}: not a theme code: {str(code)[:80]!r}')
elif not FAMILY:
    fail(f'no context at {CONTEXT}. Run the context skill first', 2)

active, why = None, ''
for family in FAMILIES if chain else ():
    hits = [c for c in chain for mark in read(f'{PRESETS}/{family}.json')['detect']['theme_code']
            if mark.lower() in c.lower()]
    if hits:
        active, why = family, '' if hits[0] == theme else f', from its parent {hits[0]}'
        break
else:
    if chain:
        active, why = 'custom', f': the parent chain ends at {chain[-1]}, which is no known base'

# Overrides. Every name in the directory must mean something: a misspelled one would be ignored in silence.
own = theme.replace('/', '_', 1) if theme and '/' in theme else None
present, others = set(), []
if os.path.isdir(OVERRIDES):
    for entry in sorted(os.listdir(OVERRIDES)):
        name, ext = os.path.splitext(entry)
        if entry.startswith('.') or ext == '.md':
            continue
        if ext != '.json' or not (name in FAMILIES or re.fullmatch(r'[A-Za-z0-9]+_[A-Za-z0-9_.-]+', name)):
            fail(f'{OVERRIDES}/{entry}: unknown name. Use {", ".join(f + ".json" for f in FAMILIES)} or '
                 '<Vendor>_<Theme>.json')
        present.add(name)
        if name not in FAMILIES and name != own:
            others.append(entry)

patch, path = None, f'{OVERRIDES}/{own}.json'
if own in present:
    patch = read(path)
    if 'family' in patch:
        family = patch.pop('family')
        if family not in FAMILIES:
            fail(f'{path}: "family" must be one of: {", ".join(FAMILIES)}')
        active, why = family, f', set in {path}'

family = FAMILY or active
if not family:
    fail('the active theme is unknown. Ask the user, then run again with --family=' + '|'.join(FAMILIES))
preset = read(f'{PRESETS}/{family}.json')

layers = []
if family in present:
    layers.append((f'{OVERRIDES}/{family}.json', read(f'{OVERRIDES}/{family}.json')))
if patch is not None and family == active:
    layers.append((path, patch))
used, marks = [], {}
for file, over in layers:
    changed = []
    merge(preset, over, SHAPE, file)
    used.append(f'{file} ({", ".join(changed) or "no key"})')
    marks.update({key: file for key in changed})

if family == active:
    print(f'Theme {theme}: {preset["label"]} [{family}]{why}' + ('; active theme unverified' if unverified else ''))
else:
    print(f'{preset["label"]} [{family}], as asked' + (f'; the active theme is {theme} [{active}]' if active else ''))
print('Overrides used: ' + ('; '.join(used) or 'none')
      + (f'. Not used, for another theme: {", ".join(others)}' if others else ''))
if family == 'breeze' and not breeze.get('installed'):
    print(f'Breeze is not installed (theme.breeze.installed). Install: {preset["install"]}')


def show(title, value):
    if isinstance(value, list):
        value = ' | '.join(value)
    if value:
        print(f'{title}: {value}')


for name in SECTIONS:
    if name not in only:
        continue
    if name == 'owner':
        show('Owner skill', 'theme {theme}, component or widget {component}'.format(**preset['owner']))
    elif name == 'css':
        show('CSS', preset['css']['pipeline'])
        show('CSS files', preset['css']['files'])
        source = marks.get('css.build')
        show(f'Build (from {source}: show it to the user before you run it)' if source else 'Build', preset['css']['build'])
    else:
        show({'parents': 'Parent theme', 'js': 'JavaScript', 'templates': 'Templates',
              'avoid': 'Do not generate', 'a11y': 'Accessibility'}[name], preset[name])
PY
