KEDA_NAMESPACE     ?= keda
KEDA_CHART_VERSION ?= 2.21.1

OTEL_HTTP_HOST_PORT ?= 4318
OTEL_HTTP_NODEPORT  ?= 30418

KUSTOMIZE         ?= kustomize
KUSTOMIZE_FLAGS   ?= --enable-alpha-plugins --enable-exec

.PHONY: k3s-up kubeconfig k3s-keda k8s-tools k8s-secrets k8s-secrets-edit k3s-deploy web-pf k3s-e2e k3s-down k3s-web-logs web-dev web-dev-pf web-dev-logs web-dev-down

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

k3s-keda:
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

k8s-tools:
	@command -v $(KUSTOMIZE) >/dev/null || { echo "k8s-tools: kustomize is required" >&2; exit 1; }
	@command -v ksops >/dev/null || { echo "k8s-tools: ksops is required" >&2; exit 1; }
	@command -v sops >/dev/null || { echo "k8s-tools: sops is required" >&2; exit 1; }

k8s-secrets: k8s-tools
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets | $(KUBECTL) apply -f -

k8s-secrets-edit: k8s-tools
	sops k8s/overlays/local-dev/secrets/wc.sops.yaml
	sops k8s/overlays/local-dev/secrets/db/wc-db.sops.yaml
	sops k8s/overlays/local-dev/secrets/mcp/wc-mcp.sops.yaml

k3s-deploy: schema docker-image web-image db-image k3s-keda k3s-observability
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s
	docker save $(IMAGE) $(WEB_IMAGE) $(DB_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	$(KUBECTL) apply -f k8s/base/namespace.yaml
	$(MAKE) k8s-secrets
	$(MAKE) db
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev | $(KUBECTL) apply -f -
	$(KUBECTL) -n wc rollout restart deploy/wc-harness deploy/wc-web
	$(KUBECTL) -n wc rollout status deploy/wc-harness --timeout=180s
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s

web-pf:
	$(KUBECTL) -n wc port-forward svc/wc-web 4321:4321

k3s-web-logs:
	$(KUBECTL) -n wc logs -f deploy/wc-web

# Astro dev server with host sources over a PVC
web-dev: k3s-up kubeconfig web-dev-image
	@docker exec $(K3S_NAME) test -d /src/wc-web || { \
		echo "web-dev: $(K3S_NAME) has no /src/wc-web mount; recreate it with 'docker rm -f $(K3S_NAME) && make k3s-up'" >&2; \
		exit 1; \
	}
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s
	docker save $(WEB_DEV_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/web-dev | $(KUBECTL) apply -f -
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s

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
