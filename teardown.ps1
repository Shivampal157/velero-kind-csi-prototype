$ErrorActionPreference = "Stop"
$env:Path = "$env:USERPROFILE\go\bin;$env:Path"
$Cluster = if ($env:CLUSTER) { $env:CLUSTER } else { "velero-csi-proto" }
kind delete cluster --name $Cluster
