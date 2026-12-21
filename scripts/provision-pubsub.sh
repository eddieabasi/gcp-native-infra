#!/usr/bin/env bash
# Create Pub/Sub topics and a pull subscription. Existing resources are left
# in place; mutable subscription settings are updated on re-run.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

load_configuration
validate_configuration
require_cmd gcloud

ensure_topic() {
  local topic_name="$1"
  if resource_exists pubsub topics describe "${topic_name}"; then
    log "topic ${topic_name} already exists"
  else
    log "creating topic ${topic_name}"
    gcloud_project pubsub topics create "${topic_name}"
  fi
}

ensure_topic "${TOPIC}"
ensure_topic "${DEAD_LETTER_TOPIC}"

RETENTION="${PUBSUB_RETENTION_DAYS}d"

if resource_exists pubsub subscriptions describe "${SUBSCRIPTION}"; then
  log "subscription ${SUBSCRIPTION} already exists; updating ack deadline"
  gcloud_project pubsub subscriptions update "${SUBSCRIPTION}" \
    --ack-deadline="${PUBSUB_ACK_DEADLINE_SECONDS}"
else
  log "creating subscription ${SUBSCRIPTION}"
  gcloud_project pubsub subscriptions create "${SUBSCRIPTION}" \
    --topic="${TOPIC}" \
    --ack-deadline="${PUBSUB_ACK_DEADLINE_SECONDS}" \
    --message-retention-duration="${RETENTION}" \
    --dead-letter-topic="${DEAD_LETTER_TOPIC}" \
    --max-delivery-attempts=5
fi

# Runtime publishes events. The job identity pulls the subscription.
# Dead-letter topic publish rights are granted to the Pub/Sub service agent
# by Google when the dead-letter policy is attached; we still bind publisher
# on the primary topic to the runtime SA only.
log "granting topic publisher on ${TOPIC} to ${RUNTIME_SA_EMAIL}"
run_cmd gcloud pubsub topics add-iam-policy-binding "${TOPIC}" \
  --project="${PROJECT_ID}" \
  --member="$(sa_member "${RUNTIME_SA_EMAIL}")" \
  --role="roles/pubsub.publisher" \
  --quiet

log "granting subscription subscriber on ${SUBSCRIPTION} to ${JOB_SA_EMAIL}"
run_cmd gcloud pubsub subscriptions add-iam-policy-binding "${SUBSCRIPTION}" \
  --project="${PROJECT_ID}" \
  --member="$(sa_member "${JOB_SA_EMAIL}")" \
  --role="roles/pubsub.subscriber" \
  --quiet

if is_dry_run; then
  log "dry-run: skip Pub/Sub verification"
  exit 0
fi

gcloud --project="${PROJECT_ID}" pubsub topics describe "${TOPIC}" >/dev/null \
  || die "topic ${TOPIC} is missing"
gcloud --project="${PROJECT_ID}" pubsub subscriptions describe "${SUBSCRIPTION}" >/dev/null \
  || die "subscription ${SUBSCRIPTION} is missing"

log "Pub/Sub resources are in place"
