# syntax=docker/dockerfile:1

# Go toolchain for gofmt and agent Go work.
FROM golang:1.27.3-trixie AS go

# Node.js 22 pinned; also the runtime base.
FROM node:22.23.4-trixie-slim

COPY --from=go /usr/local/go /usr/local/go

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        bash \
        build-essential \
        ca-certificates \
        clang-format \
        curl \
        git \
        python3 \
        python3-pip \
        python3-venv \
        ripgrep \
        rustfmt \
        cargo \
        shfmt \
        vim \
        xz-utils \
    && npm install --global prettier@3.9.10 \
    && rm -rf /var/lib/apt/lists/* /root/.npm

ADD --checksum=sha256:7e157ff9a2e13676118c587e6db0ec02d040e415b21014346d230e64789c0e78 \
    https://github.com/astral-sh/ruff/releases/download/0.15.21/ruff-x86_64-unknown-linux-musl.tar.gz \
    /tmp/ruff.tar.gz
RUN tar -xzf /tmp/ruff.tar.gz -C /tmp \
    && install -m 0755 /tmp/ruff-x86_64-unknown-linux-musl/ruff /usr/local/bin/ruff \
    && rm -rf /tmp/ruff.tar.gz /tmp/ruff-x86_64-unknown-linux-musl

ADD --checksum=sha256:3909b12870df0b6a44e3f40376cd59aca373791c0abedd02dcbda7b136e4573c \
    https://github.com/posit-dev/air/releases/download/0.13.0/air-x86_64-unknown-linux-gnu.tar.gz \
    /tmp/air.tar.gz
RUN tar -xzf /tmp/air.tar.gz -C /tmp \
    && install -m 0755 /tmp/air-x86_64-unknown-linux-gnu/air /usr/local/bin/air \
    && rm -rf /tmp/air.tar.gz /tmp/air-x86_64-unknown-linux-gnu

RUN groupadd --gid 10001 wc \
    && useradd --uid 10001 --gid 10001 --create-home --home-dir /home/wc --shell /bin/bash wc

ENV HOME=/home/wc
ENV GOROOT=/usr/local/go
ENV PATH=/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

USER wc

ENTRYPOINT []
CMD []
