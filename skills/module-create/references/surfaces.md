# Surface Definitions

Each surface maps to a set of directories and files. When a surface depends on another, the dependency
is automatically included in the creation plan. Load this file during Step 2 (build creation plan).

**Template paths.** `templates/module.xml` is in this skill's directory. A path that starts with a skill
name, such as `admin-form/templates/form.xml`, starts in the plugin's `skills/` directory, which is the
parent of this skill's directory. Read only the templates of the files you are about to write. An
override in `.claude/m2/templates/` is under the name of the skill that owns the template.

**Before a file counts as done:**

- Fill every token. `{Module}` and `{Entity}` mean `{ModuleName}` and `{EntityName}`.
- Leave out every block marked `EXAMPLE` that the user did not ask for.
- Leave out a template's header comment, the one with `Target:` or `Tokens:`. It is written for you.

---

## Core (always included)

Required files (no trigger — always created):

- `registration.php`
- `etc/module.xml`
- `composer.json`
- `etc/di.xml`
- `README.md`
- `CHANGELOG.md`
- `LICENSE.txt` and `.gitignore` — `templates/LICENSE.txt`, `templates/gitignore`

The template has the file's own name: `templates/registration.php`, `templates/module.xml`,
`templates/composer.json`, `templates/di.xml`. README and CHANGELOG have none: they start
as a one-line stub, and `docs` writes them in Step 6.

No additional directories beyond `etc/`.

---

## Persistence

**Depends on:** `core` (and `service_contracts` when a Repository is needed)

**Directories:**

- `Model/`
- `Model/ResourceModel/`
- `Model/ResourceModel/{EntityName}/`
- `Setup/Patch/Data/`

**Files:**

- `etc/db_schema.xml` — declarative schema with table definition —
  `templates/db_schema.xml`
- `etc/db_schema_whitelist.json` — initialized as `{}` with regeneration note
- `Model/{EntityName}.php` — implements `{EntityName}Interface`, extends
  `AbstractExtensibleModel` — `templates/model-entity.php`
- `Model/ResourceModel/{EntityName}.php` — extends `AbstractDb` — `templates/resource-model.php`
- `Model/ResourceModel/{EntityName}/Collection.php` — extends `AbstractCollection` —
  `templates/collection.php`

**Rules:**

- Table name: `{vendor_lower}_{module_lower}_{entity}` (all lowercase, underscores only).
- Always include `entity_id` primary key (unsigned int, auto-increment).
- Always include `created_at` and `updated_at` timestamp columns.
- `db_schema_whitelist.json` must be present when `db_schema.xml` exists — initialize as `{}`.
  Do not document the regeneration command in `README.md` yourself (JSON has no comment
  syntax to explain the empty file, but the README isn't this skill's to write either):
  `docs` owns `README.md` and includes the
  `setup:db-declaration:generate-whitelist --module-name={Vendor}_{ModuleName}` command in its
  Installation section for modules with a declarative schema.
- Never create `Setup/InstallSchema.php` or `Setup/UpgradeSchema.php`.

---

## Service Contracts

**Depends on:** `core`

**Directories:**

- `Api/`
- `Api/Data/`
- `Service/`

**Files:**

- `Api/{EntityName}RepositoryInterface.php` — CRUD operations interface —
  `webapi/templates/service-contract-interface.php`, without the `activate` example
- `Api/Data/{EntityName}Interface.php` — DTO extending `ExtensibleDataInterface` —
  `webapi/templates/data-interface.php`
- `Api/Data/{EntityName}SearchResultsInterface.php` — extends `SearchResultsInterface` —
  `webapi/templates/search-results-interface.php`
- `Model/{EntityName}SearchResults.php` — the class the `SearchResults` preference points at —
  `webapi/templates/search-results.php`
- `Model/{EntityName}Repository.php` — implements `{EntityName}RepositoryInterface`
  (in `Model/` because it is a concrete implementation, not an API contract) —
  `webapi/templates/repository.php`, without the `activate` example
- `Service/{FeatureName}Service.php` — orchestration service (create only when the user
  describes specific business logic beyond simple CRUD) — `templates/service.php`

**Integration with persistence:** `Model/{EntityName}Repository.php` injects the ResourceModel.
**Integration with rest_api/graphql:** the repository interface methods are the service contract
exposed via routing — do not duplicate logic in a separate API layer.

**Custom events:** When the module dispatches custom events (e.g. before/after entity save),
create `etc/events.xml` to declare event names and scaffold listeners from
`templates/observer.php` + `templates/events.xml`.

**DTO extension-attributes rule (critical):**
In both `Api/Data/{EntityName}Interface.php` and `Model/{EntityName}.php`, the return type of
`getExtensionAttributes()` must be `\{Vendor}\{ModuleName}\Api\Data\{EntityName}ExtensionInterface|null`
and `@param` of `setExtensionAttributes()` must be `\{Vendor}\{ModuleName}\Api\Data\{EntityName}ExtensionInterface`.
Using the generic `\Magento\Framework\Api\ExtensionAttributesInterface` causes a DI compile failure.

---

## Admin Config

**Depends on:** `core`

**Directories:**

- `etc/adminhtml/`

**Files:**

- `etc/adminhtml/system.xml` — config fields grouped by section
- `etc/config.xml` — production-safe default values
- `etc/acl.xml` — root `{Vendor}_{ModuleName}::main` + child `{Vendor}_{ModuleName}::config` —
  `admin-listing/templates/acl.xml`

**Rules:**

- Every `<section>` in `system.xml` must include:
  `<resource>{Vendor}_{ModuleName}::config</resource>`
- Defaults in `etc/config.xml` must be production-safe — no non-empty API keys, passwords, or tokens.
- Sensitive fields: `<backend_model>Magento\Config\Model\Config\Backend\Encrypted</backend_model>`.
- Config path format: `{vendor_lower}_{module_lower}/{group}/{field}`.
- Read config in PHP via `ScopeConfigInterface::getValue($path, ScopeInterface::SCOPE_STORE, $storeId)`.

---

## Admin UI

**Depends on:** `core`, `admin_config` (for ACL), `persistence` and `service_contracts` (the data
providers read the entity collection; Save and Delete call the repository)

**Directories:**

- `Controller/Adminhtml/{EntityName}/`
- `view/adminhtml/layout/`
- `view/adminhtml/templates/`
- `Ui/Component/Listing/`
- `Block/Adminhtml/{EntityName}/Edit/` (if CRUD)

**Files (with templates):**

- `etc/adminhtml/routes.xml` — `admin-listing/templates/routes.xml`
- `etc/adminhtml/menu.xml` — `admin-listing/templates/menu.xml`
- `etc/acl.xml` (if not already present) — `admin-listing/templates/acl.xml`
- `Controller/Adminhtml/{EntityName}/Index.php` — `admin-listing/templates/controller-index.php`
- `Controller/Adminhtml/{EntityName}/NewAction.php` (if CRUD) — `admin-form/templates/controller-new.php`
- `Controller/Adminhtml/{EntityName}/Edit.php` (if CRUD) — `admin-form/templates/controller-edit.php`
- `Controller/Adminhtml/{EntityName}/Save.php` (if CRUD) — `admin-form/templates/controller-save.php`
- `Controller/Adminhtml/{EntityName}/Delete.php` (if CRUD) — `admin-form/templates/controller-delete.php`
- `Controller/Adminhtml/{EntityName}/MassDelete.php` (if CRUD) — `admin-listing/templates/controller-mass-delete.php`
- `view/adminhtml/layout/{vendor_lower}_{module_lower}_{entity}_index.xml` — `admin-listing/templates/layout-index.xml`
- `view/adminhtml/layout/{vendor_lower}_{module_lower}_{entity}_edit.xml` (if CRUD) — `admin-form/templates/layout-edit.xml`
- `view/adminhtml/ui_component/{vendor_lower}_{module_lower}_{entity}_listing.xml` —
  `admin-listing/templates/listing.xml`
- `view/adminhtml/ui_component/{vendor_lower}_{module_lower}_{entity}_form.xml` (if CRUD) —
  `admin-form/templates/form.xml`
- `Block/Adminhtml/{EntityName}/Edit/GenericButton.php` (if CRUD) — `admin-form/templates/generic-button.php`
- `Block/Adminhtml/{EntityName}/Edit/BackButton.php` (if CRUD) — `admin-form/templates/back-button.php`
- `Block/Adminhtml/{EntityName}/Edit/DeleteButton.php` (if CRUD) — `admin-form/templates/delete-button.php`
- `Block/Adminhtml/{EntityName}/Edit/SaveButton.php` (if CRUD) — `admin-form/templates/save-button.php`
- `Block/Adminhtml/{EntityName}/Edit/SaveAndContinueButton.php` (if CRUD) —
  `admin-form/templates/save-and-continue-button.php`
- `Model/{EntityName}/DataProvider.php` (if CRUD, feeds the form) — `admin-form/templates/data-provider.php`
- `Ui/DataProvider/{EntityName}DataProvider.php` (feeds the grid) — `admin-listing/templates/data-provider.php`
- `Ui/Component/Listing/Column/{EntityName}Actions.php` — `admin-listing/templates/column-actions.php`

**Names in a new module.** The `admin-form` and `admin-listing` templates fit a module that already has
its own names. In a new module the grid, the form, the ACL and the table must agree, so replace these in
every file above, in this order, before you fill the other tokens:

| In the template | Write instead |
|-----------------|---------------|
| `{entity}_form` | `{vendor_lower}_{module_lower}_{entity}_form` |
| `{entity}_id` | `entity_id` |
| `{vendor_lower}_{entity}/` | `{vendor_lower}_{module_lower}/` |
| `{Vendor}_{Module}::{entity}` | `{Vendor}_{ModuleName}::main` |

The `title`, `is_active` and `content` fields in `form.xml` and the columns in `listing.xml` are samples.
Write the fields of `etc/db_schema.xml` in their place, each in the pattern of its type. Put the same form
fields, without the id, into `EDITABLE_FIELDS` of `Save.php`: it drops every posted key that is not listed.

**Rules for every admin controller:**

- Declare `public const ADMIN_RESOURCE = '{Vendor}_{ModuleName}::main';`
- POST controllers (`Save`, `Delete`) must implement `HttpPostActionInterface` and inject
  `\Magento\Framework\Data\Form\FormKey\Validator`.
- GET controllers must not mutate state.
- Never return raw data — use `ResultFactory` with appropriate result type.

**Rules for the edit form (if CRUD):**

- Generate every file marked "if CRUD" together. The form XML names the button and data-provider
  classes, so one missing file breaks the whole page. Without CRUD, drop the listing's
  "Add New" button and the edit/delete row actions and mass action instead.
- The entity id travels as the `entity_id` request parameter everywhere: form `requestFieldName`,
  buttons, grid row actions and the `Edit`, `Save` and `Delete` controllers.
- `Delete` reads it with `getRequest()->getParam('entity_id')`; it arrives in the URL, not the body.

**Admin route ID:** `{vendor_lower}_{module_lower}` (used as `<route id="...">` value).

---

## Frontend UI

**Depends on:** `core`

**Directories:**

- `Controller/{ControllerName}/`
- `view/frontend/layout/`
- `view/frontend/templates/`
- `ViewModel/`

**Files (with templates):**

- `etc/frontend/routes.xml` — `templates/frontend-routes.xml`
- `Controller/{ControllerName}/Index.php` — `templates/frontend-route-handler.php`
- `view/frontend/layout/{vendor_lower}_{module_lower}_{route}_index.xml` — `templates/frontend-layout.xml`
- `view/frontend/templates/{name}.phtml` — `templates/frontend-template.phtml`
- `ViewModel/{Name}ViewModel.php` — `templates/viewmodel.php` (existing) — implements `ArgumentInterface`
- `i18n/en_US.csv` (auto-included)

**Rules for templates:**

- All output: `$escaper->escapeHtml(__('…'))`, `$escaper->escapeHtmlAttr(…)`, `$escaper->escapeUrl(…)`.
- Never: `$block->escapeHtml()` (deprecated), raw `echo`, raw `print`.
- No business logic in templates — delegate to ViewModel.

**ViewModel rules:**

- Implement `\Magento\Framework\View\Element\Block\ArgumentInterface`.
- Constructor injection only.
- No direct ResourceModel access.

---

## REST API

**Depends on:** `core`, `service_contracts`

**Files (with templates):**

- `etc/webapi.xml` — `webapi/templates/webapi.xml`, without the `activate` example route
- `etc/acl.xml` (if not already present) — `webapi/templates/acl.xml`

The routes name `{Vendor}_{ModuleName}::view` and `::manage`. A resource that no `acl.xml` declares cannot be granted: only
a role or integration with access to everything gets through. Add both to an `acl.xml` that lacks them. When every route
is `self` or `anonymous` there is nothing to declare.

**Rules for every route:**

- Every `<route>` must have an explicit `resource` attribute:
    - `"self"` — authenticated customer acting on own data
    - `"{Vendor}_{ModuleName}::resource_id"` — admin-only
    - `"anonymous"` — public, requires an adjacent XML comment justifying the decision
- Handler class must be a `service_contracts` interface (never a concrete class).
- Input/output types must use DTO interfaces, not raw arrays.

---

## GraphQL

**Depends on:** `core`, `service_contracts`

**Directories:**

- `Model/Resolver/`
- `Model/Resolver/Mutation/` (if mutations declared)
- `Model/Resolver/Batch/` (if batch resolvers declared)

**Files (with templates):**

- `etc/schema.graphqls` — `templates/schema.graphqls`
- `Model/Resolver/Get{EntityName}.php` — `graphql/templates/query-resolver.php`
- `Model/Resolver/List{EntityName}.php` — `graphql/templates/paginated-resolver.php`
- `Model/Resolver/Mutation/Save{EntityName}.php`, `Delete{EntityName}.php` — `graphql/templates/mutation-resolver.php`
  (adapt: class name, `Mutation` namespace; `Save` loads the record first when `input.id` is set)
- `Model/Resolver/Batch/{EntityName}BatchResolver.php` — `graphql/templates/batch-resolver.php` (when avoiding N+1)

**Rules:**

- Resolvers implement `\Magento\Framework\GraphQl\Query\ResolverInterface`.
- Batch resolvers implement `\Magento\Framework\GraphQl\Query\Resolver\BatchResolverInterface`.
- Validate store scope and auth in every resolver.
- A mutation that loads a record by id (`Save` with `input.id`, `Delete`) must check that the record belongs
  to `$context->getUserId()` before it changes it. A logged-in customer is not enough: the id comes from the
  request. When the entity has no owner column, allow admin only, see `graphql/references/auth-patterns.md`.
- Copy `input` fields one by one through setters, never with `setData($args['input'])`.
- Mutations live in `Model/Resolver/Mutation/`.
- Avoid N+1 queries — use batch loading where the schema allows multiple items.

---

## Cron

**Depends on:** `core`

**Directories:**

- `Cron/`

**Files (with templates):**

- `etc/crontab.xml` — `cli-command/templates/crontab.xml`
- `Cron/{CronJobName}.php` — `templates/cron-job.php`

**Rules:**

- Cron classes must be idempotent and safe to retry (interrupted runs should not produce duplicates).
- Constructor injection only.
- `{cron_job_name}` format: `{vendor_lower}_{module_lower}_{description}` (e.g., `acme_order_export_send_pending`).
- `{CronGroup}` is `default` unless async execution is explicitly required. `{Schedule}` is `0 2 * * *`
  when the user gives none.

---

## Queue

**Depends on:** `core`

**Directories:**

- `Model/Consumer/`
- `Api/Data/`
- `Service/`

**Files (with templates):**

- `etc/communication.xml` — `message-queue/templates/communication.xml`
- `etc/queue_consumer.xml` — `message-queue/templates/queue_consumer.xml`
- `etc/queue_topology.xml` (binds the topic to the queue) — `message-queue/templates/queue_topology.xml`
- `etc/queue_publisher.xml` (when this module publishes) — `message-queue/templates/queue_publisher.xml`
- `etc/di.xml` preference for the message — `message-queue/templates/queue-di.xml`
- `Api/Data/{MessageName}Interface.php` — `message-queue/templates/message-interface.php`
- `Model/{MessageName}.php` — `message-queue/templates/message-model.php`
- `Model/{PublisherName}.php` (when this module publishes) — `message-queue/templates/publisher.php`
- `Model/Consumer/{ConsumerName}.php` — `message-queue/templates/consumer.php`
- `Service/{MessageName}Handler.php` — `templates/service.php` (adapt: `isProcessed({MessageName}Interface
  $message): bool` reads the state that `process({MessageName}Interface $message): void` writes)

**Tokens.** In these templates `{EntityName}` is the message, for example `OrderExportMessage`. Give it a
name of its own: the interface and the model of an entity with the same name would be overwritten.
`{ConnectionName}` is `db` and `{ExchangeName}` is `magento`, unless the project has a running RabbitMQ
broker: then `amqp`.

**Rules:**

- Consumer class must be idempotent.
- Constructor injection only.
- `{TopicName}`, `{QueueName}` and the `name` in `queue_consumer.xml` follow
  `{vendor_lower}.{module_lower}.{description}`. The handler attribute keeps the class `{ConsumerName}`.

---

## i18n (auto-included)

Auto-included when `admin_ui` or `frontend_ui` surface is declared.

**Files:**

- `i18n/en_US.csv` — `templates/i18n_en_US.csv`, initially empty (Magento CSV format: `"phrase","translation"` per line, no header row)

After implementing user-facing strings, regenerate:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/i18n/scripts/extract.sh {module_path} {module_path}/i18n/en_US.csv
```

Run it from the project root, with the module's path on the host. It uses `{ctx.magento_cli} i18n:collect-phrases`
when there is one and gives it the right path. Review the output: the file is overwritten; check for regressions.

---

## Tests (auto-included for non-vendor modules)

**Directories:**

- `Test/Unit/`
- `Test/Integration/`

**Files (with templates) — one test class per generated source class:**

- Service unit test: `templates/unit-test.php`
- Controller unit test: `templates/test-controller.php`
- Observer unit test: `templates/test-observer.php`
- Plugin unit test: `templates/test-plugin.php`
- GraphQL resolver unit test: `templates/test-resolver.php`
- Repository unit test: `templates/test-repository.php`
- Consumer unit test: `message-queue/templates/test-consumer-unit.php`
- MFTF smoke test (when a UI surface is declared, so that Marketplace functional coverage is not zero):
  `templates/mftf-test.xml` → `Test/Mftf/Test/{Vendor}{ModuleName}SmokeTest.xml`,
  `templates/mftf-actiongroup.xml` → `Test/Mftf/ActionGroup/`

All test files must follow PHPUnit 10 conventions. Use `createMock()` with typed
intersection (`SomeInterface&MockObject`) properties. No `getMockBuilder()`.

---

## Extensions (plugin / observer / events / patches)

Optional surfaces declared via the `extensions` flag (or by passing specific items in
the creation plan). These are commonly used both in new modules and when extending an
existing module. To add extensions to an existing module, re-invoke
`module-create` with `--mode=augment` so the skill writes only the new files
without recreating the module shell.

**Files (with templates):**

| Subsurface | File | Template |
| --- | --- | --- |
| Plugin | `Plugin/{TargetShortName}{Method}Plugin.php` | `templates/plugin.php` |
| Plugin DI wiring | `etc/di.xml` `<type>` fragment | `templates/di-plugin.xml` |
| Observer | `Observer/{DescriptiveName}Observer.php` | `templates/observer.php` |
| Observer event wiring | `etc/events.xml` | `templates/events.xml` |
| Data patch | `Setup/Patch/Data/{PatchName}.php` | `templates/data-patch.php` |
| Schema patch | `Setup/Patch/Schema/{PatchName}.php` | `templates/schema-patch.php` |
| EAV product attribute | `Setup/Patch/Data/Add{Code}Attribute.php` | `eav-attribute/templates/eav-add-product-attribute-patch.php` |
| EAV customer attribute | `Setup/Patch/Data/Add{Code}Attribute.php` | `eav-attribute/templates/eav-add-customer-attribute-patch.php` |
| EAV category attribute | `Setup/Patch/Data/Add{Code}CategoryAttribute.php` | `eav-attribute/templates/eav-add-category-attribute-patch.php` |
| EAV source model | `Model/Source/{Name}.php` | `eav-attribute/templates/source-model.php` |
| EAV backend model | `Model/Attribute/Backend/{Name}.php` | `eav-attribute/templates/backend-model.php` |
| Email template | `view/frontend/email/{name}.html` | `frontend/templates/email-template.html` |
| Email registration | `etc/email_templates.xml` | `frontend/templates/email_templates.xml` |

---

## Cross-Surface Integration Rules

| Surface combination | Additional requirement |
| --- | --- |
| `persistence` + `service_contracts` | Repository uses ResourceModel; DI preference declared in `etc/di.xml` |
| `service_contracts` + `rest_api` | `webapi.xml` handler maps to the repository interface |
| `rest_api` + `admin_ui` or `admin_config` | One `etc/acl.xml`, the `admin-listing` one: it has `::view` and `::manage` |
| `admin_ui` + `admin_config` | Shared `etc/acl.xml` with `::main` and `::config` resources |
| `admin_ui` + `persistence` | Grid uses UiComponent listing with ResourceModel collection |
| `frontend_ui` + any | `i18n/en_US.csv` auto-included |
| Any surface + `graphql` | Resolvers inject service contract interfaces, not concrete classes |
