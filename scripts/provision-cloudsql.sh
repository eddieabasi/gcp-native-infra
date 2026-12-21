#!/usr/bin/env bash
# Create or update a Cloud SQL PostgreSQL instance, database, and application
# user. The application password is read from Secret Manager and is never
# echoed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

sql_network_flags=()
if [[ "${SQL_IP_MODE}" == "private" ]]; then
  sql_network_flags+=(
    --network="projects/${PROJECT_ID}/global/networks/${VPC_NAME}"
    --no-assign-ip
  )
else
  sql_network_flags+=(--assign-ip)
fi

if resource_exists sql instances describe "${SQL_INSTANCE}"; then
  log "Cloud SQL instance ${SQL_INSTANCE} already exists; patching mutable settings"
  gcloud_project sql instances patch "${SQL_INSTANCE}" \
    --tier="${SQL_TIER}" \
    --storage-size="${SQL_DISK_SIZE_GB}" \
    --availability-type="${SQL_AVAILABILITY_TYPE}" \
    --quiet
else
  log "creating Cloud SQL instance ${SQL_INSTANCE}"
  gcloud_project sql instances create "${SQL_INSTANCE}" \
    --database-version="${SQL_DATABASE_VERSION}" \
    --tier="${SQL_TIER}" \
    --region="${REGION}" \
    --storage-size="${SQL_DISK_SIZE_GB}" \
    --availability-type="${SQL_AVAILABILITY_TYPE}" \
    --backup-start-time=03:00 \
    --enable-point-in-time-recovery \
    --storage-auto-increase \
    "${sql_network_flags[@]}"
fi

if resource_exists sql databases describe "${SQL_DATABASE}" --instance="${SQL_INSTANCE}"; then
  log "database ${SQL_DATABASE} already exists"
else
  log "creating database ${SQL_DATABASE}"
  gcloud_project sql databases create "${SQL_DATABASE}" --instance="${SQL_INSTANCE}"
fi

read_db_password() {
  if is_dry_run; then
    printf '%s\n' "dry-run-password-not-used"
    return 0
  fi
  gcloud --project="${PROJECT_ID}" secrets versions access latest \
    --secret="${DB_PASSWORD_SECRET}"
}

user_exists() {
  if is_dry_run; then
    return 1
  fi
  local found
  found="$(gcloud --project="${PROJECT_ID}" sql users list --instance="${SQL_INSTANCE}" \
    --format='value(name)' | grep -Fx "${SQL_USER}" || true)"
  [[ -n "${found}" ]]
}

secret_url_has_version() {
  if is_dry_run; then
    return 1
  fi
  local version
  version="$(gcloud --project="${PROJECT_ID}" secrets versions list "${DB_URL_SECRET}" \
    --filter='state=ENABLED' --format='value(name)' --limit=1)"
  [[ -n "${version}" ]]
}

DB_PASSWORD="$(read_db_password)"

if user_exists; then
  log "SQL user ${SQL_USER} already exists; leaving the password unchanged"
  # Password rotation is a separate operation: add a new secret version, then
  # run `gcloud sql users set-password` with the new value.
else
  log "creating SQL user ${SQL_USER}"
  if is_dry_run; then
    run_cmd gcloud --project="${PROJECT_ID}" sql users create "${SQL_USER}" \
      --instance="${SQL_INSTANCE}" --password="***"
  else
    gcloud --project="${PROJECT_ID}" sql users create "${SQL_USER}" \
      --instance="${SQL_INSTANCE}" \
      --password="${DB_PASSWORD}"
  fi
fi

# Store a connection URL for Cloud Run. The Cloud SQL Auth proxy presents a
# Unix socket at /cloudsql/CONNECTION_NAME.
if is_dry_run; then
  CONNECTION_NAME="${PROJECT_ID}:${REGION}:${SQL_INSTANCE}"
else
  CONNECTION_NAME="$(gcloud --project="${PROJECT_ID}" sql instances describe "${SQL_INSTANCE}" \
    --format='value(connectionName)')"
fi

if secret_url_has_version; then
  log "secret ${DB_URL_SECRET} already has an enabled version"
else
  log "writing database URL secret version for ${DB_URL_SECRET}"
  if is_dry_run; then
    log "dry-run: would add a database URL version without printing it"
  else
    # postgresql URL using the Cloud SQL Unix socket path.
    printf 'postgresql://%s:%s@/%s?host=/cloudsql/%s' \
      "${SQL_USER}" "${DB_PASSWORD}" "${SQL_DATABASE}" "${CONNECTION_NAME}" \
      | gcloud --project="${PROJECT_ID}" secrets versions add "${DB_URL_SECRET}" --data-file=-
  fi
fi

unset DB_PASSWORD

if is_dry_run; then
  log "dry-run: skip Cloud SQL verification"
  exit 0
fi

state="$(gcloud --project="${PROJECT_ID}" sql instances describe "${SQL_INSTANCE}" \
  --format='value(state)')"
[[ "${state}" == "RUNNABLE" ]] || die "Cloud SQL instance ${SQL_INSTANCE} state is ${state}"

log "Cloud SQL instance ${SQL_INSTANCE} is RUNNABLE"
