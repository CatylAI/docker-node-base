#!/usr/bin/env bash
set -euo pipefail

# Integration test for the CatylAI node-base Docker template.
# Run from anywhere — resolves meta-repo root automatically.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
IMAGE_TAG="catylai/test-node-base:test"
PASS=0
FAIL=0

pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

echo "=== CatylAI Docker node-base Integration Tests ==="
echo "Project root: ${PROJECT_ROOT}"
echo ""

# --------------------------------------------------------------------------
# Test 1: Build succeeds from meta-repo root
# --------------------------------------------------------------------------
echo "Test 1: Build from meta-repo root"
if docker build \
  -f "${PROJECT_ROOT}/modules/docker/node-base/test/Dockerfile.test" \
  -t "${IMAGE_TAG}" \
  "${PROJECT_ROOT}" >/dev/null 2>&1; then
  pass "Build succeeded"
else
  fail "Build failed"
  echo "Re-running with output for diagnostics:"
  docker build \
    -f "${PROJECT_ROOT}/modules/docker/node-base/test/Dockerfile.test" \
    -t "${IMAGE_TAG}" \
    "${PROJECT_ROOT}"
  exit 1
fi

# --------------------------------------------------------------------------
# Test 2: Runtime user is nonroot (UID 65532)
# --------------------------------------------------------------------------
echo "Test 2: Runtime user is nonroot"
USER_ID=$(docker run --rm "${IMAGE_TAG}" -e "process.stdout.write(String(process.getuid()))")
if [ "${USER_ID}" = "65532" ]; then
  pass "UID is 65532 (nonroot)"
else
  fail "Expected UID 65532, got ${USER_ID}"
fi

# --------------------------------------------------------------------------
# Test 3: No secrets in image layers
# --------------------------------------------------------------------------
echo "Test 3: No secrets in image layers"
if docker history "${IMAGE_TAG}" --no-trunc 2>/dev/null | grep -iqE "secret|password|_token=|api.key|private.key"; then
  fail "Possible secret found in image layers"
else
  pass "No secrets detected in layers"
fi

# --------------------------------------------------------------------------
# Test 4: Image size is reasonable (< 250MB uncompressed by default)
# Override via MAX_IMAGE_SIZE_MB=<n> for larger consumer services.
# --------------------------------------------------------------------------
echo "Test 4: Image size"
SIZE=$(docker image inspect "${IMAGE_TAG}" --format '{{.Size}}')
MAX_IMAGE_SIZE_MB="${MAX_IMAGE_SIZE_MB:-250}"
MAX_SIZE=$((MAX_IMAGE_SIZE_MB * 1024 * 1024))
SIZE_MB=$(( SIZE / 1024 / 1024 ))
if [ "${SIZE}" -gt "${MAX_SIZE}" ]; then
  fail "Image is ${SIZE_MB}MB (exceeds ${MAX_IMAGE_SIZE_MB}MB limit)"
else
  pass "Image is ${SIZE_MB}MB (limit ${MAX_IMAGE_SIZE_MB}MB)"
fi

# Informational compressed-size tracking — never fails the test.
# Approximates the registry push size via `docker save` tarball length.
COMPRESSED_BYTES=$(docker save "${IMAGE_TAG}" 2>/dev/null | wc -c | tr -d ' ')
if [ -n "${COMPRESSED_BYTES}" ] && [ "${COMPRESSED_BYTES}" -gt 0 ]; then
  COMPRESSED_MB=$(( COMPRESSED_BYTES / 1024 / 1024 ))
  echo "  INFO: compressed (docker save) size ≈ ${COMPRESSED_MB}MB"
else
  echo "  INFO: compressed size unavailable (docker save returned empty)"
fi

# --------------------------------------------------------------------------
# Test 5: container-structure-test (soft-skip if binary missing)
# --------------------------------------------------------------------------
echo "Test 5: container-structure-test"
CST_CONFIG="$(dirname "${BASH_SOURCE[0]}")/container-structure-test.yaml"
if command -v container-structure-test >/dev/null 2>&1; then
  if container-structure-test test \
      --image "${IMAGE_TAG}" \
      --config "${CST_CONFIG}" >/dev/null 2>&1; then
    pass "container-structure-test passed"
  else
    fail "container-structure-test reported failures"
    echo "Re-running with output for diagnostics:"
    container-structure-test test \
      --image "${IMAGE_TAG}" \
      --config "${CST_CONFIG}" || true
  fi
else
  echo "  WARN: container-structure-test binary not found — skipping (install https://github.com/GoogleContainerTools/container-structure-test)"
fi

# --------------------------------------------------------------------------
# Summary
# --------------------------------------------------------------------------
echo ""
echo "=== Results: ${PASS} passed, ${FAIL} failed ==="

# Cleanup
docker rmi "${IMAGE_TAG}" >/dev/null 2>&1 || true

if [ "${FAIL}" -gt 0 ]; then
  exit 1
fi
