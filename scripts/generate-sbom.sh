#!/usr/bin/env bash
# Extract the SPDX SBOM attestation from a built image and write it to
# ./artifacts/sbom-<tag>.spdx.json.
#
# Prereq: image was built with `docker buildx build --sbom=true --provenance=true`.
#
# Usage:
#   scripts/generate-sbom.sh <image-tag>
#
# Example:
#   scripts/generate-sbom.sh catylai/my-service:1.4.2
set -euo pipefail

TAG="${1:?image tag required}"

mkdir -p ./artifacts
SAFE_NAME="${TAG//[:\/]/_}"
OUT="./artifacts/sbom-${SAFE_NAME}.spdx.json"

docker buildx imagetools inspect "${TAG}" --format '{{ json .SBOM.SPDX }}' \
  > "${OUT}"

if [ ! -s "${OUT}" ] || [ "$(tr -d '[:space:]' < "${OUT}")" = "null" ]; then
  echo "ERROR: no SBOM attestation found on ${TAG}." >&2
  echo "Rebuild with: docker buildx build --sbom=true --provenance=true ..." >&2
  rm -f "${OUT}"
  exit 1
fi

echo "Wrote SBOM: ${OUT}"
