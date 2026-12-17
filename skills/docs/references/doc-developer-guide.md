# Developer Guide Structure

Rendered from `templates/developer-guide.md`.
Target file: `{module}/docs/developer-guide.md`.

## Sections (each omitted when the relevant surface has zero entries)

| Section | Heading | Token | Omit when |
|---------|---------|-------|-----------|
| Overview | `## Overview` | `{DEV_GUIDE_OVERVIEW}` | Never omitted |
| API Usage | `## API Usage` | `{DEV_GUIDE_API_USAGE}` | `api_methods` is empty |
| Extension Points | `## Extension Points` | `{DEV_GUIDE_EXTENSION_POINTS}` | `plugins` + `preferences` + `events_observed` all empty |
| Data Model | `## Data Model` | `{DEV_GUIDE_DATA_MODEL}` | `db_schema` + `extension_attributes` both empty |
| Event Flow | `## Event Flow` | `{DEV_GUIDE_EVENT_FLOW}` | `events_fired` + `events_observed` both empty |

Examples in API Usage follow `doc-examples.md`. Extension Points, Data Model and Event Flow can carry a
diagram: recipes (a), (d) and (c) in `doc-diagrams.md`.
