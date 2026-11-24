# Shared settings for both flows. Local image work lives in docker.mk; the
# cluster lifecycle lives in k3s.mk.

IMAGE      ?= wc-harness:dev
KUBECTL    ?= ./scripts/kubectl
K3S_NAME   ?= k3s
K3S_IMAGE  ?= rancher/k3s:v1.37.2-k3s1
K3S_DATA   ?= k3s-data
PROJECT    ?= /home/eric/src/wc/fuse-test-project
SMOKE_DIR  ?= /tmp/wc-smoke

REPO_NAME       := $(notdir $(CURDIR))
KUBECONFIG_FILE := $(HOME)/.kube/configs/$(REPO_NAME)

.DEFAULT_GOAL := no-goal
.PHONY: no-goal check

no-goal:
	@echo 'No target given. See README.md and CONTRIBUTING.md.'
	@exit 1

check:
	cd wc-harness && out=$$(gofmt -l .); test -z "$$out" || { echo "gofmt: $$out"; exit 1; }
	cd wc-harness && go vet ./... && go build ./...
	cd wc-tools && pre-commit run --all-files

include make/docker.mk
include make/k3s.mk
