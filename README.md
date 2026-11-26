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
make docker-smoke # harness/agent image
make web-smoke    # http://127.0.0.1:4321
```

## k3s quickstart (requires FUSE)

`make k3s-run` builds both images, deploys `k8s/`, and serves the web. The Run
button creates the Job; there is no separate manual run target.

```sh
make k3s-up
make kubeconfig
make k3s-run # http://127.0.0.1:4321
```

Teardown:

```sh
make k3s-down
rm ~/.kube/configs/wc
```

## See also

- `make/*.mk`
- [wc-fuse](https://github.com/WywySenarios/wc-fuse)
- [wc-web](https://github.com/WywySenarios/wc-web)
