# Kind CSI snapshot prototype (Velero)

Local reproduce path for:

- Velero [#10266](https://github.com/velero-io/velero/issues/10266) — docs: how to run CSI e2e specs against a local Kind cluster
- Velero [#7507](https://github.com/velero-io/velero/issues/7507) — E2E: add CSI snapshot tests to Kind (LFX Term 3)

This is **not** the Kind CI change. Mentors asked applicants not to open implementation PRs against #7507.

## What it shows

1. Fresh Kind has no `VolumeSnapshot` APIs.
2. After external-snapshotter + `csi-driver-host-path`, snapshots work.
3. The VolumeSnapshotClass carries `velero.io/csi-volumesnapshot-class: "true"`.
4. PVC → VolumeSnapshot → restore PVC keeps the written data.

That last step is the same CSI restore path Velero uses under the hood.

Real run log: [RESULTS.md](RESULTS.md)

## Run

Needs Docker, `kind`, `kubectl`. On Windows, WSL is used only for `csi-driver-host-path`'s `deploy.sh` (Windows git turns that symlink into a regular file).

```powershell
.\run.ps1
```

Linux / WSL with `kind` + `kubectl` on PATH:

```bash
bash ./run.sh
```

Expected end:

```text
==> ok
snapshot: csi-demo/demo-snap ReadyToUse=true
restore:  csi-demo/demo-pvc-restored still has velero-csi-proto-ok
```

Teardown: `.\teardown.ps1` or `bash ./teardown.sh`

## Layout

```text
manifests/
  namespace.yaml
  storageclass.yaml              hostpath.csi.k8s.io (not Kind local-path)
  volumesnapshotclass.yaml       Velero CSI label
  app.yaml                       writes /data/marker.txt
  snapshot.yaml
  restore.yaml                   PVC dataSource = VolumeSnapshot
```

## Why Kind CI still has zero CSI coverage

`.github/workflows/e2e-test-kind.yaml` never installs this stack, and its Ginkgo matrix never selects `Snapshot` / `CSISnapshot` / `CSIDataMover`. Either gap alone is enough. Specs already live under `test/e2e/basic/backup-volume-info/`.
