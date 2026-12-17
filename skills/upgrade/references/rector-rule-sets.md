# Rector Rule Sets

Rector rule sets to apply per upgrade target.

## PHP Upgrade Sets

| Target PHP | Rule set |
|------------|----------|
| 8.0 | `Rector\Set\ValueObject\LevelSetList::UP_TO_PHP_80` |
| 8.1 | `Rector\Set\ValueObject\LevelSetList::UP_TO_PHP_81` |
| 8.2 | `Rector\Set\ValueObject\LevelSetList::UP_TO_PHP_82` |
| 8.3 | `Rector\Set\ValueObject\LevelSetList::UP_TO_PHP_83` |
| 8.4 | `Rector\Set\ValueObject\LevelSetList::UP_TO_PHP_84` |

## Magento Upgrade Sets

There is **no official Adobe-published Rector rule set** on Packagist. Drive Magento
upgrades with the core `rector/rector` package and a hand-listed set of rules derived
from `references/deprecation-map.md`:

```php
use Rector\Config\RectorConfig;

return RectorConfig::configure()
    ->withPaths([__DIR__ . '/app/code/{Vendor}/{Module}'])
    ->withRules([
        // List specific rules from references/deprecation-map.md, e.g.:
        \Rector\Php80\Rector\Class_\ClassPropertyAssignToConstructorPromotionRector::class,
    ]);
```

> Community Magento rule sets exist (search Packagist for `rector` + `magento`), but none
> are first-party. If you adopt one, **verify each rule against the target Magento version
> before use** — community sets lag behind releases and may rewrite working code.

## Quality / Cleanup Sets

Run after the upgrade-target sets to clean up. These live in
`Rector\Set\ValueObject\SetList`:

| Set                         | Effect                        |
|-----------------------------|-------------------------------|
| `SetList::CODE_QUALITY`     | Code-quality improvements     |
| `SetList::TYPE_DECLARATION` | Add missing type declarations |
| `SetList::DEAD_CODE`        | Remove dead code              |

```php
use Rector\Set\ValueObject\SetList;

return RectorConfig::configure()
    ->withSets([SetList::CODE_QUALITY, SetList::TYPE_DECLARATION, SetList::DEAD_CODE]);
```

Apply quality sets only after the user reviews — they make many small changes.

## Known-Safe Rules

`--yes` covers the PHP level set of the target and the single core rules listed from
`references/deprecation-map.md`. It does not cover quality sets, community Magento sets or a rule
that changes a public signature. Those need approval at Phase 3.

## Dry Run First

```
{ctx.runner} {ctx.tools.rector} process --dry-run {module_run_path}
```

Review the diff. Apply when ready:

```
{ctx.runner} {ctx.tools.rector} process {module_run_path}
```

`{module_run_path}` is the module as the runner sees it. A container runner works in the Magento root:
`app/code/{Vendor}/{Module}`. Bare PHP works in the project root: `{ctx.magento_root}/app/code/{Vendor}/{Module}`.
Run the command from the project root. The diff names files as the runner sees them; edit them by their host path.
Rector changes the files where it runs. On a project with a stack profile, a module outside `synced_paths` comes back to
the host with `{ctx.stack_profile.sync_from} <path>` (`context/references/stack-profile.md`).

## Per-Rule Application

The `--only` CLI flag was removed from Rector years ago. To apply one rule at a time
(preferred for large changes), write a temporary `rector.php` that lists just that rule,
then run `process` against it:

```php
// rector.php (temporary — narrow to a single rule)
use Rector\Config\RectorConfig;
use Rector\TypeDeclaration\Rector\ClassMethod\AddVoidReturnTypeWhereNoReturnRector;

return RectorConfig::configure()
    ->withPaths([__DIR__ . '/app/code/{Vendor}/{Module}'])
    ->withRules([AddVoidReturnTypeWhereNoReturnRector::class]);
```

```
{ctx.runner} {ctx.tools.rector} process --config rector.php
```

Write the file to `{ctx.magento_root}/rector.php`. Bare PHP with another Magento root: `--config {ctx.magento_root}/rector.php`.
On a project with a stack profile the Magento root is normally not in `synced_paths`, so the container does not get the file:
copy it in with `{ctx.stack_profile.sync_to} rector.php` after each change, and at the end remove it on both sides
(`{ctx.runner} rm -f rector.php`). Never overwrite a `rector.php` the project already has: ask the runner
(`{ctx.runner} test -f rector.php`) and use another name with `--config`.

Swap the single rule in `->withRules([...])` for the next one and re-run. A commit per
single-rule run makes reverting one easier.

## When Rector Isn't Available

Document the unavailable scanner. Mark all findings as `manual-fixable` even when Rector
would have auto-fixed them. The user can install Rector and re-run, or accept manual
fixes for this run.

## Core Rector Rules Worth Knowing

These ship with `rector/rector` and help with PHP-level modernization (not Magento
patterns specifically):

| Rule                                                                             | Effect                                             |
|----------------------------------------------------------------------------------|----------------------------------------------------|
| `Rector\Php83\Rector\ClassConst\AddTypeToConstRector`                            | Adds types to class constants (PHP 8.3+)           |
| `Rector\Php80\Rector\Class_\ClassPropertyAssignToConstructorPromotionRector`     | Constructor property promotion (PHP 8.0+)          |
| `Rector\TypeDeclaration\Rector\ClassMethod\AddVoidReturnTypeWhereNoReturnRector` | Adds `void` return type where no value is returned |

> There is no core Rector rule that rewrites `ObjectManager` usage into constructor
> injection, nor one that converts `Setup/InstallData` → `Setup/Patch/Data` — those are
> Magento-specific transforms and must be done manually (see `references/deprecation-map.md`).

The exact rule list depends on the Rector version installed. Use
`vendor/bin/rector list-rules` to enumerate what is actually available.
