#!/usr/bin/env bash
# test-routing-discriminators.sh — pin the routing disambiguation. Each skill's `description`
# frontmatter must name the sibling skill(s) it defers to, so a future reword can't silently drop a
# routing guard. Siblings are named without the `magento2-tools:` prefix. A name that is also a common
# word (fix, review, audit, release, security) is pinned with the words around it. Scoped to the
# description block (not the whole file).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

FAIL=0

# Print only the YAML `description:` block of a SKILL.md (the 'description:' line plus its
# indented continuation lines, up to the next top-level key or the closing '---').
desc() { # skill-name
    awk '
        NR==1 && $0=="---" { infm=1; next }
        infm && $0=="---" { exit }
        infm && /^description:/ { indesc=1; print; next }
        infm && indesc && /^[A-Za-z_-]+:/ { indesc=0 }
        infm && indesc { print }
    ' "skills/$1/SKILL.md"
}

check() { # skill ref...
    local skill="$1"; shift
    local d ref
    d="$(desc "$skill")"
    if [ -z "$d" ]; then
        echo "FAIL: $skill — could not extract description frontmatter"; FAIL=1; return
    fi
    d="$(printf '%s' "$d" | tr -s ' \n' ' ')"
    for ref in "$@"; do
        # whole words only: `fix` must not be found in `fixes`, nor `review` in `preview`
        python3 -I -c 'import re,sys; sys.exit(not re.search(r"(?<![\w-])" + re.escape(sys.argv[2]) + r"(?![\w-])", sys.argv[1]))' \
            "$d" "$ref" \
            || { echo "FAIL: $skill description must name '$ref'"; FAIL=1; }
    done
    CHECKED="$CHECKED $skill"
}
CHECKED=" context"   # a library skill: the other skills call it, no sibling competes with it

check a11y-audit "use frontend" "quality: review"
check admin-form "use admin-listing"
check admin-listing "use admin-form"
check audit perf-audit a11y-audit breeze-compat "runs review, security" "use feature"
check breeze-adapt breeze-compat extension-point
check breeze-compat breeze-adapt "quality: review"
check breeze-theme "themes: frontend"
check cli-command module-create
check data-migration eav-attribute
check debug "use fix" perf-audit
check deploy "use release"
check docs "use review"
check eav-attribute data-migration
check extension-point module-create "surfaces: feature"
check feature admin-form graphql eav-attribute cli-command
check fix "report: remediate" "looking: debug"
check frontend breeze-theme breeze-adapt "use widget"
check graphql webapi module-create
check i18n "use docs"
check indexer module-create perf-audit
check lint "use review"
check marketplace "scan: security" "publish: release"
check message-queue module-create cli-command
check module-create admin-form graphql eav-attribute "feature: feature"
check perf-audit "queries: debug"
check release "use deploy" "readiness: marketplace"
check remediate "bug: fix" "behaviour: feature" "only: triage" "findings: audit"
check review "audit: audit" "secrets: security" perf-audit
check security "review: review"
check system-config module-create admin-form
check test-generate "belongs to fix"
check triage "use remediate" "bug: fix" "findings: audit or review"
check upgrade "only: lint"
check webapi "use graphql" module-create
check widget module-create frontend breeze-adapt

for f in skills/*/SKILL.md; do
    s="$(basename "$(dirname "$f")")"
    case " $CHECKED " in *" $s "*) ;; *) echo "FAIL: $s has no routing boundary pinned here"; FAIL=1 ;; esac
done

[ "$FAIL" -eq 0 ] || { echo "RESULT: FAIL"; exit 1; }
echo "routing discriminators: all cross-references present"
exit 0
