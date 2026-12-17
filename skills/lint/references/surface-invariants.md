# Surface Invariants

Cross-file completeness rules run by `${CLAUDE_SKILL_DIR}/scripts/surface-invariants.sh` as part
of the Phase 2 analysis pass. They need no external tool — pure file inspection — so they always
run, even where phpcs/phpstan are unavailable.

## Why this pack exists

Every rule below was derived from a defect observed in production work, where a generator emitted
**N−1 of the N files a surface needs**, and every existing gate passed:

- XSD validation passed — each file was individually valid.
- `setup:di:compile` passed — nothing referenced a missing class.
- PHPUnit passed — **because the tests mocked the very collaborator whose wiring was missing.**
- phpcs and phpstan passed — they see one file at a time.

The failure appeared only at runtime, and often silently: an empty grid, a never-resolving admin
loader, a message published into no queue, a 404 with no log entry. Three of the defects were
total admin lockouts.

These are not style rules. Each asserts a relationship **between** files that no single-file
linter can see: a topic declared here must have a publisher there; a class registered here must
implement an interface over there.

## Precision is the point

A rule that fires on correct code is worse than no rule — it trains the reader to skip the
category. `tests/test-surface-invariants.sh` therefore asserts two things equally: that a fixture
with one violation per rule produces **exactly** the expected rule ids, and that a fixture with
every surface correct produces **zero** findings. The clean-fixture assertion is the load-bearing
one.

Measured on 66 real modules across three stores: **1 finding**, itself a verified true positive
(a `db`-transport topic with no topology binding — `MysqlMq\Model\Driver\Exchange::enqueue()`
collects destinations by matching bindings to the topic, so that publish reaches zero queues and
drops the payload).

Findings and rule origins in this file are described by defect class, never by client module name
or internal report title — this repository is public.

Two false-positive classes were found and fixed during that sweep, and both are worth
remembering when adding a rule:

- A bare `'a/b/c'` string literal is far more often a **`scopeConfig` path** than a URL, and a
  module's config section id is usually identical to its route id. SI-11 matches only strings
  passed to a URL builder.
- Judging a class by its own file's text is not enough — a collection extending
  `Magento\Customer\...\Grid\Collection` inherits the SearchResult bridge from **core**. SI-06
  walks the inheritance chain into `vendor/magento` and skips (reporting on stderr) when an
  ancestor cannot be resolved.

## Rules

The rules are `SI-01` to `SI-12`. Each one has its text in the shared rule catalog: what it asserts, what breaks
at runtime, a correct example and the skill that fixes it. To explain a finding, run the script with the rule id
from its `subcategory`; `--list lint/surface` prints all titles.

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/explain-rule.sh SI-07
```

The severity is in the finding. All are `high`, except SI-08 (`medium`) and SI-09 (**`critical`**: nobody can log
into the admin, while the storefront and a smoke test stay green).

## Degradation

Never silent. Written to stderr, which `build-findings.sh` turns into the document's
`scanner_errors`:

- an unparseable XML file is **named**, and the checks depending on it are skipped (treating a
  broken file as absent would turn it into a clean bill of health);
- a missing `vendor/` tree means the ACL reference set is unavailable, so SI-09 — an
  admin-lockout class — is reported as **not checked** rather than passing;
- a collection whose base-class chain cannot be resolved is skipped by name;
- a `TagScope` subclass with no `TYPE_IDENTIFIER` constant is skipped by name;
- non-`module` scope is reported as not checked: every rule reasons about one module's file set,
  so a site/diff run must invoke the checker per changed module.

## Adding a rule

1. Start from a real defect, not a hypothetical. Describe its class; do not cite client
  module names or internal report titles in this public repo.
2. Encode the mechanism from **vendor source**, not from memory or a report's paraphrase — two
  rules here were nearly encoded wrong (the router's underscore handling and the reserved-word
  suffix) and only reading `ActionList.php` got them right.
3. Add a violating case to the dirty fixture *and* the nearest-miss correct shape to the clean
  fixture. The second one is what keeps the pack trustworthy.
4. Prefer skipping to guessing. A rule that cannot decide must say so on stderr.
5. Add its text and a correct example to `context/rules/lint.json`, and its owner to
   `context/references/fix-routing.md`. `tests/test-rule-catalog.sh` fails without them.
