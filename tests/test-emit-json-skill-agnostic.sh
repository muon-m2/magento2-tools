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

# review is the one skill that calls the emitter straight from SKILL.md. Run that command as written,
# with the placeholders filled: it must save the JSON and the SARIF under one name.
CMD="$(awk '/SKILL_NAME=review/{p=1} p&&/```/{exit} p' skills/review/SKILL.md \
    | sed -e 's/<full|quick|diff>/diff/' -e "s#<findings.json>#$WORK/findings.json#" \
          -e 's/<Vendor_Module>/Acme_Test/' -e 's/<run id>/20261216T181500Z-review-a1b2c3/' -e 's#<ref>#origin/main#' -e 's#<path>#src/app/code/Acme/Test#')"
CLAUDE_PLUGIN_ROOT="$PWD" DOCS_ROOT_ARG="$WORK/review-docs" bash -c "$CMD" 2>"$WORK/review.err" || {
    echo "FAIL: the emitter command in review/SKILL.md failed: $(cat "$WORK/review.err")"; exit 1; }
python3 -I - "$WORK/review-docs/reviews" <<'PY' || exit 1
import glob, json, os, sys
files = sorted(os.path.basename(p) for p in glob.glob(sys.argv[1] + '/*'))
stems = {f.rsplit('.', 1)[0] for f in files}
if len(files) != 2 or len(stems) != 1 or not files[0].startswith('Acme_Test-review-'):
    sys.exit(f'FAIL: review/SKILL.md emitter command saved {files}, expected one .json and one .sarif')
doc = json.load(open(os.path.join(sys.argv[1], files[0])))
got = (doc['skill'], doc['outputKind'], doc['mode'], doc['skillVersions'][0])
# diff-mode.md promises the ref a diff review compared with.
if doc['target'].get('diffRef') != 'origin/main':
    sys.exit(f'FAIL: a diff review has target {doc["target"]}, expected diffRef origin/main')
if got != ('review', 'review', 'diff', 'review@' + doc['skillVersion']) or doc['scanner_errors']:
    sys.exit(f'FAIL: review document is labelled {got}, scanner_errors {doc["scanner_errors"]}')
PY
FINDINGS_FILE="$WORK/findings.json" TARGET_MODULE=Acme_Test TARGET_PATH=p SKILL_VERSION=0 MODE=full DIFF_REF=x \
    OUTPUT_DIR="$WORK/full" bash skills/context/scripts/emit-json.sh 2>/dev/null | grep diffRef \
    && { echo "FAIL: a full review names a diffRef"; exit 1; }

exit 0
