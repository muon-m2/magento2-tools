"""closure.py — what two findings documents say about each other: closed, still open, new, or not known.

The one place with the closure rules. Used by compare-findings.sh, findings-history.sh and
check-threshold.sh. A finding is closed only when its dimension ran again and no scanner of it newly
failed; it is new ("regressed") only when its dimension also worked in the baseline.
"""
import json
import os
import re
import subprocess
import sys

ANY = '*'
BAD_STATUS = ('degraded', 'skipped', 'unavailable')
# Steps that write or merge reports. Their failure hides no finding.
NOT_SCANNERS = {'emit-sarif', 'post-json-hook', 'consolidate', 'closure-diff'}
BUCKETS = ('closed', 'still_open', 'waived', 'regressed', 'skipped', 'not_comparable')


class Unsupported(ValueError):
    """The file is no findings document that this version can read."""


def clean(value, limit=160):
    """Text from a report on one line. Control characters could forge a line of the output."""
    text = re.sub(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]+', ' ', str(value)).strip()
    return text if len(text) <= limit else text[:limit] + '…'


def load(path):
    try:
        with open(path, encoding='utf-8') as fh:
            doc = json.load(fh)
    except (OSError, ValueError) as exc:
        raise Unsupported(f'cannot read {path}: {exc}') from exc
    if not isinstance(doc, dict):
        raise Unsupported(f'{path} is not a findings document')
    if str(doc.get('schemaVersion', '1.0')).split('.')[0] != '1':
        raise Unsupported(f'{path} is schemaVersion {doc.get("schemaVersion")!r}; '
                          'only major version 1 is supported')
    return doc


def target_of(doc):
    target = doc.get('target') if isinstance(doc.get('target'), dict) else {}
    return target.get('module'), target.get('scope') or 'module'


def errors_of(doc):
    return [e for e in doc.get('scanner_errors') or [] if isinstance(e, dict)]


def is_failure(error):
    """False for the failed SARIF copy and for a tool that is not there (only INFO and SKIP lines)."""
    return error.get('scanner') != 'emit-sarif' and any(
        line.strip() and not line.startswith(('INFO:', 'SKIP:'))
        for line in str(error.get('stderr') or '?').splitlines())


def scanner_failed(errors):
    return any(isinstance(e, dict) and is_failure(e) for e in errors)


def dimensions_of(finding, doc):
    tagged = {t.split(':', 1)[1] for t in finding.get('tags') or []
              if isinstance(t, str) and t.startswith('producer:')}
    merged = set(finding.get('dimensions') or []) | {finding.get('dimension')}
    return tagged or (merged - {None}) or {doc.get('skill', '')}


def dimensions_run(doc):
    """The dimensions that ran. None, for "unknown", is only for an older audit document without the list.

    An empty list, or one that is missing because its hook failed, means that nothing is proven.
    """
    if doc.get('skill') != 'audit':
        return {doc.get('skill', '')}
    if 'dimension_coverage' in doc or any(e.get('scanner') in ('post-json-hook', 'consolidate')
                                          for e in errors_of(doc)):
        return {c.get('dimension') for c in doc.get('dimension_coverage') or []
                if isinstance(c, dict)} - {None}
    return None


def newly_failed(doc, other):
    """The dimensions that a failure in `doc`, and not in `other`, makes untrustworthy."""
    known = set()
    for d in (doc, other):
        known |= dimensions_run(d) or set()
        for f in d.get('findings') or []:
            known |= dimensions_of(f, d)

    def owner_of(scanner, dimension=None):
        if dimension:
            return dimension
        if doc.get('skill') != 'audit':
            return doc.get('skill', '')
        return scanner if scanner in known else ANY

    def failures(d):
        return [e for e in errors_of(d) if e.get('scanner') and e['scanner'] not in NOT_SCANNERS]

    # A failure that both runs have does not count: the findings were raised in spite of it.
    elsewhere = {(e['scanner'], e.get('stderr')) for e in failures(other)}
    result = {owner_of(e['scanner'], e.get('dimension')) for e in failures(doc)
              if (e['scanner'], e.get('stderr')) not in elsewhere}
    for tool, status in (doc.get('tools') or {}).items():
        if status in BAD_STATUS and (other.get('tools') or {}).get(tool) != status:
            result.add(owner_of(tool))
    return result


def fingerprint(finding, doc):
    """The identity of a finding, recomputed for a pre-1.1 document that carries none, else ''.

    Calling finding_fingerprint of findings-lib.sh is deliberate: a second normalizer written here would
    differ from the emitter's on exactly the whitespace cases that the fingerprint exists to survive.
    """
    if finding.get('fingerprint'):
        return finding['fingerprint']
    lib = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                       '../../../context/scripts/findings-lib.sh')
    producer = next((t.split(':', 1)[1] for t in finding.get('tags') or []
                     if isinstance(t, str) and t.startswith('producer:')),
                    finding.get('dimension') or doc.get('skill', ''))
    ev = (finding.get('evidence') or [{}])[0]
    proc = subprocess.run(
        ['bash', '-c', 'source "$1"; finding_fingerprint "$2" "$3" "$4" "$5" "$6" "$7"', 'closure', lib, producer,
         finding.get('category', ''), finding.get('subcategory', '') or '', finding.get('title', ''),
         ev.get('file', ''), ev.get('snippet', '') or ''],
        capture_output=True, text=True, stdin=subprocess.DEVNULL, check=False)
    return proc.stdout.strip()


def compare(base, cur, waived=()):
    """Sort the findings of both documents into BUCKETS, by fingerprint."""
    unidentifiable = []

    def index(doc):
        found = {}
        for f in doc.get('findings') or []:
            fp = fingerprint(f, doc)
            if fp:
                found[fp] = f
            else:
                # Reported, not dropped: the count must never shrink silently.
                unidentifiable.append(f.get('id', '<no id>'))
        return found

    before, now = index(base), index(cur)
    ran_before, ran_now = dimensions_run(base), dimensions_run(cur)
    failed_before, failed_now = newly_failed(base, cur), newly_failed(cur, base)

    def checked_again(finding):
        dims = dimensions_of(finding, base)
        return ANY not in failed_now and not dims & failed_now and (ran_now is None or dims <= ran_now)

    def checked_before(finding):
        dims = dimensions_of(finding, cur) - failed_before
        return ANY not in failed_before and bool(dims if ran_before is None else dims & ran_before)

    buckets = {name: [] for name in BUCKETS}
    actionable = []
    for fp, f in before.items():
        if fp in waived:
            state = 'waived'
        elif fp in now:
            state = 'still_open'
            actionable.append(dict(now[fp], closure_state=state))
        else:
            state = 'closed' if checked_again(f) else 'skipped'
        buckets[state].append(fp)
    for fp, f in now.items():
        if fp in before or fp in waived:
            continue
        state = 'regressed' if checked_before(f) else 'not_comparable'
        buckets[state].append(fp)
        actionable.append(dict(f, closure_state=state))
    for name in buckets:
        buckets[name].sort()

    known = ran_before is not None and ran_now is not None
    return {
        'closure': buckets,
        'actionable': actionable,
        'unidentifiable': unidentifiable,
        'comparison': {
            'same_dimensions': ran_before == ran_now if known else None,
            'baseline_only': sorted(ran_before - ran_now) if known else [],
            'current_only': sorted(ran_now - ran_before) if known else [],
            'failed_in_baseline': sorted(failed_before),
            'failed_now': sorted(failed_now),
        },
    }


def waived_from_env():
    return {fp for fp in os.environ.get('WAIVED_FPS', '').split('\n') if fp}


def describe(comparison):
    """The parts of two runs that cannot be compared, one sentence each."""
    notes = []
    if comparison['same_dimensions'] is None:
        notes.append('at least one report does not say which dimensions ran')
    for key, text in (('baseline_only', 'ran only in the earlier audit, its findings are not re-checked'),
                      ('current_only', 'ran only in this audit, its findings are not counted as new'),
                      ('failed_in_baseline', 'had a scanner failure in the earlier audit'),
                      ('failed_now', 'had a scanner failure in this audit')):
        names = ['an unnamed scanner' if n == ANY else clean(n, 40) for n in comparison[key]]
        if names:
            notes.append(f'{", ".join(names)} {text}')
    return notes


def main():
    """The diff step of compare-findings.sh. Input and output files come in environment variables."""
    try:
        base, cur = load(os.environ['BASELINE_JSON']), load(os.environ['CURRENT_JSON'])
    except Unsupported as exc:
        print(f'FAIL: compare-findings: {exc}', file=sys.stderr)
        return 3
    if target_of(base) != target_of(cur):
        print('WARN: compare-findings: the two reports have different targets: '
              f'{clean(target_of(base))} and {clean(target_of(cur))}', file=sys.stderr)
    result = compare(base, cur, waived_from_env())
    errors = list(cur.get('scanner_errors') or [])
    if result['unidentifiable']:
        errors.append({'scanner': 'closure-diff',
                       'stderr': 'findings with no computable fingerprint were excluded from the diff: '
                                 + ', '.join(map(str, result['unidentifiable']))})
    for note in describe(result['comparison']):
        print(f'WARN: compare-findings: not comparable: {note}', file=sys.stderr)
    meta = {
        'closure': result['closure'],
        'comparison': result['comparison'],
        'verdict_delta': {'from': base.get('audit_verdict'), 'to': cur.get('audit_verdict')},
        'score_delta': {'from': base.get('audit_score'), 'to': cur.get('audit_score')},
        'baseline_report': os.environ['BASELINE_JSON'],
    }
    for variable, content in (('FINDINGS_FILE', result['actionable']), ('SCANNER_ERRORS_FILE', errors),
                              ('META_FILE', meta)):
        with open(os.environ[variable], 'w', encoding='utf-8') as fh:
            json.dump(content, fh, indent=2)
    return 0


if __name__ == '__main__':
    sys.exit(main())
