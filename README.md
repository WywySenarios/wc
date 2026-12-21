# wc

Runs a coding agent in a container against a workspace. @TODO configureable workspace path.

## Prerequisites

- chat-completions LLM endpoint
- `docker`
- `kubectl`
- `helm`
- `kustomize`, `ksops`, `sops`, and `age` (provided by dotfiles)
- FUSE workspaces only: the host daemon, installed from the `wc-fuse` repository

## Local quickstart

```sh
make k3s-up
make kubeconfig
make k3s-deploy
make web-pf
```

`make k3s-deploy` is a wrapper over `make harness`, `make web`, and `make obs`: it installs KEDA, builds and imports the images, applies the local-dev SOPS secrets, deploys the in-cluster Postgres (`k8s/overlays/local-dev/db/` via `db/`), applies the local-dev harness overlay (`k8s/overlays/local-dev/harness/`) and web overlay (`k8s/overlays/local-dev/web/`), runs the `db-migrate` initContainer, and waits for both rollouts. It is incremental: each step has a stamp in `.make/` keyed on its source files, so a no-change run is a no-op and a changed component only rebuilds/reapplies/restarts that component. `make harness` redeploys only the harness, `make web` redeploys only the web UI, and `make obs` installs/updates the observability charts. `make web-pf` serves the web UI on `127.0.0.1:4321`.

The web UI is locked behind authentication with a shared token in `k8s/overlays/local-dev/secrets/auth/wc-auth.sops.yaml`.
The API accepts `Authorization: Bearer`.

Manifest-only changes without building images or installing charts: `make k8s-apply`, `make db-apply`, `make web-dev-apply`, or the incremental `make harness-sync` / `make web-sync` / `make db-sync` / `make secrets-sync`.

Database-only work: `make db` reapplies the local-dev Postgres manifests and `make db-reset` deletes the PVC to re-bootstrap.

Teardown:

```sh
make k3s-down
rm ~/.kube/configs/wc
```

## Manifests

`k8s/base/` holds most deployment information.
A real deploy overlay shall supply image tags/digests, DB host/SSL settings, and any additional secrets.

`k8s/overlays/local-dev/` holds everything local k3s needs that a real deployment would supposedly provide: `:dev` image tags, local DB host/SSL settings, in-cluster Postgres, hot reload, local SOPS secrets, etc. The overlay is split into `shared/` (namespace, configmaps, provider secret), `harness/` (adds the harness, KEDA, prompt, formatters, skills), and `web/` (adds the web UI); `harness/` and `web/` each include `shared/`. `make harness`, `make web`, `make k3s-deploy`, `make k8s-secrets`, `make db`, and `make web-dev` target
paths under this overlay.

## Models

Configure LLM endpoints and API keys in `k8s/base/providers/providers.sops.yaml`.
Schema testing (`test/test_providers_schema.py`) will validate key existence but will not validate values.

`wc-web` lists `<provider>/<model>` ids from each provider's live `/models` endpoint.
Optional `WC_DEFAULT_MODEL` is used only when that model is currently offered.
Standard `/models` responses do not advertise per-model reasoning efforts: `wc-web` reads an optional `reasoning_efforts` list if a provider returns it, otherwise falls back to the non-secret `k8s/base/reasoning-efforts/reasoning-efforts.yaml` config.

## MCP servers

MCP servers shall be listed in `k8s/base/mcp/servers.yaml`.
The harness connects per session and fails closed: a server it cannot reach
crashes the harness pod, while the web UI stays up.

Each discovery is recorded in `session_mcp`. The web UI shows the latest status
at `/mcp` and on each session page, including the connection error.

Authentication tokens shall be located in the `wc-mcp-tokens` secret.

You can refresh the secrets for local development with `make k8s-secrets`.

## Limitations

- Cancelling a run terminates its worker pod with SIGTERM. Cancellation is expected to be a common action, so this can cause pod churn and performance (latency) problems.

## Known Issues

## See also

- `make/*.mk`
- [wc-fuse](https://github.com/WywySenarios/wc-fuse)
- [wc-web](https://github.com/WywySenarios/wc-web)
