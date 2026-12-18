# Contributing to wc

## FUSE Workspace

See the `wc-fuse` repo-docs for installation.

## Development Quickstart

This differs from prod by running the local-dev overlay (`k8s/overlays/local-dev/`) and allowing hot-reload through watching this checkout's wc-web submodule (`k8s/overlays/local-dev/web-dev/`).

```sh
make k3s-up
make kubeconfig
make web-dev
make web-dev-pf
```

To teardown:

```sh
make k3s-down
```

`make k3s-deploy` and the `*-sync` targets are incremental through `.make/` stamps.
Apply-only targets (`make k8s-apply`, `make db-apply`, `make web-dev-apply`) touch manifests without building images or installing charts.
Delete `.make/` or a specific stamp to force a step to rerun.

### Grafana login

Username `admin`.

To fetch the password:

```sh
./scripts/kubectl -n observability get secret grafana -o jsonpath='{.data.admin-password}' | base64 -d
```

## Manual Testing

Refer to [the makefile README.](make/README.md)
