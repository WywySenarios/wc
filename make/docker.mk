WEB_DEV_IMAGE ?= wc-web-dev:dev
BASE_IMAGE  ?= wc-base:dev
TOOLS_IMAGE ?= wc-tools:dev
GO_IMAGE    ?= golang:1.27.3-alpine

BASE_SOURCES := base/Dockerfile base/.dockerignore

TOOLS_SOURCES := $(shell find wc-tools -type f \
	-not -path '*/.git' -not -path '*/.git/*' -not -path '*/node_modules/*')

HARNESS_SOURCES := $(shell find wc-harness -type f \
	-not -path '*/.git' -not -path '*/.git/*' -not -path '*/node_modules/*')

WEB_SOURCES := $(shell find wc-web -type f \
	-not -path '*/.git' -not -path '*/.git/*' -not -path '*/node_modules/*' \
	-not -path '*/.astro/*' -not -path '*/.state/*' -not -path '*/dist/*' \
	-not -name '*.log')

BASE_IMAGE_STAMP     := $(STAMP_DIR)/base-image.stamp
TOOLS_IMAGE_STAMP    := $(STAMP_DIR)/tools-image.stamp
HARNESS_IMAGE_STAMP  := $(STAMP_DIR)/harness-image.stamp
HARNESS_IMPORT_STAMP := $(STAMP_DIR)/harness-import.stamp
WEB_IMAGE_STAMP      := $(STAMP_DIR)/web-image.stamp
WEB_IMPORT_STAMP     := $(STAMP_DIR)/web-import.stamp

define build-base-image
	docker build -t $(BASE_IMAGE) base
endef

define build-tools-image
	docker build -t $(TOOLS_IMAGE) wc-tools
endef

define build-harness-image
	docker build --build-context harness=wc-harness --build-context tools=docker-image://$(TOOLS_IMAGE) --build-arg BASE_IMAGE=$(BASE_IMAGE) --build-arg GO_IMAGE=$(GO_IMAGE) -t $(IMAGE) .
endef

define build-web-image
	docker build -t $(WEB_IMAGE) wc-web
endef

.PHONY: docker-image base-image tools-image web-image web-dev-image harness-image harness-import web-import

docker-image:
	$(build-base-image)
	$(build-tools-image)
	$(build-harness-image)

base-image:
	$(build-base-image)

tools-image:
	$(build-tools-image)

$(BASE_IMAGE_STAMP): $(BASE_SOURCES) make/docker.mk | $(STAMP_DIR)
	$(build-base-image)
	touch $@

$(TOOLS_IMAGE_STAMP): $(TOOLS_SOURCES) make/docker.mk | $(STAMP_DIR)
	$(build-tools-image)
	touch $@

$(HARNESS_IMAGE_STAMP): $(HARNESS_SOURCES) $(BASE_IMAGE_STAMP) $(TOOLS_IMAGE_STAMP) Dockerfile .dockerignore make/docker.mk | $(STAMP_DIR)
	$(build-harness-image)
	touch $@

harness-image: $(HARNESS_IMAGE_STAMP)

harness-import: $(HARNESS_IMPORT_STAMP)

$(HARNESS_IMPORT_STAMP): $(HARNESS_IMAGE_STAMP) make/docker.mk | $(STAMP_DIR)
	@docker inspect $(K3S_NAME) >/dev/null 2>&1 || { echo "harness-import: k3s container $(K3S_NAME) is not running; run make k3s-up" >&2; exit 1; }
	docker save $(IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	touch $@

web-image:
	$(build-web-image)

$(WEB_IMAGE_STAMP): $(WEB_SOURCES) make/docker.mk | $(STAMP_DIR)
	$(build-web-image)
	touch $@

web-import: $(WEB_IMPORT_STAMP)

$(WEB_IMPORT_STAMP): $(WEB_IMAGE_STAMP) make/docker.mk | $(STAMP_DIR)
	@docker inspect $(K3S_NAME) >/dev/null 2>&1 || { echo "web-import: k3s container $(K3S_NAME) is not running; run make k3s-up" >&2; exit 1; }
	docker save $(WEB_IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	touch $@

web-dev-image:
	docker build --target dev -t $(WEB_DEV_IMAGE) wc-web
