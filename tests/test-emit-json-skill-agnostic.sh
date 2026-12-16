#!/usr/bin/env bash
# emit-json.sh must label its output with the SKILL_NAME env var (not hard-coded).
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if ! command -v python3 >/dev/null 2>&1; then
    echo "skip: python3 not on PATH"
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo '[]' > "$WORK/findings.json"

FINDINGS_FILE="$WORK/findings.json" \
TARGET_MODULE="Acme_Test" \
TARGET_PATH="src/app/code/Acme/Test" \
SKILL_NAME="security" \
SKILL_VERSION="9.9.9" \
OUTPUT_KIND="security" \
OUTPUT_DIR="$WORK/out" \
OUTPUT_BASENAME="custom-name" \
SKILL_VERSIONS_JSON='["security@9.9.9","context@1.0.0"]' \
bash skills/context/scripts/emit-json.sh > "$WORK/stdout.json" 2>/dev/null

if [ ! -f "$WORK/out/custom-name.json" ]; then
    echo "FAIL: expected output file at $WORK/out/custom-name.json"
    exit 1
fi

SKILL=$(python3 -c "import json; print(json.load(open('$WORK/out/custom-name.json'))['skill'])")
KIND=$(python3 -c "import json; print(json.load(open('$WORK/out/custom-name.json')).get('outputKind') or '')")
VERSIONS=$(python3 -c "import json; print(','.join(json.load(open('$WORK/out/custom-name.json')).get('skillVersions') or []))")

if [ "$SKILL" != "security" ]; then
    echo "FAIL: skill='$SKILL' (expected security)"
    exit 1
fi
if [ "$KIND" != "security" ]; then
    echo "FAIL: outputKind='$KIND' (expected security)"
    exit 1
fi
if [ "$VERSIONS" != "security@9.9.9,context@1.0.0" ]; then
    echo "FAIL: skillVersions='$VERSIONS'"
    exit 1
fi

# No version, no document: a default would stamp one skill's version on another skill's findings.
if env -u SKILL_VERSION FINDINGS_FILE="$WORK/findings.json" TARGET_MODULE="Acme_Test" \
    TARGET_PATH="src/app/code/Acme/Test" SKILL_NAME="security" OUTPUT_DIR="$WORK/nover" \
    bash skills/context/scripts/emit-json.sh >/dev/null 2>"$WORK/nover.err"; then
    echo "FAIL: emit-json.sh accepted a run without SKILL_VERSION"
    exit 1
fi
grep -q 'SKILL_VERSION is required' "$WORK/nover.err" || {
    echo "FAIL: missing SKILL_VERSION is not named in the error: $(cat "$WORK/nover.err")"; exit 1; }
if [ -e "$WORK/nover" ]; then echo "FAIL: output written without SKILL_VERSION"; exit 1; fi

# review is the one skill that calls the emitter straight from SKILL.md, so it must pass both.
grep -E 'bash .*emit-json\.sh' -B3 skills/review/SKILL.md | grep -q 'SKILL_VERSION=' || {
    echo "FAIL: review/SKILL.md invokes emit-json.sh without SKILL_VERSION"; exit 1; }

exit 0
