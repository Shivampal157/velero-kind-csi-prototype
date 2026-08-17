# Same prototype as run.sh, for this Windows + WSL setup.
# Kind/kubectl run on Windows. host-path deploy.sh runs in WSL because
# Windows git turns its deploy.sh symlink into a regular file.

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$env:Path = "$env:USERPROFILE\go\bin;$env:Path"
$Cluster = if ($env:CLUSTER) { $env:CLUSTER } else { "velero-csi-proto" }
$SnapVer = if ($env:SNAP_VER) { $env:SNAP_VER } else { "v8.2.0" }
$Ns = "csi-demo"
$Marker = "velero-csi-proto-ok"

function Log($msg) { Write-Host "`n==> $msg" }

function Need($name) {
  if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
    throw "missing $name"
  }
}

Need kind
Need kubectl

Log "create Kind cluster $Cluster"
$existing = kind get clusters 2>$null
if ($existing -notcontains $Cluster) {
  kind create cluster --name $Cluster
}
kubectl config use-context "kind-$Cluster" | Out-Null

Log "before: VolumeSnapshot CRDs should be missing"
cmd /c "kubectl get crd volumesnapshotclasses.snapshot.storage.k8s.io 1>nul 2>nul"
if ($LASTEXITCODE -eq 0) {
  Write-Host "CRDs already present (re-run)"
} else {
  Write-Host "no VolumeSnapshot CRDs (expected on a fresh Kind cluster)"
}

Log "install external-snapshotter $SnapVer"
$base = "https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/$SnapVer"
kubectl apply -f "$base/client/config/crd/snapshot.storage.k8s.io_volumesnapshotclasses.yaml"
kubectl apply -f "$base/client/config/crd/snapshot.storage.k8s.io_volumesnapshots.yaml"
kubectl apply -f "$base/client/config/crd/snapshot.storage.k8s.io_volumesnapshotcontents.yaml"
kubectl apply -f "$base/deploy/kubernetes/snapshot-controller/rbac-snapshot-controller.yaml"
kubectl apply -f "$base/deploy/kubernetes/snapshot-controller/setup-snapshot-controller.yaml"
kubectl -n kube-system rollout status deploy/snapshot-controller --timeout=120s

Log "install csi-driver-host-path (via WSL so deploy.sh symlink works)"
$kubeCopy = Join-Path $env:TEMP "kube-config-kind"
Copy-Item "$env:USERPROFILE\.kube\config" $kubeCopy -Force
$wslKube = "/mnt/" + $kubeCopy.Substring(0, 1).ToLower() + $kubeCopy.Substring(2).Replace("\", "/")
$wslScript = "/mnt/" + $Root.Substring(0, 1).ToLower() + $Root.Substring(2).Replace("\", "/") + "/deploy-hostpath-wsl.sh"
wsl -d Ubuntu -- bash -lc "sed -i 's/\r$//' '$wslScript' && bash '$wslScript' kind-$Cluster '$wslKube'"
if ($LASTEXITCODE -ne 0) { throw "host-path deploy failed" }
kubectl rollout status statefulset/csi-hostpathplugin --timeout=180s

Log "StorageClass + Velero VolumeSnapshotClass label"
kubectl apply -f "$Root\manifests\storageclass.yaml"
kubectl apply -f "$Root\manifests\volumesnapshotclass.yaml"
kubectl get volumesnapshotclass e2e-volume-snapshot-class --show-labels

Log "write marker onto a CSI PVC"
kubectl apply -f "$Root\manifests\namespace.yaml"
kubectl apply -f "$Root\manifests\app.yaml"
kubectl -n $Ns wait --for=condition=Ready pod/writer --timeout=120s
$got = kubectl -n $Ns exec writer -- cat /data/marker.txt
$got = $got.Trim()
if ($got -ne $Marker) { throw "writer marker mismatch: $got" }

Log "take VolumeSnapshot"
kubectl apply -f "$Root\manifests\snapshot.yaml"
$ready = "false"
for ($i = 0; $i -lt 30; $i++) {
  $ready = kubectl -n $Ns get volumesnapshot demo-snap -o jsonpath="{.status.readyToUse}" 2>$null
  if ($ready -eq "true") { break }
  Start-Sleep -Seconds 2
}
kubectl -n $Ns get volumesnapshot demo-snap
if ($ready -ne "true") { throw "snapshot did not become ReadyToUse" }

Log "delete original PVC, restore from snapshot"
kubectl -n $Ns delete pod writer --wait=true
kubectl -n $Ns delete pvc demo-pvc --wait=true
kubectl apply -f "$Root\manifests\restore.yaml"
# host-path may not mark the restored PVC Bound until the consumer pod starts
kubectl -n $Ns wait --for=condition=Ready pod/reader --timeout=180s
$restored = (kubectl -n $Ns exec reader -- cat /data/marker.txt).Trim()
Write-Host "restored marker: $restored"
if ($restored -ne $Marker) { throw "restore marker mismatch: $restored" }

Log "ok"
Write-Host ""
Write-Host "cluster: kind-$Cluster"
Write-Host "snapshot: $Ns/demo-snap ReadyToUse=true"
Write-Host "restore:  $Ns/demo-pvc-restored still has $Marker"
Write-Host ""
Write-Host "this is the local Kind CSI path from #10266."
Write-Host "Kind CI still does not install this stack or select CSISnapshot/CSIDataMover (#7507)."
Write-Host ""
Write-Host "teardown: .\teardown.ps1"
