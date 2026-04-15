# Changelog

All notable changes to the docker-node-base template are documented here.

## [Unreleased]

### Changed

- LOW-priority polish deferred via CatylAI/CatylAI#170: configurable `IMAGE_SOURCE_URL`, distroless-vs-slim README warning, dev-vs-prod image-variants section, image-size threshold 500MB → 250MB + compressed-size log, `container-structure-test.yaml` (Test 5, soft-skip), SBOM attestation docs + `scripts/generate-sbom.sh` helper.

## [0.1.0] - 2026-04-02

### Added

- Three-stage Dockerfile template (deps, build, runtime) for maximum cache efficiency
- Chainguard Node distroless runtime base (`cgr.dev/chainguard/node:latest`)
- `pnpm deploy --filter` integration for standalone service extraction from monorepo
- BuildKit secret mount for CodeArtifact registry authentication
- OCI image labels (source, revision, version, vendor, title, created)
- OTel environment variables for observability integration
- `NODE_RUNTIME_IMAGE` ARG for local dev fallback to `node:24-slim`
- `HEALTHCHECK` instruction for `/health` endpoint
- `.dockerignore` template at meta-repo root handling submodule `.git` files
- Integration test suite (`test-build.sh`) with 4 validations
- Docker Compose test configuration
