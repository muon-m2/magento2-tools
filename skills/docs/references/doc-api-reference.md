# REST API Reference Structure

Rendered from `templates/api-reference.md`.
Target file: `{module}/docs/api-reference.md`.

Generated only when `rest_routes` is non-empty.

## Sections (each omitted when the relevant surface has zero entries)

| Section | Heading | Token | Omit when |
|---------|---------|-------|-----------|
| Introduction | `## Introduction` | `{API_REF_INTRO}` | Never omitted |
| Endpoints | `## Endpoints` | `{API_REF_ENDPOINTS}` | `rest_routes` is empty |

Each route under `{API_REF_ENDPOINTS}` renders as a subsection `### {METHOD} {url}` containing:
- Auth scope note.
- Request-body example (from `request_shape`) — captioned **"Example — illustrative, generated from the schema."**
- Response example (from `response_shape`) — same caption.
- Error responses table derived from `throws` + auth scope (see REST error model below).

## REST Error Model

All REST API errors use the Magento standard envelope:

```json
{
  "message": "The entity with id \"42\" does not exist.",
  "parameters": { "fieldName": "id", "fieldValue": "42" },
  "trace": "..."
}
```

The `parameters` and `trace` fields may be absent in production responses (depending on
developer mode). The `trace` field is only present when `MAGE_MODE=developer`.

**HTTP status mapping** (derived per route from `throws` + auth scope):

| Exception / Condition | HTTP Status |
|-----------------------|-------------|
| `Magento\Framework\Exception\NoSuchEntityException` | 404 |
| `Magento\Framework\Exception\LocalizedException` | 400 |
| `Magento\Framework\Exception\InputException` | 400 |
| `Magento\Framework\Exception\AuthorizationException` | 403 |
| Missing or invalid bearer token | 401 |

For each route, generate an **Errors** table listing only the statuses that apply:
1. Include 401 if the route's `auth` scope is not `anonymous`.
2. Include 403 if the route has an ACL resource scope.
3. Include a row for each FQCN in the route's `throws` list mapped via the table above.
