# Review Checklist: Performance/Operations

## Tier 1 — Data Growth And Resolver Loading

- Data retention and cleanup exist for tokens, logs, queues, imports, generated artifacts, and transient state.
- GraphQL resolvers avoid expensive per-item loading.

## Tier 2 — Performance And Scalability

- Queries use indexes and avoid loading full collections unnecessarily.
- Collection iteration is chunked for large datasets.
- Cron and consumers are idempotent and can resume safely.
- Cache usage has explicit identities/tags where relevant.
- Expensive work is avoided in constructors, plugins, observers, layout generation, and request bootstrap.
- Synchronous remote calls on storefront critical paths have timeouts and fallbacks.
