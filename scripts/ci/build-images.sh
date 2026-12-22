#!/usr/bin/env bash
# Intended for CI.
set -euo pipefail

cd "$(dirname -- "${BASH_SOURCE[0]}")/../.."

docker build -t wc-base:dev base
docker build -t wc-tools:dev wc-tools
docker build -t registry.internal:5000/wc-harness:dev .
docker build -t registry.internal:5000/wc-web:dev wc-web
docker build -f db/Dockerfile -t registry.internal:5000/wc-db-migrate:dev .
