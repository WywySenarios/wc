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
make k3s-run # http://127.0.0.1:4321
```

`make k3s-run` installs KEDA, builds all three images, applies the SOPS secrets, deploys the in-cluster Postgres (`db/k8s/`) and `k8s/`, runs the `db-migrate` initContainer, and serves the web UI.

Database-only work: `make db` reapplies `db/k8s/` and `make db-reset` deletes the PVC to re-bootstrap.

Teardown:

```sh
make k3s-down
rm ~/.kube/configs/wc
```

## Cluster secrets

`wc-llm` (API key) is a committed SOPS-encrypted manifest in
`k8s/secrets/wc.sops.yaml`; the `wc-db` database credentials are in
`k8s/secrets/db/wc-db.sops.yaml`. All are rendered through kustomize + ksops.
Non-secret LLM settings live in `k8s/llm-configmap.yaml`.

- Rotate: `make k8s-secrets-edit`
- Apply only: `make k8s-secrets`

## Limitations

- Cancelling a run terminates its worker pod with SIGTERM. Cancellation is expected to be a common action, so this can cause pod churn and performance (latency) problems.

## Known Issues

## See also

- `make/*.mk`
- [wc-fuse](https://github.com/WywySenarios/wc-fuse)
- [wc-web](https://github.com/WywySenarios/wc-web)
