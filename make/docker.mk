.PHONY: docker-image docker-smoke

docker-image:
	docker build --build-context harness=wc-harness --build-context wctools=wc-tools -t $(IMAGE) .

docker-smoke: docker-image
	mkdir -p $(SMOKE_DIR)
	printf 'Use the bash tool to write "ok" into /workspace/out.txt, then reply DONE.\n' > $(SMOKE_DIR)/PROMPT.md
	docker run --rm --init --user "$$(id -u):$$(id -g)" --env-file .env -v $(SMOKE_DIR):/workspace $(IMAGE)
	@echo "--- out.txt:"
	@cat $(SMOKE_DIR)/out.txt
