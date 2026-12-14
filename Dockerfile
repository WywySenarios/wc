FROM golang:1.27-alpine AS build

RUN apk add --no-cache git

# Sources come from named build contexts so the unrelated sibling repositories
# stay out of the build and each repository keeps its own .dockerignore:
#   docker build --build-context harness=wc-harness --build-context wctools=wc-tools -t wc-harness:dev .
WORKDIR /src/tools
COPY --from=wctools . .
RUN sh build-tools.sh /out/tools

WORKDIR /src/harness
COPY --from=harness go.mod go.sum ./
RUN go mod download
COPY --from=harness . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/wc-harness ./cmd/wc-harness

FROM alpine:3.21

RUN apk add --no-cache bash ca-certificates \
    && adduser -D -u 10001 -h /home/wc wc \
    && mkdir -p /workspace \
    && chown wc:wc /workspace

COPY --from=build /out/tools /home/wc/tools
COPY --from=build /out/wc-harness /usr/local/bin/wc-harness
RUN chown -R wc:wc /home/wc/tools

WORKDIR /workspace
USER wc
ENTRYPOINT ["/usr/local/bin/wc-harness", "-tools", "/home/wc/tools"]
