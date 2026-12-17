"""threshold.py — does a saved findings document stay below a severity? Started by check-threshold.sh."""
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import closure  # noqa: E402
import history  # noqa: E402
from closure import clean  # noqa: E402

RANK = {'info': 0, 'low': 1, 'medium': 2, 'high': 3, 'critical': 4}
# The dimensions that `audit` always runs (references/dimensions.md).
ALWAYS = 'review,security,perf-audit,lint'
SHOWN = 20


def rank(finding):
    """An unknown severity counts as the highest: it must not slip below the threshold."""
    return RANK.get(finding.get('severity'), 4)


def message(error):
    lines = [x for x in str(error.get('stderr') or '').splitlines() if x.strip()]
    worst = next((x for x in lines if not x.startswith(('INFO:', 'SKIP:'))), lines[0] if lines else 'no message')
    name = error.get('scanner') or '?'
    owner = error.get('dimension')
    return clean(f'{name}{f" ({owner})" if owner and owner != name else ""}: {worst}')


def gaps(doc, required):
    """(what makes the result unknown, what did not run but is no failure)"""
    unknown, left_out = [], []
    for error in closure.errors_of(doc):
        if error.get('scanner') != 'emit-sarif':
            (unknown if closure.is_failure(error) else left_out).append(message(error))
    for tool, status in sorted((doc.get('tools') or {}).items()):
        if status == 'degraded':
            unknown.append(clean(f'{tool}: its result cannot be trusted'))
        elif status in closure.BAD_STATUS:
            left_out.append(clean(f'{tool}: {status}'))
    for item in doc.get('skipped') or []:
        if isinstance(item, dict):
            left_out.append(clean(f'{item.get("check")}: {item.get("reason") or "no reason given"}'))
    ran = closure.dimensions_run(doc) or set()
    missing = [d for d in required if d not in ran]
    if doc.get('skill') == 'audit' and not ran:
        unknown.append('the report does not say which dimensions ran')
    elif missing:
        unknown.append('no result from ' + ', '.join(clean(d, 40) for d in missing))
    return unknown, left_out


def only_new(doc, base):
    """The findings that the baseline does not have, or has with a lower severity."""
    known = collections.defaultdict(list)
    for f in base.get('findings') or []:
        known[closure.fingerprint(f, base)].append(rank(f))
    result = []
    for f in doc.get('findings') or []:
        # Two equal findings in one file share a fingerprint, so each known one covers one finding.
        ranks = known.get(closure.fingerprint(f, doc))
        if not ranks or rank(f) > max(ranks):
            result.append(f)
        if ranks:
            ranks.remove(max(ranks))
    return result


def main(argv):
    path, level, new_only, baseline, required, root = argv
    try:
        doc = closure.load(path)
        if not isinstance(doc.get('findings'), list) or not all(isinstance(f, dict) for f in doc['findings']):
            raise closure.Unsupported(f'{path} has no list of findings')
    except closure.Unsupported as exc:
        print(f'AUDIT GATE: UNKNOWN (exit 3): {clean(exc, 400)}')
        return 3

    if required == 'default':
        required = ALWAYS if doc.get('skill') == 'audit' else ''
    unknown, left_out = gaps(doc, [d for d in required.split(',') if d])

    notes, candidates, kind = [], doc['findings'], ''
    if new_only == '1':
        kind = 'new '
        if not baseline:
            found = history.last(root, *closure.target_of(doc), path)
            baseline = found[0] if found else ''
        if baseline:
            try:
                base = closure.load(baseline)
            except closure.Unsupported as exc:
                print(f'AUDIT GATE: UNKNOWN (exit 3): baseline: {clean(exc, 400)}')
                return 3
            if closure.target_of(base) != closure.target_of(doc):
                print(f'FAIL: check-threshold: the baseline {baseline} is about another target', file=sys.stderr)
                return 2
            notes.append(f'Compared with {clean(baseline, 300)}')
            notes += [f'Not comparable: {n}' for n in closure.describe(closure.compare(base, doc)['comparison'])]
            candidates = only_new(doc, base)
        else:
            notes.append('No earlier audit found, so every finding counts as new')

    waived = closure.waived_from_env()
    matching = [f for f in candidates if rank(f) >= RANK[level]]
    counted = [f for f in matching if not (waived and closure.fingerprint(f, doc) in waived)]
    if len(counted) < len(matching):
        notes.append(f'{len(matching) - len(counted)} finding(s) not counted: waived in the waivers file')

    if counted:
        result, code = 'FAIL', 1
    elif unknown:
        result, code = 'UNKNOWN', 3
    else:
        result, code = 'PASS', 0
    reason = f'{len(counted)} {kind}finding(s) at {level} or above'
    if unknown:
        reason += f', and {len(unknown)} check(s) failed or gave no result'
    lines = [f'AUDIT GATE: {result} (exit {code}): {reason}']
    for f in sorted(counted, key=rank, reverse=True)[:SHOWN]:
        ev = (f.get('evidence') or [{}])[0]
        lines.append(clean(f'- {f.get("severity")}: {f.get("title")} ({ev.get("file")}:{ev.get("line")})', 300))
    if len(counted) > SHOWN:
        lines.append(f'- and {len(counted) - SHOWN} more')
    for prefix, items in (('FAILED CHECK', unknown), ('NOT CHECKED', left_out), ('NOTE', notes)):
        lines += [f'{prefix}: {item}' for item in items]
    # Printed at the end, so that a malformed finding cannot leave half an answer.
    print('\n'.join(lines))
    return code


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except (AttributeError, IndexError, KeyError, OSError, TypeError, ValueError) as exc:
        # A crash would exit 1, which means "findings".
        print(f'AUDIT GATE: UNKNOWN (exit 3): the report is malformed: {clean(repr(exc))}')
        sys.exit(3)
