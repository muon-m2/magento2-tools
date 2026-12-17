# Surface Recipes: GraphQL

What `scripts/extract-surface.sh` reads for these surfaces, and the fields it writes. The numbers are the
order in which the script works.

## 10. GraphQL (`etc/schema.graphqls`)

**Source files:** `etc/schema.graphqls`.

**Recipe:**

```
grep -n 'type\|input\|interface\|extend type\|extend input' etc/schema.graphqls
```

**Output fields per entry:**
- `kind` — `type`, `input`, `interface`, `extend type`, `extend input`
- `name` — GraphQL type name
- `fields` — list of field names with their types (one line each)
- `file` — `etc/schema.graphqls` relative to module root

## 15. GraphQL Operations + Field Types

**Source files:** `etc/schema.graphqls`.

**Recipe (operations):** Scan for `Query`, `Mutation`, and `extend type Query` /
`extend type Mutation` blocks. For each field declared inside those blocks, emit one
operation entry:

```
grep -n 'type Query\|type Mutation\|extend type Query\|extend type Mutation' etc/schema.graphqls
```

Then parse each field inside the block:
- Field name.
- Argument list: each `name: Type` pair.
- Return type (strip GraphQL `!` non-null markers and `[]` list markers from the type
  string for the `output_type` field).
- Resolver class from the `@resolver(class="...")` directive.

**Recipe (field types on non-operation types):** For every type/input/interface collected
in surface 10, update its `fields` list from a flat list of field-name strings to a list
of `{ "name": "...", "type": "..." }` objects. Strip `!` and `[]` markers from `type`.

**Output fields per operation entry:**
- `operation_kind` — `"query"` or `"mutation"`
- `name` — operation field name (e.g. `acmeOrders`)
- `args` — list of `{ "name": "...", "type": "..." }` argument descriptors
- `output_type` — return type string (list/non-null markers stripped)
- `resolver` — FQCN of the resolver class from `@resolver(class="...")`
- `file` — `etc/schema.graphqls` relative to module root

**Updated fields on existing graphql entries:**
- `fields` — changed from a list of name strings to a list of `{ "name": "...", "type": "..." }` objects

## Example

```json
"graphql": [
  {
    "kind": "type",
    "name": "AcmeOrder",
    "fields": [
      { "name": "id", "type": "Int" },
      { "name": "status", "type": "String" }
    ],
    "file": "etc/schema.graphqls"
  }
],
"graphql_operations": [
  {
    "operation_kind": "query",
    "name": "acmeOrder",
    "args": [ { "name": "id", "type": "Int" } ],
    "output_type": "AcmeOrder",
    "resolver": "Vendor\\Module\\Model\\Resolver\\Order",
    "file": "etc/schema.graphqls"
  }
]
```
