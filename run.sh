#!/usr/bin/env bash
# Small local prototype for Velero issue #10266 / LFX #7507.
# Proves CSI snapshots work on Kind: PVC -> VolumeSnapshot -> restore PVC.
# This is NOT the Kind CI change. Do not open a PR against #7507 from here.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
CLUSTER="${CLUSTER:-velero-csi-proto}"
SNAP_VER="${SNAP_VER:-v8.2.0}"
NS=csi-demo
MARKER=velero-csi-proto-ok

log() { printf '\n==> %s\n' "$*"; }

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing $1" >&2
    exit 1
  }
}

need kind
need kubectl
need git

log "create Kind cluster ${CLUSTER}"
if ! kind get clusters | grep -qx "${CLUSTER}"; then
  kind create cluster --name "${CLUSTER}"
fi
kubectl config use-context "kind-${CLUSTER}" >/dev/null

log "before: VolumeSnapshot CRDs should be missing"
if kubectl get crd volumesnapshotclasses.snapshot.storage.k8s.io >/dev/null 2>&1; then
  echo "CRDs already present (re-run)"
else
  echo "no VolumeSnapshot CRDs (expected on a fresh Kind cluster)"
fi

log "install external-snapshotter ${SNAP_VER}"
base="https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/${SNAP_VER}"
kubectl apply -f "${base}/client/config/crd/snapshot.storage.k8s.io_volumesnapshotclasses.yaml"
kubectl apply -f "${base}/client/config/crd/snapshot.storage.k8s.io_volumesnapshots.yaml"
kubectl apply -f "${base}/client/config/crd/snapshot.storage.k8s.io_volumesnapshotcontents.yaml"
kubectl apply -f "${base}/deploy/kubernetes/snapshot-controller/rbac-snapshot-controller.yaml"
kubectl apply -f "${base}/deploy/kubernetes/snapshot-controller/setup-snapshot-controller.yaml"
kubectl -n kube-system rollout status deploy/snapshot-controller --timeout=120s

log "install csi-driver-host-path"
hp=/tmp/csi-driver-host-path
if [ ! -d "${hp}/.git" ]; then
  rm -rf "${hp}"
  git clone --depth 1 https://github.com/kubernetes-csi/csi-driver-host-path.git "${hp}"
fi
# kubernetes-latest is a symlink; follow it so this also works if the clone
# landed on a Windows filesystem.
deploy_dir="$(cd "${hp}/deploy/kubernetes-latest" && pwd -P)"
(cd "${deploy_dir}" && bash ./deploy.sh)
kubectl rollout status statefulset/csi-hostpathplugin --timeout=180s

log "StorageClass + Velero VolumeSnapshotClass label"
kubectl apply -f "${ROOT}/manifests/storageclass.yaml"
kubectl apply -f "${ROOT}/manifests/volumesnapshotclass.yaml"
kubectl get volumesnapshotclass e2e-volume-snapshot-class --show-labels

log "write marker onto a CSI PVC"
kubectl apply -f "${ROOT}/manifests/namespace.yaml"
kubectl apply -f "${ROOT}/manifests/app.yaml"
kubectl -n "${NS}" wait --for=condition=Ready pod/writer --timeout=120s
kubectl -n "${NS}" exec writer -- cat /data/marker.txt | grep -qx "${MARKER}"

log "take VolumeSnapshot"
kubectl apply -f "${ROOT}/manifests/snapshot.yaml"
for i in $(seq 1 30); do
  ready="$(kubectl -n "${NS}" get volumesnapshot demo-snap -o jsonpath='{.status.readyToUse}' 2>/dev/null || true)"
  if [ "${ready}" = "true" ]; then
    break
  fi
  sleep 2
done
kubectl -n "${NS}" get volumesnapshot demo-snap
ready="$(kubectl -n "${NS}" get volumesnapshot demo-snap -o jsonpath='{.status.readyToUse}')"
if [ "${ready}" != "true" ]; then
  echo "snapshot did not become ReadyToUse" >&2
  exit 1
fi

log "delete original PVC, restore from snapshot"
kubectl -n "${NS}" delete pod writer --wait=true
kubectl -n "${NS}" delete pvc demo-pvc --wait=true
kubectl apply -f "${ROOT}/manifests/restore.yaml"
# host-path may not mark the restored PVC Bound until the consumer pod starts
kubectl -n "${NS}" wait --for=condition=Ready pod/reader --timeout=180s
got="$(kubectl -n "${NS}" exec reader -- cat /data/marker.txt)"
echo "restored marker: ${got}"
echo "${got}" | grep -qx "${MARKER}"

log "ok"
echo
echo "cluster: kind-${CLUSTER}"
echo "snapshot: ${NS}/demo-snap ReadyToUse=true"
echo "restore:  ${NS}/demo-pvc-restored still has ${MARKER}"
echo
echo "this is the local Kind CSI path from #10266."
echo "Kind CI still does not install this stack or select CSISnapshot/CSIDataMover (#7507)."
echo
echo "teardown: CLUSTER=${CLUSTER} ${ROOT}/teardown.sh"
