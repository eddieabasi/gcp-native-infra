#!/usr/bin/env bash
# Create a custom VPC, subnet, optional private services access, and a
# Serverless VPC Access connector. Re-running describes existing resources
# and leaves them in place.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

ensure_vpc() {
  if resource_exists compute networks describe "${VPC_NAME}"; then
    log "VPC ${VPC_NAME} already exists"
  else
    log "creating custom VPC ${VPC_NAME}"
    gcloud_project compute networks create "${VPC_NAME}" \
      --subnet-mode=custom \
      --bgp-routing-mode=regional
  fi
}

ensure_subnet() {
  if resource_exists compute networks subnets describe "${SUBNET_NAME}" --region="${REGION}"; then
    log "subnet ${SUBNET_NAME} already exists"
  else
    log "creating subnet ${SUBNET_NAME} ${SUBNET_CIDR}"
    gcloud_project compute networks subnets create "${SUBNET_NAME}" \
      --network="${VPC_NAME}" \
      --region="${REGION}" \
      --range="${SUBNET_CIDR}" \
      --enable-private-ip-google-access
  fi
}

ensure_private_services_access() {
  # Cloud SQL private IP requires a reserved peering range and a
  # servicenetworking connection on the VPC.
  local range_name="${VPC_NAME}-sql-range"
  if resource_exists compute addresses describe "${range_name}" --global; then
    log "private services range ${range_name} already exists"
  else
    log "reserving private services range ${range_name}"
    gcloud_project compute addresses create "${range_name}" \
      --global \
      --purpose=VPC_PEERING \
      --prefix-length=16 \
      --network="${VPC_NAME}"
  fi

  if is_dry_run; then
    log "dry-run: would connect servicenetworking peering"
    run_cmd gcloud --project="${PROJECT_ID}" services vpc-peerings connect \
      --service=servicenetworking.googleapis.com \
      --ranges="${range_name}" \
      --network="${VPC_NAME}"
    return 0
  fi

  local peering
  peering="$(gcloud --project="${PROJECT_ID}" services vpc-peerings list \
    --network="${VPC_NAME}" \
    --format='value(service)')"
  if [[ "${peering}" == *servicenetworking.googleapis.com* ]]; then
    log "servicenetworking peering already connected on ${VPC_NAME}"
  else
    log "connecting servicenetworking peering on ${VPC_NAME}"
    gcloud --project="${PROJECT_ID}" services vpc-peerings connect \
      --service=servicenetworking.googleapis.com \
      --ranges="${range_name}" \
      --network="${VPC_NAME}"
  fi
}

ensure_connector() {
  if resource_exists compute networks vpc-access connectors describe "${CONNECTOR_NAME}" --region="${REGION}"; then
    log "VPC connector ${CONNECTOR_NAME} already exists"
  else
    log "creating VPC connector ${CONNECTOR_NAME}"
    # A dedicated /28 keeps connector addresses out of the workload subnet.
    gcloud_project compute networks vpc-access connectors create "${CONNECTOR_NAME}" \
      --region="${REGION}" \
      --network="${VPC_NAME}" \
      --range="${CONNECTOR_CIDR}" \
      --min-instances=2 \
      --max-instances=3
  fi
}

# Public Cloud SQL can use the Cloud SQL Auth proxy without a VPC. Private IP
# needs the connector so Cloud Run can reach RFC1918 addresses.
ensure_vpc
ensure_subnet

if [[ "${SQL_IP_MODE}" == "private" ]]; then
  ensure_private_services_access
  ensure_connector
else
  log "SQL_IP_MODE=public: skipping private services access and connector"
  log "Cloud Run can still attach Cloud SQL with --add-cloudsql-instances"
fi

if is_dry_run; then
  log "dry-run: skip network verification"
  exit 0
fi

gcloud --project="${PROJECT_ID}" compute networks describe "${VPC_NAME}" >/dev/null \
  || die "VPC ${VPC_NAME} is missing"

if [[ "${SQL_IP_MODE}" == "private" ]]; then
  gcloud --project="${PROJECT_ID}" compute networks vpc-access connectors describe \
    "${CONNECTOR_NAME}" --region="${REGION}" >/dev/null \
    || die "VPC connector ${CONNECTOR_NAME} is missing"
fi

log "network resources are in place"
