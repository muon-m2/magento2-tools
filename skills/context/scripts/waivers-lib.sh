#!/usr/bin/env bash
# waivers-lib.sh — triage suppression state, keyed on finding fingerprints.
#
# A waiver records a decision ALREADY taken about a finding: it is a false positive,
# an accepted risk, or won't be fixed. A waived finding is still reported (in the
# `waived` bucket, with its reason and author) — it is never silently dropped and it
# is never counted as closed.
#
# Sourced, not executed. waivers_load fills lists that share one index, 0 to WAIVER_COUNT - 1, in the order of
# the file, one entry per fingerprint:
#   WAIVER_FP[i] WAIVER_VERDICT[i] WAIVER_REASON[i] WAIVER_AUTHOR[i] WAIVER_EXPIRES[i]
# Loop with `for ((i = 0; i < WAIVER_COUNT; i++))`. waivers_index finds the entry of a fingerprint.
# Works in bash 3.2, the bash of macOS: no associative arrays, and no "${list[@]}" of an empty list.

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

# Consumers (triage's build-plan.sh, the closure diff) read these by name after
# sourcing this library, so shellcheck cannot see the use from here.
# shellcheck disable=SC2034
WAIVER_COUNT=0 WAIVER_INDEX="" WAIVER_FP=() WAIVER_VERDICT=() WAIVER_REASON=() WAIVER_AUTHOR=() WAIVER_EXPIRES=()

# waivers_index <fingerprint> — set WAIVER_INDEX to its entry; returns 1, with WAIVER_INDEX empty, when there is none.
waivers_index() {
    local i
    WAIVER_INDEX=""
    for ((i = 0; i < WAIVER_COUNT; i++)); do
        if [ "${WAIVER_FP[$i]}" = "$1" ]; then WAIVER_INDEX="$i"; return 0; fi
    done
    return 1
}

# waivers_default_file <docs-root> — the file to use when the caller named none:
# {docs-root}/findings/waivers.yml, or the project's .claude/m2/waivers.yml when only that exists.
waivers_default_file() {
    local path="$1/findings/waivers.yml" fallback=".claude/m2/waivers.yml"
    if [ ! -f "$path" ] && [ -f "$fallback" ]; then
        m2_info "waivers: no '$path', using '$fallback'"
        path="$fallback"
    fi
    printf '%s\n' "$path"
}

# waivers_load <path> — no file is a normal state, not an error.
waivers_load() {
    local path="$1"
    # shellcheck disable=SC2034  # read by the consumers
    WAIVER_COUNT=0 WAIVER_FP=() WAIVER_VERDICT=() WAIVER_REASON=() WAIVER_AUTHOR=() WAIVER_EXPIRES=()
    [ -f "$path" ] || return 0

    local fp verdict reason author expires i
    # Not a tab: `read` joins neighbouring tabs, so an empty field would shift the ones after it.
    while IFS=$'\x1f' read -r fp verdict reason author expires; do
        [ -n "$fp" ] || continue
        # The last entry of a fingerprint counts.
        if waivers_index "$fp"; then i="$WAIVER_INDEX"; else i="$WAIVER_COUNT"; WAIVER_COUNT=$((WAIVER_COUNT + 1)); fi
        WAIVER_FP[$i]="$fp"
        WAIVER_VERDICT[$i]="$verdict"
        WAIVER_REASON[$i]="$reason"
        WAIVER_AUTHOR[$i]="$author"
        WAIVER_EXPIRES[$i]="$expires"
    done < <(python3 -I - "$path" <<'PY'
import sys
# Deliberately a minimal line parser: the waivers file is a fixed, flat shape and
# PyYAML is not a dependency of this repo.
fp = verdict = reason = author = expires = ""


def flush():
    if fp:
        print("\x1f".join([fp, verdict, reason, author, expires]))


for raw in open(sys.argv[1], encoding="utf-8"):
    line = raw.strip()
    if line.startswith("- fingerprint:"):
        flush()
        fp = line.split(":", 1)[1].strip().strip('"')
        verdict = reason = author = expires = ""
    elif line.startswith("verdict:"):
        verdict = line.split(":", 1)[1].strip().strip('"')
    elif line.startswith("reason:"):
        reason = line.split(":", 1)[1].strip().strip('"')
    elif line.startswith("author:"):
        author = line.split(":", 1)[1].strip().strip('"')
    elif line.startswith("expires:"):
        expires = line.split(":", 1)[1].strip().strip('"')
flush()
PY
    )
}

# waivers_status <fingerprint> <today YYYY-MM-DD> → active | expired | none
waivers_status() {
    local fp="$1" today="$2"
    if ! waivers_index "$fp"; then
        echo none
        return 0
    fi
    local exp="${WAIVER_EXPIRES[$WAIVER_INDEX]}"
    if [ -n "$exp" ] && [[ ! "$exp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}([^0-9]|$) ]]; then
        m2_warn "waivers: 'expires' of $fp is not a date like 2026-12-31, so the waiver does not count"
        echo expired
        return 0
    fi
    if [ -n "$exp" ] && [[ "$exp" < "$today" ]]; then
        # An expired waiver RESURFACES the finding. Suppression that outlives its own
        # deadline is how a deferred risk becomes a forgotten one.
        echo expired
        return 0
    fi
    echo active
}

# waivers_stale <current-fingerprint…> — prints loaded fingerprints matching nothing.
waivers_stale() {
    local i fp cur present
    for ((i = 0; i < WAIVER_COUNT; i++)); do
        fp="${WAIVER_FP[$i]}"
        present=0
        for cur in "$@"; do
            [ "$cur" = "$fp" ] && { present=1; break; }
        done
        [ "$present" -eq 0 ] && echo "$fp"
    done
    return 0
}

# waivers_check_ignored <path> — warn (stderr) if suppressions will not persist.
waivers_check_ignored() {
    local path="$1"
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
    if git check-ignore -q "$path" 2>/dev/null; then
        m2_warn "waivers: '$path' is gitignored — these suppressions are local only and will reset."
        m2_warn "waivers: commit the file, or move it to .claude/m2/waivers.yml, which is read when '$path' does not exist."
        return 0
    fi
    if [ -f "$path" ] && ! git ls-files --error-unmatch "$path" >/dev/null 2>&1; then
        m2_warn "waivers: '$path' is untracked — commit it so the team shares these decisions."
    fi
    return 0
}
