---
name: debug
version: 2.0.1
description: >-
  Inspect a Magento 2 store without changing code: rank its errors by module, read logs, trace plugins
  or observers, walk the DI graph, find slow queries, snapshot indexer/queue/cron state, set up Xdebug.
  To repair a bug use fix; for ranked performance findings use perf-audit.
---

# Magento 2 Debug

Read-only debugging assistant. Surfaces information that's expensive to gather manually
and easy to misread.

## Core Rules

- **Read-only by default.** This skill does not edit source code. If the user wants
  remediation, redirect to `fix` or `perf-audit`.
- **Mode-driven.** Each invocation picks one mode based on the user's request.
- **Static-first where possible.** `trace` and `di` modes work entirely off the source
  tree; runtime modes (`errors`, `logs`, `slow-queries`, `snapshot`) need filesystem/CLI access.
- **Log text is customer data.** Print and save only what `errors.sh` and `log-triage.sh` print: they replace emails,
  tokens, ids and addresses. Do not open a log with Read, `cat` or `grep` to show an entry. The scripts cannot recognise
  a person's name inside a sentence: leave one out of your answer.
- **De-dupe noisy output.** Log triage groups by error signature; slow-query analysis
  groups by query pattern. Don't dump raw output into the conversation.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). The scripts read `magento_cli`, `runner`, `magento_root` and `module_dir` from its cache, and
`--save` uses `{ctx.docs_root}`.

### Phase 1 — Run the mode

Pick one mode from the request and run it as its section under "Modes" describes.

### Phase 2 — Report

Print the diagnostic report as Markdown. With `--save`, also write it to the file named in Outputs.

## Modes

### `errors`

```
/debug errors --since=24h --module=Acme_Shop
```

Which errors does the store have, and whose code are they in? The first mode to use for "something is broken". Reads all
of `var/log` (also rotated and `.gz`) and `var/report`.

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/errors.sh [--since=24h] [--module=Vendor_Module] [--limit=10] [--sort=count|newest] [--format=json]
```

It prints one block per group: count, exception and masked message, module with class and `file:line`, times, log files,
and the next step. Show the groups as printed. `--limit=0` shows all.

- **Exit code 1:** something was not read. Repeat the `NOT READ` lines. "nothing to read" is not "no errors": ask where
  the logs are, for example in a container, and pass `--root=<dir>`.
- **"file is not in this tree":** the entry is older than the code, or comes from another installation. Say so.
- **The next step is a suggestion.** Do not start `fix` or `perf-audit` without being asked.

### `logs`

```
/debug logs --since=1h --pattern="checkout"
```

Searches one log file: any level, any text log, with a pattern. Use it when you know the file or the word to look for,
or when `errors` says that a file is not in the format of a Magento log.

`bash ${CLAUDE_SKILL_DIR}/scripts/log-triage.sh <log-file> [<pattern>] [--since=<ISO date>]` prints the 20 most frequent
entries with count, first and last time. `not_read` says what was left out. Read `references/log-locations.md` when the
symptom is not in the default logs.

### `trace`

```
/debug trace --event=checkout_submit_all_after
/debug trace --method='Magento\Catalog\Model\Product::save'
/debug trace --class='Magento\Catalog\Api\ProductRepositoryInterface'
```

For an event: all observers, with area and module. For a method: all plugins on its class. For a class: which
`<preference>` is used.

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/wiring-query.sh --event=<event>
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/wiring-query.sh --class='<class or class::method>'
```

Each line has area, module and `file:line`: plugins by `sortOrder`, the rest in load order. A `=>` line gives the result where several modules declare the
same name: the class that runs, its `sortOrder`, or "disabled". Long sections are cut at 12 lines: add `--limit=0`.

- **A method:** the index knows the plugin class, not its methods. Look in each plugin class for
  `before{Method}`, `around{Method}` and `after{Method}`, and report those that are there.
- **Parents and interfaces:** a class also inherits their plugins. Query those names too, and name each one you asked.
- **Exit code 1 with an `INCOMPLETE` line:** the files it names could not be read. Check them with grep and say so.
- **Exit code 2:** no Magento root was found. Nothing was searched, which is not "no plugins".

Output: Mermaid sequence diagram of the actual call chain. Read `references/event-catalog.md` when the event name is not
known.

### `di`

```
/debug di --for='Magento\Catalog\Api\ProductRepositoryInterface'
```

Shows the DI graph of a type: preferences, plugins on the resolved type, constructor arguments, virtual types.
Useful when wondering "why is Magento using this implementation?"

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/wiring-query.sh --class='<class>'
```

For an interface, ask again with the class that is marked `used`: the plugins on it are part of the answer. Gaps and exit
codes: as in `trace`. Read `references/di-graph-walk.md` when the result does not explain the class that is used.

### `slow-queries`

```
/debug slow-queries --since=24h
```

Reads MySQL slow log (path configurable). Groups queries by signature (replaces literals
with placeholders). Top 20 by total time + per-query suggestions:

- Missing index inferred from WHERE columns
- WHERE on non-indexed columns
- Table scan hint
- Repeat-query pattern hint

The log is on the database server, not in the PHP container. Read `references/slow-query-patterns.md` first: it says
how to reach the database through `{ctx.runner}` and how to fetch the log. Then
`bash ${CLAUDE_SKILL_DIR}/scripts/slow-query-parse.sh <slow-log>` prints the groups.

### `snapshot`

```
/debug snapshot
```

One-shot system snapshot:

- Indexer status + mode
- Cache type status
- Queue consumers + backlog
- Pending cron jobs
- Magento mode (developer/production)
- Maintenance flag
- DB version
- PHP version + extensions
- `composer outdated`

`bash ${CLAUDE_SKILL_DIR}/scripts/snapshot.sh` prints it as Markdown, ready for a ticket. It changes nothing, and a probe
that cannot run says so. `references/snapshot-format.md` explains a section.

### `xdebug`

```
/debug xdebug
```

- Check the Xdebug config where Xdebug runs: `{ctx.stack_profile.xdebug_runner}` when the context has one, else
  `{ctx.runner}`. With an `xdebug_runner`, the PHP service has no Xdebug by design, a request is debugged when it
  carries the `XDEBUG_SESSION` cookie, and there is nothing to toggle
- Verify port 9003 + IDE-side path mapping (container Magento root to `{ctx.magento_root}` on the host)
- Without an `xdebug_runner`: toggle Xdebug on/off (delegating to Makefile / project script if present)

Read `references/xdebug-troubleshooting.md` first. It has the checklist.

## Inputs

```
/debug <mode> [mode-specific flags]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

Common flags:

- `--since=<duration>` — `1h`, `24h`, `7d`. `errors` also takes a date
- `--sort=count|newest`, `--limit=<n>` — `errors` only
- `--pattern=<text>` — `logs` only
- `--module=<Vendor>_<Module>` — constrain scope
- `--format=markdown|json` — what to print
- `--save` — also write the report to the file named in Outputs
- `--docs-root=<path>` — where `--save` writes, see `{output_root}` in Outputs

## Outputs

- Markdown to conversation (always)
- With `--save`, also
  `{output_root}/debug/{Vendor}_{Module}-debug-{mode}-{date}.md` when `--module` is given, else
  `{output_root}/debug/debug-{mode}-{date}.md`

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/log-locations.md` — `logs`: default log paths + variations.
- `references/event-catalog.md` — `trace`: common Magento events.
- `references/slow-query-patterns.md` — `slow-queries`: known patterns + index suggestions.
- `references/di-graph-walk.md` — `di`: di.xml graph walking technique.
- `references/snapshot-format.md` — `snapshot`: snapshot section structure.
- `references/xdebug-troubleshooting.md` — `xdebug`: Xdebug config + common issues.

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/errors.sh` — errors of all logs and report files, by module.
- `${CLAUDE_SKILL_DIR}/scripts/log-triage.sh` — group the entries of one log file.
- `${CLAUDE_SKILL_DIR}/scripts/slow-query-parse.sh` — MySQL slow-log parser.
- `${CLAUDE_SKILL_DIR}/scripts/snapshot.sh` — system snapshot for the `snapshot` mode.
- `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/wiring-query.sh` — answers `trace` and `di` from the wiring index.

## Acceptance Criteria

- Each mode runs without writing to source code. `trace` and `di` write only `.claude/.cache/wiring.json`,
  `errors` writes nothing without `--save`.
- Files that could not be read are named in the answer.
- Failure to read a log file degrades gracefully (reports "log not readable" rather than
  crashing).
- `trace` mode produces output matching `bin/magento dev:di:info` where the CLI is
  available, and is correct from static inspection alone otherwise.

## Notes

To act on a finding, suggest the next skill:

- defects → `fix`
- slow-query patterns → `perf-audit`
- DI collisions → `security`

## Related Skills

| Phase                                               | Skill              |
|-----------------------------------------------------|--------------------|
| 0                                                   | `context` |
| (none — output is the deliverable; no code changes) |                    |
