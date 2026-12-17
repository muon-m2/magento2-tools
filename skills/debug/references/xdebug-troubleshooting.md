# Xdebug Troubleshooting

The `xdebug` mode verifies Xdebug configuration and surfaces common issues.

## Where Xdebug runs

`{xdebug}` below is `{ctx.stack_profile.xdebug_runner}` when the context has one, else `{ctx.runner}`.
Run it from the project root.

A stack with an `xdebug_runner` keeps Xdebug in a service of its own (`{ctx.stack_profile.xdebug_service}`):

- The PHP service behind `{ctx.runner}` has **no** Xdebug, by design. An empty
  `{ctx.runner} php -m | grep -i xdebug` is not a fault there. Do not install it into that service.
- A web request reaches the Xdebug service only when it carries the `XDEBUG_SESSION` cookie. The web
  server routes on that cookie, and on its value: the docker-magento web server sends only
  `XDEBUG_SESSION=PHPSTORM` there. Set it with a browser extension (Xdebug helper, IDE key `PHPSTORM`) or
  `curl -b XDEBUG_SESSION=PHPSTORM …`. Another value, or no cookie: the request runs in plain PHP, at
  full speed, and no breakpoint is hit. The rule is in the web server config (`map $cookie_XDEBUG_SESSION`).
- A CLI command is debugged by running it through `{xdebug}`: `{xdebug} bin/magento …`,
  `{xdebug} vendor/bin/phpunit …`. Without a listening IDE each such command prints
  "Xdebug: [Step Debug] Could not connect to debugging client" and runs on: that is no error.
- There is nothing to toggle. Do not look for an on/off script and do not restart containers.
- Is the service up: `docker compose ps {ctx.stack_profile.xdebug_service}`. If it is down, ask the user to
  start the stack (`{ctx.stack_profile.start}`).

`xdebug_runner` is `null` on a stack that has a profile: the Compose file defines no Xdebug service.
Say so; do not check `{ctx.runner}` instead.

## Checklist

### 1. Xdebug installed

```bash
{xdebug} php -m | grep -i xdebug
```

If empty: Xdebug is not loaded. Install via the project's image build (PECL or PHP-FPM
config). Do not edit `/etc/php/conf.d` ad-hoc.

### 2. Xdebug mode

```bash
{xdebug} php -r 'echo ini_get("xdebug.mode");'
```

Common modes:

- `develop,debug` — full step-through debugging
- `coverage` — code coverage measurement
- `develop,debug,profile` — also Cachegrind profiling

Set via `php.ini`:

```
xdebug.mode=develop,debug
```

### 3. Client connection

```bash
{xdebug} php -r 'echo ini_get("xdebug.client_host");'
{xdebug} php -r 'echo ini_get("xdebug.client_port");'
```

- `client_host`: usually `host.docker.internal` for Docker on Mac/Windows, or the host's
  Docker bridge IP on Linux.
- `client_port`: 9003 by default (changed from 9000 in Xdebug 3).

### 4. IDE listening

The IDE must listen on the configured port:

- PhpStorm: green telephone icon "Start Listening for PHP Debug Connections."
- VSCode: launch config `port: 9003`.

### 5. Path mapping

The container and host file paths differ. Map the Magento root, not the project root:

- Container: the working directory of the runner. `{ctx.stack_profile.container_root}` when the context
  has it, else ask: `{xdebug} pwd` (often `/var/www/html`).
- Host: `{project root}/{ctx.magento_root}`.

PhpStorm: Settings → PHP → Servers → add the mapping. The server name must match `PHP_IDE_CONFIG`
(`serverName=…`) of the Xdebug service, when that is set.

A path outside `{ctx.stack_profile.synced_paths}`, such as `vendor/`, is only in the container. The IDE
cannot step into code it has no copy of: bring the one package over,
`{ctx.stack_profile.sync_from} vendor/<vendor>/<package>`. Never copy all of `vendor/` without asking.

## Common Issues

| Symptom                        | Likely cause                                      |
|--------------------------------|---------------------------------------------------|
| Breakpoint never hits          | No `XDEBUG_SESSION` cookie or `XDEBUG_TRIGGER` on the request; or the command ran through `{ctx.runner}` on a stack with a separate Xdebug service |
| "Cannot find source file"      | Path mapping wrong                                |
| Connection refused             | IDE not listening; or wrong port                  |
| Slow page when Xdebug on       | Use `xdebug.mode=off` when not debugging          |
| Step-into shows generated code | Path mapping excludes `generated/` directory      |

## Toggling Xdebug

Only where Xdebug is in the PHP service itself (no `xdebug_runner`). Some projects have a Makefile target:

```bash
make xdebug-on
make xdebug-off
```

Check `Makefile` for `xdebug-on:` and `xdebug-off:` rules. If present, prefer them over
editing `php.ini` directly. With an `xdebug_runner` there is no toggle: see "Where Xdebug runs".

## Coverage Mode

For PHPUnit coverage:

```bash
{xdebug} env XDEBUG_MODE=coverage vendor/bin/phpunit --coverage-clover var/log/coverage.xml
```

`env` is needed: a bare `XDEBUG_MODE=coverage` after a container runner is taken as the command name.
With bare PHP (`{xdebug}` is empty) write `XDEBUG_MODE=coverage vendor/bin/phpunit …` in the Magento root.

Don't enable coverage globally — it slows non-coverage runs.

## Production

Xdebug must NOT be installed in production. The skill flags it as a Critical finding if
detected on a production-mode install. Use `mode=production` for performance.
