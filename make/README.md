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

## Incremental deployment

`wc`, `wc-dev`, `harness`, `web`, and the `*-sync` targets are backed by stamp files in `.make/` whose prerequisites are the files each step consumes. Make runs a step only when one of its files is newer than its stamp, so re-running `make wc` after a no-change edit is a no-op and a change to one component rebuilds/imports/applies/restarts only that component. Stamps apply the overlay and restart their Deployment; the `rollout status` waits live in `harness`, `web`, `wc`, `wc-dev`, and `web-dev`, so re-running a target only polls when nothing changed. `k3s-down` removes `.make/`; delete an individual stamp or run `rm -rf .make` to force a full rerun. The force-run image targets (`docker-image`, `base-image`, `tools-image`, `web-image`, `web-dev-image`, `db-image`) always build.

`wc-harness:dev` is built from `wc-base:dev` (dev toolchain and formatters, from `base/Dockerfile`) and `wc-tools:dev` (per-tool binaries and manifests from `wc-tools/Dockerfile`, copied to `/home/wc/tools`). `harness-image` rebuilds the base and tools images first when their sources changed, then the harness image.

Cluster-touching targets depend on `k3s-ready` and only on the granular prerequisites they consume: `secrets-sync` → `db-sync`; `harness-sync` adds `k3s-keda`, and `web-sync` is independent of `harness-sync`. `harness-sync` and `web-dev` install KEDA first because the local-dev harness overlay contains the `ScaledObject` CRD. `k3s-keda` depends on `k3s-ready` and delegates to `make -C k8s/base/infrastructure/keda local-install`, so the chart pin comes from the `wywy-keda` submodule and a submodule bump reruns KEDA only. `wc` is `harness-sync`, `web-sync`, and `obs`, then waits for both rollouts; the restarts are issued before either wait so the two rollouts progress concurrently. `wc-dev` runs `web-dev` (which pulls in `harness`) and `obs`. `k3s-ready` waits only for the API server (`/readyz`), not the node; scheduling is covered by the rollout waits.

`k8s-secrets` renders `k8s/overlays/local-dev/secrets/` with kustomize + ksops and applies the DB and MCP credentials; `k8s-apply` also applies the base provider secret via the local-dev overlay.

`k8s/base/` holds the real deployment contract; `k8s/overlays/local-dev/` holds local k3s values (dev images, local DB host/SSL settings, local Postgres, local secrets, and local observability overrides). The local-dev overlay is split into `shared/` (namespace, configmaps, provider secret), `harness/` (harness, KEDA, prompt, formatters, skills), and `web/` (web UI); `harness/` and `web/` each include `shared/`. Base observability values live in `k8s/observability/base/` and are layered with `k8s/overlays/local-dev/observability/` by `obs`.

## In-cluster database

`k8s/overlays/local-dev/db/` runs Postgres in k3s behind the `wc-db` Service, so pods reach it at
`wc-db.wc.svc:5432` with no host networking. The `wc-db` Secret is SOPS-managed
in `k8s/overlays/local-dev/secrets/db/`; `make db` applies it, imports `postgres:18` into k3s, and
waits for the rollout. Data lives on the `wc-db-data` PVC; `make db-reset`
deletes it to force `bootstrap.sh` to run again on a fresh volume.
