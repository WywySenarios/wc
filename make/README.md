# wc Makefiles

## Prerequisites

- `docker`
- `kubectl`
- LLM API key & endpoint inside `.env`
- submodules initialized

## Makefiles

| path        | purpose              |
| ----------- | -------------------- |
| `docker.mk` | local Docker testing |
| `k3s.mk`    | local k3s testing    |

## Targets

| target         | purpose                                                  |
| -------------- | -------------------------------------------------------- |
| `docker-image` | build `wc-harness:dev`                                   |
| `docker-smoke` | run the harness against `/tmp/wc-smoke`                  |
| `web-image`    | build `wc-web:dev` from `wc-web/`                        |
| `web-smoke`    | build and run the web image detached on `127.0.0.1:4321` |
| `k3s-up`       | start the k3s container                                  |
| `kubeconfig`   | write `~/.kube/configs/wc`                               |
| `k3s-deploy`   | import both images, create `wc-llm`, apply `k8s/`        |
| `k3s-run`      | build/deploy both and serve `wc-web` on `127.0.0.1:4321` |
| `k3s-web-logs` | follow the web Deployment logs                           |
| `k3s-down`     | remove the k3s container and data volume                 |
