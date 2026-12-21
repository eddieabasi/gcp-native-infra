#!/usr/bin/env bash
# Create Secret Manager secrets used by Cloud SQL and Cloud Run.
# Payloads are never printed. A database password is generated only when the
# secret has no enabled version yet, so re-runs keep the existing password.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

ensure_secret() {
  local secret_id="$1"
  if resource_exists secrets describe "${secret_id}"; then
    log "secret ${secret_id} already exists"
  else
    log "creating secret ${secret_id}"
    # Automatic replication is sufficient for this MVP. Use user-managed
    # replication when a data-residency policy requires specific regions.
    gcloud_project secrets create "${secret_id}" \
      --replication-policy=automatic
  fi
}

secret_has_version() {
  local secret_id="$1"
  if is_dry_run; then
    return 1
  fi
  local version
  version="$(gcloud --project="${PROJECT_ID}" secrets versions list "${secret_id}" \
    --filter='state=ENABLED' --format='value(name)' --limit=1)"
  [[ -n "${version}" ]]
}

ensure_db_password() {
  local secret_id="${DB_PASSWORD_SECRET}"
  ensure_secret "${secret_id}"

  if secret_has_version "${secret_id}"; then
    log "secret ${secret_id} already has an enabled version"
    return 0
  fi

  if is_dry_run; then
    log "dry-run: would generate a database password and add a secret version"
    return 0
  fi

  require_cmd openssl
  log "generating database password and adding a version to ${secret_id}"
  # Pipe the payload on stdin. Do not place the password on the command line
  # or in process listings as an argument.
  openssl rand -base64 32 | tr -d '\n' | gcloud --project="${PROJECT_ID}" secrets versions add \
    "${secret_id}" --data-file=-
}

bind_secret_accessor() {
  local secret_id="$1"
  local member="$2"
  log "granting secretAccessor on ${secret_id} to ${member}"
  run_cmd gcloud secrets add-iam-policy-binding "${secret_id}" \
    --project="${PROJECT_ID}" \
    --member="${member}" \
    --role="roles/secretmanager.secretAccessor" \
    --quiet
}

ensure_db_password
ensure_secret "${DB_URL_SECRET}"

# Only the runtime and job identities can read these secrets. Cloud Build does
# not receive accessor on application secrets.
bind_secret_accessor "${DB_PASSWORD_SECRET}" "$(sa_member "${RUNTIME_SA_EMAIL}")"
bind_secret_accessor "${DB_PASSWORD_SECRET}" "$(sa_member "${JOB_SA_EMAIL}")"
bind_secret_accessor "${DB_URL_SECRET}" "$(sa_member "${RUNTIME_SA_EMAIL}")"
bind_secret_accessor "${DB_URL_SECRET}" "$(sa_member "${JOB_SA_EMAIL}")"

if is_dry_run; then
  log "dry-run: skip secret verification"
  exit 0
fi

gcloud --project="${PROJECT_ID}" secrets describe "${DB_PASSWORD_SECRET}" >/dev/null \
  || die "secret ${DB_PASSWORD_SECRET} is missing"
secret_has_version "${DB_PASSWORD_SECRET}" \
  || die "secret ${DB_PASSWORD_SECRET} has no enabled version"

log "secrets are in place"
