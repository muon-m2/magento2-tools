#!/usr/bin/env bash
# run-analysis.sh — orchestrate READ-ONLY static-analysis tool passes over a module or
# diff scope and aggregate results into a findings JSON array file.
#
# Inputs (env vars or positional):
#   TARGET_PATH   Path to analyse, as the host spells it: {ctx.magento_root}/app/code/… (required, or $1).
#                 Behind a container runner the tools get it without the Magento root, see
#                 context/references/stack-profile.md. Findings name files by the host path again.
#   SCOPE         "module" | "site" | "diff" (default: module)
#   RUNNER        Runner prefix, {ctx.runner} (default: the runner of the context, else the host's PHP). Run from the project root.
#   PHPCS, PHPSTAN, PHPMD, RECTOR
#                 Path of that binary as the runner sees it (default: vendor/bin/<tool>, looked up
#                 behind the runner, because the host may have no vendor/ or an old copy)
#   PHPSTAN_MEMORY_LIMIT
#                 Value for phpstan's --memory-limit (default: 2G). php.ini's default (commonly
#                 128M) crashes phpstan on a Magento codebase and yields an apparently-clean run.
#   FINDINGS_FILE Output path for the JSON findings array (default: a new temp file, outside any
#                 directory this script removes; the caller owns it)
#   LINT_INCLUDE_TESTS
#                 "1" analyses test code like any other. Default: phpmd and phpstan leave Test/ and
#                 tests/ out, and phpcs findings there are capped at low.
#   SKIPPED_FILE  Optional output path for a JSON array of {check, reason} — what was deliberately
#                 left out (e.g. Test/), which build-findings.sh publishes as the document's `skipped`.
#   TOOLS_FILE    Optional output path for a JSON object of per-scanner status — "executed",
#                 "unavailable" (binary not found), "skipped" (deliberately not run) or "degraded"
#                 (ran, but its result cannot be trusted as clean). build-findings.sh turns it into
#                 the document's `tools` map.
#
# Output:
#   Writes a JSON array of finding objects (findings-schema.md shape) to FINDINGS_FILE.
#   Prints FINDINGS_FILE path to stdout for callers that chain into build-findings.sh.
#   Messages go to stderr as "LEVEL: run-analysis: <tool>: …"; build-findings.sh records them.
#
# Exits: 0 ok, findings included and degraded scanners too; 2 nothing ran: no TARGET_PATH, or no
#   python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

# shellcheck source=exclude-lib.sh
source "${SCRIPT_DIR}/exclude-lib.sh"
# shellcheck source=runner-lib.sh
source "${SCRIPT_DIR}/runner-lib.sh"

TARGET_PATH="${TARGET_PATH:-${1:-}}"
m2_require TARGET_PATH "pass as env var or \$1"
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found: static analysis did NOT run"

SCOPE="${SCOPE:-module}"
# No RUNNER given: take the one of the context, so that a direct call does not fall to the host.
m2_context_default RUNNER
PHPCS="${PHPCS:-}"
PHPSTAN="${PHPSTAN:-}"
PHPMD="${PHPMD_BIN:-${PHPMD:-}}"
RECTOR="${RECTOR:-}"

# The target and the tools as they are where the tools run: behind the runner, else on the host.
if ! lint_runner_view "$TARGET_PATH" "$RUNNER" phpcs phpstan phpmd rector; then
    m2_warn "the runner did not answer (${RUNNER}): no tool was found, so nothing was checked. Is the stack up?"
fi
RUN_TARGET="$LINT_RUN_TARGET"
PHPCS_BIN="$(lint_tool "$PHPCS" phpcs)"
PHPSTAN_BIN="$(lint_tool "$PHPSTAN" phpstan)"
PHPMD_BIN_RESOLVED="$(lint_tool "$PHPMD" phpmd)"
RECTOR_BIN="$(lint_tool "$RECTOR" rector)"
if ! m2_stack_shared "$TARGET_PATH"; then
    m2_warn "${TARGET_PATH} is not shared with the container: the tools read the container's copy, which may differ from the host's"
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PHPCS_OUT="${TMP_DIR}/phpcs.json"
PHPSTAN_OUT="${TMP_DIR}/phpstan.json"
PHPMD_OUT="${TMP_DIR}/phpmd.json"
RECTOR_OUT="${TMP_DIR}/rector.json"
SURFACE_OUT="${TMP_DIR}/surface.json"
PHPCS_ERR="${TMP_DIR}/phpcs.err"
PHPSTAN_ERR="${TMP_DIR}/phpstan.err"
PHPMD_ERR="${TMP_DIR}/phpmd.err"
RECTOR_ERR="${TMP_DIR}/rector.err"

# Exclude dirs common to all tools, anchored at the target as the tools will see it. Free-floating
# `*/var/*`-style globs excluded every file under a container's /var/www install root and every file
# of a Composer-installed module — see exclude-lib.sh.
EXCLUDE_PATTERN="$(lint_exclude_pattern "$RUN_TARGET" "$RUNNER")"
# The resolved target (the realpath as the tools see it) prefixes every pattern; peeled back off
# here rather than probing the runner a second time.
TARGET_ANCHOR="${EXCLUDE_PATTERN%%/vendor/\**}"

# Test code. The module gate (validate-module.sh) excludes Test/ from PHPMD and fails only on phpcs
# ERRORs; measured on 28 Blog packages, 4,452 of 4,999 lint findings were in Test/, burying the rest.
LINT_INCLUDE_TESTS="${LINT_INCLUDE_TESTS:-0}"
TEST_EXCLUDE_PATTERN=""
for _d in Test tests; do
    TEST_EXCLUDE_PATTERN="${TEST_EXCLUDE_PATTERN:+${TEST_EXCLUDE_PATTERN},}${TARGET_ANCHOR}/${_d}/*,${TARGET_ANCHOR}/*/${_d}/*"
done

# Positive control for phpcs, whose JSON report lists every file it scanned. A scan that covered 0
# files is a clean result only when there was nothing to scan. When the target is not visible from
# here (a path that exists only inside a container) that cannot be ruled out, so 0 is reported.
if [ -d "$TARGET_PATH" ]; then
    if [ -n "$(find "${TARGET_PATH%/}/" -type f \( -name '*.php' -o -name '*.phtml' \) -print 2>/dev/null | head -n 1)" ]; then
        TARGET_HAS_PHP="yes"
    else
        TARGET_HAS_PHP="no"
    fi
else
    TARGET_HAS_PHP="unknown"
fi

# Per-scanner status for TOOLS_FILE. A parser exits DEGRADED (after still printing what it could)
# when its tool's output cannot be read as a trustworthy result. Internal: this script never exits 3.
DEGRADED=3
STATUS_PHPCS="unavailable"
STATUS_PHPSTAN="unavailable"
STATUS_PHPMD="unavailable"
STATUS_RECTOR="unavailable"
STATUS_SURFACE="unavailable"

# Where a Magento install's own configs live, relative to the directory the tools run in. A
# container runner works in the Magento root. On the host it is the context's root, else a guess.
HOST_MAGENTO_ROOT="${MAGENTO_ROOT:-}"
m2_context_default HOST_MAGENTO_ROOT magento_root
HOST_MAGENTO_ROOT="${HOST_MAGENTO_ROOT:-$([ -d src/vendor ] && echo src || echo .)}"
MAGENTO_ROOT_GUESS="$HOST_MAGENTO_ROOT"
if [ -n "$RUNNER" ] && [ "$RUN_TARGET" != "$TARGET_PATH" ]; then MAGENTO_ROOT_GUESS="."; fi

echo "[]" > "$PHPCS_OUT"
echo "[]" > "$PHPSTAN_OUT"
echo "[]" > "$PHPMD_OUT"
echo "[]" > "$RECTOR_OUT"
echo "[]" > "$SURFACE_OUT"

# is_test(path) for the parsers: only a Test/ or tests/ segment BELOW the target counts, so a
# target that itself sits under some tests/ directory is not all classed as test code.
cat > "${TMP_DIR}/lint_testpath.py" <<'PY'
import os

ANCHOR = os.environ.get('LINT_TARGET_ANCHOR', '').rstrip('/')
TARGET = os.environ.get('LINT_TARGET_PATH', '').rstrip('/')
if TARGET.startswith('./'):
    TARGET = TARGET[2:]
RUN = os.environ.get('LINT_RUN_TARGET', '').rstrip('/')
INCLUDE = os.environ.get('LINT_INCLUDE_TESTS', '0') == '1'


def is_test(path):
    p = str(path).replace('\\', '/')
    rel = p
    for root in (ANCHOR, TARGET, RUN):
        if root and p.startswith(root + '/'):
            rel = p[len(root) + 1:]
            break
        if root and ('/' + root + '/') in p:
            rel = p.split('/' + root + '/', 1)[1]
            break
    return rel.startswith(('Test/', 'tests/')) or '/Test/' in rel or '/tests/' in rel
PY
export LINT_TARGET_ANCHOR="$TARGET_ANCHOR" LINT_TARGET_PATH="$TARGET_PATH" LINT_INCLUDE_TESTS
export LINT_RUN_TARGET="$RUN_TARGET"
# python3 -I ignores PYTHONPATH, so the parsers add this directory to sys.path themselves.
export LINT_PY_DIR="$TMP_DIR"

# strip_json_preamble <raw-file> <err-file> <tool> — drop anything a tool printed on stdout ahead of
# its JSON document, and note that it did. Without this the file is not JSON, the parser falls back
# to [], and every violation is lost.
strip_json_preamble() {
    local raw_file="$1" err_file="$2" tool="$3"
    if [ -s "$raw_file" ] && [ "$(head -c 1 "$raw_file")" != '{' ]; then
        sed -n '/^{/,$p' "$raw_file" > "${raw_file}.stripped" 2>/dev/null || true
        if [ -s "${raw_file}.stripped" ]; then
            echo "stripped non-JSON preamble from ${tool} stdout" >> "$err_file"
            mv "${raw_file}.stripped" "$raw_file"
        fi
    fi
}

# config_mentions <file> <text> — where the tools run.
config_mentions() {
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2086  # the runner is a multi-word prefix
        $RUNNER grep -qs -- "$2" "$1" </dev/null
    else
        grep -qs -- "$2" "$1"
    fi
}

# ---------------------------------------------------------------------------
# phpcs — detect coding-standard violations (read-only)
# ---------------------------------------------------------------------------
run_phpcs() {
    if [ -z "$PHPCS_BIN" ]; then
        m2_skip "phpcs not found — skipping"
        return 0
    fi

    local raw_file="${TMP_DIR}/phpcs_raw.json"
    local run_cmd=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        run_cmd=($RUNNER)
    fi
    run_cmd+=("$PHPCS_BIN" --standard=Magento2 --report=json
        "--ignore=${EXCLUDE_PATTERN}" "$RUN_TARGET")

    # phpcs exits 1 when violations found — that is expected; capture output regardless.
    "${run_cmd[@]}" > "$raw_file" 2> "$PHPCS_ERR" </dev/null || true
    m2_end_line "$PHPCS_ERR"

    # PHP_CodeSniffer writes deprecation notices to STDOUT, ahead of the --report=json payload:
    #   DEPRECATED: Support for custom tokenizers will be removed in PHP_CodeSniffer 4.0.
    #   The Magento2.GraphQL.ValidFieldName sniff is listening for GRAPHQL.
    # (3.13.x, triggered by the Magento2 standard's custom-tokenizer sniffs.) That makes the file
    # invalid JSON, so the parser below used to fail and silently fall back to [] — losing every
    # violation. Drop everything before the first line that starts an object.
    strip_json_preamble "$raw_file" "$PHPCS_ERR" phpcs

    if python3 -I - "$raw_file" "$TARGET_PATH" "$TARGET_HAS_PHP" "$DEGRADED" > "$PHPCS_OUT" 2>> "$PHPCS_ERR" <<'PY'
import json
import os
import sys

sys.path.insert(0, os.environ['LINT_PY_DIR'])
from lint_testpath import INCLUDE, is_test

raw_path, target, has_php, degraded = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
try:
    with open(raw_path, encoding='utf-8') as fh:
        raw = json.load(fh)
except Exception as exc:
    print(f"WARN: run-analysis: phpcs: could not parse phpcs JSON: {exc}", file=sys.stderr)
    print("[]")
    sys.exit(degraded)

files = raw.get('files', {})
if not isinstance(files, dict):
    files = {}

out = []
seq = 1
for file_path, file_data in files.items():
    for msg in file_data.get('messages', []):
        msg_type = msg.get('type', 'WARNING')
        # The module gate fails on phpcs ERRORs only; a WARNING is advisory.
        severity_map = {'ERROR': 'high', 'WARNING': 'low'}
        severity = severity_map.get(str(msg_type).upper(), 'low')
        in_test = is_test(file_path)
        if in_test and not INCLUDE:
            severity = 'low'
        fixable = bool(msg.get('fixable', False))
        out.append({
            'id': f'quality-phpcs-{seq:04d}',
            'severity': severity,
            'category': 'style',
            'subcategory': msg.get('source', 'phpcs'),
            'title': msg.get('message', 'PHPCS violation'),
            'evidence': [{'file': file_path, 'line': msg.get('line', 1)}],
            'recommendation': 'Run phpcbf --standard=Magento2 to auto-fix' if fixable
                              else f"Fix manually: {msg.get('source', 'phpcs')}",
            'verification': 'Re-run phpcs --standard=Magento2 after fixing',
            'tags': ['phpcs', 'magento2-standard', 'auto-fixable' if fixable else 'manual']
                    + (['test-code'] if in_test else []),
        })
        seq += 1

print(json.dumps(out, indent=2))

# phpcs's JSON report lists EVERY file it scanned, clean ones included, so an empty `files` map means
# it looked at nothing. That is a clean result only when there was nothing to look at.
if not files and has_php != 'no':
    print(f"WARN: run-analysis: phpcs: phpcs scanned 0 files under {target} — an --ignore pattern or a "
          "path mismatch excluded everything, so coding standards were NOT checked; this is not a "
          "clean result", file=sys.stderr)
    sys.exit(degraded)
PY
    then
        STATUS_PHPCS="executed"
    else
        STATUS_PHPCS="degraded"
    fi
}

# ---------------------------------------------------------------------------
# phpstan — detect type errors and dead code (read-only, report-only)
# ---------------------------------------------------------------------------
run_phpstan() {
    if [ -z "$PHPSTAN_BIN" ]; then
        m2_skip "phpstan not found — skipping"
        return 0
    fi

    local raw_file="${TMP_DIR}/phpstan_raw.json"
    local run_cmd=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        run_cmd=($RUNNER)
    fi
    # A CONFIG, if the project has one. phpstan auto-discovers phpstan.neon only in the CURRENT
    # directory, and these scanners run from the project root while a Magento config lives under
    # the Magento root (src/phpstan.neon) — so without -c it ran with no bootstrap and no autoloader
    # and reported every framework class as unknown. Measured on a real module: three "class not
    # found" errors that the project's own config turns into "[OK] No errors". A findings document
    # full of confident false positives is worse than no phpstan pass at all, because a reader
    # cannot tell which it is.
    #
    # PHPSTAN_CONFIG overrides; otherwise probe the conventional locations, nearest first. Magento
    # ships its own bootstrap under dev/tests/static/framework, which is what a project config
    # normally wires up.
    # The config is looked up where phpstan runs: behind a runner the host may not have the file.
    local phpstan_config="${PHPSTAN_CONFIG:-}"
    if [ -n "$phpstan_config" ]; then
        if [ -n "$RUNNER" ] && [ "$RUN_TARGET" != "$TARGET_PATH" ]; then
            phpstan_config="$(m2_runner_path "$phpstan_config")"
        fi
    else
        phpstan_config="$(lint_first_file "$RUNNER" \
            "${RUN_TARGET%/}/phpstan.neon" \
            "$(dirname "${RUN_TARGET%/}")"/phpstan-devpath.neon \
            "$(dirname "${RUN_TARGET%/}")"/phpstan.neon \
            "${MAGENTO_ROOT_GUESS}/phpstan.neon" \
            "${MAGENTO_ROOT_GUESS}/phpstan.neon.dist" \
            "phpstan.neon" \
            "phpstan.neon.dist")" || phpstan_config=""
    fi

    # Without an explicit limit phpstan inherits php.ini's default (commonly 128M) and dies with
    # "PHPStan process crashed because it reached configured PHP memory limit" on a Magento
    # codebase, returning {"totals":{"errors":1},"files":[]} — an empty, apparently-clean result.
    run_cmd+=("$PHPSTAN_BIN" analyse --error-format=json --no-progress
        "--memory-limit=${PHPSTAN_MEMORY_LIMIT:-2G}")

    if [ -n "$phpstan_config" ]; then
        run_cmd+=("-c" "$phpstan_config")
    else
        m2_warn "phpstan: no config found (looked${RUNNER:+ behind the runner} for phpstan.neon in ${RUN_TARGET%/}/, phpstan-devpath.neon and phpstan.neon in $(dirname "${RUN_TARGET%/}")/, and phpstan.neon/phpstan.neon.dist in ${MAGENTO_ROOT_GUESS}/ and the cwd; PHPSTAN_CONFIG overrides) — running without a config, so framework classes will not resolve and 'unknown class' errors are likely to be false positives"
    fi

    run_cmd+=("$RUN_TARGET")

    # Test/ rows are dropped unless the config loads phpstan-phpunit: without it every createMock()
    # reads as bare `object` (the devpath config excludes Test/ for exactly that reason).
    local phpstan_tests="drop"
    if [ "$LINT_INCLUDE_TESTS" = "1" ] || { [ -n "$phpstan_config" ] && config_mentions "$phpstan_config" phpstan-phpunit; }; then
        phpstan_tests="keep"
    fi

    # phpstan exits 1 when errors found — expected.
    "${run_cmd[@]}" > "$raw_file" 2> "$PHPSTAN_ERR" </dev/null || true
    m2_end_line "$PHPSTAN_ERR"

    if python3 -I - "$raw_file" "$DEGRADED" "$phpstan_tests" "${TMP_DIR}/phpstan.dropped" > "$PHPSTAN_OUT" 2>> "$PHPSTAN_ERR" <<'PY'
import json
import os
import sys

sys.path.insert(0, os.environ['LINT_PY_DIR'])
from lint_testpath import is_test

raw_path, degraded = sys.argv[1], int(sys.argv[2])
drop_tests, dropped_file = sys.argv[3] == 'drop', sys.argv[4]
dropped = 0
try:
    with open(raw_path, encoding='utf-8') as fh:
        raw = json.load(fh)
except Exception as exc:
    print(f"WARN: run-analysis: phpstan: could not parse phpstan JSON: {exc}", file=sys.stderr)
    print("[]")
    sys.exit(degraded)

out = []
seq = 1

# phpstan reports run-level failures (crashes, config errors) in a top-level "errors" list and
# then returns files: []. Dropping those made a crashed run indistinguishable from a clean one.
run_errors = raw.get('errors', []) or []
for run_error in run_errors:
    print(f"WARN: run-analysis: phpstan: {run_error}", file=sys.stderr)

# "files" is a dict keyed by path on success, but phpstan emits a LIST (usually []) when the run
# failed. Calling .values() on that raised an uncaught AttributeError, so nothing was written.
files = raw.get('files', {})
if not isinstance(files, dict):
    files = {}

# The file path is the dict KEY — phpstan's per-message objects carry `message`/`line`/`ignorable`
# but no `file`. Iterating .values() and reading err['file'] therefore resolved to '?' for EVERY
# phpstan finding, which strands it: `evidence.file` is what the SARIF emitter anchors a result to,
# so Code Scanning had nothing to attach the finding to. Latent until now only because phpstan was
# crashing before this release and produced no findings at all to mis-anchor.
for file_path, file_errors in files.items():
    if not isinstance(file_errors, dict):
        continue
    if drop_tests and is_test(file_path):
        dropped += len(file_errors.get('messages', []) or [])
        continue
    for err in file_errors.get('messages', []) or []:
        ignorable = bool(err.get('ignorable', False))
        out.append({
            'id': f'quality-phpstan-{seq:04d}',
            'severity': 'medium',
            'category': 'type',
            'subcategory': 'phpstan',
            'title': err.get('message', 'PHPStan error'),
            # Prefer a per-message `file` if some formatter version does emit one; the key is truth.
            'evidence': [{'file': err.get('file') or file_path, 'line': err.get('line', 1)}],
            'recommendation': 'Fix the type error or add a PHPStan ignore annotation.',
            'verification': 'Re-run phpstan analyse after fixing.',
            'tags': ['phpstan', 'manual', 'ignorable' if ignorable else 'must-fix'],
        })
        seq += 1

print(json.dumps(out, indent=2))
if drop_tests:
    with open(dropped_file, 'w', encoding='utf-8') as fh:
        fh.write(str(dropped))

# A run-level failure means some or all of the code was not analysed.
if run_errors:
    sys.exit(degraded)
PY
    then
        STATUS_PHPSTAN="executed"
    else
        STATUS_PHPSTAN="degraded"
    fi
}

# ---------------------------------------------------------------------------
# phpmd — detect code-complexity and clean-code violations (report-only)
# ---------------------------------------------------------------------------
run_phpmd() {
    if [ -z "$PHPMD_BIN_RESOLVED" ]; then
        m2_skip "phpmd not found — skipping"
        return 0
    fi

    local raw_file="${TMP_DIR}/phpmd_raw.json"
    local run_cmd=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        run_cmd=($RUNNER)
    fi
    # Prefer the module's own ruleset when it ships one. Running the built-in rulesets against a
    # module that has deliberately excluded rules re-reports exactly what the project chose to
    # suppress — e.g. `_resetState()`, whose name is MANDATED by Magento's
    # ResetAfterRequestInterface, trips CamelCaseMethodName. The module ruleset is also what
    # validate-module.sh and the seeded module CI enforce, so this keeps the audit aligned with
    # the gate the project actually ships.
    #
    # The module's file is looked up where phpmd runs. A BARE relative path resolves against the
    # container's cwd, which need not be the host's, so that fallback is taken only when running locally.
    local phpmd_ruleset="cleancode,codesize,controversial,design,naming,unusedcode" module_ruleset
    if module_ruleset="$(lint_first_file "$RUNNER" "${RUN_TARGET%/}/phpmd.xml")"; then
        phpmd_ruleset="$module_ruleset"
    elif [ -z "$RUNNER" ] && [ -f "phpmd.xml" ]; then
        phpmd_ruleset="phpmd.xml"
    fi

    local phpmd_exclude="$EXCLUDE_PATTERN"
    if [ "$LINT_INCLUDE_TESTS" != "1" ]; then
        phpmd_exclude="${phpmd_exclude},${TEST_EXCLUDE_PATTERN}"
    fi
    run_cmd+=("$PHPMD_BIN_RESOLVED" "$RUN_TARGET" json
        "$phpmd_ruleset"
        "--exclude=${phpmd_exclude}")

    # phpmd exits 2 when violations found (non-zero).
    "${run_cmd[@]}" > "$raw_file" 2> "$PHPMD_ERR" </dev/null || true
    m2_end_line "$PHPMD_ERR"

    # Which rules judged the module is provenance the report must carry: with a module ruleset the
    # findings reflect the rules that module chose for itself, not the built-in set. Appended
    # AFTER the run — `2> "$PHPMD_ERR"` truncates, so anything written earlier is lost.
    if [ "$phpmd_ruleset" != "cleancode,codesize,controversial,design,naming,unusedcode" ]; then
        echo "using the module's own ruleset ${phpmd_ruleset} \
(findings reflect the rules this module selected, not the built-in set)" >> "$PHPMD_ERR"
    fi

    # PHP 8.5 with its built-in defaults (display_errors=1, error_reporting=E_ALL — a php-cli
    # container with no php.ini) prints pdepend's "Deprecated: Non-canonical cast (integer) …"
    # notices on STDOUT ahead of the JSON report. Measured in a Magento 2.4.9 / PHP 8.5.8 container:
    # the parser failed on it and the whole pass survived only as one scanner_errors line.
    #
    # There is no positive control here like phpcs's: PHPMD's report lists only files that HAVE
    # violations, so "0 files" cannot be told apart from a clean scan. The anchored EXCLUDE_PATTERN
    # is what keeps it from excluding the target itself.
    strip_json_preamble "$raw_file" "$PHPMD_ERR" phpmd

    if python3 -I - "$raw_file" "$DEGRADED" "${TMP_DIR}/phpmd.dropped" > "$PHPMD_OUT" 2>> "$PHPMD_ERR" <<'PY'
import json
import os
import sys

sys.path.insert(0, os.environ['LINT_PY_DIR'])
from lint_testpath import INCLUDE, is_test

raw_path, degraded, dropped_file = sys.argv[1], int(sys.argv[2]), sys.argv[3]
dropped = 0
try:
    with open(raw_path, encoding='utf-8') as fh:
        raw = json.load(fh)
except Exception as exc:
    print(f"WARN: run-analysis: phpmd: could not parse phpmd JSON: {exc}", file=sys.stderr)
    print("[]")
    sys.exit(degraded)

# PHPMD "priority" ranks how important a RULE is, not how severe a defect is: its CamelCase* rules
# ship at priority 1, so a 1:1 map made "method is not named in camelCase" a Critical.
#
# In a consolidated audit that is load-bearing. audit's verdict blocks on BOTH tiers —
# `if sev in ('critical', 'high'): blockers += 1`, then `FAIL if blockers` (audit/scripts/
# consolidate.sh) — so demoting critical→high would have kept the exact failure it was meant to
# stop: `_resetState()`, whose name is MANDATED by Magento's ResetAfterRequestInterface, would
# still FAIL the audit of every module that does not ship its own phpmd.xml.
#
# So the map is CAPPED at medium: no phpmd finding can be a blocker on its own. That is the whole
# invariant — a lint rule should raise concern, not veto a release — and the test asserts it
# against the blocking tiers rather than against 'critical' alone. Anything phpmd finds that truly
# warrants High is a defect another dimension (security, architecture) is meant to catch on merit.
priority_map = {1: 'medium', 2: 'medium', 3: 'medium', 4: 'low', 5: 'info'}
out = []
seq = 1

# PHPMD's JSON renderer nests violations under files:
#   {"files": [{"file": "/abs/path.php", "violations": [{...}, ...]}, ...]}
# There is NO top-level "violations" key. Reading one meant the loop ran zero times while the
# JSON still parsed cleanly, so every violation was dropped with no error raised anywhere.
# Accept the top-level form too, in case a future renderer emits it.
violations = []
for file_entry in raw.get('files', []) or []:
    if not isinstance(file_entry, dict):
        continue
    file_name = file_entry.get('file')
    for violation in file_entry.get('violations', []) or []:
        if isinstance(violation, dict):
            violation.setdefault('fileName', file_name)
            violations.append(violation)
violations.extend(raw.get('violations', []) or [])

for violation in violations:
    # Backstop for --exclude, which matches the realpath as phpmd sees it.
    if not INCLUDE and is_test(violation.get('fileName', '')):
        dropped += 1
        continue
    priority = violation.get('priority', 3)
    severity = priority_map.get(priority, 'medium')
    out.append({
        'id': f'quality-phpmd-{seq:04d}',
        'severity': severity,
        'category': 'complexity',
        'subcategory': violation.get('rule', 'phpmd'),
        'title': violation.get('description', 'PHPMD violation'),
        'evidence': [{'file': violation.get('fileName', '?'),
                      'line': violation.get('beginLine', 1),
                      'endLine': violation.get('endLine')}],
        'recommendation': (
            f"Rule: {violation.get('rule', '?')} "
            f"(ruleset: {violation.get('ruleset', '?')}). "
            f"See: {violation.get('externalInfoUrl', '')}"
        ),
        'verification': 'Re-run phpmd after refactoring.',
        'tags': ['phpmd', 'manual', violation.get('ruleset', 'phpmd')],
    })
    seq += 1

print(json.dumps(out, indent=2))
if not INCLUDE:
    with open(dropped_file, 'w', encoding='utf-8') as fh:
        fh.write(str(dropped))
PY
    then
        STATUS_PHPMD="executed"
    else
        STATUS_PHPMD="degraded"
    fi
}

# ---------------------------------------------------------------------------
# rector --dry-run — detect refactoring opportunities (read-only)
# ---------------------------------------------------------------------------
run_rector_dry() {
    if [ -z "$RECTOR_BIN" ]; then
        m2_skip "rector not found — skipping"
        return 0
    fi

    # Rector 1.x is not PHP 8.5 compatible; Rector 2.x is. On 8.5, 1.x emits
    # "ReflectionProperty::setAccessible() is deprecated" plus a full stack trace for essentially
    # every rule it loads — measured at 495 MB of stderr and ~2,535 repetitions on one module — and
    # its JSON never arrives, so the pass contributes nothing while looking like it ran. Verified
    # side by side on PHP 8.5.7: rector 1.2.10 produced that flood, rector 2.5.8 produced valid
    # JSON and ZERO bytes of stderr.
    #
    # So this gates on the pairing, not on the PHP version alone — a project already on 2.x must
    # still get its refactoring pass. RECTOR_FORCE=1 overrides.
    if [ "${RECTOR_FORCE:-0}" != "1" ]; then
        local rector_php rector_ver
        rector_php="$( { [ -n "$RUNNER" ] && $RUNNER php -r 'echo PHP_VERSION;' </dev/null; } 2>/dev/null || php -r 'echo PHP_VERSION;' 2>/dev/null )"
        rector_ver="$( { [ -n "$RUNNER" ] && $RUNNER "$RECTOR_BIN" --version </dev/null; } 2>/dev/null || "$RECTOR_BIN" --version 2>/dev/null )"
        rector_ver="$(printf '%s' "$rector_ver" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"

        case "${rector_php}|${rector_ver}" in
            8.5*\|1.*|8.6*\|1.*|9.*\|1.*)
                m2_skip "rector: SKIPPED — rector ${rector_ver} is not compatible with PHP ${rector_php}. It floods stderr with ReflectionProperty::setAccessible deprecations and emits no parseable JSON, so refactoring opportunities were NOT checked. Upgrade to rector ^2.5, which runs clean on 8.5. Set RECTOR_FORCE=1 to run it anyway."
                STATUS_RECTOR="skipped"
                return 0
                ;;
        esac
    fi

    local raw_file="${TMP_DIR}/rector_raw.json"
    local run_cmd=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        run_cmd=($RUNNER)
    fi
    run_cmd+=("$RECTOR_BIN" process --dry-run --output-format=json "$RUN_TARGET")

    # rector --dry-run exits non-zero when changes are proposed.
    "${run_cmd[@]}" > "$raw_file" 2> "$RECTOR_ERR" </dev/null || true
    m2_end_line "$RECTOR_ERR"

    if python3 -I - "$raw_file" "$DEGRADED" > "$RECTOR_OUT" 2>> "$RECTOR_ERR" <<'PY'
import json
import sys

# Rector --dry-run JSON shape varies by version. Try both known shapes.
SAFE_SETS = {
    'TypeDeclaration\\AddVoidReturnTypeWhereNoReturnRector',
    'TypeDeclaration\\ReturnTypeFromReturnNewRector',
    'TypeDeclaration\\ParamTypeFromStrictTypedPropertyRector',
    'DeadCode\\RemoveUnusedVariableRector',
    'Php80\\UnionTypesRector',
}

raw_path, degraded = sys.argv[1], int(sys.argv[2])
try:
    with open(raw_path, encoding='utf-8') as fh:
        raw = json.load(fh)
except Exception as exc:
    print(f"WARN: run-analysis: rector: could not parse rector JSON: {exc}", file=sys.stderr)
    print("[]")
    sys.exit(degraded)

out = []
seq = 1
# Rector JSON may have `file_diffs` list or `changed_files` list.
diffs = raw.get('file_diffs', raw.get('changed_files', []))
for diff in diffs:
    file_path = diff.get('file', diff.get('absolute_file_path', '?'))
    for applied in diff.get('applied_rectors', []):
        rector_class = applied.split('\\')[-1] if '\\' in applied else applied
        is_safe = any(applied.endswith(s) for s in SAFE_SETS)
        tags = ['rector', 'safe-auto-apply' if is_safe else 'review-required']
        out.append({
            'id': f'quality-rector-{seq:04d}',
            'severity': 'low' if is_safe else 'info',
            'category': 'refactoring',
            'subcategory': 'rector',
            'title': f'Rector: {rector_class}',
            'evidence': [{'file': file_path, 'line': 1}],
            'recommendation': (
                'Auto-apply in Phase 3 (safe transform).' if is_safe
                else f'Review and apply manually: {applied}'
            ),
            'verification': 'Re-run rector --dry-run after applying.',
            'tags': tags,
        })
        seq += 1

print(json.dumps(out, indent=2))
PY
    then
        STATUS_RECTOR="executed"
    else
        STATUS_RECTOR="degraded"
    fi
}

# ---------------------------------------------------------------------------
# surface invariants — cross-file completeness checks (no external tool needed)
# ---------------------------------------------------------------------------
run_surface_invariants() {
    # Module scope only: every rule reasons about ONE module's file set (a topic here needs a
    # publisher there). At site/diff scope the caller should invoke it per changed module.
    if [ "$SCOPE" != "module" ]; then
        m2_skip "surface-invariants: scope '$SCOPE' is not module — surface \
completeness was NOT checked; invoke per module to cover it"
        STATUS_SURFACE="skipped"
        return
    fi
    # Runs on the host and reads the host's vendor/. Where the container alone has vendor/, the
    # script says that the reference set is not there.
    local magento_root=""
    if [ -d "${HOST_MAGENTO_ROOT}/vendor" ]; then
        magento_root="$HOST_MAGENTO_ROOT"
    elif [ -d "src/vendor" ]; then
        magento_root="src"
    elif [ -d vendor ]; then
        magento_root="."
    fi
    STATUS_SURFACE="executed"
    TARGET_PATH="$TARGET_PATH" \
    SCAN_ROOT="${SCAN_ROOT:-}" \
    MAGENTO_ROOT="$magento_root" \
    FINDINGS_FILE="$SURFACE_OUT" \
        bash "${SCRIPT_DIR}/surface-invariants.sh" >/dev/null || STATUS_SURFACE="degraded"
    # stderr is deliberately NOT captured to a temp file: build-findings.sh turns this script's
    # stderr into the document's `scanner_errors`, which is the only channel that distinguishes
    # "checked and clean" from "not checked". The other scanners write to *_ERR temp files instead,
    # which forward_tool_errors() streams to this same stderr once every pass has run; writing here
    # directly is equivalent, just without a temp file to relay.
    if ! python3 -I -c "import json,sys; json.load(open(sys.argv[1]))" "$SURFACE_OUT" 2>/dev/null; then
        m2_warn "surface-invariants: produced invalid JSON — surface completeness \
findings were dropped"
        echo "[]" > "$SURFACE_OUT"
        STATUS_SURFACE="degraded"
    fi
}

# Run all scanners.
run_phpcs
run_phpstan
run_phpmd
run_rector_dry
run_surface_invariants

# Forward each tool's captured stderr to OUR stderr. build-findings.sh turns this script's stderr
# into the document's `scanner_errors`, which is the only channel that distinguishes "checked and
# clean" from "never ran". These files were previously written and then dropped on the floor, which
# is what let three separate parser failures each report findings: [] with scanner_errors: [] —
# a false clean, the worst failure mode a quality gate has.
forward_tool_errors() {
    local name err
    for name in phpcs phpstan phpmd rector; do
        case "$name" in
            phpcs) err="$PHPCS_ERR" ;;
            phpstan) err="$PHPSTAN_ERR" ;;
            phpmd) err="$PHPMD_ERR" ;;
            rector) err="$RECTOR_ERR" ;;
        esac
        [ -s "$err" ] || continue

        # A tool's stderr can be long (phpstan prints multi-line traces, rector thousands of lines),
        # so one awk pass tags it instead of one m2_warn call per line. Same line form as m2_warn.
        # Lines the parsers already tagged keep one prefix instead of getting two.
        LC_ALL=C awk -v tag="WARN: ${M2_RUN_ID:+[${M2_RUN_ID}] }run-analysis: ${name}: " \
            -v own="WARN: run-analysis: ${name}: " \
            '$0 == "" {next} index($0, own) == 1 {$0 = substr($0, length(own) + 1)} {print tag $0}' \
            "$err" >&2
    done
}
forward_tool_errors

# Which scanners actually looked at the code. Without this the emitted document's `tools` map was
# `{}`, so a report could not say whether 0 findings meant "clean" or "never ran".
if [ -n "${TOOLS_FILE:-}" ]; then
    STATUS_PHPCS="$STATUS_PHPCS" STATUS_PHPSTAN="$STATUS_PHPSTAN" STATUS_PHPMD="$STATUS_PHPMD" \
    STATUS_RECTOR="$STATUS_RECTOR" STATUS_SURFACE="$STATUS_SURFACE" \
        python3 -I - "$TOOLS_FILE" <<'PY'
import json
import os
import sys

tools = {
    'phpcs': os.environ['STATUS_PHPCS'],
    'phpstan': os.environ['STATUS_PHPSTAN'],
    'phpmd': os.environ['STATUS_PHPMD'],
    'rector': os.environ['STATUS_RECTOR'],
    'surface-invariants': os.environ['STATUS_SURFACE'],
}
with open(sys.argv[1], 'w', encoding='utf-8') as fh:
    json.dump(tools, fh, indent=2)
PY
fi

# What was deliberately left out, so an omitted Test/ never reads as a clean one.
if [ -n "${SKIPPED_FILE:-}" ]; then
    STATUS_PHPMD="$STATUS_PHPMD" STATUS_PHPSTAN="$STATUS_PHPSTAN" \
        python3 -I - "$SKIPPED_FILE" "${TMP_DIR}/phpmd.dropped" "${TMP_DIR}/phpstan.dropped" <<'PY'
import json
import os
import sys

out_path, phpmd_dropped, phpstan_dropped = sys.argv[1:4]
skipped = []
for tool, path in (('phpmd', phpmd_dropped), ('phpstan', phpstan_dropped)):
    # A dropped-count file exists only when the parser ran with test filtering on.
    if os.environ.get('LINT_INCLUDE_TESTS') == '1' or not os.path.exists(path):
        continue
    if os.environ[f'STATUS_{tool.upper()}'] not in ('executed', 'degraded'):
        continue
    n = open(path, encoding='utf-8').read().strip() or '0'
    if tool == 'phpmd':
        how = 'Test/ and tests/ excluded from the run by default, as the module gate does'
    else:
        how = (f'{n} findings under Test/ and tests/ dropped by default — the config does not '
               'load phpstan-phpunit, so mock types read as bare object')
    skipped.append({'check': f'{tool} on Test/', 'reason': f'{how}; LINT_INCLUDE_TESTS=1 to include'})
with open(out_path, 'w', encoding='utf-8') as fh:
    json.dump(skipped, fh, indent=2)
PY
fi

# Merge all findings into one array. The default output lives OUTSIDE $TMP_DIR: its path is printed
# for the caller to read after this script exits, and the EXIT trap used to delete it with $TMP_DIR.
if [ -z "${FINDINGS_FILE:-}" ]; then
    FINDINGS_FILE="$(mktemp "${TMPDIR:-/tmp}/run-analysis-findings.XXXXXX")"
fi

# A tool behind a runner names files as the container has them (/var/www/html/app/code/…). The
# findings name them as the host has them, so that a reader can open the file.
LINT_RUNNER="$RUNNER" \
python3 -I - "$PHPCS_OUT" "$PHPSTAN_OUT" "$PHPMD_OUT" "$RECTOR_OUT" "$SURFACE_OUT" > "$FINDINGS_FILE" <<'PY'
import json
import os
import sys

host = os.environ.get('LINT_TARGET_PATH', '').rstrip('/')
anchor = os.environ.get('LINT_TARGET_ANCHOR', '').rstrip('/')
run_target = os.environ.get('LINT_RUN_TARGET', '').rstrip('/')
roots = []
if os.environ.get('LINT_RUNNER') and host:
    if anchor and anchor != host:
        roots.append(anchor)
    if run_target and run_target != host:
        roots.append(run_target)


def host_path(path):
    for root in roots:
        if path == root or str(path).startswith(root + '/'):
            return host + path[len(root):]
    return path


merged = []
for path in sys.argv[1:]:
    try:
        with open(path, encoding='utf-8') as fh:
            data = json.load(fh)
        if isinstance(data, list):
            merged.extend(data)
    except Exception:
        continue

if roots:
    for finding in merged:
        for evidence in finding.get('evidence', []) if isinstance(finding, dict) else []:
            if isinstance(evidence, dict) and isinstance(evidence.get('file'), str):
                evidence['file'] = host_path(evidence['file'])

print(json.dumps(merged, indent=2))
PY

echo "$FINDINGS_FILE"
