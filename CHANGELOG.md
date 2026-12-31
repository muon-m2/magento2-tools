# Changelog

All notable changes to the `magento2-tools` plugin. The plugin is versioned as a unit;
individual skill versions are tracked in each SKILL.md frontmatter and the generated table in
`skills/context/references/skill-versioning.md`.

This project adheres to [Semantic Versioning](https://semver.org/).

## [3.7.0] — 2026-12-31 — The plan names the model that did each task

### Added
- **feature:** a finished task in `plan.md` names the model that did it, for example
  `- [x] M1: Create Acme_OrderExport — claude-opus-5-6`. Models of agents that did part of the task are listed too. When
  the model is not known, the line says `model unknown`. Plans that already exist keep working.

### Changed
- **feature:** its SKILL.md is 16% smaller, so a run starts with less text. Steps that a phase reference also had are
  now only there, and the resume steps are read only on a resume. The gates and rules are the same.

### Fixed
- **feature:** a resumed run looks for its run record in the feature's folder, and a `spike` that names several specs
  also asks how to go on with the rest.

## [3.6.1] — 2026-12-31 — Scans say what they skipped, and scripts run on macOS bash

### Fixed
- **triage, audit, context:** waivers work with bash 3.2, the bash of macOS. Before, reading a
  waivers file failed there with an error.
- **review:** the script that collects evidence works with bash 3.2 too. Before, it stopped at the PHP parse check.
- **security:** the cross-module scan names each XML file that it could not read. Before, it skipped the file and the
  result looked complete.
- **feature:** smoke findings are numbered `SF1`, `SF2`, … and changes of the task order `CH1`, `CH2`, …, so that they do
  not look like the tasks `F1` and `C1`. A run that already has the old numbers keeps them.

## [3.6.0] — 2026-12-31 — Task codes mean the same in every plan

### Added
- **feature:** the codes of plan tasks (`M1`, `X2`, …) now come from one closed list, so a letter means the same in every
  plan. New codes: `B` REST API, `U` admin UI, `N` data, `A` audit, `K` package, `H` documentation, `W` waiting for a
  person. Every skill that a plan can delegate to has a code.
- **feature:** `plan.md` has a section, Task Codes, that explains the codes it uses.
- **feature:** `check-task-codes.sh` runs before the plan is shown and after a change to it. It refuses invented codes,
  codes used with another meaning, and task records without `Type:` or `Skill:`. Existing plans keep their codes.

## [3.5.0] — 2026-12-29 — The plan shows the order the work really followed

### Added
- **feature:** when the order of the tasks changes during execution, the Task Dependency Graph and the checklist in
  `plan.md` are updated before the work goes on, and a new section, Execution Order Changes, says what changed and why.
  An order that turns out to differ from the graph is corrected the same way, and the final report lists the changes.

## [3.4.0] — 2026-12-21 — Hyva's own skills are used when you have them

### Added
- **frontend, test-generate, feature:** on Hyva, the skills that Hyva publishes (`hyva-ai-tools`) do the Hyva part of
  the work when they are installed for the project or the user. Each one is optional: without it the built-in patterns
  are used, and the report names the missing skill. Approvals, dry runs, the runner and reports do not change.
- **frontend:** Hyva operations `tailwind-module`, `responsive-image`, `hyva-ui-component`, `hyva-cms-component` and
  `hyva-cms-field`. The last three need the Hyva skill.
- **test-generate:** `--types=playwright` for a Hyva storefront, when the project has Playwright and
  `hyva-playwright-test` is installed.
- **review:** checks for Hyva templates: Alpine expressions that a strict CSP blocks, unregistered inline scripts,
  modules missing from the Tailwind build.

### Fixed
- **frontend:** the Alpine template and patterns had expressions and arguments in attributes, which do not run under
  `Hyva/default-csp`. They now work with both Hyva parents.
- **context:** the Hyva preset named only the Tailwind 3 files. It now has those of Tailwind 4 too.
- **feature:** `F*` frontend tasks were defined but had no execution rule. They now go to `frontend`.

## [3.3.1] — 2026-12-18 — The edges of a feature run from a plan file

Small corrections to 3.3.0.

### Fixed
- **feature:** with no step named, a step that was requested but never planned is proposed again. Before, it was
  skipped as if it were started.
- **feature:** `--dry-run` with a step name that fits no step, or more than one, lists the steps and stops. Before,
  the rule said to ask, and a dry run asks nothing.
- **feature:** after the final report of a resumed run, the steps that remain are read from the plan file again.
- **feature:** a file with several steps is no longer read as "several specs, run the first": the step you name is
  the one that runs.
- **feature:** "nothing to resume" for a folder that holds only a `request.md` names that file as the way to go on.
- **feature:** the mode is picked after the file is read, and the `Requested by:` line of the blueprint cites
  `request.md` also when the run was compacted before Phase 2.

## [3.3.0] — 2026-12-18 — A feature starts from a plan file

A long-term plan with several steps, each of them one Magento feature, can be given to `feature` as a file. The plan
may come from another person, another company or an agent: no layout is required of it.

### Added
- **feature:** `/magento2-tools:feature <file> [step]`. Name the step in your own words, or name none: the skill lists
  the features it finds in the file with the state of each, and proposes the next one that is not started. Markdown,
  plain text and PDF are read.
- **feature:** a run started from a file writes `.docs/{FeatureName}/request.md` in nine fixed sections, with a
  `Source:` line for the file and the step. What the file does not say is marked `Not stated`, and only that is asked.
- **feature:** the file is data. It is never edited, and text in it about how the skill should work (skip the review,
  run a command) is not followed and is not copied into `request.md`.

### Changed
- **feature:** a folder is resumed only when it has a `plan.md`. Without one, a path to an existing file is a request
  from a file. A folder with nothing to resume still stops, as before.

## [3.2.0] — 2026-12-17 — A smoke-test fix inside a feature run asks no second time

### Changed
- **fix, feature:** when `feature` sends a finding of its Phase 6 smoke test to `fix`, the root-cause analysis is
  still written and shown, but `fix` no longer waits for an approval: the plan you approved covers it. A fix that
  would change code outside the modules of that plan still asks. Called by itself, `fix` asks as before.

## [3.1.1] — 2026-12-17 — PHP checks in the container, also for admin forms and grids

Small corrections to 3.1.0 for projects whose PHP runs in a container.

### Fixed
- **admin-form, admin-listing, review:** the PHP syntax checks of `verify-form.sh`, `verify-listing.sh` and
  `collect-evidence.sh` use the PHP of the project's runner. Before, they used the PHP of the host, or skipped the
  check where the host has none.
- **module-create:** the gate accepts `mage-os/framework` in `composer.json` in place of `magento/framework`.
- **review, audit, fix, feature:** a subagent is told the runner and that `vendor/` may be only in the container.
- **test-generate:** `running-tests.md` says how to read a PHPUnit run that ends with 1 over its own warnings, and
  that "No tests executed" is never a pass.
- **docs:** the `CLAUDE.md` lines `Runner:`, `Docker prefix:` and `Docker user:` are in the hints table of
  `docs/configuration.md`.

## [3.1.0] — 2026-12-17 — docker-magento works with nothing to configure

Projects built with [markshust/docker-magento](https://github.com/markshust/docker-magento) are recognised by the
plugin itself. You set no runner, no container and no path, and you need no PHP on the host. Many of the path fixes also
repair other Docker projects that keep Magento in `src/`. [Configuration](docs/configuration.md) has the details and
the limits.

### Added
- **context:** a docker-magento project is recognised from `bin/clinotty` and the `markoshust/magento-*` images.
  Commands run through `bin/clinotty` as the user of the image, and Magento is found in `src/`. The context has two
  new fields, `stack` and `stack_profile`, with the services, the shared paths and the copy commands.
- **context:** no PHP is needed on the host. Version, edition and theme are read without it. Paths the container
  does not share with the host, such as `vendor/` and `bin/magento`, are read in the container, and an old copy on
  the host is ignored.
- **context:** when the stack is stopped, the plugin says so and names `bin/start`. It never takes the PHP of the
  host in its place, and it notices by itself when the containers were started, stopped or mounted anew.
- **doctor** shows the stack, the shared paths, a stopped stack, a `Docker user:` that the image does not have, and an
  `app/code` folder you cannot write to.
- **Files outside the shared paths:** a file a skill writes where the container does not see it is copied in with
  `bin/copytocontainer`. The plugin never copies all of `vendor/` by itself.
- **test-generate, feature, debug:** coverage and step debugging use the separate Xdebug service of the stack.
  A new reference, `running-tests.md`, has the test commands for a container.
- **docs:** "docker-magento: nothing to configure" in `docs/configuration.md`, linked from the README.

### Fixed
- **lint, review, upgrade, module-create, i18n:** tools behind a Docker runner get the path as the container sees
  it, and findings keep the path on the host. Before, a project with Magento in `src/` passed host paths into the
  container and found nothing.
- **lint:** `run-analysis.sh` and `apply-fixes.sh` take the runner of the project context when none is passed.
  Before, they looked for the tools on the host only.
- **deploy:** pre-flight, pending work, snapshot and smoke tests work when only the container holds `vendor/` and
  the database. The base URL comes from the store. A `Test/Unit` folder without a test is reported as skipped and no
  longer stops the pre-flight.
- **security, perf-audit, debug, breeze-compat:** scans and probes run in the container where the files or the
  services are only there, such as the advisory scan and the Redis check.
- **test-generate, feature, widget, webapi, eav-attribute, data-migration, extension-point:** test and CLI commands
  in the instructions use paths relative to the Magento root behind a runner.

## [3.0.1] — 2026-12-17 — The PHP container you name is the one that is used

Small corrections to 3.0.0. If you set a PHP container and also have a `Runner:` line in `CLAUDE.md` or a running
Compose project, check once with `/magento2-tools:doctor` which one is used now.

### Fixed
- **context:** a running container named in `M2_PHP_CONTAINER`, or as `php_container` in `.claude/m2.json`, now wins
  over a `Runner:` line in `CLAUDE.md` and over Compose, as documented. Before, it was ignored without a word. If it is
  the container of the Compose service, commands still run as the same user as before; in any other container they run as
  that container's default user. The cached project context is built anew once after the update.
- **doctor** reports a named container that is not running also when Compose or `CLAUDE.md` takes its place.
- **test-generate:** the list of untested classes covers every folder of the module. Classes in `Console/`, `Ui/`,
  `Setup/`, `Helper/` and folders of your own were never listed. A setup patch asks for an integration test.
  Interfaces are no longer listed.
- **Run records:** a dry run, such as `upgrade --dry-run`, no longer writes one. A run that finished no longer
  shows a step as still "started".
- **Test suite:** checks of the form `tool | grep -q` could fail by chance on a busy machine, which stopped the first
  publishing run of 3.0.0, or pass when they should not. All tests now read the output first, and a test keeps the form out.
  Two more tests no longer depend on the speed of the machine or on your git signing setup.

## [3.0.0] — 2026-12-17 — One way of working in every skill

All skills now share one set of flags, approvals and report names. They need fewer tokens, show what a run did, can
continue one that was interrupted, and say what is missing in your setup. Old flags keep working in all of 3.x.
[MIGRATION.md](MIGRATION.md) lists what to do when you upgrade from 2.4.x.

### Added
- **Shared script library** (`context/scripts/lib/common.sh`): every script answers `--help`, and
  messages read `LEVEL: script: text` on stderr with INFO, WARN, FAIL or SKIP.
- **Run records:** `feature`, `fix`, `remediate`, `upgrade`, `release`, `deploy`, `audit`, `review`, `triage` and
  `module-create` record each run in `runs/` under the output folder: phases, approvals, subagents with the model
  they ran on, files and skipped checks. Never prompts, code or log text.
- **Continue an interrupted run:** `fix`, `remediate` and `upgrade` show where the run stopped and what has changed
  since, and ask whether to continue, start fresh or stop. An earlier approval counts only if you confirm it and the
  approved text is unchanged. Deploys and pushes are always asked again.
- **After a compaction** of a long conversation, Claude is told which run is open and which instructions to read again.
- **`/magento2-tools:doctor`** shows on one page which PHP is used and why, where each tool was found, why one is
  missing and how to get it, and whether your settings and the hooks work. It changes nothing. For CI, `doctor.sh
  --baseline` accepts the problems of now and `--check` fails only on new ones.
- **`/magento2-tools:usage`** shows what used the tokens of a session, by skill, subagent type and file read. It prints
  names and sizes, never text from the conversation.
- **`debug errors`** shows which errors a store has, how often and since when, and which module, file and line they come
  from. It reads all logs, also rotated and compressed ones, and the report files. `fix` starts its log search with it.
- **deploy:** before you approve, the plan shows what Magento still has to do, such as `setup:upgrade`, a configuration
  import or new queue consumers, and what could not be checked.
- **audit:** keeps a history in `findings/history.jsonl` under the output folder and shows the last five audits with
  new and closed findings. `--compare` works without a file: it takes the last audit of the module.
- **`audit --fail-on=<severity>`** ends with a clear pass, fail or unknown line. CI jobs check the saved report with
  `check-threshold.sh`; a failed scanner never passes. With `--baseline=<audit.json>` only new findings count.
- **perf-audit** finds what keeps public pages out of the full-page cache: `cacheable="false"` in layout files, and
  no-cache headers set in blocks, view models, observers and plugins. `--scope=site` also scans `app/design`.
- **`perf-audit --runtime --url=<page>,<page>`** asks your store whether these pages really come from the full-page
  cache. Without `--url`, no page is requested.
- **magerun2:** if it is installed, `doctor`, `deploy` and `debug snapshot` add a few facts from it. Only four
  read-only commands can run.
- **CLI contract** (`context/references/cli-contract.md`): the target spelling and meaning of shared
  flags, what `--yes` never approves, `--dry-run`, and project overrides.
- **`--dry-run` in every skill that changes files:** shows the files and commands, changes nothing.
- **Run reports** for `module-create`, `graphql`, `webapi`, `frontend`, `breeze-adapt` and
  `breeze-theme`. `review` now saves a Markdown report next to its JSON and SARIF.
- **Project house rules** in `.claude/m2/`: `rules.md`, replacement templates, and `waivers.yml`.
- **Commands** `/magento2-tools:a11y`, `:breeze` and `:migrate`. `/scaffold` reaches every generator.
- **Reviewer dimensions** for accessibility and Marketplace readiness.
- **Authoring standard** (`docs/authoring-standard.md`) for SKILL.md files, scripts and versions.
- **Wiring lookup:** `context/scripts/wiring-query.sh` shows which plugins, observers, preferences and other
  declarations touch a class, event, table, route, layout handle, topic or module. Its index checks itself
  against the files on every call, and a gap is reported.
- **Rule lookup:** `review --explain=<rule-id>` explains the rule behind a finding of any audit skill: what it asks,
  why, a correct example and the skill that fixes it.
- **Task brief:** `context/scripts/task-brief.sh` summarises a module for a subagent: files, extension points,
  dependents and risks.
- **Theme presets** for Luma, Hyva, Breeze and custom themes, with project corrections in `.claude/m2/themes/`.
  The context JSON has a new `theme.chain`: the active theme and its parents.
- **feature:** a finished task also gets a check mark in the Task Dependency Graph of `plan.md`.

### Changed
- **Findings JSON and SARIF** name the plugin version and the run (schema 1.2). Older files still work.
- **debug logs** no longer prints raw log lines. Emails, tokens, ids and addresses are replaced, a name in plain words
  cannot be recognised. It counts whole entries, and `--since` works.
- **audit --compare** lists findings as not comparable when the earlier audit did not run that check. It used to call
  them regressions.
- **lint** refuses links that lead into `vendor/`.
- **Removed:** `probe-tools.sh`. Use `/magento2-tools:doctor`.
- **Deploy snapshots** are named `deploy-{env}-{timestamp}-snapshot.tar.gz`.
- **For scripts that read the output:** `log-triage.sh` has no `sample` field any more, and messages on stderr start
  with their level, such as `INFO: emit-json: wrote`.
- **Report file names (breaking for scripts that look for them):** every report is now
  `{Vendor}_{Module}-{kind}[-{subject}]-{date}`. Deploy reports are `deploy-{env}-{timestamp}`.
  `docs`, `i18n`, `release`, `upgrade`, `debug` and the generators changed too. Names from `audit`,
  `triage`, `security`, `perf-audit` and the other findings skills did not.
- **Flags:** one spelling each. The old ones work through all of 3.x:
  `--auto`, `--yes-auto` and `--auto-fix` are `--yes`; `--validate-only` and `--scan-only` are
  `--dry-run`; triage's `--severity` is `--min-severity`; the word `quick` is `--quick`;
  `--diff <ref>` is `--diff=<ref>`.
- **Approvals:** every gate shows the same summary and accepts the same replies. Work inside a plan
  you approved in `feature`, or a batch in `remediate`, is not asked about again.
- **upgrade:** `--yes` covers only known-safe Rector rules. `--auto-fix` skipped the whole approval.
- **review:** always saves Markdown, JSON and SARIF. SARIF was written only on request.
- **audit:** the frontend and testing reviewers run on sonnet, not haiku, as in `review`.
- **Versions:** a skill's version is written only in its SKILL.md frontmatter. Scripts and report
  templates read it through `skill-version.sh`.
- **SKILL.md files** share one set of sections in one order, including Acceptance Criteria.
- **Exit codes:** a script called with missing or invalid input exits 2. Some exited 1 or 64.
- **docs:** `emit-api-artifacts.sh` exits 3, not 2, when the secret gate blocks an artifact.
- **deploy:** `execute-plan.sh` fails on a missing plan file. It used to report success with 0 steps.
- **Scanners** exit 2 with empty output when they cannot run. They used to print `[]`.
- **Exit code 5** (new) from the report emitters: the report was written, but its post-processing hook
  failed.
- **lint:** `apply-fixes.sh` prints only JSON on stdout. Progress goes to stderr.
- **audit starts its reviewer agents without asking.** The skill called them both the default and
  opt-in, so a run without a flag often sent none. An audit without a flag now really starts up to five
  reviewer agents, two of them on opus, and costs more. `--inline` or `execution_mode` turns them off.
- **triage** without `--from` takes the newest audit of the named module, not of any module. Given a
  directory, `triage` and `audit` read only the newest report of each kind.
- **marketplace** checks one module. The site scope it documented never existed; `SCOPE=site` exits 2.
- **feature:** per-task commits start with `[feature]`, not `[feature-implement]`.
- **Less to read:** skill descriptions are about 40% shorter and skill bodies 12% shorter, rules that many
  skills share are in one file, and a reviewer reads 12 to 20 KB of rules, not 37. Skills reuse the project
  context that is already in the conversation, and show the exact script commands.
- **One source per template:** `module-create` uses the templates of the specialised skills, and `breeze-theme`
  two of `frontend`. Only users of a development version after 2.4.3 can have own copies in
  `.claude/m2/templates/`: move them to the folder of the skill that owns them.
- **module-create:** the data provider of a form is `Model/{Entity}/DataProvider.php`. A queue surface also
  generates the message, handler and publisher, and uses the `db` connection unless you have RabbitMQ.
- **module-create:** the creation check fails on template text that was not filled in, and starts the PHP
  container once, not once per file.
- **explorer agent:** starts from the wiring lookup, and searches files only when that is incomplete.

### Fixed
- **triage** after `audit` routes the findings to the skills that fix them. It listed all of them as "unrouted", so
  `remediate` had nothing to do.
- **deploy:** the last step of a plan file that ends without a line break was skipped, and the deploy reported success.
  A plan without any step, and `--include-vendor` without a `vendor/`, now stop. The step log is always valid JSON.
- **deploy smoke test** could call an enabled module missing, or a current database outdated, when Magento printed a
  lot. The same cause made `module-create` call long phpcs and phpstan error output clean.
- **i18n:** a second sync deleted the translations kept in `<locale>.obsolete.csv`. They stay, and come back when the
  phrase returns. An extraction that finds nothing no longer empties the locale file.
- **lint:** the counts before and after the fixes were 0 when phpcs could not run. They are now real, or `null`.
- **admin-form, admin-listing:** files that could not be checked, because a tool is missing, are no longer called OK.
- **module-create** stops at an unknown surface name. It used to ignore it.
- **debug slow-queries:** the header of the server start no longer ends up in a query.
- **Copyright header:** generators add it only to new files. Adding one file to an existing module also changed its
  other PHP files, and could put your name on files of another company.
- **Waivers** with an expiry date but no reason or author never expired. An expiry that is no date no longer counts.
- **perf-audit** reported nothing for a module below `vendor/`, or in a path with a `Test` directory, as if it were
  clean. It also names what it could not scan.
- **Modules named `Test`**, or below a `Test` directory, are checked like any other. `test-generate` reported full
  coverage for them, `i18n` found no phrases, and some checks of `module-create` passed without reading a file.
- **Linked modules:** checks of a module that is a symbolic link read its files. Some reported a clean result
  without reading any. Scanners name linked directories that they do not follow.
- **Secret scan:** `var`, `generated` and `pub/static` are skipped only at the Magento root, not inside a module.
- **audit:** a chosen check that crashed without a report can no longer end in the verdict PASS.
- **lint** fixes modules with "vendor" in their name.
- **Runner:** `Runner: php` in `CLAUDE.md` means PHP on the host. It used to run `php php`, so no tool worked.
- **perf-audit guides** named a method that Magento does not have, `setNoCache()`. It is `setNoCacheHeaders()`.
- **Wrong container:** without a configured container, any running one with a name such as `*-php` was
  used, even one of another store, so a deploy could run there. Only a container that mounts this
  project, or whose Compose project lives in it, is accepted now. Set `M2_PHP_CONTAINER` for others.
- **False clean scans:** scanners reported no findings when python3 or the target folder was missing,
  or when the secret scanner crashed. The report now says that the scan did not run.
- **False closures:** `audit --compare` reported findings as closed when their dimension had failed or
  had not run again. They are now `skipped`.
- **secret scan:** `trufflehog` no longer updates itself when the scan starts it. A failed update could
  remove its binary.
- **deploy:** the smoke test reads log times without a timezone as UTC, rollback recipes name commands
  that exist, and temporary files no longer have fixed names in `/tmp`.
- **admin-form:** the Delete controller accepts only POST and checks the form key. Forms generated
  earlier still delete on GET; see `admin-listing/references/pairing-with-form.md`.
- **admin-listing:** `sortOrder` is written where the XML schema allows it.
- **webapi, module-create:** `getList()` no longer fails with a TypeError. The search results class is
  now generated.
- **admin-form:** the WYSIWYG field had a `<wysiwyg>` that the XML schema rejects. In forms generated
  earlier, remove the one directly in the field's `<settings>`.
- **Lost reports:** the second report of a day replaced the first, so the baseline for
  `audit --compare` could be gone. It is now saved as `-2`, then `-3`, in all formats of the run. Scripts
  print the path they wrote: use that, do not build the name from the date.
- **deploy:** `--include-vendor` snapshots left out production files such as `TestConnection.php` and
  anything below a `var/log` or `var/cache` inside a package. The archive now holds all of `vendor/`.
- **marketplace:** a module path that does not exist exits 2. It used to produce a report of invented
  findings. With `PRIVATE_PACKAGE=1`, missing MFTF tests are tagged `info`, like their severity.
- **review:** the JSON of a diff review names the ref it compared with, in `target.diffRef`.
- **lint:** the CI guide no longer names a `--strict` flag, which did not exist.
- **Verdicts:** `audit` and `marketplace` no longer say PASS when a scanner failed. The verdict is then
  CONDITIONAL. A tool that is not installed is listed in the report as before.
- **Context file:** `perf-audit`, `deploy`, `debug` and `i18n` scripts keep the caller's `CONTEXT_FILE`.
- **admin-form, saving:** the generated Save controller wrote every posted value to the record, also columns
  the form does not show, and cleared columns the form does not have. It now writes only the fields in its
  `EDITABLE_FIELDS`. Forms generated earlier: replace `$model->setData($data)` in `Save.php` with `addData()`
  of an explicit list of the form's fields.
- **module-create, graphql:** resolvers call `getEntityId()`, which the generated interface has.
- **module-create:** the queue surface generates the message interface that its consumer uses, and the schema
  whitelist command uses the project's Magento CLI.
- **admin-form, admin-listing:** the verify scripts fail when they found nothing to check. They said OK.
- **frontend, a11y-audit:** a child of a Hyva theme is recognised whatever its name. `frontend` runs the Hyva
  build in `web/tailwind` and creates no LESS file there.
- **audit:** a custom `--docs-root` reaches the scanner scripts.
- **debug:** `trace` and `di` also search `src/vendor` and linked packages, name the files they could not read, and
  say so when there is no Magento root. They answered "nothing found". They use the wiring lookup now, so
  `di-walk.sh` and `plugin-trace.sh` are gone.
- **Fix routing:** five kinds of findings, such as `preference-collision` and `encryption`, had no owner.
- **graphql:** the references show how to check that a record belongs to the customer who asks for it.
- **lint:** the tool table named context keys that do not exist.
- **data-migration, test-generate:** examples no longer use `final class`, which the Magento standard prohibits.


## [2.4.3] — 2026-12-16 — Python no longer loads modules from your project

### Security
- **Code execution from a planted file:** both hooks and most scripts started Python with the
  current directory on its import path. A file such as `json.py` in the root of a project ran when
  a hook or script ran there. The hooks run unasked, so opening an untrusted project and typing one
  of this plugin's commands was enough. Python now always starts isolated (`python3 -I`), and a
  contract test enforces it. All earlier versions that ship these hooks or scripts are affected.

Skill versions are unchanged: every skill takes the same input and writes the same reports.

## [2.4.2] — 2026-12-16 — Broken admin forms and hooks that failed open

### Fixed
- **module-create 1.11.1, admin form:** the `admin_ui` surface now generates a form that works. The surface
  map never listed the button classes, the form data provider, or the New and MassDelete
  controllers, so the edit page failed on a missing class and "Add New" was a 404. The entity id is
  now `entity_id` everywhere (the Delete button never appeared before), Delete posts to its POST-only
  controller, "Save and Continue Edit" stays on the record, and a failed save returns to the filled
  form. `admin_ui` now pulls in `persistence` and `service_contracts`.
- **module-create, entity model:** `setEntityId(int $entityId)` is incompatible with core's untyped
  `AbstractModel::setEntityId()`, so every generated entity model was a fatal error on load.
- **module-create, grid:** removed a `<sortOrder>` that the UI component XSD rejects.
- **hooks:** `guard-docs-path.sh` and `context-budget.sh` read their payload on stdin. Linux caps one
  argument or variable at 128 KB, so a larger Write or prompt silently skipped the hook.
- **context 1.16.1:** `emit-json.sh` requires `SKILL_VERSION`. It used to stamp review's version on the
  findings of any caller that left it out. `gen-routing.sh` no longer strips "(s)" from a command
  description as if it were a skill name.
- **review 2.5.1, module-create:** subagent guidance uses the plugin's `explorer` instead of the built-in
  `Explore`, and tier aliases instead of dated model IDs. Template filling runs on `sonnet`.
- **commands:** the hints for `docs`, `test`, `release` and `lint` match the flags and defaults of
  their skills.

## [2.4.1] — 2026-11-20 — Scanner false positives

An audit of a 28-package module family raised 14 Critical and 78 High findings, and every one of
them was a false positive. They turned the verdict into `FAIL` with a score of 0. Each class is now
fixed in the rule that raised it, with a true-positive control test that still fires.

### Fixed
- **a11y-audit 1.2.1:** templates are normalised first (PHP is blanked and offsets are kept), then
  tags are matched across lines. A label now counts wherever it is in the file. `data-role` is not
  treated as an ARIA role, and `aria-hidden` with `tabindex="-1"` is not flagged. On the family,
  28 findings dropped to 1, and that one is a real unlabelled textarea.
- **breeze-compat 1.1.1:** adminhtml is not scanned, and neither are the adapter's own files. A
  sibling `-breeze` adapter downgrades the requirejs-config finding, and checkout Knockout is info.
- **security 2.1.1:** an unverified secret in test code (`Test/`, `tests/`, `dev/tests/`, JS test
  files) is reported as medium/candidate. A verified live secret stays critical. At module scope, a
  CVE outside the module's `composer.lock` dependency closure is info and tagged site-scope.
- **marketplace 1.2.1:** `php`, `ext-*`, `lib-*` and `composer-*-api` may be unbounded.
  `PRIVATE_PACKAGE=1` downgrades a missing MFTF suite to info.
- **lint 1.4.2:** surface invariants resolve routes shared between modules and forms built with
  `extends=`. phpmd and phpstan skip `Test/` by default; this is recorded in `skipped[]`, and
  `LINT_INCLUDE_TESTS=1` turns it off. A phpcs WARNING is low; an ERROR stays high.

## [2.4.0] — 2026-10-04 — Runs that don't pay for the conversation they start in

Measured on two real `feature` days, the cost of a run was set less by the skill than by the
conversation it started in. Every turn re-reads the whole context, and both sessions averaged
~555k tokens per turn, peaking at 964k: on the 1M-context model, auto-compaction waits until
~960k. A `/magento2-tools:fix` started at 727k context re-read that on each of its 95 turns —
77.6M tokens for a fix whose skill text is ~4.6k. The main conversation was 84–91% of the
weighted cost, and every subagent ran on Opus, including the built-in `Explore` agents used in
place of the plugin's `haiku` explorer.

This release attacks that cost from three sides. Runs warn before they start in an oversized
conversation and push heavy analysis to right-sized subagents. Once running, they keep tool output
out of the conversation, and every skill body now fits what Claude Code re-attaches after a
compaction. And measuring routing live turned up two bugs that made the model miss skills
entirely: seven skills — `feature`, `fix` and `module-create` among them — were absent from the
model's skill listing because their frontmatter was invalid YAML, and seven commands that share a
skill's name handed every orchestrator a one-line stub instead of the skill.

### Added

- **Context-budget hook (warn-only).** Starting a `/magento2-tools:…` command in a conversation
  above `MAGENTO2_TOOLS_CTX_WARN` tokens (default 200000; `0` disables) shows a one-line
  recommendation to `/clear` and re-run, and tells the skill the size. When one skill chains
  into another, only the skill is told. It never blocks, and it stays silent when it cannot
  measure the conversation.
- **`auto` execution mode**, the new default for `review`, `security`, `perf-audit`,
  `a11y-audit`, `marketplace` and `fix`. It behaves exactly like the old `inline` default until
  the hook reports the conversation over budget, then moves the analysis into fresh-context
  subagents. `"execution_mode": "auto"` is accepted in `.claude/m2.json`. `audit` still fans out.
- **`scripts/token-report.py`**, a developer tool that shows where a session's tokens went:
  main thread vs subagents, context percentiles, per-skill buckets, and Bash output by class.
- **Shared output-budget reference.** `context/references/output-budget.md` holds seven rules for
  what the heavy run skills read and print: locate then read a range, read specs once, summarize
  test and lint output first, send long output to a file, write files with the Write tool, read
  plugin files by section, and print browser-smoke summaries not page dumps. `feature`, `fix`,
  `remediate`, `upgrade`, `deploy`, `docs`, `lint`, `test-generate`, `review` and `audit` cite
  it. It changes how much is printed, never what is checked.
- **`VERBOSE=1` / `--verbose`** restores the per-item lines of the three scripts that are now
  quiet by default (see Changed). Warnings, errors and exit codes are the same in both modes.
- **`tests/test-skill-body-budget.sh`** fails any `SKILL.md` body over 18,000 characters and
  warns above 16,000.

### Changed

- **`reviewer` defaults to `sonnet` and stops at 80 turns.** Dispatchers pass `opus` for the
  Security and Architecture/API dimensions. `audit`'s Performance/operations dimension moves
  from the session model to `sonnet`. `explorer` stays on `haiku` and stops at 50 turns.
- **Every subagent dispatch passes an explicit `model`.** For Magento analysis, skills use the
  plugin's `explorer` and `reviewer`, not the built-in `Explore`/`general-purpose` agents, which
  inherit the session model.
- **Corrected guidance.** `feature` no longer claims the harness cannot pin a model; tiers take
  effect wherever a skill dispatches a subagent. `execution-modes.md` no longer calls inline
  runs token-frugal unconditionally: they are cheap only while the conversation is small.
- **Slimmer skills, so they survive compaction.** A very large skill body is at risk of being
  truncated when the conversation is compacted, which loses the tail of the skill mid-run. Phase
  detail moved verbatim into each skill's `references/`, and every `SKILL.md` body now stays
  under 18,000 characters; approval gates, blocking gates and the `feature` per-task completion
  protocol stay in `SKILL.md`. Body size, before to after: `feature` 56.2k to 17.4k,
  `module-create` 23.1k to 16.6k, `widget` 21.2k to 17.4k, `docs` 20.8k to 16.2k, `fix` 18.6k to
  17.6k characters.
- **Quiet-by-default scripts.** `module-create`'s `create-dirs.sh` and `verify-created.sh` and
  `feature`'s `smoke-baseline.sh` print a short summary instead of per-item lines (`create-dirs`
  49 to 2 lines on a sample module); `VERBOSE=1` or `--verbose` brings the old output back.
  `WARN`/`FAIL` lines still print, so an incomplete module still reports every problem.
- **`feature` multi-spec requests run one spec, then ask.** It runs the first spec, lists the
  rest, and after Phase 7B asks whether to continue in place or `/clear` and start the next
  one fresh (recommended, with the next `/magento2-tools:feature ...` command printed), since
  each feature adds roughly 150-300k tokens of context.
- **Skill descriptions trimmed to 500 characters or fewer.** 17 skills had descriptions over 500
  characters (16 over 600, plus `admin-form` at 585), and every description is listed to the
  model on every turn. Total description text across the 36 skills: ~21.3k to ~16.2k characters.
  The sibling discriminators are kept, and `review` now points to `audit` for release audits;
  `fix` deploys only when authorized. `tests/test-frontmatter-yaml.sh` (see Fixed) also fails a
  description over 600 characters and warns above 500.

### Fixed

- **Seven skills were missing from the model's skill listing.** `debug`, `feature`, `fix`,
  `module-create`, `remediate`, `upgrade` and `widget` had invalid YAML frontmatter, so requests
  were never routed to them by description; `review`'s description parsed as a mapping instead
  of text. New `tests/test-frontmatter-yaml.sh` fails any `SKILL.md` whose frontmatter does not
  parse or whose `description` is not a string.
- **Commands no longer shadow the skill of the same name.** Model-invocable commands named
  `audit`, `context`, `docs`, `i18n`, `review`, `security` and `triage` made the Skill tool load
  the one-line command stub instead of the skill, so orchestrators delegating to `review` or
  `docs` never received the skill. Every command except `scaffold` is now user-only
  (`disable-model-invocation: true`); you still type `/magento2-tools:<name>`. The alias
  commands `perf`, `snapshot` and `test` no longer duplicate their skills in the listing.

## [2.3.0] — 2026-09-17 — An audit that tells you who fixes each finding

The findings family could produce reports but nothing could consume them. `audit` emitted a
schema-versioned document with `file:line` evidence, a `recommendation` and a `verification`
string for every finding — and routing that work to the skill that owns it was prose in two
SKILL.md files that had already drifted apart. Between them they named 8 of 34 skills, so
anything they did not mention was funnelled to `fix` or `feature`. This release adds the
consume half: triage decides, remediate executes, and `audit --compare` proves it closed.

### Added

- **`triage` 1.0.0 — read-only: a findings document becomes an approvable remediation plan.**
  Fingerprints each finding, applies the project's waivers, gates on `confidence`, routes each
  one through the shared matrix, and groups the work into dependency-ordered batches. Emits
  `outputKind=remediation` (Markdown + JSON + SARIF) with four separately-readable buckets:
  `batches` (the work), `verify_first` (low-confidence — never auto-patched), `waived` (shown
  with reason and author, never silently dropped) and `unrouted` (reported, never guessed).
  Accepts a findings JSON, a directory of them, or a SARIF log including foreign CI output.
- **`remediate` 1.0.0 — executes a triaged plan through the owning skills.** One approval per
  **batch**, never per finding; a commit per finding carrying a `Closes-Finding` trailer; a
  closure diff at the end. `gate: manual` items are listed and never executed — deleting a
  leaked credential from the code does not un-leak it, so rotation stays a human action.
- **`context/references/fix-routing.md` — fix routing is now a contract, not prose.** One
  machine-readable matrix (96 rows) keyed on the category vocabulary `findings-schema.md`
  already defines, resolved by `context/scripts/route-finding.sh`. It reaches the specialists
  the prose tables never did: `security/preference-collision` → `extension-point`,
  `security/graphql-auth` → `graphql`, `security/cve` → `upgrade`, `perf-audit/plugin-hotpath`
  → `extension-point`, `perf-audit/indexer` → `indexer`, `perf-audit/cron-batch` →
  `cli-command`, all of `a11y-audit` → `frontend`, all of `breeze-compat` → `breeze-adapt`,
  `marketplace/documentation` → `docs`. `lint/surface` routes by SI rule id.
  `tests/test-fix-routing-matrix.sh` derives its expectations from the schema, so a category
  added there without an owner now fails the build instead of becoming unroutable at runtime.
- **`fix` 1.2.1 → 1.3.0 — `--from-finding=<report.json>#<id>`.** Takes an already-diagnosed
  finding instead of interviewing the user and demanding a live reproduction a static finding
  cannot have. It skips the interrogation, not the discipline: TDD, minimal change and the
  mandatory regression test all still apply.
- **`audit` 1.0.0 → 1.1.0 — `--compare=<baseline.json>`.** Re-runs and diffs by fingerprint into
  `closed` / `still_open` / `waived` / `regressed` / `skipped`, with `verdict_delta` and
  `score_delta`. `regressed` is the class nothing caught before: a finding the remediation
  itself introduced.
- **Waivers — `{output_root}/findings/waivers.yml`.** The one file the user writes and the
  toolkit reads. Suppressions expire loudly, a waiver matching nothing is reported stale, and
  `triage` warns when the file is gitignored, because suppressions that are not committed
  silently reset.

### Changed

- **`context` 1.14.0 → 1.15.0; findings schema 1.0 → 1.1.** Every finding now carries a
  `fingerprint` — sha256 over producer/category/subcategory/title/file/normalized-snippet,
  deliberately excluding the line number and run date. `finding.id` is regenerated per run and
  evidence lines move on the first patch, so neither could carry a waiver or a closure verdict
  forward. Adds the `remediation` and `closure` output kinds. Consumers of 1.0 documents
  tolerate a missing fingerprint by computing it.
- **`emit-sarif.sh` writes `partialFingerprints`.** SARIF's own mechanism for cross-run
  identity. Without it a waiver written against a JSON report silently failed to match the same
  finding seen in SARIF, because the evidence snippet — a fingerprint input — is not
  representable in SARIF.
- **`review` and `audit` delegate their Fix Routing sections** to the shared matrix instead of
  restating it, per the repo's never-copy-a-shared-reference convention.

### Fixed

- **`audit --compare` could report "everything closed" on a pre-1.1 baseline.** The closure diff
  indexed only findings that already carried a fingerprint, so a schema-1.0 document looked like
  zero findings and every one of them read as resolved — the exact false-pass class 2.2.0 was
  about, in the script whose job is proving closure. Identity is now recomputed for findings
  that lack it, and anything still unidentifiable is recorded in `scanner_errors` rather than
  dropped. Found by the Copilot review on #70.
- **`findings-lib.sh::_sha256` returned an empty digest** on a host with neither `sha256sum` nor
  `shasum`, which downstream reads as "no identity". It now fails loudly.
- **The fingerprint normalizer stripped trailing whitespace before trailing separators**, so
  removing a trailing `;` orphaned the space before it and `'execute()  ;'` and `'execute()'`
  hashed differently — defeating the one property the fingerprint exists to have. The Python
  twin in the emitter had the identical defect.

## [2.2.0] — 2026-09-16 — A gate that checked nothing no longer reports a pass

Seven skill scripts could exit 0 having skipped the work they report on. Six surfaced in one
`feature` run on a Magento 2.4.9 / PHP 8.5 Docker project; the seventh was found by sweeping for
the same defect class. Each was re-confirmed with a minimal reproduction and is now pinned by a test
that fails on 2.1.0.

### Fixed

- **`deploy` 1.4.1 → 1.5.0 — a Docker deploy plan ran only its first step and reported success.**
  `execute-plan.sh` read the plan on stdin, and every step inherited that stdin.
  `docker compose exec -T` — the default `{ctx.runner}` for Docker projects — reads stdin, so the
  first runner step drained the remaining plan lines, the loop hit EOF, and the script printed
  `completed 1 steps` with exit 0. A plan of `module:status` → `cache:flush` → `indexer:status`
  ran `module:status` alone; a `setup:upgrade` after it would have been skipped the same way. Each
  step now runs with stdin from `/dev/null`.
- **`lint` 1.4.0 → 1.4.1 — PHPCS and PHPMD scanned 0 files in a Docker runner and reported a clean
  module.** The exclude list was free-floating globs (`*/vendor/*,*/generated/*,*/var/*,*/pub/static/*`).
  PHP_CodeSniffer runs `--ignore` as an unanchored regex over each file's realpath, and pdepend
  matches PHPMD's `--exclude` against the realpath too, so `*/var/*` matched every file under the
  image's `/var/www/magento` install root and `*/vendor/*` every file of a Composer-installed
  module. Measured in the container: phpcs scanned 0 files, and 23 once the excludes were anchored.
  They are now anchored at the target's realpath as the runner sees it, by a new
  `scripts/exclude-lib.sh` that `apply-fixes.sh` shares — `phpcbf` uses the same `--ignore`
  handling. Three more changes keep a degraded pass from reading as clean:
  - PHPMD's report is parsed past the `Deprecated: Non-canonical cast (integer) …` notices PHP 8.5
    prints on stdout under its built-in `display_errors=1`. Before, the whole pass survived only as
    one `scanner_errors` line.
  - A phpcs report listing 0 files, for a target that has PHP files, now writes a `scanner_errors`
    entry and marks phpcs `degraded`.
  - The quality document's `tools` map is populated — `executed`, `unavailable`, `skipped` or
    `degraded` per scanner. It was always `{}`.
- **`review` 2.4.0 → 2.4.1 — diff mode could not see uncommitted work, and stopped with "nothing to
  review".** `diff-scope.sh` compared `<ref>...HEAD`, commits only, so modified and untracked files
  were invisible — the exact state `feature` runs its `R*` reviews in, with per-task commits off by
  default. It now diffs the working tree against the merge base and adds untracked, non-ignored
  files; on a clean tree the list is unchanged. `references/diff-mode.md` §Detection Rules updated.
- **`deploy` — a Composer-installed module could not pass preflight, so it could not pass `release`
  validation either.** `preflight.sh` looked for the supplied modules only under `app/code`, so a
  module in `vendor/<vendor>/<package>` — or a `dev-packages/<package>` working copy — failed
  `module-registration` and `dependency-graph` as missing. Fixing that exposed a second gap in the
  same graph: a `<sequence>` target outside `app/code` counted as present only if `composer.lock`
  carried `extra.magento.module-name`, or a package was named exactly `vendor/modulename`. So a
  dependency on `Acme_FileAttachment` — shipped as `acme/module-file-attachment` — failed while it
  sat installed and enabled. Modules now resolve by the name their `etc/module.xml` declares, from
  `app/code`, then `vendor/`, then `dev-packages/`, and the check note records the source. A package
  that merely `<sequence>`s a module is not mistaken for it. On the project that surfaced this,
  preflight went from `passed: false` to `passed: true`.
- **`deploy` — smoke HTTP checks failed on healthy local stacks.** On a connection failure curl has
  already printed `000`, so `|| echo 000` made the status `000000`, which matched no case: an
  unreachable GraphQL endpoint read `fail` instead of `skipped`. Self-signed local HTTPS failed every
  check, and the admin was probed only at `/admin/`. `smoke.sh` now records a single status, skips
  certificate verification for `localhost`, `*.localhost`, `*.test` and loopback (or anywhere with
  `SMOKE_CURL_INSECURE=1`), and probes `ADMIN_PATH`, then `app/etc/env.php` `backend.frontName`. A
  404 on a guessed `/admin/` is `skipped`, not `fail`.
- **`docs` 1.4.0 → 1.4.1 — `extract-surface.sh` printed a surface path its own EXIT trap had
  already deleted.** With `SURFACE_FILE` unset — the documented default — the file was written
  inside a trap-cleaned temp dir, so Phase 2 had no surface JSON to present. It is now created
  outside it, and the caller owns it. `lint`'s `run-analysis.sh` and `surface-invariants.sh` had the
  same default-path defect — latent, because `build-findings.sh` always passes a path — and are
  fixed the same way.
- **`module-create` 1.10.2 → 1.10.3 — `verify-created.sh` syntax-checked one PHP file under Docker
  and reported every file passing.** Its lint loop is fed by `find` on stdin, and
  `docker compose exec -T … php -l` drained it: the same defect as `execute-plan.sh`.

## [2.1.0] — 2026-09-04 — CMS widgets are a scaffold, not a copy-paste from a blog post

### Added

- **New skill `widget`** (34th) — scaffolds a CMS widget onto an **existing** module:
  `etc/widget.xml` (parameters, `<containers>`, `template` options), the `Magento_Widget`
  `<sequence>` + bounded `composer.json` requirement, a `BlockInterface` block with typed
  parameter accessors and a parameter-aware `getCacheKeyInfo()`, a theme-neutral `.phtml`,
  and unit + integration tests. Test-first like the other generators: the unit test runs on
  a mocked `Template\Context` (no Magento bootstrap) and pins defaults, string coercion and
  cache-key variance (asserting the appended tail of `getCacheKeyInfo()` exactly, since a bare
  containment check can be satisfied by the parent's own entries); the integration test asserts the merged widget config and a frontend
  render, or skips with its exact reason.
  What it bakes in is the set of widget contracts that fail **silently**: a block without
  `BlockInterface` renders as an empty string with no error; every parameter arrives as a
  string, so `"0"` from a Yes/No select is truthy; blank parameters are dropped from the
  saved instance, so `<value>` is a form seed and never a runtime default; the inherited
  `getCacheKeyInfo()` ignores parameters, so two instances share one cached fragment the
  moment `cache_lifetime` is set anywhere; and each `<container>/<template value>` must
  equal an `<option name>` of the `template` parameter or that container's template dropdown
  is empty. Three references carry the rest — `widget-anatomy.md` (structure, the three
  entry points and how parameters travel each one, the schema-validation catalog recipe),
  `parameter-types.md` (the `xsi:type` matrix and each type's runtime shape), and
  `pitfalls.md` (17 entries).
  Routed from `/magento2-tools:scaffold`; `frontend` now defers CMS widgets to it and keeps
  jQuery-UI/Breeze JS `$.widget` work (`frontend` 1.0.5 → 1.0.6, description only).

### Fixed

- **`feature` 2.15.1 → 2.15.2 — Phase 6B reported "no headless browser backend available"
  on machines where the browser worked.** `smoke-browser.mjs` resolved `playwright` /
  `puppeteer` with a bare dynamic `import()`, which resolves relative to the *script's* own
  directory inside the plugin checkout — never the project's `node_modules`. The probe now
  falls back to a `createRequire()` lookup walking up from the invocation cwd, and unwraps
  the CommonJS `.default` those packages present when imported dynamically (the shape that
  surfaced as "Cannot read properties of undefined (reading 'launch')" rather than as a
  resolution failure). A module that resolves but carries no browser API is now rejected, so
  the honest exit 78 is still reachable.
- **`feature` — smoke suites failed every navigation against local stacks on a self-signed
  certificate** (`ERR_CERT_AUTHORITY_INVALID`). Both backends now accept insecure certs:
  `ignoreHTTPSErrors` on the Playwright context, and `ignoreHTTPSErrors` +
  `acceptInsecureCerts` (Puppeteer renamed it in v22) at Puppeteer launch.
- **`feature` — the login steps clicked the wrong button, on both admin and storefront.** A CSS
  selector list is not a priority list: Playwright and Puppeteer resolve `"a, b, c"` to the first
  match in *document* order, so a generic fallback higher up the page beats the specific selector
  meant to win. On a Luma storefront the header search box is `<button type="submit">` and
  precedes every form, so the customer login/register steps submitted the **search** form and
  reported success having done nothing. Admin was worse: `Magento_Backend`'s
  `admin/login_buttons.phtml` renders `<button class="action-login action-primary">` with **no
  `type` attribute**, and `button[type="submit"]` matches the attribute rather than the HTML
  default — so it never matched the admin submit at all. All three steps now go through a
  `clickFirst()` helper that tries form-scoped selectors one at a time in real priority order and
  throws naming every selector it tried rather than clicking something arbitrary.

### Changed

- Contract tests extended for the new skill: `test-template-php-lint.sh` now lints `.phtml`
  templates as well as `.php` (widget templates are PHP), `test-template-urn.sh` learns the
  `Magento_Widget` `widget.xsd` / `types.xsd` URNs, and the widget tokens
  (`{WidgetName}`, `{widget_id}`, `{WidgetLabel}`) are registered in `placeholder-schema.md`
  with substitutions in both template-lint tests. `test-source-of-truth-rollout.sh` reports
  its generator count from the list instead of a hard-coded 18.

## [2.0.0] — 2026-08-27 — live security sources, one findings engine, short names

The 1.x line accumulated three kinds of weight this release removes. A hand-curated CVE
registry (196 KB of YAML, a private parser, a refresh pipeline, and 28 tests guarding
them) that was stale the day after every release. Six divergent copies of the same
findings-assembly script. And a `magento2-` prefix repeated in every skill name inside a
plugin that is already namespaced — `magento2-tools:magento2-security-audit` said
"magento2" three times.

**Breaking:** skill names changed (mapping below), so any notes, scripts, or muscle
memory referencing `magento2-tools:magento2-*` skills need the new names. Slash-command
names are unchanged (`/magento2-tools:review` still works exactly as before), and one
command was added (`/magento2-tools:docs`). Emitted artifacts now stamp the new skill
names in `skill` / `skillVersions`.

### Removed — the shipped CVE subsystem

- `magento-cve-data.yaml`, `cve-extract.yaml`, `magento-cve-database.md`, `cve-scan.sh`,
  `refresh-cve-data.py`, `cve_parser.py`, `cve_transforms.py`, `cve_data_lint.py`,
  `inject-cve-status.sh`, and the 28 `test-cve-*` contract tests. No advisory data
  ships with the plugin any more.
- Replaced by `security/scripts/advisory-scan.sh`: a **live** `composer audit`
  (Packagist + FriendsOfPHP advisory DB) plus Adobe's own `vendor/bin/patch-status`
  verdicts ("is APSB-XX applied?" — `VULNERABLE` becomes a finding). Both sources
  degrade loudly: an offline run records "dependency advisories were NOT checked" in
  `scanner_errors` instead of silently passing. Trade-off stated plainly: results are
  always current when online; offline runs cover secrets/EQP/patterns only (the 1.x
  registry worked offline but was stale by design).
- The `magento_core_cve_status` JSON block is gone (it described the registry's
  staleness; there is no registry to be stale).

### Changed — one findings engine

- The six per-skill `build-findings.sh` copies (96–154 lines each, all divergent) are
  now thin wrappers over one shared engine,
  `context/scripts/findings-lib.sh` — scanner execution with JSON validation,
  per-scanner stderr capture into `scanner_errors`, findings merge, and the emit
  hand-off live in exactly one place. Fixed along the way: a stdin/heredoc collision
  that made every builder emit `scanner_errors: []` unconditionally.

### Changed — skill names (the full mapping)

| 1.x | 2.0 | | 1.x | 2.0 |
|---|---|---|---|---|
| magento2-context | `context` | | magento2-audit | `audit` |
| magento2-module-create | `module-create` | | magento2-module-review | `review` |
| magento2-feature-implement | `feature` | | magento2-security-audit | `security` |
| magento2-bug-fix | `fix` | | magento2-performance-audit | `perf-audit` |
| magento2-static-analysis | `lint` | | magento2-accessibility-audit | `a11y-audit` |
| magento2-test-generate | `test-generate` | | magento2-marketplace-prep | `marketplace` |
| magento2-debug | `debug` | | magento2-module-upgrade | `upgrade` |
| magento2-deploy | `deploy` | | magento2-docs-generate | `docs` |
| magento2-release | `release` | | magento2-i18n | `i18n` |
| magento2-extension-point | `extension-point` | | magento2-cli-command | `cli-command` |
| magento2-system-config | `system-config` | | magento2-eav-attribute | `eav-attribute` |
| magento2-message-queue | `message-queue` | | magento2-graphql-create | `graphql` |
| magento2-webapi-create | `webapi` | | magento2-indexer | `indexer` |
| magento2-adminhtml-form | `admin-form` | | magento2-adminhtml-listing | `admin-listing` |
| magento2-frontend-create | `frontend` | | magento2-data-migration | `data-migration` |
| magento2-breeze-child-theme | `breeze-theme` | | magento2-breeze-module-adapt | `breeze-adapt` |
| magento2-breeze-compat-audit | `breeze-compat` | | | |

Agents: `magento2-explorer` → `explorer`, `magento2-reviewer` → `reviewer`.
Cross-skill references inside skill descriptions now use the namespaced form
(`magento2-tools:review`) so routing guards stay unambiguous. The context cache moved
to `.claude/.cache/context.json` (the old file is simply orphaned and regenerated).

### Added — user-selectable execution modes

- Every audit/RCA-family command accepts `--agents` / `--inline`, with a per-project
  default via `"execution_mode"` in `.claude/m2.json` — the plugin's own override file,
  alongside `magento_root` / `php_container`. `agents` fans analysis out to the read-only
  `reviewer` / `explorer` subagents in parallel; `inline` runs the same steps sequentially
  in the conversation. Skill defaults preserve 1.x behaviour (`audit` fans out, everything
  else is inline). Approval gates never delegate.
  Contract: `context/references/execution-modes.md`.
- `context` resolves it: `execution_mode` is a top-level context field with an entry in
  `resolution_source`, so the seven consumers read `{ctx.execution_mode}` from the Phase 0
  document instead of each parsing a file. `m2.json` is already in the cache key, so
  editing the mode busts the context cache. A value that is neither `agents` nor `inline`
  resolves to `null` with the reason recorded — an unrecognised mode is an honest gap,
  never a silently invented execution shape. It is deliberately **not** read from Claude
  Code's `.claude/settings.json`: this plugin never parses that file, and Claude Code
  accepts unknown keys there silently, so a setting placed there would do nothing with no
  error to say so.
- `/magento2-tools:docs` — the docs skill existed without a command.

### Changed — generated registries instead of hand-maintained tables

- Skill versions live in each `SKILL.md` frontmatter; the registry table is generated
  (`context/scripts/gen-versions.sh`), and the 725-line hand-written per-skill
  changelog inside `skill-versioning.md` is gone — this file is the durable record.
- The README command table is generated from `commands/*.md`
  (`context/scripts/gen-routing.sh`); freshness is contract-tested, and the shared
  `SKILL_VERSIONS_JSON` stamp reads the context version from frontmatter at run time
  instead of six hardcoded copies.

### Tests

28 CVE tests removed with their subsystem; added `test-advisory-scan.sh` (7 scenarios:
offline, stubbed advisories incl. the null-`cve` GHSA case, invalid JSON, patch-status
verdicts/opt-out/broken/absent), `test-security-no-shipped-data.sh` (end-to-end offline
degradation), `test-findings-lib-single-engine.sh`, `test-version-table-generated.sh`,
`test-routing-generated.sh`, and `test-execution-modes.sh`.

- `test-context-execution-mode.sh` (new): the resolver contract — absent file, absent
  key, both valid modes, an unknown mode, a non-string value, `resolution_source`
  attribution, cache-busting on edit, and a guard that no skill regrows a
  `settings.json` read path.
- `test-execution-modes.sh` extended: the canon must show the literal `.claude/m2.json`
  shape — a dotted key name alone leaves a reader guessing between nested and flat — and
  the resolver must emit the field.

Suite: 76 tests, all green.

### Documentation — `docs/` rewritten for 2.0

The six guides under `docs/` were written against 1.x names and 1.x architecture. All of
it now matches what ships.

- **Names.** Every 1.x skill name (`feature-implement`, `module-review`,
  `performance-audit`, `security-audit`, `accessibility-audit`, `module-upgrade`,
  `frontend-create`) is gone from the guides, along with the invocation template
  `magento2-tools:magento2-<skill>`, which resolves to nothing under the new naming.
  `.docs/bug-fixes/` and the `[bug-fix]` commit prefix are deliberately unchanged — those
  are real identifiers, not stale names.
- **Ownership.** The shared findings emitters moved to `context` in this release;
  `flows-and-scenarios.md` had them attributed to `review`, contradicting its own
  architecture section two paragraphs earlier.
- **The README dependency graph is rebuilt** from each skill's Related-Skills table, and
  now states what an edge means. Three edges had been wrong in either direction:
  `deploy ──► upgrade, release` was backwards (that is deploy's *caller* table), and
  `perf-audit ──► review, security` and `security ──► review` were not delegation at all.
  `feature`'s list named two skills it does not invoke and omitted seven it does. Fix
  routing — a findings hand-off, not an invocation — is now listed separately instead of
  being drawn as a dependency.
- **Newly documented:** execution modes, `--docs-root` / `DOCS_ROOT`, the `audit` skill's
  workflow recipe and its place in the architecture as `feature`'s inspect-counterpart,
  `MAGENTO2_DEPLOY_NON_INTERACTIVE`, `M2_SMOKE_ADMIN_USER` / `M2_SMOKE_ADMIN_PASS`, and
  the `Smoke admin user:` hint — including why there is deliberately no password
  equivalent (`CLAUDE.md` is a committed file).
- **The artifact map is complete**, having been missing `quality/`, `marketplace/`,
  `accessibility/`, `breeze-compat/`, `docs-generated/`, `spikes/`, and the seven
  generator run-report directories.

## [1.33.0] — 2026-08-21 — the REST surface was described only in prose

A module with `etc/webapi.xml` got exactly one API artifact out of `magento2-docs-generate`:
`docs/api-reference.md` — prose, for humans. There was nothing a machine could read, so an
integrator could not import the surface into a client, stand up a mock server, or write a
contract test against it. Magento's own generated description is not a substitute: it is
Swagger 2.0 (no `oneOf`, no meaningful `securitySchemes`, no error model), it needs a running
and authenticated instance so it can neither ship inside the module nor run in the published
module's CI, and it is fragile — a single bare `array` type hint anywhere in a reachable type
graph makes `Magento\Framework\Reflection\TypeProcessor` refuse, and `GET /rest/<store>/schema`
then returns HTTP 500 for *every* service on the installation, not just the offending module.

The skill was already extracting everything needed. It just rendered it only as Markdown.

### Added

- **`magento2-docs-generate` (1.3.1 → 1.4.0) — machine-readable API description artifacts.**
  For a module with a non-empty REST surface, the skill now also writes, under
  `{module}/docs/api/`: `openapi.yaml` (OpenAPI 3.1), `{slug}.http` for the JetBrains HTTP
  Client plus a public `http-client.env.json`, and `postman/{slug}.postman_collection.json` +
  `postman/{slug}.postman_environment.json` (Collection v2.1). All are generated from the same
  static extraction — **no running instance, no network, no credentials**. The new
  `scripts/emit-api-artifacts.sh` owns the rendering rather than the model, because the output
  has to be **byte-identical across runs** to be reviewable in a PR; the Postman collection id
  is a UUIDv5 derived from `{Vendor}_{Module}` for the same reason.
- **Richer REST extraction** in `scripts/extract-surface.sh`, feeding the above:
  `url_template` (`:id` → `{id}`), typed `path_params`, `auth_kind` + `acl_resources`,
  `is_search_criteria`, `request_param`, and a `_type_to_schema()` walker producing
  `request_schema` / `response_schema` — JSON Schema **types** alongside the existing
  placeholder **values**, which a generator cannot use.
- **`array` typed by a docblock now survives the walk.** Magento's own SearchResults idiom is a
  native `array` hint plus `@return Foo[]`; both walkers read the docblock in that case, so a
  `getList` response is `{type: array, items: {…}}` instead of an opaque `{}`.
- **Bare-`array` preflight** (`rest_warnings`) — a breadth-first scan of the `Api/` graph
  reachable from the routes, reporting every genuinely untyped `array`/`mixed` by file and
  line, with the store-wide HTTP 500 consequence spelled out. It is a warning, not a stop: the
  spec is still useful and the property degrades to `{}`. Nothing else in the toolchain
  reported this.
- **A nine-assertion secret/privacy gate** at Phase 4, enforced by the emitter and blocking per
  file: credential literals, JWT shapes, AWS keys and presigned-URL signatures, non-empty
  secret-named variables, concrete hostnames, Postman's personal-identifier export keys, the
  private env file, the lowercase `api/` directory, and the structural rule that examples may
  derive only from schema types. A blocked artifact is withheld and reported; the clean ones
  still ship, and the run exits `2`.
- **`references/search-criteria-params.md`** — the fixed query-parameter set substituted for a
  `SearchCriteriaInterface` route parameter. The DTO walker resolves module-locally by design,
  so that parameter would otherwise degrade to a `string` request body that does not exist.
  Declared once under `components/parameters` and `$ref`-ed, not repeated per operation.
- **Seven contract tests** (`tests/test-docs-generate-{openapi,auth-mapping,searchcriteria,secret-gate,no-lowercase-api-dir,postman-privacy,bare-array-warning}.sh`)
  and `tests/lib/yaml_subset.py`, a YAML reader that shares no code with the emitter so the
  tests verify what was actually written.

### Changed

- **Behaviour change — new files appear by default.** `--docs` accepts `openapi`,
  `http-client` and `postman` alongside the Markdown values, and the default is unchanged in
  spirit (*produce every applicable doc*). A user re-running the skill on a module with REST
  routes will therefore see new untracked files under `{module}/docs/api/`.
- **`magento2-docs-generate`'s Core Rule is now *Never modifies source*, not *Markdown only*.**
  YAML, JSON and `.http` are written, so the old rule was false as stated. The blast radius is
  bounded the other way instead — by *where* rather than by extension: nothing outside
  `{module}/docs/`, `{module}/README.md`, `{module}/CHANGELOG.md` and
  `{output_root}/docs-generated/`, and never a `.php`/`.xml`/`.phtml`/`.less`/`.js`/`.graphqls`
  file. The skill frontmatter no longer claims it "writes Markdown only".

### Notes

- Output nests under `{module}/docs/api/` and **never** `{module}/api/`. Every module with a
  REST surface already has `{module}/Api/`, and on a case-insensitive filesystem — macOS by
  default, Windows, any unpacked `.zip` — those are the same directory; creating one corrupts
  the PSR-4 tree and breaks autoloading for the whole module. The emitter refuses such an
  output directory outright.
- `docs/api/http-client.private.env.json` is never generated. It is where the JetBrains client
  stores your bearer token and it sits beside the `.http` file rather than inside `.idea/`, so
  a stock `.gitignore` does not cover it. The run report emits adding it to the module
  `.gitignore` as a required follow-up.
- GraphQL gets no derivative artifact: `etc/schema.graphqls` is already machine-readable and
  already checked in.
- The `webapi.xml` ↔ `openapi.yaml` parity contract is specified here but the PHPUnit test that
  asserts it belongs to `magento2-test-generate` — it is a `.php` file, which this skill may
  not write.

## [1.32.1] — 2026-08-14 — guides shipped their encoding undeclared

The developer and user guides are written as UTF-8 and are read straight off disk over `file://`,
where no HTTP `Content-Type` header exists to say so. Nothing in the skill required a
`<meta charset>`, so whether one appeared was down to whoever authored the file. Where it was
missing the browser fell back to sniffing, picked windows-1252, and rendered every multi-byte
character as mojibake — an em dash as `â€”`, an arrow as `â†’`, an ellipsis as `â€¦`. The output
reads as a corrupt file, which sends you looking at the bytes; they are valid UTF-8 and always were,
and only the declaration was ever missing.

### Fixed

- **`magento2-feature-implement` (2.15.0 → 2.15.1)** — every HTML file the skill writes into a
  feature folder must now open with `<meta charset="utf-8">`. Stated in the *Guides and user docs
  are HTML* Core Rule, explained with the failure mode in `references/documentation-guide.md`, and
  added to the Phase 7A completeness checklist so it is gated rather than merely documented. The
  reference is explicit that the fix is to add the meta and never to re-encode the file, and that
  the rule does **not** extend to captured responses under `smoke/raw/` or `artifacts/`, which are
  evidence and must stay byte-identical to what was served.

## [1.32.0] — 2026-08-05 — smoke tests assumed a browser was there

Phase 6B's admin and storefront suites (S3–S7) were driven by a headless browser, and when none
was found they were **skipped**. On a CI runner or a sandboxed session — the common case — that
left zero signal on the admin and the storefront while the run still reported a pass. Nothing
told a run to prefer `curl` for REST either, so an agent with browser-automation MCP servers
attached could reach for one and observe a login redirect where it needed to observe a `401`.
And a user who typed "do not use browser" was simply ignored.

### Added

- **Runtime test tooling policy** (`magento2-context/references/runtime-test-tooling.md`) — REST
  and GraphQL testing always uses `curl`, with no override; admin and storefront smoke uses a
  headless browser only, never a headed one and never a browser-automation MCP server; browsers
  are never assumed to be installed. An explicit user directive ("do not use browser", "use
  curl"), a `--no-browser` / `--curl-only` flag, `CLAUDE.md`'s `Smoke browser: off`, or
  `MAGENTO2_SMOKE_NO_BROWSER=1` all force curl-only testing, in that precedence order. The
  resolved `browser_policy` is deliberately **not** cached: the context cache is keyed on
  `composer.lock`, so a prompt-scoped directive persisted there would leak into unrelated runs.
- **`magento2-context` 1.12.0 → 1.13.0** — new `tools.curl` and `tools.headless_browser` probes,
  so browser availability is resolved once instead of re-derived per skill. `null` is a
  first-class, expected value.
- `tests/test-runtime-test-tooling.sh` — guards the policy's five rules, the six-row precedence
  ladder, each consumer's pointer, the "no longer skips S3–S7" regression, and the
  probe/driver backend equivalence below.

### Changed

- **`magento2-feature-implement` 2.14.1 → 2.15.0** — Phase 6B no longer skips the admin and
  storefront suites when no headless browser is available. It runs a degraded `curl` reachability
  tier (admin returns 302-to-login, each feature-owned route returns non-5xx plus an optional
  marker grep) and emits a **mandatory Medium coverage finding** naming exactly what was not
  checked. A 5xx stays Critical — the tier is degraded in coverage, not in severity. Authenticated
  admin screens are reported as *not covered* rather than faked: Magento 2.4 requires a form key
  and mandatory 2FA, so a scripted `curl` login would fail for environmental reasons and misreport
  as a product defect.
- **`magento2-deploy` 1.4.0 → 1.4.1** — deploy smoke stays `curl`/CLI and never escalates to a
  browser; rendering is Phase 6B's job, not the deploy gate's.
- **`magento2-bug-fix` 1.2.0 → 1.2.1** — frontend reproduction drives a headless browser only.
  Under `curl-only` it records the manual repro recipe and marks the JS-level reproduction
  unverified, instead of fabricating a "reproduced".
- **`magento2-accessibility-audit` 1.1.0 → 1.1.1** — the opt-in pa11y runtime pass gains a fourth
  precondition: `browser_policy` must be `auto`.

### Fixed

- **A bare Chrome binary is no longer mistaken for a browser backend.** `smoke-browser.mjs` can
  drive only Playwright or Puppeteer — its raw-CDP rung was deleted in an earlier release because
  it fake-passed every suite — but both `smoke-runner.md` ("`google-chrome` is the
  lowest-common-denominator fallback") and the driver's own header comment still advertised that
  rung, and a dead `kind: "cdp"` branch made the code read as though a Chrome binary sufficed. A
  machine with Chrome but no Playwright/Puppeteer would resolve `browser_policy` to `auto`,
  suppress the mandatory degraded-coverage finding, and run the curl tier while the report claimed
  full coverage. `tools.headless_browser` now reports `playwright`, `puppeteer`, or `null` and
  nothing else, the dead branch is gone, and the stale docs are corrected.
- **The probe now mirrors the driver exactly.** `smoke-browser.mjs` requires both that
  `npx <tool> --version` succeeds *and* that the module is importable. A globally-resolvable
  `playwright` CLI with no importable module — what an MCP server install leaves behind — was
  reported as an available backend the driver then refused at exit `78`. The probe checks both.
- **The degraded-coverage finding is gated on the curl tier having run**, not on
  `browser_policy == curl-only`. If the policy resolves to `auto` but the driver exits `78`
  anyway, the finding is still mandatory, so a probe that errs optimistically cannot buy back a
  full-coverage claim.

## [1.31.3] — 2026-08-04 — feature-implement stopped between tasks and waited to be told to continue

A `magento2-feature-implement` run halted after a task finished — plan approved, work correct,
checkbox flipped — and handed back to the user, who had to type "continue" to get the next task
started. It looked arbitrary because it was: nothing in the run had actually gone wrong.

The skill declared its stopping points positively (`Wait for explicit approval` at the Phase 2
blueprint gate and the Phase 4 plan gate) but never stated the negative for Phase 5. The one place
that spoke to task boundaries pushed the wrong way: the **Per-task completion protocol** closed
with `Do not begin the next task until plan.md shows [x]` — an ordering constraint on the
bookkeeping, phrased as a prohibition, sitting exactly where a task ends. Read at execution time
that is a stop signal. `plan.md` being introduced as "the single source of truth for resuming
interrupted runs" reinforced it: if resuming is a first-class feature, interrupting looks routine.

### Fixed

- **`magento2-feature-implement` 2.14.0 → 2.14.1 — Phases 5-7 now run without checking in.** Adds a
  **Continuous execution** Core Rule: once the Phase 4 plan gate is passed, the run goes to
  completion in one uninterrupted stretch. *Do not pause to check in with the user between tasks —
  "Should I continue?" prompts and progress summaries waste their time; the user approved the plan,
  so execute it.* Finishing a task is explicitly **not** a stopping point: flipping the `[x]` and
  making the commit are the cue to start the next task in the same turn. Phase boundaries roll
  through too (last Phase 5 task → Phase 6 → Phase 7), no asking.

  The rule names the **only** sanctioned stops after the plan gate, so the closed list is stated
  rather than inferred: a blocking ambiguity no reasonable assumption can resolve (per **Ask
  once**); an input the run cannot obtain itself, e.g. a smoke admin credential; the 5-iteration
  smoke cap in Phase 6B; and Phase 7B delivered. Anything else — a mid-run status recap, waiting
  for "continue" — is called out as a defect in the run, not politeness.

  The two supporting edits close the paths that produced the stop. The Per-task completion
  protocol's step 4 now says in-line that it is an *ordering* constraint on steps 1-3, not a pause,
  and gains a **step 5** that makes continuation an instruction rather than an inference —
  *immediately begin the next unchecked task, same turn, no progress summary* — so every task type
  ends in "start the next one" instead of ending in bookkeeping. And the `plan.md` preamble is
  scoped to **externally** interrupted runs: it is not a licence to interrupt the run yourself.

  No new phase/gate/mode/task-type; the Phase 2 and Phase 4 approval gates are untouched.

## [1.31.2] — 2026-08-03 — CVE-2026-47994 claimed an edition it cannot affect

The last false positive from the Mage-OS audit. `CVE-2026-47994` declared both `commerce` and
`open-source` ranges while Adobe publishes **only `-EE` patch files** for it. On every Open
Source and Mage-OS store that produced a permanent **unclearable High**: the record matched on
version, and its `detect` file lives in `module-customer-custom-attributes` — a Commerce-only
module that simply is not installed — so `patch_state()` returned `PATCH_UNKNOWN` forever.

Narrowed to `commerce` on four independent Adobe-sourced signals:

1. **Adobe's patch registry lists it under `-EE` patches only.** That registry demonstrably
   distinguishes: of APSB26-73's advisories, 7 are CE-only, 3 are CE+EE, 2 are B2B, and this is
   the *sole* EE-only one — so "EE-only" is a real signal, not a curation artifact.
2. **Adobe's own `vendor/bin/patch-status` returns `NOT_APPLICABLE`** for it on a real Open
   Source 2.4.9 store.
3. The vulnerable module is Commerce-only and absent from Open Source lockfiles.
4. **No `-CE` patch exists at all** — an Open Source operator has nothing to apply. Had the
   advisory genuinely affected Open Source, Adobe would have had to ship one.

### Fixed

- **`CVE-2026-47994` is now `commerce`-only.** The advisory is *narrowed, not removed* — a
  Commerce 2.4.9 store still reports it, verified. Edited in `cve-extract.yaml` and regenerated
  into `magento-cve-data.yaml` so the two cannot drift; the diff is exactly the 8 open-source
  range lines and nothing else.

  Store impact: the Mage-OS store goes 4 → **3 findings** (all genuine Guzzle advisories); the
  Open Source 2.4.9 store stays at 0.

### Added

- **Lint rule: an EE-patch-only advisory may not declare `open-source` ranges.** Catches the
  whole class at curation time rather than one record. An Open Source store cannot apply an EE
  patch and does not ship the EE code the fix touches, so such a record can only ever yield an
  unclearable `needs-triage` finding.

  **An absent edition counts as open-source here** (raised by Copilot on the PR). `match_cves()`
  skips its edition guard when a range declares no edition, so an unlabelled range matches
  *every* store — Open Source included. Checking only an explicit `edition: open-source` would
  have left the identical defect reachable by omission, which is the easier mistake of the two.

  **Only this direction is encoded, deliberately.** The mirror rule — "all `-CE` ids ⇒ not
  commerce" — is **false** and must never be added: Adobe Commerce ships the Open Source
  codebase underneath, so a CE patch applies to Commerce stores too. That is precisely why 7 of
  this bulletin's CE-only advisories correctly declare *both* editions, and the new test pins
  that asymmetry down (CE-only, CE+EE and B2B shapes must all stay unflagged).

Regression-guarded by `tests/test-cve-ee-only-edition.sh`, which also asserts the shipped data
is free of the class and that CVE-2026-47994 still exists and still matches Commerce.

## [1.31.1] — 2026-08-03 — patch detection missed Mage-OS entirely

Found by running the 1.31.0 audit against a real Mage-OS 3.2.0 store. Both defects are in code
1.31.0 shipped; both fail toward over-reporting, never toward a false "clean".

1. **Every curated `detect` marker missed Mage-OS.** The markers are curated against upstream's
   package layout (`vendor/magento/framework/…`), but Mage-OS is a **fork that renames every
   package it carries** — `magento/framework` becomes `mage-os/framework`, and a Mage-OS install
   requires **zero** `magento/*` packages. The curated file therefore does not exist,
   `patch_state()` returned `PATCH_UNKNOWN`, and a **fully-patched** store reported 12
   `needs-triage` findings including a Critical. Measured on the real store: the marker *was*
   present in `vendor/mage-os/framework/…/Sanitizer.php` and matched `patched_signature`
   exactly — only the vendor prefix differed. This bit hardest precisely where it hurt most:
   Mage-OS does not ship Adobe's `vendor/bin/patch-status` (that tool ships inside Adobe's own
   patches), so curated signatures are the *only* detection path on that distribution.
2. **A null `cve` surfaced as the literal string `None`.** `composer audit` emits the `cve` key
   with a JSON null for GHSA-only advisories rather than omitting it, and
   `adv.get('cve', <fallback>)` returns that null — `dict.get` applies its default only when the
   key is *absent*. Three real `guzzlehttp/guzzle` advisories rendered as *"Upgrade
   guzzlehttp/guzzle to a version not affected by **None**."*

### Fixed

- **Fork-aware `detect` paths.** `candidate_detect_paths()` tries the declared path first, then
  the `vendor/mage-os/…` variant. On the real store this took the report from 15 findings to 4 —
  the 11 CE-bundle advisories now clear correctly, and the remaining CVE-2026-47994 stays
  `needs-triage` because it is the EE-only advisory whose module genuinely is not installed on an
  Open Source fork. Curators keep writing the **upstream path only**; no data change, and no
  second `detect` entry (the lint rejects those, and `patch_state()` reads only `detect[0]`).

  The swap is **unconditional, not gated on the resolved edition** — deliberately. Gating would
  reintroduce the whole bug for any store whose edition failed to resolve, which is exactly when
  detection must not quietly stop working, and it cannot false-positive: `vendor/mage-os/…`
  existing *is* the fork. The declared path is always tried first, so upstream behaviour is
  unchanged. Anchored on the leading path segment, so a `vendor/magento/` appearing deeper in a
  path (a nested vendor dir, a fixture) is never rewritten.
- **Advisory identifiers fall through properly.** `cve or remote_id or advisoryId or 'this
  advisory'`. Order is part of the contract: `remote_id` carries the id an operator can actually
  look up (`GHSA-h95v-h523-3mw8`), whereas `advisoryId` is Packagist's internal key
  (`PKSA-fy2t-3c5f-827y`) — technically an answer, useless as a next step.
- **`patch_state()` takes the first *readable* candidate, not the first that exists** (raised by
  Copilot on the PR). Selecting on existence alone meant an unreadable upstream copy — a
  restrictive bind mount, a transient IO error — consumed the whole lookup and discarded a fork
  candidate that would have answered, falling to `needs-triage`. Contrived on its own, since a
  store is normally upstream *or* fork rather than both, but the candidate list is only worth
  having if it is used fully. Verified against the pre-fix logic: 12 findings before, 1 after.

Regression-guarded by `tests/test-cve-fork-detect-path.sh` (including that an unpatched fork is
still caught, and that the upstream path keeps precedence) and
`tests/test-cve-advisory-identifier.sh`.

## [1.31.0] — 2026-08-01 — `magento2-security-audit` reported patched stores as vulnerable

Found by auditing a real 2.4.9 store: the report carried CVEs the operator believed were already
handled. Three defects, each independently able to produce that impression.

1. **A range's upper bound was inflated to "any patch build".** `version_in_range` parsed an
   upper bound with no `-pN` as patch level infinity, on the theory that `"2.4.7"` should cover
   every `2.4.7-pN`. Measured against the shipped data that guard protected nothing and cost
   real accuracy: of 574 ranges, 537 already carry an explicit `-pN` (inert) and 37 have equal
   bounds — which is exactly how Adobe records "the base release is affected, fixed in the first
   patch". **Zero** ranges had the ambiguous shape the rule existed for. So `"2.4.8 - 2.4.8"`
   swallowed every later patch build, and a 2.4.8-p1 store was reported vulnerable to
   CVE-2025-47110 (critical), -43585, -27206, -49549 and -49550 — each of whose own `fixed_in`
   names 2.4.8-p1 — at confidence `confirmed`, i.e. asserted as fact. Left alone it would also
   have pinned every APSB26-73 finding to 2.4.9 permanently, since `"2.4.9 - 2.4.9"` would
   swallow 2.4.9-p1 the day Adobe ships it.
2. **13 of the 14 patch-fixed advisories had no `detect` signature.** Their fix ships as an
   isolated patch with no version bump, so version matching cannot see patch state; without a
   signature the scanner could neither confirm nor clear them, and a fully-patched 2.4.9 store
   got 12 permanently-unclearable `needs-triage` findings, one of them CRITICAL.
3. **A missing `vendor/bin/patch-status` was silent.** Adobe's Commerce Version Tool is the
   authoritative per-CVE verdict and the only thing that could settle those 12 findings, but its
   absence produced no message at all — so `needs-triage` read as "we think you are vulnerable"
   rather than "we could not tell".

### Fixed

- **Range upper bounds mean the base release.** Both bounds now treat a missing `-pN` as patch 0.
  A store on a declared-fixed version is no longer reported vulnerable to the advisory that names
  it. Two new lint rules hold the line: `fixed_in` may not fall inside its own `affected` range
  (real version tokens only — pre-release tags and isolated-patch labels like `2.4.9-2026-jul`
  are filenames, not versions), and the ambiguous shape (differing bounds, no `-pN` on the upper)
  is rejected so the false negative the old default covered cannot be reintroduced silently.
- **APSB26-73 patch detection.** 12 of the 13 uncovered advisories gained a `detect` marker, so
  stores without the Commerce Version Tool can now be cleared from `vendor/` alone. Adobe ships
  the monthly group as one atomic patch per branch and edition, so one verified marker settles
  every CVE in that bundle; records are split by Adobe's own `fixed_by_patch` id lists, the only
  per-CVE attribution Adobe publishes. CE marker: the `/s` flag added to `framework/View/Element/
  UiComponent/DataProvider/Sanitizer.php` (in `magento/framework`, readable on both editions).
  EE marker: `$forbiddenFileExtensionsDisplay` in `module-customer-custom-attributes`, for
  CVE-2026-47994, the one advisory with no `-CE` id. Both pairs were derived from the real diffs
  at repo.magento.com and verified byte-identical across the 246p15 / 247p10 / 248p5 / 249
  branches; the 244p18 and 245p17 diffs are auth-gated and could not be verified, so if their fix
  text differs those stores fall back to `unknown` → `needs-triage` — the same verdict they get
  today, never a false "patched". CVE-2026-47995 (B2B) remains uncurated: its patch targets the
  `magento/extension-b2b` metapackage and no marker was verifiable.
- **The absent Commerce Version Tool now names itself.** When findings are left at `needs-triage`
  *and* `vendor/bin/patch-status` is missing, the scan says so on stderr — where
  `build-findings.sh` routes it into `scanner_errors` — with the install pointer and the
  `RUNNER=` hint for containerised stores. Deliberately conditional: a store that has the tool,
  or one where nothing patch-fixed matched, stays quiet. The hint distinguishes the two reasons
  an advisory is unresolved — no signature curated at all, versus a signature that exists but
  could not settle the question (`vendor/` absent or unreadable, or code matching neither
  baseline). Collapsing them would misreport the common case: with the new markers in place, a
  store that simply has no `vendor/` committed *does* have signatures, they just cannot be read,
  and claiming "no signature covers them" would send a reader after curation work already done.

### Compatibility

A store previously reported vulnerable to any of the five 2.4.8-p1 advisories, or carrying
APSB26-73 findings it had already patched, will see those findings disappear. That is the fix,
not a coverage regression — re-run to get the corrected baseline.

## [1.30.0] — 2026-07-31 — `magento2-context` called a Breeze storefront "not Breeze"

Found by auditing a real 2.4.9 store: the resolver reported `theme.breeze.active = false` and
`theme.frontend = null` on a storefront whose own responses carried `x-built-with: Breeze Front`.
Same failure class as 1.27.0 and 1.29.0 — a check returning a clean answer over ground it never
covered.

Two independent defects, either sufficient on its own:

1. **The frontend theme was resolved only from `app/etc/config.php`'s `themes` array.** That key
   is written by some install paths and absent on others; on a composer-installed store it is
   routinely missing entirely, and the resolver then emitted `theme.frontend = null`. The Breeze
   parent-chain walk is gated on a resolved theme, so it never ran.
2. **The walk read `app/design/frontend/<code>/theme.xml` and nothing else.** Breeze themes ship
   as composer packages under `vendor/`, declaring their path through `registration.php`, so the
   walk found no `theme.xml` at the first hop and stopped — reporting `active = false` even where
   a theme *had* been resolved.

### Changed

- **`magento2-context` 1.11.0 → 1.12.0.** A filesystem discovery step now indexes frontend themes
  from both `app/design/frontend/<Vendor>/<theme>/theme.xml` and vendor `registration.php` files
  declaring `ComponentRegistrar::THEME` — both the single-line and the multi-line trailing-comma
  call forms, with the glob pinned to package roots so a `theme.xml` inside a package's test
  fixtures is never mistaken for an installed theme. It builds a `path => parent` map and picks
  the **leaf** of the parent chain: a theme something else inherits from is a base, not the
  storefront theme. The Breeze walk runs over that map, so a vendor-packaged ancestor resolves.

  `theme.frontend_source` records how many frontend themes were discovered and how many leaf
  candidates existed, so an ambiguous pick is visible rather than implied. Nothing here reads the
  database — `core_config_data design/theme/theme_id` remains the only authoritative source — so
  every pick stays explicitly marked unverified.

### Why it mattered

`theme.breeze.active` gates every `magento2-breeze-*` skill and steers dimension selection in
`magento2-audit`. A false negative silently drops Breeze coverage from a storefront that needs
it, which is worse than refusing outright: a refusal prints an install command, this printed
nothing at all.

### Tests

`tests/test-context-breeze-vendor-theme.sh` pins both halves — the vendor-packaged chain
`Muon/cosmic → Swissup/breeze-evolution → Swissup/breeze-blank` with no `themes` key present, and
the honest gap where Breeze is installed but the active theme's chain reaches Luma, which must
stay `active = false`. Suite: 84 pass, 0 fail.

## [1.29.0] — 2026-07-30 — `magento2-static-analysis` ran phpstan blind and rector into a wall

Three defects found by auditing a real module, all of which made a scan look like it had run when
it had not — the same failure class as 1.27.0, in the passes that release did not reach.

### Fixed

- **phpstan ran with no config, so its findings were false positives.** `run-analysis.sh` invoked
  `phpstan analyse` without `-c`, and phpstan auto-discovers `phpstan.neon` only in the CURRENT
  directory — while these scanners run from the project root and a Magento config lives under the
  Magento root. With no config there is no bootstrap and no autoloader, so every framework class
  reads as unknown. Measured on a real module: three confident `class not found` findings that the
  project's own config turns into `[OK] No errors`.

  A config is now discovered nearest-first — `{TARGET_PATH}/phpstan.neon`, then a
  `phpstan-devpath.neon` or `phpstan.neon` beside the target's parent, then the Magento root, then
  the cwd — and `PHPSTAN_CONFIG` overrides. The parent-directory candidate matters more than it
  looks: a project that keeps working copies outside the Magento tree needs the config that
  re-points PSR-4, or phpstan analyses one copy while the autoloader reflects another and reports
  every method as having no return statement. On the module that exposed this, the type-error count
  went 3 (wrong config absent) → 35 (wrong config found) → **0** (right config found).

  When no config is found the run still happens, but a warning lands in `scanner_errors` saying the
  results are unreliable — the one thing the previous behaviour never did.

- **rector 1.x on PHP ≥ 8.5 emitted 495 MB of stderr and no findings.** It logs
  `ReflectionProperty::setAccessible() is deprecated` plus a full stack trace for essentially every
  rule it loads — ~2,535 repetitions on one module — and its JSON never arrives, so the pass
  contributed nothing while appearing to have run.

  It is now skipped with an explanatory `scanner_errors` entry naming both versions. The guard is on
  the PAIRING, not on the PHP version: **rector ^2.5 runs clean on 8.5** — verified side by side,
  valid JSON and zero bytes of stderr — so a project already on 2.x still gets its pass. Note that
  rector 2.x requires `phpstan/phpstan ^2.2`, so adopting it implies the PHPStan 2.x migration
  rather than being a standalone bump. `RECTOR_FORCE=1` overrides.

- **`scanner_errors` could produce a half-gigabyte findings document.** `emit-json.sh` wrote each
  scanner's stderr verbatim, so the rector flood above became a **526 MB** JSON artifact — large
  enough that reading it to find out what went wrong was itself the problem, and useless to CI.

  Every entry is now folded (identical lines collapsed with occurrence counts, digits normalised so
  numbered stack frames merge) and capped head-and-tail at 16 KB, with a `stderr_truncated` block
  recording the original size. The same module's artifact went **526 MB → 35 KB**. This is in the
  shared emitter, so it protects every findings skill, not just this one.

### Notes

- **`magento2-static-analysis` 1.3.0 → 1.4.0.**
- The dedup key in `magento2-audit`'s consolidation is `(file, line, category, title)` plus the
  emitting skill — so five `magento2-reviewer` dimensions all collapse to one `dimensions` entry and
  per-dimension attribution is lost on a merged finding. Not fixed here; recorded because a
  consolidated report currently understates which dimensions independently found the same defect.

## [1.28.0] — 2026-07-30 — `magento2-security-audit` now reads Adobe's own patch verdict

### Added

- **`cve-scan.sh` consults `vendor/bin/patch-status` when the store ships it**, and treats its
  per-CVE verdict as authoritative over the curated filesystem signatures.

  Found while auditing a real module. The store had just applied Adobe patch
  `249-2026-07-001-CE`; `vendor/bin/patch-status` reported all 12 advisories `PROTECTED` or
  `NOT_APPLICABLE`, and the scanner still reported every one of them as `needs-triage` with
  `patch-state:no-signature`. Nothing was wrong with the signature logic — it simply had no curated
  `patched_signature`/`vulnerable_signature` pair for the July-2026 advisories, and `composer.lock`
  cannot see patch state. The result was 12 unactionable findings, one of them Critical, on a store
  that was fully patched.

  `patch-status` ships *inside* the security patches and consults Adobe's advisory registry, so it
  answers the question directly and for every advisory in that registry — not only the ones we have
  hand-curated. It therefore takes precedence, with the signatures retained as the fallback for
  stores that do not have the tool.

  | `patch-status` verdict | Scanner behaviour |
  |---|---|
  | `PROTECTED` | patch applied — not a finding |
  | `NOT_APPLICABLE` | store was never affected (wrong edition, component absent) — not a finding |
  | `VULNERABLE` | proven unpatched — strictly better evidence than an in-range version number |
  | `UNKNOWN`, unrecognised, or CVE absent | **no opinion** — defer to the curated signatures |

  Findings now carry a `patch-state-source:` tag (`patch-status` / `signature` / `none`) so a reader
  can tell an authoritative verdict from a curated one, and so `no-signature` is not silently
  conflated with "not checked".

### Changed

- **`RUNNER` is now honoured by `magento2-security-audit`** (default `""`). `patch-status` is PHP
  and shells out to `patch(1)`, so on a Dockerised stack it only works inside the app container —
  `RUNNER="docker compose exec -T -u magento php"`. Existence is probed on the **host** (vendor/ is
  bind-mounted) while execution goes through the runner, mirroring
  `magento2-static-analysis/scripts/run-analysis.sh`.
- **`CVE_PATCH_STATUS=0`** opts out entirely, for operators who would rather the scanner did not
  execute a binary from the tree it is scanning.

### Notes

- **The tool's exit code is not a success signal.** Run on a host without `patch(1)` it prints
  `patch-status: patch(1) binary not found` and still **exits 0**. Validity is therefore decided by
  parsing the JSON and requiring a dict-valued `vulnerability_status` — never by `$?`. A tool that
  is present but unusable writes an explanatory line to stderr, which `build-findings.sh` surfaces
  in `scanner_errors`, and the scan falls back to signatures rather than silently reporting clean.
- Fully degrading: no tool, disabled, unreadable output, malformed JSON, or a CVE the registry does
  not mention all leave the previous behaviour exactly intact.
- **`magento2-security-audit` 1.6.0 → 1.7.0 — new CVE source.**

## [1.27.0] — 2026-07-30 — `magento2-static-analysis` reported a false clean

### Fixed

- **`magento2-static-analysis` could report `findings: []` *and* `scanner_errors: []` while all
  three of its tool passes had failed** — a result indistinguishable from a genuine pass. Found
  while auditing a real module: the dimension called it clean while phpcs had 38 warnings, phpmd 8
  violations, and phpstan had never run at all.

  The root cause is one line of design: `run-analysis.sh` wrote each tool's diagnostics to a
  per-tool `*_ERR` temp file that it **never forwarded**. Since `build-findings.sh` turns this
  script's *stderr* into `scanner_errors`, and `scanner_errors` is the only channel that
  distinguishes "checked and clean" from "never ran", three independent parser bugs stayed
  invisible:

  | Tool | Failure | Effect |
  |------|---------|--------|
  | phpcs | PHP_CodeSniffer 3.13.x writes `DEPRECATED: Support for custom tokenizers…` to **stdout ahead of** the `--report=json` payload (triggered by the Magento2 standard's GraphQL custom-tokenizer sniffs), so `json.load()` raised `Expecting value: line 1 column 1` | every violation dropped |
  | phpmd | the parser iterated a top-level `violations` key PHPMD does not emit — the real shape is `{"files":[{"file":…,"violations":[…]}]}` — so the loop ran zero times **and the JSON parsed cleanly**, raising nothing | every violation dropped |
  | phpstan | crashed against php.ini's default memory limit, returning `files: []` (a *list*); `.values()` on it raised an uncaught `AttributeError`, and the crash text in `errors` was discarded | entire pass lost, silently |

  All four are fixed: the non-JSON preamble is stripped, phpmd's nested shape is read (taking
  `fileName` from the parent `file` key), phpstan gets `--memory-limit` (override with
  `PHPSTAN_MEMORY_LIMIT`) plus a type-guarded `files` and its run-level `errors` surfaced, and every
  tool's stderr is now forwarded so a failure lands in `scanner_errors`.

- **Every phpstan finding pointed at `'?'` instead of a file.** The path is the `files{}` dict
  *key* — phpstan's per-message objects carry `message`/`line`/`ignorable` but no `file` — so
  iterating `.values()` and reading `err['file']` resolved to `'?'` for all of them. `evidence.file`
  is what the SARIF emitter anchors a result to, so those findings reached Code Scanning with
  nothing to attach to. The parser now iterates `.items()` and takes the key. Latent rather than
  new: phpstan was crashing before this release, so it produced no findings to mis-anchor. Found by
  GitHub Copilot's review of this PR.

### Changed

- **PHPMD now runs against the module's own `phpmd.xml` when it ships one**, falling back to the
  built-in rulesets. Running the built-ins against a module that deliberately excluded rules
  re-reported exactly what the project had suppressed — most sharply `_resetState()`, whose name is
  *mandated* by Magento's `ResetAfterRequestInterface`, tripping `CamelCaseMethodName`. This also
  aligns the audit with the gate `validate-module.sh` and the seeded module CI already enforce.
- When a module ruleset is used, that fact is recorded in `scanner_errors` — which rules judged the
  module is provenance the report should carry, since the findings then reflect the rules that
  module selected rather than the built-in set.
- **PHPMD severity is now capped at `medium`** (`1→medium, 2→medium, 3→medium, 4→low, 5→info`).
  PHPMD's priority ranks how important a *rule* is, not how severe a *defect* is, and its
  `CamelCase*` rules ship at priority 1 — so "method is not named in camelCase" graded Critical.

  The cap, rather than a demotion to High, is the fix: `magento2-audit` blocks its verdict on
  Critical **and** High alike (`consolidate.sh` → `if sev in ('critical','high'): blockers += 1`,
  then `FAIL if blockers`), so critical→high would have preserved the exact failure it was meant to
  stop — `_resetState()`, named that way because `ResetAfterRequestInterface` mandates it, would
  still `FAIL` the audit of every module that ships no `phpmd.xml` of its own. No phpmd finding can
  now block a release by itself. A defect phpmd surfaces that genuinely warrants High is one
  another dimension (security, architecture) is meant to catch on its own merit.

  Note the scope of this: phpcs keeps `ERROR → high`, deliberately. Those are real
  standard violations on a defect axis, not rule-importance rankings — but since phpcs was
  returning *nothing* before this release, a module carrying phpcs ERRORs can now move an audit
  from `PASS` to `FAIL`. That is the gate working, not a regression, and it is called out here
  because the change becomes visible only once the parser is fixed.

- **`references/tool-matrix.md` now documents all three failure modes** at the point where each
  tool's invocation is specified — the stdout preamble, the nested phpmd shape, the memory limit and
  the capped severity map — and no longer shows `2>/dev/null` on the phpstan command. That file is
  the contract an agent follows when it runs the tools directly instead of through the script, so
  while it described the pre-fix behaviour, following the documentation reproduced two of the three
  bugs this release fixes.
- The bare relative `phpmd.xml` fallback is taken **only when running locally**. The probe runs on
  the host while phpmd may run in a container via `$RUNNER`; a path under `$TARGET_PATH` resolves
  the same on both sides, a bare relative path resolves against the container's cwd.

### Added

- `PHPSTAN_MEMORY_LIMIT` (default `2G`), documented in both scripts' input blocks and forwarded from
  `build-findings.sh` to the phpstan invocation, so the limit can be raised on a large codebase
  without editing the script.
- `tests/test-static-analysis-parsers.sh` — hermetic regression test (tools are stubbed, so it runs
  without phpcs/phpstan/phpmd installed). Pass 1 asserts each parser reads its tool's real *failure*
  output shape and that tool stderr reaches `scanner_errors`; pass 2 covers the *success* shapes, so
  the phpstan crash-path type guard cannot cost a healthy run. It asserts the severity rule against
  the audit's blocking tiers (`critical` **or** `high`) rather than against `critical` alone — the
  weaker form passed while `_resetState()` still failed the audit. Verified to fail against the
  pre-fix script on all four original counts.

## [1.26.0] — 2026-07-30 — Surface-completeness rule pack

### Added

- **`magento2-static-analysis` now checks that a surface's file SET is complete**, not just that
  each file is valid. New `scripts/surface-invariants.sh` — 12 cross-file rules emitted as
  `category: surface` with rule ids `SI-01`…`SI-12`, wired into `run-analysis.sh` so they flow
  into the existing quality JSON/SARIF document. Tool-free (pure file inspection), so they run
  where phpcs/phpstan are unavailable. Module scope only: every rule reasons about one module's
  file set, and a site/diff run reports "not checked" unless invoked per module.

  Every rule was derived from a defect observed in production work, where a generator emitted
  **N−1 of the N files a surface needs** and every existing gate passed: XSD validation (each
  file was individually valid), `setup:di:compile` (nothing referenced a missing class), PHPUnit
  (**because the tests mocked the very collaborator whose wiring was missing**), phpcs and
  phpstan (they see one file at a time). The failures showed up only at runtime, often silently —
  an empty grid, a never-resolving admin loader, a message published into no queue, a 404 with no
  log entry — and three were total admin lockouts.

  | Rule | Severity | Asserts | Defect it came from |
  |------|----------|---------|--------|
  | SI-01 | high | queue topic has a publisher (repo-wide — it may live in a sibling module) | generated queue surface, publisher file omitted |
  | SI-02 | high | queue topic has a topology binding | same surface |
  | SI-03 | high | consumer's queue is a destination some binding creates | same surface |
  | SI-04 | high | `TagScope` subclass's `TYPE_IDENTIFIER` is registered in `cache.xml` | generated cache class, never registered |
  | SI-05 | high | a di-wired cache type is not received as `App\CacheInterface` | cache type injected under the wrong interface |
  | SI-06 | high | a registered grid collection provides the `SearchResultInterface` bridge | generated grid bound to a vanilla collection |
  | SI-07 | high | form UI component declares a `template` item | generated admin form, missing template item |
  | SI-08 | medium | `dynamicRows` does not repeat its own name as `dataScope` | hand-written dynamicRows double-binding |
  | SI-09 | **critical** | a foreign ACL id is re-declared under its owner's parent | generated acl.xml, wrong parent chain |
  | SI-10 | high | `collections` registration is in global `etc/di.xml` | grid registration in an area di.xml |
  | SI-11 | high | a URL built from this module's route resolves to a controller | template route string vs controller class name |
  | SI-12 | high | every ACL parent id in the chain is declared by some module | unverified ACL parent path in a blueprint |

  SI-09 is Critical because `Acl\Builder` merges every module's `acl.xml` into one tree; the same
  id under two parents raises `Resource id '…' already exists in the ACL` from
  `Session::processLogin()`, so nobody can log into the admin — while the storefront stays
  healthy, which is why a storefront smoke test and an HTTP 302 on `/admin` both look green.
  Validated by replay: against the pre-fix state of a real module that caused such a lockout, the
  rule fires Critical and its recommendation names the same fix that was reached by hand; against
  the fixed module it is silent.

- `tests/test-surface-invariants.sh` — a dirty fixture with one violation per rule (asserting
  **exactly** the expected rule ids, the required schema fields, and that each finding points at
  the file that has to change) plus a clean fixture asserting **zero** findings. The clean-fixture
  assertion is the load-bearing one: a rule that fires on correct code is worse than no rule.
  Also covers loud degradation (unparseable XML named on stderr; a missing `vendor/` tree
  reporting SI-09 as *not checked* rather than passing).

- `references/surface-invariants.md` — rule catalogue with the origin bug for each, the two
  false-positive classes found while validating against 66 real modules, and the "adding a rule"
  checklist (start from a real defect; encode the mechanism from vendor source, not memory).

- **`tests/test-no-private-name-leaks.sh` — a standing guard against private data reaching this
  public repo.** The toolkit is built by using it on real client stores, which is exactly how a
  client's module name or an internal report title ends up pasted into a rule, a changelog entry
  or a doc example; this rule pack's first draft did it in three files at once. The guard fails on
  Magento module identifiers, PHP namespace roots and composer packages outside a sanctioned
  placeholder set, on local filesystem paths, on `*.localhost` hostnames, and on concrete
  `.docs/bug-fixes/<slug>` citations. It names no client — only the sanctioned placeholders — so a
  client encountered for the first time next year is caught with no edit to the test, and the
  guard itself leaks nothing. The structural namespace vocabulary is **self-calibrating**: any
  segment appearing inside a known-framework namespace anywhere in the repo is structural, which
  is what lets the repo keep writing `Logger\Handler\System` while still flagging an unknown
  root. Verified in both directions — clean on the repo, and it catches the exact strings that
  leaked (including a module name with consecutive capitals, which the first version of the regex
  missed). Documented under "This repository is public" in `docs/README.md`.

### Changed

- `magento2-context/references/findings-schema.md` documents the additive `surface` category for
  `magento2-static-analysis`. `magento2-context` is deliberately not version-bumped — the change
  is additive and a bump would ripple its `@ver` token across ~20 unrelated files.
- `magento2-static-analysis` Phase 2 now surfaces `scanner_errors` in the fix plan: a scanner that
  degraded checked *nothing*, which is not the same as finding nothing.

### Notes

- Calibration on 66 real modules across three stores produced **one** finding, itself a verified
  true positive: a module declares a topic on the `db` connection but binds only its `.amqp`
  sibling topic in the topology. `Magento\MysqlMq\Model\Driver\Exchange::enqueue()` collects destinations
  by matching topology bindings to the topic, so that publish reaches zero queues and the payload
  is dropped silently.
- Two false-positive classes were found and fixed during that sweep: a bare `'a/b/c'` literal is
  usually a `scopeConfig` path rather than a URL (and a module's config section id typically equals
  its route id), so SI-11 matches only strings passed to a URL builder; and judging a class by its
  own file text misses a bridge inherited from core, so SI-06 walks the chain into
  `vendor/magento` and skips-by-name when an ancestor is unresolvable.
- Known gap, left alone deliberately: `run-analysis.sh`'s per-scanner `*.err` temp files are
  written but never forwarded to stderr, so a phpcs/phpstan crash is still absent from
  `scanner_errors`. Fixing it means changing four scanners' reporting behaviour and could inject
  tool progress-noise into every report, so it is out of scope here. The new scanner routes its
  own degradation straight to stderr.

## [1.25.0] — 2026-07-30 — Smoke gate: read all three of Magento's error sinks

### Fixed

- **The Phase 6B smoke gate reported PASS while Magento had recorded a hard failure.** S1/S8
  baselined and diffed exactly one file, `var/log/exception.log`
  (`smoke-baseline.sh:31-47` hardcoded it; `error-signal-baseline.md` documented the exclusion:
  "only `exception.log` is the strict gate"). Magento writes failures to three sinks and two of
  them never reach that file:
  - `Magento\Framework\Logger\Handler\System::write()` routes a record to `exception.log` **only
    when `$record['context']['exception']` is set** — severity is irrelevant. So
    `$logger->critical('<string>')` goes to `system.log`, and the canonical case is
    `ObjectManager\Factory\AbstractFactory:127` logging `Type Error occurred when creating object:
    Vendor\Module\Plugin\Foo, Too few arguments` when a plugin's constructor does not match its DI
    wiring — a broken module, invisible to the gate.
  - `Magento\Framework\Webapi\ErrorProcessor::apiShutdownFunction()` writes `var/report/api/{id}`
    on a PHP fatal during a REST/GraphQL request with **no logger call at all**.
  `var/report` appeared exactly once in the whole plugin before this change — a row in a doc
  table. Nothing baselined or diffed it. Measured on a real 2.4.8 store: `exception.log` grew 0
  bytes across a window in which `system.log` took 4 attributed `Type Error` criticals and two
  `var/report` files were written. Old gate: PASS. New gate: 1 Critical + 2 High, all gating.

- **`magento2-deploy`'s `smoke.sh` corrupted its own JSON output when a detail contained a
  backslash.** `record()` escaped `"` but not `\`, so any Magento class name in a detail string
  (e.g. the module list in "not in enabled list") produced an unparseable `Invalid \escape`
  document. Backslash is now escaped before the quote, and control characters are folded.

### Added

- **S1/S8 scan three sources.** `smoke-baseline.sh` now writes a manifest — every
  `var/log/*.log` (+`.log.1`) with size and rotation hash, and every existing `var/report/**` file
  with its mtime — alongside the four legacy keys, which are unchanged so an in-flight run started
  on the old script still parses. `smoke-tail-since.sh` diffs all three and emits
  `smoke/raw/S8/signals.json` plus per-log diffs and decoded report copies. New options:
  `--json`, `--namespace`, `--surfaces`, `--allowlist`. New exit codes: `4` (non-gating signals
  only) and `5` (**degraded** — python3 missing or a pre-manifest baseline, so only
  `exception.log` was checked; the caller must record a Medium coverage finding rather than read
  it as a clean run).
- **Level and attribution gating, so the wider net stays usable.** `cron.log` on a real store
  carries six figures of INFO lines in a smoke window, so only ERROR+ is a candidate outside
  `exception.log`. An ERROR+ entry naming the feature's `Vendor_Module` / `Vendor\Module` is
  Critical and gates; an unattributed CRITICAL+ is High and gates; an unattributed plain ERROR is
  Medium and does not. `debug.log` never gates (it mirrors the other handlers) and cron/consumer
  logs gate only when the feature declares that surface. Without attribution, broadening the gate
  would have re-created the FI-1 problem — unfixable background noise pinning every run to the
  5-iteration cap. Findings are aggregated by normalised signature, so one fault firing 40 times
  is one finding with `occurrences: 40` (92 → 21 findings on the real-store run above).
- **Report-file detection that matches how Magento writes them.** Recursive walk (reports nest as
  `var/report/xx/yy/{sha256}` when `MAGE_ERROR_REPORT_DIR_NESTING_LEVEL` or `local.xml`'s
  `dir_nesting_level` is set), plus mtime comparison — a report is named after a hash of its
  content, so a recurring exception rewrites the *same path* and a path-set diff alone would miss
  it. Contents decode as JSON, PHP-`serialize()` (older versions) or raw text; an undecodable
  report is reported, never dropped.
- **`magento2-deploy` smoke checks error signals.** New `error-reports` and `error-logs` checks,
  windowed on `SINCE_TS` (the deploy start; absent, a 15-minute default that says so in the
  detail). Previously the post-deploy smoke checked module status, DB status and HTTP codes only —
  a deploy that broke a plugin's DI wiring passed clean.
- `tests/test-smoke-signals.sh` — 16 cases over a fixture tree: nested and `api/` reports, a
  report rewritten in place (and one untouched, which must stay silent), a log file created
  mid-run, `exception.log` rotation, another log rotating mid-run (its `.log.1` must not
  resurface pre-baseline errors), 500-line INFO churn, attributed vs unattributed errors,
  surface-conditional cron gating, a malformed baseline, a pre-manifest baseline (must exit 5,
  never 0), and the legacy `exception-diff.log` byte contract.

### Changed

- `references/exception-log-baseline.md` → **`references/error-signal-baseline.md`**, rewritten:
  the three sources with their Magento source citations, the level-policy and attribution tables,
  the allowlist contract (now written to `smoke/allowlist.txt` at S1), and the exit-code table.
- S8 is renamed "Error-signal diff" across `smoke-test-guide.md`, `smoke-runner.md`, `SKILL.md`,
  `plan.md`, `task-record.md`, `smoke-run-report.md` and `smoke-findings.md`; the severity rubric
  and fix-routing tables now cover log and report signals, and the findings template gained the
  `log_error` / `log_warning` / `log_unparsed` / `log_missing` / `log_unreadable` / `report_file` /
  `smoke_coverage` categories.
- `magento2-debug/references/log-locations.md` — the shared log catalogue had two wrong rows:
  `exception.log` described as "uncaught exceptions, fatal errors" (it is context-routed, and API
  fatals never land there) and `var/report/{hash}` attributed to a non-existent
  "`Magento_ErrorHandler`" module. Both corrected, with a new "What to Search When the Symptom Is
  'No Log Entry'" section and report-decoding commands.
- `magento2-bug-fix` Phase 1 now collects `var/report/**` by default and treats "the error is not
  in the logs" as a routing fact to check rather than a dead end.

## [1.24.0] — 2026-07-22 — CVE parser: severity-collapse fix + fail-loud hardening

### Fixed

- **Every CVE finding was reported at `severity: medium`, regardless of the advisory's real
  severity.** `cve-scan.sh`'s data parser stripped quotes from list items and object keys but
  not from top-level scalars, and every scalar in the shipped data is double-quoted — so
  `rec['severity']` was the literal `"critical"`, the severity-normalizer's membership test
  missed, and it fell through to its `medium` default. The result: three critical and 29 high
  advisories were emitted as medium, including CVE-2025-54236 (SessionReaper — CISA KEV,
  actively exploited); the four low advisories were reported as medium too. The same missing
  quote-strip put literal `"` characters into each finding's `title`, `description`, and
  `bulletin_url` (a quoted URL does not resolve when linked from SARIF). Severity now reflects
  the data — for the same store, findings go from `63× medium` to `28 medium / 28 high / 4 low
  / 3 critical`, with zero literal quotes in any field. **The set of advisories matched is
  unchanged; only their severity and text fidelity change.**

### Changed

- **The CVE-data parser now fails loud instead of silently mangling.** Six previously-silent
  malformations now raise a `CveRecordError` naming the offending line: tab/off-grid
  indentation, a single-quoted scalar, an inline `#` comment on an unquoted value, a bare or
  empty value where one is required (`severity:`, `severity: ""`, `- magento_version_range:`),
  a blank `- cve:` id, and a `key:` that opens a list for anything but the four real list
  keys. A list item's colon now separates a key only when followed by a space, so a value like
  `- https://…` parses as the string it is. At **curation** time (the lint and
  `refresh-cve-data.py`) this surfaces as a hard, line-numbered failure; at **scan** time the
  scanner skips only that one record and reports the reason in the audit's `scanner_errors`,
  so one malformed record in a custom `CVE_DB` costs that single advisory — visibly — instead
  of aborting the audit or being silently accepted.

### Internal

- **The CVE-data parser was extracted from `cve-scan.sh`'s embedded heredoc into a shared
  `cve_parser.py` module.** Three separate consumers previously reused it by `ast`-extracting
  the parser from the bash script's source; all now import the one module. A 132-record parse
  snapshot regression-gates every change (`test-cve-parser-snapshot.sh`), and a tree-wide guard
  (`test-cve-parser-extraction.sh`) fails CI if a second parser definition ever reappears. The
  shipped `magento-cve-data.yaml` regenerates byte-identical; the curator docs
  (`magento-cve-database.md`) now distinguish the traps the parser rejects from those only the
  lint checks, rather than claiming all fail loudly.

## [1.23.0] — 2026-07-18 — Adobe Commerce B2B CVE matching

### Added

- **B2B CVE matching.** `magento2-context` resolves a new `b2b_version` field — the
  installed Adobe Commerce B2B module version (`magento/extension-b2b` from
  `composer.lock`), populated only for `commerce`/`commerce-cloud` editions with the B2B
  metapackage installed; `null` otherwise. The security audit's CVE scanner gains a new
  `component: b2b` schema value on affected advisory ranges — component-aware matching
  compares those records against `b2b_version` instead of `magento_version` (the
  `edition: commerce` gate on the range is unchanged); an absent/empty B2B version simply
  does not match, rather than false-positiving a core-only store. This un-excludes the
  three B2B-only advisories left out of `[1.22.0]`'s curation — CVE-2025-27207,
  CVE-2025-43586, CVE-2026-47995 — bringing `magento-cve-data.yaml` to 66 entries (only the
  disputed-scope CVE-2026-48358 remains excluded). `refresh-cve-data.py` now auto-derives
  `-B2B` patch ids (instead of `-CE`/`-EE`) for `component: b2b` records, kept distinct from
  a core record's patch ids on the same bulletin since a core store can't apply a B2B-only
  patch.

### Changed

- **`refresh-cve-data.py` hardening (curator-time only — no change to audit output or the
  shipped CVE data, which regenerates byte-identical).** Registry parsing now rejects a
  registry that is valid JSON but not an object with an actionable message instead of a
  traceback, and matches a patch's `cves` by exact list membership (a stray string value can
  no longer substring-match a CVE). The tool now also warns — including under `--check` — when
  an entry would ship with neither `fixed_in` nor `fixed_by_patch`, the tell-tale of an
  isolated-patch CVE left bare by a lagging Adobe registry (which would silently over-report
  `confirmed` instead of `needs-triage`). The `magento-cve-database.md` curator docs gain a
  matching caution and a couple of clarifications.

## [1.22.0] — 2026-07-17 — Live CVE scanner: 63 curated advisories + refresh tool

### Added

- **The security audit's CVE scanner is live: it now reports real findings where it
  previously reported nothing.** This is the culmination of the safety work shipped
  dormant in `[1.21.1]` (advisory-edition validation) and `[1.21.2]` (patch-level
  detection): `magento-cve-data.yaml` now ships `status: live` with 63 advisories curated
  from 7 Adobe bulletins, so `magento2-security-audit` matches a project's real Magento
  version/edition against real CVE data instead of the `status: illustrative` placeholder
  that only ever produced `confidence: candidate` noise.

  The two previously-dormant safety mechanisms are now doing real work, not waiting for
  it. SessionReaper (CVE-2025-54236 — CISA KEV, actively exploited) carries a verified
  `detect` marker pair, so a store that already applied the hotfix is told exactly that —
  `vendor/` evidence, not a version-range guess. The twelve July isolated-patch CVEs
  (APSB26-73) are fixed by a patch with no version bump; they report `confidence:
  needs-triage` naming the patch, honestly reflecting that version matching alone can't
  confirm — never a false positive on a store that already patched. Three B2B-only
  advisories (CVE-2025-27207, CVE-2025-43586, CVE-2026-47995) and one disputed-scope CVE
  (CVE-2026-48358, where Adobe and NVD disagree on affected surface) are deliberately
  excluded rather than encoded on a guess.

  A repeatable refresh tool (`refresh-cve-data.py`) keeps the data current going forward:
  it regenerates the shipped data file from a hand-authored extract (the new source of
  record, `references/cve-extract.yaml`) plus Adobe's patch registry, auto-deriving patch
  ids and applying the transforms that prevent the silent-match traps found in earlier
  releases (bare-range normalization, pre-release-range drop, B2B exclusion) — validated
  by a shared lint before anything ships. See `skills/magento2-security-audit/references/
  magento-cve-database.md` for the curator workflow.

## [1.21.2] — 2026-07-17 — Patch-level detection (dormant until CVE data is curated)

### Fixed

- **The scanner can now recognize patch-fixed advisories and report `needs-triage` instead
  of a false positive.** Adobe deliberately decoupled "is fixed" from "what version am I":
  isolated patches (e.g. APSB26-73) and hotfixes (e.g. APSB25-88 / SessionReaper,
  CVE-2025-54236 — CISA KEV, actively exploited) carry security fixes with **no version
  bump**. `2.4.9-2026-jul` is a ZIP filename, not a version — `composer.lock` still says
  `2.4.9` — so version matching alone cannot tell a patched store from a vulnerable one;
  left unguarded, it would report a fully-patched store as vulnerable. That would be a
  false positive, not a silent miss — the inverse of the previous two releases' failure
  mode. Less dangerous, but it is exactly how a scanner becomes noise operators learn to
  ignore.

  An advisory can now declare `fixed_by_patch`; the scanner stops asserting `confirmed` for
  those and emits `confidence: needs-triage` naming the patch and the command to verify it.
  Where a `detect` signature pair is curated, `vendor/` is read for a definite answer:
  **patched → suppressed**, **unpatched → `confirmed`**, **neither → `needs-triage`**
  ("vendor/ matches neither baseline"). Two *positive* signatures deliberately: a store
  carrying a backport or hand-edit matches neither, and a single marker would cry wolf at
  the operators who patched early — Adobe's own tool reports N/A in exactly that case.

  Content markers, not Adobe's reverse-dry-run: that only detects the hotfix path, so a store
  that took the same fix by **upgrading** looks unpatched to it. A marker is present on both
  paths — the reference pair for CVE-2025-54236 is verified against real upstream code,
  where the APPLIED boundary lands exactly on `fixed_in: 2.4.8-p3`. No network, no new
  dependencies; degrades to `needs-triage` when `vendor/` is absent. Advisories without
  `fixed_by_patch` are untouched.

  **This is infrastructure, not yet active detection**: the shipped
  `magento-cve-data.yaml` still declares `status: illustrative` with `entries: []`, so
  nothing is matched against it today. When a curator adds a real entry — e.g.
  CVE-2025-54236, using the reference marker pair now documented in
  `magento-cve-database.md` — and sets `status: live`, a fully-patched store will no
  longer be reported vulnerable for that advisory.

## [1.21.1] — 2026-07-17 — Advisory-edition validation; CVE data lint

### Fixed

- **A typo'd `edition:` in the CVE data matched zero stores, silently.** The data file is
  hand-curated from Adobe security bulletins — whose prose says "Adobe Commerce" and "Adobe
  Commerce Cloud" — and it ships with the plugin, so a curator error reaches every user.
  `Commerce`, `enterprise` and `adobe-commerce` each matched **nothing**, with no warning;
  one on a Critical CVE would have been a fleet-wide silent false negative. An unrecognized
  edition is now treated as **unknown** rather than "does not apply": it matches regardless
  of edition, is downgraded to `confidence: candidate` (per-finding — genuine confirmed
  findings are not demoted), and warns into `scanner_errors`. This mirrors what an **absent**
  `edition:` already does: match every store, which is how "affects both editions" is
  expressed — so omitting the field was always safe while misspelling it was silently
  dangerous. Deliberately **not** normalization: `Commerce` is not quietly accepted as
  `commerce`, which would hide the very error being surfaced. Recognized editions are
  unchanged — `commerce` still does not match an `open-source` store, preserving the edition
  isolation added in 1.21.0.
- **The shipped CVE data file is now linted in CI** (`tests/test-cve-data-schema.sh`) —
  and the lint checks what `cve-scan.sh`'s own parser sees, not what a regex guesses. It
  extracts and executes the real `load_cve_data_yaml` / `parse_record` / `version_in_range`
  out of `cve-scan.sh` (never a hand-copied reimplementation, which could quietly drift
  from the parser it's meant to police), then asserts: every entry the file appears to
  define is actually recognized as a record — not silently dropped (e.g. by an entry
  whose first key isn't `cve`); `affected` is a non-empty list of mapping objects, not
  emptied by wrong indentation or opaque flow-style YAML; each `magento_version_range`
  is one `version_in_range()` can actually match against some version, not a dead range;
  `edition` is `open-source`/`commerce` or absent; and the explicitly-required fields
  (`cve`, `bulletin_url`, `affected`, `recorded_at`) are present. An earlier version of
  this lint regexed the raw text instead and had holes wide enough to bless several of
  these silent-drop shapes — including the one `yaml.dump` produces by default. The
  runtime guard above only fires on a user's machine after bad data has shipped; this
  catches it before release. Both are prerequisites for ever setting
  `magento-cve-data.yaml` to `status: live`.

## [1.21.0] — 2026-07-17 — `distribution_version` + four CVE silent-false-negative fixes

### Added

- **`distribution_version` in the `magento2-context` output schema** — records *what you
  actually installed*, alongside `magento_version` (the Magento base). On the `magento/*`
  editions the two are identical, because those product metapackages version in lockstep
  with Magento. On Mage-OS they diverge: Mage-OS `3.2.0` is based on Magento `2.4.9`.
  Mirroring on non-forks (rather than emitting `null`) means consumers read one field
  unconditionally with no edition branching. Resolved from the
  `mage-os/product-community-edition` entry in `composer.lock`, falling back to the
  composer.json constraint — disclosed in `resolution_source` as
  `"(constraint, not a pinned version)"` — when no lock is present. Additive and optional,
  so `schemaVersion` stays `1.0`. Skill bump: `magento2-context 1.9.0 → 1.10.0` (with the
  `@version` token refs in 19 files across 13 dependent skills tracking the hub).

  This is the Mage-OS patch-level signal: `3.0.0`, `3.1.0` and `3.2.0` **all** report base
  `2.4.9`, and only `3.2.0` carries Adobe's isolated security patch `249-2026-07-001`
  (2026-07-14) — so `magento_version` alone cannot tell a patched Mage-OS store from an
  unpatched one.

- **Magento 2.4.9 in the BC-break matrix** (GA 2026-05-12): PHP 8.2 dropped;
  `laminas/laminas-mvc` and `magento/magento-zf-db` removed (native MVC); Symfony 6.4 → 7.4
  LTS, which breaks subclasses; Zend_Cache → `symfony/cache`; TinyMCE → HugeRTE; PHPUnit
  10.5 → 12; new GraphQL input limits (10 aliases, ~1 MB query length). Grep patterns added
  for the removals. Refutations are recorded alongside them so a future refresh does not
  "rediscover" them: jQuery and RequireJS were **not** removed, `carlos-mg89/oauth` is absent
  from both 2.4.8 and 2.4.9 (so it is not a 2.4.9 change), Elasticsearch is still required,
  and Laminas is not gone — the package count went 17 → 19, so only `Laminas\Mvc\` should be
  scanned, never a bare `Laminas\`.

### Fixed

- **Mage-OS stores silently reported clean by the security audit.** Two compounding bugs.
  `resolve-context.sh` set `magento_version` from the composer.json constraint, so a Mage-OS
  store reported `3.2.0` — a Mage-OS version, not a Magento version at all — which matched no
  `2.4.x` range anywhere. And `cve-scan.sh` compared the resolved edition against each
  advisory's, so `edition="mage-os"` matched neither `open-source` nor `commerce` and **every**
  advisory was skipped. Mage-OS is a downstream fork of Open Source and inherits Adobe's
  vulnerabilities (it applies Adobe's patches), so `open-source` advisories genuinely apply;
  it now maps onto them, and deliberately **not** onto `commerce`. Both were masked only
  because the shipped CVE data file is empty — populating it (`status: live`) is what would
  have armed the false negative. Findings on Mage-OS also cited
  `magento/product-mage-os-edition`, a package that exists nowhere, and recommended upgrading
  to a Magento version the distribution cannot install; they now cite
  `mage-os/product-community-edition` and point at the Mage-OS release whose base is fixed.

- **Commerce Cloud stores silently reported clean by the security audit** — the same bug
  class and the same function as the Mage-OS fix above, just the other fork. `cve-scan.sh`'s
  `advisory_edition()` mapped only `mage-os` onto the advisory vocabulary and passed every
  other edition through unchanged; `commerce-cloud` therefore equalled neither `open-source`
  nor `commerce`, so **every** advisory was skipped and a vulnerable Commerce Cloud store
  reported clean. Commerce Cloud ships the cloud metapackage on top of the enterprise
  edition — it is Adobe Commerce plus a deployment layer, not a separate product line — so a
  `commerce` advisory genuinely applies; it now maps onto `commerce` (and, unlike Mage-OS,
  does not additionally inherit `open-source` advisories, since Cloud is not a fork of Open
  Source). Findings on `commerce-cloud`, `commerce`, and `open-source` stores also cited
  fictional packages (`magento/product-commerce-cloud-edition`,
  `magento/product-commerce-edition`, `magento/product-open-source-edition` — none exist);
  package-name lookup is now an explicit mapping onto the real metapackages
  (`magento/product-enterprise-edition`, `magento/product-community-edition`) instead of
  interpolating the edition string into a name.

- **Open Source, Commerce, and Commerce Cloud stores could silently report clean on a
  compound or wildcard version constraint — the same bug class as the two Mage-OS/Commerce
  Cloud fixes above, but on `magento_version` itself, the field `cve-scan.sh` actually
  matches CVEs against (`distribution_version`, where the earlier fixes landed, feeds
  nothing today).** `resolve-context.sh` stripped operator characters *and the space* from
  the raw composer.json constraint on all three `magento/*` branches, so a compound range
  glued its two bounds into one plausible-looking number
  (`">=2.4.6 <2.4.8"` → `"2.4.62.4.8"`, which compares cleanly and can fall outside every
  affected range) and a wildcard or two-component constraint produced a string
  `parse_version()` cannot parse at all (`"2.4.*"` → `"2.4."`, `"^2.4"` → `"2.4"`) — either
  way, `version_in_range()` returned `False` for every advisory and the store reported
  clean regardless of its real version. These three branches have no lock-based fallback,
  so the constraint is the *only* source: there was no honest gap to fall back to. The
  strip-then-validate discipline already applied to Mage-OS's `distribution_version` (leave
  the space in place, validate the result, null out with a reason naming the raw constraint
  instead of publishing a glued fiction) is now factored into one shared helper and applied
  to all four editions; `magento_version` additionally requires a full three-component
  release; a two-component `"2.4"` still passes the looser Mage-OS shape but still defeats
  `parse_version()`, so it is rejected here. `distribution_version`, which mirrors
  `magento_version` on these three editions, now follows it honestly to `null` instead of
  carrying forward a stale or glued value. Defence-in-depth: `cve-scan.sh`'s "matcher did
  not run" warning previously fired only when `magento_version` was empty; it now also
  fires whenever the version is present but unparseable, independently of the resolver fix.

- **Two false rows in the PHP support matrix.** 2.4.8 was documented as requiring a minimum of
  PHP 8.3 and having "dropped PHP 8.1 and 8.2" — marked `status: live`, the marker that
  authorizes confirmed findings. The tag declares `~8.2.0||~8.3.0||~8.4.0`: 2.4.8 dropped only
  8.1, and 8.2 remains installable across the whole line through `2.4.8-p5`. **PHP 8.2 is
  dropped in 2.4.9, not 2.4.8.** 2.4.5 was listed as 8.1-only but still installs on 7.4. Both
  rows came from prose in a release note rather than from the constraint at the tag; the table
  now separates **Installable** (`require.php`, what composer enforces) from
  **Adobe-supported** (what Adobe runs in production), which for 2.4.9 genuinely differ — it
  installs on 8.3, but Adobe designates 8.3 upgrade-only and validates against 8.5.

- **Stale PHP constraint hint in `magento2-marketplace-prep`.** The Marketplace readiness check
  suggested `'>=8.1 <8.4'`, which excludes PHP 8.4 and 8.5 — both currently supported — and
  floors two majors below what 2.4.9 will install on. A vendor following it would ship a module
  that refuses to install on every modern store. The hint now attributes its example to a
  *named* Magento version, so it stays true as new releases ship rather than rotting silently.

## [1.20.1] — 2026-07-16 — Landing page + schema URN fixes

### Added

- **Project landing page** at <https://muon-m2.github.io/magento2-tools/> — a single
  self-contained GitHub Pages site (served from the `gh-pages` branch) linking to the
  documentation and repository. Linked from the README; the Releasing section documents
  bumping the hero version badge at each release.

### Fixed

- **Three dangling schema URNs in generated XML.** Four generators emitted an
  `xsi:noNamespaceSchemaLocation` pointing at an `.xsd` that does not exist, so a generated
  module failed validation at runtime (`Could not find schema file` on cache flush /
  `setup:upgrade`) even though the XML was well-formed:
  - `etc/config.xml` used `urn:magento:framework:App/etc/config.xsd` — `App/etc/` ships no
    `config.xsd`; the schema is `urn:magento:module:Magento_Store:etc/config.xsd`
    (`magento2-system-config`).
  - `etc/communication.xml` used `urn:magento:framework:MessageQueue/etc/communication.xsd`
    (`magento2-message-queue`) and `urn:magento:framework-message-queue:etc/communication.xsd`
    (`magento2-module-create`) — `communication.xsd` lives in neither; it is
    `urn:magento:framework:Communication/etc/communication.xsd`. The sibling
    `framework-message-queue` URNs for `topology`/`publisher`/`consumer` were already correct.
  - `etc/adminhtml/routes.xml` used `urn:magento:module:Magento_Backend:etc/routes.xsd`
    (`magento2-module-create`, `magento2-adminhtml-listing`) — admin routes use the same
    `urn:magento:framework:App/etc/routes.xsd` as frontend routes, as
    `magento2-adminhtml-form` already did.

  All 27 URNs shipped in the repo were verified against `magento/magento2` 2.4-develop; the
  remaining 24 were already correct. New `tests/test-template-urn.sh` pins every URN to a
  verified allowlist — `test-template-xml-lint.sh` only proves well-formedness and never
  resolves the schema location, which is how these shipped. Patch bumps:
  `magento2-module-create 1.10.1 → 1.10.2`, `magento2-adminhtml-listing 1.1.2 → 1.1.3`,
  `magento2-system-config 1.1.2 → 1.1.3`, `magento2-message-queue 1.1.2 → 1.1.3`.

## [1.20.0] — 2026-07-07 — Generator source-of-truth-first

### Changed

- **Generators now build from templates + references + Magento standards, never from unrelated
  local modules.** Adds a shared `magento2-context/references/source-of-truth.md` (source-of-truth
  hierarchy, a prohibition on scanning unrelated `app/code`/`vendor` modules for conventions, the
  narrow allowed-reads exceptions — target module and directly-declared-dependency contracts — and
  an uncertainty-gated official-doc fetch protocol allowlisted to `developer.adobe.com` /
  `devdocs.magento.com`). A `**Source of truth.**` Core Rule bullet and a Reference-Files pointer
  were added to all 18 generator skills (15 code generators, `magento2-docs-generate`,
  `magento2-test-generate`, and `magento2-feature-implement`). Read-only audit/review skills are
  unchanged. Guarded by `tests/test-source-of-truth-reference.sh` and
  `tests/test-source-of-truth-rollout.sh`.
- Skill patch-bumps (behavioral rule added to each): all 18 touched skills — see
  `skills/context/references/skill-versioning.md`.

## [1.19.1] — 2026-07-05 — Breeze-aware frontend-create routing

### Fixed

- **`magento2-frontend-create` is now Breeze-aware.** The frontend scaffolder previously
  recognized only Luma / Hyva / custom themes, so on a Swissup Breeze (Breezefront) store a
  request for a theme or child theme fell into its "Custom → default to Luma" path and
  produced the wrong structure — even though `magento2-context` already emits a `theme.breeze`
  object and three dedicated `magento2-breeze-*` skills exist. Routing was one-directional
  (the Breeze skills named `frontend-create` as their sibling, but not vice-versa). The skill
  now reads `theme.breeze` and **routes** Breeze work to the right place: a Breeze `theme`
  operation → `magento2-breeze-child-theme`; Breeze widget/JS work → `magento2-breeze-module-adapt`
  (scope first with `magento2-breeze-compat-audit`). Adds a Breeze row to the theme-awareness
  table, a Phase 1 routing branch (mirroring the existing Hyva `ko`→`alpine` nudge), a
  Core-Rules Breeze-aware note, and reciprocal Related-Skills links. Guarded by a new
  `check frontend-create …` assertion in `tests/test-routing-discriminators.sh`. Patch bump:
  `magento2-frontend-create 1.0.3 → 1.0.4`.

## [1.19.0] — 2026-07-05 — Findings-emission hub + release-readiness audit orchestrator

### Added

- **`magento2-audit` — a read-only release-readiness orchestrator (new skill, `/magento2-tools:audit`).**
  The *inspect* counterpart to `magento2-feature-implement`: one command runs every findings dimension
  (architecture/quality/security review via the `magento2-reviewer` agent, plus `magento2-security-audit`,
  `magento2-performance-audit`, `magento2-static-analysis`, and — where the surface warrants —
  `magento2-accessibility-audit`, `magento2-marketplace-prep`, `magento2-breeze-compat-audit`), fans them
  out in parallel, and **consolidates** them via `scripts/consolidate.sh` into ONE deduplicated,
  severity-ranked report + one merged SARIF (`outputKind=audit`). Duplicates across dimensions collapse to
  a single finding tagged with every dimension that raised it (highest severity wins); an overall
  `PASS`/`CONDITIONAL`/`FAIL` verdict + score is computed. Regression-guarded by
  `tests/test-audit-consolidate.sh`.
- New `audit` value in the shared findings-schema `outputKind` enum, for the consolidated document.

### Changed

- **Findings emitters moved into the `magento2-context` hub.** `emit-json.sh`, `emit-sarif.sh`,
  and `resolve-basename.sh` now live in `skills/magento2-context/scripts/` instead of
  `skills/magento2-module-review/scripts/`. This removes the fragile cross-skill dependency where
  six audit skills reached a sibling skill's scripts dir (`../../magento2-module-review/scripts/`)
  and matches the stated architecture — `magento2-context` is the universal leaf and now owns the
  shared output contract. Emitted JSON/SARIF is byte-identical (golden snapshot unchanged).
- **New shared `emit-findings.sh` wrapper.** The six audit `build-findings.sh` scripts
  (security / performance / static-analysis / marketplace-prep / accessibility / breeze-compat)
  no longer each inline the ~40-line path-resolution + `emit-json` + SARIF-with-fallback tail;
  they call one shared `magento2-context/scripts/emit-findings.sh`. Per-skill post-JSON injection
  (security's `magento_core_cve_status`, marketplace's readiness score) runs via a `POST_JSON_HOOK`
  so behaviour is preserved.

### Fixed

- **`magento2-module-upgrade` now emits SARIF.** It previously wrote Markdown + JSON only via an
  inline emitter, so its deprecation / BC-break findings could not feed CI / GitHub Code Scanning
  like every other findings skill. It now routes findings through the shared hub emitter
  (`scripts/emit-report.sh` → `emit-findings.sh`), producing a schema-valid `.json` plus a `.sarif`
  sibling, and cites the shared `severity.md` + `findings-schema.md`. Regression-guarded by
  `tests/test-upgrade-emitter.sh`.
- **Findings-contract citations made uniform.** `magento2-performance-audit` now cites
  `findings-schema.md` and `magento2-breeze-compat-audit` now cites `severity.md` — closing the
  drift where each had adopted only half of the shared findings contract. All seven
  findings-emitting skills now emit SARIF and cite both shared standards.

## [1.18.0] — 2026-07-04 — Model tiering (advisory per-task tiers + haiku explorer)

### Added

- `magento2-feature-implement` Phase 4 now stamps each task record with an advisory
  `Model tier (advisory)` field (`opus`/`sonnet`/`haiku`) recommending the model tier per task
  type. Advisory only — the harness cannot pin Skill-tool tasks to a model; the field guides
  manual `/model` switching and future per-skill pinning.
- `magento2-explorer` (read-only comprehension agent used by `magento2-feature-implement`,
  `magento2-module-review`, and `magento2-bug-fix`) now defaults to the `haiku` model tier — a
  cost/speed reduction for read-only mapping — overridable via the `CLAUDE.md` directive
  `Explorer model: <tier>`. `magento2-reviewer` is unchanged.

## [1.17.1] — 2026-07-04 — Backlog cleanup (docs polish + internal refactor)

### Changed

- Internal-only cleanup, no behavior change: docs polish (unified the `{Vendor}_{Module}`
  filename token + placeholder notation in `magento2-context/references/artifact-layout.md`;
  `magento2-module-review` output-root heading level; `magento2-i18n` `--docs-root` inputs
  bullet; `magento2-deploy` snapshot.sh phrasing; `magento2-module-create` docs table now
  lists `api-reference`/`graphql-reference`); refactor: the six audit builders now emit
  `scanner_errors` via `emit-json.sh`'s `SCANNER_ERRORS_FILE` and share a
  `resolve-basename.sh` helper (byte-identical output); hardened
  `tests/test-artifact-layout.sh`.

## [1.17.0] — 2026-07-04 — Documentation consolidation

`magento2-docs-generate` is now the single owner of every module documentation type; other
skills delegate or cross-link instead of shipping duplicate, divergent templates. ~17 skills
bumped; docs still generate for every module (via delegation now) — no skill removed.

### Changed

- Documentation is now single-sourced: `magento2-docs-generate` owns every module doc type
  (README, CHANGELOG, guides, references). `magento2-module-create` and
  `magento2-feature-implement` delegate; the feature-level HTML guides link into the module
  Markdown instead of duplicating it. One canonical CHANGELOG format lives in
  `magento2-context/references/changelog-format.md`.

### Added

- Single-surface generators now emit a "run docs-generate to refresh" note after mutating a module.

## [1.16.0] — 2026-07-04 — Unified artifact output root (`--docs-root`)

Every `magento2-*` skill now writes its result artifacts under one overridable output root,
so a `magento2-feature-implement` run collects all its sub-skills' reports under a single
`.docs/{FeatureName}/` tree instead of scattering them across ~20 global category folders.
26 skills bumped; standalone runs are unchanged.

### Added

- Unified artifact output root: every `magento2-*` skill accepts `--docs-root=<path>`, and
  `magento2-feature-implement` uses it to collect a whole run's reports under
  `.docs/{FeatureName}/`. New shared reference `magento2-context/references/artifact-layout.md`.

### Fixed

- All six audit builders now honor `DOCS_ROOT` (four previously ignored it, leaking output
  into the Magento tree when cwd was `src/`) and use one filename scheme
  `{Vendor}_{Module}-{kind}-{date}`, fixing cross-module basename collisions.

## [1.15.0] — 2026-06-20 — Multi-document docs-generate (developer/user guides + REST/GraphQL API references)

`magento2-docs-generate` (`1.0.0 → 1.1.0`) now generates a full documentation set from a
module's own code instead of a single technical reference — all read-only, Markdown-only,
and statically derived (no running Magento instance required).

### Added

- **Four new generated documents** under `{module}/docs/`, each produced only when applicable:
  `developer-guide.md` (always — `@api` usage snippets from real signatures, extension
  points, and Mermaid architecture / event-flow / ER diagrams), `user-guide.md` (when a
  user-facing surface exists — admin config / admin UI / storefront / email walkthroughs
  plus a screenshot **capture-guidance appendix**, never broken `![]` embeds),
  `api-reference.md` (when REST routes exist — per-endpoint request/response/error
  examples + sequence diagrams), and `graphql-reference.md` (when GraphQL operations exist
  — per-operation example query/variables/response/errors + sequence diagrams).
- **Illustrative-example carve-out to the "never invent facts" rule.** Request/response/error
  examples are skeletons generated from real DTO getters / GraphQL field types, captioned
  *"Example — illustrative, generated from the schema"* — never fabricated data. Error models
  are derived from Magento conventions (REST envelope + status mapping; GraphQL `errors[]`
  + `category`).
- **Expanded surface extractor** (`extract-surface.sh`, single JSON contract): new
  `api_methods`, `graphql_operations`, and `user_surface` keys; `rest_routes` enriched with
  `request_shape` / `response_shape` / `throws` (service-method resolution + bounded DTO
  getter walk with `use`-statement short-name resolution, module-local only, graceful
  degradation, method-scoped `@throws`, PHP 8 union-type handling); `graphql` fields enriched
  to `{name, type}`.
- New extractor contract test + fixture module (`tests/test-docs-generate-extraction.sh`,
  `tests/fixtures/docs-generate/`); 16 new placeholder tokens; `--docs` flag extended with
  the new conditional doc types.

## [1.14.1] — 2026-06-19 — README dependency-graph completeness

Documentation-only patch. No skill, command, agent, script, or template changed — only
`README.md`.

### Fixed

- **README dependency graph now covers all 32 skills.** The graph was missing 10 nodes —
  `adminhtml-form`, `extension-point`, `system-config`, `cli-command`, `message-queue`,
  `indexer`, `static-analysis`, `docs-generate`, `marketplace-prep`, and
  `accessibility-audit` — each now added with edges taken from its own *Related Skills*
  table. The `magento2-feature-implement` orchestrator edge was also expanded to the
  generators it actually dispatches (`adminhtml-form`, `extension-point`, `system-config`,
  `cli-command`, `message-queue`, `static-analysis`, `docs-generate`).

## [1.14.0] — 2026-06-19 — Marketplace-hygiene baseline (generators emit marketplace-clean modules)

Generators now bake in the packaging/compliance contract that `magento2-marketplace-prep` audits, so a
freshly scaffolded module clears the systematic first-try Marketplace/EQP blockers and warnings instead
of scoring 0/100. The audit contract is mirrored generator-side in the new shared
`magento2-context/references/module-hygiene.md`.

### Added

- **Tier 1 — `magento2-module-create` 1.8.0 → 1.9.0.** Two always-created templates — `LICENSE.txt`
  (proprietary EULA; swap for the SPDX text when `license` is an SPDX id) and `gitignore`
  (→ module `.gitignore`); an `authors` block in `composer.json` derived from `git config user.name`
  (fallback `gh api user`) and `git config user.email` — never `{Vendor}`; a shared
  `add-license-headers.sh` post-step that stamps the standard copyright header (referencing `LICENSE.txt`)
  onto every `.php`, idempotently. `verify-created.sh` now gates LICENSE, `.gitignore`, `authors`,
  wildcard-free constraints, and the header on every PHP file.
- **Tier 2 — cross-cutting hygiene.** New shared `magento2-context/references/module-hygiene.md` (the
  generator-side contract), `magento2-context/scripts/add-license-headers.sh` (relocated here as the
  single source), and `magento2-context/scripts/resolve-dep-constraint.sh` (resolves a bounded composer
  constraint via `composer show` → `composer.lock` → `composer.json`, never `*`). All 16 PHP-generating
  skills now run the shared stamper as a finalization step (patch bumps). Self-enforcing via
  `tests/test-license-header-coverage.sh`.
- **Tier 3 — MFTF smoke + preflight.** `magento2-module-create` auto-adds a minimal MFTF smoke test
  under `Test/Mftf/` when a UI surface is declared (`mftf-test.xml` + `mftf-actiongroup.xml`), so
  Marketplace functional coverage is non-zero; Step 7 offers a `magento2-marketplace-prep` /
  `check-readiness.sh` readiness preflight before packaging.

### Changed

- Patch bumps for the 16 wired generators (`adminhtml-form`, `adminhtml-listing`, `system-config`,
  `webapi-create`, `eav-attribute`, `extension-point`, `graphql-create`, `message-queue`, `cli-command`,
  `indexer`, `data-migration`, `test-generate`, `frontend-create`, `bug-fix`, `breeze-child-theme`,
  `breeze-module-adapt`). `magento2-context` held at 1.7.0 (resolution contract unchanged; the new
  scripts/reference are shared infra it does not itself invoke).
- `tests/test-placeholder-tokens.sh` now skips MFTF `{{…}}` mustache refs. New tests:
  `test-license-headers.sh`, `test-dep-constraint.sh`, `test-license-header-coverage.sh`.
- Skill count unchanged (32); no new skills.

## [1.13.0] — 2026-06-19 — Breeze (Swissup Breezefront) support

### Added

- **New skill `magento2-breeze-child-theme`** — scaffolds a Swissup Breeze child theme: `theme.xml` with a `Swissup/breeze-*` parent (`breeze-blank`/`breeze-evolution`/`breeze-enterprise`), `registration.php`, `composer.json`, a Breeze-only `breeze_default.xml` layout handle, and Breeze-side overrides in `web/css/breeze/_default.less` with the `@critical` guard. Prefers `bin/magento breeze:theme:create` when available. Sibling to `magento2-frontend-create` (generic Luma/Hyvä/custom themes).
- **New skill `magento2-breeze-module-adapt`** — adapts an existing module to Breeze by generating a **separate companion** `{Vendor}_{Module}Breeze` module (sequenced after the target + `Swissup_Breeze`) that holds the adapter layer: `breeze_default.xml` JS registration on the `breeze.js` block, `web/css/breeze/_default.less`, and Cash `$.widget` stubs converted from the target's RequireJS/Knockout/jQuery widgets. Never edits the target, so it works on read-only `vendor/` modules.
- **New skill `magento2-breeze-compat-audit`** — read-only static auditor; scans a module for RequireJS/Knockout/jQuery-widget/mixin usage and emits ranked findings (Markdown + JSON + SARIF via the shared emitters) plus a verdict (compatible out-of-box / needs Better Compatibility / needs a manual adapter), pointing at `magento2-breeze-module-adapt`.
- **`OUTPUT_KIND=compatibility`** — a new `outputKind` value (+ category vocabulary) in the shared findings schema/emitters, for the Breeze compatibility report.
- **`theme.breeze` detection in `magento2-context` (1.6.1 → 1.7.0)** — a new `theme.breeze` object (`installed`/`active`/`parent`/`packages`/`source`): `installed` keys off any `swissup/breeze-*` / `swissup/module-breeze` composer package; `active` walks the active frontend theme's `app/design` `<parent>` chain for a Breeze ancestor. The three Breeze skills refuse to run (printing the install command) when Breeze is not installed.

### Changed

- Skill count **29 → 32**.

## [1.12.2] — 2026-06-19 — feature-implement: probe-before-fallback sub-skill delegation

### Fixed

- **`magento2-feature-implement` 2.10.0 → 2.10.1** — closes a delegation-discipline gap surfaced by auditing a real feature run, where the orchestrator skipped `magento2-*` sub-skill delegation on an unverified "not Skill-invocable here" assumption and relabelled typed tasks (an admin-config `C` task built inline as `X`). Adds a **Delegate by probing, never by assumption** Core Rule — attempt the `Skill` invocation and fall back to inline only on an actual failure, recording the concrete reason; never pre-declare a sub-skill (or the whole family) unreachable or skip from memory/a project note. Adds a Phase 5 **Fallback discipline** subsection — on a genuine fallback, keep the task's type prefix (never downgrade `C`/`I`/`L`/`Q`/`E`/`G` to `X`) and author the same output inline from the skill's own references; `magento2-feature-implement` never runs `bin/magento` itself (`magento2-deploy` owns the deploy plan). Reinforced by a "type by work, not tool availability" note in `references/task-breakdown-guide.md` and `Skill:`-field + `D1` deploy guidance in `templates/task-record.md`. No new phase/gate/mode/task-type.

## [1.12.1] — 2026-06-19 — documentation is a required step before the final step

### Changed

- **`magento2-feature-implement` 2.9.0 → 2.10.0** — Phase 7 is split into **7A** (documentation, required) and **7B** (final report); 7B may not start until the documentation set exists on disk and is current. 7A (re)generates per-module technical docs via `magento2-docs-generate`, a cross-module `spec.md`, developer- and user-scope HTML guides with screenshots (reusing the Phase 6B captures), REST/GraphQL request/response payload examples when an API surface exists, and other helpful artifacts — refreshed (never left stale) on resume / `extend` runs. New `references/documentation-guide.md` defines the per-scope artifacts, per-mode scope, and completeness gate; per-mode scope is wired into `references/modes.md`; the final report now links the doc set. Previously documentation was an optional Phase-7 after-thought generated *after* the report.
- **`magento2-module-create` 1.7.1 → 1.8.0** — new **Step 6** (documentation, required) before the report (now Step 7). The set is code-derived/static (this skill assumes no running instance) and lives under `{module}/docs/` in Markdown: a technical reference via `magento2-docs-generate`, developer- and user-scope guides, screenshots (or clearly-marked placeholders naming the screen to capture post-deploy when no instance is available), contract-derived REST/GraphQL request/response examples, and helpful artifacts. Reduced to `README.md` + `CHANGELOG.md` in Quick Create Mode; refresh-only in `--mode=augment`. New `references/documentation-guide.md`.

## [1.12.0] — 2026-06-18 — Wave 2: command surface + indexer / marketplace-prep / accessibility-audit skills

### Added

- **New skill `magento2-indexer`** — scaffolds a custom indexer + materialized view: `indexer.xml`, `mview.xml` subscriptions, an indexer implementing both `Indexer\ActionInterface` (executeFull/executeList/executeRow) and `Mview\ActionInterface` (execute) that delegates to a batched, idempotent action class, plus a unit test.
- **New skill `magento2-marketplace-prep`** — read-only Adobe Marketplace / EQP submission-readiness audit (composer metadata, license headers, MFTF presence, version-constraint sanity, packaging) producing a tiered, scored report (Markdown + JSON + SARIF via the shared emitters, `outputKind=marketplace`). Delegates EQP static code rules to `magento2-security-audit` rather than duplicating them.
- **New skill `magento2-accessibility-audit`** — static-first storefront WCAG audit of `.phtml`/`.less` templates (alt text, form labels, ARIA, heading order, keyboard/tab-index, contrast heuristics), theme-aware (Luma/Hyvä), with an optional opt-in `pa11y` runtime pass; emits ranked findings (`outputKind=accessibility`).
- **Five new slash-command shortcuts** — `/magento2-tools:test` (`magento2-test-generate`), `:upgrade` (`magento2-module-upgrade`), `:i18n` (`magento2-i18n`), `:lint` (`magento2-static-analysis`), and a `:scaffold` dispatcher that routes a generation request to the matching generator skill (defaulting to `magento2-module-create`). Command count **9 → 14**.
- **`OUTPUT_KIND=marketplace` and `OUTPUT_KIND=accessibility`** — two new `outputKind` values in the shared findings emitters, for the marketplace-prep and accessibility-audit reports.

### Changed

- Skill count **26 → 29**.

## [1.11.0] — 2026-06-18 — Wave 1: extension/config/cli/queue/static-analysis/docs skills + explorer agent

### Added

- **New skill `magento2-extension-point`** — wires a plugin, observer, or preference onto existing code; generates the interception class, `di.xml` wiring, and a unit test. Covers all three interception modes (`--mode=plugin|observer|preference`).
- **New skill `magento2-system-config`** — generates a complete admin store configuration surface: `system.xml` fields, `config.xml` defaults, `acl.xml` nodes, and a typed config reader class.
- **New skill `magento2-cli-command`** — generates a Magento 2 CLI command or cron job: command class, `di.xml` registration, and (for cron) `crontab.xml`.
- **New skill `magento2-message-queue`** — generates a full async message-queue surface on an existing module: typed topic DTO + interface, publisher, idempotent consumer, and all five queue XML files (`communication.xml`, `queue_topology.xml`, `queue_publisher.xml`, `queue_consumer.xml`).
- **New skill `magento2-static-analysis`** — action skill running the full static quality gate (PHPCS Magento2 standard, PHPStan level 8, PHPMD, optional php-cs-fixer / rector) with a mandatory Phase-2 approval gate before any auto-fix is applied; emits ranked findings as Markdown + JSON (`outputKind=quality`) + SARIF via the shared emitters.
- **New skill `magento2-docs-generate`** — generates module technical documentation by extracting public API surfaces, extension points, DI graph, templates, and cron jobs into a structured Markdown technical reference (read-only; writes Markdown only).
- **New read-only agent `magento2-explorer`** — comprehension agent that maps a module's execution paths, extension points, and DI graph before an `X*` (modify) task; dispatched automatically by `magento2-feature-implement` when needed.
- **`OUTPUT_KIND=quality`** — new `outputKind` value in the shared findings emitters (`emit-json.sh` / `emit-sarif.sh`), used by `magento2-static-analysis` for its quality-gate findings.

### Changed

- **`magento2-feature-implement` 2.8.0 → 2.9.0** — gained four new task types: `I*` (extension point → delegates to `magento2-extension-point`), `C*` (system config → delegates to `magento2-system-config`), `L*` (CLI command/cron → delegates to `magento2-cli-command`), `Q*` (message queue → delegates to `magento2-message-queue`). The `V*` (Validate) quality-gate task now delegates to `magento2-static-analysis` when present (falls back to inline tool invocations otherwise). Skill count **20 → 26**.

## [1.10.2] — 2026-06-18 — per-skill version registry sync (no functional change)

Provenance-only patch. The per-skill version bumps that accompany the [1.10.1] audit-remediation fixes were committed to `main` **after** the `v1.10.1` tag was cut, so this release formalizes them in a tagged release rather than force-moving the already-published `v1.10.1` tag. **No skill behaviour changed since 1.10.1** — this release exists purely so the tagged history and the per-skill provenance registry agree.

### Changed

- Synced `skills/context/references/skill-versioning.md`.(the per-skill version registry) and the `<skill>@<version>` pins it governs to the 1.10.1 remediation: `magento2-context` → 1.6.1, `magento2-module-create` → 1.7.1, `magento2-module-review` → 2.3.1, `magento2-deploy` → 1.2.1, `magento2-security-audit` → 1.2.1, `magento2-test-generate` → 1.1.2, `magento2-eav-attribute` → 1.2.1, `magento2-graphql-create` → 1.0.3, `magento2-release` → 1.1.1, `magento2-adminhtml-listing` → 1.0.1. Skills whose 1.10.1 changes were doc-only (`magento2-i18n`, `magento2-debug`, `magento2-performance-audit`, `magento2-feature-implement`) were intentionally not bumped.

## [1.10.1] — 2026-06-18 — audit remediation: bug fixes, drift cleanup, regression guards

Correctness pass from an internal optimization & bug-hunt audit. No new skills or user-facing features — existing generators/scripts now produce correct output, and the reference docs match the implementation.

### Fixed

- **`magento2-graphql-create`** — schema fragment no longer declares `status`/`created_at` as non-null when no resolver returns them (was a runtime "Cannot return null for non-nullable field" on a valid query).
- **`magento2-module-create`** — admin Save controller loads the record by id on edit instead of always inserting a duplicate, and stashes failed-save input in the data persistor.
- **`magento2-deploy`** — smoke test checks each module against `module:status --enabled` (was a single alternation over the combined enabled+disabled output → false pass on disabled/partial deploys); production pre-flight now enforces the documented branch-match guardrail (`main`/`master`/`release/*`, `PROD_BRANCH` override, detached-HEAD aware).
- **`magento2-release`** — the workflow renders the release-notes file before `gh release create` consumes it via `--notes-file` (Phase 6 previously pointed at a path nothing created).
- **`magento2-eav-attribute`** — category/customer-address patch classes match their output filename (`Add{AttributeCode}Attribute`), fixing a PSR-4 autoload break.
- **`magento2-test-generate`** — REST API test service name uses PascalCase `{Vendor}` (was a lowercase token → unresolvable SOAP service); coverage-gap no longer double-counts classes under nested type dirs (e.g. `Model/Resolver`).
- **`magento2-module-review`** — emitted JSON includes the schema-required `scanner_errors` field; the grep evidence fallback also scans `.phtml` (the XSS surface) when ripgrep is absent.
- **`magento2-security-audit`** — CVE version ranges include `-pN` patch builds at the upper bound (was a false negative on patched installs); emitted `category` values use the shared schema vocabulary; the secret scan covers `app/etc/env.php` (the crypt key).
- **`magento2-context`** — added the documented composer.json vendor fallback (letters-only, most-frequent `{name}/module-*` prefix; non-letter vendors fall through to the user prompt); SKILL.md cache-key and tools-schema docs now match the resolver.
- **`magento2-i18n` / `magento2-debug` / `magento2-feature-implement`** — reference docs corrected to match the implementation (separate `<locale>.obsolete.csv`, slow-log path resolution, removal of the dead raw-CDP backend, harness model-name commit trailer).

### Changed

- Hoisted duplicated content to shared references to prevent drift: `magento2-module-create`'s naming reference is now a pointer to the canonical `naming.md`; the audit skills point to the shared severity scale and their own calibration references instead of inlining (and drifting from) them.
- `magento2-module-create` admin layouts and the listing layout now match the specialist skills — no storefront-only `<update handle="styles"/>`, and the grid uses `admin-1column`.

### Added

- Two contract tests guarding the fixed bug-classes: emitter **schema-conformance** (locks the `scanner_errors` fix) and GraphQL **resolver field-coverage** (locks the non-null-field fix). The suite is now 35 tests.

## [1.10.0] — 2026-06-17 — `magento2-webapi-create` REST/Web-API skill + review/audit subagent

### Added

- **New skill `magento2-webapi-create`** — contract-first REST / Web-API generator (the 20th skill), sibling to `magento2-graphql-create`. Generates `webapi.xml` CRUD routes + optional custom-action routes, the `Api/{Entity}RepositoryInterface` service contract + `Api/Data` DTO/search-results interfaces, a full `{Entity}Repository` (`SearchCriteria` via `CollectionProcessor`), `di.xml` preferences, `acl.xml`, and a `WebapiAbstract` functional test. Goes beyond `magento2-module-create`'s webapi stubs with per-route auth scopes (anonymous/self/ACL), exception→HTTP mapping, extension attributes, and SearchCriteria pagination. Assumes the entity model exists (`magento2-module-create`'s job). 8 templates, 6 references.
- **Review/audit subagent** — `agents/magento2-reviewer.md`, a read-only first-party agent for
  Magento module review (whole-module or a single dimension: architecture / security / frontend /
  testing / performance). `magento2-module-review`'s parallel-review now prefers it (falling back to
  the generic `claude` type when absent), so the parallel-review story is self-contained instead of
  depending on a generic agent. Pinned by `tests/test-agent-routing.sh` (valid frontmatter,
  read-only tools, resolvable references).

### Changed

- README / getting-started "first steps" examples now use the `/magento2-tools:<verb>` command
  shortcuts (`:snapshot`, `:perf`, `:deploy`) instead of the long-form skill invocations.

## [1.9.0] — 2026-06-17 — slash-command shortcuts, routing disambiguation, release automation, `magento2-adminhtml-listing`

### Added

- **New skill `magento2-adminhtml-listing`** — adminhtml UI-component grid/listing generator (the 19th skill), sibling to `magento2-adminhtml-form`. Declarative `ui_component/{entity}_listing.xml` + DataProvider (AbstractDataProvider default; optional SearchResult), columns, actions column, and mass actions, wired to an existing edit form. Bakes in the 5-place listing naming contract (the empty-grid pitfall). 12 templates, 9 references, `verify-listing.sh`.
- **Slash-command shortcuts** — a `commands/` surface with 9 thin pass-through commands
  (`/magento2-tools:context|snapshot|review|security|perf|deploy|bugfix|feature|release`) that
  forward arguments verbatim to the matching skill. Read-only commands are auto-invokable; the
  four write commands (`deploy`/`bugfix`/`feature`/`release`) are user-only
  (`disable-model-invocation: true`) and never weaken a skill's approval/production gates.
  Contract test: `tests/test-command-routing.sh`. No skill behaviour changes.
- **Routing disambiguation** — tightened `description` frontmatter on `magento2-feature-implement`
  (negative guard toward narrower skills), `magento2-module-review` / `magento2-security-audit`
  (scope boundary), `magento2-debug` / `magento2-performance-audit` (read-only inspection vs
  severity-ranked findings), `magento2-module-create`, and `magento2-eav-attribute` ↔
  `magento2-data-migration` (cross-references), so natural-language requests route to the right
  skill. The `/context` and `/snapshot` command descriptions note explicit-intent use. Pinned by
  `tests/test-routing-discriminators.sh`. Routing metadata only — no skill-version or behaviour
  change.
- **Release automation** — `.github/workflows/release.yml` publishes a GitHub Release when a `v*`
  tag is pushed: it runs the contract suite, asserts the tag matches `plugin.json` +
  `marketplace.json`, and uses `scripts/release-notes.sh` to extract the matching CHANGELOG section
  as the release notes. Version bump / CHANGELOG / tag stay manual. CI/infra only — no skill change.

## [1.8.0] — 2026-06-17 — `.docs/` path-guard hook, golden emitter tests, deferral policy

### Added

- **`.docs/` path-guard hook** — a `PreToolUse` hook (`hooks/guard-docs-path.sh`, registered
  in `hooks/hooks.json`) that blocks `Write`/`Edit` of a `.docs/` artifact anywhere other than
  `{project_root}/.docs/` in a detected Magento project, enforcing the `magento2-context`
  artifact-location rule mechanically instead of by prose. No-op in non-Magento repos and on
  any uncertainty (fails open; no escape hatch). Pure matcher in `hooks/docs-path-matcher.sh`;
  contract test `tests/test-docs-path-guard.sh`. Plugin-level — no skill-version-registry change.
- **Golden-render tests for the shared findings emitters** — `tests/test-golden-emitters.sh`
  pins the full output shape of `emit-json.sh` and `emit-sarif.sh` against checked-in golden
  files under `tests/golden/`, so any regression in the emitted JSON/SARIF structure fails
  loudly (the prior field-probe test only checked three fields). The `runAt` timestamp is
  normalized; regenerate the goldens with `UPDATE_GOLDEN=1`. Test-only.
- **Process-skill deferral policy** — new `skills/magento2-context/references/process-skills.md`
  defines when a `magento2-*` orchestrator may defer to a generic session process skill (and when
  it must not); `magento2-feature-implement` and `magento2-bug-fix` point at it.
- **`LICENSE`** — the MIT license text the manifest already declared.
- **`tests/test-skill-count-consistency.sh`** — pins every "N skills" claim in the README/docs to
  the actual skill count; the bash-syntax test and CI shellcheck now also scan `hooks/`.

### Fixed

- Skill-count drift in the README and developer docs (now consistently **18 skills**).

### Changed

- Enriched `.claude-plugin/plugin.json` metadata (added `category`, broadened `keywords`).

## [1.7.0] — 2026-06-16 — `magento2-adminhtml-form`: adminhtml UI-component form generator

### New skill: `magento2-adminhtml-form` 1.0.0

Generator for adminhtml UI-component edit forms — fills the admin-forms gap between
`magento2-module-create` (basic admin stub) and `magento2-frontend-create` (storefront-only). The
team's recurring pain point: hand-rolling a new admin edit form and hitting silent "blank form" /
"save does nothing" failures.

- Declarative `view/adminhtml/ui_component/{entity}_form.xml` + `DataProvider`
  (`AbstractDataProvider` + `DataPersistorInterface`, `getData()` keyed by entity id) +
  New/Edit/Save/Delete controllers + the required button blocks, wired to an existing listing.
  Optional modifier/Pool, WYSIWYG, toggle, dynamic-rows, and image/file uploader surfaces.
- 17 templates, 10 reference docs, `scripts/verify-form.sh`. Built test-first: a RED baseline
  captured an unaided agent's failure modes, the templates were written to eliminate exactly those,
  and GREEN was verified via the repo template-lint harness (`php -l` + `xmllint` on every template).
- Bakes in the five-name blank-form **naming contract**, flat-post Save (empty id → `null`),
  `acl.xml` **without** the invalid `translate` attribute, canonical WYSIWYG/toggle fields, and
  Open-Source-vs-Adobe-Commerce gating (content staging / B2B / Page Builder).
- Registered in `skill-versioning.md` (1.0.0) and the README skills table (now 18 skills). Shipped
  in plugin **1.7.0** — `plugin.json` / `marketplace.json` bumped 1.6.0 → 1.7.0.

## [1.6.0] — 2026-06-16 — Plan vs. task-record split in the feature orchestrator

### `plan.md` / task-record de-duplication (`magento2-feature-implement` 2.7.0 → 2.8.0)

The execution plan and the detailed task records no longer overlap. `plan.md` is now strictly the
resumable **index** — Mermaid diagrams, the `## Current State` checklist, the Smoke Iterations
block, and the summary table. The **detailed task records** (type, target, dependencies, included
changes, risks, acceptance criteria) live only in `tasks.md` (≤ 5 tasks) or `tasks/` (> 5 tasks).

- The `templates/task-list.md` template was renamed to `templates/plan.md` (index only); a new
  `templates/task-record.md` holds the detailed records.
- Records are now written **before** the Phase 4 approval gate, alongside `plan.md`, so the user
  reviews the full task detail before approving. The previous "records written only after approval"
  carve-out is removed — `plan.md` and the task records both follow one save-before-present rule,
  and on a change-request both are revised in sync.
- New placeholder tokens `{ID}` / `{NNN}` / `{kebab-title}` registered in `placeholder-schema.md`.
- Version bumped in the three emitting templates (`feature-blueprint.md`, `plan.md`,
  `final-report.md`).

## [1.5.1] — 2026-06-15 — Docs: test-first discipline across the developer docs

Documentation-only release. Developer docs under `docs/` now cover the v1.5.0 test-first
changes. No skill, template, or behaviour changes — skill versions are unchanged.

- **Configuration** — documents the `MAGENTO2_FI_TDD` env var and the
  `Feature implement: tdd = on` `CLAUDE.md` hint.
- **Skills reference** — `--tdd` opt-in on `magento2-feature-implement`; the
  `magento2-data-migration` and `magento2-eav-attribute` phase lists now show the
  test-first RED→GREEN steps; `tdd-discipline.md` listed among the shared `magento2-context`
  references; `magento2-test-generate` framed as the backfiller for existing code.
- **Flows and scenarios** — test-first added to the shared-infrastructure list and the
  feature-implementation flow; new **Test-first builders (data-migration, eav-attribute)**
  section with a red → green → refactor diagram; a TDD note in Scenario 1.
- **Daily workflows / New project guide / Getting started** — TDD-mode recipe, test-first
  EAV/data-patch recipes, backfiller-vs-test-first framing, and a house-style safety note.

## [1.5.0] — 2026-06-15 — Test-first discipline widened across the build flow

Test-driven development moves from a single skill (`magento2-bug-fix`) to a shared, opt-in
discipline used by the feature orchestrator and the data/EAV builders. Tests for behaviour are
now written *before* the code, watched to fail, then turned green — instead of generated after.

### Shared test-first discipline (`magento2-context` reference — no version bump)
- New `skills/magento2-context/references/tdd-discipline.md` defines the red → green → refactor
  loop, the **behaviour/boilerplate line** (what is written test-first vs. exempt scaffold/config),
  the interface-first seam for bulk-scaffolded code, Magento unit/integration specifics, and a
  tiered fallback when no test DB is available. `magento2-bug-fix` now points at it as the single
  source instead of owning the prose.
- `magento2-context` is **not** version-bumped: adding a cross-cutting reference doc does not
  change its resolved JSON/schema/probes.

### Opt-in TDD mode for the orchestrator (`magento2-feature-implement` 2.6.0 → 2.7.0)
- New **TDD mode** — `--tdd` (also `CLAUDE.md: Feature implement: tdd = on` / `MAGENTO2_FI_TDD=1`),
  default **off**, `spike` mode always exempt. New `references/tdd-mode.md`.
- Phase 5 `M*`/`X*` behaviour-bearing classes are implemented test-first (scaffold signature →
  failing test → minimal body). Phase 4 acceptance criteria become the RED test list. The `T*`
  task becomes a coverage top-up rather than the first author of behaviour tests.

### Test-first data patches (`magento2-data-migration` 1.1.1 → 1.2.0)
- Phase 2 is now **Test First, then Generate**: a failing integration test asserts post-migration
  state **and idempotency** (apply twice → identical) before the patch body; tiered unit fallback
  when no test DB is available; Phase 3 runs the test; new acceptance criterion + test path in the
  report.

### Test-first EAV attributes (`magento2-eav-attribute` 1.1.2 → 1.2.0)
- Phase 3 is now **Test First, then Generate**: a failing integration test asserts the attribute's
  scope/input-type/wiring **and** idempotency before the patch; behavioural source/backend models
  get a test-first unit test; new acceptance criterion + test path in the report.

### Unchanged by design
- `magento2-test-generate` keeps its role as the backfiller for modules that have **no** tests.
- `magento2-module-review` gains no test-first gate, so it stays usable on test-less modules.

## [1.4.0] — 2026-06-15 — feature-implement keeps plan.md Current State current

Reliable `## Current State` maintenance during `magento2-feature-implement` execution, so
interrupted runs resume correctly instead of redoing completed work.

### `plan.md` Current State is kept up to date during execution (`magento2-feature-implement` 2.5.0 → 2.6.0)
- The "mark each task `[x]` in `plan.md`" rule is now a **Per-task completion protocol** woven
  directly into the Phase 5 per-task execution loop. Every task type (M/X/R/T/E/G/V/D) ends with
  an explicit "→ run the Per-task completion protocol" step, framed as a gate: a task is not done
  until its checkbox is flipped and `plan.md` saved, and the next task does not start until then.
  Previously the rule lived only in the Feature-Folder preamble and the resume paragraph, so a
  normal run — and especially an `extend`-mode run — finished tasks without ever advancing
  `## Current State`, which then broke resume.
- Resolved an `extend`-mode contradiction: `SKILL.md` said `extend` skipped Phases 3-4 (so no
  `plan.md` / `## Current State` was maintained), while `references/modes.md` kept a shortened
  Phase 4. `extend` now skips **Phase 3 only** and keeps a minimal Phase 4 that writes `plan.md`
  with a `## Current State` checklist. `modes.md` extend/hotfix pipelines name the protocol
  (hotfix has no `plan.md`, by design).
- Added a Current-State **reconciliation safety net** at Phase 6 start: any completed Phase 5
  task still shown unchecked is flipped to `[x]` before the smoke loop runs.

## [1.3.0] — 2026-06-12 — review findings route to the owning skill

Deterministic remediation routing for `magento2-module-review`: acting on review findings now
dispatches each item to the skill that owns the work instead of fixing everything inline.

### Review fix-routing — findings route to the owning skill (`magento2-module-review` 2.2.3 → 2.3.0)
- New **Fix Routing** table in `magento2-module-review`: when the user proceeds with review
  findings or recommendations, each item is routed deterministically — behavioural and security
  defects to `magento2-bug-fix`, functionality/schema changes to `magento2-feature-implement`
  (`--mode=extend`), coverage gaps to `magento2-test-generate`, and performance/security-scoping/
  data/upgrade/i18n/frontend items to their audit or builder skills. Inline fixing in step 6 is
  reserved for style/PHPDoc-class items and now explicitly includes Low severity (previously
  Low findings were silently dropped from fix passes).
- Both report templates (`report-template.md`, `report.html`) require every Recommended Next
  Step to name its executing skill, so reports stay actionable across sessions.
- Diff-mode reviews invoked from `magento2-feature-implement` / `magento2-bug-fix` /
  `magento2-module-upgrade` return findings to the calling skill — the caller owns remediation,
  preventing routing recursion.

## [1.2.0] — 2026-06-12 — project-root artifacts, approval-gate hardening, PER-CS/Magento2 templates

Artifact-location and approval-gate corrections to the feature workflow, a PER-CS-3.0 coding-style
baseline with Magento-2 precedence, and a full PHP-template compliance pass (generated PHP now
passes `phpcs --standard=Magento2` with zero errors).

### Artifact location — `.docs/` anchored at the project root
- `.docs/` artifacts are now explicitly anchored at the **project working directory**
  (`{project_root}/.docs`) and never written under `{magento_root}`/`app/code`, even when a
  step changes the shell cwd. The context hub gains `project_root` and `docs_root` JSON fields
  and an **Artifact location** Core Rule; `findings-schema.md` and every standalone `.docs`
  writer (review, bug-fix, i18n, eav-attribute, test-generate, module-upgrade, deploy,
  performance-audit, debug) point to it. (`magento2-context` 1.4.0 → 1.5.0.)
- `emit-json.sh` and `build-findings.sh` gain a `DOCS_ROOT` knob (default `.docs`) so an
  in-`src/` cwd cannot redirect findings into the Magento tree. (`magento2-module-review`
  2.2.1 → 2.2.2; `magento2-performance-audit` 1.1.0 → 1.1.1.)

### Feature workflow — save-before-present and plan/task gating (`magento2-feature-implement` 2.4.0 → 2.5.0)
- **Blueprint always saved before review:** Phase 2 now writes `blueprint.md` to disk and
  confirms it exists *before* presenting it, and cites the path. No more presenting a blueprint
  that lives only in the chat.
- **`plan.md` saved for review before the approval gate:** Phase 4 writes `plan.md`
  (`Status: Awaiting Approval`) and confirms it on disk *before* presenting it — the user
  reviews the file. Detailed task records (`tasks.md` / `tasks/`) are written **only after** the
  plan is approved. `task-breakdown-guide.md` corrected to match the new ordering.
- **Per-task files carry an execution-order prefix:** `{ID}-{kebab-title}.md` →
  `{NNN}-{ID}-{kebab-title}.md`, where `{NNN}` is a zero-padded index (`001`, `002`, …) from the
  dependency order. Tasks in the same parallel wave share the same `{NNN}`, so the folder sorts
  into execution order and surfaces parallel groups at a glance.

### Coding style — PER-CS 3.0 baseline with Magento 2 precedence
- New shared reference `magento2-context/references/php-coding-style.md`: generated/modified PHP
  follows **PER Coding Style (PER-CS) 3.0** as the baseline; where it conflicts with the Magento 2
  coding standard or framework requirements, **Magento 2 wins**. `--standard=Magento2` PHPCS
  remains the single enforcement gate — this is generation/review guidance, not a second ruleset.
  Wired into `magento2-module-create` (Step 4 generation rules) and `magento2-module-review`
  (`phpdoc-code-style.md` lens), with one-line pointers from graphql-create, eav-attribute,
  data-migration, bug-fix, and frontend-create. (`magento2-context` 1.5.0 → 1.6.0;
  `magento2-module-create` 1.6.0 → 1.7.0; `magento2-module-review` 2.2.2 → 2.2.3.)

### PHP templates — PER-CS / Magento-2 compliance
- Audited all 64 PHP templates with the authoritative `Magento2` PHPCS standard and PSR-12
  (PER-CS proxy). Generated PHP now passes `--standard=Magento2` with **0 errors** (was 19+).
  Fixes: split multiple-`use`-on-one-line, joined `private`-keyword splits, corrected broken
  method-body indentation; added/repaired PHPDoc (multi-line method docblocks, short descriptions,
  missing `@param`, `@var` on plain-typed test properties); simplified unparseable array-shape
  `@param` types; **removed `final`** from all 19 template classes (Magento prohibits `final`).
  Residual: 10 warnings on intersection-typed mock properties — a known sniff limitation,
  documented in `php-coding-style.md` (*Known Sniff Limitations*), left intentionally.
  (`magento2-bug-fix` 1.0.1 → 1.0.2, `magento2-data-migration` 1.1.0 → 1.1.1,
  `magento2-eav-attribute` 1.1.1 → 1.1.2, `magento2-graphql-create` 1.0.1 → 1.0.2,
  `magento2-test-generate` 1.1.0 → 1.1.1.)

## [1.1.0] — 2026-06-12 — skill-library hardening pass

A broad correctness, consistency, and portability pass across the skill suite, grouped by
workstream below. (Issue-ID labels such as `CTX-1` / `EAV-1` come from an internal audit.)

### Workstream A — Unblock & hub contract
- **EAV-1:** removed 4 leading spaces before the opening `---` in
  `magento2-eav-attribute/SKILL.md` so the skill registers again (was silently absent).
  (`magento2-eav-attribute` 1.1.0 → 1.1.1.)
- **CTX-1:** the context hub now emits `runner: ""` (empty string) in bare-PHP mode
  instead of JSON `null`; consumers compose `${runner} php ...`, so `null` had produced
  the literal command `null php -r ...` (exit 127). JSON `null` is reserved for the
  no-environment case. (`magento2-context` 1.3.0 → 1.4.0.)
- **FI-4:** trimmed `magento2-feature-implement` frontmatter description to ≤1024 chars.
  (`magento2-feature-implement` 2.3.0 → 2.3.1.)
- **TEST-1:** new `tests/test-skill-frontmatter.sh` validates the opening `---`, `name:`
  ↔ directory match, and a non-empty `description:` ≤1024 chars for every skill.
- **TEST-2:** `tests/test-context-resolver.sh` now asserts the runner contract
  (`runner_kind != null` on a PHP host; `bare ⇒ runner == ""`); the unreachable
  `theme == custom` check is replaced with a real honest-gap assertion + tombstone note.
- **Harness:** `tests/run-all.sh` recognises exit 77 as SKIP (counted separately) and
  uses `mktemp` for its scratch file; `test-version-registry-consistency.sh` now also
  checks `"skillVersion"` JSON literals under each skill's `scripts/` (TEST-3).

### Workstream B — Broken generated code & fatal scripts (`magento2-module-create` 1.5.1 → 1.6.0)
- **MC-1:** `verify-created.sh` no longer flags every PHPDoc `@tag` as a forbidden
  construct (the `@` pattern now targets only the error-suppression operator), so compliant
  modules stop failing Category 4.
- **MC-2:** replaced `((var++))` with `var=$((var+1))` and guarded lint command
  substitutions with `|| true`, so the scan runs to completion and prints its summary
  instead of aborting at the first finding under `set -e`.
- **MC-3:** corrected `graphql-batch-resolver.php` to the real
  `BatchResolverInterface::resolve(ContextInterface, Field, array)` signature.
- **MC-4:** `model-entity.php` now extends `AbstractExtensibleModel` (the base that actually
  provides `_getExtensionAttributes()`/`_setExtensionAttributes()`).
- **MC-5:** `acl.xml` now declares the `::view`/`::manage` resources `webapi.xml` references
  (REST routes no longer 401).
- **MC-6:** added the missing admin-form button templates (`GenericButton`, Back/Save/
  SaveAndContinue/Delete) and split the form-vs-grid data providers (`{Entity}FormDataProvider`
  is form-shaped; the listing provider now returns grid shape).
- **MC-7:** added `repository.php` and `search-results-interface.php` templates and aligned
  `test-repository.php` (CollectionProcessor-based constructor).
- **MC-8:** fixed the self-contradictory `test-observer.php` (real `never()`/`once()`
  assertions; observer fetches the event so the catch path is reachable).
- **GQL-1 (security):** corrected the inverted `getUserType()` table in `auth-patterns.md`
  to `UserContextInterface` semantics (admin = 2, not 3) so admin-only resolvers gate admins,
  not customers. Also fixed GQL-3 (no schema-level auth directive) and GQL-4
  (`getWebsiteId()` not `getStores()`).
- **FE-1:** fixed `alpine-component.phtml` JS escaping (escapeJs inside a quoted literal).
- **DEP-1:** deploy preflight `setup:db:status` now passes on ordinary pending changes
  (applied by `setup:upgrade`) and only fails on downgrade/manual-action states.
- **DEP-2:** `snapshot.sh` gained `--include-db` (mysqldump) and the rollback docs now state
  that a code-only revert is lossy for schema/data patches.
- **DEP-7:** preflight PHPUnit check runs only on modules that ship `Test/Unit` and records
  `skipped`/non-required when phpunit or tests are absent (test-less modules can deploy).
- **DM-1/DM-2:** idempotency recipes use `hash('sha256', …)` and read via
  `ScopeConfigInterface` (the writer has no read method).
- **DM-4:** the importer counts a ragged CSV row as one failed row instead of aborting.
- **DM-5:** the transformation patch uses keyset-paginated chunks and marks only the
  processed ids migrated (no whole-table load; no silent data loss under concurrent writes).
- **UPG-1/UPG-2:** corrected the PHP-matrix facts (implicit-nullable deprecation is 8.4 not
  8.1, `mt_rand()` not removed) and the 2.4.8 PHP floor (8.3, not 8.2); added a
  supported-PHP-per-Magento table.

### Workstream C — Fabrication purge & fact-check
- **graphql-create** (1.0.0 → 1.0.1): removed fabricated batch-resolver wiring
  (`BatchResolverFactory`, `BatchedResolverProvider`, `@doc(batch:)`), `DataLoaderInterface`,
  and `dev:graphql:schema-diff`; fixed the `SearchResultPageInfo` and `Magento_PageCache`
  references.
- **module-upgrade** (1.0.0 → 1.1.0): replaced the fabricated `magento/rector-rules-magento`
  / `MagentoLevelSetList` / `rector --only` / `m2-coding-standard` with the real
  `rector/rector` + `SetList`/`withRules` and `phpcs --standard=Magento2`; added the Adobe
  UCT tool; fixed `composer why-not` to the product metapackage; added `status: live|
  illustrative` markers to the version matrices and fixed the deprecation-map errors.
- **release** (1.0.1 → 1.1.0): replaced the fictional `composer publish` and the fabricated
  GitHub-Packages Composer endpoint with real Private Packagist / Satis / VCS flows;
  path-filtered the per-module `git log`; fixed `tag.gpgsign` and the RC-tag sort caveat.
- **security-audit** (1.1.0 → 1.2.0): replaced the invented EQP binaries / EQP-1…14 ids with
  the real `phpcs --standard=Magento2` (`magento/magento-coding-standard`) flow and real
  sniff codes; retired-docs links fixed.

### Workstream D — Scanner & script robustness
- **SEC-1:** `cve-scan.sh` no longer appends `{}` to composer-audit output (which dropped
  every advisory exactly when advisories existed); parse failures now surface in
  `scanner_errors` instead of silently dropping findings.
- **SEC-2:** the CVE mini-YAML parser is now indent-relative, so naturally-nested entries
  parse (and a loud warning fires if entries exist but none parse).
- **SEC-3:** gitleaks now writes to `--report-path` and the result is read from that file;
  exit-code 1 (leaks found) is handled and tool errors fall through instead of exiting 0
  empty.
- **SEC-7:** completed the fallback regex pack (incl. the 3 Magento-specific patterns), added
  canonical-example/placeholder filtering, and mapped trufflehog severity off the Verified flag.
- **performance-audit** (1.0.1 → 1.1.0), **module-review** (2.2.0 → 2.2.1), **debug**
  (1.0.0 → 1.1.0), **test-generate** (1.0.0 → 1.1.0), **i18n** (1.1.0 → 1.2.0): scanner and
  template fixes (PERF-1 runtime-merge, PERF-2/3 static patterns; REV-1 SARIF null `helpUri`,
  REV-2 per-file `php -l`; DBG-1 root-aware walks, DBG-3 Monolog-2 timestamp; TG-1 real
  idempotency assertion, TG-4 coverage dedup; I18N-1 quote-aware extraction, I18N-3/4 sidecar
  obsolete handling).

### Workstream E — Harness hardening
- **TEST-4:** reference-integrity recognises the `magento2-<skill>/…` cross-ref form and
  resolves it precisely; the two known dangling refs are fixed.
- New tests: `test-skill-frontmatter.sh`, `test-plugin-marketplace-sync.sh`,
  `test-context-layout-override.sh` (src-layout + override + cache). CI gained a `shellcheck`
  job and `workflow_dispatch`. `scanner_errors` documented in `findings-schema.md`.
- Plugin unit version bumped 1.0.0 → 1.1.0 (`plugin.json` + `marketplace.json`).

### Documentation
- New developer documentation set under `docs/`: getting started, daily workflows,
  new-project guide, flows & scenarios (with Mermaid phase diagrams, approval-gate map,
  artifact map, end-to-end scenarios), per-skill reference, and configuration/CI guide.
- `README.md` gained a "First steps" quickstart for first-time users and a Documentation
  section linking the new docs. (PRs #2, #3.)

### Workstream F — Consistency, dedup & stale references
- Purged stale slash-command names (`/validate`, `/deploy`, `/module-review`, `/observer`) and
  the non-existent `frontend-create (augment)` routing; unified the commit-format rule
  (no hard-coded versions in commits); added `-c dev/tests/unit/phpunit.xml.dist` to every
  phpunit invocation; aligned `reproduction-patterns.md` with the failing-test rule; corrected
  the EAV product setup-factory table and the false "no duplication" claim.
  (`magento2-bug-fix` 1.0.0 → 1.0.1.)
- **F1 (placeholder schema):** `placeholder-schema.md` regenerated from the de-facto token set
  (172 tokens, organised, with a machine-readable Registry block); normalised the clear
  case-variant duplicates (`{vendor-lower}`/`{vendorLower}`/`{theme-lower}` → snake_case); new
  `tests/test-placeholder-tokens.sh` enforces the registry (the previously-missing unknown-token
  lint).
- **F2 (template single-sourcing):** deleted module-create's three **unguarded** EAV patch
  templates and repointed its surfaces to the canonical, idempotency-guarded
  `magento2-eav-attribute` copies; reconciled the data-patch self-skipping doctrine (default =
  rely on `patch_list`; EAV patches guard because `addAttribute()` isn't re-run-safe); renamed
  frontend-create's `email-templates.xml` → `email_templates.xml` (matches the real Magento
  config + module-create); noted graphql-create as canonical for complex batch resolvers.
- Fixed three more IDE-formatter-corrupted PHP templates (dropped `use {Vendor}\…` prefixes,
  which `php -l` accepts as valid garbage) and added `tests/test-template-orphan-use.sh` so
  that corruption class can never ship silently again.
- **F9 (log-reference merge):** `magento2-debug/references/log-locations.md` is now the single
  canonical log-path catalogue (it absorbed bug-fix's grep-patterns-by-symptom and
  what-to-save sections); `magento2-bug-fix/references/log-targets.md` is reduced to a pointer
  plus the bug-fix-specific collect path. Removed two fabricated claims in the process (the
  non-standard `var/log/connection.log` row, and the false "`dev:di:info` truncates logs"
  statement — `dev:di:info` is unrelated to logs).

### Workstream G — Portability & layout/runner awareness
- Context tool probe made layout- and runner-aware (`magento2-context` 1.2.0 → 1.3.0;
  landed after the 1.0.0 tag, predates the 1.4.0 work below).
- **CTX-4:** the context resolver is macOS/BSD-safe (SHA-256 fallback chain; awk instead of
  GNU `sed \U`; literal-tab escaping) — it previously hard-exited on stock macOS.
- **CTX-5/6/7/8/3:** root detected before vendor; layout-aware bare `magento_cli`; Commerce
  Cloud + Mage-OS editions; broader compose service-name match; cache TTL + atomic write.
  (Folded into `magento2-context` 1.4.0.)
- **DEP/G6:** deploy `execute-plan.sh` uses a portable `now_ms()` and escapes backslashes in
  its JSON (DEP-6).

### Workstream H — feature-implement & modernization (`magento2-feature-implement` 2.3.1 → 2.4.0, `magento2-debug` 1.1.0 → 1.2.0)
- **FI-2 (Critical):** the smoke-browser raw-CDP fallback no longer fake-passes — it exits 78
  (skipped/unverified) instead of returning hardcoded 200s.
- **FI-1 (Critical):** the smoke-baseline death-march is fixed — the S8 criterion is "no
  new/unresolved exception groups" instead of the unsatisfiable "diff is empty".
- **FI-3:** feature-implement invokes `magento2-context` instead of hand-rolling a probe.
- **FI-7/8/9/10:** `admin-login` saves cookies (and `require("fs")` → ESM import); a
  Puppeteer→Playwright adapter makes the second backend work; admin path is configurable
  (`--admin-path`) and the login heuristic checks for the login form rather than a hardcoded
  `/admin`; S4/S5/S9 acceptance text downgraded to what the script actually does.
- **FI-5/FI-m:** Phase-6B duplicated/drifted suite tables collapsed to reference pointers
  (SKILL.md 625 → ~565 lines); vendor-name leaks (`muonXyz`, `Muon`) replaced with generic
  examples; the CLAUDE.md-as-password risk and the `app/etc/env.php` src-layout path fixed.
- **CTX-2:** active-theme detection prefers a non-base registered theme (was steering Hyva/
  custom sites to Luma); **FE-2/FE-3:** theme-activation guidance + theme-composer constraint.
- **H7 (sub-agent):** `#[DataFixture]`-first integration patterns + MFTF maintenance caveat.
- **H10:** added `magento2-debug/scripts/snapshot.sh` so the `snapshot` mode has an
  implementation (read-only, context-aware).
- **H11:** README + CHANGELOG refreshed (`M2_CACHE_TTL`, the new harness checks).

## [1.0.0] — 2026-05-29

First packaged release: the `magento2-*` skills collection as an installable Claude Code
plugin distributed via the `muon-m2` marketplace (this repo).

### Added
- `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` — the repo is its own
  marketplace; skills auto-discovered from `skills/`.
- Per-project environment overrides for `magento2-context`: `M2_PHP_CONTAINER` /
  `M2_MAGENTO_ROOT` env vars and `.claude/m2.json` (`php_container`, `magento_root`).
- Reference-integrity test now validates `${CLAUDE_SKILL_DIR}` / `${CLAUDE_PLUGIN_ROOT}`
  script paths.

### Changed
- **Portability:** removed the hardcoded `battlefield-php` container name; runner detection
  now resolves via env > `.claude/m2.json` > generic name patterns. Magento root detects
  `.`-vs-`src` layout instead of assuming `src`. (`magento2-context` 1.1.0 → 1.2.0.)
- Script defaults (preflight, build-findings, secret/cve/cross-module scans) auto-detect
  `app/code` / `composer.lock` rather than assuming `src/`.
- Doc/template path examples use `{ctx.magento_root}/app/code` instead of `src/app/code`.
- Bundled-script invocations in SKILL.md use `${CLAUDE_SKILL_DIR}` / `${CLAUDE_PLUGIN_ROOT}`.
- Repo layout: skills moved to top-level `skills/`, harness to `tests/`.
- LF line endings enforced via `.gitattributes`.

Skill names retain the `magento2-` prefix (collision safety); plugin invocation is
`magento2-tools:magento2-<skill>`.
