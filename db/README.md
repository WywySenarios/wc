# wc database

Liquibase runner and superuser bootstrap for the `wc` database.

`wc-web` and `wc-harness` use `wc_app`, which has DML only.

## Local database

Tilt applies `k8s/tilt/db` to the local k3d cluster: a Postgres 18
Deployment backed by the `wc-db-data` PVC, with `bootstrap.sh` mounted as a
ConfigMap at `/docker-entrypoint-initdb.d/`. `mise run tilt:up` starts the k3d cluster
and imports `postgres:18` first. Postgres 18 keeps its data under
`/var/lib/postgresql` (not `/var/lib/postgresql/data`).

The `wc-db` Secret is SOPS-encrypted in `k8s/overlays/local-dev/secrets/db/wc-db.sops.yaml` and
rendered with ksops by Tilt (`k8s/tilt/secrets`).
In-cluster consumers read `DATABASE_HOST` (`wc-db`), `DATABASE_PORT`, and
`DATABASE_NAME` from that Secret.

The official image only runs `/docker-entrypoint-initdb.d` on a fresh volume,
so `mise run tilt:down` removes the namespace and PVC (or `mise run tilt:down --destroy`
also removes the k3d cluster); the next `mise run tilt:up` re-bootstraps `bootstrap.sh`.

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
