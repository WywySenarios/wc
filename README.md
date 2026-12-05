# wc

Runs a coding agent in a container against a workspace. @TODO configureable workspace path.

## Prerequisites

- chat-completions LLM endpoint
- `docker`
- `kubectl`
- `helm`
- `.env` copied from `.env.example` (LLM, database, and `WC_WEB_EVENT_TOKEN`)
- FUSE workspaces only: the host daemon, installed from the `wc-fuse` repository

## Local quickstart

Set up the database:

```sh
make db          # local postgres:18, bootstraps wc_migrator/wc_app/wc
make db-migrate  # Liquibase changelog
```

Note: `make db` binds Postgres to the Docker bridge gateway by default, so pods can reach it.

```sh
make k3s-up
make kubeconfig
make k3s-run # http://127.0.0.1:4321
```

`make k3s-run` installs Argo Events, builds all three images, deploys `k8s/`, runs the `db-migrate` initContainer, and serves the web UI.

Teardown:

```sh
make k3s-down
make db-stop
rm ~/.kube/configs/wc
```

## Known Issues

## See also

- `make/*.mk`
- [wc-fuse](https://github.com/WywySenarios/wc-fuse)
- [wc-web](https://github.com/WywySenarios/wc-web)
