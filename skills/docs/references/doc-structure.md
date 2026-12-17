# Documentation Structure: Which File To Read

One file per output document. Read the row of each document you produce in this run, and no other.

| `--docs` value | Read | Also read |
|----------------|------|-----------|
| `readme` | `doc-readme.md` | — |
| `technical-reference` | `doc-technical-reference.md` | — |
| `developer-guide` | `doc-developer-guide.md` | `doc-examples.md`, `doc-diagrams.md` |
| `user-guide` | `doc-user-guide.md` | — |
| `api-reference` | `doc-api-reference.md` | `doc-diagrams.md` |
| `graphql-reference` | `doc-graphql-reference.md` | `doc-examples.md`, `doc-diagrams.md` |
| `changelog` | nothing: `templates/changelog-scaffold.md` is complete. Replace `{date}` with today's date and invent no history | — |
| `openapi`, `http-client`, `postman` | nothing: `scripts/emit-api-artifacts.sh` renders them | `doc-api-artifacts.md`, only when an artifact was blocked or looks wrong |

Rules for every document:

- A section with no extracted content is omitted, heading and all. Never include an empty table or a
  placeholder row.
- Every example block carries the caption "Example — illustrative, generated from the schema."
- Every table row in the technical reference names its source file.
