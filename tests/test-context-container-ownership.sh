#!/usr/bin/env bash
# A container that only looks like a PHP container by name must not become the runner: it may belong
# to another project, and deploy would then run setup:upgrade there. The resolver accepts a name match
# only when the container mounts this project or its Compose project lives in the same place. A
# container that the user names is used as it is. Docker is a stub.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

REPO="$PWD"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/shop/src" "$WORK/shop-old"
cat > "$WORK/bin/docker" <<'STUB'
#!/usr/bin/env bash
case "$1" in
    compose)
        [ -n "${STUB_SERVICE:-}" ] || exit 1
        case "$*" in *--services*) echo php ;; *"ps -q php"*) echo "id-$STUB_SERVICE" ;; *) exit 1 ;; esac ;;
    ps) cut -d'|' -f1 "$STUB_CONTAINERS" ;;
    inspect)
        case "$*" in *'{{.Id}}'*) echo "id-${!#}"; exit ;; esac
        for name in "$@"; do
            row="$(grep "^${name}|" "$STUB_CONTAINERS")" || continue
            IFS='|' read -r _ mount dir <<< "$row"
            printf '{"Name":"/%s","Mounts":[{"Source":"%s"}],"Config":{"Labels":{"com.docker.compose.project.working_dir":"%s"}}}\n' \
                "$name" "$mount" "$dir"
        done ;;
    *) exit 1 ;;
esac
STUB
chmod +x "$WORK/bin/docker"

FAIL=0
check() { # check <label> <want container, or none> <M2_PHP_CONTAINER> <name|mount|compose dir>…
    local label="$1" want="$2" named="$3" got; shift 3
    printf '%s\n' "$@" > "$WORK/containers"
    got="$(cd "$WORK/shop" && STUB_CONTAINERS="$WORK/containers" M2_PHP_CONTAINER="$named" PATH="$WORK/bin:$PATH" \
        bash "$REPO/skills/context/scripts/resolve-context.sh" --no-cache 2>"$WORK/err" | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
print(d["runner"].split()[-1] if d["runner_kind"] == "docker-exec" else "none")')"
    [ "$got" = "$want" ] || { echo "FAIL: $label: container '$got', expected '$want'"; FAIL=1; }
}

check "another project" none "" "other-php|/srv/other|/srv/other"
grep -q 'WARN.*other-php.*M2_PHP_CONTAINER' "$WORK/err" || { echo "FAIL: no warning about the ignored container"; FAIL=1; }
check "no evidence at all" none "" "other-php||"
check "a sibling with the same prefix" none "" "other-php|$WORK/shop-old|$WORK/shop-old"
check "mounts the project" shop-php "" "shop-php|$WORK/shop|"
check "mounts src/ inside the project" shop-php "" "shop-php|$WORK/shop/src|"
check "Docker Desktop mount path" shop-php "" "shop-php|/host_mnt$WORK/shop|"
check "Compose project in the project" shop-php "" "shop-php||$WORK/shop"
check "the right one is second" shop-php "" "other-php|/srv/other|/srv/other" "shop-php|$WORK/shop|"
check "named by the user" other-php other-php "other-php|/srv/other|/srv/other"

# --- A named container wins over the CLAUDE.md hint and over Compose, but only while it runs.
runner() { # runner <label> <want "kind|runner|source"> <M2_PHP_CONTAINER> <container of the Compose service, or empty>
    local got
    got="$(cd "$WORK/shop" && STUB_CONTAINERS="$WORK/containers" STUB_SERVICE="$4" M2_PHP_CONTAINER="$3" PATH="$WORK/bin:$PATH" \
        bash "$REPO/skills/context/scripts/resolve-context.sh" --no-cache 2>/dev/null | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
print(d["runner_kind"], d["runner"], d["resolution_source"]["runner"], sep="|")')"
    [ "$got" = "$2" ] || { echo "FAIL: $1: got $got, expected $2"; FAIL=1; }
}
printf '%s\n' "mine||" "shop-php-1||" > "$WORK/containers"
MINE="docker-exec|docker exec -i mine|docker ps probe (mine) via"
COMPOSE="docker-compose|docker compose exec -T -u magento php|docker compose ps probe (service: php"
runner "the variable over Compose" "$MINE M2_PHP_CONTAINER env" mine shop-php-1
runner "the container of the service keeps the user" "$COMPOSE, M2_PHP_CONTAINER env: shop-php-1)" shop-php-1 shop-php-1
runner "a stopped one leaves Compose" "$COMPOSE)" gone shop-php-1
runner "nothing named" "$COMPOSE)" "" shop-php-1
printf 'Runner: docker exec -i hinted\n' > "$WORK/shop/CLAUDE.md"
HINT="custom|docker exec -i hinted|CLAUDE.md hint"
runner "the variable over the hint" "$MINE M2_PHP_CONTAINER env" mine ""
runner "a stopped one leaves the hint" "$HINT" gone shop-php-1
mkdir -p "$WORK/shop/.claude"; echo '{"php_container": "mine"}' > "$WORK/shop/.claude/m2.json"
runner "m2.json over hint and Compose" "$MINE .claude/m2.json" "" shop-php-1
runner "the variable over m2.json" "docker-exec|docker exec -i shop-php-1|docker ps probe (shop-php-1) via M2_PHP_CONTAINER env" shop-php-1 ""
echo '{"php_container": null}' > "$WORK/shop/.claude/m2.json"
runner "an empty setting" "$HINT" "" shop-php-1
rm -r "$WORK/shop/.claude" "$WORK/shop/CLAUDE.md"

[ "$FAIL" -eq 0 ] && echo "PASS: only a container of this project becomes the runner"
exit "$FAIL"
