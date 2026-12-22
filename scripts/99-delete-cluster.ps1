$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
$ClusterName = 'k8s-lab'

Write-Output "[delete] deleting kind cluster '$ClusterName' (only this cluster is removed)"
& kind delete cluster --name $ClusterName
if ($LASTEXITCODE -ne 0) { Write-Error "kind delete cluster failed"; exit 1 }

if (Test-Path $env:KUBECONFIG) {
    Remove-Item $env:KUBECONFIG -Force
    Write-Output "[delete] removed $env:KUBECONFIG"
}
Write-Output "[delete] done. Run scripts\\02-create-cluster.ps1 to rebuild."
