# Example-Derivation Table

When building `request_shape`, `response_shape`, or any illustrative example block, map
PHP or GraphQL types to placeholder values as follows:

| Type | Placeholder value |
|------|------------------|
| `string` | `"string"` |
| `int` | `0` |
| `float` | `0.0` |
| `bool` | `true` |
| `array` or `iterable` | `[]` |
| `void` or `mixed` | `null` |
| DTO (`*\Api\Data\*Interface`) | nested object keyed by snake_case getter field names |
| `Type[]` (typed array) | one-element array `[<placeholder for Type>]` |
| Unresolvable type | `"string"` |

**Every rendered example block must carry the caption:**
> Example — illustrative, generated from the schema.
