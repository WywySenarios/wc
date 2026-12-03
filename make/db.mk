# Local Postgres. The official image only runs /docker-entrypoint-initdb.d on a
# fresh volume, so db-reset is the way to re-run bootstrap.sh.
#
# DB_BIND is where Postgres listens. It defaults to the Docker bridge gateway so k3s pods can reach it.

DOCKER_BRIDGE_GATEWAY := $(shell docker network inspect bridge --format '{{(index .IPAM.Config 0).Gateway}}' 2>/dev/null)
DB_BIND ?= $(if $(DOCKER_BRIDGE_GATEWAY),$(DOCKER_BRIDGE_GATEWAY),127.0.0.1)
DB_HOST := 127.0.0.1
K3S_DB_HOST := $(if $(filter 0.0.0.0,$(DB_BIND)),$(if $(DOCKER_BRIDGE_GATEWAY),$(DOCKER_BRIDGE_GATEWAY),127.0.0.1),$(DB_BIND))

DB_IMAGE     ?= wc-db-migrate:dev
DB_CONTAINER ?= wc-db
DB_VOLUME    ?= wc-db-data
DB_PORT      ?= 5432
DB_NAME      ?= wc

DB_PUBLISH := -p $(DB_BIND):$(DB_PORT):5432
ifeq ($(filter $(DB_BIND),127.0.0.1 0.0.0.0),)
DB_PUBLISH += -p 127.0.0.1:$(DB_PORT):5432
endif

.PHONY: db db-image db-migrate db-test db-stop db-reset

db:
	@test -f .env || { echo "db: .env not found; copy .env.example" >&2; exit 1; }
	@set -a; . ./.env; set +a; \
	: "$${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"; \
	: "$${DATABASE_MIGRATOR_USERNAME:?DATABASE_MIGRATOR_USERNAME is required}"; \
	: "$${DATABASE_MIGRATOR_PASSWORD:?DATABASE_MIGRATOR_PASSWORD is required}"; \
	: "$${DATABASE_APP_USERNAME:?DATABASE_APP_USERNAME is required}"; \
	: "$${DATABASE_APP_PASSWORD:?DATABASE_APP_PASSWORD is required}"; \
	create=1; \
	if docker inspect $(DB_CONTAINER) >/dev/null 2>&1; then \
		if docker port $(DB_CONTAINER) 5432/tcp 2>/dev/null | grep -Fq "$(DB_BIND):$(DB_PORT)"; then \
			create=0; \
			docker start $(DB_CONTAINER) >/dev/null; \
		else \
			echo "db: recreating $(DB_CONTAINER) for bind $(DB_BIND)"; \
			docker rm -f $(DB_CONTAINER) >/dev/null; \
		fi; \
	fi; \
	if [ $$create -eq 1 ]; then \
		docker run -d --name $(DB_CONTAINER) \
			-e POSTGRES_PASSWORD="$$POSTGRES_PASSWORD" \
			-e DATABASE_NAME="$(DB_NAME)" \
			-e DATABASE_MIGRATOR_USERNAME="$$DATABASE_MIGRATOR_USERNAME" \
			-e DATABASE_MIGRATOR_PASSWORD="$$DATABASE_MIGRATOR_PASSWORD" \
			-e DATABASE_APP_USERNAME="$$DATABASE_APP_USERNAME" \
			-e DATABASE_APP_PASSWORD="$$DATABASE_APP_PASSWORD" \
			-v "$(CURDIR)/db/bootstrap.sh:/docker-entrypoint-initdb.d/00-bootstrap.sh:ro" \
			-v $(DB_VOLUME):/var/lib/postgresql \
			$(DB_PUBLISH) \
			postgres:18 >/dev/null; \
	fi; \
	echo "==> db: waiting for postgres on $(DB_BIND):$(DB_PORT)"; \
	i=0; until docker exec $(DB_CONTAINER) psql -U postgres -d "$(DB_NAME)" -tAc 'SELECT 1' \
			2>/dev/null | grep -qx 1; do \
		i=$$((i+1)); \
		if [ $$i -ge 60 ]; then echo "db: postgres did not become ready" >&2; exit 1; fi; \
		sleep 1; \
	done; \
	echo "    ok: postgres ready"

db-image:
	docker build -t $(DB_IMAGE) db

db-migrate: db-image
	@test -f .env || { echo "db-migrate: .env not found; copy .env.example" >&2; exit 1; }
	@set -a; . ./.env; set +a; \
	: "$${DATABASE_MIGRATOR_USERNAME:?DATABASE_MIGRATOR_USERNAME is required}"; \
	: "$${DATABASE_MIGRATOR_PASSWORD:?DATABASE_MIGRATOR_PASSWORD is required}"; \
	docker run --rm --network host \
		-e DATABASE_HOST="$(DB_HOST)" \
		-e DATABASE_PORT="$(DB_PORT)" \
		-e DATABASE_NAME="$(DB_NAME)" \
		-e DATABASE_MIGRATOR_USERNAME="$$DATABASE_MIGRATOR_USERNAME" \
		-e DATABASE_MIGRATOR_PASSWORD="$$DATABASE_MIGRATOR_PASSWORD" \
		$(DB_IMAGE) migrate

db-test: db-image
	@test -f .env || { echo "db-test: .env not found; copy .env.example" >&2; exit 1; }
	@set -a; . ./.env; set +a; \
	: "$${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"; \
	: "$${DATABASE_MIGRATOR_USERNAME:?DATABASE_MIGRATOR_USERNAME is required}"; \
	: "$${DATABASE_MIGRATOR_PASSWORD:?DATABASE_MIGRATOR_PASSWORD is required}"; \
	: "$${DATABASE_APP_USERNAME:?DATABASE_APP_USERNAME is required}"; \
	: "$${DATABASE_APP_PASSWORD:?DATABASE_APP_PASSWORD is required}"; \
	name="wc-test-$$$$"; \
	port="$$(shuf -i 20000-50000 -n 1)"; \
	cleanup() { docker rm -f "$$name" >/dev/null 2>&1 || true; }; \
	trap cleanup EXIT INT TERM; \
	docker run -d --name "$$name" \
		-e POSTGRES_PASSWORD="$$POSTGRES_PASSWORD" \
		-e DATABASE_NAME="$(DB_NAME)" \
		-e DATABASE_MIGRATOR_USERNAME="$$DATABASE_MIGRATOR_USERNAME" \
		-e DATABASE_MIGRATOR_PASSWORD="$$DATABASE_MIGRATOR_PASSWORD" \
		-e DATABASE_APP_USERNAME="$$DATABASE_APP_USERNAME" \
		-e DATABASE_APP_PASSWORD="$$DATABASE_APP_PASSWORD" \
		-v "$(CURDIR)/db/bootstrap.sh:/docker-entrypoint-initdb.d/00-bootstrap.sh:ro" \
		-p 127.0.0.1:$$port:5432 \
		postgres:18 >/dev/null; \
	i=0; until docker exec "$$name" psql -U postgres -d "$(DB_NAME)" -tAc 'SELECT 1' \
			2>/dev/null | grep -qx 1; do \
		i=$$((i+1)); \
		if [ $$i -ge 60 ]; then echo "db-test: postgres did not become ready" >&2; exit 1; fi; \
		sleep 1; \
	done; \
	docker run --rm --network host \
		-e DATABASE_HOST=127.0.0.1 \
		-e DATABASE_PORT=$$port \
		-e DATABASE_NAME="$(DB_NAME)" \
		-e DATABASE_MIGRATOR_USERNAME="$$DATABASE_MIGRATOR_USERNAME" \
		-e DATABASE_MIGRATOR_PASSWORD="$$DATABASE_MIGRATOR_PASSWORD" \
		$(DB_IMAGE) migrate; \
	export DATABASE_HOST=127.0.0.1; \
	export DATABASE_PORT=$$port; \
	export DATABASE_NAME="$(DB_NAME)"; \
	export DATABASE_APP_USERNAME="$$DATABASE_APP_USERNAME"; \
	export DATABASE_APP_PASSWORD="$$DATABASE_APP_PASSWORD"; \
	( cd wc-harness && ./scripts/tests/go_test ) && \
	( cd wc-web && ./scripts/tests/unit )

db-stop:
	-docker rm -f $(DB_CONTAINER)

db-reset: db-stop
	-docker volume rm -f $(DB_VOLUME)
