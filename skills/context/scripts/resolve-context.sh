#!/usr/bin/env bash
# resolve-context.sh — resolve Magento 2 project context and emit JSON to stdout.
#
# Usage:
#   ./scripts/resolve-context.sh [--no-cache | --no-write]
#
#   --no-cache  resolve again even when the cache is still valid
#   --no-write  the same, and leave the cache file as it is
#
# Reads from project root (./, ./src/, ./CLAUDE.md, ./.claude/.cache/).
# Returns a single JSON object matching references/context-schema.md.
# Exits 0 on success, even when some fields can't be resolved (those become null).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

CACHE_FILE=".claude/.cache/context.json"
USE_CACHE=true
WRITE_CACHE=true
case "${1:-}" in
    --no-cache) USE_CACHE=false ;;
    --no-write) USE_CACHE=false; WRITE_CACHE=false ;;
esac

# --- JSON parser (PHP-first, jq fallback) ---
# Usage: jget <file> <jq-path-or-php-path>
# We pass two forms because jq syntax differs from PHP array access.
jget_php() {
    local file="$1"; local path="$2"
    if command -v php >/dev/null 2>&1; then
        php -r "
            \$d = json_decode(file_get_contents('$file'), true);
            if (!is_array(\$d)) { exit(0); }
            \$keys = explode('.', '$path');
            \$v = \$d;
            foreach (\$keys as \$k) {
                if (is_array(\$v) && array_key_exists(\$k, \$v)) { \$v = \$v[\$k]; }
                else { exit(0); }
            }
            if (is_scalar(\$v)) { echo \$v; }
        " 2>/dev/null || true
    fi
}

# Read a dot-path field off a named package in composer.lock.
# Usage: lock_pkg_get <lock-file> <package-name> <dot-path>
#   lock_pkg_get composer.lock mage-os/product-community-edition extra.magento_version
#   lock_pkg_get composer.lock mage-os/product-community-edition version
#
# jget_php walks a dot path from the document root, but lock packages live in a
# `packages` ARRAY and must be found by name first — hence a separate helper.
lock_pkg_get() {
    local file="$1"; local pkg="$2"; local path="$3"
    if command -v php >/dev/null 2>&1; then
        php -r "
            \$d = json_decode(file_get_contents('$file'), true);
            if (!is_array(\$d)) { exit(0); }
            foreach (['packages', 'packages-dev'] as \$sect) {
                if (!isset(\$d[\$sect]) || !is_array(\$d[\$sect])) { continue; }
                foreach (\$d[\$sect] as \$p) {
                    if (!is_array(\$p) || (\$p['name'] ?? '') !== '$pkg') { continue; }
                    \$v = \$p;
                    foreach (explode('.', '$path') as \$k) {
                        if (is_array(\$v) && array_key_exists(\$k, \$v)) { \$v = \$v[\$k]; }
                        else { exit(0); }
                    }
                    if (is_scalar(\$v)) { echo \$v; exit(0); }
                }
            }
        " 2>/dev/null || true
    fi
}

# --- Helpers ---
# Portable JSON string escaping. Tab handling uses a literal tab via printf rather than
# sed's `\t` (BSD/macOS sed treats `\t` in the pattern as the letter "t", which corrupted
# every "t" in a value). CR/LF are stripped with tr, which understands \r/\n on GNU and BSD.
json_str() {
    printf '%s' "$1" \
        | sed 's/\\/\\\\/g; s/"/\\"/g' \
        | sed "s/$(printf '\t')/\\\\t/g" \
        | tr -d '\r' | tr -d '\n'
}
json_or_null() { if [[ -z "$1" || "$1" == "null" ]]; then printf 'null'; else printf '"%s"' "$(json_str "$1")"; fi; }
# runner is special: an EMPTY string is a real value in bare mode (callers compose
# `${runner} php ...`), so it must serialize as "" — never null. Only the no-environment
# case (runner_kind == "null") emits JSON null.
runner_json() { if [[ "${RUNNER_KIND}" == "null" ]]; then printf 'null'; else printf '"%s"' "$(json_str "${RUNNER}")"; fi; }

# --- Cache key (composer.lock + composer.json + CLAUDE.md) ---
# Portable SHA-256. macOS has no `sha256sum` (it ships `shasum`); calling a missing
# sha256sum under `set -e` hard-exited the whole resolver on stock macOS. Fall back through
# shasum and openssl, then a size-based pseudo-key as a last resort (still busts the cache on
# content change because file size is part of it for most edits).
hash_file() {
    if [[ ! -f "$1" ]]; then echo "absent"; return; fi
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d' ' -f1
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | cut -d' ' -f1
    elif command -v openssl >/dev/null 2>&1; then
        openssl dgst -sha256 "$1" | awk '{print $NF}'
    else
        echo "size-$(wc -c < "$1" | tr -d ' ')"
    fi
}
LOCK_FILE=""
if [[ -f "composer.lock" ]]; then LOCK_FILE="composer.lock"
elif [[ -f "src/composer.lock" ]]; then LOCK_FILE="src/composer.lock"; fi
JSON_FILE=""
if [[ -f "composer.json" ]]; then JSON_FILE="composer.json"
elif [[ -f "src/composer.json" ]]; then JSON_FILE="src/composer.json"; fi
CLAUDE_FILE=""
[[ -f "CLAUDE.md" ]] && CLAUDE_FILE="CLAUDE.md"
M2_FILE=""
[[ -f ".claude/m2.json" ]] && M2_FILE=".claude/m2.json"

# The cache key folds in everything that can change resolution: the lock/json/CLAUDE.md
# hashes, the optional .claude/m2.json override file, and the M2_* env overrides — so
# changing any override busts the cache instead of returning a stale result. `doc` stands for the
# plugin's own rules: raise it with a new field, or when the same input gives another value, so that a cache
# written by an older plugin version is not used.
CACHE_KEY="lock:$(hash_file "${LOCK_FILE:-/dev/null}");json:$(hash_file "${JSON_FILE:-/dev/null}");claude:$(hash_file "${CLAUDE_FILE:-/dev/null}");m2:$(hash_file "${M2_FILE:-/dev/null}");env:${M2_MAGENTO_ROOT:-}|${M2_PHP_CONTAINER:-};doc:4"

# --- Cache check ---
# The cache key busts on content change (lock/json/CLAUDE.md/m2.json hashes + env overrides),
# but runner state is NOT in the key — a container can stop without any of those changing. A
# TTL bounds how long that stale runner can be served: a cache older than the TTL is
# re-resolved even on a key match. Default 24h (the documented value); M2_CACHE_TTL overrides
# (seconds); 0 disables the TTL.
CACHE_TTL="${M2_CACHE_TTL:-86400}"
if [[ "$USE_CACHE" == "true" && -f "$CACHE_FILE" ]]; then
    cache_stale=0
    if [[ "$CACHE_TTL" -gt 0 ]] && [[ -n "$(find "$CACHE_FILE" -mmin +"$((CACHE_TTL / 60))" 2>/dev/null)" ]]; then
        cache_stale=1
    fi
    cached_key=$(jget_php "$CACHE_FILE" "cacheKey")
    if [[ "$cache_stale" == "0" && -n "$cached_key" && "$cached_key" == "$CACHE_KEY" ]]; then
        cat "$CACHE_FILE"
        exit 0
    fi
fi

# --- Magento root ---
# Detect the layout rather than assuming one. Repo-root installs have bin/magento or
# app/code at the top level; "src/" composer-template installs nest them under src/.
# M2_MAGENTO_ROOT (env) or .claude/m2.json "magento_root" override the probe. Resolved BEFORE
# vendor detection so the vendor scan looks in the correct app/code (CTX-5: a repo-root
# layout previously yielded vendor=null because the scan hardcoded src/app/code).
MAGENTO_ROOT=""
if [[ -n "${M2_MAGENTO_ROOT:-}" ]]; then
    MAGENTO_ROOT="$M2_MAGENTO_ROOT"
elif [[ -f ".claude/m2.json" ]] && command -v python3 >/dev/null 2>&1; then
    MAGENTO_ROOT=$(python3 -I -c "import json; print(json.load(open('.claude/m2.json')).get('magento_root',''))" 2>/dev/null || echo "")
fi
if [[ -z "$MAGENTO_ROOT" ]]; then
    if [[ -f "bin/magento" || -d "app/code" ]]; then
        MAGENTO_ROOT="."
    elif [[ -f "src/bin/magento" || -d "src/app/code" ]]; then
        MAGENTO_ROOT="src"
    else
        MAGENTO_ROOT="."   # neutral default when nothing is detectable yet
    fi
fi
MODULE_DIR="${MAGENTO_ROOT}/app/code"
[[ "$MAGENTO_ROOT" == "." ]] && MODULE_DIR="app/code"

# --- Execution mode (project preference) ---
# Which analysis shape the findings/RCA family uses by default: parallel read-only
# subagents ("agents") or sequential in-conversation ("inline"). Lives in the plugin's own
# override file next to magento_root/php_container — NOT in Claude Code's settings.json,
# which this plugin never parses and which silently accepts any key (so a typo there would
# fail without a single diagnostic). Precedence: a per-run --agents/--inline flag beats
# this; this beats the per-skill default.
#
# Only the two contract values are accepted. Anything else resolves to null — an
# unrecognised mode is an honest gap, never a silently invented execution shape.
EXECUTION_MODE=""
EXECUTION_MODE_SRC=""
if [[ -f ".claude/m2.json" ]] && command -v python3 >/dev/null 2>&1; then
    raw_mode=$(python3 -I -c "
import json
try:
    v = json.load(open('.claude/m2.json')).get('execution_mode')
except Exception:
    v = None
print(v if isinstance(v, str) else '')
" 2>/dev/null || echo "")
    case "$raw_mode" in
        agents|inline|auto)
            EXECUTION_MODE="$raw_mode"
            EXECUTION_MODE_SRC=".claude/m2.json:execution_mode"
            ;;
        "") ;;
        *)
            EXECUTION_MODE_SRC="unresolved: .claude/m2.json \"execution_mode\" is \"${raw_mode}\"; expected \"agents\", \"inline\" or \"auto\""
            ;;
    esac
fi

# --- Vendor resolution ---
VENDOR=""
VENDOR_SRC=""

# 1. CLAUDE.md
if [[ -f "CLAUDE.md" ]]; then
    raw=$(grep -E '^[[:space:]]*Vendor prefix[[:space:]]*:' CLAUDE.md | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/\*\*//g; s/`//g' | xargs || echo "")
    if [[ -n "$raw" && "$raw" =~ ^[A-Za-z]+$ ]]; then
        # Uppercase the first letter portably — sed's \U is GNU-only (no-op on BSD/macOS sed).
        VENDOR=$(printf '%s' "$raw" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')
        VENDOR_SRC="CLAUDE.md:Vendor prefix"
    fi
fi

# 2. {MODULE_DIR} inspection — honours the detected layout, so repo-root (app/code) and
# src/ (src/app/code) projects both resolve a vendor (CTX-5).
if [[ -z "$VENDOR" && -d "$MODULE_DIR" ]]; then
    candidates=()
    while IFS= read -r dir; do
        name=$(basename "$dir")
        [[ "$name" != "Magento" ]] && candidates+=("$name")
    done < <(find "$MODULE_DIR" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
    if [[ ${#candidates[@]} -eq 1 ]]; then
        VENDOR="${candidates[0]}"
        VENDOR_SRC="${MODULE_DIR}/${VENDOR}/ (single non-Magento dir)"
    fi
fi

# 3. composer.json `require` package-name inspection (references/vendor-resolution.md step 3).
# Pick the most frequent letters-only "{name}/module-*" vendor prefix; a tie OR a vendor that
# isn't pure letters (digits/hyphens — not a valid PascalCase Magento vendor per
# vendor-resolution.md) falls through to vendor=null so the LLM resolver asks the user. The
# composer path is passed to PHP via argv (never spliced into the code literal), so a crafted
# magento_root cannot break out of the string.
if [[ -z "$VENDOR" ]] && command -v php >/dev/null 2>&1; then
    vendor_composer=""
    [[ -f "${MAGENTO_ROOT%/}/composer.json" ]] && vendor_composer="${MAGENTO_ROOT%/}/composer.json"
    [[ -z "$vendor_composer" && -f "composer.json" ]] && vendor_composer="composer.json"
    if [[ -n "$vendor_composer" ]]; then
        cand=$(php -r '
            $d = json_decode(file_get_contents($argv[1]), true);
            $req = (is_array($d) && isset($d["require"]) && is_array($d["require"])) ? $d["require"] : [];
            $counts = [];
            foreach ($req as $k => $v) {
                if (preg_match("#^([a-z]+)/module-#", (string) $k, $m)) {
                    $counts[$m[1]] = ($counts[$m[1]] ?? 0) + 1;
                }
            }
            if (!$counts) { exit(0); }
            arsort($counts);
            $vals = array_values($counts);
            if (count($vals) > 1 && $vals[0] === $vals[1]) { exit(0); }
            echo array_key_first($counts);
        ' "$vendor_composer" 2>/dev/null || echo "")
        if [[ -n "$cand" && "$cand" =~ ^[a-z]+$ ]]; then
            VENDOR=$(printf '%s' "$cand" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')
            VENDOR_SRC="${vendor_composer}:require (most-frequent {name}/module-* vendor)"
        fi
    fi
fi

VENDOR_LOWER=""
if [[ -n "$VENDOR" ]]; then
    VENDOR_LOWER=$(printf '%s' "$VENDOR" | tr '[:upper:]' '[:lower:]')
fi

# --- Runner resolution ---
# RUNNER is the command-prefix that places subsequent argv inside a PHP-capable
# environment. For docker-based projects it is e.g. "docker compose exec -T -u magento php".
# For bare-host PHP it is EMPTY — callers compose argv directly (e.g. `${RUNNER} php -r ...`
# becomes ` php -r ...`, which works).
# RUNNER_KIND captures the mode for downstream consumers that need structured data.
RUNNER=""
RUNNER_KIND="null"
RUNNER_SRC="none"
DOCKER_USER="magento"

# A container that the user named: M2_PHP_CONTAINER, else "php_container" in .claude/m2.json. While it runs
# it wins over the CLAUDE.md hint and over detection (cli-contract.md). One that does not run is dropped.
named=""
named_src=""
if command -v docker >/dev/null 2>&1; then
    if [[ -n "${M2_PHP_CONTAINER:-}" ]]; then
        named="$M2_PHP_CONTAINER"
        named_src="M2_PHP_CONTAINER env"
    elif [[ -f ".claude/m2.json" ]] && command -v python3 >/dev/null 2>&1; then
        named=$(python3 -I -c "import json; print(json.load(open('.claude/m2.json')).get('php_container') or '')" 2>/dev/null || echo "")
        named_src=".claude/m2.json"
    fi
    if [[ -n "$named" ]] && ! grep -qxF -- "$named" <<< "$(docker ps --format '{{.Names}}' 2>/dev/null)"; then
        named=""
    fi
fi

# CLAUDE.md hint
if [[ -f "CLAUDE.md" ]]; then
    hint=$(grep -E '^[[:space:]]*(Docker prefix|Runner)[[:space:]]*:' CLAUDE.md | head -1 | sed -E 's/^[^:]*:[[:space:]]*//; s/`//g' | xargs || echo "")
    if [[ -n "$hint" && -z "$named" ]]; then
        RUNNER="$hint"
        RUNNER_KIND="custom"
        RUNNER_SRC="CLAUDE.md hint"
        # The host's own PHP needs no prefix: "php php -r …" starts nothing.
        if [[ "$hint" == "php" ]]; then RUNNER=""; RUNNER_KIND="bare"; fi
    fi
    duser=$(grep -E '^[[:space:]]*Docker user[[:space:]]*:' CLAUDE.md | head -1 | sed -E 's/^[^:]*:[[:space:]]*//' | xargs || echo "")
    [[ -n "$duser" ]] && DOCKER_USER="$duser"
fi

# Docker compose probe. The PHP service is named differently across stacks: generic `php`,
# markshust `phpfpm`, Warden `php-fpm`, ddev `web`. Match a running service by name instead
# of requiring a literal `php` (CTX-8), preferring php-named services over the generic `web`.
if [[ "$RUNNER_KIND" == "null" ]] && command -v docker >/dev/null 2>&1; then
    running_svcs="$(docker compose ps --services --filter status=running 2>/dev/null || true)"
    compose_svc="$(printf '%s\n' "$running_svcs" | grep -iE '^php(-?fpm)?$' | head -1 || true)"
    [[ -z "$compose_svc" ]] && compose_svc="$(printf '%s\n' "$running_svcs" | grep -iE '^(fpm|web)$' | head -1 || true)"
    compose_src="service: ${compose_svc}"
    # A named container that is this very service keeps the Compose command, because that sets the user.
    # Any other one is used below.
    if [[ -n "$compose_svc" && -n "$named" ]]; then
        named_id="$(docker inspect --format '{{.Id}}' "$named" 2>/dev/null || true)"
        if [[ -n "$named_id" ]] && grep -qxF -- "$named_id" <<< "$(docker compose ps -q "$compose_svc" 2>/dev/null)"; then
            compose_src="${compose_src}, ${named_src}: ${named}"
        else
            compose_svc=""
        fi
    fi
    if [[ -n "$compose_svc" ]]; then
        RUNNER="docker compose exec -T -u ${DOCKER_USER} ${compose_svc}"
        RUNNER_KIND="docker-compose"
        RUNNER_SRC="docker compose ps probe (${compose_src})"
    fi
fi

# project_containers <name>… — print the containers that belong to this project: one that mounts the
# project, a folder in it or a parent of it, or whose Compose project lives in such a folder. A name
# alone proves nothing, and a command in another project's container would change the wrong store.
project_containers() {
    [[ $# -gt 0 ]] && command -v python3 >/dev/null 2>&1 || return 0
    docker inspect --format '{{json .}}' "$@" 2>/dev/null | python3 -I -c '
import json, os, sys

# Docker Desktop puts a prefix before the host path.
PREFIXES = ("/host_mnt", "/run/desktop/mnt/host")
project = os.path.realpath(os.getcwd())


def related(path):
    for prefix in PREFIXES:
        if path.startswith(prefix + "/"):
            path = path[len(prefix):]
    if not os.path.isabs(path) or path == "/":
        return False
    path = os.path.realpath(path)
    return os.path.commonpath([project, path]) in (project, path)


for line in sys.stdin:
    if not line.strip():
        continue
    c = json.loads(line)
    labels = (c.get("Config") or {}).get("Labels") or {}
    paths = [m.get("Source") or "" for m in c.get("Mounts") or []]
    paths.append(labels.get("com.docker.compose.project.working_dir") or "")
    if any(related(p) for p in paths):
        print(c["Name"].lstrip("/"))
'
}

# Bare docker exec for a known container.
# The named container from above, else generic name patterns.
if [[ "$RUNNER_KIND" == "null" ]] && command -v docker >/dev/null 2>&1; then
    container="$named"
    container_src="$named_src"
    # Generic fallback patterns — match magento*/m2* php containers, any "<name>-php"
    # (optionally suffixed "-1"), or a bare "php" container, without naming any project.
    # Only a container of this project qualifies.
    if [[ -z "$container" ]]; then
        candidates=()
        while IFS= read -r name; do candidates+=("$name"); done < <(
            docker ps --format '{{.Names}}' 2>/dev/null \
                | grep -E '(magento.*php|m2.*php|.*-php([_-][0-9]+)?$|^php([_-][0-9]+)?$)' || true)
        if [[ ${#candidates[@]} -gt 0 ]]; then
            container="$(project_containers "${candidates[@]}" | head -1 || true)"
            if [[ -n "$container" ]]; then
                container_src="docker ps name pattern"
            else
                m2_warn "ignored ${candidates[*]}: not a container of this project." \
                    "If it is, set M2_PHP_CONTAINER or php_container in .claude/m2.json"
            fi
        fi
    fi
    if [[ -n "$container" ]]; then
        RUNNER="docker exec -i ${container}"
        RUNNER_KIND="docker-exec"
        RUNNER_SRC="docker ps probe (${container}) via ${container_src}"
    fi
fi

# Bare host PHP — RUNNER stays empty; downstream `${RUNNER} php -r ...` works.
if [[ "$RUNNER_KIND" == "null" ]] && command -v php >/dev/null 2>&1; then
    if php --version >/dev/null 2>&1; then
        RUNNER=""
        RUNNER_KIND="bare"
        RUNNER_SRC="bare php on PATH"
    fi
fi

# --- Magento CLI ---
MAGENTO_CLI="null"
MAGENTO_CLI_SRC="not available"
if [[ "$RUNNER_KIND" != "null" ]]; then
    # Runner-backed modes (docker-compose/exec/custom) execute with the Magento root as the
    # working dir, so the CLI is bin/magento. Bare host PHP runs from the workspace cwd, so in
    # a src/ layout it must be the layout-aware path src/bin/magento — a bare "bin/magento"
    # was a broken relative path there (CTX-6).
    cli_path="bin/magento"
    if [[ "$RUNNER_KIND" == "bare" && "$MAGENTO_ROOT" != "." ]]; then
        cli_path="${MAGENTO_ROOT%/}/bin/magento"
    fi
    if [[ -f "${MAGENTO_ROOT}/bin/magento" || -f "bin/magento" ]]; then
        # ${RUNNER} is empty for bare mode, so leading-space collapses naturally.
        MAGENTO_CLI="$(echo "${RUNNER} ${cli_path}" | sed 's/^ //')"
        MAGENTO_CLI_SRC="{runner} + ${cli_path} exists"
    fi
fi

# --- Composer ---
COMPOSER_CMD="null"
COMPOSER_CMD_SRC="not available"
if [[ "$RUNNER_KIND" == "docker-compose" || "$RUNNER_KIND" == "docker-exec" ]]; then
    COMPOSER_CMD="${RUNNER} composer"
    COMPOSER_CMD_SRC="{runner} + composer"
elif command -v composer >/dev/null 2>&1; then
    COMPOSER_CMD="composer"
    COMPOSER_CMD_SRC="composer on PATH"
fi

# --- Edition & Magento version ---
EDITION="null"
EDITION_SRC=""
MAGENTO_VERSION="null"
MAGENTO_VERSION_SRC=""
DISTRIBUTION_VERSION="null"
DISTRIBUTION_VERSION_SRC=""
PHP_CONSTRAINT="null"
FRAMEWORK_CONSTRAINT="null"

COMPOSER_JSON="${MAGENTO_ROOT}/composer.json"
[[ ! -f "$COMPOSER_JSON" && -f "composer.json" ]] && COMPOSER_JSON="composer.json"
COMPOSER_LOCK="${MAGENTO_ROOT}/composer.lock"
[[ ! -f "$COMPOSER_LOCK" && -f "composer.lock" ]] && COMPOSER_LOCK="composer.lock"

# IMPORTANT (CTX-Compound): strip operator CHARACTERS only — deliberately NOT the space —
# because this sed does not PARSE the constraint, it deletes characters. A simple
# constraint ("~2.4.6") strips cleanly to "2.4.6", but a compound/range constraint
# (">=2.4.6 <2.4.8") used to strip the space too and glue the two bounds into "2.4.62.4.8"
# — a PLAUSIBLE-LOOKING but WRONG version that compares cleanly and can silently fall
# outside an affected CVE range. That is a silent false negative, worse than failing
# closed. Leaving the space in place means the shape regex below (which has no room for
# whitespace) rejects any leftover space instead of us trusting a concatenation.
#
# This helper originated in the Mage-OS distribution_version fallback (the fix for the
# same bug class there) and is shared here so every constraint-to-version site applies the
# identical strip-then-validate discipline rather than inventing a second, divergent one.
# Callers pass a shape regex because the accepted shape differs: `magento_version` must be
# a full THREE-component release ("2.4.6" or "2.4.6-p3" — see MAGENTO_VERSION_SHAPE below),
# because range-matching consumers (the BC-break matrix) need a full release; Mage-OS
# `distribution_version` legitimately accepts a looser N-component shape (its own release
# numbering, e.g. "3.2", is not a Magento version and has no such constraint).
#
# Echoes the validated version and returns 0 on success; echoes nothing and returns 1 on
# failure — callers MUST null out and record a reason naming the raw constraint rather
# than publishing a glued/partial value.
resolve_pinned_version() {
    local raw="$1" shape="$2" stripped
    stripped=$(printf '%s' "$raw" | sed -E 's/[~^>=<*]//g' | head -c 40)
    if [[ -n "$stripped" && "$stripped" =~ $shape ]]; then
        printf '%s' "$stripped"
        return 0
    fi
    return 1
}
MAGENTO_VERSION_SHAPE='^[0-9]+\.[0-9]+\.[0-9]+(-p[0-9]+)?$'

# The magento/* editions (commerce-cloud, commerce, open-source) mirror distribution_version
# onto magento_version — for them the distribution IS Magento. When magento_version could
# not be resolved (MAGENTO_VERSION="null"), the mirror must say so honestly rather than
# tacking "(mirrors magento_version)" onto an already-unresolved reason, or — worse —
# silently carrying forward a stale/glued value from before this function ran.
mirror_distribution_version() {
    DISTRIBUTION_VERSION="$MAGENTO_VERSION"
    if [[ "$MAGENTO_VERSION" == "null" ]]; then
        DISTRIBUTION_VERSION_SRC="unresolved: magento_version could not be resolved (see resolution_source.magento_version) — distribution_version mirrors it and is therefore also unresolved"
    else
        DISTRIBUTION_VERSION_SRC="${MAGENTO_VERSION_SRC} (mirrors magento_version)"
    fi
}

if [[ -f "$COMPOSER_JSON" ]] && command -v php >/dev/null 2>&1; then
    ent=$(jget_php "$COMPOSER_JSON" "require.magento/product-enterprise-edition")
    com=$(jget_php "$COMPOSER_JSON" "require.magento/product-community-edition")
    cloud=$(jget_php "$COMPOSER_JSON" "require.magento/magento-cloud-metapackage")
    mageos=$(jget_php "$COMPOSER_JSON" "require.mage-os/product-community-edition")
    if [[ -n "$cloud" ]]; then
        # Commerce Cloud ships the cloud metapackage on top of the enterprise edition.
        EDITION="commerce-cloud"
        EDITION_SRC="${COMPOSER_JSON}:magento/magento-cloud-metapackage"
        # ent takes precedence when present (matches pre-fix behaviour); name whichever
        # field's constraint was actually used in the failure reason below, not always
        # the cloud metapackage, so a reader can see exactly what could not be parsed.
        if [[ -n "$ent" ]]; then
            mv_field="magento/product-enterprise-edition"
            mv_raw="$ent"
        else
            mv_field="magento/magento-cloud-metapackage"
            mv_raw="$cloud"
        fi
        if val=$(resolve_pinned_version "$mv_raw" "$MAGENTO_VERSION_SHAPE"); then
            MAGENTO_VERSION="$val"
            MAGENTO_VERSION_SRC="$EDITION_SRC"
        else
            MAGENTO_VERSION="null"
            MAGENTO_VERSION_SRC="unresolved: the ${mv_field} constraint (\"${mv_raw}\") could not be parsed into a single version"
        fi
        mirror_distribution_version
    elif [[ -n "$ent" ]]; then
        EDITION="commerce"
        EDITION_SRC="${COMPOSER_JSON}:magento/product-enterprise-edition"
        if val=$(resolve_pinned_version "$ent" "$MAGENTO_VERSION_SHAPE"); then
            MAGENTO_VERSION="$val"
            MAGENTO_VERSION_SRC="$EDITION_SRC"
        else
            MAGENTO_VERSION="null"
            MAGENTO_VERSION_SRC="unresolved: the magento/product-enterprise-edition constraint (\"${ent}\") could not be parsed into a single version"
        fi
        mirror_distribution_version
    elif [[ -n "$com" ]]; then
        EDITION="open-source"
        EDITION_SRC="${COMPOSER_JSON}:magento/product-community-edition"
        if val=$(resolve_pinned_version "$com" "$MAGENTO_VERSION_SHAPE"); then
            MAGENTO_VERSION="$val"
            MAGENTO_VERSION_SRC="$EDITION_SRC"
        else
            MAGENTO_VERSION="null"
            MAGENTO_VERSION_SRC="unresolved: the magento/product-community-edition constraint (\"${com}\") could not be parsed into a single version"
        fi
        mirror_distribution_version
    elif [[ -n "$mageos" ]]; then
        # Mage-OS — the community fork; its product metapackage is mage-os/product-community-edition.
        EDITION="mage-os"
        EDITION_SRC="${COMPOSER_JSON}:mage-os/product-community-edition"
        # Mage-OS versions its distribution INDEPENDENTLY of Magento: Mage-OS 3.2.0 is
        # based on Magento 2.4.9. So — unlike every branch above — the `require`
        # constraint here is NOT a Magento version, and stripping its operators yields
        # "3.2.0", which matches no 2.4.x range in the BC-break matrix or any other
        # range-matching consumer. That produced silent false negatives on security scans.
        #
        # The base is published as extra.magento_version on the metapackage; composer.lock
        # carries the installed, pinned metadata, so it is the source of truth.
        base=""
        [[ -f "$COMPOSER_LOCK" ]] && base=$(lock_pkg_get "$COMPOSER_LOCK" "mage-os/product-community-edition" "extra.magento_version")
        if [[ -n "$base" ]]; then
            MAGENTO_VERSION="$base"
            MAGENTO_VERSION_SRC="${COMPOSER_LOCK}:mage-os/product-community-edition:extra.magento_version"
        else
            # Honest gap: with no lock entry we cannot map the distribution version onto a
            # Magento base. Falling back to the constraint would resurrect the bug above,
            # so leave it null and say why — downstream can probe the CLI or ask the user.
            MAGENTO_VERSION="null"
            MAGENTO_VERSION_SRC="unresolved: no composer.lock entry for mage-os/product-community-edition (Mage-OS distribution version is not a Magento version)"
        fi

        # Distribution version = the Mage-OS release actually installed (3.2.0), as
        # opposed to the Magento base it is built on (2.4.9). This is the patch-level
        # signal: 3.0.0/3.1.0/3.2.0 all report base 2.4.9, so magento_version alone
        # cannot tell a patched store from an unpatched one.
        #
        # Unlike the base, the composer.json constraint IS a distribution constraint —
        # so stripping it is a legitimate fallback here, exactly as the magento/*
        # branches do. Note the deliberate asymmetry with MAGENTO_VERSION above, where
        # that same fallback is the bug this file guards against.
        dist=""
        [[ -f "$COMPOSER_LOCK" ]] && dist=$(lock_pkg_get "$COMPOSER_LOCK" "mage-os/product-community-edition" "version")
        if [[ -n "$dist" ]]; then
            DISTRIBUTION_VERSION="$dist"
            DISTRIBUTION_VERSION_SRC="${COMPOSER_LOCK}:mage-os/product-community-edition:version"
        else
            # Delegate to resolve_pinned_version (defined above) — the same
            # strip-operator-characters-not-the-space, then-validate discipline this
            # branch originated, now shared with the magento/* magento_version branches.
            # The shape here is deliberately looser than MAGENTO_VERSION_SHAPE: a Mage-OS
            # release ("3.2.0", or just "3.2") is not a Magento version and has no
            # three-component requirement — only a leftover space from a compound
            # constraint, an unstripped wildcard ("3.2.*" -> "3.2."), or stray text must
            # be rejected.
            if val=$(resolve_pinned_version "$mageos" '^[0-9]+(\.[0-9]+)*(-p[0-9]+)?$'); then
                DISTRIBUTION_VERSION="$val"
                DISTRIBUTION_VERSION_SRC="${COMPOSER_JSON}:mage-os/product-community-edition (constraint, not a pinned version)"
            else
                DISTRIBUTION_VERSION="null"
                DISTRIBUTION_VERSION_SRC="unresolved: the mage-os/product-community-edition constraint (\"${mageos}\") could not be parsed into a single version"
            fi
        fi
    fi
    pc=$(jget_php "$COMPOSER_JSON" "require.php")
    [[ -n "$pc" ]] && PHP_CONSTRAINT="$pc"
    fc=$(jget_php "$COMPOSER_JSON" "require.magento/framework")
    [[ -n "$fc" ]] && FRAMEWORK_CONSTRAINT="$fc"
fi

# --- Adobe Commerce B2B module version ---
# The B2B extension is the composer metapackage magento/extension-b2b, versioned on its own
# 1.x line (1.3.x/1.4.x/1.5.x) — exactly the scheme the B2B CVE advisories range against. It
# exists only on Adobe Commerce (enterprise edition); Commerce Cloud installs enterprise too.
B2B_VERSION="null"
B2B_VERSION_SRC=""
if [[ "$EDITION" == "commerce" || "$EDITION" == "commerce-cloud" ]]; then
    b2b=""
    [[ -f "$COMPOSER_LOCK" ]] && b2b=$(lock_pkg_get "$COMPOSER_LOCK" "magento/extension-b2b" "version")
    if [[ -n "$b2b" ]]; then
        B2B_VERSION="$b2b"
        B2B_VERSION_SRC="${COMPOSER_LOCK}:magento/extension-b2b:version"
    else
        B2B_VERSION_SRC="unresolved: no composer.lock entry for magento/extension-b2b (B2B module not installed, or installed piecemeal without the metapackage)"
    fi
fi

# --- PHP version probe ---
PHP_VERSION="null"
PHP_VERSION_SRC=""
if [[ "$RUNNER_KIND" != "null" ]]; then
    # `${RUNNER} php -r ...` works for docker (wrapper + php) and bare (empty + php).
    pv=$(${RUNNER} php -r 'echo PHP_VERSION;' 2>/dev/null || echo "")
    if [[ -n "$pv" ]]; then
        PHP_VERSION="$pv"
        PHP_VERSION_SRC="${RUNNER_KIND}:php -r"
    fi
fi

# --- Theme ---
# Probe app/etc/config.php for the active theme before falling back to composer dependency
# evidence. If nothing is found, leave frontend null and admin null — honest gaps rule.
# What marks a theme family (package names, theme codes) is data: `detect` in ../themes/<family>.json.
THEME_PRESETS="${SCRIPT_DIR}/../themes"
THEME_FRONTEND="null"
THEME_FRONTEND_SRC=""
THEME_ADMIN="null"
THEME_ADMIN_SRC=""

CONFIG_PHP=""
[[ -f "${MAGENTO_ROOT}/app/etc/config.php" ]] && CONFIG_PHP="${MAGENTO_ROOT}/app/etc/config.php"
[[ -z "$CONFIG_PHP" && -f "app/etc/config.php" ]] && CONFIG_PHP="app/etc/config.php"

if [[ -n "$CONFIG_PHP" ]] && command -v php >/dev/null 2>&1; then
    # config.php's `themes` array is the list of REGISTERED themes, NOT the active one (the
    # active theme is in the DB: core_config_data design/theme/theme_id). The old code took
    # the FIRST frontend theme, which is almost always Magento/blank — steering frontend work
    # to Luma even on a custom/Hyva storefront (CTX-2). We instead prefer a non-Magento
    # registered frontend theme (a custom/Hyva theme is far more likely the active one than
    # the base), and mark the source as unverified.
    active=$(php -r "
        \$d = include '$CONFIG_PHP';
        \$themes = \$d['themes'] ?? [];
        \$frontend = []; \$admin = [];
        foreach (\$themes as \$code => \$row) {
            \$area = \$row['area'] ?? '';
            \$path = \$row['theme_path'] ?? \$code;
            if (\$area === 'frontend') { \$frontend[] = \$path; }
            if (\$area === 'adminhtml') { \$admin[] = \$path; }
        }
        \$pick = '';
        foreach (\$frontend as \$p) { if (stripos(\$p, 'Magento/') !== 0) { \$pick = \$p; break; } }
        if (\$pick === '') { foreach (\$frontend as \$p) { if (\$p !== 'Magento/blank') { \$pick = \$p; break; } } }
        if (\$pick === '' && \$frontend) { \$pick = \$frontend[0]; }
        echo \$pick . '|' . (\$admin[0] ?? '');
    " 2>/dev/null || echo "|")
    fe="${active%%|*}"; ah="${active##*|}"
    if [[ -n "$fe" ]]; then
        THEME_FRONTEND="$fe"
        THEME_FRONTEND_SRC="${CONFIG_PHP}:themes[] registered (active theme unverified — confirm via 'config:show design/theme/theme_id')"
    fi
    if [[ -n "$ah" ]]; then
        THEME_ADMIN="$ah"
        THEME_ADMIN_SRC="${CONFIG_PHP}:themes[].area=adminhtml (registered)"
    fi
fi

# Hyva-from-composer is evidence of an installed package, not necessarily the active theme.
# Only set if we still have no frontend evidence.
if [[ "$THEME_FRONTEND" == "null" && -f "$COMPOSER_JSON" ]] && command -v php >/dev/null 2>&1; then
    has_hyva=$(php -r '
        $d = json_decode(file_get_contents($argv[1]), true);
        $marks = json_decode(file_get_contents($argv[2]), true)["detect"]["packages"];
        foreach (array_keys($d["require"] ?? []) as $k) {
            foreach ($marks as $m) { if (strpos((string) $k, $m) === 0) { echo "yes"; exit; } }
        }
    ' "$COMPOSER_JSON" "${THEME_PRESETS}/hyva.json" 2>/dev/null || true)
    if [[ "$has_hyva" == "yes" ]]; then
        THEME_FRONTEND="hyva"
        THEME_FRONTEND_SRC="${COMPOSER_JSON}:hyva-themes/* dependency (installed, active-theme unverified)"
    fi
fi

# Filesystem theme discovery — the fallback when config.php carries no `themes` array, and
# the source of the parent map the Breeze walk below needs.
#
# `themes` in app/etc/config.php is written by some install paths and absent on others; on a
# composer-installed store it is routinely missing entirely, which used to leave
# theme.frontend null and — because the Breeze walk is gated on it — silently reported
# breeze.active = false on a storefront visibly running Breeze (CTX-Breeze).
#
# Two registration shapes have to be indexed, because a theme is a component like any other:
#   - app/design/frontend/<Vendor>/<theme>/theme.xml  (path from the directory)
#   - vendor/<vendor>/<pkg>/registration.php          (path from the THEME registration string)
# The vendor glob is pinned to package roots so a theme.xml buried in some package's test
# fixtures cannot be mistaken for an installed theme.
THEME_MAP_JSON="{}"
THEME_CHAIN_JSON="null"
if command -v php >/dev/null 2>&1; then
    theme_probe=$(php -r '
        $root = rtrim($argv[1], "/");
        $known = $argv[2];
        $marks = json_decode((string) file_get_contents($argv[3]), true)["detect"]["theme_code"] ?? [];

        // Theme names come from files of third parties and are printed later. Only a plain code counts,
        // so that text with a line break cannot pass as a line of our own output.
        $isCode = static fn (string $c): bool => (bool) preg_match("#\\A[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*\\z#", $c);

        $parentOf = static function (string $xml) use ($isCode): string {
            if (!is_file($xml)) { return ""; }
            $c = (string) file_get_contents($xml);
            return preg_match("#<parent>\s*([^<]+?)\s*</parent>#", $c, $m) && $isCode(trim($m[1])) ? trim($m[1]) : "";
        };

        $themes = [];

        foreach (glob($root . "/app/design/frontend/*/*/theme.xml") ?: [] as $xml) {
            $path = basename(dirname(dirname($xml))) . "/" . basename(dirname($xml));
            if ($isCode($path)) { $themes[$path] = $parentOf($xml); }
        }

        foreach (glob($root . "/vendor/*/*/registration.php") ?: [] as $reg) {
            $c = (string) file_get_contents($reg);
            if (stripos($c, "ComponentRegistrar::THEME") === false) { continue; }
            // Matches both the single-line and the multi-line (trailing-comma) call forms.
            if (!preg_match("#[\x27\"]frontend/([^\x27\"]+)[\x27\"]#", $c, $m)) { continue; }
            $path = trim($m[1]);
            if (!$isCode($path) || isset($themes[$path])) { continue; }
            $themes[$path] = $parentOf(dirname($reg) . "/theme.xml");
        }

        // A theme something else inherits from is a base, not the storefront theme. The active
        // theme is a LEAF of the parent chain — still unverified without the DB, but a far
        // better guess than the first registered entry, which is almost always Magento/blank.
        $isParent = array_flip(array_filter(array_values($themes)));
        $leaves = [];
        foreach ($themes as $path => $_parent) {
            if (stripos($path, "Magento/") === 0) { continue; }
            if (isset($isParent[$path])) { continue; }
            $leaves[] = $path;
        }
        sort($leaves);

        $pick = $isCode($known) ? $known : ($leaves[0] ?? "");

        // Walk the chain over the WHOLE map, so a vendor-packaged ancestor resolves too.
        // The chain itself goes into theme.chain: theme-preset.sh reads the family from it.
        $ancestor = "";
        $cur = $pick;
        $seen = [];
        for ($i = 0; $i < 10; $i++) {
            if ($cur === "" || isset($seen[$cur])) { break; }
            $seen[$cur] = true;
            foreach ($marks as $m) {
                if ($ancestor === "" && stripos($cur, $m) !== false) { $ancestor = $cur; }
            }
            $cur = $themes[$cur] ?? "";
        }

        echo json_encode([
            "pick" => $pick,
            "ancestor" => $ancestor,
            "leaves" => count($leaves),
            "discovered" => count($themes),
            "chain" => array_keys($seen),
            "map" => $themes,
        ]);
    ' "$MAGENTO_ROOT" "$([[ "$THEME_FRONTEND" == "null" ]] && echo "" || echo "$THEME_FRONTEND")" "${THEME_PRESETS}/breeze.json" 2>/dev/null || echo "")

    if [[ -n "$theme_probe" ]]; then
        THEME_MAP_JSON="$theme_probe"
        THEME_CHAIN_JSON=$(printf '%s' "$theme_probe" | php -r '$d=json_decode(stream_get_contents(STDIN),true); echo json_encode(($d["chain"] ?? []) ?: null, JSON_UNESCAPED_SLASHES);' 2>/dev/null)
        fs_pick=$(printf '%s' "$theme_probe" | php -r '$d=json_decode(stream_get_contents(STDIN),true); echo $d["pick"] ?? "";' 2>/dev/null)
        fs_leaves=$(printf '%s' "$theme_probe" | php -r '$d=json_decode(stream_get_contents(STDIN),true); echo (int)($d["leaves"] ?? 0);' 2>/dev/null)
        fs_found=$(printf '%s' "$theme_probe" | php -r '$d=json_decode(stream_get_contents(STDIN),true); echo (int)($d["discovered"] ?? 0);' 2>/dev/null)

        if [[ "$THEME_FRONTEND" == "null" && -n "$fs_pick" ]]; then
            THEME_FRONTEND="$fs_pick"
            if [[ "${fs_leaves:-0}" -gt 1 ]]; then
                THEME_FRONTEND_SRC="component registration scan (${fs_found} frontend themes; ${fs_leaves} leaf candidates, first taken — active theme unverified, confirm via 'config:show design/theme/theme_id')"
            else
                THEME_FRONTEND_SRC="component registration scan (${fs_found} frontend themes; sole non-Magento leaf of the parent chain — active theme unverified, confirm via 'config:show design/theme/theme_id')"
            fi
        fi
    fi
fi

# --- Breeze (Swissup Breezefront) detection ---
# installed = any swissup/breeze-* or swissup/module-breeze package is required in composer.
# active    = the resolved frontend theme, or any theme.xml <parent> anywhere in its chain
#             (app/design AND vendor packages), is a Swissup Breeze theme (code contains
#             "breeze"). Honest-gaps rule: when there is no evidence, installed/active stay
#             false, parent null. Consumed by the magento2-breeze-* skills, which refuse to
#             run when installed is false.
BREEZE_INSTALLED="false"
BREEZE_ACTIVE="false"
BREEZE_PARENT="null"
BREEZE_PACKAGES_JSON="[]"
BREEZE_SRC=""

if [[ -f "$COMPOSER_JSON" ]] && command -v php >/dev/null 2>&1; then
    BREEZE_PACKAGES_JSON=$(php -r '
        $d = json_decode(file_get_contents($argv[1]), true);
        $r = (is_array($d) && isset($d["require"]) && is_array($d["require"])) ? $d["require"] : [];
        $marks = json_decode((string) file_get_contents($argv[2]), true)["detect"]["packages"] ?? [];
        $hit = [];
        foreach (array_keys($r) as $k) {
            foreach ($marks as $m) { if (strpos((string) $k, $m) === 0) { $hit[] = $k; break; } }
        }
        echo json_encode($hit);
    ' "$COMPOSER_JSON" "${THEME_PRESETS}/breeze.json" 2>/dev/null || echo "[]")
    [[ -z "$BREEZE_PACKAGES_JSON" ]] && BREEZE_PACKAGES_JSON="[]"
    if [[ "$BREEZE_PACKAGES_JSON" != "[]" ]]; then
        BREEZE_INSTALLED="true"
        BREEZE_SRC="${COMPOSER_JSON}:require has swissup/breeze-* or swissup/module-breeze (see theme.breeze.packages)"
    fi
fi

# Resolve the Breeze ancestor from the discovered parent map.
#
# The map spans app/design AND vendor packages, which the previous app/design-only lookup did
# not: a Breeze storefront installs its themes through composer, so the walk found no
# theme.xml at the first hop and stopped, reporting active = false.
if [[ "$THEME_FRONTEND" != "null" && "$THEME_FRONTEND" != "hyva" ]] && command -v php >/dev/null 2>&1; then
    breeze_parent=$(printf '%s' "$THEME_MAP_JSON" | php -r '
        $d = json_decode(stream_get_contents(STDIN), true);
        echo is_array($d) ? (string) ($d["ancestor"] ?? "") : "";
    ' 2>/dev/null || echo "")
    if [[ -n "$breeze_parent" ]]; then
        BREEZE_ACTIVE="true"
        BREEZE_PARENT="$breeze_parent"
        if [[ -z "$BREEZE_SRC" ]]; then
            BREEZE_SRC="theme.frontend parent chain resolves to ${breeze_parent}"
        else
            BREEZE_SRC="${BREEZE_SRC}; theme.frontend chain → ${breeze_parent}"
        fi
    fi
fi

# --- Tools ---
probe_tool() {
    local key="$1"; local probe="$2"; local resolved="$3"
    if eval "$probe" >/dev/null 2>&1; then
        printf '"%s"' "$resolved"
    else
        printf 'null'
    fi
}

# Project-local vendor/bin tools are layout- and runner-aware. In a "src/" layout the host
# path is ${MAGENTO_ROOT}/vendor/bin/<tool>, but a docker runner's working dir is the Magento
# root, so the same tool is reachable as vendor/bin/<tool>. Downstream callers invoke
# `${RUNNER} <resolved>`, so for runner-backed modes we emit the runner-relative
# "vendor/bin/<tool>" (consistent with how MAGENTO_CLI is built); for bare mode we emit the
# host path from the workspace root. Falls back to a runner probe (`${RUNNER} test -x ...`,
# the runner-awareness rule from references/tool-probe.md) for tools that live only inside
# the container image, not on the host mount — guarded on LOCK_FILE so the hermetic contract
# test (empty workspace, no composer.lock) never shells into a container.
probe_vendor_tool() {
    local tool="$1"
    local host_path="${MAGENTO_ROOT%/}/vendor/bin/${tool}"
    [[ "$MAGENTO_ROOT" == "." ]] && host_path="vendor/bin/${tool}"

    if [[ -x "$host_path" ]]; then
        case "$RUNNER_KIND" in
            docker-compose|docker-exec|custom) printf '"vendor/bin/%s"' "$tool" ;;
            *)                                 printf '"%s"' "$host_path" ;;
        esac
        return
    fi

    case "$RUNNER_KIND" in
        docker-compose|docker-exec|custom)
            if [[ -n "$LOCK_FILE" ]] && ${RUNNER} test -x "vendor/bin/${tool}" >/dev/null 2>&1; then
                printf '"vendor/bin/%s"' "$tool"
                return
            fi
            ;;
    esac

    printf 'null'
}

# Headless-browser ladder: playwright → puppeteer → null. Nothing else.
#
# A bare `google-chrome` / `chromium` binary does NOT count. smoke-browser.mjs can only
# drive Playwright or Puppeteer — its raw-CDP path was deleted because it fake-passed every
# suite — so reporting a browser here on the strength of a Chrome binary would set
# browser_policy=auto, suppress the mandatory degraded-coverage finding, and let the curl
# tier run while the report claimed full coverage. That is the exact failure this policy
# exists to prevent, so the probe reports only backends that can actually drive a page.
#
# `--no-install` is deliberate — a probe must never download a package as a side effect.
# A null result is a normal, expected outcome (see references/runtime-test-tooling.md);
# it is not an error and never blocks resolution.
probe_headless_browser() {
    # A cold `npx` resolution can stall, so guard it with `timeout` where that exists.
    # `timeout` is absent on stock macOS — probe unguarded there rather than failing.
    # Plain string, not an array: bash 3.2 (stock macOS) treats "${arr[@]}" on an EMPTY
    # array as an unbound variable under `set -u`, which would abort the whole resolver.
    local timeout_prefix=""
    if command -v timeout >/dev/null 2>&1; then
        timeout_prefix="timeout 15"
    fi

    # Mirror smoke-browser.mjs's pickBackend() EXACTLY: it requires both that `npx <tool>
    # --version` works AND that the module is importable, falling through when either fails.
    # The CLI alone is not enough — a globally-resolvable `playwright` binary with no
    # importable module is common (an MCP server install does this), and reporting it would
    # claim a backend the driver then refuses at exit 78.
    probe_backend() {
        command -v npx >/dev/null 2>&1 || return 1
        command -v node >/dev/null 2>&1 || return 1
        # shellcheck disable=SC2086  # deliberate: empty prefix must expand to no argument
        ${timeout_prefix} npx --no-install "$1" --version >/dev/null 2>&1 || return 1
        # shellcheck disable=SC2086  # deliberate: empty prefix must expand to no argument
        ${timeout_prefix} node -e "import('$1').then(()=>process.exit(0)).catch(()=>process.exit(1))" \
            >/dev/null 2>&1 || return 1
        return 0
    }

    if probe_backend playwright; then
        printf '"playwright"'
        return
    fi
    if probe_backend puppeteer; then
        printf '"puppeteer"'
        return
    fi

    printf 'null'
}

T_PHPCS=$(probe_vendor_tool phpcs)
T_PHPSTAN=$(probe_vendor_tool phpstan)
T_PHPUNIT=$(probe_vendor_tool phpunit)
T_PHPMD=$(probe_vendor_tool phpmd)
T_RECTOR=$(probe_vendor_tool rector)
T_PSALM=$(probe_vendor_tool psalm)
T_PHPCSFIXER=$(probe_vendor_tool php-cs-fixer)
T_XMLLINT=$(probe_tool xmllint 'command -v xmllint' "xmllint")
T_COMPOSER=$(probe_tool composer 'command -v composer' "composer")
T_SEMGREP=$(probe_tool semgrep 'command -v semgrep' "semgrep")
T_GITLEAKS=$(probe_tool gitleaks 'command -v gitleaks' "gitleaks")
T_TRUFFLEHOG=$(probe_tool trufflehog 'command -v trufflehog' "trufflehog")
T_NODE=$(probe_tool node 'command -v node' "node")
T_PA11Y=$(probe_tool pa11y 'command -v pa11y' "pa11y")
T_GH=$(probe_tool gh 'command -v gh' "gh")
T_CURL=$(probe_tool curl 'command -v curl' "curl")
T_HEADLESS_BROWSER=$(probe_headless_browser)

# n98-magerun2 or magerun2, for a few read-only extras (magerun.sh). It needs the PHP and the database
# connection of the store, so a copy inside the runner comes first and one on the host is the last choice.
# The value has no runner prefix, like the vendor/bin tools; the source says where it runs.
T_MAGERUN2="null"
MAGERUN2_SRC=""
MAGERUN2_LOCAL="${MAGENTO_ROOT%/}/vendor/bin/n98-magerun2"
[[ "$MAGENTO_ROOT" == "." ]] && MAGERUN2_LOCAL="vendor/bin/n98-magerun2"
case "$RUNNER_KIND" in
    docker-compose|docker-exec|custom)
        if [[ "$(probe_vendor_tool n98-magerun2)" != "null" ]]; then
            T_MAGERUN2='"vendor/bin/n98-magerun2"'
            MAGERUN2_SRC="runner: vendor/bin"
        elif [[ -n "$LOCK_FILE" ]]; then
            for name in n98-magerun2 magerun2 n98-magerun2.phar; do
                # shellcheck disable=SC2016  # $1 belongs to the shell in the container
                if grep -q "/${name}\$" <<< "$(${RUNNER} sh -c 'command -v "$1"' sh "$name" </dev/null 2>/dev/null)"; then
                    T_MAGERUN2="\"${name}\""
                    MAGERUN2_SRC="runner: PATH"
                    break
                fi
            done
        fi ;;
    bare)
        if [[ -x "$MAGERUN2_LOCAL" ]]; then
            T_MAGERUN2="\"$(json_str "$MAGERUN2_LOCAL")\""
            MAGERUN2_SRC="host: vendor/bin"
        fi ;;
esac
if [[ "$T_MAGERUN2" == "null" ]]; then
    for name in n98-magerun2 magerun2 n98-magerun2.phar; do
        if command -v "$name" >/dev/null 2>&1; then
            T_MAGERUN2="\"${name}\""
            MAGERUN2_SRC="host: PATH"
            break
        fi
    done
fi

# --- Assemble JSON ---
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
CONTEXT_SKILL_VERSION="$(m2_skill_version context)"

emit_document() {
    cat <<EOF
{
  "schemaVersion": "1.0",
  "skill": "context",
  "skillVersion": "${CONTEXT_SKILL_VERSION}",
  "resolvedAt": "${TIMESTAMP}",
  "cacheKey": $(json_or_null "$CACHE_KEY"),

  "vendor": $(json_or_null "$VENDOR"),
  "vendor_lower": $(json_or_null "$VENDOR_LOWER"),

  "project_root": ".",
  "magento_root": "${MAGENTO_ROOT}",
  "module_dir": "${MODULE_DIR}",
  "docs_root": ".docs",
  "execution_mode": $(json_or_null "$EXECUTION_MODE"),
  "edition": $(json_or_null "$EDITION"),
  "magento_version": $(json_or_null "$MAGENTO_VERSION"),
  "distribution_version": $(json_or_null "$DISTRIBUTION_VERSION"),
  "b2b_version": $(json_or_null "$B2B_VERSION"),

  "php_version": $(json_or_null "$PHP_VERSION"),
  "php_constraint": $(json_or_null "$PHP_CONSTRAINT"),
  "framework_constraint": $(json_or_null "$FRAMEWORK_CONSTRAINT"),

  "runner": $(runner_json),
  "runner_kind": $(json_or_null "$RUNNER_KIND"),
  "magento_cli": $(json_or_null "$MAGENTO_CLI"),
  "composer": $(json_or_null "$COMPOSER_CMD"),

  "theme": {
    "frontend": $(json_or_null "$THEME_FRONTEND"),
    "frontend_source": $(json_or_null "$THEME_FRONTEND_SRC"),
    "chain": ${THEME_CHAIN_JSON:-null},
    "adminhtml": $(json_or_null "$THEME_ADMIN"),
    "adminhtml_source": $(json_or_null "$THEME_ADMIN_SRC"),
    "breeze": {
      "installed": ${BREEZE_INSTALLED},
      "active": ${BREEZE_ACTIVE},
      "parent": $(json_or_null "$BREEZE_PARENT"),
      "packages": ${BREEZE_PACKAGES_JSON},
      "source": $(json_or_null "$BREEZE_SRC")
    }
  },

  "tools": {
    "phpcs": ${T_PHPCS},
    "phpstan": ${T_PHPSTAN},
    "phpunit": ${T_PHPUNIT},
    "phpmd": ${T_PHPMD},
    "rector": ${T_RECTOR},
    "psalm": ${T_PSALM},
    "php-cs-fixer": ${T_PHPCSFIXER},
    "xmllint": ${T_XMLLINT},
    "composer": ${T_COMPOSER},
    "semgrep": ${T_SEMGREP},
    "gitleaks": ${T_GITLEAKS},
    "trufflehog": ${T_TRUFFLEHOG},
    "node": ${T_NODE},
    "pa11y": ${T_PA11Y},
    "gh": ${T_GH},
    "curl": ${T_CURL},
    "magerun2": ${T_MAGERUN2},
    "headless_browser": ${T_HEADLESS_BROWSER}
  },

  "resolution_source": {
    "vendor": $(json_or_null "$VENDOR_SRC"),
    "runner": $(json_or_null "$RUNNER_SRC"),
    "magento_cli": $(json_or_null "$MAGENTO_CLI_SRC"),
    "composer": $(json_or_null "$COMPOSER_CMD_SRC"),
    "edition": $(json_or_null "$EDITION_SRC"),
    "magento_version": $(json_or_null "$MAGENTO_VERSION_SRC"),
    "distribution_version": $(json_or_null "$DISTRIBUTION_VERSION_SRC"),
    "b2b_version": $(json_or_null "$B2B_VERSION_SRC"),
    "php_version": $(json_or_null "$PHP_VERSION_SRC"),
    "execution_mode": $(json_or_null "$EXECUTION_MODE_SRC"),
    "theme.frontend": $(json_or_null "$THEME_FRONTEND_SRC"),
    "theme.adminhtml": $(json_or_null "$THEME_ADMIN_SRC"),
    "tools.magerun2": $(json_or_null "$MAGERUN2_SRC")
  }
}
EOF
}

if [[ "$WRITE_CACHE" == "false" ]]; then
    emit_document
    exit 0
fi

mkdir -p "$(dirname "$CACHE_FILE")"

# Write to a sibling temp file then atomically rename, so a concurrent reader never sees a
# half-written cache (and a crash mid-write leaves the old cache intact).
CACHE_TMP="${CACHE_FILE}.tmp.$$"
emit_document > "$CACHE_TMP"
mv -f "$CACHE_TMP" "$CACHE_FILE"
cat "$CACHE_FILE"
