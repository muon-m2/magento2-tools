# Rollback Recipes

Per-step rollback procedures. Triggered only when Phase 3 (execute) hits a non-zero
exit code from the corresponding step.

Rollback is best-effort. Each recipe ends by either restoring known-good state or
clearly reporting "manual intervention required" with the next steps.

## `module:enable` failed

Likely cause: missing dependency, missing `registration.php`, or DI conflict.

```
{magento_cli} module:disable {modules}
{magento_cli} cache:flush
```

If the module was partially registered (some files exist in `generated/`), also:

```
rm -rf generated/code/{Vendor}/{Module}
rm -rf generated/metadata/{Vendor}_{Module}*
```

## `setup:upgrade` failed

Likely cause: failing data/schema patch or schema declaration conflict.

Old code plus another `setup:upgrade` does not bring the database back. Applied data patches stay recorded in
`patch_list`: they are neither run again nor reverted, unless a patch implements `PatchRevertableInterface` and
the module is uninstalled. A column or table that declarative schema dropped is gone. Only a dump from before
the deploy restores either.

1. Read the exact failure from stdout/stderr.
2. Identify the failing patch class (usually visible in the trace).
3. If `--snapshot` was set, revert the code, then restore the files and, when there is a
   `deploy-{env}-{timestamp}-db.sql.gz`, the database. Both are in [Snapshot Restore](#snapshot-restore). Then upgrade:
   ```
   git revert <deploy commit hash>
   # restore the files and the database here
   {magento_cli} setup:upgrade
   ```
4. If no snapshot:
   ```
   git revert <deploy commit hash>
   {magento_cli} setup:upgrade
   ```
5. If the schema has already partially applied AND there is no down-migration: STOP.
   Report which patch ran successfully and which failed; the DBA must inspect manually.

## `setup:di:compile` failed

Likely cause: missing required type, syntax error, or interface mismatch in a generated
factory.

```
rm -rf generated/code generated/metadata
{magento_cli} setup:di:compile
```

If a second run also fails:

- If `--snapshot`: restore `generated/` from the snapshot. The deploy is partial; flag
  for manual resolution.
  ```
  rm -rf generated
  tar -xzf {snapshot.tar.gz} generated
  ```
- If no snapshot: report. Manual intervention required.

## `setup:static-content:deploy` failed

Likely cause: missing theme dependency, JS/LESS compile error.

```
rm -rf pub/static/* var/view_preprocessed/*
{magento_cli} setup:static-content:deploy -f --theme={previous_theme_state}
```

Re-deploy with the previous version's theme list. Static failures are rarely
deploy-blocking — the prior assets are still being served from CDN/cache.

## `cache:flush` failed

Idempotent. No rollback needed. Re-run.

## `indexer:reindex` failed

```
{magento_cli} indexer:reset {indexer_id}
```

Marks the indexer invalid; on-save or scheduled cron will re-process. The data is
still queryable from the source tables (just not from the flat tables).

## `queue:consumers:start` failed

```
{magento_cli} queue:consumers:stop {consumer}
```

If the queue contains poison messages: manual inspection of RabbitMQ / DB queue table.

## `maintenance:enable` / `maintenance:disable` failed

Most often: file permission issue on `var/.maintenance.flag`. Manual:

```
touch var/.maintenance.flag          # enable
rm -f var/.maintenance.flag          # disable
```

## Snapshot Restore

Run these in the Magento root on the host (`{ctx.magento_root}`): the paths in the archive are
relative to it. `generated/` and `var/` are restored on the host, so they must be shared with the PHP
container; `snapshot.sh` writes no snapshot when the stack profile says they are not.

```
ts=$(date +%s)
mv generated "generated.failed.$ts"
mv var "var.failed.$ts"
tar -xzf {snapshot.tar.gz}
{magento_cli} cache:flush
```

- The archive leaves out the contents of `var/cache`, `var/page_cache`, `var/log`, `var/session` and
  `var/tmp`. Logs and file sessions are in `var.failed.*`: copy back what you need.
- `var/.maintenance.flag` returns to its state at snapshot time. Run `maintenance:enable` again when
  the store must stay closed.
- With `--include-vendor` the archive holds all of `vendor/`. Run `mv vendor "vendor.failed.$ts"`
  before the `tar` command as well, so that no file of the failed update stays. An archive that a
  version before 3.0 wrote lacks every path below `vendor/` that starts with `Test`, production
  classes included. With one of those, leave `vendor/` in place and run `composer install` instead.
- Where `vendor/` is not shared with the host (`{ctx.stack_profile.synced_paths}`), `snapshot.sh` wrote
  it from the container into a second archive, `…-snapshot-vendor.tar.gz`. Restore it there, from the
  project root: `{ctx.runner} mv vendor "vendor.failed.$ts"`, then
  `{ctx.runner} tar -xzf - < {snapshot-vendor.tar.gz}`.

The database, from the dump `--include-db` wrote (`snapshot.sh` prints this command filled in):

```
gunzip < deploy-{env}-{timestamp}-db.sql.gz | MYSQL_PWD=<pass> mysql -h <host> -P <port> -u <user> <dbname>
```

Behind a container runner the dump was taken in the container, and it goes back the same way, from the
project root. The DB host name only resolves there, and the host needs no MySQL client:

```
gunzip < deploy-{env}-{timestamp}-db.sql.gz | {ctx.runner} env MYSQL_PWD=<pass> mysql -h <host> -P <port> -u <user> <dbname>
```

Host, user and database name are in `app/etc/env.php`. A runner without `-T` or `-i` does not pass
stdin on: use the `-T` form (`docker compose exec -T <php service> …`).

Tables that the failed upgrade created are not in the dump and stay. Verify with the smoke tests.

## Reporting Rollback

The deploy report lists each rollback action taken, the result (success / partial /
failed), and the recommended manual next step for any partial result. Critical: never
mark a deploy "succeeded" if any rollback ran — it's "deploy failed; rollback {result}".
