#!/usr/bin/env bash
# markshust/docker-magento is recognised from its files, and the context then fits it: the runner is the stack's
# own bin/clinotty and sets no user, Magento is in src/ although most of it is only in the container, the CLI and
# the tools are looked for in the container, and a stack that is down gets no other PHP. A project that only looks
# similar resolves as before. Docker is a stub.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
SHOP="$WORK/shop"
export SHOP LOG="$WORK/log" STUB_MOUNTS="$WORK/mounts"
mkdir -p "$WORK/path" "$SHOP/bin" "$SHOP/src/app/etc"

# The container: $UP is set while phpfpm runs. Every command that reaches it is logged with its stdin state.
cat > "$WORK/path/docker" <<'STUB'
#!/usr/bin/env bash
container() {
    printf '%s\n' "$*" >> "$LOG"
    [ -t 0 ] || [ ! -p /dev/stdin ] || echo "STDIN IS A PIPE: $*" >> "$LOG"
    case "$1 ${2:-} ${3:-}" in
        "php -r "*) echo 8.4.1 ;;
        "test -f bin/magento") [ -z "${NO_CLI:-}" ] ;;
        "test -x vendor/bin/phpcs") true ;;
        "test -x bin/n98-magerun2.phar") [ -n "${MAGERUN:-}" ] ;;
        "id -u app") echo 1000 ;;
        "id -u "*) echo "id: '$3': no such user" >&2; exit 1 ;;
        bin/n98-magerun2.phar*) echo '{"0":{"Group":"php","Message":"fine","Result":"ok"}}' ;;
        *) exit 1 ;;
    esac
}
case "$1" in
    ps) printf '%s\n' ${NAMES:-} ;;
    compose)
        shift
        while [ "${1:-}" = -f ]; do shift 2; done
        case "$*" in
            "ps --services"*) [ -n "${UP:-}" ] && printf 'app\nphpfpm\ndb\n'; exit 0 ;;
            "ps -q phpfpm") [ -n "${UP:-}" ] && echo cid-phpfpm; exit 0 ;;
            "ps -q php") echo cid-other ;;
            "exec -T -u "*) [ -n "${UP:-}" ] || exit 1; [ "$4" = app ] || exit 126; shift 5; container "$@" ;;
            "exec -T "*) [ -n "${UP:-}" ] || exit 1; shift 3; container "$@" ;;
            *) exit 1 ;;
        esac ;;
    inspect)
        case "$*" in
            *'{{.Id}}'*) case "${!#}" in shop-phpfpm-1) echo cid-phpfpm ;; *) echo "cid-${!#}" ;; esac ;;
            *'.Mounts'*) [ "${!#}" = cid-phpfpm ] && cat "$STUB_MOUNTS" ;;
            *) for name in "${@:4}"; do printf '{"Name":"/%s","Mounts":[{"Source":"%s"}]}\n' "$name" "$SHOP"; done ;;
        esac ;;
    exec) shift 3; container "$@" ;;
    *) exit 1 ;;
esac
STUB
# The browser probe would start npx.
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/path/npx"
chmod +x "$WORK/path/"*

# The project, as bin/setup leaves it with the default mounts: no src/bin/magento and no src/vendor on the host.
printf '#!/usr/bin/env bash\ndocker compose -f compose.yaml -f compose.dev.yaml "$@"\n' > "$SHOP/bin/docker-compose"
printf '#!/usr/bin/env bash\nbin/docker-compose exec -T phpfpm "$@"\n' > "$SHOP/bin/clinotty"
touch "$SHOP/bin/copytocontainer" "$SHOP/bin/copyfromcontainer" "$SHOP/bin/start"
chmod +x "$SHOP/bin/"*
cat > "$SHOP/compose.yaml" <<'YAML'
services:
  app:
    image: markoshust/magento-nginx:1.30-0
  phpfpm:
    image: markoshust/magento-php:8.4-fpm-4
  phpfpm-xdebug:
    image: markoshust/magento-php:8.4-fpm-xdebug-4
  db:
    image: mariadb:11.8
YAML
echo 'services: {}' > "$SHOP/compose.dev.yaml"
echo '{"require":{"magento/product-community-edition":"2.4.8"}}' > "$SHOP/src/composer.json"
echo '{"packages":[]}' > "$SHOP/src/composer.lock"
partial() { # folders and files, a file under another name, a folder outside the root, and the volume that holds the rest
    printf 'bind|%s|/var/www/html/%s\n' "$SHOP/src/var" var "$SHOP/src/app/code" app/code "$SHOP/src/composer.json" composer.json \
        "$SHOP/src/composer.lock" composer.lock "$SHOP/src/nginx.conf.sample" nginx.conf "$SHOP/patches" patches > "$STUB_MOUNTS"
    printf 'bind|%s|/var/www/.composer\nvolume|/var/lib/docker/volumes/shop_appdata/_data|/var/www/html\n' \
        "$HOME/.composer" >> "$STUB_MOUNTS"
}
partial

RESOLVER="$ROOT/skills/context/scripts/resolve-context.sh"
resolve() { # resolve [--cached] — the document goes to $WORK/doc.json, the messages to $WORK/err. Its stdin is a pipe
    local flag=--no-cache; [ "${1:-}" = --cached ] && flag=""
    : > "$LOG"
    # shellcheck disable=SC2086  # an empty flag is no argument
    (cd "$SHOP" && echo unread | PATH="$WORK/path:$PATH" bash "$RESOLVER" $flag 2>"$WORK/err") > "$WORK/doc.json"
}
get() { # get <python expression over d> -> its value as JSON
    python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); print(json.dumps(eval(sys.argv[2])))' "$WORK/doc.json" "$1"
}
is() { local got; got="$(get "$2")"; [ "$got" = "$3" ] || fail "$1: $2 is $got, expected $3"; }
P='d["stack_profile"]'

# --- recognised, and the profile holds what a consumer needs
UP=1 resolve
is "detection" 'd["stack"]' '"docker-magento"'
is "profile" "$P" '{"php_service": "phpfpm", "xdebug_service": "phpfpm-xdebug", "db_service": "db", "host_root": "src", "container_root": "/var/www/html", "synced_paths": ["app/code", "composer.json", "composer.lock", "var"], "sync_to": "bin/copytocontainer", "sync_from": "bin/copyfromcontainer", "start": "bin/start", "xdebug_runner": "bin/docker-compose exec -T phpfpm-xdebug"}'
is "source" 'd["resolution_source"]["stack"]' '"bin/clinotty + compose.yaml with markoshust/magento-* images; service phpfpm is running"'
is "runner" '[d["runner"], d["runner_kind"]]' '["bin/clinotty", "docker-compose"]'
is "runner source" 'd["resolution_source"]["runner"]' '"docker compose ps probe (docker-magento stack, service: phpfpm)"'
is "root without src/app/code" '[d["magento_root"], d["module_dir"]]' '["src", "src/app/code"]'
is "CLI only in the container" 'd["magento_cli"]' '"bin/clinotty bin/magento"'
is "CLI source" 'd["resolution_source"]["magento_cli"]' '"{runner} + bin/magento exists in the runner, not on the host"'
is "composer" 'd["composer"]' '"bin/clinotty composer"'
is "PHP of the container" 'd["php_version"]' '"8.4.1"'
is "tool only in the container" '[d["tools"]["phpcs"], d["tools"]["phpstan"]]' '["vendor/bin/phpcs", null]'
is "no magerun2" 'd["tools"]["magerun2"]' null
grep -q '^test -f bin/magento$' "$LOG" && grep -q '^test -x vendor/bin/phpcs$' "$LOG" || fail "the container was not asked"
grep -q 'STDIN IS A PIPE' "$LOG" && fail "a command in the container can read the stdin of the resolver: $(grep -m1 STDIN "$LOG")"
NO_CLI=1 UP=1 resolve; is "no CLI anywhere" 'd["magento_cli"]' null

# --- magerun2 where the helper of the stack puts it, and magerun.sh runs it there
MAGERUN=1 UP=1 resolve
is "magerun2 in bin/" '[d["tools"]["magerun2"], d["resolution_source"]["tools.magerun2"]]' '["bin/n98-magerun2.phar", "runner: bin"]'
: > "$LOG"
OUT="$(cd "$SHOP" && UP=1 PATH="$WORK/path:$PATH" bash "$ROOT/skills/context/scripts/magerun.sh" --json sys:check 2>"$WORK/err")" \
    || fail "magerun.sh fails: $(cat "$WORK/err")"
[ "$OUT" = '[{"Group": "php", "Message": "fine", "Result": "ok"}]' ] || fail "magerun.sh prints: $OUT"
grep -qx 'bin/n98-magerun2.phar sys:check --no-interaction --no-ansi --skip-config --skip-root-check --format=json' "$LOG" \
    || fail "magerun2 was not started in the container: $(cat "$LOG")"

# --- the mounts are read, not assumed
printf 'bind|%s|/var/www/html\nbind|%s|/var/www/html/var\n' "$SHOP/src" "$SHOP/src/var" > "$STUB_MOUNTS"
UP=1 resolve; is "whole root" "${P}[\"synced_paths\"]" '["."]'
printf 'volume|x|/var/www/html\n' > "$STUB_MOUNTS"; UP=1 resolve; is "nothing shared" "${P}[\"synced_paths\"]" '[]'
: > "$STUB_MOUNTS"; UP=1 resolve; is "mounts not readable" "${P}[\"synced_paths\"]" null
partial

# --- the command of the stack, the plain one, and a user only when CLAUDE.md names one
chmod -x "$SHOP/bin/clinotty" "$SHOP/bin/docker-compose"; UP=1 resolve
is "clinotty not executable" '[d["stack"], d["runner"], d["magento_cli"]]' '["docker-magento", "docker compose exec -T phpfpm", "docker compose exec -T phpfpm bin/magento"]'
is "xdebug without the wrapper" "${P}[\"xdebug_runner\"]" '"docker compose exec -T phpfpm-xdebug"'
chmod +x "$SHOP/bin/clinotty" "$SHOP/bin/docker-compose"
printf 'Docker user: app\n' > "$SHOP/CLAUDE.md"; UP=1 resolve
is "Docker user" '[d["runner"], d["runner_kind"], d["php_version"]]' '["docker compose exec -T -u app phpfpm", "docker-compose", "8.4.1"]'
rm "$SHOP/CLAUDE.md"

# --- down: no runner at all, never the PHP of the host and never a container that only has a fitting name
NAMES=shop-php resolve
is "stopped" '[d["stack"], d["runner"], d["runner_kind"], d["magento_cli"], d["php_version"]]' '["docker-magento", null, null, null, null]'
is "stopped: profile" "[${P}[\"synced_paths\"], ${P}[\"start\"]]" '[null, "bin/start"]'
is "stopped: why" 'd["resolution_source"]["runner"]' '"docker-magento stack: service phpfpm is not running. Start it with bin/start"'
grep -q '^WARN: resolve-context: docker-magento stack: .*bin/start' "$WORK/err" || fail "no warning for a stopped stack"
[ ! -s "$LOG" ] || fail "a stopped stack still ran: $(cat "$LOG")"
mkdir "$WORK/nodocker"; for c in bash php python3 dirname basename cat sed grep awk cut tr head find sort date mkdir mv xargs sha256sum; do
    ln -s "$(command -v "$c")" "$WORK/nodocker/$c"; done
(cd "$SHOP" && PATH="$WORK/nodocker" bash "$RESOLVER" --no-cache 2>/dev/null) > "$WORK/doc.json"
is "no docker" '[d["stack"], d["runner_kind"], d["resolution_source"]["runner"]]' '["docker-magento", null, "docker-magento stack: docker is not on the PATH. Start it with bin/start"]'

# --- what the user says still wins
printf 'Runner: php\n' > "$SHOP/CLAUDE.md"; UP=1 resolve
is "Runner: php" '[d["stack"], d["runner"], d["runner_kind"], d["magento_root"]]' '["docker-magento", "", "bare", "src"]'
is "Runner: php keeps the profile" "${P}[\"synced_paths\"]" '["app/code", "composer.json", "composer.lock", "var"]'
resolve; is "Runner: php, stack down" '[d["runner_kind"], d["resolution_source"]["runner"]]' '["bare", "CLAUDE.md hint"]'
rm "$SHOP/CLAUDE.md"
export M2_PHP_CONTAINER=mine
NAMES="mine shop-phpfpm-1" UP=1 resolve
is "a named container" '[d["stack"], d["runner"], d["runner_kind"]]' '["docker-magento", "docker exec -i mine", "docker-exec"]'
NAMES=mine resolve; is "a named container, stack down" 'd["runner"]' '"docker exec -i mine"'
M2_PHP_CONTAINER=shop-phpfpm-1
NAMES="mine shop-phpfpm-1" UP=1 resolve
is "the container of the service itself" '[d["runner"], d["resolution_source"]["runner"]]' \
    '["bin/clinotty", "docker compose ps probe (docker-magento stack, service: phpfpm, M2_PHP_CONTAINER env: shop-phpfpm-1)"]'
unset M2_PHP_CONTAINER
mkdir "$SHOP/www"; M2_MAGENTO_ROOT=www UP=1 resolve
is "M2_MAGENTO_ROOT" "[d[\"magento_root\"], ${P}[\"host_root\"]]" '["www", "www"]'
rmdir "$SHOP/www"

# --- the cache follows the Compose files, which decide the mounts
UP=1 resolve --cached; KEY="$(get 'd["cacheKey"]')"
printf 'bind|%s|/var/www/html\n' "$SHOP/src" > "$STUB_MOUNTS"
UP=1 resolve --cached; is "cache hit" "${P}[\"synced_paths\"]" '["app/code", "composer.json", "composer.lock", "var"]'
# A stack that is down, or that was started again, is another one although no file changed: the container says so.
resolve --cached; is "cached while up, then down" '[d["runner_kind"], d["stack_profile"]["synced_paths"]]' '[null, null]'
UP=1 resolve --cached; is "cached while down, then up" 'd["runner"]' '"bin/clinotty"'
is "started again with other mounts" "${P}[\"synced_paths\"]" '["."]'
partial; UP=1 resolve; UP=1 resolve --cached
printf 'bind|%s|/var/www/html\n' "$SHOP/src" > "$STUB_MOUNTS"
echo '# linux mounts' >> "$SHOP/compose.dev.yaml"
UP=1 resolve --cached; is "compose.dev.yaml changed" "${P}[\"synced_paths\"]" '["."]'
[ "$(get 'd["cacheKey"]')" != "$KEY" ] || fail "the cache key ignores compose.dev.yaml"
case "$KEY" in *';stack:docker-magento,'*',cid-phpfpm;doc:6"') ;; *) fail "cache key: $KEY" ;; esac
partial

# --- an older install: docker-compose.yml, no separate Xdebug service
sed -e '/xdebug/d' "$SHOP/compose.yaml" > "$SHOP/docker-compose.yml"; mv "$SHOP/compose.yaml" "$WORK/compose.yaml"
UP=1 resolve
is "docker-compose.yml" '[d["stack"], d["runner"]]' '["docker-magento", "bin/clinotty"]'
is "no Xdebug service" "[${P}[\"xdebug_service\"], ${P}[\"xdebug_runner\"], ${P}[\"db_service\"]]" '[null, null, "db"]'
rm "$SHOP/docker-compose.yml"

# --- not this stack: it resolves as every Compose project does
GENERIC='[d["stack"], d["stack_profile"], d["runner"], d["magento_root"]]'
sed 's#markoshust/magento-#acme/#' "$WORK/compose.yaml" > "$SHOP/compose.yaml"; UP=1 resolve
is "other images" "$GENERIC" '[null, null, "docker compose exec -T -u magento phpfpm", "."]'
is "other images: why" 'd["resolution_source"]["stack"]' '"not docker-magento: bin/clinotty exists, but compose.yaml names no markoshust/magento-* image"'
resolve; is "other images, down: the host" '[d["stack"], d["runner_kind"]]' '[null, "bare"]'
sed 's/^\( *\)image: /\1#image: /' "$WORK/compose.yaml" > "$SHOP/compose.yaml"; UP=1 resolve
is "images in comments" 'd["stack"]' null
cp "$WORK/compose.yaml" "$SHOP/compose.yaml"; mv "$SHOP/bin/clinotty" "$WORK/clinotty"; UP=1 resolve
is "no bin/clinotty" "$GENERIC" '[null, null, "docker compose exec -T -u magento phpfpm", "."]'
case "$(get 'd["cacheKey"]')" in *';stack:none;doc:6"') ;; *) fail "cache key without a stack: $(get 'd["cacheKey"]')" ;; esac
mv "$WORK/clinotty" "$SHOP/bin/clinotty"

# --- the summary and the doctor page say it in words
summary() { OUT="$(cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$ROOT/skills/context/scripts/context-summary.sh" --no-cache 2>/dev/null)"; }
doctor() { OUT="$(cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$ROOT/skills/context/scripts/doctor.sh" 2>/dev/null)"; }
has() { case "$OUT" in *"$1"*) ;; *) fail "$2 lacks '$1':
$OUT" ;; esac; }
hasnt() { case "$OUT" in *"$1"*) fail "$2 has '$1'" ;; esac; }
UP=1 summary
has 'stack="docker-magento" stack_profile.php_service="phpfpm"' summary
has 'stack_profile.synced_paths=["app/code", "composer.json", "composer.lock", "var"] stack_profile.sync_to="bin/copytocontainer"' summary
has 'stack: only synced_paths are shared with the container' summary
summary; has 'runner is null: docker-magento stack: service phpfpm is not running. Start it with bin/start' "summary, down"
UP=1 doctor
has 'runner: bin/clinotty (docker-compose)' doctor
has 'stack: docker-magento. src is /var/www/html in the service phpfpm' doctor
has 'shared with the container: app/code, composer.json, composer.lock, var. Every other file of src counts as the container has it' doctor
has 'bin/copytocontainer <path> and bin/copyfromcontainer <path>' doctor
has 'Magento CLI: bin/clinotty bin/magento' doctor
has 'in vendor/bin, only in the container: phpcs' doctor
hasnt 'the project has no vendor/' doctor
doctor
has 'PROBLEM no PHP: docker-magento stack: service phpfpm is not running' "doctor, down"
has '-> bin/start' "doctor, down"
hasnt 'compose.yaml is here' "doctor, down"
hasnt 'the project has no vendor/' "doctor, down"
has 'vendor/ of this stack is only in the container, which is not running' "doctor, down"
[ "$(grep -c 'service phpfpm is not running' <<< "$OUT")" = 1 ] || fail "doctor says twice that the stack is down"
printf 'bind|%s|/var/www/html\n' "$SHOP/src" > "$STUB_MOUNTS"
UP=1 doctor; has 'shared with the container: the whole Magento root' "doctor, whole root"
printf 'Docker user: magento\n' > "$SHOP/CLAUDE.md"; UP=1 doctor
has 'PROBLEM the user "magento" of "Docker user:" in CLAUDE.md does not exist in the service phpfpm' "doctor, wrong user"
printf 'Docker user: app\n' > "$SHOP/CLAUDE.md"; UP=1 doctor; hasnt 'does not exist in the service' "doctor, right user"

# app/code that you cannot write to, as a fresh install can leave it. Root can always write: nothing to see then.
hasnt 'is not writable for you' "doctor, writable app/code"
if [ "$(id -u)" != 0 ]; then
    mkdir -p "$SHOP/src/app/code"; chmod a-w "$SHOP/src/app/code"
    UP=1 doctor
    has 'PROBLEM src/app/code is not writable for you, so no skill can create or change a module' "doctor, read-only app/code"
    has '-> make src/app/code writable for your user' "doctor, read-only app/code without bin/fixowns"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$SHOP/bin/fixowns"; chmod +x "$SHOP/bin/fixowns"
    UP=1 doctor; has '-> run bin/fixowns app/code' "doctor, read-only app/code with bin/fixowns"
    chmod u+w "$SHOP/src/app/code"
fi

[ "$FAIL" -eq 0 ] && echo "PASS: docker-magento is recognised and gets its own runner, root, CLI and mounts"
exit "$FAIL"
