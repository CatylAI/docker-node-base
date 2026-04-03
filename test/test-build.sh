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
# Test 4: Image size is reasonable (< 500MB)
# --------------------------------------------------------------------------
echo "Test 4: Image size"
SIZE=$(docker image inspect "${IMAGE_TAG}" --format '{{.Size}}')
MAX_SIZE=$((500 * 1024 * 1024))
SIZE_MB=$(( SIZE / 1024 / 1024 ))
if [ "${SIZE}" -gt "${MAX_SIZE}" ]; then
  fail "Image is ${SIZE_MB}MB (exceeds 500MB limit)"
else
  pass "Image is ${SIZE_MB}MB"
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
