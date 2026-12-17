#!/usr/bin/env bash
# resolve-context.sh — resolve Magento 2 project context and emit JSON to stdout.
#
# Usage:
#   ./scripts/resolve-context.sh [--no-cache | --no-write]
#
#   --no-cache  resolve again even when the cache is still valid
#   --no-write  the same, and leave the cache file as it is
#
# Run it from the project root: it reads ./, ./src/, ./CLAUDE.md and ./.claude/.cache/, and a runner such
# as bin/clinotty is a path relative to that root.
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

# --- Project files ---
# composer.json, composer.lock and the theme files are read with python3 (lib/project_read.py), never with the
# PHP of the host: a project whose PHP runs only in a container has none there. PHP is needed for one thing,
# to evaluate app/etc/config.php, and that runs where PHP is: on the host, else behind the runner.
PROJECT_READ="${SCRIPT_DIR}/lib/project_read.py"
HAVE_PYTHON=""
if command -v python3 >/dev/null 2>&1; then HAVE_PYTHON=1; fi
project_read() {
    [[ -n "$HAVE_PYTHON" ]] || return 0
    python3 -I "$PROJECT_READ" "$@" 2>/dev/null </dev/null || true
}

# jget <json file> <dot.path> — the scalar at that path, nothing when it is not there.
jget() { project_read get "$1" "$2"; }

# Read a dot-path field off a named package in composer.lock.
# Usage: lock_pkg_get <lock-file> <package-name> <dot-path>
#   lock_pkg_get composer.lock mage-os/product-community-edition extra.magento_version
#   lock_pkg_get composer.lock mage-os/product-community-edition version
#
# jget walks a dot path from the document root, but lock packages live in a
# `packages` ARRAY and must be found by name first — hence a separate helper.
lock_pkg_get() { project_read lock "$1" "$2" "$3"; }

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

# --- Development stack ---
# A known local environment, found from files alone: no Docker is needed, and it does not depend on which
# runner wins below. A stack is described by data: detect_<stack> fills the STACK_* variables, and the
# rest of this script reads only those. Another stack is one more detect function and one more name in
# STACK_DETECTORS below.
STACK=""               # its name, empty when none was recognised
STACK_SRC=""           # how it was recognised, or why a project that looks like one is not
STACK_PHP_SERVICE=""   # Compose service that runs PHP
STACK_XDEBUG_SERVICE="" # Compose service with Xdebug, when it is a separate one
STACK_DB_SERVICE=""
STACK_HOST_ROOT=""     # Magento root on the host, when nothing overrides it
STACK_CONTAINER_ROOT="" # the same folder in the PHP container, its working directory
STACK_EXEC=""          # the stack's own command prefix for the PHP service, without a TTY
STACK_COMPOSE="docker compose"   # how the stack calls Compose
STACK_SYNC_TO=""       # copies a path of the Magento root into the container
STACK_SYNC_FROM=""     # and back
STACK_START=""         # starts the containers
STACK_KEY_FILES=()     # files that decide the detection or the mounts: part of the cache key

# compose_has_service <file> <service> — the file defines that service.
compose_has_service() {
    grep -qE "^[[:space:]]+$2:[[:space:]]*(#.*)?\$" "$1" 2>/dev/null
}

# markshust/docker-magento: bin/clinotty beside a Compose file that uses the markoshust/magento-* images.
detect_docker_magento() {
    local file="" candidate
    for candidate in compose.yaml docker-compose.yml; do
        if [[ -f "$candidate" ]]; then file="$candidate"; break; fi
    done
    local images=0
    if [[ -n "$file" ]] && grep -qE "^[[:space:]]*image:[[:space:]]*[\"']?markoshust/magento-" "$file" 2>/dev/null; then
        images=1
    fi
    if [[ ! -f "bin/clinotty" ]]; then
        if [[ "$images" == 1 ]]; then
            STACK_SRC="not docker-magento: ${file} uses markoshust/magento-* images, but bin/clinotty is missing"
        fi
        return 1
    fi
    if [[ "$images" == 0 ]]; then
        STACK_SRC="not docker-magento: bin/clinotty exists, but ${file:-a compose.yaml or docker-compose.yml} names no markoshust/magento-* image"
        return 1
    fi
    STACK="docker-magento"
    STACK_SRC="bin/clinotty + ${file} with markoshust/magento-* images"
    STACK_PHP_SERVICE="phpfpm"
    if compose_has_service "$file" phpfpm-xdebug; then STACK_XDEBUG_SERVICE="phpfpm-xdebug"; fi
    if compose_has_service "$file" db; then STACK_DB_SERVICE="db"; fi
    STACK_HOST_ROOT="src"
    STACK_CONTAINER_ROOT="/var/www/html"
    if [[ -x "bin/clinotty" ]]; then STACK_EXEC="bin/clinotty"; fi
    if [[ -x "bin/docker-compose" ]]; then STACK_COMPOSE="bin/docker-compose"; fi
    if [[ -f "bin/copytocontainer" ]]; then STACK_SYNC_TO="bin/copytocontainer"; fi
    if [[ -f "bin/copyfromcontainer" ]]; then STACK_SYNC_FROM="bin/copyfromcontainer"; fi
    if [[ -f "bin/start" ]]; then STACK_START="bin/start"; fi
    # What bin/docker-compose loads. The scripts are in the key through their mode, which decides the runner.
    STACK_KEY_FILES=("$file" compose.healthcheck.yaml compose.dev.yaml compose.versions.yaml compose.override.yaml)
    return 0
}

STACK_DETECTORS=(detect_docker_magento)
for detect in "${STACK_DETECTORS[@]}"; do
    if "$detect"; then break; fi
done

# The container of the PHP service, empty when it does not run. It is asked before the cache is read, because
# the Compose files do not say everything: the same files give a stack that is down, one that was started
# without its bind mounts (bin/setup does that while it installs) and one with them. Each start that changes
# the mounts creates the container again, so its id stands for them.
STACK_CID=""
STACK_CID_STATE="none"
if [[ -n "$STACK" ]]; then
    if ! command -v docker >/dev/null 2>&1; then
        STACK_CID_STATE="nodocker"
    else
        STACK_CID="$(docker compose ps -q "$STACK_PHP_SERVICE" 2>/dev/null </dev/null | head -1 || true)"
        if [[ -n "$STACK_CID" ]]; then STACK_CID_STATE="${STACK_CID:0:12}"; else STACK_CID_STATE="down"; fi
    fi
fi

# One short word for the key: the name of the stack, what its files hold and which container runs PHP.
stack_key() {
    if [[ -z "$STACK" ]]; then printf 'none'; return; fi
    local part file
    part="$STACK"
    for file in "${STACK_KEY_FILES[@]}"; do
        part="${part},$(hash_file "$file" | cut -c1-12)"
    done
    printf '%s,%s+%s,%s' "$part" "${STACK_EXEC:--}" "${STACK_COMPOSE// /_}" "$STACK_CID_STATE"
}

# The cache key folds in everything that can change resolution: the lock/json/CLAUDE.md
# hashes, the optional .claude/m2.json override file, the M2_* env overrides, and the Compose files and the
# PHP container of a recognised stack — so changing any of them busts the cache instead of returning a stale
# result. A file that only the container has (see project_file below) is not in the key: the TTL covers it. `doc`
# stands for the plugin's own rules: raise it with a new field, or when the same input gives another value,
# so that a cache written by an older plugin version is not used.
CACHE_KEY="lock:$(hash_file "${LOCK_FILE:-/dev/null}");json:$(hash_file "${JSON_FILE:-/dev/null}");claude:$(hash_file "${CLAUDE_FILE:-/dev/null}");m2:$(hash_file "${M2_FILE:-/dev/null}");env:${M2_MAGENTO_ROOT:-}|${M2_PHP_CONTAINER:-};stack:$(stack_key);doc:6"

# --- Cache check ---
# The cache key busts on content change (lock/json/CLAUDE.md/m2.json hashes + env overrides),
# but runner state is NOT in the key, except for a recognised stack — a container can stop without any of
# those changing. A
# TTL bounds how long that stale runner can be served: a cache older than the TTL is
# re-resolved even on a key match. Default 24h (the documented value); M2_CACHE_TTL overrides
# (seconds); 0 disables the TTL.
CACHE_TTL="${M2_CACHE_TTL:-86400}"
if [[ "$USE_CACHE" == "true" && -f "$CACHE_FILE" ]]; then
    cache_stale=0
    if [[ "$CACHE_TTL" -gt 0 ]] && [[ -n "$(find "$CACHE_FILE" -mmin +"$((CACHE_TTL / 60))" 2>/dev/null)" ]]; then
        cache_stale=1
    fi
    cached_key=$(jget "$CACHE_FILE" "cacheKey")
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
if [[ -z "$MAGENTO_ROOT" && -n "$STACK_HOST_ROOT" ]]; then
    # The stack fixes the layout. Its Magento root may hold next to nothing on the host: most files are
    # only in the container.
    MAGENTO_ROOT="$STACK_HOST_ROOT"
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

# --- Runner resolution ---
# RUNNER is the command-prefix that places subsequent argv inside a PHP-capable
# environment. For docker-based projects it is e.g. "docker compose exec -T -u magento php", or "bin/clinotty"
# for a recognised stack: a path relative to the project root, so it is always run from there.
# For bare-host PHP it is EMPTY — callers compose argv directly (e.g. `${RUNNER} php -r ...`
# becomes ` php -r ...`, which works).
# RUNNER_KIND captures the mode for downstream consumers that need structured data.
RUNNER=""
RUNNER_KIND="null"
RUNNER_SRC="none"
DOCKER_USER="magento"
DOCKER_USER_SET=""     # the user from CLAUDE.md, empty when it is the default above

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
    if [[ -n "$duser" ]]; then DOCKER_USER="$duser"; DOCKER_USER_SET="$duser"; fi
fi

# The PHP service of a recognised stack: does it run, and which host paths does it share.
STACK_RUNNING=""       # 1 when the PHP service of the stack runs
STACK_STATE=""         # the same in words, for resolution_source.stack
STACK_SYNCED_JSON="null"
if [[ -n "$STACK" ]]; then
    if ! command -v docker >/dev/null 2>&1; then
        STACK_STATE="docker is not on the PATH"
    elif grep -qxF -- "$STACK_PHP_SERVICE" <<< "$(docker compose ps --services --filter status=running 2>/dev/null </dev/null || true)"; then
        STACK_RUNNING=1
        STACK_STATE="service ${STACK_PHP_SERVICE} is running"
    else
        STACK_STATE="service ${STACK_PHP_SERVICE} is not running"
    fi
fi

# stack_synced_paths — the paths below the Magento root that the running PHP container gets from the host. Sets
# STACK_SYNCED_JSON (["."] for the whole root, null when they cannot be read) and STACK_SYNCED_LIST, the same as
# lines. Two sources, because neither is enough alone:
#   - the mounts of the container (docker inspect) say what is mounted now, but Docker Desktop on WSL2 replaces
#     most host sources by an opaque path, so they do not say from where;
#   - the Compose model (`docker compose config`) names the real source of each mount. It is built from the
#     Compose files that the container was started with, which its label names.
# Only a mount whose source is <Magento root>/<the same path> counts. So a file that is mounted under another
# name (nginx.conf.sample as nginx.conf) and a folder from outside the Magento root are not shared paths.
STACK_SYNCED_LIST=""
stack_synced_paths() {
    local listing files file model="" answer args=()
    [[ -n "$STACK_CID" && -n "$HAVE_PYTHON" ]] || return 0
    listing="$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project.config_files"}}{{"\n"}}{{range .Mounts}}{{.Type}}|{{.Source}}|{{.Destination}}{{"\n"}}{{end}}' "$STACK_CID" 2>/dev/null </dev/null || true)"
    grep -q '|' <<< "$listing" || return 0
    FETCH_DIR="$(mktemp -d 2>/dev/null)" || { FETCH_DIR=""; return 0; }
    files="$(head -1 <<< "$listing")"
    case "$files" in *'|'*) files="" ;; esac   # no label: the first line is a mount
    printf '%s\n' "$listing" > "${FETCH_DIR}/mounts"
    if [[ -n "$files" ]]; then
        while IFS= read -r file; do
            if [[ -f "$file" ]]; then args+=(-f "$file"); fi
        done <<< "${files//,/$'\n'}"
    fi
    if [[ ${#args[@]} -gt 0 ]]; then
        docker compose "${args[@]}" config --format json > "${FETCH_DIR}/model.json" 2>/dev/null </dev/null || true
    else
        ${STACK_COMPOSE} config --format json > "${FETCH_DIR}/model.json" 2>/dev/null </dev/null || true
    fi
    [[ -s "${FETCH_DIR}/model.json" ]] && model="${FETCH_DIR}/model.json"
    answer="$(project_read mounts "${FETCH_DIR}/mounts" "${model:-/nonexistent}" "$STACK_PHP_SERVICE" "$STACK_CONTAINER_ROOT" "$MAGENTO_ROOT")"
    [[ "$answer" == '['* ]] || return 0
    STACK_SYNCED_JSON="$(head -1 <<< "$answer")"
    STACK_SYNCED_LIST="$(tail -n +2 <<< "$answer")"
}
FETCH_DIR=""
trap 'if [[ -n "$FETCH_DIR" ]]; then rm -rf "$FETCH_DIR"; fi' EXIT
if [[ -n "$STACK_RUNNING" ]]; then
    stack_synced_paths
fi

# Docker compose probe. The PHP service is named differently across stacks: generic `php`,
# markshust `phpfpm`, Warden `php-fpm`, ddev `web`. Match a running service by name instead
# of requiring a literal `php` (CTX-8), preferring php-named services over the generic `web`.
#
# A recognised stack names its PHP service itself, and its own command for it comes before the plain Compose
# command. That command sets no user: the image of such a stack already runs as the right one, and a user
# such as `magento` need not exist there. Only an explicit `Docker user:` in CLAUDE.md adds `-u`.
if [[ "$RUNNER_KIND" == "null" ]] && command -v docker >/dev/null 2>&1; then
    if [[ -n "$STACK" ]]; then
        compose_svc=""
        [[ -n "$STACK_RUNNING" ]] && compose_svc="$STACK_PHP_SERVICE"
        compose_src="${STACK} stack, service: ${compose_svc}"
    else
        running_svcs="$(docker compose ps --services --filter status=running 2>/dev/null || true)"
        compose_svc="$(printf '%s\n' "$running_svcs" | grep -iE '^php(-?fpm)?$' | head -1 || true)"
        [[ -z "$compose_svc" ]] && compose_svc="$(printf '%s\n' "$running_svcs" | grep -iE '^(fpm|web)$' | head -1 || true)"
        compose_src="service: ${compose_svc}"
    fi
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
    if [[ -n "$compose_svc" && -n "$STACK" ]]; then
        if [[ -n "$DOCKER_USER_SET" ]]; then
            RUNNER="docker compose exec -T -u ${DOCKER_USER_SET} ${compose_svc}"
        elif [[ -n "$STACK_EXEC" ]]; then
            RUNNER="$STACK_EXEC"
        else
            RUNNER="docker compose exec -T ${compose_svc}"
        fi
        RUNNER_KIND="docker-compose"
        RUNNER_SRC="docker compose ps probe (${compose_src})"
    elif [[ -n "$compose_svc" ]]; then
        RUNNER="docker compose exec -T -u ${DOCKER_USER} ${compose_svc}"
        RUNNER_KIND="docker-compose"
        RUNNER_SRC="docker compose ps probe (${compose_src})"
    fi
fi

# A recognised stack that is down gets no other runner: a container found by its name, or the PHP of the
# host, is not the environment of this project. A container that the user named still counts.
STACK_DOWN=""
if [[ "$RUNNER_KIND" == "null" && -n "$STACK" && -z "$named" ]]; then
    STACK_DOWN=1
    RUNNER_SRC="${STACK} stack: ${STACK_STATE}. Start it with ${STACK_START:-${STACK_COMPOSE} up -d}"
    m2_warn "${RUNNER_SRC}"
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
if [[ "$RUNNER_KIND" == "null" && -z "$STACK_DOWN" ]] && command -v docker >/dev/null 2>&1; then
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
if [[ "$RUNNER_KIND" == "null" && -z "$STACK_DOWN" ]] && command -v php >/dev/null 2>&1; then
    if php --version >/dev/null 2>&1; then
        RUNNER=""
        RUNNER_KIND="bare"
        RUNNER_SRC="bare php on PATH"
    fi
fi

# --- Host or container ---
# With a container runner of a recognised stack, a path that the container does not share is read behind the
# runner: the host has no copy of it, or an old one that can differ from what runs. Everywhere else the host
# copy is the one to read: without a stack, with bare PHP, and while the stack is down (nothing else is there).
CONTAINER_RUNNER=""
case "$RUNNER_KIND" in docker-compose|docker-exec|custom) CONTAINER_RUNNER=1 ;; esac

# host_authoritative <path relative to the Magento root> — 0 when the host copy of that path is the one to read.
host_authoritative() {
    [[ -n "$STACK" && -n "$STACK_RUNNING" && -n "$CONTAINER_RUNNER" ]] || return 0
    local entry
    while IFS= read -r entry; do
        [[ -n "$entry" ]] || continue
        if [[ "$entry" == "." || "$1" == "$entry" || "$1" == "$entry"/* ]]; then return 0; fi
    done <<< "$STACK_SYNCED_LIST"
    return 1
}

# runner_file <path relative to the Magento root> — copy a file that only the container has into a temporary
# folder. Sets RUNNER_FILE to the copy. Returns 1 when the file is not there or is empty.
RUNNER_FILE=""
runner_file() {
    RUNNER_FILE=""
    [[ -n "$CONTAINER_RUNNER" ]] || return 1
    if [[ -z "$FETCH_DIR" ]]; then FETCH_DIR="$(mktemp -d 2>/dev/null)" || { FETCH_DIR=""; return 1; }; fi
    local copy="${FETCH_DIR}/${1//\//_}"
    if ${RUNNER} cat "$1" > "$copy" 2>/dev/null </dev/null && [[ -s "$copy" ]]; then
        RUNNER_FILE="$copy"
        return 0
    fi
    return 1
}

# A probe behind the runner needs a sign that this is a Magento project: a composer.lock on the host, or a
# recognised stack, which keeps that file in the container while it installs. An empty folder never starts one.
RUNNER_PROBE=""
if [[ -n "$CONTAINER_RUNNER" ]] && [[ -n "$LOCK_FILE" || -n "$STACK" ]]; then RUNNER_PROBE=1; fi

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
    # bin/magento in the project root of a stack is its own wrapper, not the Magento CLI.
    cli_on_host=""
    if host_authoritative bin/magento; then
        if [[ -f "${MAGENTO_ROOT}/bin/magento" ]] || [[ -z "$STACK" && -f "bin/magento" ]]; then cli_on_host=1; fi
    fi
    if [[ -n "$cli_on_host" ]]; then
        # ${RUNNER} is empty for bare mode, so leading-space collapses naturally.
        MAGENTO_CLI="$(echo "${RUNNER} ${cli_path}" | sed 's/^ //')"
        MAGENTO_CLI_SRC="{runner} + ${cli_path} exists"
    else
        # The file may be only in the container: a stack that shares a few folders keeps bin/ there.
        case "$RUNNER_KIND" in
            docker-compose|docker-exec|custom)
                if ${RUNNER} test -f bin/magento >/dev/null 2>&1 </dev/null; then
                    MAGENTO_CLI="${RUNNER} bin/magento"
                    MAGENTO_CLI_SRC="{runner} + bin/magento exists in the runner, not on the host"
                    if [[ -f "${MAGENTO_ROOT}/bin/magento" ]]; then
                        MAGENTO_CLI_SRC="{runner} + bin/magento exists in the runner (the copy on the host is not shared with it)"
                    fi
                fi ;;
        esac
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
# COMPOSER_JSON and COMPOSER_LOCK name the file in a source string; the *_FILE variables are what is read.
# They differ when the container does not share the file: then a copy from the runner is read.
COMPOSER_JSON_FILE="$COMPOSER_JSON"
COMPOSER_LOCK_FILE="$COMPOSER_LOCK"
if ! host_authoritative composer.json; then
    COMPOSER_JSON_FILE=""
    if runner_file composer.json; then COMPOSER_JSON_FILE="$RUNNER_FILE"; COMPOSER_JSON="composer.json in the runner"; fi
fi
if ! host_authoritative composer.lock; then
    COMPOSER_LOCK_FILE=""
    if runner_file composer.lock; then COMPOSER_LOCK_FILE="$RUNNER_FILE"; COMPOSER_LOCK="composer.lock in the runner"; fi
fi

# --- Vendor resolution, step 3 ---
# 3. composer.json `require` package-name inspection (references/vendor-resolution.md step 3).
# Pick the most frequent letters-only "{name}/module-*" vendor prefix; a tie OR a vendor that
# isn't pure letters (digits/hyphens — not a valid PascalCase Magento vendor per
# vendor-resolution.md) falls through to vendor=null so the LLM resolver asks the user. It runs here, after
# the runner is known, because composer.json may be a file that only the container has.
if [[ -z "$VENDOR" && -n "$HAVE_PYTHON" ]]; then
    vendor_composer=""
    [[ -f "${MAGENTO_ROOT%/}/composer.json" ]] && vendor_composer="${MAGENTO_ROOT%/}/composer.json"
    [[ -z "$vendor_composer" && -f "composer.json" ]] && vendor_composer="composer.json"
    vendor_file="$vendor_composer"
    if [[ "$COMPOSER_JSON_FILE" != "$COMPOSER_JSON" ]]; then vendor_file="$COMPOSER_JSON_FILE"; vendor_composer="$COMPOSER_JSON"; fi
    if [[ -n "$vendor_file" ]]; then
        cand=$(project_read vendor "$vendor_file")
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

if [[ -f "$COMPOSER_JSON_FILE" && -n "$HAVE_PYTHON" ]]; then
    ent=$(jget "$COMPOSER_JSON_FILE" "require.magento/product-enterprise-edition")
    com=$(jget "$COMPOSER_JSON_FILE" "require.magento/product-community-edition")
    cloud=$(jget "$COMPOSER_JSON_FILE" "require.magento/magento-cloud-metapackage")
    mageos=$(jget "$COMPOSER_JSON_FILE" "require.mage-os/product-community-edition")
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
        [[ -f "$COMPOSER_LOCK_FILE" ]] && base=$(lock_pkg_get "$COMPOSER_LOCK_FILE" "mage-os/product-community-edition" "extra.magento_version")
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
        [[ -f "$COMPOSER_LOCK_FILE" ]] && dist=$(lock_pkg_get "$COMPOSER_LOCK_FILE" "mage-os/product-community-edition" "version")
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
    pc=$(jget "$COMPOSER_JSON_FILE" "require.php")
    [[ -n "$pc" ]] && PHP_CONSTRAINT="$pc"
    fc=$(jget "$COMPOSER_JSON_FILE" "require.magento/framework")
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
    [[ -f "$COMPOSER_LOCK_FILE" ]] && b2b=$(lock_pkg_get "$COMPOSER_LOCK_FILE" "magento/extension-b2b" "version")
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
    pv=$(${RUNNER} php -r 'echo PHP_VERSION;' 2>/dev/null </dev/null || echo "")
    # The PHP of a container may print a warning first: the version is the last line.
    case "$pv" in *$'\n'*) pv="$(printf '%s\n' "$pv" | tail -n 1)" ;; esac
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

# config.php is PHP, so PHP evaluates it: on the host when the host copy is the one to read and has PHP, else
# behind a container runner. The answer is one marked line, because the PHP of a container may print warnings
# to stdout.
# config.php's `themes` array is the list of REGISTERED themes, NOT the active one (the
# active theme is in the DB: core_config_data design/theme/theme_id). The old code took
# the FIRST frontend theme, which is almost always Magento/blank — steering frontend work
# to Luma even on a custom/Hyva storefront (CTX-2). We instead prefer a non-Magento
# registered frontend theme (a custom/Hyva theme is far more likely the active one than
# the base), and mark the source as unverified.
# shellcheck disable=SC2016  # PHP code, not shell
CONFIG_THEMES_PHP='
    if (!is_file($argv[1])) { exit(0); }
    $d = include $argv[1];
    $themes = is_array($d) ? ($d["themes"] ?? []) : [];
    $frontend = []; $admin = [];
    foreach (is_array($themes) ? $themes : [] as $code => $row) {
        $area = $row["area"] ?? "";
        $path = $row["theme_path"] ?? $code;
        if ($area === "frontend") { $frontend[] = $path; }
        if ($area === "adminhtml") { $admin[] = $path; }
    }
    $pick = "";
    foreach ($frontend as $p) { if (stripos($p, "Magento/") !== 0) { $pick = $p; break; } }
    if ($pick === "") { foreach ($frontend as $p) { if ($p !== "Magento/blank") { $pick = $p; break; } } }
    if ($pick === "" && $frontend) { $pick = $frontend[0]; }
    echo "\nM2CONFIG ", $pick, "|", ($admin[0] ?? ""), "\n";
'
CONFIG_PHP=""
active=""
if host_authoritative app/etc/config.php; then
    [[ -f "${MAGENTO_ROOT}/app/etc/config.php" ]] && CONFIG_PHP="${MAGENTO_ROOT}/app/etc/config.php"
    [[ -z "$CONFIG_PHP" && -f "app/etc/config.php" ]] && CONFIG_PHP="app/etc/config.php"
fi
if [[ -n "$CONFIG_PHP" ]] && command -v php >/dev/null 2>&1; then
    active="$(php -r "$CONFIG_THEMES_PHP" "$CONFIG_PHP" 2>/dev/null </dev/null | grep -m1 '^M2CONFIG ' || true)"
elif [[ -n "$RUNNER_PROBE" ]]; then
    # No PHP on the host, or the file is only in the container.
    CONFIG_PHP="app/etc/config.php in the runner"
    active="$(${RUNNER} php -r "$CONFIG_THEMES_PHP" app/etc/config.php 2>/dev/null </dev/null | grep -m1 '^M2CONFIG ' || true)"
fi
if [[ -n "$active" ]]; then
    active="${active#M2CONFIG }"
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
if [[ "$THEME_FRONTEND" == "null" && -f "$COMPOSER_JSON_FILE" ]]; then
    has_hyva=$(project_read has-package "$COMPOSER_JSON_FILE" "${THEME_PRESETS}/hyva.json")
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
#
# vendor/ is read on the host when the host copy is the one to read. A stack that keeps vendor/ in the
# container has none on the host, or an old copy: then the PHP of the container lists the themes, and so it
# does for any container runner when the host has no vendor/ at all. resolution_source["theme.vendor"] says
# so; it is absent when the host was read.
# shellcheck disable=SC2016  # PHP code, not shell
VENDOR_THEMES_PHP='
    $isCode = static fn (string $c): bool => (bool) preg_match("#\\A[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*\\z#", $c);
    $themes = [];
    foreach (glob("vendor/*/*/registration.php") ?: [] as $reg) {
        $c = (string) @file_get_contents($reg);
        if (stripos($c, "ComponentRegistrar::THEME") === false) { continue; }
        if (!preg_match("#[\x27\"]frontend/([^\x27\"]+)[\x27\"]#", $c, $m)) { continue; }
        $path = trim($m[1]);
        if (!$isCode($path) || isset($themes[$path])) { continue; }
        $xml = dirname($reg) . "/theme.xml";
        $parent = "";
        if (is_file($xml) && preg_match("#<parent>\s*([^<]+?)\s*</parent>#", (string) @file_get_contents($xml), $p)
            && $isCode(trim($p[1]))) { $parent = trim($p[1]); }
        $themes[$path] = $parent;
    }
    echo "\nM2THEMES ", json_encode((object) $themes), "\n";
'
THEME_CHAIN_JSON="null"
THEME_VENDOR_SRC=""
breeze_ancestor=""
if [[ -n "$HAVE_PYTHON" ]]; then
    vendor_source="host"
    vendor_why=""
    if ! host_authoritative vendor; then
        vendor_why="the container does not share vendor/ with the host"
    elif [[ -z "$STACK" && -n "$RUNNER_PROBE" && ! -d "${MAGENTO_ROOT%/}/vendor" ]]; then
        vendor_why="the host has no vendor/"
    fi
    if [[ -n "$vendor_why" ]]; then
        vendor_map="$(${RUNNER} php -r "$VENDOR_THEMES_PHP" 2>/dev/null </dev/null | grep -m1 '^M2THEMES ' || true)"
        if [[ -n "$vendor_map" && -z "$FETCH_DIR" ]]; then FETCH_DIR="$(mktemp -d 2>/dev/null)" || FETCH_DIR=""; fi
        if [[ -n "$vendor_map" && -n "$FETCH_DIR" ]]; then
            printf '%s\n' "${vendor_map#M2THEMES }" > "${FETCH_DIR}/vendor-themes.json"
            vendor_source="${FETCH_DIR}/vendor-themes.json"
            # Without a stack the field appears only when the runner knows a theme: a project that resolved
            # before keeps its document.
            if [[ -n "$STACK" || "$vendor_map" != "M2THEMES {}" ]]; then
                THEME_VENDOR_SRC="runner: vendor/*/*/registration.php (${vendor_why})"
            fi
        elif [[ -n "$STACK" ]]; then
            vendor_source="none"
            THEME_VENDOR_SRC="not read: ${vendor_why}, and the runner did not list the themes"
        fi
    fi

    theme_probe="$(project_read themes "$MAGENTO_ROOT" "$([[ "$THEME_FRONTEND" == "null" ]] && echo "" || echo "$THEME_FRONTEND")" "${THEME_PRESETS}/breeze.json" "$vendor_source")"
    if [[ -n "$theme_probe" ]]; then
        { IFS= read -r fs_pick; IFS= read -r fs_leaves; IFS= read -r fs_found; IFS= read -r fs_chain
          IFS= read -r breeze_ancestor; } <<< "$theme_probe" || true
        THEME_CHAIN_JSON="${fs_chain:-null}"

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

if [[ -f "$COMPOSER_JSON_FILE" && -n "$HAVE_PYTHON" ]]; then
    BREEZE_PACKAGES_JSON=$(project_read packages "$COMPOSER_JSON_FILE" "${THEME_PRESETS}/breeze.json")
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
if [[ "$THEME_FRONTEND" != "null" && "$THEME_FRONTEND" != "hyva" && -n "$breeze_ancestor" ]]; then
    BREEZE_ACTIVE="true"
    BREEZE_PARENT="$breeze_ancestor"
    if [[ -z "$BREEZE_SRC" ]]; then
        BREEZE_SRC="theme.frontend parent chain resolves to ${breeze_ancestor}"
    else
        BREEZE_SRC="${BREEZE_SRC}; theme.frontend chain → ${breeze_ancestor}"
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

    if host_authoritative vendor && [[ -x "$host_path" ]]; then
        case "$RUNNER_KIND" in
            docker-compose|docker-exec|custom) printf '"vendor/bin/%s"' "$tool" ;;
            *)                                 printf '"%s"' "$host_path" ;;
        esac
        return
    fi

    case "$RUNNER_KIND" in
        docker-compose|docker-exec|custom)
            if [[ -n "$RUNNER_TOOLS" ]]; then
                if [[ "$RUNNER_TOOLS" == *" ${tool} "* ]]; then printf '"vendor/bin/%s"' "$tool"; return; fi
            elif [[ -n "$RUNNER_PROBE" ]] && ${RUNNER} test -x "vendor/bin/${tool}" >/dev/null 2>&1 </dev/null; then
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

# One question to the runner for all of vendor/bin, when the host cannot answer for every tool: each call
# into a container takes up to a second. RUNNER_TOOLS is then " phpcs phpstan … ". A runner that does not
# answer it (no sh) is asked tool by tool in probe_vendor_tool.
VENDOR_TOOLS="phpcs phpstan phpunit phpmd rector psalm php-cs-fixer n98-magerun2"
RUNNER_TOOLS=""
if [[ -n "$RUNNER_PROBE" ]]; then
    ask=""
    for tool in $VENDOR_TOOLS; do
        if ! host_authoritative vendor || [[ ! -x "${MAGENTO_ROOT%/}/vendor/bin/${tool}" ]]; then ask=1; fi
    done
    if [[ -n "$ask" ]]; then
        # shellcheck disable=SC2016,SC2086  # $@ and $t belong to the shell in the container; the list is words
        RUNNER_TOOLS="$(${RUNNER} sh -c 'printf M2TOOLS; for t in "$@"; do [ -x "vendor/bin/$t" ] && printf " %s" "$t"; done; echo " "' sh $VENDOR_TOOLS 2>/dev/null </dev/null | grep -m1 '^M2TOOLS ' || true)"
        RUNNER_TOOLS="${RUNNER_TOOLS#M2TOOLS}"
    fi
fi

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
        elif [[ -n "$RUNNER_PROBE" ]]; then
            for name in n98-magerun2 magerun2 n98-magerun2.phar; do
                # shellcheck disable=SC2016  # $1 belongs to the shell in the container
                if grep -q "/${name}\$" <<< "$(${RUNNER} sh -c 'command -v "$1"' sh "$name" </dev/null 2>/dev/null)"; then
                    T_MAGERUN2="\"${name}\""
                    MAGERUN2_SRC="runner: PATH"
                    break
                fi
            done
            # A copy in bin/ of the Magento root: where the helper of docker-magento puts it.
            if [[ "$T_MAGERUN2" == "null" ]] && ${RUNNER} test -x bin/n98-magerun2.phar >/dev/null 2>&1 </dev/null; then
                T_MAGERUN2='"bin/n98-magerun2.phar"'
                MAGERUN2_SRC="runner: bin"
            fi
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

# --- Stack profile ---
# Everything a consumer needs to work with the stack, so that it never branches on the name.
STACK_PROFILE_JSON="null"
if [[ -n "$STACK" ]]; then
    STACK_XDEBUG_RUNNER=""
    [[ -n "$STACK_XDEBUG_SERVICE" ]] && STACK_XDEBUG_RUNNER="${STACK_COMPOSE} exec -T ${STACK_XDEBUG_SERVICE}"
    STACK_PROFILE_JSON="{
    \"php_service\": $(json_or_null "$STACK_PHP_SERVICE"),
    \"xdebug_service\": $(json_or_null "$STACK_XDEBUG_SERVICE"),
    \"db_service\": $(json_or_null "$STACK_DB_SERVICE"),
    \"host_root\": $(json_or_null "$MAGENTO_ROOT"),
    \"container_root\": $(json_or_null "$STACK_CONTAINER_ROOT"),
    \"synced_paths\": ${STACK_SYNCED_JSON},
    \"sync_to\": $(json_or_null "$STACK_SYNC_TO"),
    \"sync_from\": $(json_or_null "$STACK_SYNC_FROM"),
    \"start\": $(json_or_null "$STACK_START"),
    \"xdebug_runner\": $(json_or_null "$STACK_XDEBUG_RUNNER")
  }"
    STACK_SRC="${STACK_SRC}; ${STACK_STATE}"
fi

# --- Assemble JSON ---
THEME_VENDOR_LINE=""
if [[ -n "$THEME_VENDOR_SRC" ]]; then
    THEME_VENDOR_LINE=$'\n'"    \"theme.vendor\": $(json_or_null "$THEME_VENDOR_SRC"),"
fi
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

  "stack": $(json_or_null "$STACK"),
  "stack_profile": ${STACK_PROFILE_JSON},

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
    "stack": $(json_or_null "$STACK_SRC"),
    "edition": $(json_or_null "$EDITION_SRC"),
    "magento_version": $(json_or_null "$MAGENTO_VERSION_SRC"),
    "distribution_version": $(json_or_null "$DISTRIBUTION_VERSION_SRC"),
    "b2b_version": $(json_or_null "$B2B_VERSION_SRC"),
    "php_version": $(json_or_null "$PHP_VERSION_SRC"),
    "execution_mode": $(json_or_null "$EXECUTION_MODE_SRC"),
    "theme.frontend": $(json_or_null "$THEME_FRONTEND_SRC"),
    "theme.adminhtml": $(json_or_null "$THEME_ADMIN_SRC"),${THEME_VENDOR_LINE}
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
