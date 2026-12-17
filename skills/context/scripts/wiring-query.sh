#!/usr/bin/env bash
# wiring-query.sh — what touches this class, event, table, route, layout handle, topic or module.
#
# Usage: wiring-query.sh --class='Vendor\Module\Model\Thing' | --event=<name> | --table=<name>
#          | --route=</V1/path or frontName> | --handle=<layout handle> | --topic=<topic, queue or consumer>
#          | --module=Vendor_Module
#        [--root=<magento-root>] [--limit=<lines per section, default 12, 0 = all>] [--all]
#
#   --all   also files that Magento does not read, such as test fixtures
#
# Output: a few lines per section, each with area, module and file:line, in load order, and the result where
#   several declarations add up. Covers di, events, webapi, crontab, db_schema, module, routes, queue and
#   layout XML in app/ and vendor/. An INCOMPLETE line names files that could not be read.
#
# The index in .claude/.cache/wiring.json is compared with the files on every call and updated when needed,
# so the answer is never from an old state. It is the only file written.
#
# Inputs (env vars, optional): CONTEXT_FILE, for the Magento root.
# Exits: 0 ok, also when nothing matches; 1 answered, but INCOMPLETE; 2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

KIND="" VALUE="" ROOT="" LIMIT=12 ALL=0
for arg in "$@"; do
    case "$arg" in
        --class=*|--event=*|--table=*|--route=*|--handle=*|--topic=*|--module=*)
            [ -z "$KIND" ] || m2_usage_error "one question per call"
            KIND="${arg%%=*}"; KIND="${KIND#--}"; VALUE="${arg#*=}" ;;
        --root=*)  ROOT="${arg#*=}" ;;
        --limit=*) LIMIT="${arg#*=}" ;;
        --all)     ALL=1 ;;
        *)         m2_usage_error "unknown argument '$arg', see --help" ;;
    esac
done
m2_require VALUE "one of --class= --event= --table= --route= --handle= --topic= --module="
case "$LIMIT" in ''|*[!0-9]*) m2_usage_error "--limit takes a number" ;; esac
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

python3 -I -B "${SCRIPT_DIR}/lib/wiring_query.py" "$KIND" "$VALUE" "$ROOT" "$LIMIT" "$ALL"
