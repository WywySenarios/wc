# CI and test entrypoints only. Local-dev runs under Tilt (see CONTRIBUTING.md).

.DEFAULT_GOAL := no-goal
.PHONY: no-goal check schema

no-goal:
	@echo 'No target given. See README.md and CONTRIBUTING.md.'
	@exit 1

# This target is separate so that a separate CI agent with uv can run this suite.
# Please also note that wc/ shall not run tests owned by child repositories.
schema:
	uv run --project test pytest test

check: schema
	cd wc-harness && ./scripts/tests/gofmt
	cd wc-harness && ./scripts/tests/lint
	cd wc-harness && ./scripts/tests/go_test
	cd wc-tools && pre-commit run --all-files
	cd wc-web && ./scripts/tests/format
	cd wc-web && ./scripts/tests/check
	cd wc-web && ./scripts/tests/unit
