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

| target             | purpose                                                                       |
| ------------------ | ----------------------------------------------------------------------------- |
| `db`               | apply the SOPS DB secret and local-dev DB overlay, then wait for Postgres     |
| `db-image`         | build `wc-db-migrate:dev`                                                     |
| `db-stop`          | scale the in-cluster Postgres to zero replicas                                |
| `db-reset`         | delete the Postgres PVC, then recreate and bootstrap the database             |
| `docker-image`     | build `wc-harness:dev`                                                        |
| `web-image`        | build `wc-web:dev` from `wc-web/`                                             |
| `web-dev-image`    | build `wc-web-dev:dev` with full devDependencies                              |
| `k3s-up`           | start the k3s container                                                       |
| `kubeconfig`       | write `~/.kube/configs/wc`                                                    |
| `k3s-keda`         | install KEDA                                                                  |
| `k8s-secrets`      | render and apply the SOPS secrets                                             |
| `k8s-secrets-edit` | edit or rotate the SOPS secrets                                               |
| `k3s-deploy`       | import images, install KEDA, apply secrets, DB, and `k8s/overlays/local-dev/` |
| `web-pf`           | port-forward `wc-web` on `127.0.0.1:4321`                                     |
| `web-dev`          | deploy `wc-web` with Astro dev + HMR from host `wc-web/src/`                  |
| `web-dev-pf`       | port-forward the dev `wc-web` on `127.0.0.1:4321`                             |
| `web-dev-logs`     | follow the dev pod logs                                                       |
| `web-dev-down`     | restore the built local-dev `wc-web` Deployment and delete the source PV/PVC  |
| `k3s-e2e`          | prove the wake trigger, duplicate-hint idempotency, and KEDA scaling          |
| `k3s-web-logs`     | follow the web Deployment logs                                                |
| `k3s-down`         | remove the k3s container and data volume                                      |

`k8s-secrets` renders `k8s/overlays/local-dev/secrets/` with kustomize + ksops and applies the LLM key and DB credentials.

`k8s/base/` holds the real deployment contract; `k8s/overlays/local-dev/` holds local k3s values (dev images, local DB host/SSL settings, local Postgres, local secrets, and local observability overrides). Base observability values live in `k8s/observability/base/` and are layered with `k8s/overlays/local-dev/observability/` by `k3s-observability`.

## In-cluster database

`k8s/overlays/local-dev/db/` runs Postgres in k3s behind the `wc-db` Service, so pods reach it at
`wc-db.wc.svc:5432` with no host networking. The `wc-db` Secret is SOPS-managed
in `k8s/overlays/local-dev/secrets/db/`; `make db` applies it, imports `postgres:18` into k3s, and
waits for the rollout. Data lives on the `wc-db-data` PVC; `make db-reset`
deletes it to force `bootstrap.sh` to run again on a fresh volume.
