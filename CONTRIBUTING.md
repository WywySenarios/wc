# Contributing to wc

## FUSE Workspace

See the `wc-fuse` repo-docs for installation.

## Development Quickstart

This differs from prod by allowing hot-reload through watching this checkout's wc-web submodule.

```sh
make k3s-up
make kubeconfig
make web-dev
```

To teardown:

```sh
make k3s-down
```

## Manual Testing

Refer to [the makefile README.](make/README.md)
