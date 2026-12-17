#!/usr/bin/env bash
# stack-skill-fixture.sh — a project as markshust/docker-magento leaves it, for tests of skill scripts.
# Source it. No Docker: bin/clinotty is a stand-in that behaves like the real one where it matters.
#
#   stack_fixture <work dir>     builds the project and sets:
#       SHOP      the project root on the host. Magento root: $SHOP/src
#       BOX       the Magento root in the "container" (…/var/www/html). Only app/ and var/ are shared
#                 with the host (links in $SHOP/src), as with the default mounts. vendor/ is here only.
#       BOX_BIN   directory first on PATH inside the container: put a `php` or `composer` stand-in here
#       BOX_LOG   one line per command that reached the container
#       SYNC_LOG  one line per bin/copytocontainer and bin/copyfromcontainer call
#   The context is written to $SHOP/.claude/.cache/context.json.
#
# bin/clinotty, like the real one: works only from the project root, reads all of stdin, runs the
# command in the container's Magento root, and takes "VAR=value" as a command name.

stack_fixture() {
    local work="$1"
    SHOP="$work/shop"
    BOX="$work/box/var/www/html"
    BOX_BIN="$work/box/bin"
    BOX_LOG="$work/box.log"
    SYNC_LOG="$work/sync.log"
    export SHOP BOX BOX_BIN BOX_LOG SYNC_LOG
    mkdir -p "$SHOP/bin" "$SHOP/src" "$SHOP/.claude/.cache" "$BOX/app/code" "$BOX/app/etc" "$BOX/var" \
        "$BOX/vendor/bin" "$BOX/bin" "$BOX_BIN"
    : > "$BOX_LOG"; : > "$SYNC_LOG"
    ln -s "$BOX/app" "$SHOP/src/app"
    ln -s "$BOX/var" "$SHOP/src/var"

    cat > "$SHOP/bin/clinotty" <<'STUB'
#!/usr/bin/env bash
[ -f bin/clinotty ] || { echo "bin/clinotty: not in the project root" >&2; exit 127; }
cat >/dev/null
case "${1:-}" in *=*) echo "exec: \"$1\": executable file not found" >&2; exit 127 ;; esac
printf '%s\n' "$*" >> "$BOX_LOG"
cd "$BOX" || exit 1
PATH="$BOX_BIN:$PATH" exec "$@"
STUB
    cat > "$SHOP/bin/copytocontainer" <<'STUB'
#!/usr/bin/env bash
[ -f bin/clinotty ] || exit 127
echo "to $1" >> "$SYNC_LOG"
mkdir -p "$(dirname "$BOX/$1")" && rm -rf "${BOX:?}/$1" && cp -R "src/$1" "$BOX/$1"
STUB
    cat > "$SHOP/bin/copyfromcontainer" <<'STUB'
#!/usr/bin/env bash
[ -f bin/clinotty ] || exit 127
echo "from $1" >> "$SYNC_LOG"
mkdir -p "$(dirname "src/$1")" && rm -rf "src/${1:?}" && cp -R "$BOX/$1" "src/$1"
STUB
    printf '#!/usr/bin/env bash\nexit 0\n' > "$SHOP/bin/start"
    chmod +x "$SHOP/bin/"*

    cat > "$SHOP/.claude/.cache/context.json" <<'JSON'
{
  "project_root": ".",
  "magento_root": "src",
  "module_dir": "src/app/code",
  "runner": "bin/clinotty",
  "runner_kind": "docker-compose",
  "magento_cli": "bin/clinotty bin/magento",
  "composer": "bin/clinotty composer",
  "stack": "docker-magento",
  "stack_profile": {
    "php_service": "phpfpm",
    "xdebug_service": null,
    "db_service": "db",
    "host_root": "src",
    "container_root": "/var/www/html",
    "synced_paths": ["app/code", "app/design", "app/etc", "composer.json", "composer.lock", "generated", "var"],
    "sync_to": "bin/copytocontainer",
    "sync_from": "bin/copyfromcontainer",
    "start": "bin/start",
    "xdebug_runner": null
  },
  "tools": {"phpcs": "vendor/bin/phpcs", "phpstan": "vendor/bin/phpstan"}
}
JSON
}

# stack_php_stub — a `php` for the container: -v, -l <file>, -r with realpath or PHP_VERSION.
stack_php_stub() {
    cat > "$BOX_BIN/php" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
    -v) echo "PHP 8.4.1 (cli)" ;;
    -l) if [ ! -f "$2" ]; then echo "Could not open input file: $2"; exit 1; fi
        if grep -q BROKEN "$2"; then echo "PHP Parse error:  syntax error in $2 on line 2"; exit 255; fi
        echo "No syntax errors detected in $2" ;;
    -r) case "$2" in
            *realpath*) python3 -I -c 'import os, sys; p = sys.argv[1]; print(os.path.realpath(p) if os.path.exists(p) else "", end="")' "${4:-}" ;;
            *PHP_VERSION*) printf 8.4.1 ;;
            *json_decode*) python3 -I -c 'import json, re, sys; json.load(open(re.search(r"file_get_contents\(.([^)]*).\)", sys.argv[1]).group(1)))' "$2" ;;
            *) exit 1 ;;
        esac ;;
    *) exit 1 ;;
esac
STUB
    chmod +x "$BOX_BIN/php"
}
