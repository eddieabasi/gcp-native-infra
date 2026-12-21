#!/usr/bin/env bash
# Convenience wrapper used by operators and by Cloud Build after an image push.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=provision-cloudrun.sh
# The Cloud Run script already validates configuration and deploys.
exec "${SCRIPT_DIR}/provision-cloudrun.sh" "$@"
