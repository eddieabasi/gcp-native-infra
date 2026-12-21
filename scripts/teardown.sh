#!/usr/bin/env bash
# Destroy environment-scoped resources. This is intentionally gated.
# Usage:
#   CONFIRM=destroy-dev ENVIRONMENT=dev PROJECT_ID=... ./scripts/teardown.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

expected="destroy-${ENVIRONMENT}"
if [[ "${CONFIRM:-}" != "${expected}" ]]; then
  die "refusing teardown; set CONFIRM=${expected}"
fi

log "tearing down ${SERVICE_NAME} ${ENVIRONMENT} in ${PROJECT_ID}"

# Cloud Run first so later SQL and secret deletes are not blocked by revisions.
if is_dry_run || resource_exists run services describe "${RUN_SERVICE}" --region="${REGION}"; then
  log "deleting Cloud Run service ${RUN_SERVICE}"
  gcloud_project run services delete "${RUN_SERVICE}" --region="${REGION}" --quiet
else
  log "Cloud Run service ${RUN_SERVICE} is already absent"
fi

if is_dry_run || resource_exists run jobs describe "${RUN_JOB}" --region="${REGION}"; then
  log "deleting Cloud Run job ${RUN_JOB}"
  gcloud_project run jobs delete "${RUN_JOB}" --region="${REGION}" --quiet
else
  log "Cloud Run job ${RUN_JOB} is already absent"
fi

if is_dry_run || resource_exists pubsub subscriptions describe "${SUBSCRIPTION}"; then
  log "deleting subscription ${SUBSCRIPTION}"
  gcloud_project pubsub subscriptions delete "${SUBSCRIPTION}" --quiet
fi

if is_dry_run || resource_exists pubsub topics describe "${TOPIC}"; then
  log "deleting topic ${TOPIC}"
  gcloud_project pubsub topics delete "${TOPIC}" --quiet
fi

if is_dry_run || resource_exists pubsub topics describe "${DEAD_LETTER_TOPIC}"; then
  log "deleting topic ${DEAD_LETTER_TOPIC}"
  gcloud_project pubsub topics delete "${DEAD_LETTER_TOPIC}" --quiet
fi

if is_dry_run || resource_exists sql instances describe "${SQL_INSTANCE}"; then
  log "deleting Cloud SQL instance ${SQL_INSTANCE}"
  gcloud_project sql instances delete "${SQL_INSTANCE}" --quiet
else
  log "Cloud SQL instance ${SQL_INSTANCE} is already absent"
fi

if is_dry_run || resource_exists secrets describe "${DB_PASSWORD_SECRET}"; then
  log "deleting secret ${DB_PASSWORD_SECRET}"
  gcloud_project secrets delete "${DB_PASSWORD_SECRET}" --quiet
fi

if is_dry_run || resource_exists secrets describe "${DB_URL_SECRET}"; then
  log "deleting secret ${DB_URL_SECRET}"
  gcloud_project secrets delete "${DB_URL_SECRET}" --quiet
fi

# Shared network, Artifact Registry, and service accounts stay in place so a
# sibling environment in the same project is not disrupted. Remove them
# explicitly after the last environment is gone:
#   gcloud compute networks vpc-access connectors delete ...
#   gcloud compute networks subnets delete ...
#   gcloud compute networks delete ...
#   gcloud artifacts repositories delete ...
#   gcloud iam service-accounts delete ...

log "environment-scoped teardown finished"
log "shared VPC, connector, Artifact Registry, and service accounts were retained"
