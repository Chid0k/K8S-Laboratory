$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
$manifests = Join-Path $K8sLabRoot 'manifests'

$files = Get-ChildItem $manifests -Filter '*.yaml' |
    Where-Object { $_.Name -ne '19-loadgen-web.yaml' } |
    Sort-Object Name

foreach ($f in $files) {
    Write-Output "[apply] $($f.Name)"
    kubectl apply -f $f.FullName
    if ($LASTEXITCODE -ne 0) { Write-Error "apply failed: $($f.Name)"; exit 1 }
}

kubectl -n demo rollout status deploy/web --timeout 180s
kubectl -n demo rollout status statefulset/redis --timeout 180s
kubectl -n demo rollout status ds/node-agent --timeout 120s
kubectl -n demo wait --for=condition=complete job/db-migrate --timeout 120s
kubectl -n netpol-demo wait --for=condition=Ready pods --all --timeout 120s
kubectl -n demo wait --for=condition=Ready certificate/web-tls --timeout 120s
kubectl -n monitoring wait --for=condition=Ready certificate/grafana-tls --timeout 120s

Write-Output "[done] demo workloads and policies are ready"
kubectl get pods -n demo -o wide
kubectl get pods -n netpol-demo -o wide
