WEB_DEV_IMAGE ?= wc-web-dev:dev

.PHONY: docker-image web-image web-dev-image

docker-image:
	docker build --build-context harness=wc-harness --build-context wctools=wc-tools -t $(IMAGE) .

web-image:
	docker build -t $(WEB_IMAGE) wc-web

web-dev-image:
	docker build --target dev -t $(WEB_DEV_IMAGE) wc-web
