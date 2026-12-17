# Source of Truth: Doubtful Cases

For skills that **generate** code or files, when it is unclear whether a module may be read or an official page
fetched. The order of the sources and the rule against scanning are in `shared-rules.md`, "Source of truth"; read that
first. Read-only audit and review skills do not use this file: they scan `app/code` by design.

## Is this scanning?

It is when the code you open is not the target and you want to see "how it's usually done": conventions, entity
shapes, naming, wiring. "Let me look at a similar module" is banned.
Neighbouring modules appear nowhere in the list of sources.

When the templates and references leave the question open, use what you know of the framework: classes and contracts
such as `AbstractModel`, `AbstractDb`, `SearchCriteria`, service contracts, declarative schema, XSD shapes.

## Allowed reads

- **The target**, examples: the module under `--mode=augment`, or the class or entity to which `extension-point`,
  `webapi`, `graphql`, an admin form or grid, `breeze-adapt`, `docs` or `test-generate` attaches. It *is* the feature under
  development, so read what you need of it.
- **A declared dependency:** named by the user, in `<sequence>` of `etc/module.xml`, or in `require` of `composer.json`.
  Open the contract only: the interface, the plugin target's method, the extension-attribute interface. Do not browse
  the rest for patterns.
- **The vendor prefix:** `vendor-resolution.md` owns that lookup. It reads directory names, never files.
- **A file in `vendor/` that only the container has:** with `{ctx.stack}` set, the command is
  `{ctx.runner} cat vendor/<package>/<file>`, from the project root. The same limits apply: the contract only.

## Fetching an official page

- Not a step of every run. Do it when a *framework* contract or best practice is still open after the other sources.
- It confirms a fact: an interface signature, a config or XSD convention, a declarative-schema rule. It never shows
  how another extension solved something, so never a code host or the repository of an extension.
- No WebFetch, offline or blocked: note "docs unreachable" in the report. That is no reason to scan local modules.

## Project overrides

What a file in `.claude/m2/` may not change is in `cli-contract.md`, "Project overrides".

## Report line

The final report of a generator has one line, so that the model checks itself:

> `Sources: templates + references[ + docs]; no unrelated modules scanned.`
