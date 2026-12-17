# CI Integration

Running `lint` as an automated CI gate: exit codes, SARIF upload,
PR gating via `--diff`, and the quality threshold contract.

## Exit Code Contract

| Condition | Exit code |
|-----------|-----------|
| No residual violations | 0 |
| Residual Low / Info violations only | 0 (informational) |
| Residual Medium violations | 0 (the report lists them) |
| Residual High violations | 1 |
| Residual Critical violations | 1 |
| Tool runtime error (not a violation) | 2 |

`build-findings.sh` exits 0 always (it only builds artifacts). The CI caller must read
`summary.bySeverity` from the output JSON and apply the exit-code logic above.

```bash
#!/usr/bin/env bash
# Example CI step
TARGET_MODULE="Acme_OrderExport" \
TARGET_PATH="src/app/code/Acme/OrderExport" \
SCOPE="module" \
OUTPUT_DIR=".docs/quality" \
bash skills/lint/scripts/build-findings.sh > quality.json

python3 -I - quality.json <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
sev = d.get('summary', {}).get('bySeverity', {})
if sev.get('critical', 0) + sev.get('high', 0) > 0:
    print(f"FAIL: {sev.get('critical',0)} critical, {sev.get('high',0)} high violations")
    sys.exit(1)
print("Quality gate passed")
PY
```

Read the document from stdout, as above. Do not build the name of the saved file: the second run of
a day is saved as `…-2` (`context/references/artifact-layout.md`, "Several runs on one day").

## PR Gating with --diff

`--diff=<ref>` is a flag of the skill, not of its scripts. `run-analysis.sh` and `build-findings.sh`
analyse everything under `TARGET_PATH`. In a pipeline that calls the scripts, skip a module the PR
does not touch:

```yaml
# .github/workflows/quality.yml
- name: Static analysis (changed module only)
  run: |
    rc=0
    bash skills/review/scripts/diff-scope.sh "$MODULE_PATH" origin/main || rc=$?
    case "$rc" in
      0) TARGET_MODULE="$MODULE" TARGET_PATH="$MODULE_PATH" OUTPUT_DIR=.docs/quality \
           bash skills/lint/scripts/build-findings.sh > /dev/null ;;
      1) echo "module unchanged" ;;
      *) exit "$rc" ;;
    esac
```

With `--diff=<ref>` the skill passes the changed file list to `phpcs`, `phpstan`, `phpmd` and
`rector --dry-run` explicitly. None of them scopes to a diff by itself.

## SARIF Upload to GitHub Code Scanning

The `build-findings.sh` emitter produces a SARIF 2.1.0 file alongside the JSON. Upload it
with the standard GitHub action. `sarif_file` takes the directory, which holds one report on a
fresh runner:

```yaml
# .github/workflows/quality.yml
jobs:
  quality:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Run static analysis
        run: |
          TARGET_MODULE="Acme_OrderExport" \
          TARGET_PATH="src/app/code/Acme/OrderExport" \
          SCOPE=module \
          OUTPUT_DIR=.docs/quality \
          bash skills/lint/scripts/build-findings.sh > /dev/null

      - name: Upload SARIF to GitHub Code Scanning
        uses: github/codeql-action/upload-sarif@v3
        if: always()
        with:
          sarif_file: .docs/quality
          category: lint
```

The SARIF file maps Critical/High findings to `error` level, Medium to `warning`, and
Low/Info to `note`, matching GitHub Code Scanning's display conventions.

## Makefile / composer scripts Integration

```makefile
# Makefile
quality:
	@TARGET_MODULE=Acme_OrderExport \
	 TARGET_PATH=src/app/code/Acme/OrderExport \
	 SCOPE=module \
	 OUTPUT_DIR=.docs/quality \
	 bash skills/lint/scripts/build-findings.sh > quality.json
	@python3 scripts/check-quality-gate.py quality.json
```

```json
// composer.json scripts
{
  "scripts": {
    "quality": "bash skills/lint/scripts/build-findings.sh",
    "quality:fix": "bash skills/lint/scripts/apply-fixes.sh"
  }
}
```

## Caching

Tool outputs are not cached across CI runs — always re-run the full analysis for
correctness. However, the SARIF file written to `.docs/quality/` can be archived as a CI
artifact for historical comparison.

```yaml
- name: Archive quality artifacts
  uses: actions/upload-artifact@v4
  if: always()
  with:
    name: quality-report-${{ github.sha }}
    path: .docs/quality/
    retention-days: 90
```
