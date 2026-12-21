#!/usr/bin/env bash
# Read-only checks that provisioned resources exist and report healthy status.
# This script does not create, update, or delete resources.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

fail=0

check() {
  local label="$1"
  shift
  if is_dry_run; then
    printf '[dry-run] would verify %s with:' "${label}"
    printf ' %q' gcloud --project="${PROJECT_ID}" "$@"
    printf '\n'
    return 0
  fi
  if gcloud --project="${PROJECT_ID}" "$@" >/dev/null 2>&1; then
    log "ok: ${label}"
  else
    log "missing: ${label}"
    fail=1
  fi
}

check "API run.googleapis.com" services list --enabled --filter="config.name=run.googleapis.com"
check "runtime service account" iam service-accounts describe "${RUNTIME_SA_EMAIL}"
check "job service account" iam service-accounts describe "${JOB_SA_EMAIL}"
check "build service account" iam service-accounts describe "${BUILD_SA_EMAIL}"
check "VPC ${VPC_NAME}" compute networks describe "${VPC_NAME}"
check "secret ${DB_PASSWORD_SECRET}" secrets describe "${DB_PASSWORD_SECRET}"
check "secret ${DB_URL_SECRET}" secrets describe "${DB_URL_SECRET}"
check "SQL instance ${SQL_INSTANCE}" sql instances describe "${SQL_INSTANCE}"
check "topic ${TOPIC}" pubsub topics describe "${TOPIC}"
check "subscription ${SUBSCRIPTION}" pubsub subscriptions describe "${SUBSCRIPTION}"
check "Artifact Registry ${ARTIFACT_REPO}" artifacts repositories describe "${ARTIFACT_REPO}" --location="${REGION}"

if [[ "${SQL_IP_MODE}" == "private" ]]; then
  check "VPC connector ${CONNECTOR_NAME}" compute networks vpc-access connectors describe \
    "${CONNECTOR_NAME}" --region="${REGION}"
fi

if [[ -n "${CONTAINER_IMAGE}" ]]; then
  check "Cloud Run service ${RUN_SERVICE}" run services describe "${RUN_SERVICE}" --region="${REGION}"
  check "Cloud Run job ${RUN_JOB}" run jobs describe "${RUN_JOB}" --region="${REGION}"
fi

if is_dry_run; then
  log "dry-run: validation commands printed"
  exit 0
fi

if [[ "${fail}" -ne 0 ]]; then
  die "one or more resources failed validation"
fi

sql_state="$(gcloud --project="${PROJECT_ID}" sql instances describe "${SQL_INSTANCE}" \
  --format='value(state)')"
[[ "${sql_state}" == "RUNNABLE" ]] || die "Cloud SQL state is ${sql_state}"

log "validation passed for ${SERVICE_NAME} ${ENVIRONMENT}"
