# VPC egress and Cloud SQL connectivity

## Modes

`SQL_IP_MODE=private` is the default. The Cloud SQL instance has no public
IPv4 address. Cloud Run reaches it through:

1. A custom VPC and subnet with Private Google Access.
2. Private services access (`servicenetworking.googleapis.com`) for the
   Cloud SQL private IP.
3. A Serverless VPC Access connector on `CONNECTOR_CIDR`.
4. Cloud Run flags `--vpc-connector` and `--vpc-egress`.

`SQL_IP_MODE=public` assigns a public IPv4 address to Cloud SQL. Cloud Run
still uses the Cloud SQL Auth proxy through `--add-cloudsql-instances`. This
mode skips the connector. Use it only for a short lab, then move to private
IP.

## Egress setting

`VPC_EGRESS=private-ranges-only` sends RFC1918 destinations through the
connector. Traffic to public Google APIs, including Secret Manager and
Pub/Sub, stays on the Cloud Run default path.

`VPC_EGRESS=all-traffic` sends every outbound packet through the VPC. That
path needs Cloud NAT (or equivalent) on the subnet or public egress fails.
This repository does not create Cloud NAT. Add it before switching to
`all-traffic`.

## Connector sizing

The connector is created with `--min-instances=2` and `--max-instances=3`.
That is enough for the sample service. Raise the range if Cloud Run max
instances and concurrency produce more simultaneous private connections
than the connector can carry.

## Verification

After a real provision (not part of this repository's local checks):

```bash
gcloud compute networks describe "${VPC_NAME}" --project="${PROJECT_ID}"
gcloud compute networks vpc-access connectors describe "${CONNECTOR_NAME}" \
  --region="${REGION}" --project="${PROJECT_ID}"
gcloud sql instances describe "${SQL_INSTANCE}" --project="${PROJECT_ID}" \
  --format='value(ipAddresses[].type,ipAddresses[].ipAddress)'
gcloud run services describe "${SERVICE_NAME}-${ENVIRONMENT}" \
  --region="${REGION}" --project="${PROJECT_ID}" \
  --format='yaml(spec.template.metadata.annotations)'
```

The Cloud Run annotations should show the connector name and the egress
setting when `SQL_IP_MODE=private`.
