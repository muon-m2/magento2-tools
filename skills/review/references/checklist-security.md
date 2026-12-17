# Review Checklist: Security

## Tier 1 — Security

- No raw secrets, tokens, passwords, session IDs, or unnecessary PII in logs.
- Tokens use CSPRNG, are stored hashed where possible, expire, and are single-use for authentication flows.
- Authorization and account-state checks happen before irreversible state changes where practical.
- Public auth flows avoid email/user enumeration.
- Rate limiting or abuse control exists for public auth, account, coupon, search, upload, and API flows.
- File upload/import code validates type, path, extension, size, permissions, and storage location.
- SQL, HTML, JS, command, path traversal, SSRF, XXE, insecure deserialization, and unsafe unserialize risks are checked.
- PHTML output is escaped with `$escaper` for HTML, attributes, URLs, and JS contexts.
- External HTTP calls have timeouts, TLS validation, error handling, and no secret leakage.

## Tier 1 — Controllers, Routing, And CSRF

- Controllers implement appropriate HTTP action interfaces.
- POST/PUT/DELETE state changes validate form keys or implement explicit CSRF behavior.
- GET actions do not mutate state.
- Redirect and result factories are used correctly.
- Customer/admin authorization is explicit.
- User-facing errors are localized and do not leak sensitive details.
- Redirect URLs are validated to avoid open redirects.

## Tier 1 — API Access

- `webapi.xml` routes use intentional ACL resources; anonymous access is rare and justified.
- GraphQL resolvers validate auth, store scope, and input.

## Tier 2 — Admin Configuration And ACL

- Sensitive fields use encrypted backend models and are not exposed in logs.
- ACL resources are granular and referenced by admin routes/config.
- Defaults in `config.xml` are production-safe, especially for auth, payment, admin, security, and external
  integrations.

## Tier 3 — PCI Scope (category: `pci`)

Apply when the module touches payment data: it has files under `Model/Method/`, touches the `quote_payment` or
`sales_order_payment` tables, implements `Magento\Payment\Gateway\*` interfaces, or receives card data via
REST/GraphQL. It also raises other findings: see `security/references/pci-context.md` for the severity-bump rules.

| Check | Severity |
|-------|----------|
| Card data (PAN, CVV, expiry) stored in plain text (regex `\b4\d{15}\b` etc. in DB columns) | Critical |
| Full PAN logged | Critical |
| Hardcoded merchant API key in source | Critical |
| Custom encryption (not Magento Crypt) on cardholder data | High |
| Plugin on a payment class without documented purpose | High |

## Tier 3 — GDPR Data Retention (category: `gdpr`)

Apply when the module touches customer PII. Detection: column names matching `email`, `phone`, `ip`, `tax_id`,
`date_of_birth`, `gender`, address fields, or `customer_id` (in tables outside the customer module).

| Check | Severity |
|-------|----------|
| PII stored without encryption at rest, where the schema supports it | High |
| PII logged in plain text | High |
| Customer data sent to a third party without consent flow | High |
| Customer data accessible in admin without role check | High |
| New tables holding PII without a documented retention policy | Medium |
| Right to erasure: the module's tables do not honor `customer_delete` or an equivalent event | Medium |
| No admin-only PII export for GDPR Article 15 (right of access) | by impact |
