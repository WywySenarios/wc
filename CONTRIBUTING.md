# Contributing to wc

## FUSE Workspace

See the `wc-fuse` repo-docs for installation.

## Development Quickstart

```sh
# Trust the repository's mise (feel free to read through the code!)
mise trust
# bring up k3s
mise run tilt:up
```

Expect wc-web to be port-forwarded to port `4321`.

To enable hot reload for wc-web, additionally pass in the `--web-dev` flag:

```sh
mise run tilt:up --web-dev
```

Expect kubeconfig to be located at:

```sh
export KUBECONFIG="$HOME/.kube/configs/wc"
# or use ./scripts/kubectl, which sets it for you
```

Teardown:

```sh
mise run tilt:down
```

### Grafana login

Username `admin`.

To fetch the password:

```sh
./scripts/kubectl -n observability get secret grafana -o jsonpath='{.data.admin-password}' | base64 -d
```

## Manual Testing

Refer to the [Makefile](Makefile).
See [make/README.md](make/README.md).
