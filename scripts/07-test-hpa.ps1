$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"

Write-Output "[hpa] deploying load generator (manifests/19-loadgen-web.yaml)"
kubectl apply -f (Join-Path $K8sLabRoot 'manifests\19-loadgen-web.yaml') | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Error "apply loadgen failed"; exit 1 }
kubectl -n demo rollout status deploy/loadgen --timeout 120s | Out-Null

$scaledUp = $false
for ($i = 1; $i -le 16; $i++) {
    Start-Sleep -Seconds 15
    $hpa = (kubectl -n demo get hpa web --no-headers 2>$null | Out-String).Trim()
    $spec = (kubectl -n demo get deploy web -o jsonpath='{.spec.replicas}' 2>$null | Out-String).Trim()
    $ready = (kubectl -n demo get deploy web -o jsonpath='{.status.readyReplicas}' 2>$null | Out-String).Trim()
    Write-Output "[hpa-up t=$($i*15)s] $hpa | web replicas=$spec ready=$ready"
    if ($spec -match '^\d+$' -and [int]$spec -ge 4) { $scaledUp = $true; break }
}

Write-Output "[hpa] removing load generator"
kubectl -n demo delete deploy loadgen --ignore-not-found | Out-Null

$scaledDown = $false
for ($i = 1; $i -le 24; $i++) {
    Start-Sleep -Seconds 15
    $hpa = (kubectl -n demo get hpa web --no-headers 2>$null | Out-String).Trim()
    $spec = (kubectl -n demo get deploy web -o jsonpath='{.spec.replicas}' 2>$null | Out-String).Trim()
    $ready = (kubectl -n demo get deploy web -o jsonpath='{.status.readyReplicas}' 2>$null | Out-String).Trim()
    Write-Output "[hpa-down t=$($i*15)s] $hpa | web replicas=$spec ready=$ready"
    if ($spec -eq '2') { $scaledDown = $true; break }
}

if ($scaledUp -and $scaledDown) {
    Write-Output "[hpa] PASS: scaled up to >=4 and scaled back to 2"
    exit 0
}
Write-Output "[hpa] FAIL: scaledUp=$scaledUp scaledDown=$scaledDown"
exit 1
