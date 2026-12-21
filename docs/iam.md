# IAM and secret access

This stack uses dedicated service accounts and resource-level bindings. It
does not create or download service-account keys.

## Identities

| Account ID | Used by | Purpose |
| --- | --- | --- |
| `hello-run-<env>` | Cloud Run service | Serve HTTP, read app secrets, connect to Cloud SQL, publish events |
| `hello-job-<env>` | Cloud Run job | Run the one-shot task, read app secrets, pull the subscription |
| `hello-build-<env>` | Cloud Build deploy trigger | Push images, deploy Cloud Run, act as the runtime accounts |

Replace `hello` with `SERVICE_NAME`.

## Project roles

Runtime and job accounts receive:

- `roles/logging.logWriter`
- `roles/monitoring.metricWriter`
- `roles/cloudsql.client`

The build account receives:

- `roles/logging.logWriter`
- `roles/run.developer`
- `roles/cloudsql.viewer`

`roles/run.developer` can deploy services and jobs. It cannot change project
IAM. The build account also receives `roles/iam.serviceAccountUser` on the
runtime and job accounts only, so it can attach those identities at deploy
time.

## Resource-level roles

| Resource | Member | Role |
| --- | --- | --- |
| Secret `hello-<env>-db-password` | runtime and job SAs | `roles/secretmanager.secretAccessor` |
| Secret `hello-<env>-db-url` | runtime and job SAs | `roles/secretmanager.secretAccessor` |
| Topic `hello-<env>-events` | runtime SA | `roles/pubsub.publisher` |
| Subscription `hello-<env>-events-sub` | job SA | `roles/pubsub.subscriber` |
| Artifact Registry `hello-images` | build SA | `roles/artifactregistry.writer` |
| Artifact Registry `hello-images` | runtime and job SAs | `roles/artifactregistry.reader` |
| Cloud Run service `hello-<env>` | build SA | `roles/run.invoker` |

The Cloud Run service is deployed with `--no-allow-unauthenticated`. Grant
`roles/run.invoker` to any additional caller identity that should reach it.

## Secret Manager pattern

1. `scripts/provision-secrets.sh` creates the secret if it is missing.
2. If the database password secret has no enabled version, the script
   generates a password with `openssl rand` and pipes it to
   `gcloud secrets versions add --data-file=-`.
3. The password is never written to stdout, Cloud Build logs, or git.
4. Cloud Run mounts the latest version through `--set-secrets`.
5. Rotation: add a new secret version, update the Cloud SQL user password,
   then deploy a new revision so instances read `:latest` on start.

Cloud Build does not receive accessor on application secrets.

## No long-lived keys

- Operator workstations use `gcloud auth login` and
  `gcloud auth application-default login`.
- Cloud Build uses the trigger service account.
- GitHub Actions in this repository only run local syntax and unit tests.
  They do not authenticate to GCP.
- Do not create JSON keys for `hello-build-<env>` or the default Compute
  Engine service account.

## Provisioner rights

The first `provision-all.sh` run needs an operator or a dedicated provisioner
identity that can enable APIs and create networks, Cloud SQL, secrets, and
IAM bindings. The deploy account `hello-build-<env>` is intentionally too
narrow for that first bootstrap.
