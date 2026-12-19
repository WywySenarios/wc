# wc Makefiles

## Prerequisites

- `docker`
- `kubectl`
- `helm`
- `kustomize`
- `ksops`
- `sops`
- `age`
- submodules initialized

## Makefiles

| path        | purpose        |
| ----------- | -------------- |
| `db.mk`     | local database |
| `docker.mk` | image builds   |
| `k3s.mk`    | local k3s      |

## Targets

| target              | purpose                                                                                                          |
| ------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `db`                | apply the SOPS DB secret and local-dev DB overlay, then wait for Postgres                                        |
| `db-apply`          | apply namespace and `db/` overlay only                                                                           |
| `db-import`         | import the Postgres server image into k3s when missing                                                           |
| `db-migrate-import` | build/import `wc-db-migrate:dev` when its sources changed                                                        |
| `db-image`          | build `wc-db-migrate:dev` (always)                                                                               |
| `db-sync`           | incrementally apply the DB manifests and wait for Postgres                                                       |
| `db-stop`           | scale the in-cluster Postgres to zero replicas                                                                   |
| `db-reset`          | delete the Postgres PVC, then recreate and bootstrap the database                                                |
| `base-image`        | build `wc-base:dev` (always)                                                                                     |
| `docker-image`      | build `wc-base:dev`, `wc-tools:dev`, and `wc-harness:dev` (always)                                               |
| `harness-image`     | build `wc-harness:dev` when harness, base, or tools sources changed                                              |
| `harness-import`    | build and import `wc-harness:dev` when its sources changed                                                       |
| `tools-image`       | build `wc-tools:dev` (always)                                                                                    |
| `web-image`         | build `wc-web:dev` from `wc-web/` (always)                                                                       |
| `web-import`        | build and import `wc-web:dev` when its sources changed                                                           |
| `web-dev-image`     | build `wc-web-dev:dev` with full devDependencies                                                                 |
| `k3s-up`            | start the k3s container                                                                                          |
| `kubeconfig`        | write `~/.kube/configs/wc`                                                                                       |
| `k3s-ready`         | start k3s, write kubeconfig, and wait for the API and node to be ready                                           |
| `k3s-keda`          | install KEDA via the `wywy-keda` submodule `local-install` when its Makefile, manifest, or `make/k3s.mk` changed |
| `k3s-observability` | install/update observability when its values changed                                                             |
| `k8s-secrets`       | render and apply the SOPS secrets (always)                                                                       |
| `k8s-apply`         | apply namespace, local-dev secrets, and local-dev overlay only                                                   |
| `k8s-secrets-edit`  | edit or rotate the SOPS secrets                                                                                  |
| `secrets-sync`      | incrementally apply secrets and restart deployments that consume them                                            |
| `harness-sync`      | incrementally apply manifests and restart `wc-harness`                                                           |
| `web-sync`          | incrementally apply manifests and restart `wc-web`                                                               |
| `k3s-deploy`        | incrementally run every deploy step; a no-change run is a no-op                                                  |
| `web-pf`            | port-forward `wc-web` on `127.0.0.1:4321`                                                                        |
| `web-dev`           | provision base manifests/DB, then deploy `wc-web` with Astro dev + host HMR                                      |
| `web-dev-apply`     | apply the `web-dev` overlay only                                                                                 |
| `web-dev-pf`        | port-forward the dev `wc-web` on `127.0.0.1:4321`                                                                |
| `web-dev-logs`      | follow the dev pod logs                                                                                          |
| `web-dev-down`      | restore the built local-dev `wc-web` Deployment and delete the source PV/PVC                                     |
| `k3s-e2e`           | prove the wake trigger, duplicate-hint idempotency, and KEDA scaling                                             |
| `k3s-web-logs`      | follow the web Deployment logs                                                                                   |
| `k3s-down`          | remove the k3s container, data volume, and `.make/` stamps                                                       |

`db-apply`, `k8s-apply`, `k8s-secrets`, and `web-dev-apply` only render and apply manifests; they never build or import images, run Helm, or wait on rollouts.

## Incremental deployment

`k3s-deploy` and the `*-sync` targets are backed by stamp files in `.make/` whose prerequisites are the files each step consumes. Make runs a step only when one of its files is newer than its stamp, so re-running `make k3s-deploy` after a no-change edit is a no-op and a change to one component rebuilds/imports/applies/restarts only that component. `k3s-down` removes `.make/`; delete an individual stamp or run `rm -rf .make` to force a full rerun. The force-run image targets (`docker-image`, `base-image`, `tools-image`, `web-image`, `web-dev-image`, `db-image`) always build.

`wc-harness:dev` is built from `wc-base:dev` (dev toolchain and formatters, from `base/Dockerfile`) and `wc-tools:dev` (per-tool binaries and manifests from `wc-tools/Dockerfile`, copied to `/home/wc/tools`). `harness-image` rebuilds the base and tools images first when their sources changed, then the harness image.

Cluster-touching targets depend on `k3s-ready` and only on the granular prerequisites they consume: `secrets-sync` → `db-sync` → `harness-sync` → `web-sync`. `harness-sync` and `web-dev` install KEDA first because the local-dev overlay contains the `ScaledObject` CRD. `k3s-keda` delegates to `make -C k8s/base/infrastructure/keda local-install`, so the chart pin comes from the `wywy-keda` submodule and a submodule bump reruns KEDA only. `k3s-deploy` is `k3s-ready`, KEDA, observability, and `web-sync`; it does not pull in unrelated targets.

`k8s-secrets` renders `k8s/overlays/local-dev/secrets/` with kustomize + ksops and applies the DB and MCP credentials; `k8s-apply` also applies the base provider secret via the local-dev overlay.

`k8s/base/` holds the real deployment contract; `k8s/overlays/local-dev/` holds local k3s values (dev images, local DB host/SSL settings, local Postgres, local secrets, and local observability overrides). Base observability values live in `k8s/observability/base/` and are layered with `k8s/overlays/local-dev/observability/` by `k3s-observability`.

## In-cluster database

`k8s/overlays/local-dev/db/` runs Postgres in k3s behind the `wc-db` Service, so pods reach it at
`wc-db.wc.svc:5432` with no host networking. The `wc-db` Secret is SOPS-managed
in `k8s/overlays/local-dev/secrets/db/`; `make db` applies it, imports `postgres:18` into k3s, and
waits for the rollout. Data lives on the `wc-db-data` PVC; `make db-reset`
deletes it to force `bootstrap.sh` to run again on a fresh volume.
