.PHONY: docker-image docker-smoke web-image web-smoke

docker-image:
	docker build --build-context harness=wc-harness --build-context wctools=wc-tools -t $(IMAGE) .

web-image:
	docker build -t $(WEB_IMAGE) wc-web

web-smoke: web-image
	@docker rm -f wc-web-smoke >/dev/null 2>&1 || true
	docker run --rm -d --name wc-web-smoke -p 127.0.0.1:4321:4321 $(WEB_IMAGE)
	@echo "==> wc-web: http://127.0.0.1:4321"

docker-smoke: docker-image
	mkdir -p $(SMOKE_DIR)
	printf 'Use the bash tool to write "ok" into /workspace/out.txt, then reply DONE.\n' > $(SMOKE_DIR)/PROMPT.md
	docker run --rm --init --user "$$(id -u):$$(id -g)" --env-file .env -v $(SMOKE_DIR):/workspace $(IMAGE)
	@echo "--- out.txt:"
	@cat $(SMOKE_DIR)/out.txt
