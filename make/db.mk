DB_IMAGE        ?= wc-db-migrate:dev
DB_SERVER_IMAGE ?= postgres:18
DB_NAMESPACE    ?= wc
DB_SERVICE      ?= wc-db
DB_PVC          ?= wc-db-data
DB_PORT         ?= 5432

.PHONY: db db-import db-image db-stop db-reset

db: k8s-tools db-import
	$(KUBECTL) apply -f k8s/base/namespace.yaml
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets/db | $(KUBECTL) apply -f -
	$(KUSTOMIZE) build db | $(KUBECTL) apply -f -
	$(KUBECTL) -n $(DB_NAMESPACE) rollout status deploy/wc-db --timeout=180s
	@echo "==> db: ready at $(DB_SERVICE).$(DB_NAMESPACE).svc:$(DB_PORT)"

db-import:
	@docker inspect $(K3S_NAME) >/dev/null 2>&1 || { echo "db-import: k3s container $(K3S_NAME) is not running; run make k3s-up" >&2; exit 1; }
	@docker exec $(K3S_NAME) ctr -n k8s.io images ls -q 2>/dev/null | grep -qx 'docker.io/library/$(DB_SERVER_IMAGE)' \
		|| { docker pull $(DB_SERVER_IMAGE) && docker save $(DB_SERVER_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -; }

db-image:
	docker build -f db/Dockerfile --build-context wctools=wc-tools -t $(DB_IMAGE) db

db-stop:
	-$(KUBECTL) -n $(DB_NAMESPACE) scale deploy/wc-db --replicas=0
	-$(KUBECTL) -n $(DB_NAMESPACE) wait --for=delete pod -l app.kubernetes.io/name=wc-db --timeout=120s

db-reset: db-stop
	-$(KUBECTL) -n $(DB_NAMESPACE) delete pvc $(DB_PVC) --ignore-not-found --wait=true
	$(MAKE) db
