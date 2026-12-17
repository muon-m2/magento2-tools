# Surface Recipes: PHP and DI

What `scripts/extract-surface.sh` reads for these surfaces, and the fields it writes. The numbers are the
order in which the script works.

## 1. Public API Surface (`@api`)

**Source files:** All `*.php` under the module directory.

**Recipe:**

```
grep -rn '@api' <module_path> --include='*.php'
```

**Output fields per entry:**
- `class` — short class or interface name (unqualified name from the declaration line)
- `kind` — `interface` or `class`
- `file` — relative path from module root
- `line` — line number of the `@api` annotation

Only classes and interfaces with `@api` in their docblock are public contract. Exclude
`@api` occurrences in inline comments that are not part of a class/interface declaration.

## 2. Events Observed (`etc/events.xml`)

**Source files:** `etc/events.xml`, `etc/frontend/events.xml`, `etc/adminhtml/events.xml`,
`etc/webapi_rest/events.xml`, `etc/crontab/events.xml`.

**Recipe:** Parse XML, extract `<observer>` elements:

```
grep -n 'name=\|instance=' etc/events.xml
```

Or via xmllint/xmlstarlet if available:

```
xmllint --xpath '//observer/@name | //observer/@instance | //event/@name' etc/events.xml
```

**Output fields per entry:**
- `event_name` — value of `<event name="...">` attribute
- `observer_name` — value of `<observer name="...">` attribute
- `observer_class` — value of `<observer instance="...">` attribute
- `area` — area derived from the file path (global/frontend/adminhtml/etc.)
- `file` — path to events.xml relative to module root

## 3. Events Fired (`dispatch(` calls)

**Source files:** All `*.php` under the module directory.

**Recipe:**

```
grep -rn 'dispatch(' <module_path> --include='*.php'
```

Look for `$this->eventManager->dispatch(`, `$eventManager->dispatch(`, or
`$this->_eventManager->dispatch(`. Extract the first string argument (event name).

**Output fields per entry:**
- `event_name` — first string literal argument to `dispatch()`
- `file` — path to the PHP file, relative to module root
- `line` — line number

Note: Dynamic event names (computed strings, variables) cannot be extracted statically;
skip them and note the count of dynamic dispatches separately.

## 4. Plugins (`etc/di.xml`)

**Source files:** `etc/di.xml`, `etc/frontend/di.xml`, `etc/adminhtml/di.xml`,
`etc/webapi_rest/di.xml`, `etc/graphql/di.xml`.

**Recipe:** Extract `<plugin>` elements:

```
grep -n '<plugin ' etc/di.xml
```

**Output fields per entry:**
- `plugin_name` — value of `name` attribute on `<plugin>`
- `plugin_class` — value of `type` attribute on `<plugin>`
- `target_type` — value of `name` attribute on the parent `<type>` element
- `sort_order` — value of `sortOrder` attribute (if present)
- `disabled` — true if `disabled="true"` is set
- `area` — area derived from the file path
- `file` — path to di.xml relative to module root

## 5. Preferences (`etc/di.xml`)

**Source files:** `etc/di.xml`, `etc/frontend/di.xml`, `etc/adminhtml/di.xml`,
`etc/webapi_rest/di.xml`.

**Recipe:** Extract `<preference>` elements:

```
grep -n '<preference ' etc/di.xml
```

**Output fields per entry:**
- `for` — value of `for` attribute (interface/class being replaced)
- `type` — value of `type` attribute (concrete class)
- `area` — area derived from the file path
- `file` — path to di.xml relative to module root

## 6. CLI Commands (`etc/di.xml` + `Console/`)

**Source files:** `etc/di.xml`, all `*.php` under `Console/Command/`.

**Recipe (DI registration):** Look for `CommandList` or `Magento\Framework\Console\CommandListInterface` entries:

```
grep -n 'CommandList\|CommandListInterface' etc/di.xml
```

**Recipe (command class):** In each `Console/Command/*.php`, extract the `setName()` call
value:

```
grep -rn 'setName(' Console/Command/ --include='*.php'
```

**Output fields per entry:**
- `command_name` — CLI name from `setName()` (e.g. `acme:orders:sync`)
- `class` — PHP class name
- `file` — path to the Command PHP file, relative to module root
- `description` — value from `setDescription()` call, if found

## 13. `@api` Method Signatures

**Source files:** All `*.php` under the module directory that bear an `@api` annotation on
the class or interface docblock (i.e. already captured in surface `api`).

**Recipe:** For each class/interface collected in surface 1, parse its public method
declarations:

```
grep -n 'public function' <api_file>
```

For each public method, extract:
- The method name.
- Its parameter list (name + type hint).
- Its return type hint (PHP 7+ `function foo(): ReturnType` syntax only).

Only `public function` declarations found in the file itself are collected; the extractor
does not resolve methods inherited from parent interfaces in other files.

**Output fields per entry:**
- `class` — short (unqualified) class/interface name — consistent with the `api` surface
- `method` — method name
- `params` — ordered list of `{ "name": "foo", "type": "string" }` objects (parameter name without leading `$`)
- `return_type` — return type as a string (`"void"`, `"int"`, FQCN, etc.)
- `file` — relative path from module root
- `line` — line number of the `public function` declaration

## Example

```json
"api_methods": [
  {
    "class": "SampleRepositoryInterface",
    "method": "getById",
    "params": [ { "name": "id", "type": "int" } ],
    "return_type": "SampleInterface",
    "file": "Api/SampleRepositoryInterface.php",
    "line": 14
  }
]
```
