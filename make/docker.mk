.PHONY: docker-image web-image

docker-image:
	docker build --build-context harness=wc-harness --build-context wctools=wc-tools -t $(IMAGE) .

web-image:
	docker build -t $(WEB_IMAGE) wc-web
