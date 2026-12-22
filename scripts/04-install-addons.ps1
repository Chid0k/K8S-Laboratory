$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
$helmDir = Join-Path $K8sLabRoot 'manifests\helm'

Write-Output "[addons] adding helm repositories"
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx 2>$null | Out-Null
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ 2>$null | Out-Null
helm repo add jetstack https://charts.jetstack.io 2>$null | Out-Null
helm repo add metallb https://metallb.github.io/metallb 2>$null | Out-Null
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>$null | Out-Null
helm repo update 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Error "helm repo update failed"; exit 1 }

function Install-Chart {
    param(
        [string]$Name,
        [string]$Chart,
        [string]$Namespace,
        [string]$Values = '',
        [switch]$CreateNamespace
    )
    $args = @('upgrade', '--install', $Name, $Chart, '-n', $Namespace, '--wait', '--timeout', '8m')
    if ($CreateNamespace) { $args += '--create-namespace' }
    if ($Values) { $args += @('-f', $Values) }
    Write-Output "[helm] installing $Name ($Chart) in namespace $Namespace"
    & helm @args
    if ($LASTEXITCODE -ne 0) {
        Write-Error "helm install failed for $Name"
        exit 1
    }
}

# metrics-server first so HPA can read metrics
Install-Chart -Name 'metrics-server' -Chart 'metrics-server/metrics-server' -Namespace 'kube-system' `
    -Values (Join-Path $helmDir 'metrics-server-values.yaml')

# cert-manager provides TLS certificates and CRDs
Install-Chart -Name 'cert-manager' -Chart 'jetstack/cert-manager' -Namespace 'cert-manager' `
    -Values (Join-Path $helmDir 'cert-manager-values.yaml') -CreateNamespace

# MetalLB provides LoadBalancer services (IP pool matches the kind Docker subnet)
Install-Chart -Name 'metallb' -Chart 'metallb/metallb' -Namespace 'metallb-system' -CreateNamespace
kubectl apply -f (Join-Path $helmDir 'metallb-ip-pool.yaml')
if ($LASTEXITCODE -ne 0) { Write-Error "apply metallb pool failed"; exit 1 }

# kube-prometheus-stack installs Prometheus Operator CRDs (ServiceMonitor, etc.)
Install-Chart -Name 'monitoring' -Chart 'prometheus-community/kube-prometheus-stack' -Namespace 'monitoring' `
    -Values (Join-Path $helmDir 'kube-prometheus-stack-values.yaml') -CreateNamespace

# ingress-nginx is installed after the ServiceMonitor CRD exists
Install-Chart -Name 'ingress-nginx' -Chart 'ingress-nginx/ingress-nginx' -Namespace 'ingress-nginx' `
    -Values (Join-Path $helmDir 'ingress-nginx-values.yaml') -CreateNamespace

Write-Output "[addons] done"
helm list -A
