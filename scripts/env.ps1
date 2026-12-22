# Dot-source this file to work with the lab cluster:
#   . .\scripts\env.ps1
$K8sLabRoot = Split-Path -Parent $PSScriptRoot
$ProgressPreference = 'SilentlyContinue'
$env:HOME = $K8sLabRoot
$env:PATH = (Join-Path $K8sLabRoot 'bin') + ';' + $env:PATH
$env:KUBECONFIG = Join-Path $K8sLabRoot '.kube\config'
$env:HELM_CACHE_HOME = Join-Path $K8sLabRoot '.helm\cache'
$env:HELM_CONFIG_HOME = Join-Path $K8sLabRoot '.helm\config'
$env:HELM_DATA_HOME = Join-Path $K8sLabRoot '.helm\data'

function Get-LabHostIp {
    if ($env:K8S_LAB_HOST_IP) { return $env:K8S_LAB_HOST_IP }
    $candidates = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notmatch '^127\.' -and $_.IPAddress -notmatch '^169\.254\.' } |
        Select-Object -ExpandProperty IPAddress -Unique
    foreach ($ip in $candidates) {
        $client = New-Object System.Net.Sockets.TcpClient
        try {
            $iar = $client.BeginConnect($ip, 443, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(400)) {
                $client.EndConnect($iar)
                $client.Close()
                return $ip
            }
        } catch { }
        $client.Close()
    }
    return '127.0.0.1'
}

Write-Output "[env] lab=$K8sLabRoot"
Write-Output "[env] KUBECONFIG=$env:KUBECONFIG"
