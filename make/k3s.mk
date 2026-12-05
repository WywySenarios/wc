ARGO_EVENTS_RELEASE       ?= argo-events
ARGO_EVENTS_NAMESPACE     ?= argo-events
ARGO_EVENTS_CHART_VERSION ?= 2.4.28
ARGO_EVENTS_IMAGE_TAG     ?= v1.9.11

.PHONY: k3s-up kubeconfig k3s-argo-events k3s-deploy k3s-run k3s-e2e k3s-down web-logs

k3s-up:
	@if docker inspect $(K3S_NAME) >/dev/null 2>&1; then \
		docker start $(K3S_NAME); \
	else \
		docker run -d --name $(K3S_NAME) --privileged --cgroupns=host \
			-v /sys/fs/cgroup:/sys/fs/cgroup:rw \
			-v $(K3S_DATA):/var/lib/rancher/k3s \
			--mount type=bind,src=/dev/wc,dst=/dev/wc,bind-propagation=rshared \
			-p 127.0.0.1:6443:6443 \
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

k3s-argo-events:
	@command -v helm >/dev/null || { echo "k3s-argo-events: helm is required" >&2; exit 1; }
	@test -f .env || { echo "k3s-argo-events: .env not found; copy .env.example" >&2; exit 1; }
	@i=0; until $(KUBECTL) get --raw=/readyz >/dev/null 2>&1; do \
		i=$$((i+1)); \
		[ $$i -ge 120 ] && { echo "k3s-argo-events: API server did not become ready" >&2; exit 1; }; \
		sleep 1; \
	done
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s
	helm repo add argo https://argoproj.github.io/argo-helm --force-update
	helm repo update argo
	helm upgrade --install $(ARGO_EVENTS_RELEASE) argo/argo-events \
		--kubeconfig $(KUBECONFIG_FILE) \
		--namespace $(ARGO_EVENTS_NAMESPACE) --create-namespace \
		--version $(ARGO_EVENTS_CHART_VERSION) \
		--set global.image.tag=$(ARGO_EVENTS_IMAGE_TAG) \
		--wait --timeout 5m
	@set -a; . ./.env; set +a; \
	: "$${WC_WEB_EVENT_TOKEN:?WC_WEB_EVENT_TOKEN is required}"; \
	$(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) create secret generic wc-webhook-token \
		--from-literal=token="$$WC_WEB_EVENT_TOKEN" \
		--dry-run=client -o yaml | $(KUBECTL) apply -f -

k3s-deploy: docker-image web-image db-image db db-migrate k3s-argo-events
	@test -f .env || { echo "k3s-deploy: .env not found; copy .env.example" >&2; exit 1; }
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s
	docker save $(IMAGE) $(WEB_IMAGE) $(DB_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	$(KUBECTL) apply -f k8s/namespace.yaml
	@set -a; . ./.env; set +a; \
	: "$${WC_LLM_BASE_URL:?WC_LLM_BASE_URL is required}"; \
	: "$${WC_LLM_MODEL:?WC_LLM_MODEL is required}"; \
	: "$${WC_LLM_API_KEY:?WC_LLM_API_KEY is required}"; \
	$(KUBECTL) -n wc create secret generic wc-llm \
		--from-literal=WC_LLM_BASE_URL="$$WC_LLM_BASE_URL" \
		--from-literal=WC_LLM_MODEL="$$WC_LLM_MODEL" \
		--from-literal=WC_LLM_API_KEY="$$WC_LLM_API_KEY" \
		--from-literal=WC_LLM_REASONING_EFFORT="$$WC_LLM_REASONING_EFFORT" \
		--dry-run=client -o yaml | $(KUBECTL) apply -f -
	@set -a; . ./.env; set +a; \
	: "$${DATABASE_MIGRATOR_USERNAME:?DATABASE_MIGRATOR_USERNAME is required}"; \
	: "$${DATABASE_MIGRATOR_PASSWORD:?DATABASE_MIGRATOR_PASSWORD is required}"; \
	: "$${DATABASE_APP_USERNAME:?DATABASE_APP_USERNAME is required}"; \
	: "$${DATABASE_APP_PASSWORD:?DATABASE_APP_PASSWORD is required}"; \
	if [ "$(K3S_DB_HOST)" = "127.0.0.1" ] || [ "$(K3S_DB_HOST)" = "localhost" ]; then \
		echo "k3s-deploy: warning: DB_BIND=$(DB_BIND) is not reachable from pods;" >&2; \
		echo "            override DB_BIND with the Docker bridge gateway" >&2; \
	fi; \
	$(KUBECTL) -n wc create secret generic wc-db \
		--from-literal=DATABASE_HOST="$(K3S_DB_HOST)" \
		--from-literal=DATABASE_PORT="$(DB_PORT)" \
		--from-literal=DATABASE_NAME="$(DB_NAME)" \
		--from-literal=DATABASE_MIGRATOR_USERNAME="$$DATABASE_MIGRATOR_USERNAME" \
		--from-literal=DATABASE_MIGRATOR_PASSWORD="$$DATABASE_MIGRATOR_PASSWORD" \
		--from-literal=DATABASE_APP_USERNAME="$$DATABASE_APP_USERNAME" \
		--from-literal=DATABASE_APP_PASSWORD="$$DATABASE_APP_PASSWORD" \
		--dry-run=client -o yaml | $(KUBECTL) apply -f -
	@set -a; . ./.env; set +a; \
	: "$${WC_WEB_EVENT_TOKEN:?WC_WEB_EVENT_TOKEN is required}"; \
	$(KUBECTL) -n wc create secret generic wc-webhook-token \
		--from-literal=token="$$WC_WEB_EVENT_TOKEN" \
		--dry-run=client -o yaml | $(KUBECTL) apply -f -
	$(KUBECTL) apply -k k8s/
	@for pod in $$($(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) get pods -o name | grep eventsource || true); do \
		$(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) delete "$$pod" --wait=false >/dev/null; \
	done
	$(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) wait --for=condition=Deployed eventbus/default --timeout=180s
	$(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) wait --for=condition=Configured eventbus/default --timeout=180s
	@for deploy in $$($(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) get deploy -o name | grep 'wc-run' || true); do \
		$(KUBECTL) -n $(ARGO_EVENTS_NAMESPACE) rollout status "$$deploy" --timeout=180s; \
	done

k3s-run: k3s-deploy
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s
	@echo "==> wc-web: http://127.0.0.1:4321"
	$(KUBECTL) -n wc port-forward svc/wc-web 4321:4321

k3s-web-logs:
	$(KUBECTL) -n wc logs -f deploy/wc-web

k3s-e2e: k3s-up kubeconfig k3s-argo-events
	./scripts/tests/e2e

k3s-down:
	-docker rm -f $(K3S_NAME)
	-docker volume rm $(K3S_DATA)
