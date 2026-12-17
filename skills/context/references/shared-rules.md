# Shared rules

Rules that many skills share, complete enough to work from. A skill that generates code reads this file once
per conversation, before Phase 1; the others carry the short form and need it only in a doubtful case. The
files named below hold the detail: open one only in the case given with it.

## Every skill

- **Run scripts, do not read them.** `--help` shows the inputs. The SKILL.md shows the command and what it
  prints. Read a script only to repair it.
- **One reference at a time.** Open a file from `references/` at the phase that names it. Never print them
  all. A file that is already in the conversation needs no second read, except after a context compaction.
- **Output root.** `{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`). It belongs to
  the project root, never under `{ctx.magento_root}`, `app/code` or a module directory. Each skill writes in
  its own category folder below it. Pass the value again on every script call (`DOCS_ROOT=…`) and to every
  skill you call: an `export` does not last. Names and folders: `artifact-layout.md`, when a skill does not
  show the full path.
- **No report replaces an earlier one.** Take the base name a script prints. Without a script, use the next
  free number: `…-2`, `…-3`.

## Skills that write code

### Source of truth

Take conventions, shapes and wiring from these sources, and stop at the first that answers:

1. Project overrides: `.claude/m2/rules.md`, and `.claude/m2/templates/{skill}/{file}` in place of the plugin's
   template of that name. Look for both once, before generating. Corrections to the theme facts are in
   `.claude/m2/themes/`; `theme-preset.sh` applies them.
2. The skill's templates.
3. The skill's references and the shared ones.
4. What you know of the Magento 2 framework.
5. `developer.adobe.com`, then `devdocs.magento.com`, only for a framework fact that is still uncertain. No
   other host. When they cannot be reached, go on with 4 and say so.

Never read, grep or "study" other modules under `app/code`, `vendor/` or Magento core to learn how something
is done: they may be deprecated, unfinished or third-party. You may read only:

- the target of the operation: the module, class or entity that is extended;
- from a module that the new code declares as a dependency or that the user named, the one contract it must
  satisfy: an `Api/` interface, an event name, a method signature;
- the directory names directly under `app/code`, to find the vendor prefix.

A target or contract in `vendor/` may be only in the PHP container, with no copy or an old one on the host. When
`{ctx.stack}` is not null, read it through the runner: `stack-profile.md`, "Shared and not shared".

The report names the sources and each override used. Unclear whether you may read a module or fetch a page:
`source-of-truth.md`.

### Coding style

Write PER-CS 3.0. Where the Magento 2 standard differs, it wins; `phpcs --standard=Magento2` is the gate.
Differences that matter: `declare(strict_types=1)` in every file, no `final` on a class or method, `_construct()` in
resource models and collections, PHPDoc types as full names with a leading `\`. A sniff warning that looks
wrong: `php-coding-style.md`.

### License header and dependencies

After writing PHP files, run the stamper on the module or theme:

```bash
${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh <module_path> <Vendor>
```

It adds the copyright header to every new `.php` file, tests included, and can run again safely. Files that are already
committed or carry another copyright notice stay as they are.

A new `require` entry in `composer.json` gets a bounded version, never `"*"`:

```bash
${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/resolve-dep-constraint.sh <vendor/package> [project_root]
```

It prints a constraint such as `>=103.0.0`; match the operator style of the store's `composer.json`. When it
prints nothing, ask the user. Creating a `composer.json` or a license file: `module-hygiene.md`.

### Dry run

With `--dry-run`, run the phases up to the first write to the project, without asking for approval. Then print

- the file list, with the diff of each file that would be merged or changed;
- the commands a real run would start.

Stop there: no project file, no license stamper, no `review`, `docs` or other skill call.

### Documentation after a change

The module's documentation no longer matches its code. End the report with the command that refreshes
the README, the CHANGELOG and `docs/*.md`: `docs --module={Vendor}_{Module}`.
