KEDA_NAMESPACE     ?= keda
KEDA_CHART_VERSION ?= 2.21.1

OTEL_HTTP_HOST_PORT ?= 4318
OTEL_HTTP_NODEPORT  ?= 30418

KUSTOMIZE         ?= kustomize
KUSTOMIZE_FLAGS   ?= --enable-alpha-plugins --enable-exec

HARNESS_MANIFESTS := $(shell find k8s/base k8s/overlays/local-dev -type f \
	-not -path 'k8s/base/web/*' \
	-not -path 'k8s/overlays/local-dev/db/*' \
	-not -path 'k8s/overlays/local-dev/secrets/*' \
	-not -path 'k8s/overlays/local-dev/observability/*' \
	-not -path 'k8s/overlays/local-dev/web-dev/*' \
	-not -path 'k8s/overlays/local-dev/web-auth-patch.yaml')
WEB_MANIFESTS := $(shell find k8s/base/web -type f) \
	k8s/base/kustomization.yaml k8s/overlays/local-dev/kustomization.yaml \
	k8s/overlays/local-dev/web-auth-patch.yaml
SECRETS_SOURCES := $(shell find k8s/overlays/local-dev/secrets -type f)

KEDA_STAMP          := $(STAMP_DIR)/k3s-keda.stamp
SECRETS_SYNC_STAMP  := $(STAMP_DIR)/secrets-sync.stamp
HARNESS_SYNC_STAMP  := $(STAMP_DIR)/harness-sync.stamp
WEB_SYNC_STAMP      := $(STAMP_DIR)/web-sync.stamp

.PHONY: k3s-up kubeconfig k3s-ready k3s-keda k8s-tools k8s-secrets k8s-secrets-edit k8s-apply \
	k3s-deploy secrets-sync harness-sync web-sync web-pf k3s-e2e k3s-down \
	k3s-web-logs web-dev web-dev-apply web-dev-pf web-dev-logs web-dev-down

k3s-up:
	@if docker inspect $(K3S_NAME) >/dev/null 2>&1; then \
		docker start $(K3S_NAME); \
	else \
		docker run -d --name $(K3S_NAME) --privileged --cgroupns=host \
			-v /sys/fs/cgroup:/sys/fs/cgroup:rw \
			-v $(K3S_DATA):/var/lib/rancher/k3s \
			--mount type=bind,src=/dev/wc,dst=/dev/wc,bind-propagation=rshared \
			--mount type=bind,src=$(CURDIR)/wc-web,dst=/src/wc-web \
			-p 127.0.0.1:6443:6443 \
			-p 127.0.0.1:$(OTEL_HTTP_HOST_PORT):$(OTEL_HTTP_NODEPORT) \
			$(K3S_IMAGE) server --disable=traefik --disable=servicelb --node-name wc-k3s; \
	fi

kubeconfig:
	install -d -m 700 $(dir $(KUBECONFIG_FILE))
	@i=0; until docker exec $(K3S_NAME) test -f /etc/rancher/k3s/k3s.yaml; do \
		i=$$((i+1)); \
		[ $$i -ge 60 ] && { echo "kubeconfig: k3s did not write its kubeconfig" >&2; exit 1; }; \
		sleep 1; \
	done
	docker exec $(K3S_NAME) cat /etc/rancher/k3s/k3s.yaml > $(KUBECONFIG_FILE)
	chmod 600 $(KUBECONFIG_FILE)

k3s-ready: k3s-up kubeconfig
	@i=0; until $(KUBECTL) get --raw=/readyz >/dev/null 2>&1; do \
		i=$$((i+1)); \
		[ $$i -ge 120 ] && { echo "k3s-ready: API server did not become ready" >&2; exit 1; }; \
		sleep 1; \
	done
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s

k3s-keda: $(KEDA_STAMP)

$(KEDA_STAMP): make/k3s.mk | $(STAMP_DIR)
	@command -v helm >/dev/null || { echo "k3s-keda: helm is required" >&2; exit 1; }
	@i=0; until $(KUBECTL) get --raw=/readyz >/dev/null 2>&1; do \
		i=$$((i+1)); \
		[ $$i -ge 120 ] && { echo "k3s-keda: API server did not become ready" >&2; exit 1; }; \
		sleep 1; \
	done
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s
	helm repo add kedacore https://kedacore.github.io/charts --force-update
	helm repo update kedacore
	helm upgrade --install keda kedacore/keda \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(KEDA_NAMESPACE) --create-namespace \
		--version $(KEDA_CHART_VERSION) \
		--wait --timeout 5m
	touch $@

k8s-tools:
	@command -v $(KUSTOMIZE) >/dev/null || { echo "k8s-tools: kustomize is required" >&2; exit 1; }
	@command -v ksops >/dev/null || { echo "k8s-tools: ksops is required" >&2; exit 1; }
	@command -v sops >/dev/null || { echo "k8s-tools: sops is required" >&2; exit 1; }

# Apply-only targets: render and apply manifests, nothing else.
k8s-secrets: k8s-tools
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets | $(KUBECTL) apply -f -

k8s-apply: k8s-tools
	$(KUBECTL) apply -f k8s/base/namespace.yaml
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets | $(KUBECTL) apply -f -
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev | $(KUBECTL) apply -f -

k8s-secrets-edit: k8s-tools
	sops k8s/base/providers/providers.sops.yaml
	sops k8s/overlays/local-dev/secrets/db/wc-db.sops.yaml
	sops k8s/overlays/local-dev/secrets/mcp/wc-mcp.sops.yaml
	sops k8s/overlays/local-dev/secrets/auth/wc-auth.sops.yaml

secrets-sync: k3s-ready k8s-tools $(SECRETS_SYNC_STAMP)

$(SECRETS_SYNC_STAMP): $(SECRETS_SOURCES) make/k3s.mk | $(STAMP_DIR)
	$(MAKE) k8s-secrets
	touch $@

harness-sync: k3s-ready k3s-keda k8s-tools db-sync $(HARNESS_SYNC_STAMP)

$(HARNESS_SYNC_STAMP): $(HARNESS_MANIFESTS) $(SECRETS_SYNC_STAMP) make/k3s.mk $(HARNESS_IMPORT_STAMP) | $(STAMP_DIR)
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev | $(KUBECTL) apply -f -
	@if $(KUBECTL) -n wc get deploy/wc-harness >/dev/null 2>&1; then \
		$(KUBECTL) -n wc rollout restart deploy/wc-harness; \
		$(KUBECTL) -n wc rollout status deploy/wc-harness --timeout=180s; \
	fi
	touch $@

web-sync: k3s-ready k8s-tools harness-sync $(WEB_SYNC_STAMP)

$(WEB_SYNC_STAMP): $(WEB_MANIFESTS) $(SECRETS_SYNC_STAMP) make/k3s.mk $(WEB_IMPORT_STAMP) $(DB_IMAGE_IMPORT_STAMP) | $(STAMP_DIR)
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev | $(KUBECTL) apply -f -
	@if $(KUBECTL) -n wc get deploy/wc-web >/dev/null 2>&1; then \
		$(KUBECTL) -n wc rollout restart deploy/wc-web; \
		$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s; \
	fi
	touch $@

k3s-deploy: k3s-ready k3s-keda k3s-observability k8s-tools web-sync

web-pf:
	$(KUBECTL) -n wc port-forward svc/wc-web 4321:4321

k3s-web-logs:
	$(KUBECTL) -n wc logs -f deploy/wc-web

# Astro dev server with host sources over a PVC
web-dev: k3s-ready k3s-keda k8s-tools k8s-apply db-sync web-dev-image
	@docker exec $(K3S_NAME) test -d /src/wc-web || { \
		echo "web-dev: $(K3S_NAME) has no /src/wc-web mount; recreate it with 'docker rm -f $(K3S_NAME) && make k3s-up'" >&2; \
		exit 1; \
	}
	docker save $(WEB_DEV_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	$(MAKE) web-dev-apply
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s

web-dev-apply: k8s-tools
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/web-dev | $(KUBECTL) apply -f -

web-dev-pf:
	$(KUBECTL) -n wc port-forward svc/wc-web 4321:4321

web-dev-logs:
	$(KUBECTL) -n wc logs -f deploy/wc-web

web-dev-down:
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev | $(KUBECTL) apply -f -
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s
	$(KUBECTL) -n wc delete pvc wc-web-src --ignore-not-found
	-$(KUBECTL) delete pv wc-web-src --ignore-not-found

k3s-e2e: k3s-up kubeconfig k3s-deploy
	./scripts/tests/e2e

k3s-down:
	-docker rm -f $(K3S_NAME)
	-docker volume rm $(K3S_DATA)
	rm -rf $(STAMP_DIR)
