# syntax=docker/dockerfile:1

ARG BASE_IMAGE=wc-base:dev
ARG GO_IMAGE=golang:1.27.3-alpine

FROM ${GO_IMAGE} AS harness-build

WORKDIR /src/harness
COPY --from=harness go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY --from=harness . .
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/wc-harness ./cmd/wc-harness

FROM ${BASE_IMAGE} AS runtime

USER root
RUN mkdir -p /workspace && chown wc:wc /workspace

COPY --chown=wc:wc --from=tools /tools /home/wc/tools
COPY --from=harness-build /out/wc-harness /usr/local/bin/wc-harness

WORKDIR /workspace
USER wc
ENTRYPOINT ["/usr/local/bin/wc-harness", "-tools", "/home/wc/tools"]
