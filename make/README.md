# wc Makefile

Local development runs under Tilt (see [CONTRIBUTING.md](../CONTRIBUTING.md)). The Makefile keeps the CI and test entrypoints only.

## Prerequisites

- `uv`
- submodules initialized
- child repositories' own test scripts available

## Targets

| target   | purpose                                                                    |
| -------- | -------------------------------------------------------------------------- |
| `schema` | validate test schemas with `uv run --project test pytest test`             |
| `check`  | `schema` plus the child repositories' format, lint, unit, and test scripts |

`wc/` invokes child-repository scripts from `check`; it does not own their tests.
