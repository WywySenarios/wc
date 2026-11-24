# Contributing to wc

## Layout

- `wc-harness/` and `wc-tools/` are submodules pinned to commits. Clone with `--recurse-submodules`. After changing either repository, commit and push it, then commit the new pin here.
- This repository owns the Dockerfile, the k8s manifests, and the end-to-end docs.
- `.env` lives here, is gitignored, and never gets committed or baked into an image.

## FUSE Workspace

See the `wc-fuse` repo-docs for installation.

## Manual Testing

Refer to [the makefile README.](make/README.md)
