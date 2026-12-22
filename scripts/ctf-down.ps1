# Gỡ bộ CTF: xóa namespace ctf-lab (không ảnh hưởng namespace khác).
. "$PSScriptRoot\env.ps1"
kubectl delete namespace ctf-lab --ignore-not-found
Write-Output "[ctf] Namespace ctf-lab removed."
