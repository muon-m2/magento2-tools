#!/usr/bin/env bash
# skill-version.sh — print skill versions from their SKILL.md frontmatter, the only place a
# version is written. Use it to fill {skill_versions} in a report template.
#
# Usage:
#   skill-version.sh <skill>…            one "- skill@version" line per skill, in the given order, then
#                                        the plugin's, and "- run <run id>" when M2_RUN_ID is set
#   skill-version.sh --bare <skill>      the version alone
#   skill-version.sh --json <skill>…     a JSON array, the shape of skillVersions[]
#   skill-version.sh --plugin            the plugin version
#
# Exits: 0 ok; 1 a named skill has no version; 2 usage error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

MODE=list
case "${1:-}" in
    --plugin) m2_plugin_version; exit $? ;;
    --bare)   MODE=bare; shift ;;
    --json)   MODE=json; shift ;;
    --*)      m2_usage_error "unknown option: $1" ;;
esac
[ "$#" -gt 0 ] || m2_usage_error "name at least one skill"
[ "$MODE" != bare ] || [ "$#" -eq 1 ] || m2_usage_error "--bare takes exactly one skill"

# Resolve everything before printing, so a failure never leaves a partial list on stdout.
OUT=""
for skill in "$@"; do
    version="$(m2_skill_version "$skill")" || exit 1
    case "$MODE" in
        bare) OUT="$version" ;;
        json) OUT="${OUT:+${OUT},}\"${skill}@${version}\"" ;;
        list) OUT="${OUT:+${OUT}
}- ${skill}@${version}" ;;
    esac
done
[ "$MODE" != json ] || OUT="[${OUT}]"
if [ "$MODE" = list ]; then
    version="$(m2_plugin_version)" || exit 1
    OUT="${OUT}
- magento2-tools@${version}"
    [ -z "${M2_RUN_ID:-}" ] || OUT="${OUT}
- run ${M2_RUN_ID}"
fi
printf '%s\n' "$OUT"
