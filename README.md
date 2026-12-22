# wc

Runs a coding agent in a container against a workspace. @TODO configureable workspace path.

## Prerequisites

- chat-completions LLM endpoint
- `docker`
- `kubectl`
- `helm`
- `tilt`, `kustomize`, `ksops`, `sops`, and `age` (provided by dotfiles)
- FUSE workspaces only: the host daemon, installed from the `wc-fuse` repository

## Local quickstart

Local development runs under Tilt and the k3d cluster it drives:

```sh
mise trust
mise run tilt:up
```

The task boots the k3d cluster, writes `~/.kube/configs/wc`, and starts Tilt. Tilt renders the pinned KEDA and observability charts with `helm template` and applies their manifests. Tilt builds images with `docker_build`, renders `k8s/tilt/` with kustomize + ksops (including SOPS secrets), watches source/secret inputs, and port-forwards the web UI on `4321`.

Hot reload for `wc-web`:

```sh
mise run tilt:up --web-dev
```

Edit SOPS-encrypted local secrets directly with `sops <path>`; Tilt re-renders on save.

The web UI is locked behind authentication with a shared token in `k8s/overlays/local-dev/secrets/auth/wc-auth.sops.yaml`.
The API accepts `Authorization: Bearer`.

Database work: Tilt imports `postgres:18` and applies `k8s/tilt/db`; Postgres data lives on the `wc-db-data` PVC and is removed by teardown.

Teardown:

```sh
mise run tilt:down            # Tilt resources + wc namespace, SOPS secrets, KEDA, observability
mise run tilt:down --destroy  # also remove the k3d cluster and kubeconfig
```

## Manifests

`k8s/base/` holds most deployment information.
A real deploy overlay shall supply image tags/digests, DB host/SSL settings, and any additional secrets.

`k8s/tilt/` holds the local-dev composition Tilt renders: shared resources (namespace, configmaps, provider secret), local SOPS secrets, the local DB, harness/KEDA, web, and the web-dev overlay. `k8s/overlays/local-dev/` holds local-dev patches, values, and secrets that `k8s/tilt/` and the SOPS generators consume.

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

You can refresh the secrets for local development with `sops <path>`; Tilt re-renders the affected manifests.

## Limitations

- Cancelling a run terminates its worker pod with SIGTERM. Cancellation is expected to be a common action, so this can cause pod churn and performance (latency) problems.

## Known Issues

## See also

- `mise-tasks/tilt/`
- [wc-fuse](https://github.com/WywySenarios/wc-fuse)
- [wc-web](https://github.com/WywySenarios/wc-web)
