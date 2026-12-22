param(
    [switch]$Recreate
)
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
$ClusterName = 'k8s-lab'
$Config = Join-Path $K8sLabRoot 'cluster\kind-config.yaml'

$clusters = (& kind get clusters 2>$null | Out-String)
if ($clusters -match "(?m)^$ClusterName$") {
    if (-not $Recreate) {
        Write-Host "[cluster] '$ClusterName' already exists. Use -Recreate to rebuild."
        exit 0
    }
    Write-Host "[cluster] deleting existing cluster '$ClusterName'"
    & kind delete cluster --name $ClusterName
}

Write-Host "[cluster] creating kind cluster '$ClusterName' (1 control-plane + 2 workers)"
& kind create cluster --name $ClusterName --config $Config --kubeconfig $env:KUBECONFIG
if ($LASTEXITCODE -ne 0) { Write-Error "kind create cluster failed with exit code $LASTEXITCODE"; exit 1 }

Write-Host "[cluster] done. kubeconfig: $env:KUBECONFIG"
& kubectl --kubeconfig $env:KUBECONFIG get nodes -o wide
Write-Host "[cluster] nodes stay NotReady until the CNI (Calico) is installed (next step)."
