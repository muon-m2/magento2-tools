# Findings history, comparison and threshold

## The history

`consolidate.sh` adds one line per audit to `{output_root}/findings/history.jsonl`. Only facts about the run, never finding
texts. Never edit it by hand. A line that cannot be read is left out with a warning.

| Field | Meaning |
|-------|---------|
| `schemaVersion` | `1.0` |
| `runAt` | UTC time of the report |
| `runId` | The run manifest, or `null` when the run had none |
| `module`, `scope` | What was audited. Only audits with the same two values belong together |
| `dimensions` | The dimensions with a result. `null`: the report does not say |
| `failedDimensions` | Dimensions, or unnamed scanners, with a failure. Their findings are not complete |
| `score`, `verdict` | As in the report. `null`: the report has none |
| `bySeverity` | Number of findings per severity, with waived ones included |
| `report` | Path of the JSON, relative to the output root when it lies inside |
| `new`, `closed` | Against the audit before it, when both ran the same dimensions. Waived findings count in neither |
| `unverified` | Neither new nor closed, because a scanner failed in one of the two |
| `notComparable` | Why `new` and `closed` are `null` |

The file is as shared as the output root: when git ignores `.docs/`, it is local, and a fresh CI checkout has none.

## What can be compared

- The rules are in `scripts/lib/closure.py`, the same for the history, `--compare` and the notes of a `--baseline`.
- Closed needs a dimension that ran again without a new scanner failure. New, or `regressed`, needs a dimension that also
  worked in the baseline. The rest is `skipped` or `not_comparable`.
- `comparison` in the closure document names the dimensions that only one of the two audits ran, and those that failed.
- A finding is recognised by its wording, category, file and code line. The scripted dimensions always word a finding the
  same way. The `review` dimension is written by a model, so the same problem in other words counts as one closed and one new.
  Say so when a result depends on `review` findings.

## In CI

A skill runs inside Claude. The exit code of `claude -p` says whether the session ran, not whether the audit passed. A CI job
therefore needs two steps: the audit writes the JSON, then a script that needs only bash and python3 checks it.

```bash
OUT="build/audit-$CI_RUN_ID"      # a new directory, so that an old report can never be checked by mistake
claude -p "/magento2-tools:audit --module=Acme_Checkout --docs-root=$OUT" …
DOCS_ROOT="$OUT" bash <plugin>/skills/audit/scripts/check-threshold.sh --fail-on=high "$OUT/audits"
```

`<plugin>` is a checkout of this plugin's repository at the version you use.

| Exit | First line | Meaning |
|-----:|-----------|---------|
| 0 | `AUDIT GATE: PASS` | Nothing at that severity or above, and no scanner failed |
| 1 | `AUDIT GATE: FAIL` | Findings at that severity or above. Failed scanners are listed too |
| 2 | none | Wrong call, or there is no report |
| 3 | `AUDIT GATE: UNKNOWN` | The report is unreadable, a scanner failed, or a required dimension has no result |

- Every code except 0 must fail the job.
- The second line, `REPORT:`, names the report that was judged and its date. Of a directory that is the newest audit. When
  any JSON in it is empty or cannot be read, that file may be the newest one, so the result is `UNKNOWN` and names it.
- A check whose tool is not installed does not fail the job. It is printed as `NOT CHECKED`; read these lines once when the
  job is set up.
- Required by default: `review`, `security`, `perf-audit` and `lint`. After an audit with `--include` or `--exclude`, name the
  dimensions with `--require=`.
- `--baseline=<audit.json>` does not count what an accepted earlier report already has. Name that report yourself and keep
  it in version control: nothing is compared by default, because a rejected audit would then excuse the same findings in the
  next run. The output gives the number of findings left out, and lists them. Because of the wording of `review` findings, use
  it with an audit of the scripted dimensions: `--exclude=review` and `--require=security,perf-audit,lint`.
- Waivers count: a waived finding does not fail the job, and the output says how many there were. The file is searched in
  `DOCS_ROOT`, then in `.claude/m2/waivers.yml`; `WAIVERS_FILE` names another one.
- It also reads the JSON of one dimension, such as `security`.
