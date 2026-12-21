# Cloud Build trigger setup

Connect the GitHub repository to Cloud Build once per project, then create
triggers that point at the YAML files in `cloudbuild/`. Use a regional
Cloud Build pool (`--region`) so the trigger, logs, and Artifact Registry
repository stay in the same region as Cloud Run.

These commands change GCP resources. Run them only when you intend to
provision. This repository's local checks do not run them.

## One-time GitHub connection

```bash
gcloud builds connections create github gcp-native-infra \
  --project="${PROJECT_ID}" \
  --region="${REGION}"

# Finish the browser authorization flow that the command prints, then:
gcloud builds repositories create gcp-native-infra \
  --project="${PROJECT_ID}" \
  --region="${REGION}" \
  --connection=gcp-native-infra \
  --remote-uri=https://github.com/eddieabasi/gcp-native-infra.git
```

Older projects may still use the 1st-gen GitHub app. In that case,
`gcloud builds triggers create github` with `--repo-owner` and `--repo-name`
is enough.

## Pull-request CI

Runs tests and builds the image. Does not push or deploy.

```bash
gcloud builds triggers create github \
  --project="${PROJECT_ID}" \
  --region="${REGION}" \
  --name=hello-ci \
  --repo-owner=eddieabasi \
  --repo-name=gcp-native-infra \
  --pull-request-pattern='^main$' \
  --build-config=cloudbuild/cloudbuild-ci.yaml
```

## Deploy to dev from main

Attach the least-privilege build service account created by
`scripts/provision-iam.sh`.

```bash
gcloud builds triggers create github \
  --project="${PROJECT_ID}" \
  --region="${REGION}" \
  --name=hello-deploy-dev \
  --repo-owner=eddieabasi \
  --repo-name=gcp-native-infra \
  --branch-pattern='^main$' \
  --build-config=cloudbuild/cloudbuild-deploy.yaml \
  --substitutions=_ENVIRONMENT=dev,_REGION="${REGION}" \
  --service-account="projects/${PROJECT_ID}/serviceAccounts/hello-build-dev@${PROJECT_ID}.iam.gserviceaccount.com"
```

Grant the Cloud Build service agent permission to impersonate that account
if the trigger create command asks for it:

```bash
PROJECT_NUMBER="$(gcloud projects describe "${PROJECT_ID}" --format='value(projectNumber)')"
gcloud iam service-accounts add-iam-policy-binding \
  "hello-build-dev@${PROJECT_ID}.iam.gserviceaccount.com" \
  --project="${PROJECT_ID}" \
  --member="serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-cloudbuild.iam.gserviceaccount.com" \
  --role="roles/iam.serviceAccountTokenCreator"
```

## Manual provision

```bash
gcloud builds triggers create manual \
  --project="${PROJECT_ID}" \
  --region="${REGION}" \
  --name=hello-provision-dev \
  --build-config=cloudbuild/cloudbuild-provision.yaml \
  --substitutions=_ENVIRONMENT=dev,_REGION="${REGION}"
```

The identity that runs provision needs bootstrap rights. See `docs/iam.md`.

## Staging and production promotion

Do not rebuild for promotion. Resolve the digest that already ran in the
source environment:

```bash
gcloud artifacts docker images describe \
  "${REGION}-docker.pkg.dev/${PROJECT_ID}/hello-images/hello:dev" \
  --project="${PROJECT_ID}" \
  --format='value(image_summary.digest)'
```

Then start the promote pipeline with `_IMAGE_DIGEST` set to
`${REGION}-docker.pkg.dev/${PROJECT_ID}/hello-images/hello@sha256:...`.

```bash
gcloud builds triggers create manual \
  --project="${PROJECT_ID}" \
  --region="${REGION}" \
  --name=hello-promote-staging \
  --build-config=cloudbuild/cloudbuild-promote.yaml \
  --substitutions=_SOURCE_ENVIRONMENT=dev,_ENVIRONMENT=staging,_REGION="${REGION}"
```

Require a manual approval on the production trigger. Cloud Build supports
approval on triggers created in the console or with `--require-approval`
where the installed gcloud version provides that flag.
