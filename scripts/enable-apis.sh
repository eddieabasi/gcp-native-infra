#!/usr/bin/env bash
# Enable the Google APIs this stack needs. `gcloud services enable` is
# idempotent: already-enabled APIs stay enabled.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

APIS=(
  serviceusage.googleapis.com
  cloudresourcemanager.googleapis.com
  iam.googleapis.com
  iamcredentials.googleapis.com
  run.googleapis.com
  sqladmin.googleapis.com
  sql-component.googleapis.com
  pubsub.googleapis.com
  secretmanager.googleapis.com
  cloudbuild.googleapis.com
  artifactregistry.googleapis.com
  compute.googleapis.com
  vpcaccess.googleapis.com
  servicenetworking.googleapis.com
  logging.googleapis.com
  monitoring.googleapis.com
)

log "enabling APIs on project ${PROJECT_ID}"
gcloud_project services enable "${APIS[@]}"

if is_dry_run; then
  log "dry-run: skip API enablement verification"
  exit 0
fi

for api in "${APIS[@]}"; do
  enabled="$(gcloud --project="${PROJECT_ID}" services list --enabled \
    --filter="config.name=${api}" --format='value(config.name)')"
  [[ "${enabled}" == "${api}" ]] || die "API ${api} is not enabled"
done

log "all required APIs are enabled"
