# wc database

Liquibase runner and superuser bootstrap for the `wc` database.

`wc-web` and `wc-harness` use `wc_app`, which has DML only.

## Local database

`make db` starts `postgres:18` with `bootstrap.sh` mounted into
`/docker-entrypoint-initdb.d/`. It binds to the Docker bridge gateway by default
and also publishes `127.0.0.1` for host tools. Postgres 18 keeps its data under
`/var/lib/postgresql` (not `/var/lib/postgresql/data`).

For `make` flows, the Makefile supplies `DATABASE_HOST`, `DATABASE_PORT`, and
`DATABASE_NAME` from `DB_HOST`/`DB_PORT`/`DB_NAME`; direct invocations must set
them.

## Migrations

Future migrations APPEND new `--changeset wc_migrator:<id>` blocks to the same
file. Liquibase checksums are per-changeset, so appending is safe; never modify
an applied changeset. A migration that creates tables must also append a new
`grants-wc-<seq>` changeset granting `wc_app` DML on those tables and repeat
`GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public` for new sequences.

Liquibase creates `DATABASECHANGELOG` and `DATABASECHANGELOGLOCK` itself. The
grants changeset revokes all privileges on them from `wc_app`. On a fresh
database `wc_app` has no grants there, so the REVOKE is a no-op; it exists to
undo a broad grant (for example `GRANT ALL ON ALL TABLES`) on a loosely
provisioned database. `wc_app` must never read or write Liquibase's bookkeeping.

Roles, the database, and schema usage are superuser bootstrap concerns of
`bootstrap.sh`, not of this changelog.
