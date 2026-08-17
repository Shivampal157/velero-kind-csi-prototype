# Local run (17 Aug 2026)

This is the smoke-test result from a real Kind cluster, not a mocked log.

Cluster: `kind-velero-csi-proto` (kindest/node v1.32.2)

## Before

Fresh Kind has no VolumeSnapshot APIs:

```text
no VolumeSnapshot CRDs (expected on a fresh Kind cluster)
```

Applying a VolumeSnapshotClass at this point fails with `no matches for kind "VolumeSnapshotClass"`.

## After

Installed:

- external-snapshotter `v8.2.0` CRDs + snapshot-controller
- `csi-driver-host-path` (deployed from WSL so `deploy.sh` stays a real symlink)
- StorageClass `csi-hostpath-sc` (`hostpath.csi.k8s.io`)
- VolumeSnapshotClass `e2e-volume-snapshot-class` with `velero.io/csi-volumesnapshot-class=true`

Then:

1. Wrote `velero-csi-proto-ok` onto a CSI PVC
2. Took a VolumeSnapshot
3. Deleted the original pod + PVC
4. Restored a new PVC from the snapshot (`dataSource: VolumeSnapshot`)
5. Read the marker back

```text
NAME        READYTOUSE   SOURCEPVC   RESTORESIZE   SNAPSHOTCLASS
demo-snap   true         demo-pvc    1Gi           e2e-volume-snapshot-class

restored marker: velero-csi-proto-ok

==> ok
cluster: kind-velero-csi-proto
snapshot: csi-demo/demo-snap ReadyToUse=true
restore:  csi-demo/demo-pvc-restored still has velero-csi-proto-ok
```

## What this is / is not

This proves the **cluster-side** gap from [#7507](https://github.com/velero-io/velero/issues/7507): Kind can take and restore CSI snapshots once the stack is installed.

It does **not** run Velero itself, MinIO, or the Ginkgo suite. Full `CSISnapshot` / `CSIDataMover` e2e still needs `FEATURES=EnableCSI` and a Kind CI matrix entry. That is the LFX term work, not this prototype.
