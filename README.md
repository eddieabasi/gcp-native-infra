# GCP-Native Infrastructure and Pipeline Management

Idempotent GCP provisioning with the gcloud CLI, Cloud Build pipelines, and
a sample FastAPI service for Cloud Run. The repository uses no Terraform
and no long-lived service-account keys.

This tree is the implementation of a reusable operations kit: scripts,
pipeline definitions, least-privilege IAM, and the commands to verify or
tear the stack down.

## What this provisions

- Cloud SQL for PostgreSQL
- Pub/Sub topic, dead-letter topic, and pull subscription
- Secret Manager secrets for the database password and connection URL
- Artifact Registry Docker repository
- Custom VPC, private services access, and a Serverless VPC Access connector
- Cloud Run service and Cloud Run job
- Dedicated runtime, job, and Cloud Build service accounts

Environment names are `dev`, `staging`, and `prod`. Resource names are
derived from `SERVICE_NAME` and `ENVIRONMENT` (for example `hello-dev`).

## Prerequisites

- Google Cloud SDK (`gcloud`) with the Cloud Run, Cloud SQL, and Artifact
  Registry components
- Docker, when you build the sample image on a workstation
- Python 3.12, `pytest`, and `shellcheck` for local checks
- A GCP project where you can enable APIs and create the resources above
- Permission to impersonate or attach the service accounts in `docs/iam.md`

Local checks in this repository do not call GCP. Provisioning commands do.

## Authenticate

```bash
gcloud auth login
gcloud auth application-default login
gcloud config set project YOUR_PROJECT_ID
```

Use user or workforce credentials. Do not create or commit JSON keys.
Cloud Build triggers should run as `hello-build-<env>@PROJECT_ID.iam.gserviceaccount.com`.

## Configure an environment

```bash
cp env.example .env
```

Set `PROJECT_ID`. Copy `environments/dev.env.example` to
`environments/dev.env` when you want per-environment sizing. Already
exported variables override file values. Keep `.env` and
`environments/*.env` out of git.

Validate names and required keys without calling GCP:

```bash
PYTHONPATH=. PROJECT_ID=YOUR_PROJECT_ID ENVIRONMENT=dev SERVICE_NAME=hello \
  python3 -m scripts.python.validate_config --print-names
```

## Provision

```bash
chmod +x scripts/*.sh
set -a && source .env && set +a
./scripts/provision-all.sh
```

Useful single-purpose scripts:

| Script | Role |
| --- | --- |
| `scripts/enable-apis.sh` | Enable required Google APIs |
| `scripts/provision-network.sh` | VPC, subnet, peering, connector |
| `scripts/provision-iam.sh` | Service accounts and project roles |
| `scripts/provision-artifact-registry.sh` | Docker repository and image IAM |
| `scripts/provision-secrets.sh` | Secrets and accessor bindings |
| `scripts/provision-cloudsql.sh` | PostgreSQL instance, database, user |
| `scripts/provision-pubsub.sh` | Topics, subscription, Pub/Sub IAM |
| `scripts/provision-cloudrun.sh` | Deploy service and job when `CONTAINER_IMAGE` is set |
| `scripts/provision-all.sh` | Run the scripts above in order |
| `scripts/validate.sh` | Read-only existence and health checks |
| `scripts/promote.sh` | Deploy an existing image digest to another environment |
| `scripts/teardown.sh` | Delete environment-scoped resources |

Preview commands without applying them:

```bash
DRY_RUN=1 ./scripts/provision-all.sh
```

Each script is safe to re-run. Existing resources are described and left
in place; selected settings are patched. Database passwords are generated
only when the secret has no enabled version.

## Sample service

`sample-service/` is a FastAPI app with `/`, `/healthz`, and `/readyz`.
The Cloud Run job uses the same image and runs `python -m app.job`.

```bash
python3 -m pip install -r sample-service/requirements-dev.txt
PYTHONPATH=sample-service python3 -m pytest sample-service/tests
```

## Cloud Build pipelines

| File | Stages |
| --- | --- |
| `cloudbuild/cloudbuild-ci.yaml` | Config check, unit tests, Docker build |
| `cloudbuild/cloudbuild-deploy.yaml` | Test, build, push, deploy, `/healthz` smoke check |
| `cloudbuild/cloudbuild-provision.yaml` | Idempotent `provision-all.sh` and `validate.sh` |
| `cloudbuild/cloudbuild-promote.yaml` | Deploy an existing digest to staging or prod |
| `cloudbuild/cloudbuild.yaml` | Multi-stage test, build, push, provision, deploy, smoke |

Trigger commands, GitHub connection, and promotion are in
`docs/triggers.md`. Pipelines authenticate as the attached Cloud Build
service account. They do not download keys.

## Environment promotion

1. Merge to `main` so the deploy trigger publishes `hello-dev`.
2. Record the image digest from Artifact Registry.
3. Run `scripts/promote.sh` or `cloudbuild/cloudbuild-promote.yaml` with
   that digest for `staging`, then for `prod`.

Staging and production sizing examples live in `environments/`.

## Verify

```bash
./scripts/validate.sh
```

`docs/operations.md` lists the matching `gcloud describe` commands and the
authenticated `curl` to `/healthz`.

## Teardown

```bash
CONFIRM=destroy-dev ./scripts/teardown.sh
```

Shared network, Artifact Registry, and service accounts stay in place.
Remove those only after the last environment is gone.

## Security notes

- IAM roles and resource bindings: `docs/iam.md`
- VPC connector and egress: `docs/vpc-egress.md`
- Secret payloads stay in Secret Manager and are mounted into Cloud Run
  with `--set-secrets`
- Cloud Run is deployed with `--no-allow-unauthenticated`
- GitHub Actions runs `scripts/check-local.sh` only; it does not call GCP

## Local checks

```bash
python3 -m pip install -r sample-service/requirements-dev.txt pytest
bash scripts/check-local.sh
```

The check script runs `bash -n`, ShellCheck, Python compile, config
validation, a dry-run of provisioning and teardown, and unit tests.
