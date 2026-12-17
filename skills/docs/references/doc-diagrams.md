# Mermaid Diagram Recipes

All Mermaid node identifiers must contain only `[A-Za-z0-9_]`. Replace namespace
separators (`\`), hyphens, and spaces with `_`. Truncate long names to keep diagrams
readable.

## (a) Architecture / Extension-Point Graph

Source surfaces: `api`, `plugins`, `preferences`, `events_observed`.

```mermaid
graph LR
    subgraph API_Contracts
        FooInterface["FooInterface (@api)"]
    end
    subgraph Plugins
        FooPlugin["FooPlugin (before/after/around)"]
    end
    FooPlugin -->|intercepts| FooInterface
    ConcreteImpl -->|preference for| FooInterface
```

One node per `@api` entry; one node per plugin/preference; directed edges show
interception or substitution relationships.

## (b) Sequence Diagram — REST Route / GraphQL Operation

Source surfaces: `rest_routes` (with `request_shape`/`response_shape`/`throws`) or
`graphql_operations`.

```mermaid
sequenceDiagram
    participant Client
    participant Endpoint as REST /V1/acme/orders/:id
    participant Service as OrderRepository::getById
    Client->>Endpoint: GET /V1/acme/orders/42 (Bearer token)
    Endpoint->>Service: getById(42)
    alt success
        Service-->>Endpoint: OrderInterface
        Endpoint-->>Client: 200 { response_shape }
    else NoSuchEntityException
        Service-->>Endpoint: throws NoSuchEntityException
        Endpoint-->>Client: 404 { "message": "..." }
    end
```

One diagram per route or operation. Error branches are drawn for each FQCN in `throws`.

## (c) Event-Flow Flowchart

Source surfaces: `events_fired`, `events_observed`.

```mermaid
flowchart LR
    Dispatch["sales_order_place_after\n(dispatch)"]
    Observer["Acme_Module::LoyaltyObserver\n(observe)"]
    Dispatch --> Observer
```

One node per distinct event name; directed edges from the dispatching class to the
observing class, labelled with the event name.

## (d) ER Diagram — Database Schema

Source surface: `db_schema`.

```mermaid
erDiagram
    acme_order {
        int entity_id PK
        varchar status
        int customer_id FK
    }
    acme_order_item {
        int item_id PK
        int order_id FK
        varchar sku
    }
    acme_order ||--o{ acme_order_item : "has"
```

One entity per table. Foreign key constraints generate relationship edges. Column types
are taken from `db_schema[*].columns`. Sanitize table names: replace any non-`[A-Za-z0-9_]`
character with `_`.
