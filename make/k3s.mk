OTEL_HTTP_HOST_PORT ?= 4318
OTEL_HTTP_NODEPORT  ?= 30418

KUSTOMIZE         ?= kustomize
KUSTOMIZE_FLAGS   ?= --enable-alpha-plugins --enable-exec

SHARED_MANIFESTS := $(shell find k8s/base/namespace k8s/base/agents k8s/base/projects \
	k8s/base/mcp k8s/base/reasoning-efforts k8s/base/providers \
	k8s/overlays/local-dev/shared -type f)
HARNESS_MANIFESTS := $(shell find k8s/base/harness k8s/base/keda k8s/base/formatters \
	k8s/base/skills k8s/overlays/local-dev/harness -type f)
WEB_MANIFESTS := $(shell find k8s/base/web k8s/overlays/local-dev/web -type f)
SECRETS_SOURCES := $(shell find k8s/overlays/local-dev/secrets -type f)

KEDA_DIR            := k8s/base/infrastructure/keda
KEDA_STAMP          := $(STAMP_DIR)/k3s-keda.stamp
SECRETS_SYNC_STAMP  := $(STAMP_DIR)/secrets-sync.stamp
HARNESS_SYNC_STAMP  := $(STAMP_DIR)/harness-sync.stamp
WEB_SYNC_STAMP      := $(STAMP_DIR)/web-sync.stamp

.PHONY: k3s-up kubeconfig k3s-ready k3s-keda k8s-tools k8s-secrets k8s-secrets-edit k8s-apply \
	k3s-deploy secrets-sync harness-sync harness web-sync web web-pf k3s-e2e k3s-down \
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

k3s-keda: k3s-ready $(KEDA_STAMP)

$(KEDA_STAMP): $(KEDA_DIR)/Makefile $(KEDA_DIR)/k8s/base/keda-application.yaml make/k3s.mk | $(STAMP_DIR)
	@command -v helm >/dev/null || { echo "k3s-keda: helm is required" >&2; exit 1; }
	KUBECONFIG=$(KUBECONFIG_FILE) $(MAKE) --no-print-directory -C $(KEDA_DIR) local-install
	touch $@

k8s-tools:
	@command -v $(KUSTOMIZE) >/dev/null || { echo "k8s-tools: kustomize is required" >&2; exit 1; }
	@command -v ksops >/dev/null || { echo "k8s-tools: ksops is required" >&2; exit 1; }
	@command -v sops >/dev/null || { echo "k8s-tools: sops is required" >&2; exit 1; }

# Apply-only targets: render and apply manifests, nothing else.
k8s-secrets: k8s-tools
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets | $(KUBECTL) apply -f -

k8s-apply: k8s-tools
	$(KUBECTL) apply -f k8s/base/namespace/namespace.yaml
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets | $(KUBECTL) apply -f -
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/harness | $(KUBECTL) apply -f -
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/web | $(KUBECTL) apply -f -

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

$(HARNESS_SYNC_STAMP): $(HARNESS_MANIFESTS) $(SHARED_MANIFESTS) $(SECRETS_SYNC_STAMP) make/k3s.mk $(HARNESS_IMPORT_STAMP) | $(STAMP_DIR)
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/harness | $(KUBECTL) apply -f -
	@if $(KUBECTL) -n wc get deploy/wc-harness >/dev/null 2>&1; then \
		$(KUBECTL) -n wc rollout restart deploy/wc-harness; \
	fi
	touch $@

harness: harness-sync
	$(KUBECTL) -n wc rollout status deploy/wc-harness --timeout=180s

web-sync: k3s-ready k8s-tools db-sync $(WEB_SYNC_STAMP)

$(WEB_SYNC_STAMP): $(WEB_MANIFESTS) $(SHARED_MANIFESTS) $(SECRETS_SYNC_STAMP) make/k3s.mk $(WEB_IMPORT_STAMP) $(DB_IMAGE_IMPORT_STAMP) | $(STAMP_DIR)
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/web | $(KUBECTL) apply -f -
	@if $(KUBECTL) -n wc get deploy/wc-web >/dev/null 2>&1; then \
		$(KUBECTL) -n wc rollout restart deploy/wc-web; \
	fi
	touch $@

web: web-sync
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s

# Restarts are issued by the syncs before any wait, so both rollouts progress concurrently.
k3s-deploy: harness-sync web-sync obs
	$(KUBECTL) -n wc rollout status deploy/wc-harness --timeout=180s
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s

web-pf:
	$(KUBECTL) -n wc port-forward svc/wc-web 4321:4321

k3s-web-logs:
	$(KUBECTL) -n wc logs -f deploy/wc-web

# Astro dev server with host sources over a PVC
web-dev: harness web-dev-image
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
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/web | $(KUBECTL) apply -f -
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s
	$(KUBECTL) -n wc delete pvc wc-web-src --ignore-not-found
	-$(KUBECTL) delete pv wc-web-src --ignore-not-found

k3s-e2e: k3s-up kubeconfig k3s-deploy
	./scripts/tests/e2e

k3s-down:
	-docker rm -f $(K3S_NAME)
	-docker volume rm $(K3S_DATA)
	rm -rf $(STAMP_DIR)
