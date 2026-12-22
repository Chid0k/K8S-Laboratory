$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\env.ps1"
$Bin = Join-Path $K8sLabRoot 'bin'
New-Item -ItemType Directory -Force -Path $Bin | Out-Null

$KindVersion = 'v0.33.0'
$HelmVersion = 'v3.22.2'
$KubectlVersion = 'v1.37.0'

if (-not (Test-Path (Join-Path $Bin 'kind.exe'))) {
    Write-Host "[tools] downloading kind $KindVersion"
    Invoke-WebRequest -Uri "https://github.com/kubernetes-sigs/kind/releases/download/$KindVersion/kind-windows-amd64" -OutFile (Join-Path $Bin 'kind.exe') -UseBasicParsing
} else {
    Write-Host "[tools] kind.exe already present"
}

if (-not (Test-Path (Join-Path $Bin 'helm.exe'))) {
    Write-Host "[tools] downloading helm $HelmVersion"
    $zip = Join-Path $Bin 'helm.zip'
    $tmp = Join-Path $Bin 'helm-tmp'
    Invoke-WebRequest -Uri "https://get.helm.sh/helm-$HelmVersion-windows-amd64.zip" -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    Copy-Item (Join-Path $tmp 'windows-amd64\helm.exe') (Join-Path $Bin 'helm.exe') -Force
    Remove-Item $zip, $tmp -Recurse -Force
} else {
    Write-Host "[tools] helm.exe already present"
}

if (-not (Test-Path (Join-Path $Bin 'kubectl.exe'))) {
    Write-Output "[tools] downloading kubectl $KubectlVersion"
    Invoke-WebRequest -Uri "https://dl.k8s.io/release/$KubectlVersion/bin/windows/amd64/kubectl.exe" -OutFile (Join-Path $Bin 'kubectl.exe') -UseBasicParsing
} else {
    Write-Output "[tools] kubectl.exe already present"
}

& (Join-Path $Bin 'kind.exe') version
& (Join-Path $Bin 'helm.exe') version --short
& (Join-Path $Bin 'kubectl.exe') version --client
