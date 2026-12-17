#!/usr/bin/env bash
# extract.sh — extract translatable phrases from a module.
#
# Strategy:
#   1. Try Magento CLI: bin/magento i18n:collect-phrases
#   2. Fall back to regex scan via python.
#
# Usage:
#   extract.sh <module-path> [output-csv]
#
# Run it from the project root, with the module's path on the host ({ctx.magento_root}/app/code/…).
# The output file is written on the host.
#
# Inputs (env vars, optional): CONTEXT_FILE (default: .claude/.cache/context.json).
#
# Output: CSV with one row per unique source phrase: `"Phrase",""`.
#
# Exits: 0 ok; 2 usage error; 3 python3 not available for the fallback.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

MODULE_PATH="${1:-}"
[ -n "$MODULE_PATH" ] || m2_usage_error "usage: extract.sh <module-path> [output-csv]"
OUTPUT="${2:-/dev/stdout}"

[ -d "$MODULE_PATH" ] || m2_usage_error "not a directory: $MODULE_PATH"

# Try Magento CLI first. Two things differ between bare PHP and a CLI behind a container runner
# (context/references/stack-profile.md):
#   * the module path. A container runner works in the Magento root, so it gets the path without the
#     root prefix: "app/code/A/B" for the host's "src/app/code/A/B". The host path does not exist
#     there, and the command used to fail on every project with a src/ root.
#   * where `-o` writes. Behind a runner it is a file in the container, so it goes to var/ of the
#     Magento root, which a container normally shares with the host, never to /tmp. Bare PHP works in
#     the project root and gets the same file by its host path. Where the container does not share
#     var/, the file is copied out with the stack's own tool.
#
# Only the context decides here, not a variable left over in the environment.
MAGENTO_CLI="" RUNNER="" RUNNER_KIND="" MAGENTO_ROOT=""
m2_context_default MAGENTO_CLI
m2_context_default RUNNER
m2_context_default RUNNER_KIND
m2_context_default MAGENTO_ROOT
MAGENTO_ROOT="${MAGENTO_ROOT:-.}"
if [ -n "$MAGENTO_CLI" ]; then
    # argv discipline: word-split the CLI prefix into an array instead of re-splitting
    # via eval (which mangles paths containing spaces/globs). Mirrors deploy preflight.
    # shellcheck disable=SC2206  # intentional word-splitting of the runner+cli prefix
    cli_argv=($MAGENTO_CLI)
    host_out="${MAGENTO_ROOT%/}/var/.i18n-extract.$$.csv"
    cli_out="$(m2_runner_path "$host_out")"
    # </dev/null: a container runner reads stdin, and a caller may feed a module list on it.
    if "${cli_argv[@]}" i18n:collect-phrases "$(m2_runner_path "$MODULE_PATH")" -o "$cli_out" >/dev/null 2>&1 </dev/null; then
        if [ ! -f "$host_out" ] && ! m2_stack_shared "$host_out"; then
            m2_stack_pull "$host_out" || true
            # shellcheck disable=SC2086  # the runner is a multi-word prefix
            $RUNNER rm -f "$cli_out" </dev/null >/dev/null 2>&1 || true
        fi
        if [ -f "$host_out" ]; then
            if [ "$OUTPUT" = "/dev/stdout" ]; then
                cat "$host_out"
                rm -f "$host_out"
            else
                mv -f "$host_out" "$OUTPUT"
            fi
            m2_info "used magento i18n:collect-phrases (runner_kind=${RUNNER_KIND:-null})"
            exit 0
        fi
        # CLI succeeded but the output isn't visible on the host: fall through to
        # the regex scan rather than letting the merge read a nonexistent file.
        m2_warn "collect-phrases output not visible on host ($host_out); using regex fallback"
    else
        m2_info "magento i18n:collect-phrases did not run; using the regex scan"
    fi
    rm -f "$host_out"   # what a failed run may have left
fi

# Regex fallback
if ! command -v python3 >/dev/null 2>&1; then
    m2_fail "python3 required for fallback"
    exit 3
fi

python3 -I -B - "${SCRIPT_DIR}/../../context/scripts/lib" "$MODULE_PATH" "$OUTPUT" <<'PY'
import csv
import os
import re
import sys

sys.path.insert(0, sys.argv[1])
import scan_walk  # noqa: E402

base = sys.argv[2]
out_path = sys.argv[3]

# Quote-aware extraction (I18N-1).
#
# A single regex with a [^'"\\] character class breaks for both string forms: it stops at
# the FIRST quote of either kind, so `__("Don't worry")` and `__('She said "hi"')` never
# match, and escaped quotes are left literally escaped in the captured key (so the CSV key
# won't equal the runtime phrase). Instead we match the two quote styles as separate
# alternations: inside a single-quoted string we allow any char except an unescaped `'`
# (the opposite quote `"` is fine), and vice-versa. The captured group is then UNESCAPED
# so the key equals the runtime phrase string (Magento un-escapes `\'` / `\"` / `\\`).
SQ = r"'((?:\\.|[^'\\])*)'"   # '...': allows escaped chars and bare double-quotes
DQ = r'"((?:\\.|[^"\\])*)"'   # "...": allows escaped chars and bare single-quotes

PHP_PATTERNS = [
    re.compile(r"__\(\s*" + SQ + r"\s*[,)]"),
    re.compile(r"__\(\s*" + DQ + r"\s*[,)]"),
]

XML_PATTERNS = [
    re.compile(r'<(?:label|title)[^>]*translate=["\']true["\'][^>]*>([^<]+)</'),
    re.compile(r'<(?:argument|item)[^>]+translate=["\']true["\'][^>]*>([^<]+)</'),
]

JS_PATTERNS = [
    re.compile(r"(?:\$\.mage\.__|\$t)\(\s*" + SQ + r"\s*\)"),
    re.compile(r"(?:\$\.mage\.__|\$t)\(\s*" + DQ + r"\s*\)"),
]

# Knockout / HTML templates (I18N-2): both the `i18n:` binding and the `translate='...'`
# attribute form, each in single- or double-quoted variants.
HTML_PATTERNS = [
    re.compile(r"""data-bind\s*=\s*["'][^"']*i18n:\s*'((?:\\.|[^'\\])*)'"""),
    re.compile(r'''data-bind\s*=\s*["'][^"']*i18n:\s*"((?:\\.|[^"\\])*)"'''),
    re.compile(r"""\btranslate\s*=\s*"'((?:\\.|[^'\\])*)'"""),
    re.compile(r'''\btranslate\s*=\s*'"((?:\\.|[^"\\])*)"'''),
]


def unescape(s: str) -> str:
    """Turn an extracted source-literal into the runtime phrase string.

    Magento un-escapes the PHP/JS string escapes `\\'`, `\\"`, `\\\\` when the literal is
    evaluated, so the CSV key must store the un-escaped form to match the runtime phrase.
    """
    out = []
    i = 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            nxt = s[i + 1]
            if nxt in ("'", '"', '\\'):
                out.append(nxt)
                i += 2
                continue
        out.append(c)
        i += 1
    return ''.join(out)


def canonicalize(s: str) -> str:
    """Collapse embedded newlines to single spaces.

    Magento joins multi-line `__()` strings into one line; the CSV must be single-line
    (embedded-newline rows are rejected by the loader). Mirror that here so a key like
    `__('Long\\n text')` produces one CSV row.
    """
    return re.sub(r'\s*\r?\n\s*', ' ', s)


phrases = set()


def collect(patterns, content):
    for p in patterns:
        for m in p.finditer(content):
            phrases.add(canonicalize(unescape(m.group(1))))


# Phrases of test code are left out.
for root, files in scan_walk.walk(base, 'extract', skip=(), tests=False):
    for name in files:
        path = os.path.join(root, name)
        try:
            with open(path, encoding='utf-8', errors='replace') as fh:
                content = fh.read()
        except Exception:
            continue
        if name.endswith(('.php', '.phtml')):
            collect(PHP_PATTERNS, content)
        if name.endswith('.xml') or name.endswith('.phtml'):
            collect(XML_PATTERNS, content)
        # JS patterns apply to .js, .html (KO templates) AND .phtml (inline JS), per the
        # extraction-patterns doc which lists inline JS as in-scope for .phtml.
        if name.endswith(('.js', '.html', '.phtml')):
            collect(JS_PATTERNS, content)
        if name.endswith(('.html', '.phtml')):
            collect(HTML_PATTERNS, content)

# Filter: at least one letter
phrases = sorted(p for p in phrases if re.search(r'[A-Za-z]', p))

if out_path == '/dev/stdout':
    out = sys.stdout
else:
    out = open(out_path, 'w', encoding='utf-8', newline='')
writer = csv.writer(out, quoting=csv.QUOTE_ALL)
for p in phrases:
    writer.writerow([p, ''])
if out_path != '/dev/stdout':
    out.close()

print(f"INFO: extract: emitted {len(phrases)} unique phrases", file=sys.stderr)
PY
