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

| target             | purpose                                                              |
| ------------------ | -------------------------------------------------------------------- |
| `db`               | apply the SOPS DB secret and `db/k8s/`, then wait for Postgres       |
| `db-image`         | build `wc-db-migrate:dev`                                            |
| `db-stop`          | scale the in-cluster Postgres to zero replicas                       |
| `db-reset`         | delete the Postgres PVC, then recreate and bootstrap the database    |
| `docker-image`     | build `wc-harness:dev`                                               |
| `web-image`        | build `wc-web:dev` from `wc-web/`                                    |
| `web-dev-image`    | build `wc-web-dev:dev` with full devDependencies                     |
| `k3s-up`           | start the k3s container                                              |
| `kubeconfig`       | write `~/.kube/configs/wc`                                           |
| `k3s-keda`         | install KEDA                                                         |
| `k8s-secrets`      | render and apply the SOPS secrets                                    |
| `k8s-secrets-edit` | edit or rotate the SOPS secrets                                      |
| `k3s-deploy`       | import images, install KEDA, apply secrets, `db/k8s/`, `k8s/`        |
| `web`              | build and deploy everything                                          |
| `web-pf`           | port-forward `wc-web` on `127.0.0.1:4321`                            |
| `web-dev`          | deploy `wc-web` with Astro dev + HMR from host `wc-web/src/`         |
| `web-dev-pf`       | port-forward the dev `wc-web` on `127.0.0.1:4321`                    |
| `web-dev-logs`     | follow the dev pod logs                                              |
| `web-dev-down`     | restore the built `wc-web` Deployment and delete the source PV/PVC   |
| `k3s-e2e`          | prove the wake trigger, duplicate-hint idempotency, and KEDA scaling |
| `k3s-web-logs`     | follow the web Deployment logs                                       |
| `k3s-down`         | remove the k3s container and data volume                             |

`k8s-secrets` renders `k8s/secrets/` with kustomize + ksops and applies the LLM key and DB credentials.

## In-cluster database

`db/k8s/` runs Postgres in k3s behind the `wc-db` Service, so pods reach it at
`wc-db.wc.svc:5432` with no host networking. The `wc-db` Secret is SOPS-managed
in `k8s/secrets/db/`; `make db` applies it, imports `postgres:18` into k3s, and
waits for the rollout. Data lives on the `wc-db-data` PVC; `make db-reset`
deletes it to force `bootstrap.sh` to run again on a fresh volume.
