#!/usr/bin/env bash
# Shared helpers for idempotent gcloud provisioning.
# Source this file from other scripts. Do not execute it directly.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "scripts/lib/common.sh is a library; source it from another script" >&2
  exit 1
fi

set -euo pipefail

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(cd "${LIB_DIR}/.." && pwd)"
ROOT_DIR="$(cd "${SCRIPTS_DIR}/.." && pwd)"

log() {
  printf '%s %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" "$*" >&2
}

die() {
  log "error: $*"
  exit 1
}

is_dry_run() {
  [[ "${DRY_RUN:-0}" == "1" || "${DRY_RUN:-}" == "true" ]]
}

# Print a command in dry-run mode; otherwise execute it.
run_cmd() {
  if is_dry_run; then
    printf '[dry-run]'
    printf ' %q' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

require_cmd() {
  local cmd="$1"
  if is_dry_run; then
    return 0
  fi
  command -v "${cmd}" >/dev/null 2>&1 || die "required command not found: ${cmd}"
}

# Load KEY=VALUE files without overriding variables already in the environment.
load_env_file() {
  local file="$1"
  [[ -f "${file}" ]] || return 0
  local line key value
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    [[ "${line}" == *=* ]] || die "invalid env line in ${file}: ${line}"
    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    value="${value#\"}"
    value="${value%\"}"
    value="${value#\'}"
    value="${value%\'}"
    if [[ -z "${!key:-}" ]]; then
      export "${key}=${value}"
    fi
  done < "${file}"
}

resolve_env_file() {
  if [[ -n "${ENV_FILE:-}" ]]; then
    printf '%s\n' "${ENV_FILE}"
    return 0
  fi
  if [[ -n "${ENVIRONMENT:-}" && -f "${ROOT_DIR}/environments/${ENVIRONMENT}.env" ]]; then
    printf '%s\n' "${ROOT_DIR}/environments/${ENVIRONMENT}.env"
    return 0
  fi
  if [[ -f "${ROOT_DIR}/.env" ]]; then
    printf '%s\n' "${ROOT_DIR}/.env"
    return 0
  fi
  printf '%s\n' ""
}

load_configuration() {
  local env_file
  env_file="$(resolve_env_file)"
  if [[ -n "${env_file}" ]]; then
    log "loading configuration from ${env_file}"
    load_env_file "${env_file}"
  fi

  : "${REGION:=us-central1}"
  : "${ENVIRONMENT:=dev}"
  : "${SERVICE_NAME:=hello}"
  : "${SQL_DATABASE_VERSION:=POSTGRES_16}"
  : "${SQL_TIER:=db-f1-micro}"
  : "${SQL_DISK_SIZE_GB:=10}"
  : "${SQL_AVAILABILITY_TYPE:=ZONAL}"
  : "${SQL_IP_MODE:=private}"
  : "${VPC_NAME:=hello-vpc}"
  : "${SUBNET_NAME:=hello-subnet}"
  : "${SUBNET_CIDR:=10.10.0.0/24}"
  : "${CONNECTOR_NAME:=hello-connector}"
  : "${CONNECTOR_CIDR:=10.8.0.0/28}"
  : "${VPC_EGRESS:=private-ranges-only}"
  : "${PUBSUB_ACK_DEADLINE_SECONDS:=30}"
  : "${PUBSUB_RETENTION_DAYS:=7}"
  : "${RUN_CPU:=1}"
  : "${RUN_MEMORY:=512Mi}"
  : "${RUN_MIN_INSTANCES:=0}"
  : "${RUN_MAX_INSTANCES:=3}"
  : "${RUN_CONCURRENCY:=80}"
  : "${RUN_TIMEOUT_SECONDS:=30}"
  : "${ARTIFACT_REPO:=hello-images}"
  : "${CONTAINER_IMAGE:=}"
  : "${DRY_RUN:=0}"

  # Filled by validate_configuration from scripts/python/naming.py.
  : "${RUN_SERVICE:=}"
  : "${RUN_JOB:=}"
  : "${SQL_INSTANCE:=}"
  : "${SQL_DATABASE:=}"
  : "${SQL_USER:=}"
  : "${TOPIC:=}"
  : "${SUBSCRIPTION:=}"
  : "${DEAD_LETTER_TOPIC:=}"
  : "${DB_PASSWORD_SECRET:=}"
  : "${DB_URL_SECRET:=}"
  : "${RUNTIME_SA_ID:=}"
  : "${JOB_SA_ID:=}"
  : "${BUILD_SA_ID:=}"

  export REGION ENVIRONMENT SERVICE_NAME SQL_DATABASE_VERSION SQL_TIER
  export SQL_DISK_SIZE_GB SQL_AVAILABILITY_TYPE SQL_IP_MODE
  export VPC_NAME SUBNET_NAME SUBNET_CIDR CONNECTOR_NAME CONNECTOR_CIDR VPC_EGRESS
  export PUBSUB_ACK_DEADLINE_SECONDS PUBSUB_RETENTION_DAYS
  export RUN_CPU RUN_MEMORY RUN_MIN_INSTANCES RUN_MAX_INSTANCES RUN_CONCURRENCY
  export RUN_TIMEOUT_SECONDS ARTIFACT_REPO CONTAINER_IMAGE DRY_RUN

  [[ -n "${PROJECT_ID:-}" ]] || die "PROJECT_ID is required"
  export PROJECT_ID
}

# Python validator catches naming limits before any gcloud call.
validate_configuration() {
  local env_file
  env_file="$(resolve_env_file)"
  local -a args=(python3 -m scripts.python.validate_config --print-names)
  if [[ -n "${env_file}" ]]; then
    args+=(--env-file "${env_file}")
  fi
  local names
  names="$(
    cd "${ROOT_DIR}"
    PYTHONPATH="${ROOT_DIR}" "${args[@]}"
  )" || die "configuration validation failed"

  local line key
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    key="${line%%=*}"
    export "${key}=${line#*=}"
  done <<< "${names}"

  RUNTIME_SA_EMAIL="${RUNTIME_SA_ID}@${PROJECT_ID}.iam.gserviceaccount.com"
  JOB_SA_EMAIL="${JOB_SA_ID}@${PROJECT_ID}.iam.gserviceaccount.com"
  BUILD_SA_EMAIL="${BUILD_SA_ID}@${PROJECT_ID}.iam.gserviceaccount.com"
  export RUNTIME_SA_EMAIL JOB_SA_EMAIL BUILD_SA_EMAIL

  ARTIFACT_REPO="${ARTIFACT_REPO:-${SERVICE_NAME}-images}"
  export ARTIFACT_REPO
}

gcloud_project() {
  run_cmd gcloud --project="${PROJECT_ID}" "$@"
}

# describe succeeds when the resource exists. Dry-run reports missing so the
# create path is printed.
resource_exists() {
  if is_dry_run; then
    printf '[dry-run] check exists:'
    printf ' %q' gcloud --project="${PROJECT_ID}" "$@"
    printf '\n'
    return 1
  fi
  gcloud --project="${PROJECT_ID}" "$@" >/dev/null 2>&1
}

ensure_service_account() {
  local account_id="$1"
  local display_name="$2"
  local email="${account_id}@${PROJECT_ID}.iam.gserviceaccount.com"
  if resource_exists iam service-accounts describe "${email}"; then
    log "service account ${email} already exists"
  else
    log "creating service account ${email}"
    gcloud_project iam service-accounts create "${account_id}" \
      --display-name="${display_name}"
  fi
}

# Project-level bindings are additive. Re-running with the same member and role
# is a no-op on the IAM policy.
ensure_project_iam() {
  local member="$1"
  local role="$2"
  log "ensuring project IAM ${role} for ${member}"
  gcloud_project projects add-iam-policy-binding "${PROJECT_ID}" \
    --member="${member}" \
    --role="${role}" \
    --condition=None \
    --quiet
}

sa_member() {
  printf 'serviceAccount:%s\n' "$1"
}
