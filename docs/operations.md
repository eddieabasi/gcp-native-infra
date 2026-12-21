# Operations

## Authenticate without keys

```bash
gcloud auth login
gcloud auth application-default login
gcloud config set project "${PROJECT_ID}"
gcloud auth list
```

Confirm the active account is a user or a workforce identity. Do not place
a JSON key in the repository or in Cloud Build.

## First provision

```bash
cp env.example .env
# edit PROJECT_ID and any sizing values
set -a
source .env
set +a

./scripts/provision-all.sh
```

`provision-all.sh` enables APIs, then creates network, IAM, Artifact
Registry, secrets, Cloud SQL, and Pub/Sub resources. Cloud Run deploy runs
only when `CONTAINER_IMAGE` is set.

Build and push the sample image, then deploy:

```bash
gcloud auth configure-docker "${REGION}-docker.pkg.dev"
IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/hello-images/hello:manual"
docker build -t "${IMAGE}" ./sample-service
docker push "${IMAGE}"
CONTAINER_IMAGE="${IMAGE}" ./scripts/deploy-service.sh
./scripts/validate.sh
```

## Re-run behavior

Every provisioning script describes the target resource first. If the
resource exists, the script logs that fact and applies only the updates
that are safe to repeat (Cloud SQL tier and disk, Pub/Sub ack deadline,
Cloud Run revision). Secret payloads are left unchanged when an enabled
version already exists.

## Dry run

```bash
DRY_RUN=1 PROJECT_ID=example-project ENVIRONMENT=dev ./scripts/provision-all.sh
```

Dry run prints the gcloud commands and skips live API calls. It still
validates local configuration.

## Verify resources

```bash
./scripts/validate.sh

gcloud run services describe "hello-${ENVIRONMENT}" --region="${REGION}"
gcloud run jobs describe "hello-${ENVIRONMENT}-job" --region="${REGION}"
gcloud sql instances describe "hello-${ENVIRONMENT}-pg"
gcloud pubsub topics describe "hello-${ENVIRONMENT}-events"
gcloud secrets describe "hello-${ENVIRONMENT}-db-password"
```

Call the authenticated hello service:

```bash
URL="$(gcloud run services describe "hello-${ENVIRONMENT}" --region="${REGION}" --format='value(status.url)')"
curl -H "Authorization: Bearer $(gcloud auth print-identity-token)" "${URL}/healthz"
```

## Promote

Copy `environments/staging.env.example` to `environments/staging.env`, set
`PROJECT_ID`, then:

```bash
SOURCE_ENVIRONMENT=dev ENVIRONMENT=staging \
  CONTAINER_IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/hello-images/hello@sha256:DIGEST" \
  ./scripts/promote.sh
```

Repeat with `ENVIRONMENT=prod` after staging checks pass.

## Teardown

```bash
CONFIRM=destroy-dev ENVIRONMENT=dev ./scripts/teardown.sh
```

The script deletes the Cloud Run service and job, Pub/Sub subscription and
topics, Cloud SQL instance, and environment secrets. It keeps the shared
VPC, connector, Artifact Registry repository, and service accounts so
another environment in the same project stays intact.
