#!/usr/bin/env bash
# explain-rule.sh — explain the rule behind a finding: what it asks, why, a compliant example, who fixes it.
#
# Usage:
#   explain-rule.sh <id>              print the explanation
#   explain-rule.sh --list [prefix]   one line per entry: id, title, and the ids it covers
#
# <id> comes from the finding: {skill}/{category}/{subcategory}, or {skill}/{category} when it has no
# subcategory. {skill} is the skill of the report, in an `audit` report the `dimension` of the finding.
# A rule id alone works when only one skill uses it: SI-07, AR2, M3, Magento2.Security.Superglobal.
# The `id` field of a finding is a running number, not a rule.
#
# Texts: skills/context/rules/{skill}.json. Owner: skills/context/references/fix-routing.md. A rule of
# an external tool without a text here is answered with the tool that owns it. Reads local files only.
#
# Exits: 0 explained or listed; 1 unknown id, the nearest ids are on stderr; 2 usage or environment error.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

MODE=explain
if [ "${1:-}" = "--list" ]; then
    MODE=list
    shift
    [ "$#" -le 1 ] || m2_usage_error "--list takes one prefix"
else
    [ "$#" -eq 1 ] && [ -n "$1" ] || m2_usage_error "give one rule id, or --list [prefix]"
fi
case "${1:-}" in -*) m2_usage_error "unknown argument '$1'" ;; esac
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found"

# An entry of rules/{skill}.json: id, title, rule, why, examples [{file, code: [lines]}]. `covers` lists the
# ids below a category that share its text, each with its own rule; the first id is the one in the
# findings, the others are its names in the checklists. `tool` names the external tool that reports it.
# `same_as` takes the text of another entry. tests/test-rule-catalog.sh checks all of it.
python3 -I - "${SCRIPT_DIR}/.." "$MODE" "${1:-}" <<'PY'
import difflib
import glob
import json
import os
import re
import sys

base, mode, query = sys.argv[1:4]
query = query.strip().strip('/')


def stop(code, message):
    print(f'FAIL: explain-rule: {message}', file=sys.stderr)
    sys.exit(code)


entries, rules = {}, {}     # rules: every id, lower case -> (id, entry, covered rule or None)
try:
    for path in sorted(glob.glob(os.path.join(base, 'rules', '*.json'))):
        with open(path, encoding='utf-8') as fh:
            for entry in json.load(fh):
                entries[entry['id']] = entry
    with open(os.path.join(base, 'references', 'fix-routing.md'), encoding='utf-8') as fh:
        matrix = fh.read().partition('<!-- BEGIN ROUTING TABLE')[2].partition('<!-- END ROUTING TABLE')[0]
except (OSError, ValueError, KeyError) as exc:
    stop(2, f'cannot read the catalog: {exc}')
if not entries or not matrix:
    stop(2, 'the rule catalog or the routing table is missing')

for rid, entry in entries.items():
    rules[rid.lower()] = (rid, entry, None)
    category = '/'.join(rid.split('/')[:2])
    for cover in entry.get('covers', []):
        for one in cover['ids']:
            rules[f'{category}/{one}'.lower()] = (f"{category}/{cover['ids'][0]}", entry, cover)


def category_of(rid):
    return '/'.join(rid.split('/')[:2])


def owner(rid):
    """The rows of the routing table for this rule, up to the first one without a condition."""
    producer, category, sub = (rid.split('/') + ['*'])[:3]
    conditional = []
    for line in matrix.splitlines():
        row = line.split('\t')
        if len(row) != 6 or row[0] != producer or row[1] != category or row[2] not in ('*', sub):
            continue
        who = f'{row[4]} ({row[5]})'
        if row[3] == '-':
            break
        conditional.append(f"{who} when {row[3].replace('~', ' matches ', 1).replace('sev>=', 'severity >= ')}")
    else:
        return 'not routed, fix-routing.md has no row for it'
    note = '. A person does this, no skill runs it' if row[5] == 'manual' else ''
    note = {'inline': '. remediate edits the file itself', 'none': '. For information only'}.get(row[4], note)
    return '; '.join([who + note] + conditional)


TOOLS = {
    'phpcs': 'It is a sniff of PHP_CodeSniffer. Its own text: vendor/bin/phpcs --generator=Text --standard=Magento2 --sniffs={sniff}',
    'phpmd': 'It is a rule of PHP Mess Detector. Its own text: https://phpmd.org/rules/',
    'phpstan': 'It is an error of PHPStan. Its own text: https://phpstan.org/error-identifiers/, the identifier is in the PHPStan output',
    'rector': 'It is a rule of Rector. Its own text: https://getrector.com/find-rule, search for the class in the title of the finding',
}


def foreign(tool, category, name):
    print(f'{category}/{name}')
    print(f"The catalog has no text for it. {TOOLS[tool].format(sniff='.'.join(name.split('.')[:3]))}")
    print(f'Fixed by: {owner(category)}')
    sys.exit(0)


def show(rid, entry, cover, shown=None, note=''):   # rid decides the owner, shown is what the heading says
    text = entries[entry['same_as']] if 'same_as' in entry else entry
    doc_ids = f" ({', '.join(cover['ids'][1:])})" if cover and len(cover['ids']) > 1 else ''
    print(f"{shown or rid}{doc_ids} — {text['title']}")
    if note:
        print(note)
    print(f"Rule: {cover['rule'] if cover else text['rule']}")
    if not cover:
        for one in text.get('covers', []):
            print(f"  {', '.join(one['ids'])}: {one['rule']}")
    print(f"Why: {(cover or {}).get('why') or text['why']}")
    tool = text.get('tool')
    if tool:
        print(f'Reported by: {tool}')
    print(f'Fixed by: {owner(rid)}')
    for example in text['examples']:
        print(f"Example ({example['file']}):")
        print('\n'.join('  ' + line if line else '' for line in example['code']))
    sys.exit(0)


def listing(prefix):
    low = prefix.lower()
    return [(rid, e) for rid, e in sorted(entries.items())
            if not low or rid.lower() == low or rid.lower().startswith(low + '/')]


def print_listing(found):
    for rid, entry in found:
        text = entries[entry['same_as']] if 'same_as' in entry else entry
        covers = [i for c in entry.get('covers', []) for i in c['ids']]
        print(f"{rid}\t{text['title']}" + (f"\t[{' '.join(covers)}]" if covers else ''))
    sys.exit(0)


if mode == 'list':
    print_listing(listing(query) or stop(1, f"no rule id starts with '{query}'"))

low = query.lower()
if low in rules:
    show(*rules[low])

# One finding of a report, not a rule: "marketplace-0004", "review-2026-05-23-001"
if re.fullmatch(r'[a-z0-9-]+-\d{3,4}', low):
    stop(1, f"'{query}' is the number of one finding, not a rule. Look the finding up in its report and pass "
            'its {skill}/{category}/{subcategory}')

parts = query.split('/')
category = category_of(low)

# A sniff code, alone or behind a category that phpcs reports. A finding adds the error code: cut it off.
tool = entries[category].get('tool') if len(parts) == 3 and category in entries else None
if len(parts) == 3 and category in entries and 'same_as' in entries[category]:
    tool = entries[entries[category]['same_as']].get('tool')
if len(parts) == 1 and re.fullmatch(r'[A-Z]\w*(\.\w+){1,3}', query):
    tool, category = 'phpcs', 'lint/style'
if tool:
    name = parts[-1]
    segments = name.lower().split('.')
    for n in range(len(segments), 1, -1):
        hit = rules.get('lint/style/' + '.'.join(segments[:n]))
        if hit and tool == 'phpcs':
            show(category, hit[1], None, f'{category}/{name}')
    if name.lower() == tool:
        show(category, entries[category], None)
    foreign(tool, category, name)

# A rule id alone, or behind its skill: SI-07, marketplace/M3
tail = [v for k, v in rules.items()
        if (len(parts) == 1 and k.count('/') == 2 and k.endswith('/' + low))
        or (len(parts) == 2 and k.startswith(parts[0].lower() + '/') and k.count('/') == 2 and k.endswith('/' + parts[1].lower()))]
if len(tail) == 1:
    show(*tail[0])
if tail:
    stop(1, f"'{query}' is used more than once, pass one of these:\n  "
         + '\n  '.join(f"{rid} — {cover['rule'] if cover else entry['title']}" for rid, entry, cover in tail)
         + f"\n  or with its skill: {', '.join(rid.split('/')[0] + '/' + query for rid, _, _ in tail)}")

found = listing(query)
if found:
    print_listing(found)


def nearest(cutoff):
    names = {}
    for key, (rid, _, _) in rules.items():
        names.setdefault(key, rid if key == rid.lower() else key)
        names.setdefault(key.rsplit('/', 1)[1], names[key])
    hits = difflib.get_close_matches(low, names, n=12, cutoff=cutoff)
    return list(dict.fromkeys(names[h] for h in hits))[:5]


# Reviewers name subcategories freely. Another skill may have the text (review/security/csrf), else the
# text of the category still holds.
if len(parts) == 3 and category in entries:
    for other in ('security', 'perf-audit', 'a11y-audit'):
        hit = entries.get(f"{other}/{low.split('/')[2]}")
        if hit:
            show(category, hit, None, query)
    near = [n for n in nearest(0.85) if n.startswith(category + '/')]
    show(category, entries[category], None, None,
         f"The catalog has no text of its own for '{parts[2]}', this is its category."
         + (f" Did you mean {' or '.join(near)}?" if near else ''))

near = nearest(0.55)
stop(1, f"no rule '{query}'. " + ('Nearest: ' + ', '.join(near) + '. ' if near else '') + 'All ids: explain-rule.sh --list')
PY
