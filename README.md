# Docker Node Base Template

Reusable multi-stage Dockerfile template for all CatylAI Node.js services and agents. Produces minimal, zero-CVE container images using [Chainguard Node](https://images.chainguard.dev/directory/image/node/overview) as the runtime base.

## Prerequisites

- Docker with BuildKit enabled (Docker 23.0+ has it by default)
- pnpm 10+ and Node.js 24+ (for local development)
- Chainguard registry access for `cgr.dev/chainguard/node:latest` (or override with `NODE_RUNTIME_IMAGE`)

## Build Arguments

| Arg | Purpose | Default | Required |
|-----|---------|---------|----------|
| `SERVICE_NAME` | pnpm workspace package to deploy (e.g., `@catylai/auth-service`) | — | **Yes** |
| `NODE_VERSION` | Node.js version for the build stage | `24` | No |
| `NODE_RUNTIME_IMAGE` | Runtime base image | `cgr.dev/chainguard/node:latest` | No |
| `APP_DIR` | Working directory inside the container | `/app` | No |
| `APP_PORT` | Port the application listens on | `3000` | No |
| `NODE_ENV` | Controls dependency pruning | `production` | No |
| `GIT_SHA` | Git commit SHA for OCI label | — | No (CI injects) |
| `VERSION` | Semver version for OCI label | — | No (CI injects) |
| `BUILD_DATE` | ISO 8601 build timestamp for OCI label | — | No (CI injects) |
| `IMAGE_NAME` | Image name for OCI source label | `docker-node-base` | No |
| `IMAGE_SOURCE_URL` | OCI `image.source` label value | `https://github.com/CatylAI/${IMAGE_NAME}` | No |

## Quick Start

Build from the **meta-repo root** (not the submodule directory):

```bash
# Build a service
docker build \
  -f modules/docker/node-base/Dockerfile \
  --build-arg SERVICE_NAME=@catylai/my-service \
  -t catylai/my-service:dev \
  .

# With CI metadata
docker build \
  -f modules/docker/node-base/Dockerfile \
  --build-arg SERVICE_NAME=@catylai/my-service \
  --build-arg GIT_SHA=$(git rev-parse --short HEAD) \
  --build-arg VERSION=1.0.0 \
  --build-arg BUILD_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ) \
  --build-arg IMAGE_NAME=my-service \
  -t catylai/my-service:v1.0.0 \
  .

# With CodeArtifact registry auth
docker build \
  -f modules/docker/node-base/Dockerfile \
  --build-arg SERVICE_NAME=@catylai/my-service \
  --secret id=npm_token,src=<(echo "$CODEARTIFACT_AUTH_TOKEN") \
  -t catylai/my-service:dev \
  .

# Local dev without Chainguard access
docker build \
  -f modules/docker/node-base/Dockerfile \
  --build-arg SERVICE_NAME=@catylai/my-service \
  --build-arg NODE_RUNTIME_IMAGE=node:24-slim \
  -t catylai/my-service:dev \
  .
```

> **Warning — `node:24-slim` is NOT distroless.** It is a Debian-based image that
> ships `/bin/sh`, a full libc, and a package manager. The attack surface is
> significantly larger than the default Chainguard runtime, and several of the
> production-image invariants enforced by `test-build.sh` (no shell, minimal
> layers, small image size) do **not** hold against it. `node:24-slim` is a
> local-dev escape hatch only — it is **forbidden in staging and production
> builds**. CI must always build against `cgr.dev/chainguard/node:<digest>`.

## How pnpm deploy Works

The build stage uses `pnpm deploy --filter="${SERVICE_NAME}" --prod` to create a standalone directory containing:

- The target package's `dist/` and `package.json`
- All production `node_modules` with `workspace:*` references resolved to concrete versions
- No dev dependencies, no symlinks, no workspace artifacts

This is the recommended way to extract a single service from a pnpm monorepo for containerization.

## Image Variants

This template is used in two modes that differ in **reproducibility**, not in
Dockerfile syntax. Everything below is about which build args CI is required
to inject.

### Local / dev builds

- `NODE_RUNTIME_IMAGE` may float to `cgr.dev/chainguard/node:24` or fall back
  to `node:24-slim` for environments without Chainguard registry access
  (see warning above).
- `GIT_SHA`, `VERSION`, and `BUILD_DATE` can be omitted; labels render with
  empty values. Acceptable for local iteration only.
- Output images should **never** be pushed to staging/prod registries.

### Staging / production builds

CI **must** produce reproducible, digest-pinned images:

- **`NODE_RUNTIME_IMAGE` pinned to a digest**, not a tag:
  `--build-arg NODE_RUNTIME_IMAGE=cgr.dev/chainguard/node@sha256:<digest>`.
  Floating tags (`:latest`, `:24`) silently change CVE posture mid-release and
  are forbidden here.
- **`GIT_SHA`** = `git rev-parse HEAD` (full SHA). Surfaces in
  `org.opencontainers.image.revision` so `docker inspect` maps an image back to
  a commit.
- **`VERSION`** = the semver/tag being shipped (e.g., `1.4.2`). Surfaces in
  `org.opencontainers.image.version`.
- **`BUILD_DATE`** = RFC 3339 UTC, e.g., `$(date -u +%Y-%m-%dT%H:%M:%SZ)`.
  Surfaces in `org.opencontainers.image.created`.
- **`IMAGE_NAME`** (and optionally `IMAGE_SOURCE_URL`) must match the
  downstream service repo so the OCI `source` label points at real code.

Images missing any of `GIT_SHA`/`VERSION`/`BUILD_DATE` should be rejected by
the registry-admission policy before they reach staging.

## OTel Integration

The runtime stage sets these environment variables for OpenTelemetry:

- `OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4317`
- `OTEL_SERVICE_NAME=catylai-service`

Consumers should override `OTEL_SERVICE_NAME` to match their service name. The `@catylai/otel` package is currently initialized programmatically via `initTelemetry()` in application code. When a register hook is added to the otel package, consumers can enable auto-instrumentation via:

```dockerfile
ENV NODE_OPTIONS="--import @catylai/otel/register"
```

## Consumer Extension Pattern

Services build their own images using this template directly. The `SERVICE_NAME` build arg selects which workspace package to deploy:

```bash
# In your service's CI pipeline or Makefile
docker build \
  -f modules/docker/node-base/Dockerfile \
  --build-arg SERVICE_NAME=@catylai/auth-service \
  --build-arg IMAGE_NAME=auth-service \
  -t catylai/auth-service:$(git rev-parse --short HEAD) \
  .
```

Override the entry script via `CMD` at runtime:

```bash
docker run catylai/auth-service:dev node dist/server.js
```

## Customization Points

| What | How |
|------|-----|
| Entry script | Override `CMD`: `CMD ["dist/server.js"]` |
| Port | Set `APP_PORT` build arg and `EXPOSE` in consumer Dockerfile |
| Health check path | Override `HEALTHCHECK` in consumer Dockerfile or K8s probes |
| Runtime base | Set `NODE_RUNTIME_IMAGE` (e.g., `node:24-slim` for local dev — **never in staging/prod**, see warning above) |
| OTel endpoint | Set `OTEL_EXPORTER_OTLP_ENDPOINT` env var at runtime |

## Security

- **Nonroot user**: Runtime runs as `nonroot` (UID 65532) via Chainguard default — never overridden
- **No secrets in layers**: Registry auth uses BuildKit `--mount=type=secret`, never `ARG` or `ENV`
- **Distroless base**: No shell, no package manager, no unnecessary binaries in runtime
- **File ownership**: All copied files use `--chown=nonroot:nonroot`

## Testing

Run the integration tests from anywhere:

```bash
bash modules/docker/node-base/test/test-build.sh
```

This validates:
1. Build succeeds from meta-repo root
2. Runtime user is UID 65532 (nonroot)
3. No secrets appear in image layers
4. Image size is under 250MB (override with `MAX_IMAGE_SIZE_MB=<n>`);
   compressed (registry push) size is also logged informationally
5. [container-structure-test](https://github.com/GoogleContainerTools/container-structure-test)
   asserts absence of `/bin/sh`, presence of `/app/dist/index.js`, `NODE_ENV=production`,
   required OCI labels, and UID 65532. **Soft-skips with a warning if the
   binary is not installed locally; CI runners have it preinstalled.**

Or use Docker Compose:

```bash
docker compose -f modules/docker/node-base/test/docker-compose.test.yml up --build
```

### SBOM generation

Production builds must attach a BuildKit SBOM + provenance attestation:

```bash
docker buildx build \
  --sbom=true --provenance=true \
  -f modules/docker/node-base/Dockerfile \
  --build-arg SERVICE_NAME=@catylai/my-service \
  -t catylai/my-service:v1.0.0 \
  .
```

Extract the SPDX document for audit/archival:

```bash
./scripts/generate-sbom.sh catylai/my-service:v1.0.0
# → ./artifacts/sbom-catylai_my-service_v1.0.0.spdx.json
```

The helper fails if the attestation is missing, which protects against
accidentally publishing images without an SBOM.

## Maintenance

When adding a new `@catylai/*` workspace package, add its `COPY` line to the deps stage in both:
- `modules/docker/node-base/Dockerfile`
- `modules/docker/node-base/test/Dockerfile.test`
