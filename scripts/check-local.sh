#!/usr/bin/env bash
# Local checks that do not call GCP. Used by developers and GitHub Actions.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

echo "checking bash syntax"
while IFS= read -r -d '' script; do
  bash -n "${script}"
done < <(find scripts -type f -name '*.sh' -print0)

if command -v shellcheck >/dev/null 2>&1; then
  echo "running shellcheck"
  # SC1091: sourced files are present in-tree; follow them.
  # -P scripts lets ShellCheck follow `source=lib/common.sh` from scripts/*.sh.
  shellcheck -x -P scripts -S warning scripts/*.sh scripts/lib/*.sh
else
  echo "shellcheck not installed; skipped" >&2
fi

echo "compiling Python helpers and sample service"
python3 -m compileall -q scripts/python sample-service/app

echo "validating sample configuration names"
PYTHONPATH="${ROOT_DIR}" PROJECT_ID=example-project REGION=us-central1 \
  ENVIRONMENT=dev SERVICE_NAME=hello SQL_IP_MODE=private \
  python3 -m scripts.python.validate_config --print-names >/dev/null

echo "dry-running provisioning scripts"
export PROJECT_ID=example-project
export REGION=us-central1
export ENVIRONMENT=dev
export SERVICE_NAME=hello
export SQL_IP_MODE=private
export DRY_RUN=1
export CONTAINER_IMAGE="us-central1-docker.pkg.dev/example-project/hello-images/hello:dry-run"
./scripts/provision-all.sh >/tmp/gcp-native-infra-dry-run.log
CONFIRM=destroy-dev ./scripts/teardown.sh >/tmp/gcp-native-infra-teardown-dry-run.log
./scripts/validate.sh >/tmp/gcp-native-infra-validate-dry-run.log

echo "running unit tests"
python3 -m pytest -q tests sample-service/tests

echo "local checks passed"
