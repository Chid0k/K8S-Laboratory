param(
    [Parameter(Mandatory = $true)][string]$Url,
    [string]$ResolveHost,
    [int]$ResolvePort = 443,
    [int]$MaxTime = 5
)
$null = . "$PSScriptRoot\env.ps1"
$ip = Get-LabHostIp
$curlArgs = @('-s', '-k', '--max-time', "$MaxTime")
if ($ResolveHost) {
    $curlArgs += @('--resolve', "${ResolveHost}:${ResolvePort}:${ip}")
}
$curlArgs += $Url
& curl.exe @curlArgs
