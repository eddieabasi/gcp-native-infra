#!/usr/bin/env bash
# Idempotent end-to-end provisioning. Safe to re-run. Cloud Run deploy happens
# only when CONTAINER_IMAGE is set to an image that already exists.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration

log "starting provisioning for ${SERVICE_NAME} ${ENVIRONMENT} in ${PROJECT_ID}"

"${SCRIPT_DIR}/enable-apis.sh"
"${SCRIPT_DIR}/provision-network.sh"
"${SCRIPT_DIR}/provision-iam.sh"
"${SCRIPT_DIR}/provision-artifact-registry.sh"
"${SCRIPT_DIR}/provision-secrets.sh"
"${SCRIPT_DIR}/provision-cloudsql.sh"
"${SCRIPT_DIR}/provision-pubsub.sh"
"${SCRIPT_DIR}/provision-cloudrun.sh"

log "provisioning finished for environment ${ENVIRONMENT}"
