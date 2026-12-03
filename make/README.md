# wc Makefiles

## Prerequisites

- `docker`
- `kubectl`
- LLM API key & endpoint inside `.env`
- database values inside `.env`
- submodules initialized

## Makefiles

| path        | purpose              |
| ----------- | -------------------- |
| `db.mk`     | local database       |
| `docker.mk` | local Docker testing |
| `k3s.mk`    | local k3s testing    |

## Targets

| target         | purpose                                                        |
| -------------- | -------------------------------------------------------------- |
| `db`           | start local `postgres:18` and bootstrap roles/database         |
| `db-image`     | build `wc-db-migrate:dev`                                      |
| `db-migrate`   | apply the Liquibase changelog to the local database            |
| `db-test`      | run Go/Vitest integration suites against a disposable Postgres |
| `db-stop`      | remove the local database container                            |
| `db-reset`     | remove the local database container and data volume            |
| `docker-image` | build `wc-harness:dev`                                         |
| `docker-smoke` | run the harness against `/tmp/wc-smoke`                        |
| `web-image`    | build `wc-web:dev` from `wc-web/`                              |
| `web-smoke`    | build and run the web image detached on `127.0.0.1:4321`       |
| `k3s-up`       | start the k3s container                                        |
| `kubeconfig`   | write `~/.kube/configs/wc`                                     |
| `k3s-deploy`   | import images, create `wc-llm`/`wc-db`, apply `k8s/`           |
| `k3s-run`      | build/deploy everything and serve `wc-web` on `127.0.0.1:4321` |
| `k3s-web-logs` | follow the web Deployment logs                                 |
| `k3s-down`     | remove the k3s container and data volume                       |

## k3s database reachability

The database runs on the host. `DB_BIND` defaults to the Docker bridge gateway (`docker network inspect bridge`), and `DATABASE_HOST` is derived from it, so pods can reach the database without a manual `.env` value.
Override `DB_BIND` if your Docker network differs.

If the existing `wc-db` container was created with a different bind, `make db` recreates the container.
