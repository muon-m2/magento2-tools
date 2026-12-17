#!/usr/bin/env bash
# static-perf.sh — static pattern scan over the PHP and layout XML of a module.
#
# Emits a JSON array of finding objects per the shared findings schema.
#
# Usage: static-perf.sh <path> [<path>…]
#   The evidence of the first path is relative to it. Files of a further path, such as app/design in a
#   site audit, keep that path in front.
#
# Skipped: directories below Test/ and vendor/ inside a path. A path may itself lie below one.
# What could not be scanned is named on stderr.
#
# Exits: 0 ok, findings included; 2 the scan did not run: no path, not a directory, or no python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

MODULE_PATH="${1:-}"
m2_require MODULE_PATH "usage: static-perf.sh <path> [<path>…]"
for path in "$@"; do
    [ -d "$path" ] || m2_usage_error "no directory at ${path}: the performance scan did NOT run"
done
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found: the performance scan did NOT run"

python3 -I - "$@" <<'PY'
import json
import os
import re
import sys
from xml.parsers import expat

# Every static hit is a *regex candidate*, not a confirmed defect. The hardcoded
# severity below is only a starting hint for sorting; per the skill's mandate the LLM
# pass MUST re-calibrate severity to the actual call context (storefront vs admin,
# hot path vs one-shot, data scale) using references/severity-perf.md. This note rides
# on every finding's description so it is never lost downstream.
CALIBRATION_NOTE = (
    'Regex candidate — confidence is "candidate", not confirmed. The reviewer MUST '
    'calibrate severity to context (storefront vs admin, hot path vs one-shot, data '
    'scale) per references/severity-perf.md rather than trusting this default.'
)

# Receivers that denote an HTTP client, so `->get(`/`->post(` is a real outbound call
# and not a config/registry getter (e.g. $config->get('x'), $registry->get('y')).
HTTP_RECV = r'(?:client|httpClient|http|curl|guzzle|request|adapter|zendClient|restClient)'
# An HTTP-ish call: curl_exec/curl_setopt, or an HTTP verb on an HTTP-client receiver,
# or ->request(. Deliberately excludes a bare `->get(` to avoid config-getter noise.
HTTP_CALL = (
    r'(?:'
    r'curl_(?:exec|setopt|init)\s*\('
    r'|->' + HTTP_RECV + r'\s*->(?:get|post|put|delete|patch|request|send)\s*\('
    r'|\$' + HTTP_RECV + r'\s*->(?:get|post|put|delete|patch|request|send)\s*\('
    r'|->(?:post|put|patch|request)\s*\('
    r')'
)


def find_matching_brace(text, open_idx):
    """Return index just past the brace matching the `{` at text[open_idx], or None.
    A simple depth counter — good enough for locating a loop/constructor body without a
    full PHP parser. Strings/comments may fool it in pathological cases; that is why
    these hits are emitted as `candidate`."""
    depth = 0
    i = open_idx
    n = len(text)
    while i < n:
        c = text[i]
        if c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return None


def iter_blocks(content, header_re):
    """Yield (match, body_text, body_start) for each construct whose header matches
    header_re and is immediately followed by a `{ ... }` block. Uses brace-depth
    matching so nested if/foreach inside the body do NOT truncate it (fixes the old
    `[^}]{0,500}` window that stopped at the first inner `}`)."""
    for m in header_re.finditer(content):
        brace = content.find('{', m.end() - 1)
        if brace == -1:
            continue
        end = find_matching_brace(content, brace)
        if end is None:
            continue
        yield m, content[brace:end], brace


# Constructs scanned with real brace matching: (header regex, inner call regex).
FOREACH_HEADER = re.compile(r'foreach\s*\([^)]*\)\s*\{')
CONSTRUCT_HEADER = re.compile(r'function\s+__construct\s*\([^)]*\)\s*\{')

REPO_CALL = re.compile(r'Repository\s*->\s*(?:get|getById)\s*\(')
FACTORY_LOAD = re.compile(r'Factory\s*->\s*create\s*\([^)]*\)\s*->\s*load\s*\(')
CONSTRUCT_DB = re.compile(r'->getConnection\s*\(\s*\)')
HTTP_CALL_RE = re.compile(HTTP_CALL)

# Simple single-regex patterns (no body scoping needed).
SIMPLE_PATTERNS = [
    ('full_collection', 'cache', 'medium',
     re.compile(r'getCollection\s*\(\s*\)\s*->getItems\s*\(\s*\)'),
     'getCollection()->getItems() without filter',
     'Apply addFieldToFilter() and setPageSize() before iterating.'),
    ('around_plugin', 'plugin-hotpath', 'medium',
     re.compile(r'function\s+around[A-Z]\w*\s*\(([^)]*)\)'),
     'around plugin defined',
     'Around plugins are expensive; prefer before/after when possible.'),
]

# Block-class detection (PERF-2). A block is flagged for a missing identity ONLY when it
# extends a cacheable, context-sensitive base AND the file defines no getIdentities().
# Recognise BOTH styles:
#   1. FQCN extends:  class Foo extends \Magento\Framework\View\Element\Template
#   2. use-import:    use ...\AbstractBlock;  class Foo extends AbstractBlock
CACHEABLE_BASES_FQCN = re.compile(
    r'class\s+\w+\s+extends\s+\\?Magento\\Framework\\View\\Element\\'
    r'(?:Template|AbstractBlock)\b'
)
# Short-name extends; we confirm the short name was imported from a cacheable base.
SHORTNAME_EXTENDS = re.compile(r'class\s+\w+\s+extends\s+(\w+)\b')
CACHEABLE_SHORT = {'Template', 'AbstractBlock'}
USE_CACHEABLE = re.compile(
    r'use\s+\\?Magento\\Framework\\View\\Element\\(Template|AbstractBlock)\b'
)
HAS_GET_IDENTITIES = re.compile(r'function\s+getIdentities\s*\(')

# Suppression: require an explicit reason. A bare `@perf-audit-ignore` no longer
# silences a finding — the author must justify it: `@perf-audit-ignore reason="..."`.
IGNORE_WITH_REASON = re.compile(r'@perf-audit-ignore\s+reason\s*=\s*["\']?\S')
IGNORE_BARE = re.compile(r'@perf-audit-ignore')


def line_of(content, idx):
    return content[:idx].count('\n') + 1


def suppressed(content, idx, errors):
    """True only if a properly-justified ignore marker sits near idx. A bare marker is
    rejected and noted on stderr so 'suppressed without reason' is observable."""
    surrounding = content[max(0, idx - 200):idx + 200]
    if IGNORE_WITH_REASON.search(surrounding):
        return True
    if IGNORE_BARE.search(surrounding):
        errors.append('@perf-audit-ignore without reason= ignored at offset '
                      f'{idx}; suppression requires reason="..."')
    return False


# --- Full-page cache: what decides it is in references/caching-rules.md.

LAYOUT_NOTE = (
    'A block with cacheable="false" that is present on the page keeps the whole page out of the '
    'full-page cache. Candidate: one file was read, not the merged layout. A theme may remove the block, '
    'and ifconfig may switch it off.'
)
EVERY_PAGE = {'default', 'default_head_blocks'}
BUSY_PAGE = re.compile(r'(?:catalog_product_view|catalog_category_view|cms_index_index|cms_page_view'
                       r'|catalogsearch_result_index)(?:_|$)')
# Private, or not a page: not cacheable by design.
PRIVATE_PAGE = re.compile(
    r'(?:customer_(?:account|address|section|ajax)|sales|wishlist|catalog_product_compare|multishipping|vault'
    r'|newsletter_manage|shipping_tracking|giftregistry|rma|negotiable_quote|requisition_list|\w*paypal'
    r'|braintree|loginascustomer|productalert|sendfriend)(?:_|$)'
    r'|(?:\w+_)?(?:checkout|email)(?:_|$)|[a-z0-9]+_customer_')
ADMIN_AREA = re.compile(r'/(?:view|design)/adminhtml/')
ADMIN_THEME = re.compile(r'THEME\s*,\s*[\'"]adminhtml/')

# Strings are matched first, so that a // inside one is not taken for a comment.
PHP_TOKEN = re.compile(
    r"""'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"|(/\*.*?\*/|//[^\n]*|\#(?!\[)[^\n]*)""", re.S)
NO_CACHE = re.compile(
    r"""->\s*setNoCacheHeaders\s*\("""
    r"""|(?:(?P<receiver>\w+)\s*(?:\(\s*\)\s*)?)?(?:->\s*\w*header\w*|\bheader)\s*\("""
    r"""\s*['"]cache-control(?:['"]\s*,\s*['"]|\s*:)[^'"]*\bno-(?:store|cache)\b""", re.I)
REQUEST_SIDE = re.compile(r'curl|client|guzzle|request|adapter', re.I)
PAGE_CLASS = re.compile(r'\b(?:ObserverInterface|ArgumentInterface)\b')
PAGE_DIRS = {'Block', 'ViewModel', 'ViewModels', 'Observer', 'Observers', 'Plugin', 'Plugins'}
PLUGIN_METHOD = re.compile(r'function\s+(?:before|around|after)[A-Z]\w*\s*\(')


def without_comments(content):
    """The same text, comments replaced by spaces, so that offsets stay valid."""
    return PHP_TOKEN.sub(lambda m: re.sub(r'[^\n]', ' ', m.group(0)) if m.group(1) else m.group(0), content)


def serves_a_page(rel, code):
    """Blocks, view models, observers and plugins. A controller decides about its own page only."""
    parts = rel.split(os.sep)
    if any(p.lower() == 'adminhtml' for p in parts):
        return False
    if 'plugin' in rel.lower() and PLUGIN_METHOD.search(code):
        return True
    if 'Controller' in parts[:-1]:
        return False
    return bool(PAGE_DIRS & set(parts[:-1]) or PAGE_CLASS.search(code))


def uncacheable_blocks(data):
    """Lines of <block cacheable="false">, without those that a comment justifies: the one right before
    the block, or the first thing in it. Raises expat.ExpatError. Also returns the included handles."""
    blocks, handles, pending = [], set(), []
    state = {'open': None}
    parser = expat.ParserCreate()

    def start(name, attrs):
        state['open'] = None
        # Magento looks for exactly this element and value. referenceBlock or "0" have no effect.
        if name == 'block' and attrs.get('cacheable') == 'false':
            state['open'] = [parser.CurrentLineNumber, list(pending)]
            blocks.append(state['open'])
        elif name == 'update':
            handles.add(attrs.get('handle'))
        pending.clear()

    def end(_name):
        state['open'] = None
        pending.clear()

    def comment(text):
        (state['open'][1] if state['open'] else pending).append(text)

    parser.StartElementHandler, parser.EndElementHandler, parser.CommentHandler = start, end, comment
    parser.Parse(data, True)
    return blocks, handles


def scan_layout(rel, data):
    handle = re.sub(r'^(?:hyva|breeze)_', '', os.path.basename(rel)[:-4])
    try:
        blocks, handles = uncacheable_blocks(data)
    except (expat.ExpatError, ValueError, LookupError) as exc:
        errors.append(f'{rel}: NOT scanned, the layout XML cannot be parsed: {exc}')
        return
    lines = []
    for line, comments in blocks:
        if any(IGNORE_WITH_REASON.search(c) for c in comments):
            continue
        if any(IGNORE_BARE.search(c) for c in comments):
            errors.append(f'{rel}:{line}: @perf-audit-ignore without reason= has no effect')
        if line not in lines:
            lines.append(line)
    if not lines:
        return
    if handle in EVERY_PAGE:
        severity, note = 'critical', 'This handle applies to every page.'
    elif BUSY_PAGE.match(handle):
        severity, note = 'high', 'This handle is a busy public page.'
    elif PRIVATE_PAGE.match(handle) or 'customer_account' in handles:
        return
    else:
        severity, note = 'medium', 'Decide first whether the page is public: a private page must stay uncached.'
    add(rel, data.decode('utf-8', 'replace'), lines, 'fpc_layout_uncacheable', 'cache', severity,
        f'cacheable="false" takes the page out of the full-page cache ({handle})',
        'Remove the attribute. Load what belongs to one visitor as private content (customer sections) '
        'after the page. If the page is private, keep it and say so with @perf-audit-ignore reason="...".',
        f'{note} {LAYOUT_NOTE}')


out = []
fid = 1
errors = []


def emit(rel, content, idx, pid, category, severity, title, recommendation):
    if not suppressed(content, idx, errors):
        add(rel, content, [line_of(content, idx)], pid, category, severity, title, recommendation)


def add(rel, content, at, pid, category, severity, title, recommendation, description=CALIBRATION_NOTE):
    """One finding, with one evidence entry for each line number in `at`."""
    global fid
    lines = content.split('\n')
    out.append({
        'id': f'perf-audit-static-{fid:03d}',
        'severity': severity,
        'confidence': 'candidate',
        'category': category,
        'subcategory': pid,
        'title': title,
        'description': description,
        'evidence': [{'file': rel, 'line': n, 'snippet': lines[n - 1].strip()[:200] if n <= len(lines) else ''}
                     for n in at],
        'recommendation': recommendation,
        'verification': 'Re-run static-perf.sh; pattern should not re-match.'
    })
    fid += 1


def unreadable(exc):
    errors.append(f'{exc.filename}: NOT scanned: {exc.strerror}')


def files_of(base):
    """(path, path relative to base) of every PHP and storefront layout file. Only what lies inside base
    decides what is skipped: base itself may be a Composer package below vendor/."""
    admin_themes = []
    for root, dirs, files in os.walk(base, onerror=unreadable):
        dirs.sort()
        inside = '/' + os.path.relpath(root, base)
        if '/Test/' in inside or '/vendor/' in inside:
            dirs.clear()
            continue
        for d in dirs:
            path = os.path.join(root, d)
            if os.path.islink(path) and d != 'vendor':
                errors.append(f'{path}: NOT scanned, it is a link. Scan the directory it points to')
            elif d == 'Test' and os.path.isfile(os.path.join(path, 'registration.php')):
                errors.append(f'{path}: NOT scanned, this module has the name of a test directory. Scan it alone')
        if 'registration.php' in files:
            try:
                with open(os.path.join(root, 'registration.php'), encoding='utf-8', errors='replace') as fh:
                    if ADMIN_THEME.search(fh.read()):
                        admin_themes.append(root + os.sep)
            except OSError:
                pass  # reported below, when the file itself is read
        in_layout = 'layout' in inside.split('/') or os.path.basename(os.path.abspath(base)) == 'layout'
        is_admin = ADMIN_AREA.search(os.path.abspath(root) + '/') or (root + os.sep).startswith(tuple(admin_themes))
        for name in sorted(files):
            path = os.path.join(root, name)
            if name.endswith('.php') or (name.endswith('.xml') and in_layout and not is_admin):
                yield path, os.path.relpath(path, base)


for n, base in enumerate(sys.argv[1:]):
    for path, rel in files_of(base):
        try:
            with open(path, 'rb') as fh:
                data = fh.read()
        except OSError as exc:
            unreadable(exc)
            continue
        if n:
            rel = os.path.normpath(path)
        if path.endswith('.xml'):
            scan_layout(rel, data)
            continue
        content = data.decode('utf-8', 'replace')

        # N+1: repository / factory-load inside a brace-matched foreach body.
        for hm, body, body_start in iter_blocks(content, FOREACH_HEADER):
            rm = REPO_CALL.search(body)
            if rm:
                emit(rel, content, body_start + rm.start(), 'n_plus_one_repo',
                     'n_plus_one', 'high',
                     'Repository call inside foreach (1+N)',
                     'Pre-fetch via getList(addFilter(... in ids)) before the loop.')
            fm = FACTORY_LOAD.search(body)
            if fm:
                emit(rel, content, body_start + fm.start(), 'n_plus_one_load',
                     'n_plus_one', 'high',
                     'Factory->create->load inside foreach (1+N)',
                     'Pre-fetch via a collection or batch repository call.')

        # Constructor work: DB / HTTP inside a brace-matched __construct body.
        for cm, body, body_start in iter_blocks(content, CONSTRUCT_HEADER):
            dm = CONSTRUCT_DB.search(body)
            if dm:
                emit(rel, content, body_start + dm.start(), 'constructor_db',
                     'constructor-work', 'medium',
                     'DB call in __construct',
                     'Defer DB access to method body; constructors should be cheap.')
            hm = HTTP_CALL_RE.search(body)
            if hm:
                emit(rel, content, body_start + hm.start(), 'constructor_http',
                     'constructor-work', 'medium',
                     'HTTP call in __construct',
                     'Defer HTTP calls to method body.')

        # Simple single-regex patterns.
        for pid, category, severity, regex, title, recommendation in SIMPLE_PATTERNS:
            for m in regex.finditer(content):
                emit(rel, content, m.start(), pid, category, severity,
                     title, recommendation)

        # Full-page cache: the response is marked as not cacheable.
        code = without_comments(content)
        if serves_a_page(rel, code):
            at = [line_of(code, m.start()) for m in NO_CACHE.finditer(code)
                  if not REQUEST_SIDE.search(m.group('receiver') or '')
                  and not suppressed(content, m.start(), errors)]
            if at:
                add(rel, content, sorted(set(at)), 'fpc_nocache_header', 'cache', 'high',
                    'No-cache header takes the page out of the full-page cache',
                    'Remove the call. Load what belongs to one visitor as private content (customer sections). '
                    'If one page must stay uncached, set the header in the controller of that page.',
                    'Every page that runs this class can lose the full-page cache. ' + CALIBRATION_NOTE)

        # Block-class checks (PERF-2). Decide once per file whether this is a cacheable
        # block and whether it already defines getIdentities().
        is_cacheable_block = False
        if CACHEABLE_BASES_FQCN.search(content):
            is_cacheable_block = True
        else:
            em = SHORTNAME_EXTENDS.search(content)
            if em and em.group(1) in CACHEABLE_SHORT and USE_CACHEABLE.search(content):
                is_cacheable_block = True

        if is_cacheable_block:
            # Anchor the finding at the class declaration line.
            cls = re.search(r'class\s+\w+\s+extends\b', content)
            anchor = cls.start() if cls else 0
            if not HAS_GET_IDENTITIES.search(content):
                emit(rel, content, anchor, 'block_no_identity',
                     'cache-identity', 'medium',
                     'Cacheable block without getIdentities()',
                     'Add getIdentities() returning the cache tags this block depends '
                     'on, so FPC invalidates correctly.')
            # Outbound HTTP inside a storefront block body of any kind.
            hm = HTTP_CALL_RE.search(content)
            if hm:
                emit(rel, content, hm.start(), 'storefront_curl',
                     'storefront-http', 'high',
                     'HTTP call inside a Block class',
                     'Move HTTP to a service; cache the result. Storefront blocks must '
                     'not block on external HTTP.')

if errors:
    for e in errors:
        # File names come from the project: nothing in them may control the terminal.
        print('WARN: static-perf: ' + ''.join(c if c.isprintable() else '?' for c in e), file=sys.stderr)

print(json.dumps(out, indent=2))
PY
