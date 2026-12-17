# Runner Detection

Algorithm for resolving `{runner}`, `{runner_kind}`, `{magento_cli}`, `{composer}`, `{stack}` and `{stack_profile}`.

## Output model

The resolver emits two related fields:

- `runner` — the command-prefix that puts subsequent argv inside a PHP-capable environment.
    - For docker modes it is a non-empty wrapper like `docker compose exec -T -u magento php`, or the
      command of a recognised stack, such as `bin/clinotty`.
    - It is run from the project root. `bin/clinotty` is a path relative to it, so do not change the directory first.
    - A container runner works in the Magento root. Give it paths relative to that root, without
      `{magento_root}/`. Bare PHP works in the project root and gets paths from there.
    - For **bare host PHP** it is the **empty string** (`""`). Downstream callers that do
      `${RUNNER} php -r '...'` therefore produce ` php -r '...'`, which works correctly.
    - When no PHP environment can be detected, the resolver emits `runner: ""` together
      with `runner_kind: "null"`.
- `runner_kind` — one of `null`, `bare`, `docker-compose`, `docker-exec`, `custom`.
  Use this when you need to branch on the mode. Treat `null` as "no PHP available".

Empty `runner` is **only** valid when `runner_kind` is `bare` (or `null`). Consumers that
test `[ -n "$RUNNER" ]` to decide whether PHP is available will incorrectly skip bare
mode — read `runner_kind` instead.

## Priority Order

1. **A container the user named**, while it runs: the `M2_PHP_CONTAINER` environment variable, else
   `"php_container"` in `.claude/m2.json`.
    - `runner = "docker exec -i {container}"`, `runner_kind = "docker-exec"`.
    - When it is the container of the Compose service that step 3 or 4 would pick, the runner is the command
      of that step, because that sets the user. `resolution_source.runner` names both.
    - One that does not run is dropped, and detection goes on. `doctor` reports it.

2. **`CLAUDE.md` hint.** If `CLAUDE.md` contains `Docker prefix:` or `Runner:` (e.g.
   `Docker prefix: docker exec -i my-php`), use the value verbatim.
   `runner_kind = "custom"`, or `bare` for `Runner: php`. `resolution_source.runner = "CLAUDE.md hint"`.

3. **A recognised stack** (see "Development stacks" below), instead of steps 4 to 6.
    - Its PHP service runs → `runner` is the stack's own command when that script is executable
      (`bin/clinotty`), else `docker compose exec -T {php_service}`. No `-u`: the image runs as the right user.
      Only an explicit `Docker user:` in `CLAUDE.md` gives `docker compose exec -T -u {user} {php_service}`.
      `runner_kind = "docker-compose"`. `resolution_source.runner` names the stack.
    - It does not run, or there is no `docker` → `runner_kind = "null"`. No container found by its name and no PHP
      of the host takes its place: neither is the environment of this project. `resolution_source.runner` and a
      warning say how to start it (`stack_profile.start`).
    - Steps 1 and 2 still win. A named container that is the stack's PHP service keeps the stack's command.

4. **Docker Compose running container.**
    - Probe: `docker compose ps --services --filter status=running`. A service named `php`, `phpfpm` or `php-fpm`
      is taken first, then `fpm` or `web`.
    - If matched → `runner = "docker compose exec -T -u {magento_user} {service}"`,
      `runner_kind = "docker-compose"`.
    - `{magento_user}` resolves from `CLAUDE.md` `Docker user:` or defaults to `magento`.

5. **A container found by its name.** Patterns: `magento.*php`, `m2.*php`, any `<name>-php`
   (optionally suffixed `-1`), or a bare `php` container. No project name is hardcoded.
    - The container must also belong to this project: it mounts the project, or its Compose project
      lives there. Others are ignored with a warning, because a command in another project's
      container would change the wrong store.
    - Matched → `runner = "docker exec -i {container}"`, `runner_kind = "docker-exec"`.

6. **Bare PHP.**
    - Probe: `command -v php && php --version` — both must succeed.
    - `runner = ""` (empty) and `runner_kind = "bare"`.
    - `resolution_source.runner = "bare php on PATH"`.

7. **No runner.** `runner = ""`, `runner_kind = "null"`. Consumers that require PHP must
   report "no PHP runner available" and refuse to proceed.

## Development stacks

A stack is a known local environment. It is recognised from files alone, without Docker, and whichever runner wins.

| `stack` | Recognised by |
|---------|---------------|
| `docker-magento` | `bin/clinotty` at the project root, and `compose.yaml` (else `docker-compose.yml`) there uses a `markoshust/magento-*` image |

`resolution_source.stack` says how it was recognised and whether the PHP service runs, or why a project that looks
like one is not one. Without a stack, `stack` and `stack_profile` are `null` and everything resolves as before.

`stack_profile` is what a consumer works with. Never branch on the name of the stack: read the profile, so that
another stack needs no change in the consumer.

| Field | Meaning | `docker-magento` |
|-------|---------|------------------|
| `php_service` | Compose service that runs PHP | `phpfpm` |
| `xdebug_service` | Service with Xdebug when it is a separate one, else `null`. The PHP service has no Xdebug then | `phpfpm-xdebug`, if the Compose file defines it |
| `db_service` | Service of the database, else `null` | `db`, if defined |
| `host_root` | The Magento root on the host, same as `magento_root` | `src` |
| `container_root` | That folder in the container, the working directory of the runner | `/var/www/html` |
| `synced_paths` | Paths below the Magento root that the running PHP container gets from the host. `["."]`: the whole root. `null`: not running, or not readable | from `docker inspect`, never a fixed list |
| `sync_to`, `sync_from` | Script that copies a path, given relative to the Magento root, into the container, and back. `null` if missing | `bin/copytocontainer`, `bin/copyfromcontainer` |
| `start` | Script that starts the containers | `bin/start` |
| `xdebug_runner` | Command prefix without a TTY for `xdebug_service`, else `null` | `bin/docker-compose exec -T phpfpm-xdebug`, or `docker compose exec -T …` when that script cannot be run |

What follows from `synced_paths`, unless it is `["."]`:

- A file outside these paths is in one place only. `bin/magento` and `vendor/` are normally only in the container, so
  ask the runner whether a file exists, not the host.
- A file written on the host outside these paths does not reach the container: copy it with `sync_to`. A file that
  a command created in the container outside them, such as `composer.lock` changes or generated code, comes back
  with `sync_from`.
- A file that is mounted under another name, such as `nginx.conf.sample` as `nginx.conf`, is not listed, and
  neither is a folder that comes from outside the Magento root.

`synced_paths` is read from the running container, not assumed: `docker inspect` says what is mounted, and
`docker compose config`, with the Compose files that the container was started with, says from which host path.
Both are needed, because Docker Desktop on WSL2 reports most sources as an opaque path below
`docker-desktop-bind-mounts/`. Without the Compose model such a mount counts when the host has that path.

### Host or container

With a container runner of a recognised stack the resolver reads each path where it is the truth:

| Path | Read from |
|---|---|
| in `synced_paths` (or below an entry) | the host |
| not in `synced_paths`: normally `vendor/`, `bin/magento`; `composer.json`, `composer.lock` and `app/etc/config.php` while `bin/setup` installs | the container, behind the runner. A copy on the host is not read: it can be old |

So a `vendor/` on the host counts only when the container shares it. Everywhere else the host is read: without a
stack, with `Runner: php`, and while the stack is down. A source string then names the place, for example
`composer.json in the runner:magento/product-community-edition`.

No PHP is needed on the host. `composer.json`, `composer.lock` and the theme files are read with `python3`;
`app/etc/config.php` is evaluated by PHP on the host when there is one, else by the PHP of the container.

`magento_root` is `host_root` of the stack even when that folder holds no `app/code` yet. `M2_MAGENTO_ROOT` and
`.claude/m2.json` still win.

## Magento CLI Resolution

Once `runner` is resolved:

- If `bin/magento` exists at `{magento_root}/bin/magento` or `bin/magento`. For a recognised stack only the first
  counts, and only when the container shares `bin/`: `bin/magento` in the project root of docker-magento is its own
  wrapper, and a copy in `src/bin` that is not shared proves nothing:
    - Docker modes: `magento_cli = "{runner} bin/magento"`.
    - Bare mode: `magento_cli = "bin/magento"`, with `{magento_root}/` before it when that is not `.`.
- Else, in a Docker or custom mode, the runner is asked: `{runner} test -f bin/magento`. Found →
  `magento_cli = "{runner} bin/magento"`, and `resolution_source.magento_cli` says that the file is not on the host,
  or that the copy on the host is not shared.
- Else: `magento_cli = null`.

The path is relative to the working directory of the runner. For Docker containers
with `WORKDIR /var/www/html`, the command resolves inside the container's workdir.

## Composer Resolution

- Docker modes: `composer = "{runner} composer"`.
- Bare mode (or no runner): if host `composer` is on PATH → `composer = "composer"`,
  else `composer = null`.

## Why Docker Beats Bare PHP

Magento installs that have a `docker-compose.yml` define the correct PHP version,
extensions, and Magento root layout. Host PHP may differ. Use Docker when both are
available; override via `CLAUDE.md` (`Runner: php`) to force bare PHP — that path also
sets `runner_kind = "bare"`.

## Why `-T` and `-u magento`

- `-T` disables TTY — captured output stays clean.
- `-u magento` runs as the Magento non-root user, so file ownership in `var/`, `pub/`,
  `generated/` matches Magento's expectations.
- A recognised stack gets no `-u`: its image has its own user (`app` in docker-magento) and no `magento` user,
  so `-u magento` would stop every command.

## Edge Cases

| Case                                                    | Behaviour                                                                                  |
|---------------------------------------------------------|--------------------------------------------------------------------------------------------|
| `docker-compose.yml` exists but no container is running | Fall through to bare PHP (step 6). Not for a recognised stack: `runner_kind = "null"`.     |
| Two compose services match `php`                        | Use the first; warn the user.                                                              |
| `CLAUDE.md` hint runner fails to exec                   | Report the error; do NOT silently fall through. The user explicitly asked for this runner. |
| Multiple Magento roots                                  | Resolver fails; ask user which root.                                                       |
| No PHP at all                                           | `runner = ""`, `runner_kind = "null"`; consumers degrade.                                  |

## Consumer Pattern

```bash
# Read structured kind, not the legacy runner string.
RUNNER_KIND=$(jq -r .runner_kind .claude/.cache/context.json)
RUNNER=$(jq -r .runner       .claude/.cache/context.json)

case "$RUNNER_KIND" in
    bare|docker-compose|docker-exec|custom)
        # PHP is available; ${RUNNER} php -r '...' works in all four modes.
        ;;
    null)
        echo "no PHP runner available" >&2
        exit 1
        ;;
esac
```
