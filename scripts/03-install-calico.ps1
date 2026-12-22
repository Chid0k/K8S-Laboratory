$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
$calico = Join-Path $K8sLabRoot 'addons\calico.yaml'

if (-not (Test-Path $calico)) {
    New-Item -ItemType Directory -Force -Path (Split-Path $calico) | Out-Null
    Write-Output "[calico] downloading manifest v3.33.1"
    Invoke-WebRequest -Uri "https://raw.githubusercontent.com/projectcalico/calico/v3.33.1/manifests/calico.yaml" -OutFile $calico -UseBasicParsing
}

Write-Output "[calico] applying manifest"
kubectl apply -f $calico
if ($LASTEXITCODE -ne 0) { Write-Error "kubectl apply calico failed"; exit 1 }

kubectl -n kube-system rollout status ds/calico-node --timeout 240s
kubectl -n kube-system rollout status deploy/calico-kube-controllers --timeout 180s
kubectl wait --for=condition=Ready nodes --all --timeout 180s
kubectl get nodes -o wide
Write-Output "[calico] done"
