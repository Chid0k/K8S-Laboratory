# Read-only recon collector for the k8s-lab cluster.
# Queries the API server only (no network scanning). Writes one file per group.
# Secret VALUES are never read: only names and types are collected.
# Usage: .\scripts\recon-collect.ps1 [-OutDir <folder>]
param(
    [string]$OutDir = (Join-Path (Split-Path $PSScriptRoot -Parent) "recon-reports")
)
. "$PSScriptRoot\env.ps1" | Out-Null
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$server = (kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')

function Save-Group([string]$name, [scriptblock]$body) {
    $file = Join-Path $OutDir "$stamp-$name.txt"
    $out = & $body 2>&1 | Out-String
    Set-Content -Path $file -Value $out -Encoding utf8
    Write-Output ("[recon] {0,-28} -> {1}" -f $name, (Split-Path $file -Leaf))
}

# 1. Unauthenticated: anonymous HTTP status per endpoint
Save-Group "1-unauth-endpoints" {
    foreach ($p in '/version', '/healthz', '/livez', '/readyz', '/api', '/apis', '/openapi/v2') {
        $code = curl.exe -sk -m 5 -o NUL -w "%{http_code}" "$server$p"
        "{0,-14} {1}" -f $p, $code
    }
}

# 2. Authenticated identity
Save-Group "2-identity" {
    kubectl auth whoami
    kubectl auth can-i --list
}

# 3. Nodes
Save-Group "3-nodes" {
    kubectl get nodes -o custom-columns=NAME:.metadata.name,VER:.status.nodeInfo.kubeletVersion,IP:.status.addresses[0].address,RUNTIME:.status.nodeInfo.containerRuntimeVersion
}

# 4. Namespaces and workloads
Save-Group "4-namespaces-workloads" {
    kubectl get ns
    kubectl get deploy,statefulset,daemonset -A
}

# 5. Services (exposure)
Save-Group "5-services" {
    kubectl get svc -A --no-headers -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,TYPE:.spec.type,PORTS:.spec.ports[*].port
}

# 6. Secrets: names and types only
Save-Group "6-secret-names" {
    kubectl get secrets -A --no-headers -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,TYPE:.type
}

# 7. ServiceAccount usage and token automount
Save-Group "7-serviceaccounts" {
    kubectl get pods -A -o custom-columns=NS:.metadata.namespace,POD:.metadata.name,SA:.spec.serviceAccountName,AUTOMOUNT:.spec.automountServiceAccountToken
}

# 8. Who has cluster-admin (ClusterRoleBindings)
Save-Group "8-cluster-admin-bindings" {
    kubectl get clusterrolebindings -o json | ConvertFrom-Json | ForEach-Object {
        foreach ($i in $_.items) {
            if ($i.roleRef.name -eq 'cluster-admin') {
                $subj = ($i.subjects | ForEach-Object { "$($_.kind)/$($_.namespace)/$($_.name)" }) -join ', '
                "{0,-40} {1}" -f $i.metadata.name, $subj
            }
        }
    }
}

# 9. RBAC rules that allow reading secrets (who-can-read-secrets, by Role)
Save-Group "9-roles-reading-secrets" {
    kubectl get roles,clusterroles -A -o json | ConvertFrom-Json | ForEach-Object {
        foreach ($r in $_.items) {
            foreach ($rule in @($r.rules)) {
                if (($rule.resources -contains 'secrets') -and (($rule.verbs -contains 'get') -or ($rule.verbs -contains 'list') -or ($rule.verbs -contains '*'))) {
                    $ns = if ($r.metadata.namespace) { $r.metadata.namespace } else { '(cluster)' }
                    "{0,-12} {1}  verbs={2}" -f $ns, $r.metadata.name, ($rule.verbs -join ',')
                }
            }
        }
    }
}

Write-Output "[recon] Done. Output folder: $OutDir"
Write-Output "[recon] Reports can reveal cluster layout. Keep them local; do not share."
