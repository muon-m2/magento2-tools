#!/usr/bin/env bash
# fpc-probe.sh — ask a running store whether public pages come from the full-page cache.
#
# Usage: fpc-probe.sh <url>[,<url>…] [<url>…]
#   Public http or https pages, at most 10. Each is requested without cookies up to 3 times, until the
#   header X-Magento-Cache-Debug says HIT. Redirects are not followed, the page itself is thrown away.
#
# Inputs (env vars):
#   FPC_INSECURE  "1" accepts a certificate that is not trusted, for a local store (default: off)
#
# Output: JSON array of findings (same schema as static-perf.sh): UNCACHEABLE is high, a page that stays
#   MISS is medium. A page that was not judged is named on stderr, with the reason. A page that is in
#   neither place answered HIT. User names, passwords and query values of a URL are never printed.
#
# Exits: 0 ok, also without curl, which is a SKIP on stderr; 2 no URL or no python3, nothing was checked.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

[ -n "${1:-}" ] || m2_usage_error "usage: fpc-probe.sh <url>[,<url>…]: the live cache check did NOT run"
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found: the live cache check did NOT run"
if ! command -v curl >/dev/null 2>&1; then
    m2_skip "curl not found: the live cache check did NOT run"
    echo "[]"
    exit 0
fi

python3 -I - "$@" <<'PY'
import json
import os
import re
import subprocess
import sys
from urllib.parse import urlsplit

MAX_PAGES, TRIES, SECONDS = 10, 3, 15
# -q first: no ~/.curlrc. --globoff: [1-9] and {a,b} in a URL are text, not a list of pages.
CURL = ['curl', '-q', '--silent', '--globoff', '--proto', '=http,https', '--connect-timeout', '5',
        '--max-time', str(SECONDS), '-D', '-', '-o', os.devnull]
if os.environ.get('FPC_INSECURE') == '1':
    CURL.append('--insecure')
CURL_ERRORS = {6: 'the host name is not known', 7: 'no connection', 28: f'no answer within {SECONDS} seconds',
               35: 'the TLS connection failed',
               60: 'the certificate is not trusted. For a local store set FPC_INSECURE=1'}


def warn(text):
    print(f'WARN: fpc-probe: {text}', file=sys.stderr)


def skip(text):
    print(f'SKIP: fpc-probe: {text}', file=sys.stderr)


def printable(url):
    """The URL without user, password, query values and fragment. None when it is not a page to request."""
    if not url.isprintable() or re.search(r'[\s\\]', url):
        return None
    try:
        parts = urlsplit(url)
        host, _ = parts.hostname, parts.port
    except ValueError:
        return None
    if parts.scheme.lower() not in ('http', 'https') or not host:
        return None
    # A part without "=" may be a value itself.
    query = '&'.join(p.partition('=')[0] + '=…' if '=' in p else '…' for p in parts.query.split('&') if p)
    return f"{parts.scheme}://{parts.netloc.rpartition('@')[2]}{parts.path}" + (f'?{query}' if query else '')


def ask(url):
    """(state, reason): HIT, MISS or UNCACHEABLE, '' without that header, None when the request failed."""
    try:
        done = subprocess.run(CURL + ['--', url], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, timeout=SECONDS + 10)
    except (OSError, subprocess.TimeoutExpired):
        return None, 'curl did not finish'
    if done.returncode:
        return None, CURL_ERRORS.get(done.returncode, f'curl ended with code {done.returncode}')
    status, state = 0, None
    for line in done.stdout.decode('latin-1').splitlines():
        first = re.match(r'HTTP/\S+\s+(\d{3})', line)
        if first:   # a proxy or a 1xx answer comes before the real one: the last block counts
            status, state = int(first.group(1)), None
        name, _, value = line.partition(':')
        if name.strip().lower() == 'x-magento-cache-debug':
            state = value.strip().upper()
    if status != 200:
        return None, f'it answered {status}' + (', a redirect. Pass the final address' if 300 <= status < 400 else '')
    if state not in ('HIT', 'MISS', 'UNCACHEABLE'):
        return '', ('no X-Magento-Cache-Debug header, so the state is unknown. The built-in cache sends it only '
                    'in developer mode, and Varnish may be set up to remove it')
    return state, ''


def finding(pid, category, severity, title, page, state, description, recommendation):
    return {
        'id': f'perf-audit-live-{len(out) + 1:03d}',
        'severity': severity,
        'confidence': 'candidate',
        'category': category,
        'subcategory': pid,
        'title': title,
        'description': description,
        'evidence': [{'file': '(live check)', 'line': 0, 'snippet': f'{page} X-Magento-Cache-Debug: {state}'}],
        'recommendation': recommendation,
        'verification': 'Run the live check again: the page answers HIT.',
    }


# A comma may be part of a URL. It separates two pages only before a scheme.
urls = [u.strip() for arg in sys.argv[1:] for u in re.split(r',(?=\s*(?:[a-zA-Z][\w+.-]*://|$))', arg)]
urls = list(dict.fromkeys(u for u in urls if u))
if len(urls) > MAX_PAGES:
    warn(f'{len(urls) - MAX_PAGES} of {len(urls)} pages were NOT checked, the limit is {MAX_PAGES}')

out = []
for number, url in enumerate(urls[:MAX_PAGES], 1):
    page = printable(url)
    if page is None:
        warn(f'page {number} was NOT checked: it is not a valid http or https URL')
        continue
    for _ in range(TRIES):
        state, reason = ask(url)
        if state not in ('MISS', 'UNCACHEABLE'):
            break
    if not state:
        (warn if state is None else skip)(f'{page} was NOT judged: {reason}')
    elif state == 'UNCACHEABLE':
        out.append(finding(
            'fpc_live_uncacheable', 'cache', 'high', f'Varnish does not cache this page: {page}', page, state,
            'Varnish marks the answer as UNCACHEABLE, so every visitor waits for Magento. The usual causes are '
            'cacheable="false" in the layout and a no-cache header. A store that gives every new visitor an '
            'X-Magento-Vary cookie looks the same here, because the request has no cookies.',
            'Find the cause with the findings fpc_layout_uncacheable and fpc_nocache_header, the theme and the '
            'modules below vendor/ included. A private page must stay uncached: do not check it.'))
    elif state == 'MISS':
        out.append(finding(
            'fpc_live_miss', 'cache', 'medium', f'This page never came from the full-page cache: {page}', page, state,
            f'No HIT in {TRIES} requests without cookies. This alone does not prove a defect of the page: a '
            'cache that is switched off, a first visit after a flush, or a missing X-Magento-Vary cookie looks the same.',
            'Check that the cache type full_page is enabled, then request the page again. If it stays MISS while '
            'other pages answer HIT, look for cacheable="false", a no-cache header, or a cache that is flushed all '
            'the time.'))
print(json.dumps(out, indent=2))
PY
