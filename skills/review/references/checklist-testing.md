# Review Checklist: Testing/Tooling

## Tier 2 — Testing

Criteria are tagged `[static]` (assessable by reading files) or `[runtime]` (requires test runner — report as
Skipped when tools are unavailable; do not infer Pass from file existence alone).

- `[static]` Test files exist in `Test/Unit/` for service, controller, repository, and view-model classes.
- `[static]` Test class structure uses `setUp(): void`, typed mocks, and `createMock()` — not `getMockBuilder()`.
- `[static]` Test names describe behaviour, not implementation (e.g., `testThrowsWhenOrderNotFound` not `testGet`).
- `[static]` Tests do not hard-code credentials, local paths, or environment-specific state.
- `[runtime]` Unit tests cover service logic, controllers, repositories, config, view models, cron, and failure paths.
- `[runtime]` Integration tests exist for DB schema, repositories, plugins, observers, DI, and framework behavior.
- `[runtime]` API/GraphQL tests exist for public endpoints.
- `[runtime]` Security-sensitive flows have negative tests and race/idempotency tests where possible.
