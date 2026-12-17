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
# Run it from the project root: the Magento root, the runner and the stack profile come from the
# context. Without a context the current directory is taken as the Magento root, as before.
#
# Inputs (env vars):
#   OUTPUT_BASENAME   Optional. Names the files after the deploy report instead:
#                     {OUTPUT_BASENAME}-snapshot.tar.gz and {OUTPUT_BASENAME}-db.sql.gz.
#   MAGENTO_ROOT, RUNNER, RUNNER_KIND   default: from CONTEXT_FILE (.claude/.cache/context.json)
#
# Container stacks:
#   The database dump runs behind a container runner (PHP reads app/etc/env.php there and starts
#   mysqldump or mariadb-dump), and its output is written on the host. A path that the stack profile
#   says the host does not share is never read from the host, where it may be an old copy:
#   generated/ or var/ that is not shared stops the snapshot, and vendor/ that is not shared is
#   archived by the runner into {…}-snapshot-vendor.tar.gz.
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

m2_context_default MAGENTO_ROOT
m2_context_default RUNNER
m2_context_default RUNNER_KIND
STACK_PROFILE=""
m2_context_default STACK_PROFILE stack_profile
ROOT="${MAGENTO_ROOT:-.}"; ROOT="${ROOT%/}"; ROOT="${ROOT:-.}"
[ -d "$ROOT" ] || m2_die "the Magento root '${ROOT}' is not a directory in $PWD. Run from the project root"

RUNNER_ARGV=()
IN_CONTAINER=0
case "${RUNNER_KIND:-}" in
    docker-compose|docker-exec|custom)
        if [ -n "$RUNNER" ]; then
            IN_CONTAINER=1
            # shellcheck disable=SC2206  # RUNNER is a command prefix that word-splits into argv
            RUNNER_ARGV=($RUNNER)
        fi ;;
esac

# Build the tar argv with ALL --exclude options first, then the paths. bsdtar (macOS) is
# order-sensitive — excludes that appear after their paths are ignored; GNU tar accepts
# either order, so leading excludes are the portable choice.
declare -a TAR_EXCLUDES=()
declare -a TAR_PATHS=()

for t in generated var; do
    if [ -e "${ROOT}/${t}" ] && ! m2_stack_shared "$t"; then
        m2_die "${t}/ is not shared between the host and the PHP container (stack profile), so the copy on the host is not the one the store uses. No snapshot was written. Start the stack and run the context skill again, or archive it with the runner"
    fi
done

for t in generated var/composer_home var/.maintenance.flag; do
    [ -e "${ROOT}/${t}" ] && TAR_PATHS+=("$t")
done

if [ -d "${ROOT}/var" ]; then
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

VENDOR_VIA_RUNNER=0
if [ "$INCLUDE_VENDOR" = "1" ]; then
    if m2_stack_shared vendor; then
        [ -d "${ROOT}/vendor" ] || m2_die "--include-vendor requested but there is no vendor/ in $(cd "$ROOT" && pwd)"
        TAR_PATHS+=(vendor)
    elif [ "$IN_CONTAINER" = 1 ]; then
        VENDOR_VIA_RUNNER=1
    else
        m2_die "--include-vendor requested, but vendor/ is not shared with the host (stack profile) and there is no runner to read it in the container. No snapshot was written"
    fi
fi

if [ "${#TAR_PATHS[@]}" = "0" ]; then
    m2_die "nothing to snapshot (no generated/, var/, vendor/ directories found in $(cd "$ROOT" && pwd))"
fi

# Loud failure: the old `2>/dev/null` swallowed tar errors, which under `set -e` could leave
# a truncated/absent archive while the script reported success.
if ! tar -czf "$OUT" ${TAR_EXCLUDES[@]+"${TAR_EXCLUDES[@]}"} -C "$ROOT" "${TAR_PATHS[@]}"; then
    m2_die "tar failed writing $OUT"
fi

size="$(du -h "$OUT" | awk '{print $1}')"
m2_info "wrote $OUT ($size)"

if [ "$VENDOR_VIA_RUNNER" = 1 ]; then
    VENDOR_OUT="${OUT%.tar.gz}-vendor.tar.gz"
    # The archive leaves the container on stdout. stdin is closed: a docker runner would read it.
    if ! "${RUNNER_ARGV[@]}" tar -czf - vendor </dev/null > "$VENDOR_OUT"; then
        rm -f "$VENDOR_OUT"
        m2_die "the runner could not archive vendor/ (${RUNNER} tar -czf - vendor). The snapshot holds no vendor/"
    fi
    m2_info "wrote $VENDOR_OUT ($(du -h "$VENDOR_OUT" | awk '{print $1}')): vendor/ from the container, restore with: ${RUNNER} tar -xzf - < ${VENDOR_OUT}"
fi

# --- Optional database dump --------------------------------------------------
if [ "$INCLUDE_DB" = "1" ]; then
    # PHP reads the credentials and starts the dump tool itself, so the password is never an argument.
    # Behind a container runner both run in the container: that is where the DB host name resolves and
    # where the client is. The dump comes back on stdout.
    # shellcheck disable=SC2016  # PHP code, not shell
    DUMP_PHP='
        $e = @include $argv[1];
        $c = is_array($e) ? ($e["db"]["connection"]["default"] ?? []) : [];
        if (empty($c["dbname"])) { fwrite(STDERR, "could not read dbname from " . $argv[1] . "\n"); exit(3); }
        $host = (string) ($c["host"] ?? "localhost");
        $port = "3306";
        if (strpos($host, ":") !== false) { [$host, $port] = explode(":", $host, 2); }
        $user = (string) ($c["username"] ?? "");
        if ($argv[2] === "describe") { echo implode("\t", [$host, $port, $user, $c["dbname"]]); exit(0); }
        $bin = "";
        foreach (["mysqldump", "mariadb-dump"] as $b) {
            if (trim((string) shell_exec("command -v " . $b . " 2>/dev/null")) !== "") { $bin = $b; break; }
        }
        if ($bin === "") { fwrite(STDERR, "neither mysqldump nor mariadb-dump was found\n"); exit(127); }
        putenv("MYSQL_PWD=" . (string) ($c["password"] ?? ""));
        // --single-transaction: consistent InnoDB dump without locking.
        // --no-tablespaces: avoids the PROCESS privilege requirement on MySQL 8.
        passthru($bin . " --single-transaction --quick --no-tablespaces -h " . escapeshellarg($host)
            . " -P " . escapeshellarg($port) . " -u " . escapeshellarg($user) . " " . escapeshellarg($c["dbname"]), $rc);
        exit($rc);
    '
    [ -f "${ROOT}/app/etc/env.php" ] || m2_die "--include-db requested but ${ROOT}/app/etc/env.php not found"
    if [ "$IN_CONTAINER" = 1 ]; then
        ENV_PHP="app/etc/env.php"
        DUMP_ARGV=("${RUNNER_ARGV[@]}" php)
        WHERE="behind the runner (${RUNNER})"
        RESTORE_PREFIX="${RUNNER} env MYSQL_PWD=<pass> "
    elif [ -n "$STACK_PROFILE" ]; then
        # The stack is down. PHP of the host is not this project's environment and cannot reach its database.
        m2_die "--include-db: the stack does not run (runner_kind '${RUNNER_KIND:-null}'), so the database cannot be dumped. Start it, run the context skill again, then repeat"
    else
        ENV_PHP="${ROOT}/app/etc/env.php"
        command -v php >/dev/null 2>&1 || m2_die "--include-db needs php to read DB credentials from $ENV_PHP"
        DUMP_ARGV=(php)
        WHERE="on the host"
        RESTORE_PREFIX="MYSQL_PWD=<pass> "
    fi

    DUMP_ERR="$(mktemp "${TMPDIR:-/tmp}/snapshot-mysqldump.XXXXXX")"
    trap 'rm -f "$DUMP_ERR"' EXIT
    if ! described="$("${DUMP_ARGV[@]}" -r "$DUMP_PHP" "$ENV_PHP" describe </dev/null 2>"$DUMP_ERR")"; then
        m2_die "could not read the database connection ${WHERE}: $(head -c 300 "$DUMP_ERR" | tr -d '\n')"
    fi
    IFS=$'\t' read -r DB_HOST DB_PORT DB_USER DB_NAME <<< "$described"

    set +e
    "${DUMP_ARGV[@]}" -r "$DUMP_PHP" "$ENV_PHP" dump </dev/null 2>"$DUMP_ERR" | gzip > "$DB_OUT"
    dump_rc="${PIPESTATUS[0]}"
    set -e
    if [ "$dump_rc" -ne 0 ]; then
        rm -f "$DB_OUT"
        m2_fail "the database dump failed ${WHERE} (exit ${dump_rc}): $(head -c 300 "$DUMP_ERR" | tr -d '\n')"
        if [ "$dump_rc" -eq 127 ]; then
            m2_fail "Install the MySQL or MariaDB client where PHP runs, or take the DB backup by hand before deploying."
        elif [ "$IN_CONTAINER" = 0 ]; then
            m2_fail "(Docker note: the DB host '${DB_HOST}' is often only reachable from inside the compose" \
                "network. Run the context skill so that the dump goes through the runner.)"
        fi
        exit 1
    fi
    db_size="$(du -h "$DB_OUT" | awk '{print $1}')"
    m2_info "wrote DB dump $DB_OUT ($db_size), taken ${WHERE}"
    m2_info "restore with:  gunzip < ${DB_OUT} | ${RESTORE_PREFIX}mysql -h ${DB_HOST} -P ${DB_PORT} -u ${DB_USER} ${DB_NAME}"
fi

echo "$OUT"
