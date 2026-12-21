#!/usr/bin/env bash
# Create dedicated service accounts and bind least-privilege roles.
# No JSON keys are created. Workloads use the attached service account.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

ensure_service_account "${RUNTIME_SA_ID}" "Cloud Run runtime for ${SERVICE_NAME} ${ENVIRONMENT}"
ensure_service_account "${JOB_SA_ID}" "Cloud Run job for ${SERVICE_NAME} ${ENVIRONMENT}"
ensure_service_account "${BUILD_SA_ID}" "Cloud Build deployer for ${SERVICE_NAME} ${ENVIRONMENT}"

RUNTIME_MEMBER="$(sa_member "${RUNTIME_SA_EMAIL}")"
JOB_MEMBER="$(sa_member "${JOB_SA_EMAIL}")"
BUILD_MEMBER="$(sa_member "${BUILD_SA_EMAIL}")"

# Runtime and job identities write logs and metrics, and open Cloud SQL
# connections. They do not receive project-wide Secret Manager or Pub/Sub roles;
# those bindings are resource-scoped in the secret and Pub/Sub scripts.
for member in "${RUNTIME_MEMBER}" "${JOB_MEMBER}"; do
  ensure_project_iam "${member}" "roles/logging.logWriter"
  ensure_project_iam "${member}" "roles/monitoring.metricWriter"
  ensure_project_iam "${member}" "roles/cloudsql.client"
done

# Cloud Build needs to push images, deploy Cloud Run, and act as the runtime
# service accounts. It does not receive Owner, Editor, or key-admin roles.
ensure_project_iam "${BUILD_MEMBER}" "roles/logging.logWriter"
ensure_project_iam "${BUILD_MEMBER}" "roles/run.developer"
ensure_project_iam "${BUILD_MEMBER}" "roles/cloudsql.viewer"

# Artifact Registry writer is bound on the repository in provision-artifact-registry.sh
# after the repository exists.

# Allow Cloud Build to attach the runtime and job service accounts at deploy time.
for sa_email in "${RUNTIME_SA_EMAIL}" "${JOB_SA_EMAIL}"; do
  log "granting iam.serviceAccountUser on ${sa_email} to ${BUILD_SA_EMAIL}"
  run_cmd gcloud iam service-accounts add-iam-policy-binding "${sa_email}" \
    --project="${PROJECT_ID}" \
    --member="${BUILD_MEMBER}" \
    --role="roles/iam.serviceAccountUser" \
    --quiet
done

# Cloud Build smoke checks call the authenticated Cloud Run URL as the build SA.
log "granting run.invoker on the future service is done after deploy"

if is_dry_run; then
  log "dry-run: skip service account verification"
  exit 0
fi

for email in "${RUNTIME_SA_EMAIL}" "${JOB_SA_EMAIL}" "${BUILD_SA_EMAIL}"; do
  gcloud --project="${PROJECT_ID}" iam service-accounts describe "${email}" >/dev/null \
    || die "service account ${email} was not created"
done

log "IAM service accounts and project bindings are in place"
