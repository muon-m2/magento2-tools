# Finding Shape

One finding, as every reviewer and scanner writes it. The document around the findings, the emitters and
SARIF are in `findings-schema.md`: read that only to build or change an emitter, not to write a finding.

## Finding Object

```json
{
  "id": "review-2026-05-23-001",
  "severity": "high",
  "category": "security",
  "subcategory": "csrf",
  "title": "POST controller missing form key validation",
  "description": "The admin controller AcceptsPostOnly does not implement HttpPostActionInterface or call FormKeyValidator::validate().",
  "evidence": [
    {
      "file": "Controller/Adminhtml/Order/Save.php",
      "line": 47,
      "endLine": 64,
      "snippet": "public function execute()..."
    }
  ],
  "recommendation": "Implement HttpPostActionInterface and inject FormKeyValidator. Reject requests where FormKeyValidator::validate() returns false.",
  "verification": "Re-run review or run vendor/bin/phpunit Test/Unit/Controller/SaveTest.php",
  "cwe": "CWE-352",
  "tags": ["magento-architecture", "security", "csrf"]
}
```

## Fields

| Field | Required | Notes |
|-------|----------|-------|
| id | Yes | Slug `{skill-short}-{date}-{seq}`, unique per run |
| severity | Yes | `critical`, `high`, `medium`, `low`, `info` |
| category | Yes | From the list of the calling skill below |
| title | Yes | One-line summary |
| evidence | Yes | Array; at least one `{file, line}` entry |
| recommendation | Yes | Concrete fix |
| verification | Yes | How to confirm the fix |
| confidence | No | `confirmed`, `candidate`, `needs-triage`. Default: `confirmed` for AST/composer-audit findings, `candidate` for regex hits or non-`live` CVE data |
| description | No | Multi-sentence explanation |
| subcategory | No | Free-form sub-grouping |
| cwe | No | CWE identifier, for security findings |
| cve | No | CVE identifier, for dependency findings |
| bulletin_url | No | Authoritative source URL (Adobe bulletin, OSV record, …) |
| source | No | `{path, status}` of the data file the finding was derived from. When `status` is not `live`, `confidence` MUST NOT be `confirmed` |
| tags | No | Free-form labels for filtering |

The emitter adds `fingerprint`. Never write it yourself.

## Per-Skill Category Vocabulary

The skills that dispatch `reviewer`. The categories of the script-only producers are in `findings-schema.md`.

### review

`architecture` | `security` | `performance` | `persistence` | `di` | `controllers` |
`api` | `frontend` | `admin` | `cron` | `queue` | `testing` | `style` | `phpdoc` |
`i18n` | `csp` | `dry-solid` | `wcag` | `pci` | `gdpr` | `preference-collision`

### security

`cve` | `secret` | `eqp` | `dep-audit` | `csrf` | `auth` | `session` | `cookie` |
`acl` | `preference-collision` | `cron-ownership` | `graphql-auth` | `encryption` |
`filesystem` | `input-validation` | `logging`

### perf-audit

`n_plus_one` | `indexer` | `cache` | `queue` | `slow_query` | `plugin-hotpath` |
`constructor-work` | `cache-identity` | `cache-lifetime` | `cron-batch` |
`storefront-http`

### marketplace

`metadata` (composer.json fields) | `packaging` (registration.php, module.xml, dev artifacts, .gitignore) |
`documentation` (LICENSE file, license headers, README) | `testing` (test presence) |
`eqp` (EQP static findings incorporated from security)

### a11y-audit

`alt-text` | `aria` (also links and buttons without text) | `semantic-html` (heading order, `lang`) |
`keyboard` | `contrast` (heuristic only) | `forms`
