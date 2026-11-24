# wc

Runs a coding agent in a container against a workspace. @TODO configureable workspace path.

## Prerequisites

- chat-completions LLM endpoint
- `docker`
- `kubectl`
- `.env` copied from `.env.example`
- FUSE workspaces only: the host daemon, installed from the `wc-fuse` repository

## Local quickstart

```sh
make check # @TODO less misleading name
make docker-image
make docker-smoke
```

## k3s quickstart (requires FUSE)

```sh
make k3s-up
make kubeconfig
make k3s-deploy
make k3s-run
```

Teardown:

```sh
make k3s-down
rm ~/.kube/configs/wc
```

## See also

- `make/*.mk`
- [wc-fuse](https://github.com/WywySenarios/wc-fuse)
