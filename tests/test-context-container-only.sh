#!/usr/bin/env bash
# A project whose PHP and vendor/ are only in a container resolves in full, also without PHP on the host:
# composer.json, composer.lock and the themes are read without PHP, app/etc/config.php by the PHP of the container,
# and what the container does not share with the host (vendor/, bin/) is asked there, never taken from an old copy on
# the host. Docker is a stub whose container is a folder of its own.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
REAL_PHP="$(command -v php)" || { echo "skip: php not on PATH (the stub container runs it)"; exit 77; }
export REAL_PHP

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
SHOP="$WORK/shop"
export SHOP LOG="$WORK/log" STUB_MOUNTS="$WORK/mounts" CONTAINER="$WORK/container"
mkdir -p "$WORK/path" "$WORK/nophp" "$SHOP/bin" "$SHOP/src" "$CONTAINER"

# The container is the folder $CONTAINER: a command behind the runner runs there, and sees nothing of the host.
cat > "$WORK/path/docker" <<'STUB'
#!/usr/bin/env bash
container() {
    printf '%s\n' "$1 ${2:-}" >> "$LOG"
    [ -t 0 ] || [ ! -p /dev/stdin ] || echo "STDIN IS A PIPE: $*" >> "$LOG"
    cd "$CONTAINER" || exit 1
    case "$1" in
        php) shift; [ -z "${NOISY:-}" ] || echo "Deprecated: something in the container"; exec "$REAL_PHP" "$@" ;;
        test|cat|sh) exec "$@" ;;
        *) exit 1 ;;
    esac
}
case "$1" in
    ps) : ;;
    compose)
        shift
        while [ "${1:-}" = -f ]; do shift 2; done
        case "$*" in
            "config --format json") cat "${STUB_MODEL:-/nonexistent}" 2>/dev/null || exit 1 ;;
            "ps --services"*) [ -n "${UP:-}" ] && printf 'app\n%s\ndb\n' "${SERVICE:-phpfpm}"; exit 0 ;;
            "ps -q "*) [ -n "${UP:-}" ] && echo cid-php; exit 0 ;;
            "exec -T -u magento php "*) [ -n "${UP:-}" ] || exit 1; shift 5; container "$@" ;;
            "exec -T phpfpm "*) [ -n "${UP:-}" ] || exit 1; shift 3; container "$@" ;;
            *) exit 1 ;;
        esac ;;
    inspect) case "$*" in *'.Mounts'*) cat "$STUB_MOUNTS" ;; *) exit 1 ;; esac ;;
    *) exit 1 ;;
esac
STUB
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/path/npx"
chmod +x "$WORK/path/"*
# A PATH without PHP: the stub and the commands that the scripts need, nothing else.
for c in bash sh env python3 dirname basename cat sed grep awk cut tr head tail find sort date mkdir mv rm xargs \
    sha256sum mktemp wc chmod test; do
    [ -n "$(type -P "$c")" ] && ln -s "$(type -P "$c")" "$WORK/nophp/$c"
done
ln -s "$WORK/path/docker" "$WORK/path/npx" "$WORK/nophp/"

# --- the stack, as bin/setup leaves it
printf '#!/usr/bin/env bash\ndocker compose -f compose.yaml -f compose.dev.yaml "$@"\n' > "$SHOP/bin/docker-compose"
printf '#!/usr/bin/env bash\nbin/docker-compose exec -T phpfpm "$@"\n' > "$SHOP/bin/clinotty"
# docker-magento has a bin/magento of its own in the project root. It is not the Magento CLI.
printf '#!/usr/bin/env bash\nbin/clinotty bin/magento "$@"\n' > "$SHOP/bin/magento"
touch "$SHOP/bin/copytocontainer" "$SHOP/bin/copyfromcontainer" "$SHOP/bin/start"
chmod +x "$SHOP/bin/"*
printf 'services:\n  phpfpm:\n    image: markoshust/magento-php:8.4-fpm-4\n' > "$SHOP/compose.yaml"
echo 'services: {}' > "$SHOP/compose.dev.yaml"

# The container: all of Magento. vendor/ has a Breeze theme and two tools, bin/ has the CLI.
theme() { # theme <folder> <code> [<parent>]: a theme package as Composer installs it
    mkdir -p "$1"
    printf "<?php\n\\\\Magento\\\\Framework\\\\Component\\\\ComponentRegistrar::register(\n    ComponentRegistrar::THEME,\n    'frontend/%s',\n    __DIR__\n);\n" "$2" > "$1/registration.php"
    printf '<theme><title>t</title>%s</theme>\n' "${3:+<parent>$3</parent>}" > "$1/theme.xml"
}
mkdir -p "$CONTAINER/bin" "$CONTAINER/vendor/bin" "$CONTAINER/app/etc" "$CONTAINER/app/design/frontend/Acme/child"
theme "$CONTAINER/vendor/swissup/breeze-blank" Swissup/breeze-blank
theme "$CONTAINER/vendor/magento/theme-frontend-blank" Magento/blank
touch "$CONTAINER/bin/magento"
printf '#!/bin/sh\n' > "$CONTAINER/vendor/bin/phpcs"; cp "$CONTAINER/vendor/bin/phpcs" "$CONTAINER/vendor/bin/phpunit"
chmod +x "$CONTAINER/vendor/bin/"*
cat > "$CONTAINER/composer.json" <<'JSON'
{"require": {"magento/product-community-edition": "2.4.8-p1", "php": "~8.3.0||~8.4.0", "swissup/breeze-blank": "^2.0",
             "acme/module-one": "1.0.0", "acme/module-two": "1.0.0", "example/module-x": "1.0.0"}}
JSON
echo '{"packages": [{"name": "magento/product-community-edition", "version": "2.4.8-p1"}], "packages-dev": []}' > "$CONTAINER/composer.lock"
echo "<?php return ['modules' => ['Magento_Store' => 1]];" > "$CONTAINER/app/etc/config.php"
echo '<theme><title>c</title><parent>Swissup/breeze-blank</parent></theme>' > "$CONTAINER/app/design/frontend/Acme/child/theme.xml"

# The host: what the default mounts share, as the same files. No vendor/ and no bin/.
share() { # share <path>…: the container and the host have the same file or folder
    local path
    for path in "$@"; do mkdir -p "$(dirname "$SHOP/src/$path")"; rm -rf "$SHOP/src/$path"; ln -s "$CONTAINER/$path" "$SHOP/src/$path"; done
}
DEFAULT="app/design app/etc composer.json composer.lock"
mounts() { # mounts <path>…: the bind mounts of the PHP container, and the volume below them
    : > "$STUB_MOUNTS"
    local path
    for path in "$@"; do
        if [ "$path" = . ]; then printf 'bind|%s|/var/www/html\n' "$SHOP/src" >> "$STUB_MOUNTS"
        else printf 'bind|%s|/var/www/html/%s\n' "$SHOP/src/$path" "$path" >> "$STUB_MOUNTS"; fi
    done
    printf 'volume|/var/lib/docker/volumes/shop_appdata/_data|/var/www/html\n' >> "$STUB_MOUNTS"
}
# shellcheck disable=SC2086  # a list of paths
{ share $DEFAULT; mounts $DEFAULT; }

RESOLVER="$ROOT/skills/context/scripts/resolve-context.sh"
resolve() { # resolve [<PATH>]: the document goes to $WORK/doc.json. Its stdin is a pipe
    : > "$LOG"
    (cd "$SHOP" && echo unread | UP=1 PATH="${1:-$WORK/path:$PATH}" bash "$RESOLVER" --no-write 2>"$WORK/err") > "$WORK/doc.json"
}
get() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); print(json.dumps(eval(sys.argv[2])))' "$WORK/doc.json" "$1"; }
is() { local got; got="$(get "$2")"; [ "$got" = "$3" ] || fail "$1: $2 is $got, expected $3"; }
asked() { grep -qx -- "$1" "$LOG"; }
S='d["resolution_source"]'
# The document without its time and without the tools of the host, which follow the PATH of the test.
plain() { grep -vE '"(resolvedAt|xmllint|composer|semgrep|gitleaks|trufflehog|node|pa11y|gh|curl)": ' "$WORK/doc.json"; }

# --- default mounts, PHP on the host: vendor/ and bin/ are asked in the container
resolve
is "versions" '[d["edition"], d["magento_version"], d["php_constraint"]]' '["open-source", "2.4.8-p1", "~8.3.0||~8.4.0"]'
is "edition source" "${S}[\"edition\"]" '"src/composer.json:magento/product-community-edition"'
is "vendor from composer.json" '[d["vendor"], d["resolution_source"]["vendor"]]' '["Acme", "src/composer.json:require (most-frequent {name}/module-* vendor)"]'
is "theme" 'd["theme"]["frontend"]' '"Acme/child"'
is "chain reaches the theme in vendor/" 'd["theme"]["chain"]' '["Acme/child", "Swissup/breeze-blank"]'
SCAN='d["theme"]["frontend_source"].split(";")[0]'
is "themes of app/design and of vendor/ in the container" "$SCAN" '"component registration scan (3 frontend themes"'
is "Breeze" '[d["theme"]["breeze"][k] for k in ("installed", "active", "parent", "packages")]' '[true, true, "Swissup/breeze-blank", ["swissup/breeze-blank"]]'
is "where the vendor themes come from" "${S}[\"theme.vendor\"]" '"runner: vendor/*/*/registration.php (the container does not share vendor/ with the host)"'
is "tools of the container" '[d["tools"][k] for k in ("phpcs", "phpunit", "phpstan")]' '["vendor/bin/phpcs", "vendor/bin/phpunit", null]'
is "CLI" '[d["magento_cli"], d["resolution_source"]["magento_cli"]]' '["bin/clinotty bin/magento", "{runner} + bin/magento exists in the runner, not on the host"]'
grep -q 'STDIN IS A PIPE' "$LOG" && fail "a command in the container can read the stdin of the resolver: $(grep -m1 STDIN "$LOG")"
[ "$(grep -c '^sh -c$' "$LOG")" -le 4 ] || fail "vendor/bin is asked tool by tool: $(grep -c . "$LOG") calls"
[ "$(grep -c '^test -x$' "$LOG")" -le 1 ] || fail "vendor/bin is asked tool by tool although the runner answers the list"
plain > "$WORK/with-php.json"

# --- the same without PHP on the host: the same document
resolve "$WORK/nophp"
[ -s "$WORK/doc.json" ] || fail "no document without PHP on the host: $(cat "$WORK/err")"
diff "$WORK/with-php.json" <(plain) > "$WORK/diff" || fail "the document differs without PHP on the host:
$(cat "$WORK/diff")"
OUT="$(cd "$SHOP" && UP=1 PATH="$WORK/nophp" bash "$ROOT/skills/context/scripts/doctor.sh" 2>/dev/null)"
case "$OUT" in *"php is not on the host, and is not needed there"*) ;; *) fail "doctor without host PHP: $OUT" ;; esac
case "$OUT" in *"PROBLEM php is not on the host"*) fail "doctor calls a missing host PHP a problem although the container has PHP" ;; esac
case "$OUT" in *"in vendor/bin, only in the container: phpcs, phpunit"*) ;; *) fail "doctor does not place the tools: $OUT" ;; esac

# --- config.php names the themes: the PHP of the container evaluates it, and warnings on stdout do no harm
cat > "$CONTAINER/app/etc/config.php" <<'PHP'
<?php return ['themes' => [
    'frontend/Magento/blank' => ['area' => 'frontend', 'theme_path' => 'Magento/blank'],
    'frontend/Acme/child' => ['area' => 'frontend', 'theme_path' => 'Acme/child'],
    'adminhtml/Magento/backend' => ['area' => 'adminhtml', 'theme_path' => 'Magento/backend']]];
PHP
resolve; plain > "$WORK/with-php.json"
is "config.php, host PHP" '[d["theme"]["frontend"], d["theme"]["adminhtml"], d["theme"]["adminhtml_source"]]' \
    '["Acme/child", "Magento/backend", "src/app/etc/config.php:themes[].area=adminhtml (registered)"]'
NOISY=1 resolve "$WORK/nophp"
is "config.php, PHP of the container" '[d["theme"]["frontend"], d["theme"]["adminhtml"], d["theme"]["adminhtml_source"]]' \
    '["Acme/child", "Magento/backend", "app/etc/config.php in the runner:themes[].area=adminhtml (registered)"]'
is "noise before the theme list" '[d["theme"]["chain"], d["theme"]["breeze"]["active"]]' '[["Acme/child", "Swissup/breeze-blank"], true]'
diff <(grep -v 'config.php' "$WORK/with-php.json") <(plain | grep -v 'config.php') > "$WORK/diff" \
    || fail "apart from the source of config.php the document differs without host PHP: $(cat "$WORK/diff")"
echo "<?php return ['modules' => ['Magento_Store' => 1]];" > "$CONTAINER/app/etc/config.php"

# --- an old copy of vendor/ and bin/ on the host is not trusted: the container does not share them
theme "$SHOP/src/vendor/old/theme" Old/gone
mkdir -p "$SHOP/src/vendor/bin" "$SHOP/src/bin"
printf '#!/bin/sh\n' > "$SHOP/src/vendor/bin/psalm"; chmod +x "$SHOP/src/vendor/bin/psalm"
touch "$SHOP/src/bin/magento"
resolve
is "old tool on the host" '[d["tools"]["psalm"], d["tools"]["phpcs"]]' '[null, "vendor/bin/phpcs"]'
is "old theme on the host" "[d[\"theme\"][\"frontend\"], $SCAN]" '["Acme/child", "component registration scan (3 frontend themes"]'
is "CLI is asked although the host has a copy" "${S}[\"magento_cli\"]" '"{runner} + bin/magento exists in the runner (the copy on the host is not shared with it)"'
OUT="$(cd "$SHOP" && UP=1 PATH="$WORK/path:$PATH" bash "$ROOT/skills/context/scripts/doctor.sh" 2>/dev/null)"
case "$OUT" in *"in vendor/bin, only in the container: phpcs, phpunit"*) ;; *) fail "doctor takes the old vendor/ of the host: $OUT" ;; esac
case "$OUT" in *"psalm is missing: src/vendor/bin/psalm exists"*) fail "doctor reads the old vendor/bin of the host" ;; esac
mv "$CONTAINER/bin/magento" "$WORK/magento"; resolve
is "no CLI in the container: neither the old copy nor the wrapper of the stack counts" 'd["magento_cli"]' null
mv "$WORK/magento" "$CONTAINER/bin/magento"

# --- the whole root is shared (the Linux mounts): the host is read, and the container is not asked for it
rm -rf "$SHOP/src"; ln -s "$CONTAINER" "$SHOP/src"; mounts .
resolve
is "whole root: mounts" 'd["stack_profile"]["synced_paths"]' '["."]'
is "whole root: theme" "[d[\"theme\"][\"chain\"], $SCAN]" '[["Acme/child", "Swissup/breeze-blank"], "component registration scan (3 frontend themes"]'
is "whole root: no word about the runner" "${S}.get(\"theme.vendor\")" null
is "whole root: tools and CLI" '[d["tools"]["phpcs"], d["tools"]["psalm"], d["resolution_source"]["magento_cli"]]' '["vendor/bin/phpcs", null, "{runner} + bin/magento exists"]'
asked 'php -r' && grep -q M2THEMES "$LOG" && fail "the container was asked for themes that the host has"
rm "$SHOP/src"; mkdir "$SHOP/src"

# --- while bin/setup installs: no bind mount yet, the host has nothing, and composer.json is read in the container
mounts
resolve "$WORK/nophp"
is "nothing shared" 'd["stack_profile"]["synced_paths"]' '[]'
is "composer.json of the container" '[d["edition"], d["magento_version"], d["vendor"]]' '["open-source", "2.4.8-p1", "Acme"]'
is "its source" "[${S}[\"edition\"], ${S}[\"vendor\"]]" '["composer.json in the runner:magento/product-community-edition", "composer.json in the runner:require (most-frequent {name}/module-* vendor)"]'
is "Breeze package without a host file" 'd["theme"]["breeze"]["installed"]' true
is "theme only in the container is not on the host" 'd["theme"]["chain"]' '["Swissup/breeze-blank"]'
# An old composer.json on the host that the container does not share is not read.
echo '{"require": {"magento/product-enterprise-edition": "2.4.6"}}' > "$SHOP/src/composer.json"
resolve
is "old composer.json on the host" '[d["edition"], d["magento_version"]]' '["open-source", "2.4.8-p1"]'
# shellcheck disable=SC2086  # a list of paths
{ rm -rf "$SHOP/src"; mkdir "$SHOP/src"; share $DEFAULT; mounts $DEFAULT; }

# --- Docker Desktop hides the source of most mounts: the Compose model names it. Renamed files are not shared
{
    printf '%s\n' "$SHOP/compose.yaml,$SHOP/compose.dev.yaml"
    printf 'bind|/run/desktop/mnt/host/wsl/docker-desktop-bind-mounts/Distro/%s|/var/www/html/%s\n' \
        aaa composer.json bbb app/design ccc package.json ddd app/etc eee patches
    printf 'bind|%s|/var/www/html/%s\n' "$SHOP/src/composer.lock" composer.lock "$SHOP/src/nginx.conf.sample" nginx.conf
    printf 'volume|/var/lib/docker/volumes/shop_appdata/_data|/var/www/html\n'
} > "$STUB_MOUNTS"
python3 -I - "$SHOP/src" > "$WORK/model.json" <<'PY'
import json, sys
src = sys.argv[1]
pairs = [('composer.json', 'composer.json'), ('app/design', 'app/design'), ('package.json.sample', 'package.json'),
         ('app/etc', 'app/etc'), ('../patches', 'patches'), ('composer.lock', 'composer.lock'),
         ('nginx.conf.sample', 'nginx.conf')]
volumes = [{'type': 'volume', 'source': 'appdata', 'target': '/var/www/html'}]
volumes += [{'type': 'bind', 'source': f'{src}/{s}', 'target': f'/var/www/html/{t}'} for s, t in pairs]
print(json.dumps({'services': {'phpfpm': {'volumes': volumes}}}))
PY
export STUB_MODEL="$WORK/model.json"
touch "$SHOP/src/package.json" "$SHOP/src/nginx.conf"; mkdir -p "$SHOP/src/patches"   # also there, but not what is mounted
resolve
is "hidden sources, with the model" 'd["stack_profile"]["synced_paths"]' '["app/design", "app/etc", "composer.json", "composer.lock"]'
# Without the model the host decides for a hidden source, and a source that docker names is compared as before.
STUB_MODEL="$WORK/none" resolve
is "hidden sources, no model" 'd["stack_profile"]["synced_paths"]' '["app/design", "app/etc", "composer.json", "composer.lock", "package.json", "patches"]'
rm -rf "$SHOP/src/package.json" "$SHOP/src/nginx.conf" "$SHOP/src/patches"
STUB_MODEL="$WORK/none" resolve
is "hidden sources, no model, no such file on the host" 'd["stack_profile"]["synced_paths"]' '["app/design", "app/etc", "composer.json", "composer.lock"]'
# shellcheck disable=SC2086  # a list of paths
mounts $DEFAULT

# --- not a stack: a Compose project whose vendor/ is only in the container gets its themes from there too
rm "$SHOP/bin/clinotty"; printf 'services:\n  php:\n    image: acme/php\n' > "$SHOP/compose.yaml"
(cd "$SHOP" && rm -rf src && mkdir -p app/design/frontend/Acme/child && cp "$CONTAINER/composer.json" "$CONTAINER/composer.lock" . \
    && cp "$CONTAINER/app/design/frontend/Acme/child/theme.xml" app/design/frontend/Acme/child/)
SERVICE=php resolve
is "generic runner" '[d["stack"], d["runner"]]' '[null, "docker compose exec -T -u magento php"]'
is "generic runner: themes" "$SCAN" '"component registration scan (3 frontend themes"'
is "generic runner: source" "${S}[\"theme.vendor\"]" '"runner: vendor/*/*/registration.php (the host has no vendor/)"'
mkdir "$SHOP/vendor"; SERVICE=php resolve
is "generic runner with vendor/ on the host: the host is read" "[$SCAN, ${S}.get(\"theme.vendor\")]" '["component registration scan (1 frontend themes", null]'

# --- no container and no PHP on the host: that is a problem, and doctor says so
OUT="$(cd "$SHOP" && PATH="$WORK/nophp" bash "$ROOT/skills/context/scripts/doctor.sh" 2>/dev/null)"
case "$OUT" in *"PROBLEM php is not on the host, and no container runs it"*) ;; *) fail "doctor without any PHP: $OUT" ;; esac
(cd "$SHOP" && PATH="$WORK/nophp" bash "$RESOLVER" --no-write 2>/dev/null) > "$WORK/doc.json"
is "no PHP at all: the files are still read" '[d["runner_kind"], d["edition"], d["magento_version"], d["theme"]["frontend"]]' '[null, "open-source", "2.4.8-p1", "Acme/child"]'

[ "$FAIL" -eq 0 ] && echo "PASS: a project with PHP and vendor/ only in the container resolves in full, without PHP on the host"
exit "$FAIL"
