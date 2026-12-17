# Upgrade from 2.4.x to 3.0.0

If you only type commands and read the reports, you have almost nothing to do. All skills and commands of
2.4 are still there, the old flags still work, and your reports, waivers and feature folders are still read.

The update changes no file in your project. The first run after it resolves the project context again by itself.

## Do I have to do something?

Go through this list. Each line that does not fit you is done.

| Is this you? | Do this |
|--------------|---------|
| A `fix`, `remediate` or `upgrade` run is unfinished | Finish it **before** you update. 2.4 kept no run record, so 3.0 cannot find it and continue it. An unfinished `feature` is safe: it resumes from its `plan.md` |
| You generated an admin form or a REST API with 2.4 or earlier | Check the code once, see [Code generated earlier](#code-generated-earlier). One of the points is a security problem, and the update does not repair it |
| A script or CI job looks for reports by file name | Use the [new names](#report-file-names), or better the path that the script prints |
| A job reads the JSON reports | See [JSON consumers](#json-consumers) |
| A job starts scripts of the plugin directly | Check the [exit codes](#exit-codes) and the [removed scripts](#removed-scripts). The folder of an installed plugin contains its version, so a fixed path to 2.4.x also has to change |
| A job runs `upgrade --auto-fix` without a person | It now stops at a question, unless the plan holds only safe Rector rules. See [What behaves differently](#what-behaves-differently) |
| Your PHP container does not mount the project folder | Set `M2_PHP_CONTAINER`, or `php_container` in `.claude/m2.json`. Such a container is no longer picked by its name |
| You do not want `audit` to start subagents | Set `"execution_mode": "inline"` in `.claude/m2.json`, which counts for all audit skills, or pass `--inline` |
| You commit `.docs/` | Add `.docs/runs/` to `.gitignore`. It is new and holds one record per run |
| You have templates in `.claude/m2/templates/` | Version 2.4 did not read this folder. If you used a development version after 2.4.3, see [Template overrides](#template-overrides) |

Then update, restart Claude Code, and check the setup:

```
claude plugin marketplace update muon-m2
claude plugin update magento2-tools@muon-m2
```

```
/magento2-tools:doctor
```

`doctor` changes nothing. It shows which PHP and which tools the skills will use, and why one is missing.

## Attention: what the update does not repair

- **Reports that are already lost.** In 2.4 the second report of a day replaced the first one. 3.0 keeps both, but
  cannot bring back an old one.
- **Copyright headers.** When a 2.4 generator added a file to an existing module, it could also add your header to the
  other PHP files there. Look at the history of such a module, above all when the module belongs to another company.
- **Code that 2.4 generated.** It stays as it is, see the next section.

### Code generated earlier

Run these from the Magento root. No output means there is nothing to do.

| Find | Problem | Repair |
|------|---------|--------|
| `grep -rn 'setData(\$data)' --include=Save.php app/code` | **Security.** The Save controller writes every posted value to the record, also columns the form does not show | Use `addData()` with an explicit list of the form's fields |
| `grep -rln 'HttpGetActionInterface' --include=Delete.php app/code` | Delete works with a plain link | Implement `HttpPostActionInterface`, check the form key, and send the request as POST: [how](skills/admin-listing/references/pairing-with-form.md) |
| `grep -rnF 'type="Magento\Framework\Api\SearchResults"' --include=di.xml app/code` | When the preference is for an interface of your module, `getList()` fails with a TypeError | Add a class that extends `SearchResults` and implements your interface, and name it in `di.xml`: [template](skills/webapi/templates/search-results.php) |
| `grep -rln '<wysiwyg>true' --include='*_form.xml' app/code` | `<wysiwyg>` directly in the `<settings>` of the field breaks the XML schema | Remove that one. Keep the one inside `<formElements>` |

## Old and new

### Flags

The old spelling works in all of 3.x. Claude names the new one in its answer. Change scripts and notes when you
have time.

| Old | New | Skill |
|-----|-----|-------|
| `--auto` | `--yes` | `deploy` |
| `--validate-only` | `--dry-run` | `deploy` |
| `--yes-auto` | `--yes` | `remediate` |
| `--auto-fix` | `--yes`, which approves less | `upgrade` |
| `--scan-only` | `--dry-run` | `upgrade` |
| `--severity` | `--min-severity` | `triage` |
| `--diff <ref>` | `--diff=<ref>` | `review`, `lint` |
| `quick` | `--quick` | `review`, `module-create` |

`--severity` of `fix` is another flag and stays. `Acme_Checkout` without `--module=` stays valid too.
After a bare `--diff`, write the module as `--module=Acme_Checkout`, so that it is not read as the ref.

### Report file names

The folders did not change. Files that 2.4 wrote keep their names, and the skills still read them.

| Skill | 2.4 | 3.0 |
|-------|-----|-----|
| `deploy` | `{timestamp}-{env}` | `deploy-{env}-{timestamp}` |
| `deploy`, snapshot | `{timestamp}-{env}.snapshot.tar.gz` or `snapshot-{timestamp}.tar.gz` | `deploy-{env}-{timestamp}-snapshot.tar.gz` |
| `release` | `{Module}-{Version}` | `{Vendor}_{Module}-release-{version}-{date}` |
| `upgrade` | `{Vendor}_{Module}-{from}-to-{to}-{date}` | `{Vendor}_{Module}-upgrade-{from}-to-{to}-{date}` |
| `docs` | `{Vendor}_{Module}-{date}` | `{Vendor}_{Module}-docs-{date}` |
| `i18n` | `{Vendor}_{Module}-{date}` | `{Vendor}_{Module}-i18n-{date}` |
| `debug --save` | `{mode}-{date}` | `debug-{mode}-{date}`, with a module `{Vendor}_{Module}-debug-{mode}-{date}` |
| `data-migration` | `{name}-{date}` | `{Vendor}_{Module}-migration-{name}-{date}` |
| `admin-form` | `{Vendor}_{Module}-{entity}-form-{date}` | `{Vendor}_{Module}-form-{entity}-{date}` |
| `admin-listing` | `{Vendor}_{Module}-{entity}-listing-{date}` | `{Vendor}_{Module}-listing-{entity}-{date}` |
| `cli-command` | `{Vendor}_{Module}-{mode}-{slug}-{date}` | `{Vendor}_{Module}-cli-{class}-{date}` |
| `extension-point` | `{Vendor}_{Module}-{mode}-{slug}-{date}` | `{Vendor}_{Module}-extension-{slug}-{date}` |
| `eav-attribute` | `{Vendor}_{Module}-{code}-{date}` | `{Vendor}_{Module}-eav-{code}-{date}` |
| `indexer` | `{Vendor}_{Module}-{indexer_id}-{date}` | `{Vendor}_{Module}-indexer-{indexer_id}-{date}` |
| `message-queue` | `{Vendor}_{Module}-{topic}-{date}` | `{Vendor}_{Module}-queue-{topic}-{date}` |
| `system-config` | `{Vendor}_{Module}-{SectionId}-{date}` | `{Vendor}_{Module}-config-{section}-{date}` |
| `widget` | `{Vendor}_{Module}-{widget_id}-{date}` | `{Vendor}_{Module}-widget-{widget_id}-{date}` |

`audit`, `triage`, `remediate`, `review`, `security`, `perf-audit`, `lint`, `marketplace`, `a11y-audit`, `breeze-compat` and
`test-generate` keep their names.

**For every skill:** a second report on the same day gets `-2`, the next one `-3`. A job that builds the name from the
date reads the first report of the day, not the newest. Take the path from the line `emit-json: wrote {path}` on
stderr, or ask for the newest report:

```bash
bash <plugin>/skills/context/scripts/latest-reports.sh --kind=audit --module=Acme_Checkout .docs/audits | head -1
```

### Exit codes

| Script | Case | 2.4 | 3.0 |
|--------|------|-----|-----|
| most scripts | A required input is missing | 1 | 2 |
| `smoke-baseline.sh`, `smoke-tail-since.sh` | Wrong call | 64 | 2 |
| `emit-api-artifacts.sh` | The secret check blocked a file | 2 | 3 |
| `execute-plan.sh` | The plan file does not exist | 0 | 2 |
| `scan-templates.sh`, `static-scan.sh`, `static-perf.sh`, `cross-module-scan.sh`, `secret-scan.sh` | The path to scan does not exist | 0 and `[]` | 2 and no output |
| `check-readiness.sh` | The path does not exist | 0 and invented findings | 2 |
| `marketplace/scripts/build-findings.sh` | `SCOPE=site` | 0 | 2, it checks one module |
| `emit-findings.sh` | The report was saved, but a later step failed | 0 | 5 |

Treat every code except 0 as a failure. Do not read an empty output as "no findings".

Messages on stderr now start with `INFO:`, `WARN:`, `FAIL:` or `SKIP:`, then the script name. A job that looks for a
message at the start of the line has to change. `--help` prints inputs and exit codes of every script.

### Removed scripts

| Removed | Use |
|---------|-----|
| `context/scripts/probe-tools.sh` | `context/scripts/doctor.sh` |
| `debug/scripts/di-walk.sh` | `context/scripts/wiring-query.sh --class=<class>` |
| `debug/scripts/plugin-trace.sh` | `context/scripts/wiring-query.sh --event=<event>` or `--class=<class>` |

`wiring-query.sh` prints text. The two `debug` scripts printed JSON, and there is no JSON output in its place.
The modes `trace` and `di` of `debug` work as before.

### JSON consumers

- `schemaVersion` is `1.2`. New on top are `pluginVersion` and `runId`, and SARIF has both in `properties`. No field was
  removed or renamed. Only a reader that insists on `1.1` has to change.
- Fingerprints are the same, so `waivers.yml` and an old audit as baseline keep working.
- `audit --compare` has a new list, `closure.not_comparable`, and a block `comparison`. Findings of a check that the earlier
  audit did not run are there now, not in `regressed`.
- The verdict of `audit` and `marketplace` is `CONDITIONAL`, not `PASS`, when a scanner failed. A gate that asks for
  `PASS` can fail where it passed before.
- A diff review names its ref in `target.diffRef`.
- `log-triage.sh` has no `sample` field any more, and personal data in `signature` is replaced.

### Template overrides

Version 2.4 had no project templates, so there is nothing to move. This is only for copies you made for a development
version: `module-create` now takes the templates of the skill that owns the file, and `breeze-theme` takes two from
`frontend`. Put your copy in the folder of that skill, under the name its template has there. Example:
`.claude/m2/templates/module-create/webapi.xml` becomes `.claude/m2/templates/webapi/webapi.xml`.
[surfaces.md](skills/module-create/references/surfaces.md) names the template of each generated file.

## What behaves differently

- **`audit` costs more.** Without a flag it starts up to five reviewer subagents, two of them on opus. In 2.4 it did
  so only sometimes. `--inline` runs the same checks in the conversation.
- **`upgrade --yes` approves less than `--auto-fix` did.** It covers the known-safe Rector rules. Every other change is
  asked about. `--auto-fix` now means the same as `--yes`.
- **Fewer questions inside approved work.** What you approved in a `feature` plan or a `remediate` batch is not asked
  again. `--yes` never approves a production deploy on its own, and never the push of a release.
- **An interrupted `fix`, `remediate` or `upgrade`** offers to continue. A deploy or a push is always asked again.
- **`review` always saves** Markdown, JSON and SARIF.
- **`triage` without `--from`** takes the newest audit of the module you name, not of any module.
- **`marketplace`** checks one module, not a whole site.
- **`debug logs`** shows no raw log lines. Emails, tokens, ids and addresses are replaced. A name in plain words is not
  recognised, so read the text before you share it.
- **Waivers:** an `expires` date now also counts when `reason` or `author` is missing. Such a waiver never expired
  before, so a finding can come back.
- **Scans find more.** Modules below `vendor/`, behind a symbolic link, or with a `Test` folder in their path were partly
  skipped without a word. New findings in them are not new problems.
- **`module-create`:** the data provider of a form is `Model/{Entity}/DataProvider.php`. A queue uses the `db` connection
  unless you have RabbitMQ.
- **`feature`:** commits per task start with `[feature]`, not `[feature-implement]`.
- **A third hook** notes the subagents of an open run and names the run again after a compaction. It never blocks.

## New and worth turning on

| What | How |
|------|-----|
| A CI gate on audit findings | `check-threshold.sh`, see [Audit threshold](docs/configuration.md#audit-threshold) |
| A CI check of the setup | `doctor.sh --baseline` once, then `doctor.sh --check`, see [doctor](docs/configuration.md#check-the-setup-doctor) |
| House rules and own templates | `.claude/m2/rules.md` and `.claude/m2/templates/`, see [house rules](docs/configuration.md#claudem2-house-rules) |
| Waivers outside `.docs/` | `.claude/m2/waivers.yml`, read when `.docs/findings/waivers.yml` does not exist |
| See every change first | `--dry-run` in each skill that changes files |
| Which errors a store has, and whose | `/magento2-tools:debug errors --since=24h` |
| Whether pages come from the full-page cache | `/magento2-tools:perf-audit --runtime --url=<page>` |
| What used the tokens of a session | `/magento2-tools:usage` |
| Why a finding is a finding | `/magento2-tools:review --explain=<rule-id>` |

## You may ignore

- Version numbers of single skills. They are in each `SKILL.md`, and nothing depends on them.
- `.claude/.cache/`. It is renewed when needed. Keep it in `.gitignore`.
- `MODULE_PATH` for the scripts of `docs`. The name is now `TARGET_PATH`, and the old one still works.
- A workaround for `Runner: php` in `CLAUDE.md`. It now means PHP on the host, as it should.

Every change is in the [changelog](CHANGELOG.md).
