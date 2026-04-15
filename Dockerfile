# syntax=docker/dockerfile:1
# ==============================================================================
# CatylAI Node Base Template
#
# Three-stage build: deps → build → runtime
# Build context MUST be the meta-repo root:
#   docker build -f modules/docker/node-base/Dockerfile \
#     --build-arg SERVICE_NAME=@catylai/my-service .
# ==============================================================================

# ------------------------------------------------------------------------------
# Stage 1: deps — install all dependencies in a full Node image
# Separated from build stage to maximize Docker layer cache.
# This layer only invalidates when dependency manifests change.
# ------------------------------------------------------------------------------
# Override NODE_VERSION at build time; production builds should pin to patch (e.g., 24.1.0)
ARG NODE_VERSION=24
# Pin to major version; production builds should pin to a digest for reproducibility:
#   --build-arg NODE_RUNTIME_IMAGE=cgr.dev/chainguard/node@sha256:<digest>
ARG NODE_RUNTIME_IMAGE=cgr.dev/chainguard/node:24
# Keep in sync with root package.json `packageManager` — validated at build time below.
ARG PNPM_VERSION=10.33.0

FROM node:${NODE_VERSION}-bookworm AS deps

ARG APP_DIR=/app
ARG NODE_VERSION
ARG PNPM_VERSION

WORKDIR ${APP_DIR}

# Reject ancient Node versions. Template assumes modern ESM + fetch (Node 18+).
# Production use should still target the image's default (Node 24).
RUN NODE_MAJOR=$(echo "${NODE_VERSION}" | cut -d. -f1) && \
    if [ "${NODE_MAJOR}" -lt 18 ]; then \
      echo "ERROR: NODE_VERSION=${NODE_VERSION} is below the required minimum of 18"; \
      exit 1; \
    fi

# Enable corepack for pnpm
RUN corepack enable && corepack prepare pnpm@${PNPM_VERSION} --activate

# Copy dependency manifests first — these change less often than source
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml .npmrc tsconfig.base.json ./

# Validate the Dockerfile-pinned pnpm version matches the root package.json
# `packageManager` field. Drift causes silent lockfile-resolution differences
# between corepack-driven dev environments and this CI build.
RUN ROOT_PNPM=$(node -e "console.log(require('./package.json').packageManager || '')") && \
    if [ "${ROOT_PNPM}" != "pnpm@${PNPM_VERSION}" ]; then \
      echo "ERROR: Dockerfile pins pnpm@${PNPM_VERSION} but root package.json has '${ROOT_PNPM}'"; \
      exit 1; \
    fi

# Copy each workspace package.json individually to preserve directory structure.
# Docker COPY with globs does not preserve subdirectory paths.
# NOTE: When adding a new @catylai/ package, add its COPY line here.
COPY packages/tsconfig/package.json packages/tsconfig/
COPY packages/eslint-config/package.json packages/eslint-config/
COPY packages/prettier-config/package.json packages/prettier-config/
COPY packages/errors/package.json packages/errors/
COPY packages/config/package.json packages/config/
COPY packages/logger/package.json packages/logger/
COPY packages/otel/package.json packages/otel/
COPY packages/testing/package.json packages/testing/

# Install all dependencies.
# BuildKit secret mount for CodeArtifact token — never exposed in image layers.
# Falls back gracefully for local builds without registry auth.
RUN --mount=type=secret,id=npm_token,required=false \
    if [ -f /run/secrets/npm_token ]; then \
      export CODEARTIFACT_AUTH_TOKEN=$(cat /run/secrets/npm_token); \
    fi && \
    pnpm install --frozen-lockfile

# ------------------------------------------------------------------------------
# Stage 2: build — copy source and build everything
# ------------------------------------------------------------------------------
FROM deps AS build

ARG SERVICE_NAME
ARG APP_DIR=/app

WORKDIR ${APP_DIR}

# Copy all source code (after deps install to maximize cache)
COPY . .

# Build all workspace packages — Turborepo handles dependency ordering
RUN pnpm build

# Deploy the target service into a standalone directory.
# pnpm deploy resolves workspace:* dependencies to concrete versions
# and copies only production deps into a self-contained directory.
RUN pnpm deploy --filter="${SERVICE_NAME}" --prod --legacy /app/deployed

# ------------------------------------------------------------------------------
# Stage 3: runtime — Chainguard distroless (zero-CVE)
# Default: cgr.dev/chainguard/node:24
# Override NODE_RUNTIME_IMAGE for local dev without Chainguard access.
# ------------------------------------------------------------------------------
FROM ${NODE_RUNTIME_IMAGE} AS runtime

ARG APP_DIR=/app
ARG APP_PORT=3000
ARG GIT_SHA
ARG VERSION
ARG BUILD_DATE
ARG IMAGE_NAME=docker-node-base
# Override to point the OCI source label at a non-default repo (e.g. when forking).
# Defaults to the canonical CatylAI GitHub org path derived from IMAGE_NAME.
ARG IMAGE_SOURCE_URL="https://github.com/CatylAI/${IMAGE_NAME}"

# OCI image labels — CI injects GIT_SHA, VERSION, BUILD_DATE
LABEL org.opencontainers.image.source="${IMAGE_SOURCE_URL}"
LABEL org.opencontainers.image.revision="${GIT_SHA}"
LABEL org.opencontainers.image.version="${VERSION}"
LABEL org.opencontainers.image.vendor="CatylAI"
LABEL org.opencontainers.image.title="${IMAGE_NAME}"
LABEL org.opencontainers.image.created="${BUILD_DATE}"

WORKDIR ${APP_DIR}

# Copy only the deployed standalone service — minimal runtime footprint
COPY --from=build --chown=nonroot:nonroot /app/deployed ./

# Runtime environment
ENV NODE_ENV=production

# OTel auto-instrumentation support.
# Consumers override OTEL_SERVICE_NAME to match their service.
# The @catylai/otel package is initialized programmatically via initTelemetry().
# When a register hook is added, consumers can set:
#   NODE_OPTIONS="--import @catylai/otel/register"
# Override at runtime: -e OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4317
ENV OTEL_EXPORTER_OTLP_ENDPOINT=""
ENV OTEL_SERVICE_NAME=catylai-service

EXPOSE ${APP_PORT}

# Health check — consumers should override if using a different port or path.
# Exec form is required because Chainguard distroless has no shell.
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD ["node", "-e", "const http = require('http'); const req = http.get('http://localhost:3000/health', (res) => { process.exit(res.statusCode === 200 ? 0 : 1); }); req.on('error', () => process.exit(1)); req.setTimeout(4000, () => { req.destroy(); process.exit(1); });"]

# Default entrypoint — consumers override CMD for their entry script
ENTRYPOINT ["node"]
CMD ["dist/index.js"]
