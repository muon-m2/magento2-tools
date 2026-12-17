#!/usr/bin/env bash
# snapshot.sh — pre-deploy snapshot of generated/, var/, optionally vendor/ and the DB.
#
# Usage:
#   snapshot.sh <output-dir> [--include-vendor] [--include-db]
#
# Produces:
#   <output-dir>/snapshot-{YYYY-MM-DD-HHMMSS}.tar.gz      (filesystem)
#   <output-dir>/db-{YYYY-MM-DD-HHMMSS}.sql.gz            (only with --include-db)
#
# Inputs (env vars):
#   OUTPUT_BASENAME   Optional. Names the files after the deploy report instead:
#                     {OUTPUT_BASENAME}-snapshot.tar.gz and {OUTPUT_BASENAME}-db.sql.gz.
#
# Filesystem excludes:
#   var/cache/*  var/page_cache/*  var/log/*  var/session/*  var/tmp/*  (kept small)
#   Only in the store's own var/. With --include-vendor, vendor/ is archived completely.
#
# IMPORTANT — what this snapshot can and cannot roll back:
#   The filesystem snapshot covers generated/ and var/ ONLY. It does NOT capture the
#   database. A "git revert + re-run setup:upgrade" rollback is therefore LOSSY:
#     * applied data patches are recorded in the `patch_list` table and will NOT be
#       re-applied or undone by setup:upgrade;
#     * declarative-schema column/table drops are destructive and cannot be recovered
#       from code.
#   To be able to roll the database back, take a DB dump too (--include-db) and restore it
#   with the recipe printed below before re-running setup:upgrade.
#
# Exits: 0 ok, the archive path is on stdout; 1 the snapshot or the DB dump failed, or there is
#   nothing to snapshot; 2 usage error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

OUTPUT_DIR="${1:-}"
[ -n "$OUTPUT_DIR" ] \
    || m2_usage_error "usage: snapshot.sh <output-dir> [--include-vendor] [--include-db]"
shift

INCLUDE_VENDOR=0
INCLUDE_DB=0
for arg in "$@"; do
    case "$arg" in
        --include-vendor) INCLUDE_VENDOR=1 ;;
        --include-db)     INCLUDE_DB=1 ;;
        *) m2_usage_error "unknown argument '$arg'" ;;
    esac
done

mkdir -p "$OUTPUT_DIR"
TS="$(date -u +%Y-%m-%d-%H%M%S)"
if [ -n "${OUTPUT_BASENAME:-}" ]; then
    OUT="${OUTPUT_DIR}/${OUTPUT_BASENAME}-snapshot.tar.gz"
    DB_OUT="${OUTPUT_DIR}/${OUTPUT_BASENAME}-db.sql.gz"
else
    OUT="${OUTPUT_DIR}/snapshot-${TS}.tar.gz"
    DB_OUT="${OUTPUT_DIR}/db-${TS}.sql.gz"
fi

# Build the tar argv with ALL --exclude options first, then the paths. bsdtar (macOS) is
# order-sensitive — excludes that appear after their paths are ignored; GNU tar accepts
# either order, so leading excludes are the portable choice.
declare -a TAR_EXCLUDES=()
declare -a TAR_PATHS=()

for t in generated var/composer_home var/.maintenance.flag; do
    [ -e "$t" ] && TAR_PATHS+=("$t")
done

if [ -d var ]; then
    # An unanchored 'var/cache/*' also matches vendor/acme/pkg/var/cache/. GNU tar anchors by option,
    # bsdtar by a leading ^; a tar that knows neither archives more than needed, never less.
    anchor='^'
    if tar --version 2>/dev/null | grep 'GNU tar' >/dev/null; then
        anchor=''
        TAR_EXCLUDES+=(--anchored)
    fi
    for d in cache page_cache log session tmp; do
        TAR_EXCLUDES+=(--exclude="${anchor}var/${d}/*")
    done
    TAR_PATHS+=(var)
fi

if [ "$INCLUDE_VENDOR" = "1" ]; then
    [ -d vendor ] || m2_die "--include-vendor requested but there is no vendor/ in $PWD"
    TAR_PATHS+=(vendor)
fi

if [ "${#TAR_PATHS[@]}" = "0" ]; then
    m2_die "nothing to snapshot (no generated/, var/, vendor/ directories found)"
fi

# Loud failure: the old `2>/dev/null` swallowed tar errors, which under `set -e` could leave
# a truncated/absent archive while the script reported success.
if ! tar -czf "$OUT" ${TAR_EXCLUDES[@]+"${TAR_EXCLUDES[@]}"} "${TAR_PATHS[@]}"; then
    m2_die "tar failed writing $OUT"
fi

size="$(du -h "$OUT" | awk '{print $1}')"
m2_info "wrote $OUT ($size)"

# --- Optional database dump --------------------------------------------------
if [ "$INCLUDE_DB" = "1" ]; then
    ENV_PHP=""
    for p in app/etc/env.php src/app/etc/env.php; do
        [ -f "$p" ] && ENV_PHP="$p" && break
    done
    if [ -z "$ENV_PHP" ]; then
        m2_die "--include-db requested but app/etc/env.php not found"
    fi
    if ! command -v php >/dev/null 2>&1; then
        m2_die "--include-db needs php to read DB credentials from $ENV_PHP"
    fi

    # Read the default connection. Tab-separated so passwords with spaces survive.
    creds="$(php -r '
        $e = include $argv[1];
        $c = $e["db"]["connection"]["default"] ?? [];
        echo implode("\t", [
            $c["host"] ?? "localhost",
            $c["dbname"] ?? "",
            $c["username"] ?? "",
            $c["password"] ?? "",
        ]);
    ' "$ENV_PHP")"
    IFS=$'\t' read -r DB_HOST DB_NAME DB_USER DB_PASS <<< "$creds"

    DB_PORT=3306
    case "$DB_HOST" in
        *:*) DB_PORT="${DB_HOST##*:}"; DB_HOST="${DB_HOST%%:*}" ;;
    esac

    if [ -z "$DB_NAME" ]; then
        m2_die "could not read dbname from $ENV_PHP"
    fi
    if ! command -v mysqldump >/dev/null 2>&1; then
        m2_fail "mysqldump not on PATH. For a Docker DB, run mysqldump INSIDE the db" \
            "container, or take the DB backup manually before deploying:"
        m2_fail "docker compose exec db mysqldump -u<user> -p <db> | gzip > db.sql.gz"
        exit 1
    fi

    DUMP_ERR="$(mktemp "${TMPDIR:-/tmp}/snapshot-mysqldump.XXXXXX")"
    trap 'rm -f "$DUMP_ERR"' EXIT
    # --single-transaction: consistent InnoDB dump without locking.
    # --no-tablespaces: avoids the PROCESS privilege requirement on MySQL 8.
    if ! MYSQL_PWD="$DB_PASS" mysqldump --single-transaction --quick --no-tablespaces \
            -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" "$DB_NAME" 2>"$DUMP_ERR" \
            | gzip > "$DB_OUT"; then
        m2_fail "mysqldump failed: $(head -c 300 "$DUMP_ERR" | tr -d '\n')"
        m2_fail "(Docker note: the DB host '${DB_HOST}' is often only reachable from" \
            "inside the compose network — dump from the db container instead.)"
        rm -f "$DB_OUT"
        exit 1
    fi
    db_size="$(du -h "$DB_OUT" | awk '{print $1}')"
    m2_info "wrote DB dump $DB_OUT ($db_size)"
    m2_info "restore with:  gunzip < ${DB_OUT} | MYSQL_PWD=<pass> mysql -h ${DB_HOST} -P ${DB_PORT} -u ${DB_USER} ${DB_NAME}"
fi

echo "$OUT"
