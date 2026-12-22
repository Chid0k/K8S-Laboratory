# Triển khai bộ CTF vào namespace ctf-lab (chỉ trong cụm lab k8s-lab).
. "$PSScriptRoot\env.ps1"
$ctfDir = Join-Path (Split-Path $PSScriptRoot -Parent) "ctf"
kubectl apply -f (Join-Path $ctfDir "00-namespace.yaml")
kubectl apply -f (Join-Path $ctfDir "10-portal.yaml")
kubectl apply -f (Join-Path $ctfDir "20-diag.yaml")
kubectl apply -f (Join-Path $ctfDir "30-vault.yaml")
kubectl -n ctf-lab rollout status deploy/portal --timeout 120s
kubectl -n ctf-lab rollout status deploy/diag --timeout 120s
Write-Output "[ctf] Deployed. See docs/18-bai-18-ctf.md to start."
