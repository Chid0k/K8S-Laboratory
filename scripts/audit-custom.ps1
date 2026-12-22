# Custom audit standard "LAB-STD" for workloads (Deployment, DaemonSet, StatefulSet).
# Reads live objects with kubectl and evaluates rules defined below.
# Usage:
#   .\scripts\audit-custom.ps1                      # all namespaces except system ones
#   .\scripts\audit-custom.ps1 -Namespaces demo,ctf-lab
param(
    [string[]]$Namespaces = @()
)
. "$PSScriptRoot\env.ps1" | Out-Null

$systemNs = @('kube-system', 'kube-public', 'kube-node-lease', 'local-path-storage')
$json = kubectl get deploy,daemonset,statefulset -A -o json | ConvertFrom-Json

function Get-Prop($obj, [string]$name) {
    if ($null -eq $obj) { return $null }
    $p = $obj.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}

# ---- Rules: each returns $true (PASS) or $false (FAIL) for a workload ----
$rules = [ordered]@{
    'LAB-01 requests+limits set (cpu, memory)' = {
        param($w, $pod)
        foreach ($c in @($pod.containers)) {
            $r = Get-Prop $c 'resources'
            $req = Get-Prop $r 'requests'; $lim = Get-Prop $r 'limits'
            if (-not ((Get-Prop $req 'cpu') -and (Get-Prop $req 'memory') -and (Get-Prop $lim 'cpu') -and (Get-Prop $lim 'memory'))) { return $false }
        }
        return $true
    }
    'LAB-02 no privileged container' = {
        param($w, $pod)
        foreach ($c in @($pod.containers)) {
            $sc = Get-Prop $c 'securityContext'
            if ((Get-Prop $sc 'privileged') -eq $true) { return $false }
        }
        return $true
    }
    'LAB-03 runAsNonRoot = true' = {
        param($w, $pod)
        $psc = Get-Prop $pod 'securityContext'
        if ((Get-Prop $psc 'runAsNonRoot') -eq $true) { return $true }
        foreach ($c in @($pod.containers)) {
            $sc = Get-Prop $c 'securityContext'
            if ((Get-Prop $sc 'runAsNonRoot') -ne $true) { return $false }
        }
        return $true
    }
    'LAB-04 SA token not auto-mounted (unless label allow-sa-token=true)' = {
        param($w, $pod)
        $allow = (Get-Prop (Get-Prop $w.metadata 'labels') 'allow-sa-token') -eq 'true'
        $auto = Get-Prop $pod 'automountServiceAccountToken'
        if ($allow) { return $true }
        return ($auto -eq $false)   # absent (= true by default) or true -> FAIL
    }
    'LAB-05 image has explicit tag (not latest)' = {
        param($w, $pod)
        foreach ($c in @($pod.containers)) {
            $img = [string]$c.image
            $name = $img.Split('@')[0]
            $last = $name.Substring($name.LastIndexOf('/') + 1)
            if ($last -notmatch ':') { return $false }
            if ($last -match ':latest$') { return $false }
        }
        return $true
    }
    'LAB-06 no hostNetwork / hostPID / hostIPC' = {
        param($w, $pod)
        return (-not ((Get-Prop $pod 'hostNetwork') -eq $true -or (Get-Prop $pod 'hostPID') -eq $true -or (Get-Prop $pod 'hostIPC') -eq $true))
    }
}

$results = @()
foreach ($w in @($json.items)) {
    $ns = $w.metadata.namespace
    if ($Namespaces.Count -gt 0 -and ($Namespaces -notcontains $ns)) { continue }
    if ($Namespaces.Count -eq 0 -and ($systemNs -contains $ns)) { continue }
    $pod = $w.spec.template.spec
    $wid = "$ns/$($w.kind)/$($w.metadata.name)"
    foreach ($ruleName in $rules.Keys) {
        $pass = & $rules[$ruleName] $w $pod
        $results += [pscustomobject]@{
            Workload = $wid
            Rule     = $ruleName
            Result   = if ($pass) { 'PASS' } else { 'FAIL' }
        }
    }
}

$results | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Output
$fail = @($results | Where-Object { $_.Result -eq 'FAIL' }).Count
$pass = @($results | Where-Object { $_.Result -eq 'PASS' }).Count
Write-Output "SUMMARY: $pass PASS, $fail FAIL (standard LAB-STD, $($rules.Count) rules)"
if ($fail -gt 0) { exit 1 } else { exit 0 }
