#!/usr/bin/env bash
# Create the Artifact Registry Docker repository and bind image push/pull
# roles to the build and runtime service accounts.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

if resource_exists artifacts repositories describe "${ARTIFACT_REPO}" --location="${REGION}"; then
  log "Artifact Registry repository ${ARTIFACT_REPO} already exists"
else
  log "creating Artifact Registry repository ${ARTIFACT_REPO}"
  gcloud_project artifacts repositories create "${ARTIFACT_REPO}" \
    --repository-format=docker \
    --location="${REGION}" \
    --description="Container images for ${SERVICE_NAME}"
fi

log "granting artifactregistry.writer to ${BUILD_SA_EMAIL}"
run_cmd gcloud artifacts repositories add-iam-policy-binding "${ARTIFACT_REPO}" \
  --project="${PROJECT_ID}" \
  --location="${REGION}" \
  --member="$(sa_member "${BUILD_SA_EMAIL}")" \
  --role="roles/artifactregistry.writer" \
  --quiet

for email in "${RUNTIME_SA_EMAIL}" "${JOB_SA_EMAIL}"; do
  log "granting artifactregistry.reader to ${email}"
  run_cmd gcloud artifacts repositories add-iam-policy-binding "${ARTIFACT_REPO}" \
    --project="${PROJECT_ID}" \
    --location="${REGION}" \
    --member="$(sa_member "${email}")" \
    --role="roles/artifactregistry.reader" \
    --quiet
done

if is_dry_run; then
  log "dry-run: skip Artifact Registry verification"
  exit 0
fi

gcloud --project="${PROJECT_ID}" artifacts repositories describe "${ARTIFACT_REPO}" \
  --location="${REGION}" >/dev/null \
  || die "Artifact Registry repository ${ARTIFACT_REPO} is missing"

log "Artifact Registry repository ${ARTIFACT_REPO} is in place"
