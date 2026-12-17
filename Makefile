# Shared settings for both flows. Database work lives in db.mk; local image
# work lives in docker.mk; the cluster lifecycle lives in k3s.mk.

IMAGE      ?= wc-harness:dev
WEB_IMAGE  ?= wc-web:dev
KUBECTL    ?= ./scripts/kubectl
K3S_NAME   ?= k3s
K3S_IMAGE  ?= rancher/k3s:v1.37.2-k3s1
K3S_DATA   ?= k3s-data

REPO_NAME       := $(notdir $(CURDIR))
KUBECONFIG_FILE := $(HOME)/.kube/configs/$(REPO_NAME)

.DEFAULT_GOAL := no-goal
.PHONY: no-goal check schema

no-goal:
	@echo 'No target given. See README.md and CONTRIBUTING.md.'
	@exit 1

# This target is separate so that a separate CI agent with uv can run this suite.
# Please also note that wc/ shall not run tests owned by child repositories.
schema:
	uv run --project test python test/agent_schema
	uv run --project test python test/project_schema
	uv run --project test python test/mcp_schema
	uv run --project test python test/formatter_schema

check: schema
	cd wc-harness && ./scripts/tests/gofmt
	cd wc-harness && ./scripts/tests/lint
	cd wc-harness && ./scripts/tests/go_test
	cd wc-tools && pre-commit run --all-files
	cd wc-web && ./scripts/tests/format
	cd wc-web && ./scripts/tests/check
	cd wc-web && ./scripts/tests/unit

include make/db.mk
include make/docker.mk
include make/observability.mk
include make/k3s.mk
