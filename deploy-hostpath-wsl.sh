#!/usr/bin/env bash
# Called from Windows run.ps1. Clone + deploy host-path inside WSL so
# kubernetes-latest/deploy.sh stays a real symlink.
set -euo pipefail

CONTEXT="${1:?kind context name}"
KUBECONFIG_SRC="${2:-/mnt/c/kube-config-kind}"

mkdir -p "${HOME}/.kube"
cp "${KUBECONFIG_SRC}" "${HOME}/.kube/config"

if ! command -v kubectl >/dev/null 2>&1; then
  curl -fsSLO https://dl.k8s.io/release/v1.32.2/bin/linux/amd64/kubectl
  chmod +x kubectl
  mkdir -p "${HOME}/.local/bin"
  mv kubectl "${HOME}/.local/bin/"
  export PATH="${HOME}/.local/bin:${PATH}"
fi

kubectl config use-context "${CONTEXT}"
rm -rf /tmp/csi-driver-host-path
git clone --depth 1 https://github.com/kubernetes-csi/csi-driver-host-path.git /tmp/csi-driver-host-path
cd /tmp/csi-driver-host-path/deploy/kubernetes-latest
bash ./deploy.sh
