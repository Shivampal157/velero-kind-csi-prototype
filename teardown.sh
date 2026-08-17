#!/usr/bin/env bash
set -euo pipefail
CLUSTER="${CLUSTER:-velero-csi-proto}"
kind delete cluster --name "${CLUSTER}" || true
