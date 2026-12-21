#!/usr/bin/env bash
# Promote an already-built image digest from one environment to another by
# deploying that digest. The script does not rebuild the image.
#
# Usage:
#   SOURCE_ENVIRONMENT=dev ENVIRONMENT=staging CONTAINER_IMAGE=<digest> ./scripts/promote.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration

[[ -n "${CONTAINER_IMAGE}" ]] || die "CONTAINER_IMAGE must be the digest or tag to promote"
[[ -n "${SOURCE_ENVIRONMENT:-}" ]] || die "SOURCE_ENVIRONMENT is required"

if [[ "${SOURCE_ENVIRONMENT}" == "${ENVIRONMENT}" ]]; then
  die "SOURCE_ENVIRONMENT and ENVIRONMENT must differ"
fi

log "promoting image ${CONTAINER_IMAGE} from ${SOURCE_ENVIRONMENT} to ${ENVIRONMENT}"
"${SCRIPT_DIR}/provision-cloudrun.sh"
