# Running Tests

How to run PHPUnit, with or without a container. Read before the first test run. Other skills that run a test read it
too.

## Paths

A command behind `{ctx.runner}` works in the Magento root, so its paths have no root prefix:

```bash
{ctx.runner} vendor/bin/phpunit -c dev/tests/unit/phpunit.xml.dist app/code/{Vendor}/{Module}/Test/Unit
{ctx.runner} php -l app/code/{Vendor}/{Module}/Test/Unit/Model/FooTest.php
```

- Write and read the test files with the host path: `{ctx.magento_root}/app/code/{Vendor}/{Module}/…`.
- Only with bare PHP (`{ctx.runner_kind}` is `bare`) and a Magento root other than `.`, the command works in the
  project root. Put `{ctx.magento_root}/` before each path then, `vendor/bin/phpunit` included.
- `{ctx.runner_kind}` is null: there is no PHP. Run nothing, give the reason from the context, and list the commands.
  Never call a test passed that did not run.

## Reading the result

- Add `--colors=never` when you read the output yourself: a runner without a terminal may still get colour codes.
- Exit 0: all tests passed. Exit 1 with `FAILURES!` or `ERRORS!`: tests failed.
- Exit 1 with `OK, but there were issues!` or only warnings: the tests passed, and PHPUnit ended with 1 over its own
  warnings or deprecations, for example an extension of the project's PHPUnit config that cannot load. Report the
  tests as passed and name the warning.
- `No tests executed!`: nothing ran. The path or the suite is wrong, or the folder holds no test. Never a pass.

## Suites

| Suite | Config for `-c` | Needs |
|-------|-----------------|-------|
| Unit | `dev/tests/unit/phpunit.xml.dist` | Nothing |
| Integration | `dev/tests/integration/phpunit.xml`, else `phpunit.xml.dist` there | `dev/tests/integration/etc/install-config-mysql.php` and a database of its own |
| REST | `dev/tests/api-functional/phpunit_rest.xml`, else `phpunit_rest.xml.dist` | An installed store that answers on the base URL of the config |
| GraphQL | `dev/tests/api-functional/phpunit_graphql.xml`, else `phpunit_graphql.xml.dist` | The same |

Ask the runner whether a file is there, not the host: `{ctx.runner} test -e dev/tests/integration/etc/install-config-mysql.php`.
A container may hold `dev/tests/` and `vendor/` that the host has not, or has as an old copy
(`context/references/stack-profile.md`, "Shared and not shared").

## A config file is missing

Without it the suite cannot run. Say so in the report and give the command. Create the file only when the user agrees:
it holds database credentials, and the integration suite installs Magento into the database it names.

- The project has its own script for it: offer that first. A docker-magento project has `bin/setup-integration-tests`,
  which makes the test database and puts `install-config-mysql.php` into the container.
- Else write the file from its `.dist` (`{ctx.runner} cat <path>.dist` when the host has none).
- A file you wrote on the host below `dev/tests/` reaches the container only when that path is shared. When
  `{ctx.stack_profile.synced_paths}` does not cover it, copy it: `{ctx.stack_profile.sync_to} dev/tests/integration/etc/install-config-mysql.php`,
  from the project root, path relative to the Magento root. No stack profile, or `["."]`: nothing to copy.

## Coverage

Coverage needs Xdebug or PCOV in the PHP that runs the tests.

1. The prefix is `{ctx.stack_profile.xdebug_runner}` when that is set: the PHP service behind `{ctx.runner}` has no
   Xdebug then. Else it is `{ctx.runner}`.
2. Check: `<prefix> php -m` lists `xdebug` or `pcov`. Neither, or the command fails: report "coverage not measurable
   in this environment", and still run the tests.
3. Run it. The variable goes through `env`, because a runner takes a bare `VAR=value` as the command name:

```bash
<prefix> env XDEBUG_MODE=coverage vendor/bin/phpunit -c dev/tests/unit/phpunit.xml.dist \
    --coverage-clover var/log/coverage-{Vendor}_{Module}.xml \
    app/code/{Vendor}/{Module}/Test/Unit
```

With PCOV: `<prefix> php -d pcov.enabled=1 vendor/bin/phpunit …`, without the variable.

The report is at `{ctx.magento_root}/var/log/` on the host. If `var` is not among `{ctx.stack_profile.synced_paths}`,
fetch it first: `{ctx.stack_profile.sync_from} var/log/coverage-{Vendor}_{Module}.xml`.
