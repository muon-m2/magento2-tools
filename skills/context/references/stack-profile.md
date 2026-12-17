# Stack Profile

How a skill works on a project whose PHP runs in a container that shares only part of the Magento
root with the host. The context names such a project in `stack` and describes it in `stack_profile`
(`context-schema.md`). Today the only stack is `docker-magento` (markshust/docker-magento).

Read the profile, never the stack name. A project without a profile (`stack_profile: null`) needs
none of this: every rule below does nothing there.

## Two views of one tree

| | Host | Behind `{ctx.runner}` |
|---|---|---|
| Magento root | `{ctx.magento_root}` (e.g. `src`) | the working directory (`.`) |
| A module | `{ctx.magento_root}/app/code/Acme/Foo` | `app/code/Acme/Foo` |

- **Read, write and edit files with the host path.**
- **Pass the path without the root prefix to a command behind the runner.** In a script:
  `m2_runner_path <host path>` from `scripts/lib/common.sh`. It changes nothing for bare PHP.
- **Run the runner from the project root.** `bin/clinotty` and the other stack scripts use relative
  paths. Never `cd` first.
- **Set an environment variable behind the runner with `env`:** `{ctx.runner} env XDEBUG_MODE=coverage vendor/bin/phpunit …`.
  A bare `VAR=value` after the runner is taken as the command name.

## Shared and not shared

`stack_profile.synced_paths` lists what the host and the container share, relative to the Magento
root. `["."]` means the whole root. `null` means the mounts could not be read: treat every path as
not shared.

A path outside that list exists on one side only. With the default docker-magento mounts that is
`vendor/`, `bin/`, `pub/`, `dev/`, `lib/` and files in the root such as `phpstan.neon`. The host may
hold an old copy of them: `bin/setup` leaves one. The container is the truth for such a path, and the
context is resolved that way (`runner-detection.md`, "Host or container").

| You did or need | Do |
|---|---|
| Wrote a file the container must see, outside `synced_paths` | `{ctx.stack_profile.sync_to} <path relative to the root>`. In a script: `m2_stack_push <path>` |
| A command behind the runner wrote a file you must read, outside `synced_paths` | `{ctx.stack_profile.sync_from} <path>`. In a script: `m2_stack_pull <path>` |
| Need to read one file that only the container has | `{ctx.runner} cat <path>` |
| Need to search `vendor/` and the host has none | `{ctx.runner} grep -rn … vendor/<package>`, or pull that one package |
| Is a tool or file there? | Ask the runner (`{ctx.runner} test -e <path>`), not the host |

Copy only the paths you name. Never copy all of `vendor/` or the whole root without asking the user.
Both copy tools run from the project root and need the stack to be up.

## Services

| Need | Use |
|---|---|
| PHP, Composer, the Magento CLI | `{ctx.runner}`, `{ctx.composer}`, `{ctx.magento_cli}` |
| Xdebug or coverage | `{ctx.stack_profile.xdebug_runner}`: the PHP service has no Xdebug when this is set |
| `mysql`, `mysqldump` | behind `{ctx.runner}`, with the host name and credentials from `app/etc/env.php` |
| Start a stack that is down | `{ctx.stack_profile.start}`. Ask the user first; never fall back to PHP on the host |

A field that is `null` means the stack has no such thing: go on without it and say so.
