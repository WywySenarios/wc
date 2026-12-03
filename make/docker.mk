.PHONY: docker-image docker-smoke web-image web-smoke

docker-image:
	docker build --build-context harness=wc-harness --build-context wctools=wc-tools -t $(IMAGE) .

web-image:
	docker build -t $(WEB_IMAGE) wc-web

web-smoke: web-image db db-migrate
	@test -f .env || { echo "web-smoke: .env not found; copy .env.example" >&2; exit 1; }
	@set -a; . ./.env; set +a; \
	docker rm -f wc-web-smoke >/dev/null 2>&1 || true; \
	docker run --rm -d --name wc-web-smoke \
		--network host \
		-e HOST=127.0.0.1 \
		-e PORT=4321 \
		-e DATABASE_HOST="$(DB_HOST)" \
		-e DATABASE_PORT="$(DB_PORT)" \
		-e DATABASE_NAME="$(DB_NAME)" \
		-e DATABASE_APP_USERNAME="$$DATABASE_APP_USERNAME" \
		-e DATABASE_APP_PASSWORD="$$DATABASE_APP_PASSWORD" \
		$(WEB_IMAGE)
	@echo "==> wc-web: http://127.0.0.1:4321"

docker-smoke: docker-image db db-migrate
	@test -f .env || { echo "docker-smoke: .env not found; copy .env.example" >&2; exit 1; }
	mkdir -p $(SMOKE_DIR)
	printf 'Use the bash tool to write "ok" into /workspace/out.txt, then reply DONE.\n' > $(SMOKE_DIR)/PROMPT.md
	@set -a; . ./.env; set +a; \
	docker run --rm --init --network host --user "$$(id -u):$$(id -g)" \
		-e WC_LLM_BASE_URL="$$WC_LLM_BASE_URL" \
		-e WC_LLM_MODEL="$$WC_LLM_MODEL" \
		-e WC_LLM_API_KEY="$$WC_LLM_API_KEY" \
		-e WC_LLM_REASONING_EFFORT="$$WC_LLM_REASONING_EFFORT" \
		-e DATABASE_HOST="$(DB_HOST)" \
		-e DATABASE_PORT="$(DB_PORT)" \
		-e DATABASE_NAME="$(DB_NAME)" \
		-e DATABASE_APP_USERNAME="$$DATABASE_APP_USERNAME" \
		-e DATABASE_APP_PASSWORD="$$DATABASE_APP_PASSWORD" \
		-v $(SMOKE_DIR):/workspace $(IMAGE)
	@echo "--- out.txt:"
	@cat $(SMOKE_DIR)/out.txt
