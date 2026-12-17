#!/usr/bin/env bash
# run-manifest.sh — create and append to a run manifest: the JSON record of what one skill run did.
# Field reference and the steps for a skill: context/references/run-manifest.md.
#
# Usage:
#   run-manifest.sh start <skill> [--with=<skill,…>] [--target=<text>] [--mode=inline|agents] [--parent=<run id>]
#                                                     creates the manifest, prints the run id
#   run-manifest.sh phase <run id> <phase id> <started|completed|skipped|failed> [--name=<text>] [--reason=<text>]
#                                                     [--next=<text>]
#   run-manifest.sh state <run id> [--done=<task id,…>] [--next=<text>]
#                                                     records finished tasks or batches, and the next step
#   run-manifest.sh approval <run id> <gate> <approved|rejected|auto> [--file=<path>]… [--next=<text>]
#                                                     --file names what was approved: its hash is recorded
#   run-manifest.sh subagent <run id> <type> [--model=<model>] [--purpose=<text>]
#   run-manifest.sh artifact <run id> <path> [--kind=<kind>]      records the file's hash; repeat it after a change
#   run-manifest.sh skip <run id> <check> --reason=<text>
#   run-manifest.sh finish <run id> <completed|partial|failed|aborted> [--reason=<text>]
#   run-manifest.sh show <run id>                     prints the manifest
#   run-manifest.sh open [<skill>] [--target=<text>]  lists unfinished runs, newest first. Prints nothing when
#                                                     there is none. --target takes a comma-separated list and
#                                                     matches a run that shares one entry. Names each
#                                                     approval that continuing would confirm
#   run-manifest.sh resume <run id>                   prints where an unfinished run stopped, which of its files
#                                                     changed and which gates must be asked again; records the resume
#
# Inputs (env vars):
#   DOCS_ROOT   default: .docs. Manifests are written to {DOCS_ROOT}/runs/{run id}.json.
#
# Run it from the project root: paths are relative to it, and its git state is recorded.
# Every write is locked and atomic, so parallel subagents can append to one manifest.
# A skipped or failed phase needs --reason. A finished manifest rejects further writes.
#
# Exits: 0 ok; 1 the manifest is missing, unreadable, not writable or already finished; 2 usage error;
#        3 resume only: something changed since the run stopped, or could not be compared.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"
[ "$#" -gt 0 ] || m2_usage_error "name a command, see --help"

PLUGIN_VERSION=""
VERSIONS="[]"
case "$1" in start|resume) PLUGIN_VERSION="$(m2_plugin_version)" || exit 1 ;; esac
if [ "$1" = start ]; then
    WITH=""
    for arg in "$@"; do case "$arg" in --with=*) WITH="${arg#--with=}" ;; esac; done
    case "${2:-}" in ''|--*) m2_usage_error "start needs a skill name" ;; esac
    IFS=',' read -r -a SKILLS <<<"$2${WITH:+,${WITH}}"
    VERSIONS="$(bash "${SCRIPT_DIR}/skill-version.sh" --json "${SKILLS[@]}")" || exit 1
fi

M2_PLUGIN_VERSION="$PLUGIN_VERSION" M2_SKILL_VERSIONS="$VERSIONS" DOCS_ROOT="${DOCS_ROOT:-.docs}" \
exec python3 -I "${SCRIPT_DIR}/lib/run_manifest.py" "$@"
