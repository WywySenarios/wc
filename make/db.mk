DB_IMAGE        ?= wc-db-migrate:dev
DB_SERVER_IMAGE ?= postgres:18
DB_NAMESPACE    ?= wc
DB_SERVICE      ?= wc-db
DB_PVC          ?= wc-db-data
DB_PORT         ?= 5432

DB_SOURCES := $(shell find db wc-tools/db -type f \
	-not -path '*/.git' -not -path '*/.git/*')
DB_K8S_SOURCES := $(shell find k8s/overlays/local-dev/db -type f) \
	db/kustomization.yaml db/bootstrap.sh

DB_IMAGE_STAMP        := $(STAMP_DIR)/db-image.stamp
DB_IMAGE_IMPORT_STAMP := $(STAMP_DIR)/db-image-import.stamp
DB_SYNC_STAMP         := $(STAMP_DIR)/db-sync.stamp

define build-db-image
	docker build -f db/Dockerfile --build-context wctools=wc-tools -t $(DB_IMAGE) db
endef

.PHONY: db db-apply db-import db-image db-migrate-import db-sync db-stop db-reset

db: k8s-tools db-import
	$(KUBECTL) apply -f k8s/base/namespace/namespace.yaml
	$(KUSTOMIZE) build $(KUSTOMIZE_FLAGS) k8s/overlays/local-dev/secrets/db | $(KUBECTL) apply -f -
	$(MAKE) db-apply
	$(KUBECTL) -n $(DB_NAMESPACE) rollout status deploy/wc-db --timeout=180s
	@echo "==> db: ready at $(DB_SERVICE).$(DB_NAMESPACE).svc:$(DB_PORT)"

# Apply the database manifests only: no image builds, imports, or Kubernetes
# resource waits. Assumes the DB secret already exists (apply it via
# make k8s-secrets or make db).
db-apply: k8s-tools
	$(KUBECTL) apply -f k8s/base/namespace/namespace.yaml
	$(KUSTOMIZE) build db | $(KUBECTL) apply -f -

db-import:
	@docker inspect $(K3S_NAME) >/dev/null 2>&1 || { echo "db-import: k3s container $(K3S_NAME) is not running; run make k3s-up" >&2; exit 1; }
	@docker exec $(K3S_NAME) ctr -n k8s.io images ls -q 2>/dev/null | grep -qx 'docker.io/library/$(DB_SERVER_IMAGE)' \
		|| { docker pull $(DB_SERVER_IMAGE) && docker save $(DB_SERVER_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -; }

db-image:
	$(build-db-image)

$(DB_IMAGE_STAMP): $(DB_SOURCES) make/db.mk | $(STAMP_DIR)
	$(build-db-image)
	touch $@

db-migrate-import: $(DB_IMAGE_IMPORT_STAMP)

$(DB_IMAGE_IMPORT_STAMP): $(DB_IMAGE_STAMP) make/db.mk | $(STAMP_DIR)
	@docker inspect $(K3S_NAME) >/dev/null 2>&1 || { echo "db-migrate-import: k3s container $(K3S_NAME) is not running; run make k3s-up" >&2; exit 1; }
	docker save $(DB_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	touch $@

db-sync: k3s-ready k8s-tools secrets-sync db-import $(DB_SYNC_STAMP)

$(DB_SYNC_STAMP): $(DB_K8S_SOURCES) make/db.mk $(DB_IMAGE_IMPORT_STAMP) | $(STAMP_DIR)
	$(MAKE) db-apply
	$(KUBECTL) -n $(DB_NAMESPACE) rollout status deploy/wc-db --timeout=180s
	touch $@

db-stop:
	-$(KUBECTL) -n $(DB_NAMESPACE) scale deploy/wc-db --replicas=0
	-$(KUBECTL) -n $(DB_NAMESPACE) wait --for=delete pod -l app.kubernetes.io/name=wc-db --timeout=120s

db-reset: db-stop
	-$(KUBECTL) -n $(DB_NAMESPACE) delete pvc $(DB_PVC) --ignore-not-found --wait=true
	$(MAKE) db
