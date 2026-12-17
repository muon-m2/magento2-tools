# Artifact Layout

Single source of truth for **where** every skill in this pack writes its result
artifacts and **what** it names them. Consumed by every artifact-producing skill.

## Output root

All artifacts are written under an **output root**, resolved once per run:

- **Default:** `{ctx.docs_root}` — i.e. `.docs`, anchored at the project root.
- **Override:** the `--docs-root={path}` argument. When a caller (e.g.
  `feature`) passes it, the skill writes under `{path}` instead
  of `.docs`. Scripts read it from the `DOCS_ROOT` env var.

Every artifact goes to **`{output_root}/{category}/{basename}`**. The output root is
the ROOT only — the skill always appends its own `{category}` subdirectory.

### Recipe — scripts (bash)

    DOCS_ROOT="${DOCS_ROOT:-.docs}"
    OUTPUT_DIR="${OUTPUT_DIR:-${DOCS_ROOT}/{category}}"

### Recipe — skills (SKILL.md)

> This skill accepts `--docs-root={path}` (see
> `context/references/artifact-layout.md`). When set, write artifacts under
> `{path}/{category}/` (scripts: pass `DOCS_ROOT={path}`); otherwise default to
> `{ctx.docs_root}/{category}/`.

Because env vars do NOT persist across Skill-tool Bash calls, `--docs-root` is always
passed explicitly per invocation — never assumed from a prior `export`.

## Filename scheme

| Target | Name |
|--------|------|
| One module | `{Vendor}_{Module}-{kind}[-{subject}]-{date}` |
| Site, vendor tree, environment | `{kind}-{scope}-{date}` |

- `{Vendor}_{Module}` is the module name that scripts read as `TARGET_MODULE`.
- `{kind}` and `{subject}` come from the registry below. The subject tells apart several runs for one
  module. Write it in lower case and replace every character outside `a-z 0-9 . _` with `-`.
- `{date}` is the UTC date, `YYYY-MM-DD`. `deploy` runs several times a day and uses `{timestamp}`,
  `YYYY-MM-DD-HHMMSS`, also UTC.
- Markdown, JSON and SARIF of one run share the name apart from the extension.
- A name that is taken gets a run number, `-2`, `-3` …, see "Several runs on one day".

Examples: `Acme_OrderExport-security-2026-07-03`, `Acme_Faq-form-faq-2026-07-03`,
`security-site-2026-07-03`.

## Several runs on one day

**A report never replaces an earlier one.** When a file with the name exists, with any of the
extensions `.json`, `.sarif`, `.md` and `.html`, the run takes the next free name:
`Acme_Faq-audit-2026-07-03`, then `Acme_Faq-audit-2026-07-03-2`, then `…-3`. All files of one run
carry the same number.

- **Scripts** do this in `emit-json.sh` and `emit-findings.sh`, also for a name the caller gives in
  `OUTPUT_BASENAME`. Runs at the same moment get different names. The path is printed on stderr:
  `INFO: emit-json: wrote {path}`.
- **A skill that adds Markdown or HTML to a script's report** runs the script first and takes the base
  name from the printed path.
- **A report without a script** (the run reports, `remediate`, `test-generate` …): look whether the name
  is taken, and use the next free number.
- **A consumer never builds the name of a report or picks it by the order of the names**, which puts
  `-10` before `-2`. It uses the path the producer printed. To find an earlier report, take the first line of
  `context/scripts/latest-reports.sh --kind={outputKind} --module={Vendor}_{Module} {output_root}/{category}`.

## Category registry

Each skill in this table writes a report for every run, and `fix` a folder per bug. The generators'
reports follow `run-report.md`.

| Skill | Category dir | Kind token | Subject | Emitter |
|-------|-------------|-----------|---------|---------|
| review | `reviews` | `review` | — | script (emit-findings) + LLM report |
| security | `audits` | `security` | — | script (build-findings) |
| perf-audit | `audits` | `perf` | — | script (build-findings) |
| lint | `quality` | `quality` | — | script (build-findings) |
| marketplace | `marketplace` | `readiness` | — | script (build-findings) |
| a11y-audit | `accessibility` | `a11y` | — | script (build-findings) |
| breeze-compat | `breeze-compat` | `breeze-compat` | — | script (build-findings) |
| audit | `audits` | `audit` | — | script (consolidate → emit-json) |
| audit (`--compare`) | `audits` | `closure` | — | script (compare-findings → emit-json) |
| triage | `remediation` | `plan` | — | script (emit-json) |
| remediate | `remediation` | `report` | — | LLM report |
| upgrade | `upgrades` | `upgrade` | `{from}-to-{to}` | inline (MD + JSON) |
| test-generate | `tests` | `coverage` | — | LLM report |
| docs | `docs-generated` | `docs` | — | LLM report |
| deploy | `deployments` | `deploy` | scope is `{env}`, with `{timestamp}` | LLM report (MD + JSON) |
| release | `releases` | `release` | `{version}` | LLM report |
| i18n | `i18n` | `i18n` | — | LLM report |
| debug | `debug` | `debug` | `{mode}`, which without a module takes the place of the scope | LLM report, only with `--save` |
| fix | `bug-fixes/{slug}` | (dossier) | — | LLM report |
| module-create | `modules` | `module` | — | LLM report |
| admin-form | `adminhtml-forms` | `form` | `{entity}` | LLM report |
| admin-listing | `adminhtml-listings` | `listing` | `{entity}` | LLM report |
| cli-command | `cli-commands` | `cli` | `{class}` | LLM report |
| eav-attribute | `eav-attributes` | `eav` | `{code}` | LLM report |
| extension-point | `extension-points` | `extension` | `{slug}` | LLM report |
| graphql | `graphql` | `graphql` | `{slug}` | LLM report |
| webapi | `webapi` | `webapi` | `{entity}` | LLM report |
| frontend | `frontend` | `frontend` | `{slug}` (the `theme` operation uses `{Vendor}_{Theme}`) | LLM report |
| indexer | `indexers` | `indexer` | `{indexer_id}` | LLM report |
| widget | `widgets` | `widget` | `{widget_id}` | LLM report |
| message-queue | `message-queues` | `queue` | `{topic}` | LLM report |
| system-config | `system-config` | `config` | `{section}` | LLM report |
| data-migration | `migrations` | `migration` | `{name}` | LLM report |
| breeze-adapt | `breeze-adapt` | `breeze-adapt` | — | LLM report |
| breeze-theme | `breeze-themes` | `breeze-theme` | — (`{Vendor}_{Theme}` in place of the module) | LLM report |

Two categories are deliberately shared, and the reason is the same in both cases — one cycle,
one folder:

- **`remediation/`** holds `triage`'s plan *and* `remediate`'s run report. They are the two
  halves of one remediation run, and the precedent already exists (`security` and `perf-audit`
  both write into `audits/`).
- **`audits/`** holds `audit`'s consolidated document *and* its `--compare` closure. The
  closure document is **`audit`'s** artifact, not `remediate`'s: exactly one skill owns
  verdicts and scores, so the skill that executes the remediation never grades its own work.
  `remediate`'s report links to it.

## Input paths under the output root

One path under the output root is an **input**, not an artifact:

| Path | Owner | Purpose |
|------|-------|---------|
| `{output_root}/findings/waivers.yml` | `triage` | Per-fingerprint suppression decisions (false-positive / accepted-risk / wont-fix, with an optional `expires`). Read by `context/scripts/waivers-lib.sh`. |

The same folder holds `findings/history.jsonl`, which is no input: `audit` appends one line per run and reads it for
`--compare` and the trend. Never edit it.

`waivers.yml` is hand-maintained and belongs in version control. When the output root is gitignored the
suppressions are local only and reset on the next clone — `triage` warns and suggests
moving it to `.claude/m2/waivers.yml`, which is read when this file does not exist.

## Run manifests

`{output_root}/runs/{run id}.json` is the record of one run, not a report: `run-manifest.md`. What a run needs to be
continued and no report holds, such as the approved plan of `upgrade`, is beside it in `{output_root}/runs/{run id}/`.

## Orchestrated runs

`feature` sets `--docs-root=.docs/{FeatureName}` on every sub-skill
invocation, so the whole run's artifacts nest under one feature folder — the feature-owned
files (`blueprint.md`, `plan.md`, `report.md`, `spec.md`, `guides/`, `user-docs/`, `smoke/`)
at its root, and each sub-skill's output under its category subdir
(`.docs/{FeatureName}/reviews/`, `/tests/`, `/deployments/`, …).
