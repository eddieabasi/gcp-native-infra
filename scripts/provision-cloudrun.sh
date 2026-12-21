#!/usr/bin/env bash
# Deploy or update the Cloud Run service and job when CONTAINER_IMAGE is set.
# `gcloud run deploy` and `gcloud run jobs deploy` are create-or-update
# operations, so re-running this script is safe.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

if [[ -z "${CONTAINER_IMAGE}" ]]; then
  log "CONTAINER_IMAGE is empty; skipping Cloud Run deploy"
  log "provision remaining resources first, then set CONTAINER_IMAGE and re-run"
  exit 0
fi

CONNECTION_NAME="${PROJECT_ID}:${REGION}:${SQL_INSTANCE}"
# gcloud expects a comma-separated argument list. Keep the commas in a
# variable so the value is not parsed as an array literal.
JOB_PYTHON_ARGS="-m,app.job"

run_flags=(
  --image="${CONTAINER_IMAGE}"
  --region="${REGION}"
  --service-account="${RUNTIME_SA_EMAIL}"
  --no-allow-unauthenticated
  --cpu="${RUN_CPU}"
  --memory="${RUN_MEMORY}"
  --min-instances="${RUN_MIN_INSTANCES}"
  --max-instances="${RUN_MAX_INSTANCES}"
  --concurrency="${RUN_CONCURRENCY}"
  --timeout="${RUN_TIMEOUT_SECONDS}"
  --set-env-vars="ENVIRONMENT=${ENVIRONMENT},GREETING=hello"
  --set-secrets="DB_PASSWORD=${DB_PASSWORD_SECRET}:latest,DATABASE_URL=${DB_URL_SECRET}:latest"
  --add-cloudsql-instances="${CONNECTION_NAME}"
)

if [[ "${SQL_IP_MODE}" == "private" ]]; then
  # private-ranges-only sends RFC1918 destinations through the connector and
  # leaves public Google APIs on the default Cloud Run path.
  run_flags+=(
    --vpc-connector="${CONNECTOR_NAME}"
    --vpc-egress="${VPC_EGRESS}"
  )
fi

log "deploying Cloud Run service ${RUN_SERVICE}"
gcloud_project run deploy "${RUN_SERVICE}" "${run_flags[@]}"

job_flags=(
  --image="${CONTAINER_IMAGE}"
  --region="${REGION}"
  --service-account="${JOB_SA_EMAIL}"
  --cpu="${RUN_CPU}"
  --memory="${RUN_MEMORY}"
  --max-retries=1
  --task-timeout=300
  --command=python
  --args="${JOB_PYTHON_ARGS}"
  --set-env-vars="ENVIRONMENT=${ENVIRONMENT}"
  --set-secrets="DB_PASSWORD=${DB_PASSWORD_SECRET}:latest,DATABASE_URL=${DB_URL_SECRET}:latest"
  --set-cloudsql-instances="${CONNECTION_NAME}"
)

if [[ "${SQL_IP_MODE}" == "private" ]]; then
  job_flags+=(
    --vpc-connector="${CONNECTOR_NAME}"
    --vpc-egress="${VPC_EGRESS}"
  )
fi

log "deploying Cloud Run job ${RUN_JOB}"
gcloud_project run jobs deploy "${RUN_JOB}" "${job_flags[@]}"

# Authenticated callers: Cloud Build smoke tests and any operator identity
# granted later. The service stays closed to allUsers.
log "granting run.invoker on ${RUN_SERVICE} to ${BUILD_SA_EMAIL}"
run_cmd gcloud run services add-iam-policy-binding "${RUN_SERVICE}" \
  --project="${PROJECT_ID}" \
  --region="${REGION}" \
  --member="$(sa_member "${BUILD_SA_EMAIL}")" \
  --role="roles/run.invoker" \
  --quiet

if is_dry_run; then
  log "dry-run: skip Cloud Run verification"
  exit 0
fi

gcloud --project="${PROJECT_ID}" run services describe "${RUN_SERVICE}" \
  --region="${REGION}" >/dev/null \
  || die "Cloud Run service ${RUN_SERVICE} is missing"
gcloud --project="${PROJECT_ID}" run jobs describe "${RUN_JOB}" \
  --region="${REGION}" >/dev/null \
  || die "Cloud Run job ${RUN_JOB} is missing"

ready="$(gcloud --project="${PROJECT_ID}" run services describe "${RUN_SERVICE}" \
  --region="${REGION}" --format='value(status.conditions[0].status)')"
[[ "${ready}" == "True" ]] || die "Cloud Run service ${RUN_SERVICE} is not Ready"

log "Cloud Run service ${RUN_SERVICE} and job ${RUN_JOB} are in place"
