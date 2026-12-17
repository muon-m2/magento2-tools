#!/usr/bin/env bash
# preflight.sh — run the pre-flight check catalogue.
#
# Inputs (env vars):
#   MODULES         space-separated list of {Vendor}_{Module} (required)
#   ENV             local | staging | production (default: local)
#   STRICT          1 to require PHPCS + PHPStan (default: 0)
#   CONTEXT_FILE    project context (default: .claude/.cache/context.json)
#   RUNNER, RUNNER_KIND   PHP runner prefix and its kind (default: from the context)
#   MAGENTO_CLI     Magento CLI invocation (default: from context)
#   MODULE_DIR      module root (default: app/code in the context's Magento root, else app/code,
#                   else src/app/code). A supplied module that is not there is looked up in
#                   vendor/ and dev-packages/ — see MODULE_LOCATIONS
#
# Run it from the project root. Files are read on the host with the host path. A command behind a
# container runner gets the path without the Magento root, because the container works in that root.
# Where the stack profile says that vendor/ is not shared with the host, the modules in vendor/ are
# listed by the runner: the host has no vendor/ then, or an old copy.
#   OUTPUT_FILE     where to write JSON summary (default: stdout only)
#
# Output:
#   JSON summary of per-check results to stdout (also to OUTPUT_FILE when set).
#
# Exit code:
#   0 if all required checks passed.
#   1 if any required check failed.
#   2 on missing tools / bad input.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

m2_require MODULES "e.g. 'Acme_OrderS3Export Acme_Catalog'"
ENV="${ENV:-local}"
STRICT="${STRICT:-0}"
CTX_ROOT=""
m2_context_default CTX_ROOT magento_root
CTX_ROOT="${CTX_ROOT%/}"; CTX_ROOT="${CTX_ROOT#./}"
if [ -z "${MODULE_DIR:-}" ] && [ -n "$CTX_ROOT" ]; then
    MODULE_DIR="${CTX_ROOT}/app/code"; MODULE_DIR="${MODULE_DIR#./}"
fi
MODULE_DIR="${MODULE_DIR:-$([[ -d app/code ]] && echo app/code || echo src/app/code)}"

m2_context_default RUNNER

# runner_kind tells us whether the empty RUNNER means "bare PHP on PATH" (valid) or
# "no PHP available" (invalid). Without this, an empty RUNNER is ambiguous.
m2_context_default RUNNER_KIND
RUNNER_KIND="${RUNNER_KIND:-null}"

# runner_available is true iff the context detected a usable PHP environment, whether
# that environment is a docker prefix or bare host PHP.
runner_available() {
    case "$RUNNER_KIND" in
        bare|docker-compose|docker-exec|custom) return 0 ;;
        *) return 1 ;;
    esac
}

# run_in_runner <argv...> — execute argv inside the runner environment.
# For bare mode, RUNNER is empty so the argv runs directly.
# For docker modes, RUNNER carries the wrapper command (e.g. "docker compose exec ... php").
# When the wrapper already ends in `php`, the argv is the PHP script/args to run.
# To probe file existence inside the env, callers use `runner_test_file <path>`.
runner_test_file() {
    local path="$1"
    if [ "$RUNNER_KIND" = "bare" ] || [ -z "$RUNNER" ]; then
        [ -f "$path" ]
    else
        $RUNNER test -f "$path" </dev/null 2>/dev/null
    fi
}

# runner_test_dir <path> — true iff the directory exists inside the runner environment.
runner_test_dir() {
    local path="$1"
    if [ "$RUNNER_KIND" = "bare" ] || [ -z "$RUNNER" ]; then
        [ -d "$path" ]
    else
        $RUNNER test -d "$path" </dev/null 2>/dev/null
    fi
}

m2_context_default MAGENTO_CLI

# Output of the check that runs at the moment, for its note.
CHECK_OUT="$(mktemp "${TMPDIR:-/tmp}/preflight-check.XXXXXX")"
trap 'rm -f "$CHECK_OUT"' EXIT

declare -a RESULTS

# record <name> <required:true|false> <result:pass|fail|skipped> <note>
#
# A required check (required=true) marked "skipped" is treated as a failure: the deploy
# docs say PHPUnit and setup:db:status are required for all deploys, so a missing tool
# must NOT silently green-light a --dry-run. To intentionally allow skipping, the
# caller must pass required=false (i.e. the check is downgraded to optional).
record() {
    local name="$1" required="$2" result="$3" note="$4"
    # Sanitize note for safe JSON: escape backslashes (a PHP class name in a tool's output), then quotes.
    note="${note//\\/\\\\}"
    note="${note//\"/\\\"}"
    # No control character is valid in a JSON string: newlines, tabs, and the colour codes of a tool.
    note="$(printf '%s' "$note" | LC_ALL=C tr '\000-\037\177' ' ')"
    RESULTS+=("$(printf '{"name":"%s","required":%s,"result":"%s","note":"%s"}' \
        "$name" "$required" "$result" "$note")")
    if [ "$required" = "true" ] && { [ "$result" = "skipped" ] || [ "$result" = "fail" ]; }; then
        FAILED=1
    fi
}

# run_check <name> <required:true|false> <cmd...>
#
# argv-safe replacement for the old eval-based wrapper. Pass each command argument as a
# separate positional argument so quoting is preserved and no shell interpolation runs.
# Example: run_check "phpcs" "true" vendor/bin/phpcs --standard=Magento2 src/app/code/Acme/Foo
run_check() {
    local name="$1" required="$2"
    shift 2
    if "$@" >"$CHECK_OUT" 2>&1; then
        record "$name" "$required" "pass" "exit 0"
        return 0
    else
        local exit_code=$?
        local note
        note="$(head -c 500 "$CHECK_OUT" | tr -d '\n')"
        record "$name" "$required" "fail" "exit ${exit_code}: ${note}"
        if [ "$required" = "true" ]; then
            FAILED=1
        fi
        return $exit_code
    fi
}

FAILED=0

# The Magento root — where app/etc/config.php lives for the enabled-state check, and the base the
# module resolver searches from. MODULE_DIR is e.g. src/app/code or app/code; the root sits one level
# above app/code.
case "$MODULE_DIR" in
    */app/code) MAGENTO_ROOT_FOR_DEPS="${MODULE_DIR%/app/code}" ;;
    app/code)   MAGENTO_ROOT_FOR_DEPS="." ;;
    *)          MAGENTO_ROOT_FOR_DEPS="" ;;
esac
# The Magento root for m2_runner_path and m2_stack_shared: what MODULE_DIR implies, else the context.
MAGENTO_ROOT="${MAGENTO_ROOT_FOR_DEPS:-${CTX_ROOT:-.}}"

# in_container: commands go through a runner that works in the Magento root of a container.
in_container() {
    [ -n "$RUNNER" ] || return 1
    case "$RUNNER_KIND" in docker-compose|docker-exec|custom) return 0 ;; *) return 1 ;; esac
}

# tool_bin <vendor/bin/…> — the tool as the runner sees it. Bare PHP works in the project root.
tool_bin() {
    if in_container || [ "$MAGENTO_ROOT" = "." ]; then printf '%s' "$1"; else printf '%s' "${MAGENTO_ROOT}/$1"; fi
}

# Where modules live beyond app/code. Two lookups only knew ${MODULE_DIR}/<Vendor>/<Module>:
#   * the SUPPLIED modules — so a module installed with Composer (vendor/<vendor>/<package>), or
#     worked on from a dev-packages/<package> clone, failed module-registration and dependency-graph
#     as "missing" and could never pass `deploy --dry-run`, which is release's Phase 2;
#   * their <sequence> targets, which otherwise counted only if composer.lock carried
#     extra.magento.module-name (almost no package does) or a package named exactly
#     "vendor/modulename" — so a dependency on Acme_FileAttachment, shipped as
#     acme/module-file-attachment, failed as "not on disk or in composer.lock" while it sat
#     installed and enabled in vendor/.
# The resolver lists every module it can locate, first hit wins per module name:
#   1. each SUPPLIED module at ${MODULE_DIR}/<Vendor>/<Module>                 → app/code
#   2. every module a package declares in vendor/*/*/etc/module.xml or
#      vendor/*/*/src/etc/module.xml                                          → vendor
#   3. every module a working copy declares in dev-packages/*/etc/module.xml or
#      dev-packages/*/src/etc/module.xml                                      → dev-packages
# each under the Magento root, the cwd and src/. A package counts only for the module its module.xml
# DECLARES as the top-level <module name>; a <sequence> child that merely names a module does not.
# Magento_* modules are listed only when supplied: the graph treats every Magento_* target as present.
# One "<Module><TAB><dir><TAB><source>" line per module, written to a FILE rather than a variable —
# on a large install the list can outgrow the kernel's size limit for one environment string.
# Columns 4 and 5: "host" or "runner" (the directory exists only behind the runner, and is given as
# the runner sees it), and a module.xml of that module that the host can read.
MODULE_LOCATIONS_FILE="$(mktemp "${TMPDIR:-/tmp}/preflight-modules.XXXXXX")"
VENDOR_MIRROR="$(mktemp -d "${TMPDIR:-/tmp}/preflight-vendor.XXXXXX")"
trap 'rm -rf "$CHECK_OUT" "$MODULE_LOCATIONS_FILE" "$VENDOR_MIRROR"' EXIT

# vendor/ that the stack profile does not share is not read from the host. VENDOR_SOURCE: host, runner
# (listed by the runner), or none (not looked up: VENDOR_NOTE says why, and every note about a module
# that was not found carries it, so "not found" is never read as "not installed").
VENDOR_SOURCE="host"
VENDOR_NOTE=""
if ! m2_stack_shared vendor; then
    VENDOR_SOURCE="none"
    if in_container; then
        # shellcheck disable=SC2086,SC2016  # RUNNER is a command prefix; the script runs in the container
        if $RUNNER sh -c 'for f in vendor/*/*/etc/module.xml vendor/*/*/src/etc/module.xml; do
                [ -f "$f" ] || continue; printf "\n@@M2-FILE %s\n" "$f"; cat "$f"; done' \
                </dev/null > "${VENDOR_MIRROR}/listing" 2>/dev/null; then
            VENDOR_SOURCE="runner"
        else
            VENDOR_NOTE="vendor/ is not shared with the host and the runner '${RUNNER}' did not list it, so modules in vendor/ were NOT looked up"
        fi
    else
        VENDOR_NOTE="vendor/ is not shared with the host and there is no container runner (runner_kind '${RUNNER_KIND}'), so modules in vendor/ were NOT looked up"
    fi
    [ -z "$VENDOR_NOTE" ] || m2_warn "$VENDOR_NOTE"
fi

if command -v python3 >/dev/null 2>&1; then
    MODULES="$MODULES" MODULE_DIR="$MODULE_DIR" MAGENTO_ROOT_FOR_DEPS="${MAGENTO_ROOT_FOR_DEPS:-.}" \
        VENDOR_SOURCE="$VENDOR_SOURCE" VENDOR_MIRROR="$VENDOR_MIRROR" \
        python3 -I - > "$MODULE_LOCATIONS_FILE" <<'PY'
import glob
import os
import re
import xml.etree.ElementTree as ET

mods = os.environ['MODULES'].split()
mdir = os.environ['MODULE_DIR']
roots = list(dict.fromkeys([os.environ.get('MAGENTO_ROOT_FOR_DEPS') or '.', '.', 'src']))

vendor_source = os.environ.get('VENDOR_SOURCE', 'host')
mirror = os.environ.get('VENDOR_MIRROR', '')

found = {}
for m in mods:
    d = os.path.join(mdir, m.replace('_', '/'))
    if os.path.isfile(os.path.join(d, 'registration.php')) \
            or os.path.isfile(os.path.join(d, 'etc', 'module.xml')):
        found[m] = (d, 'app/code', 'host', os.path.join(d, 'etc', 'module.xml'))


def declared_name(module_xml):
    """The top-level <module name> a module.xml declares, or None."""
    try:
        with open(module_xml, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        text = re.sub(r'\sxmlns(:\w+)?="[^"]+"', '', text)
        text = re.sub(r'\sxsi:\w+="[^"]+"', '', text)
        node = ET.fromstring(text).find('module')
    except (OSError, ET.ParseError):
        return None
    return node.get('name') if node is not None else None


def runner_vendor():
    """The module.xml files the runner listed: (path behind the runner, copy the host can read)."""
    try:
        with open(os.path.join(mirror, 'listing'), encoding='utf-8', errors='replace') as fh:
            chunks = fh.read().split('\n@@M2-FILE ')[1:]
    except OSError:
        return
    for number, chunk in enumerate(sorted(chunks)):
        path, _, text = chunk.partition('\n')
        path = path.strip()
        if not re.fullmatch(r'vendor/[^/]+/[^/]+(/src)?/etc/module\.xml', path):
            continue
        copy = os.path.join(mirror, '%d.xml' % number)
        with open(copy, 'w', encoding='utf-8') as fh:
            fh.write(text)
        yield path, copy


def take(module_xml, readable, source, where):
    name = declared_name(readable)
    if not name or name in found or (name.startswith('Magento_') and name not in mods):
        return
    module_root = os.path.dirname(os.path.dirname(module_xml))
    found[name] = (os.path.normpath(module_root), source, where, readable)


if vendor_source == 'runner':
    for module_xml, copy in runner_vendor():
        take(module_xml, copy, 'vendor', 'runner')

for source, patterns in (
        ('vendor', ('vendor/*/*/etc/module.xml', 'vendor/*/*/src/etc/module.xml')),
        ('dev-packages', ('dev-packages/*/etc/module.xml', 'dev-packages/*/src/etc/module.xml'))):
    if source == 'vendor' and vendor_source != 'host':
        continue
    for root in roots:
        for pattern in patterns:
            for module_xml in sorted(glob.glob(os.path.join(root, pattern))):
                take(module_xml, module_xml, source, 'host')

for name, row in found.items():
    print('%s\t%s\t%s\t%s\t%s' % ((name,) + row))
PY
fi

# module_path <Module> — the directory the module resolved to; otherwise its conventional
# ${MODULE_DIR} location, so a failure note still names where it was expected.
module_path() {
    local resolved fallback="${MODULE_DIR}/${1//_/\/}"
    resolved="$(awk -F'\t' -v m="$1" '$1 == m { print $2; exit }' "$MODULE_LOCATIONS_FILE")"
    printf '%s' "${resolved:-$fallback}"
}

# module_origin <Module> — app/code | vendor | dev-packages, or empty when it resolved nowhere.
module_origin() {
    awk -F'\t' -v m="$1" '$1 == m { print $3; exit }' "$MODULE_LOCATIONS_FILE"
}

# module_where <Module> — "runner" when its directory exists only behind the runner, else "host".
module_where() {
    local where
    where="$(awk -F'\t' -v m="$1" '$1 == m { print $4; exit }' "$MODULE_LOCATIONS_FILE")"
    printf '%s' "${where:-host}"
}

# module_runner_path <Module> [<sub path>] — the module's path for a command behind the runner.
module_runner_path() {
    local path
    path="$(module_path "$1")${2:+/$2}"
    if [ "$(module_where "$1")" = "runner" ]; then printf '%s' "$path"; else m2_runner_path "$path"; fi
}

# module_has_file <Module> <sub path> — asked where the module is.
module_has_file() {
    if [ "$(module_where "$1")" = "runner" ]; then
        # shellcheck disable=SC2086
        $RUNNER test -f "$(module_path "$1")/$2" </dev/null 2>/dev/null
    else
        [ -f "$(module_path "$1")/$2" ]
    fi
}

# Required: module registration files exist
for mod in $MODULES; do
    path="$(module_path "$mod")"
    origin="$(module_origin "$mod")"
    [ "$(module_where "$mod")" = "runner" ] && origin="${origin}, in the container"
    if module_has_file "$mod" registration.php; then
        record "module-registration:${mod}" "true" "pass" "${path}/registration.php exists (resolved from ${origin:-app/code})"
    elif [ -n "$origin" ]; then
        record "module-registration:${mod}" "true" "fail" "missing ${path}/registration.php (etc/module.xml resolved from ${origin})"
        FAILED=1
    else
        record "module-registration:${mod}" "true" "fail" "missing ${path}/registration.php; no vendor/ or dev-packages/ package declares ${mod} in its etc/module.xml either${VENDOR_NOTE:+. ${VENDOR_NOTE}}"
        FAILED=1
    fi
done

# Optional but valuable: composer validate per module. Composer of the host reads the host path; a
# host without one, or a module that only the container has, goes through the runner.
HOST_COMPOSER=0
command -v composer >/dev/null 2>&1 && HOST_COMPOSER=1
if [ "$HOST_COMPOSER" = 1 ] || in_container; then
    for mod in $MODULES; do
        path="$(module_path "$mod")"
        if ! module_has_file "$mod" composer.json; then
            record "composer-validate:${mod}" "false" "skipped" "no composer.json in ${path}"
        elif [ "$HOST_COMPOSER" = 1 ] && [ "$(module_where "$mod")" = "host" ]; then
            run_check "composer-validate:${mod}" "true" composer validate --no-check-publish "${path}/composer.json"
        elif in_container; then
            # shellcheck disable=SC2206
            runner_argv=($RUNNER)
            run_check "composer-validate:${mod}" "true" "${runner_argv[@]}" composer validate --no-check-publish \
                "$(module_runner_path "$mod" composer.json)" </dev/null
        else
            record "composer-validate:${mod}" "false" "skipped" "the module is only in the container and there is no runner"
        fi
    done
else
    record "composer-validate" "false" "skipped" "composer not available"
fi

# Required: dependency graph (cycles, missing sequence targets)
if command -v python3 >/dev/null 2>&1; then
    # MAGENTO_ROOT_FOR_DEPS (resolved above) locates app/etc/config.php for the enabled-state
    # check; MODULE_LOCATIONS_FILE says where modules outside app/code actually are.
    dep_out="$(MODULES="$MODULES" MODULE_DIR="$MODULE_DIR" MODULE_LOCATIONS_FILE="$MODULE_LOCATIONS_FILE" \
        COMPOSER_LOCK="${COMPOSER_LOCK:-$([[ -f "${MAGENTO_ROOT}/composer.lock" ]] && echo "${MAGENTO_ROOT}/composer.lock" || { [[ -f composer.lock ]] && echo composer.lock || echo src/composer.lock; })}" \
        MAGENTO_ROOT_FOR_DEPS="${MAGENTO_ROOT_FOR_DEPS:-.}" \
        MAGENTO_CLI="$MAGENTO_CLI" VENDOR_NOTE="$VENDOR_NOTE" \
        python3 -I - <<'PY' 2>&1
"""Validate the dependency graph implied by the supplied modules.

Requirements (from pre-flight-checks.md and deploy-plan-templates.md):
  - No cycles among supplied modules.
  - Every <sequence>/<module name="..."> target must exist either:
      a) on disk under MODULE_DIR, or
      b) in composer.lock as an installed package (covers vendor modules).
  - Missing targets fail preflight before deploy is attempted.

Best-effort design: when COMPOSER_LOCK is absent we skip the vendor existence check and
flag missing on-disk modules as warnings instead of failures, so preflight still works
for repos without a lockfile.
"""
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

mods = os.environ['MODULES'].split()
mdir = os.environ['MODULE_DIR']
lock_path = os.environ.get('COMPOSER_LOCK', '')

# Where the shell's resolver located modules: each SUPPLIED module (app/code, vendor/ or
# dev-packages/), and every third-party module a vendor/ or dev-packages/ package declares.
locations = {}
readable_xml = {}   # module -> a module.xml the host can read, for a module that only the container has
try:
    with open(os.environ.get('MODULE_LOCATIONS_FILE') or os.devnull, encoding='utf-8') as fh:
        for line in fh:
            parts = line.rstrip('\n').split('\t')
            if len(parts) >= 2:
                locations[parts[0]] = parts[1]
            if len(parts) >= 5 and parts[3] == 'runner':
                readable_xml[parts[0]] = parts[4]
except OSError:
    pass


def module_xml_path(module_name):
    # Only a SUPPLIED module is read from where the resolver found it. A transitive dependency keeps
    # the MODULE_DIR lookup, so a vendor module stays a leaf of the graph, as documented below.
    if module_name in mods and module_name in readable_xml:
        return readable_xml[module_name]
    base = locations.get(module_name) if module_name in mods else None
    base = base or os.path.join(mdir, module_name.replace('_', '/'))
    return os.path.join(base, 'etc', 'module.xml')


def load_module_xml(module_name):
    """Parse one module's etc/module.xml and return the list of <sequence> dependencies.

    Returns None when the module's module.xml is not on disk (the caller decides if that
    is a hard failure for supplied modules or a leaf for transitive deps).
    """
    p = module_xml_path(module_name)
    if not os.path.exists(p):
        return None
    try:
        text = open(p).read()
        # Strip xmlns and xsi:* attributes so ET doesn't choke on namespace prefixes.
        text = re.sub(r'\sxmlns(:\w+)?="[^"]+"', '', text)
        text = re.sub(r'\sxsi:\w+="[^"]+"', '', text)
        root = ET.fromstring(text)
    except ET.ParseError as exc:
        print(f"FAIL: cannot parse {p}: {exc}")
        sys.exit(1)
    declared = []
    for seq in root.iter('sequence'):
        for child in seq.findall('module'):
            name = child.get('name')
            if name:
                declared.append(name)
    return declared


# 1. Load module.xml for every supplied module (hard failure if missing) AND for any
#    transitive local dependency reachable from those modules. This lets cycle detection
#    catch loops that include local modules outside the supplied list.
deps = {}   # module_name -> list of dependency module_names (loaded from disk)
worklist = list(mods)
visited = set()
for m in mods:
    declared = load_module_xml(m)
    if declared is None:
        print(f"FAIL: missing {module_xml_path(m)}")
        sys.exit(1)
    deps[m] = declared
    visited.add(m)

# Walk transitively. Local modules contribute their edges; vendor modules (no on-disk
# module.xml under MODULE_DIR) are leaves and stay out of `deps`.
pending = []
for m in mods:
    pending.extend(deps[m])
while pending:
    d = pending.pop()
    if d in visited:
        continue
    visited.add(d)
    sub = load_module_xml(d)
    if sub is None:
        # Not a local module — leaf for cycle purposes. Existence is still verified later.
        continue
    deps[d] = sub
    pending.extend(sub)

# 2. Build the set of "known" module names: anything supplied, anything resolvable from
#    on-disk module.xml under MODULE_DIR, anything listed in composer.lock as a
#    magento2-module package.
known = set(mods)
# Every module an installed vendor/ package or a dev-packages/ working copy declares. composer.lock
# alone cannot answer this: it names PACKAGES (acme/module-file-attachment), not modules
# (Acme_FileAttachment), and almost no package sets extra.magento.module-name.
known.update(locations)

# Discover on-disk modules (scan MODULE_DIR for */*/etc/module.xml).
if os.path.isdir(mdir):
    for vendor_dir in os.listdir(mdir):
        vendor_path = os.path.join(mdir, vendor_dir)
        if not os.path.isdir(vendor_path):
            continue
        for module_dir in os.listdir(vendor_path):
            mxml = os.path.join(vendor_path, module_dir, 'etc', 'module.xml')
            if os.path.exists(mxml):
                known.add(f"{vendor_dir}_{module_dir}")

# Discover vendor modules from composer.lock.
if lock_path and os.path.exists(lock_path):
    try:
        lock = json.load(open(lock_path))
        for pkg in lock.get('packages', []) + lock.get('packages-dev', []):
            extra = pkg.get('extra', {})
            for mod_id in (extra.get('magento', {}).get('module-name'), ):
                if mod_id:
                    known.add(mod_id)
            # Some packages declare module name via Magento\Framework registration; fall
            # back to package-name → Vendor_Module heuristic for `magento2-module` types.
            if pkg.get('type') == 'magento2-module':
                # composer name is e.g. "vendor/module-name"; module identifier is
                # typically Vendor_Module. We accept anything matching that shape that's
                # listed in <sequence> later.
                pass  # heuristic capture happens in the missing-target check below.
        # Also capture every package name string so a sequence referencing a vendor name
        # at least matches against composer presence.
        composer_names = {
            pkg.get('name') for pkg in lock.get('packages', []) + lock.get('packages-dev', [])
        }
    except (json.JSONDecodeError, OSError) as exc:
        composer_names = set()
        print(f"WARN: composer.lock unreadable: {exc}", file=sys.stderr)
else:
    composer_names = set()

# 3. Verify every <sequence> dependency exists somewhere.
missing_targets = []
for m, lst in deps.items():
    for d in lst:
        if d in known:
            continue
        # As a last resort, accept the dependency if any composer.lock package's name
        # matches lowercased "vendor/module" form.
        guess = d.lower().replace('_', '/')
        if guess in composer_names:
            continue
        # Magento core modules (Magento_*) are present via magento/magento2-base. We
        # always consider Magento_* known to avoid flagging legitimate core deps.
        if d.startswith('Magento_'):
            continue
        missing_targets.append((m, d))

if missing_targets:
    print("FAIL: missing <sequence> targets:")
    for parent, dep in missing_targets:
        print(f"  {parent} declares dependency on {dep}, which is not on disk or in composer.lock")
    if os.environ.get('VENDOR_NOTE'):
        print(f"  Note: {os.environ['VENDOR_NOTE']}.")
    sys.exit(1)

# 3b. Enabled-state verification for external sequence targets.
#
# A module can depend (via <sequence>) on another module that exists on disk or in
# composer.lock but is currently disabled. Magento's `setup:upgrade` then fails at
# enable time. Preflight must catch this before any state change.
#
# Strategy:
#   - Build the set of "external sequence targets": deps[supplied_module] entries that
#     are NOT themselves being supplied to this deploy (i.e. the user is not enabling
#     them in this run) and that ARE local (have on-disk module.xml).
#   - Read enabled state from app/etc/config.php's `modules` array.
#   - When the Magento CLI is also available, the caller's outer shell layer can run
#     `module:status --enabled` as a richer source; we use config.php here because the
#     python block runs without shell access.
#   - Fail when any external sequence target is present but disabled (=0).
#   - When config.php is absent (fresh project), record uncertainty as a non-fatal note
#     so the rest of the graph check still runs.

supplied = set(mods)
# All external sequence targets — local custom modules, vendor modules from composer.lock,
# Magento core modules — except those already in the deploy list. Each is a candidate for
# the enabled-state check.
external_all_deps = set()
for m in mods:
    for d in deps.get(m, []):
        if d in supplied:
            continue
        external_all_deps.add(d)

magento_root = os.environ.get('MAGENTO_ROOT_FOR_DEPS', '.')
config_php_candidates = [
    os.path.join(magento_root, 'app', 'etc', 'config.php'),
    'app/etc/config.php',
]
config_php = next((p for p in config_php_candidates if os.path.isfile(p)), '')

disabled_deps = []
enabled_check_status = 'skipped'
enabled_check_reason = ''
enabled_check_targets = 0
if external_all_deps:
    if not config_php:
        enabled_check_reason = (
            "external sequence targets exist but app/etc/config.php is missing; "
            "cannot verify enabled state"
        )
    else:
        # Parse the modules array from config.php. Format:
        #   'modules' => [ 'Vendor_Module' => 1, ... ]
        text = open(config_php).read()
        modules_match = re.search(
            r"'modules'\s*=>\s*\[(?P<body>.*?)\]\s*,?\s*\]?",
            text,
            re.DOTALL,
        )
        module_states = {}
        if modules_match:
            body = modules_match.group('body')
            for m_kv in re.finditer(r"'([A-Za-z0-9_]+)'\s*=>\s*(\d)", body):
                module_states[m_kv.group(1)] = int(m_kv.group(2))
        if not module_states:
            enabled_check_reason = "app/etc/config.php has no parseable modules array"
        else:
            enabled_check_status = 'ran'
            for d in sorted(external_all_deps):
                state = module_states.get(d)
                if state is None:
                    # Module not yet registered in config.php (e.g. brand-new local module
                    # whose enable will happen during this deploy). After `setup:upgrade`
                    # it would be auto-added enabled, so treat as enabled.
                    continue
                enabled_check_targets += 1
                if state == 0:
                    disabled_deps.append(d)

if disabled_deps:
    print("FAIL: external <sequence> targets are disabled in app/etc/config.php:")
    for d in disabled_deps:
        print(f"  {d} is present but disabled — include it in this deploy or "
              f"enable it first")
    sys.exit(1)

# 4. Cycle detection across the *transitive* graph rooted at supplied modules and any
#    local dependencies loaded above. Vendor modules without on-disk module.xml are not
#    in `deps` and act as leaves.
WHITE, GRAY, BLACK = 0, 1, 2
color = {m: WHITE for m in deps}

def visit(n, stack):
    if n not in deps:
        return None
    color[n] = GRAY
    for d in deps[n]:
        if d in color and color[d] == GRAY:
            return stack + [n, d]
        if d in color and color[d] == WHITE:
            r = visit(d, stack + [n])
            if r:
                return r
    color[n] = BLACK
    return None

for m in deps:
    if color[m] == WHITE:
        cyc = visit(m, [])
        if cyc:
            print(f"FAIL: dependency cycle: {' -> '.join(cyc)}")
            sys.exit(1)

# Emit a machine-readable status line that the outer shell parses into the
# dependency-graph check note. This preserves enabled-state uncertainty in saved
# preflight JSON instead of silently passing.
if enabled_check_status == 'ran':
    print(f"ENABLED-STATE: ran ({enabled_check_targets} target(s) verified)")
elif external_all_deps:
    print(f"ENABLED-STATE: skipped ({enabled_check_reason})")
else:
    print("ENABLED-STATE: not-applicable (no external sequence targets)")

print("OK")
PY
)"
    if grep -q '^OK' <<< "$dep_out"; then
        enabled_state_line="$(echo "$dep_out" | grep '^ENABLED-STATE:' | head -1)"
        enabled_state_note="${enabled_state_line#ENABLED-STATE: }"
        record "dependency-graph" "true" "pass" "all sequence targets resolved; no cycles"
        # Surface enabled-state outcome as its own check so saved JSON preserves it.
        case "$enabled_state_note" in
            ran*)
                record "dependency-enabled-state" "true" "pass" "$enabled_state_note"
                ;;
            skipped*)
                # Skipped without app/etc/config.php (e.g. fresh project). Not a hard
                # failure — the graph itself is sound — but flag so consumers know the
                # enabled-state gate did NOT run.
                record "dependency-enabled-state" "false" "skipped" "$enabled_state_note"
                ;;
            *)
                record "dependency-enabled-state" "false" "pass" "$enabled_state_note"
                ;;
        esac
    else
        record "dependency-graph" "true" "fail" "$dep_out"
        FAILED=1
    fi
else
    record "dependency-graph" "true" "skipped" "python3 not available"
fi

# Unit tests (PHPUnit) — only for modules that actually ship a Test/Unit directory.
# A module without unit tests is a legitimate state, not a deploy blocker, so the check is
# downgraded to non-required (skipped) when there are no unit tests or phpunit is absent.
# Building Test/Unit paths for every module unconditionally (the old behaviour) made any
# test-less module fail a *required* check and never deploy (DEP-7).
# run_phpunit <cmd…> — the check passes when every test passed. PHPUnit also exits with 1 for a warning
# or notice of its own (an extension without its config, a deprecated attribute) and then prints
# "OK, but there were issues!": the tests are fine, and the note says what PHPUnit counted.
run_phpunit() {
    local exit_code=0 summary
    "$@" >"$CHECK_OUT" 2>&1 || exit_code=$?
    if [ "$exit_code" -eq 0 ]; then
        record "phpunit-unit" "true" "pass" "exit 0"
        return 0
    fi
    if grep -q 'OK, but there were issues!' "$CHECK_OUT" && ! grep -Eq 'FAILURES!|ERRORS!' "$CHECK_OUT"; then
        summary="$(grep -E '^Tests: [0-9]+' "$CHECK_OUT" | tail -n 1)"
        record "phpunit-unit" "true" "pass" "all tests passed; exit ${exit_code} is for PHPUnit's own warnings or notices: ${summary}"
        return 0
    fi
    # A Test/Unit folder without a test, as a new module has it: the same state as no folder at all.
    if grep -q '^No tests executed!' "$CHECK_OUT" && ! grep -Eq 'FAILURES!|ERRORS!' "$CHECK_OUT"; then
        record "phpunit-unit" "false" "skipped" "Test/Unit holds no test (PHPUnit: No tests executed, exit ${exit_code})"
        return 0
    fi
    record "phpunit-unit" "true" "fail" "exit ${exit_code}: $(head -c 500 "$CHECK_OUT" | tr -d '\n')"
    return "$exit_code"
}

PHPUNIT_BIN="$(tool_bin vendor/bin/phpunit)"
# Magento's unit-test config sets the bootstrap that creates factories and proxies on demand. Without it a
# test that mocks a generated class fails although the code is fine.
UNIT_CONFIG="$(tool_bin dev/tests/unit/phpunit.xml.dist)"
unit_config=()
if runner_available && runner_test_file "$UNIT_CONFIG"; then unit_config=(-c "$UNIT_CONFIG"); fi
unit_paths=()
for mod in $MODULES; do
    unit_dir="$(module_runner_path "$mod" Test/Unit)"
    if runner_test_dir "$unit_dir"; then unit_paths+=("$unit_dir"); fi
done
if [ ${#unit_paths[@]} -eq 0 ]; then
    record "phpunit-unit" "false" "skipped" "no Test/Unit directories in the deploy set"
elif runner_available && runner_test_file "$PHPUNIT_BIN"; then
    # $RUNNER may be empty (bare PHP) or a multi-word docker prefix; build argv accordingly.
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206  # intentional word-splitting of the runner prefix
        runner_argv=($RUNNER)
        run_phpunit "${runner_argv[@]}" "$PHPUNIT_BIN" ${unit_config[@]+"${unit_config[@]}"} --no-coverage --colors=never "${unit_paths[@]}" </dev/null
    else
        run_phpunit "$PHPUNIT_BIN" ${unit_config[@]+"${unit_config[@]}"} --no-coverage --colors=never "${unit_paths[@]}"
    fi
else
    record "phpunit-unit" "false" "skipped" "phpunit not available (runner_kind='${RUNNER_KIND}', RUNNER='${RUNNER}') but Test/Unit dirs exist — install phpunit to run them"
fi

# Required: setup:db:status — interpret the result rather than treating any non-zero exit
# as failure. `setup:db:status` returns non-zero PRECISELY when there are pending changes,
# which is the normal reason to deploy: the deploy plan runs setup:upgrade to apply them.
# So pending-changes ⇒ PASS (with a note); only a real error or a downgrade / manual-action
# state ⇒ FAIL. The old "any non-zero ⇒ fail" aborted every legitimate deploy (DEP-1).
if [ -n "$MAGENTO_CLI" ]; then
    if $MAGENTO_CLI setup:db:status </dev/null >"$CHECK_OUT" 2>&1; then
        record "db-status" "true" "pass" "no pending schema/data changes"
    else
        note="$(head -c 500 "$CHECK_OUT" | tr -d '\n')"
        if grep -qiE 'newer than|downgrade|roll ?back|manual' "$CHECK_OUT"; then
            # Code is older than the DB, or a manual rollback is required — setup:upgrade
            # will NOT fix this. Block the deploy.
            record "db-status" "true" "fail" "manual action required: ${note}"
            FAILED=1
        elif grep -qiE "setup:upgrade|out.?dated|out of date|update your db" "$CHECK_OUT"; then
            # Ordinary pending schema/data changes — applied by the deploy's setup:upgrade.
            record "db-status" "true" "pass" "pending changes will be applied by setup:upgrade: ${note}"
        else
            # Unrecognised non-zero exit — surface it as a failure rather than guess.
            record "db-status" "true" "fail" "setup:db:status error: ${note}"
            FAILED=1
        fi
    fi
else
    # Required check: no Magento CLI means we cannot verify DB state. Fail rather than skip
    # so a --dry-run cannot green-light a release without a runnable Magento install.
    record "db-status" "true" "fail" "magento CLI not available"
fi

# Required (production): composer install --dry-run. Composer of the host, told where the Magento root
# is; a host without one asks the runner, which works in that root.
if [ "$ENV" = "production" ]; then
    composer_dir=""
    for dir in "$MAGENTO_ROOT" . src; do
        if [ -f "${dir}/composer.json" ]; then composer_dir="$dir"; break; fi
    done
    if [ -z "$composer_dir" ]; then
        record "composer-install-dryrun" "true" "fail" "no composer.json found in ${MAGENTO_ROOT}, the project root or src/"
    elif command -v composer >/dev/null 2>&1; then
        run_check "composer-install-dryrun" "true" composer install --no-dev --optimize-autoloader --dry-run --working-dir="${composer_dir}"
    elif in_container; then
        # shellcheck disable=SC2206
        runner_argv=($RUNNER)
        run_check "composer-install-dryrun" "true" "${runner_argv[@]}" composer install --no-dev --optimize-autoloader --dry-run </dev/null
    else
        record "composer-install-dryrun" "true" "fail" "composer not available on PATH"
    fi
fi

# Required (production): maintenance-mode flag writeable
if [ "$ENV" = "production" ]; then
    flag_dir="var"
    [ -d "src/var" ] && flag_dir="src/var"
    [ -d "${MAGENTO_ROOT}/var" ] && flag_dir="${MAGENTO_ROOT}/var" && flag_dir="${flag_dir#./}"
    if [ -d "$flag_dir" ] && [ -w "$flag_dir" ]; then
        record "maintenance-writeable" "true" "pass" "$flag_dir is writeable"
    else
        record "maintenance-writeable" "true" "fail" "${flag_dir} not writeable; maintenance:enable would fail"
        FAILED=1
    fi
fi

build_runner_argv() {
    # Word-split $RUNNER into runner_argv if non-empty; leave runner_argv as () for bare.
    runner_argv=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        runner_argv=($RUNNER)
    fi
}

# Optional strict: PHPCS
if [ "$STRICT" = "1" ]; then
    if runner_available && runner_test_file "$(tool_bin vendor/bin/phpcs)"; then
        paths=()
        for mod in $MODULES; do paths+=("$(module_runner_path "$mod")"); done
        build_runner_argv
        run_check "phpcs" "true" "${runner_argv[@]}" "$(tool_bin vendor/bin/phpcs)" --standard=Magento2 "${paths[@]}" </dev/null
    else
        record "phpcs" "true" "fail" "--strict set but phpcs not available"
        FAILED=1
    fi
fi

# Optional strict: PHPStan
if [ "$STRICT" = "1" ]; then
    if runner_available && runner_test_file "$(tool_bin vendor/bin/phpstan)"; then
        paths=()
        for mod in $MODULES; do paths+=("$(module_runner_path "$mod")"); done
        build_runner_argv
        run_check "phpstan" "true" "${runner_argv[@]}" "$(tool_bin vendor/bin/phpstan)" analyse --level=8 "${paths[@]}" </dev/null
    else
        record "phpstan" "true" "fail" "--strict set but phpstan not available"
        FAILED=1
    fi
fi

# Required: disk space
free_kb="$(df -Pk . 2>/dev/null | awk 'NR==2 {print $4}')"
free_kb="${free_kb:-0}"
threshold_kb=1048576
if [ "$ENV" = "production" ]; then
    threshold_kb=5242880
fi
if [ "$free_kb" -ge "$threshold_kb" ]; then
    record "disk-space" "true" "pass" "${free_kb} KB free (threshold ${threshold_kb})"
else
    record "disk-space" "true" "fail" "${free_kb} KB free, need ${threshold_kb}"
    FAILED=1
fi

# Required (production): git tree clean
if [ "$ENV" = "production" ]; then
    if command -v git >/dev/null 2>&1; then
        if [ -z "$(git status --porcelain 2>/dev/null)" ]; then
            record "git-clean" "true" "pass" "working tree clean"
        else
            record "git-clean" "true" "fail" "uncommitted changes present"
            FAILED=1
        fi
    else
        record "git-clean" "true" "fail" "git not available"
        FAILED=1
    fi
fi

# Required (production): branch matches the production target (pre-flight-checks.md).
# A production deploy must run from the release branch — not a feature branch. PROD_BRANCH
# overrides the expected branch; with no override we accept main/master or any release/*.
if [ "$ENV" = "production" ]; then
    if command -v git >/dev/null 2>&1; then
        cur_branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '')"
        if [ -n "${PROD_BRANCH:-}" ]; then
            if [ "$cur_branch" = "$PROD_BRANCH" ]; then
                record "branch-match" "true" "pass" "on production branch ${cur_branch}"
            else
                record "branch-match" "true" "fail" "on '${cur_branch}', expected '${PROD_BRANCH}'"
                FAILED=1
            fi
        else
            case "$cur_branch" in
                main|master|release/*)
                    record "branch-match" "true" "pass" "on production branch ${cur_branch}" ;;
                ""|HEAD)
                    # `git rev-parse --abbrev-ref HEAD` prints the literal "HEAD" in detached-HEAD
                    # mode (and "" only when git errored), so both mean "not on a named branch".
                    record "branch-match" "true" "fail" "detached HEAD or not a git repo; production deploy needs a release branch"
                    FAILED=1 ;;
                *)
                    record "branch-match" "true" "fail" "on '${cur_branch}', expected main/master/release/* (set PROD_BRANCH to override)"
                    FAILED=1 ;;
            esac
        fi
    else
        record "branch-match" "true" "fail" "git not available; cannot verify production branch"
        FAILED=1
    fi
fi

# Compose JSON
joined="$(IFS=','; echo "${RESULTS[*]}")"
passed_flag="true"
[ "$FAILED" = "1" ] && passed_flag="false"
json=$(printf '{"preflight":{"env":"%s","passed":%s,"checks":[%s]}}' "$ENV" "$passed_flag" "$joined")

echo "$json"
if [ -n "${OUTPUT_FILE:-}" ]; then
    echo "$json" > "$OUTPUT_FILE"
fi

if [ "$FAILED" = "1" ]; then
    exit 1
fi
exit 0
