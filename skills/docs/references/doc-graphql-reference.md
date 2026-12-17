# GraphQL API Reference Structure

Rendered from `templates/graphql-reference.md`.
Target file: `{module}/docs/graphql-reference.md`.

Generated only when `graphql_operations` is non-empty.

## Sections (each omitted when the relevant surface has zero entries)

| Section | Heading | Token | Omit when |
|---------|---------|-------|-----------|
| Introduction | `## Introduction` | `{GRAPHQL_REF_INTRO}` | Never omitted |
| Operations | `## Operations` | `{GRAPHQL_REF_OPERATIONS}` | `graphql_operations` is empty |

Each operation under `{GRAPHQL_REF_OPERATIONS}` renders as a subsection
`### {operation_kind}: {name}` containing:
- Arguments table (`name`, `type`).
- Return type with field list from `graphql[*].fields` for the `output_type`.
- Example request/response blocks — captioned **"Example — illustrative, generated from the schema."**
- Error responses section using the GraphQL error model below.

## GraphQL Error Model

GraphQL errors use the standard Magento extension envelope on the `errors` array:

```json
{
  "errors": [
    {
      "message": "The entity with id \"42\" does not exist.",
      "extensions": {
        "category": "graphql-no-such-entity"
      }
    }
  ]
}
```

**Category values:**

| Category | Meaning |
|----------|---------|
| `graphql-authorization` | Missing or insufficient auth token |
| `graphql-input` | Invalid argument value or type |
| `graphql-no-such-entity` | Requested entity not found |
