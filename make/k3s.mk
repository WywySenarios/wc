.PHONY: k3s-up kubeconfig k3s-deploy k3s-run k3s-down web-logs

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
	docker exec $(K3S_NAME) cat /etc/rancher/k3s/k3s.yaml > $(KUBECONFIG_FILE)
	chmod 600 $(KUBECONFIG_FILE)

k3s-deploy: docker-image web-image db-image db db-migrate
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
	$(KUBECTL) apply -k k8s/

k3s-run: k3s-deploy
	$(KUBECTL) -n wc rollout status deploy/wc-web --timeout=180s
	@echo "==> wc-web: http://127.0.0.1:4321"
	$(KUBECTL) -n wc port-forward svc/wc-web 4321:4321

k3s-web-logs:
	$(KUBECTL) -n wc logs -f deploy/wc-web

k3s-down:
	-docker rm -f $(K3S_NAME)
	-docker volume rm $(K3S_DATA)
