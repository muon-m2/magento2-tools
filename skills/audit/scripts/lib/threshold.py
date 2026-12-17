"""threshold.py — does a saved findings document stay below a severity? Started by check-threshold.sh."""
import collections
import glob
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


def beyond(doc, base):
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


def newest_in(directory):
    """(path of the newest audit, files that could be a newer one but cannot be read)"""
    audits, broken = [], []
    for path in sorted(glob.glob(os.path.join(glob.escape(directory), '*.json'))):
        try:
            doc = closure.load(path)
            if not doc.get('outputKind'):
                raise closure.Unsupported(f'{path} does not say what it is')
            if doc['outputKind'] != 'audit':
                continue
            if not doc.get('runAt'):
                raise closure.Unsupported(f'{path} has no date')
        except closure.Unsupported as exc:
            broken.append(clean(exc, 400))
            continue
        audits.append((history.age(doc, path), path, closure.target_of(doc)))
    if broken:
        return None, broken
    if not audits:
        raise Usage(f'no audit report in {directory}')
    if len({target for _age, _path, target in audits}) > 1:
        raise Usage(f'{directory} holds audits of several targets, name one file')
    return max(audits)[1], []


class Usage(Exception):
    """The call is wrong: exit 2."""


def named(path, doc):
    return f'{clean(path, 400)}, run {clean(doc.get("runAt") or "date unknown", 40)}'


def describe(f):
    ev = (f.get('evidence') or [{}])[0]
    return f'{f.get("severity")}: {f.get("title")} ({ev.get("file")}:{ev.get("line")})'


def listing(prefix, findings):
    lines = [clean(f'- {prefix}{describe(f)}', 300) for f in sorted(findings, key=rank, reverse=True)[:SHOWN]]
    if len(findings) > SHOWN:
        lines.append(f'- and {len(findings) - SHOWN} more')
    return lines


def unknown_report(report, reasons):
    print(f'AUDIT GATE: UNKNOWN (exit 3): {reasons[0]}')
    print(f'REPORT: {report}')
    for reason in reasons[1:]:
        print(f'FAILED CHECK: {reason}')
    return 3


def judge(path, level, baseline, required):
    if os.path.isdir(path):
        directory = path
        path, broken = newest_in(directory)
        if broken:
            return unknown_report(f'none in {clean(directory, 400)}, run date unknown: a file that cannot be read may be '
                                  'the newest', broken)
    report = f'{clean(path, 400)}, run date unknown'
    try:
        doc = closure.load(path)
        report = named(path, doc)
        if not isinstance(doc.get('findings'), list) or not all(isinstance(f, dict) for f in doc['findings']):
            raise closure.Unsupported(f'{path} has no list of findings')
        return verdict(path, doc, report, level, baseline, required)
    except closure.Unsupported as exc:
        return unknown_report(report, [clean(exc, 400)])
    except (AttributeError, IndexError, KeyError, OSError, TypeError, ValueError) as exc:
        # A crash would exit 1, which means "findings".
        return unknown_report(report, [f'the report is malformed: {clean(repr(exc))}'])


def verdict(path, doc, report, level, baseline, required):
    if required == 'default':
        required = ALWAYS if doc.get('skill') == 'audit' else ''
    unknown, left_out = gaps(doc, [d for d in required.split(',') if d])

    waived = closure.waived_from_env()
    matching = [f for f in doc['findings'] if rank(f) >= RANK[level]]
    counted = [f for f in matching if not (waived and closure.fingerprint(f, doc) in waived)]
    notes, known, kind, about = [], [], '', [f'REPORT: {report}']
    if len(counted) < len(matching):
        notes.append(f'{len(matching) - len(counted)} finding(s) not counted: waived in the waivers file')

    if baseline:
        base = closure.load(baseline)
        if closure.target_of(base) != closure.target_of(doc):
            raise Usage(f'the baseline {baseline} is about another target')
        if os.path.samefile(baseline, path) or (base.get('runAt') and base.get('runAt') == doc.get('runAt')):
            raise Usage(f'the baseline {baseline} is the report itself, so nothing could ever count')
        about.append(f'BASELINE: {named(baseline, base)}')
        notes += [f'Not comparable: {n}' for n in closure.describe(closure.compare(base, doc)['comparison'])]
        new = {id(f) for f in beyond(doc, base)}
        known = [f for f in counted if id(f) not in new]
        counted = [f for f in counted if id(f) in new]
        kind = ' that the baseline does not have'

    if counted:
        result, code = 'FAIL', 1
    elif unknown:
        result, code = 'UNKNOWN', 3
    else:
        result, code = 'PASS', 0
    reason = f'{len(counted)} finding(s) at {level} or above{kind}'
    if unknown:
        reason += f', and {len(unknown)} check(s) failed or gave no result'
    lines = [f'AUDIT GATE: {result} (exit {code}): {reason}', *about, *listing('', counted)]
    if known:
        lines += [f'IN THE BASELINE, not counted: {len(known)} finding(s) at {level} or above', *listing('known: ', known)]
    for prefix, items in (('FAILED CHECK', unknown), ('NOT CHECKED', left_out), ('NOTE', notes)):
        lines += [f'{prefix}: {item}' for item in items]
    # Printed at the end, so that a malformed finding cannot leave half an answer.
    print('\n'.join(lines))
    return code


if __name__ == '__main__':
    try:
        sys.exit(judge(*sys.argv[1:]))
    except Usage as exc:
        print(f'FAIL: check-threshold: {clean(exc, 400)}', file=sys.stderr)
        sys.exit(2)
