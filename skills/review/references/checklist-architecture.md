# Review Checklist: Architecture/API

## Tier 1 — Persistence And Setup

- Declarative schema is used for modern modules.
- Tables have primary keys, needed unique constraints, indexes for query patterns, and foreign keys where appropriate.
- Schema whitelist is present when required.
- Data/schema patches are idempotent and version-independent.
- Resource models use Magento DB adapters and bind/quote values safely.
- Raw SQL is justified, parameterized, and isolated.
- Install/update operations do not assume existing data shape without checks.

## Tier 1 — Dependency Injection

- Constructors use dependency injection, not service locator patterns.
- Direct `ObjectManager` usage is absent except justified framework edge cases.
- Preferences are limited to owned interfaces or deliberate substitutions.
- Plugins avoid broad or hot-path interception when observers, events, service composition, or layout/config extension
  points are safer.
- Area-specific DI is used where dependencies only apply to `frontend`, `adminhtml`, `webapi_rest`, `graphql`, or
  `crontab`.
- Heavy/session/context dependencies use proxies where premature initialization matters.
- Virtual types are understandable and named for purpose.

## Tier 1 — Service Contracts

- Public `Api` interfaces are stable and documented.
- Public data interfaces use Magento extensible-data patterns when intended for third-party extension.
- Internal contracts are marked internal or kept out of public API documentation.
- Repositories expose coherent aggregate persistence and avoid leaking security-sensitive internals.
- API input/output types avoid raw arrays where DTOs or explicit scalar contracts are more stable.

## Tier 2 — Registration And Packaging

- Module name follows `Vendor_Module`.
- `registration.php` uses `Magento\Framework\Component\ComponentRegistrar::MODULE`.
- `etc/module.xml` declares necessary sequence dependencies.
- Modern modules avoid obsolete setup-version assumptions unless supporting legacy upgrade paths.
- `composer.json` uses `type: magento2-module`, PSR-4 autoload, files autoload for `registration.php`, realistic
  PHP/Magento constraints, and valid license metadata.
- README or package docs explain installation, configuration, behavior, public APIs, limitations, and operational notes.

## Tier 3 — Plugin / Preference Collision (category: `preference-collision`)

Apply when the module has `di.xml` or `crontab.xml`. This is the single-module view;
`security/scripts/cross-module-scan.sh` is the authoritative cross-module check.

| Check | Severity |
|-------|----------|
| Another custom module declares `<preference for="X"/>` for X this module also targets | High |
| Two custom modules register the same cron job name | Medium |
| Plugin without `sortOrder` on a target with multiple plugins, or on a hot-path method | Medium |
| The module `<sequence>` graph has a cycle | by impact |
