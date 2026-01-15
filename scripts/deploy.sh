#!/usr/bin/env bash
# Render a production application's desired state. Argo CD applies it to the cluster.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

APP="${1:-model-dummy}"
VALUES="applications/${APP}/values.yaml"

if [[ ! -f "${VALUES}" ]]; then
  echo "Unknown application: ${APP}" >&2
  exit 1
fi

helm lint .
helm template "${APP}" . --namespace "${APP}" --values "${VALUES}"
echo
echo "Argo CD syncs production applications from main."
