$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"

$script:Failures = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    if ($Ok) {
        Write-Output "[PASS] $Name"
    } else {
        Write-Output "[FAIL] $Name $Detail"
        $script:Failures++
    }
}

$hostIp = Get-LabHostIp
Write-Output "[verify] hostIp=$hostIp"

# --- Control plane and nodes ---
$health = (kubectl get --raw='/healthz' 2>$null | Out-String).Trim()
Check 'API server /healthz = ok' ($health -eq 'ok') "got '$health'"

$nodes = (kubectl get nodes -o json 2>$null | Out-String | ConvertFrom-Json)
$readyNodes = @($nodes.items | Where-Object {
        $cond = @($_.status.conditions | Where-Object { $_.type -eq 'Ready' })
        $cond.Count -eq 1 -and $cond[0].status -eq 'True'
    })
Check 'All 3 nodes Ready' ($nodes.items.Count -eq 3 -and $readyNodes.Count -eq 3) "ready=$($readyNodes.Count)/$($nodes.items.Count)"

$notRunning = @(kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded --no-headers 2>$null)
Check 'All pods Running or Succeeded' ($notRunning.Count -eq 0) (($notRunning | Select-Object -First 5) -join '; ')

# --- CNI / DNS / kube-proxy ---
$calico = (kubectl -n kube-system get ds calico-node -o jsonpath='{.status.numberReady}/{.status.desiredNumberScheduled}' 2>$null | Out-String).Trim()
Check 'Calico calico-node 3/3 Ready' ($calico -eq '3/3') "got '$calico'"

$ippool = (kubectl get ippools.crd.projectcalico.org default-ipv4-ippool -o jsonpath='{.spec.cidr}' 2>$null | Out-String).Trim()
Check 'Calico IPPool is 192.168.0.0/16' ($ippool -eq '192.168.0.0/16') "got '$ippool'"

$coredns = (kubectl -n kube-system get deploy coredns -o jsonpath='{.status.readyReplicas}' 2>$null | Out-String).Trim()
Check 'CoreDNS 2 replicas Ready' ($coredns -eq '2') "got '$coredns'"

$kubeproxy = (kubectl -n kube-system get ds kube-proxy -o jsonpath='{.status.numberReady}/{.status.desiredNumberScheduled}' 2>$null | Out-String).Trim()
Check 'kube-proxy 3/3 Ready' ($kubeproxy -eq '3/3') "got '$kubeproxy'"

# --- Storage ---
$sc = (kubectl get sc standard -o jsonpath='{.provisioner}' 2>$null | Out-String).Trim()
Check 'StorageClass standard (local-path) exists' ($sc -eq 'rancher.io/local-path') "got '$sc'"

$pvc = (kubectl -n demo get pvc data-redis-0 -o jsonpath='{.status.phase}' 2>$null | Out-String).Trim()
Check 'PVC data-redis-0 is Bound' ($pvc -eq 'Bound') "got '$pvc'"

# --- metrics-server and HPA ---
$null = kubectl top nodes 2>$null
Check 'metrics-server: kubectl top nodes works' ($LASTEXITCODE -eq 0)

$hpaCpu = (kubectl -n demo get hpa web -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' 2>$null | Out-String).Trim()
Check 'HPA web has CPU metrics' ($hpaCpu -match '^\d+$') "got '$hpaCpu'"

# --- Workloads ---
$webReady = (kubectl -n demo get deploy web -o jsonpath='{.status.readyReplicas}' 2>$null | Out-String).Trim()
Check 'Deployment web available (>=2 replicas)' ([int]$webReady -ge 2) "ready=$webReady"

$redisReady = (kubectl -n demo get sts redis -o jsonpath='{.status.readyReplicas}' 2>$null | Out-String).Trim()
Check 'StatefulSet redis Ready 1/1' ($redisReady -eq '1') "ready=$redisReady"

$dsReady = (kubectl -n demo get ds node-agent -o jsonpath='{.status.numberReady}/{.status.desiredNumberScheduled}' 2>$null | Out-String).Trim()
Check 'DaemonSet node-agent 3/3 Ready' ($dsReady -eq '3/3') "got '$dsReady'"

$jobOk = (kubectl -n demo get job db-migrate -o jsonpath='{.status.succeeded}' 2>$null | Out-String).Trim()
Check 'Job db-migrate Completed' ($jobOk -eq '1') "succeeded=$jobOk"

$cronOk = $false
for ($i = 0; $i -lt 18; $i++) {
    $jobs = (kubectl -n demo get jobs -l app=report -o json 2>$null | Out-String | ConvertFrom-Json)
    if (@($jobs.items | Where-Object { $_.status.succeeded -ge 1 }).Count -ge 1) { $cronOk = $true; break }
    Start-Sleep -Seconds 5
}
Check 'CronJob report created a successful Job' $cronOk

# --- ConfigMap / Secret ---
$envOut = (kubectl -n demo exec deploy/web -- printenv 2>$null | Out-String)
Check 'Secret injected into web pod (APP_USER=demo)' ($envOut -match 'APP_USER=demo')

# --- NetworkPolicy ---
$allowedOut = (kubectl -n netpol-demo exec client-allowed -- wget -q -T 3 -O - http://server/ 2>$null | Out-String)
$allowedExit = $LASTEXITCODE
Check 'NetworkPolicy allows client-allowed -> server' ($allowedExit -eq 0 -and $allowedOut -match 'Welcome to nginx') "exit=$allowedExit"

$blockedOut = (kubectl -n netpol-demo exec client-blocked -- sh -c 'wget -q -T 2 -O - http://server/; echo wget_exit=$?' 2>&1 | Out-String)
Check 'NetworkPolicy blocks client-blocked -> server' ($blockedOut -notmatch 'Welcome to nginx' -and $blockedOut -match 'wget_exit=[1-9]') "output=$blockedOut"

# --- DNS resolution inside cluster ---
$dnsOut = (kubectl -n netpol-demo exec client-blocked -- nslookup server.netpol-demo.svc.cluster.local 2>&1 | Out-String)
Check 'CoreDNS resolves service FQDN' ($dnsOut -match 'Name:\s+server\.netpol-demo\.svc\.cluster\.local' -and $dnsOut -match '(?m)^Address:\s+\d+\.\d+\.\d+\.\d+\s*$')

# --- RBAC ---
$r = (kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n demo 2>$null | Out-String).Trim()
Check 'RBAC demo-viewer can list pods in demo' ($r -eq 'yes') "got '$r'"
$r = (kubectl auth can-i delete pods --as=system:serviceaccount:demo:demo-viewer -n demo 2>$null | Out-String).Trim()
Check 'RBAC demo-viewer cannot delete pods' ($r -eq 'no') "got '$r'"
$r = (kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n default 2>$null | Out-String).Trim()
Check 'RBAC demo-viewer cannot list pods in default' ($r -eq 'no') "got '$r'"
$r = (kubectl auth can-i get nodes --as=system:serviceaccount:demo:node-viewer 2>$null | Out-String).Trim()
Check 'RBAC node-viewer can get nodes' ($r -eq 'yes') "got '$r'"
$r = (kubectl auth can-i delete nodes --as=system:serviceaccount:demo:node-viewer 2>$null | Out-String).Trim()
Check 'RBAC node-viewer cannot delete nodes' ($r -eq 'no') "got '$r'"

# --- Quota / LimitRange ---
$qpods = (kubectl -n quota-demo get resourcequota lab-quota -o jsonpath='{.spec.hard.pods}' 2>$null | Out-String).Trim()
Check 'ResourceQuota lab-quota exists (pods=5)' ($qpods -eq '5') "got '$qpods'"
$qcpu = (kubectl -n quota-demo get limitrange lab-limits -o jsonpath='{.spec.limits[0].defaultRequest.cpu}' 2>$null | Out-String).Trim()
Check 'LimitRange lab-limits exists (defaultRequest.cpu=50m)' ($qcpu -eq '50m') "got '$qcpu'"

# --- Ingress, TLS, NodePort, Grafana ---
$ingAddr = (kubectl -n demo get ingress web -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>$null | Out-String).Trim()
Check 'Ingress web has an address' ($ingAddr.Length -gt 0) "addr='$ingAddr'"

$certWeb = (kubectl -n demo get certificate web-tls -o json 2>$null | Out-String | ConvertFrom-Json)
$certWebOk = @($certWeb.status.conditions | Where-Object { $_.type -eq 'Ready' -and $_.status -eq 'True' }).Count -eq 1
Check 'Certificate web-tls is Ready' $certWebOk

$certGrafana = (kubectl -n monitoring get certificate grafana-tls -o json 2>$null | Out-String | ConvertFrom-Json)
$certGrafanaOk = @($certGrafana.status.conditions | Where-Object { $_.type -eq 'Ready' -and $_.status -eq 'True' }).Count -eq 1
Check 'Certificate grafana-tls is Ready' $certGrafanaOk

$codeWeb = (curl.exe -sk --max-time 5 -o NUL -w '%{http_code}' --resolve "web.local:443:${hostIp}" https://web.local/ 2>$null | Out-String).Trim()
$bodyWeb = (curl.exe -sk --max-time 5 --resolve "web.local:443:${hostIp}" https://web.local/ 2>$null | Out-String)
Check 'HTTPS Ingress web.local returns 200 with content' ($codeWeb -eq '200' -and $bodyWeb -match 'Kubernetes Lab') "code=$codeWeb"

$codeHttp = (curl.exe -s --max-time 5 -o NUL -w '%{http_code}' --resolve "web.local:80:${hostIp}" http://web.local/ 2>$null | Out-String).Trim()
Check 'HTTP Ingress web.local responds (redirect/200)' ($codeHttp -in @('200', '301', '302', '307', '308')) "code=$codeHttp"

$codeNp = (curl.exe -s --max-time 5 -o NUL -w '%{http_code}' "http://${hostIp}:30080/" 2>$null | Out-String).Trim()
Check 'NodePort 30080 returns 200 from Windows host' ($codeNp -eq '200') "code=$codeNp hostIp=$hostIp"

$grafanaHealth = (curl.exe -sk --max-time 5 --resolve "grafana.local:443:${hostIp}" https://grafana.local/api/health 2>$null | Out-String)
Check 'Grafana via Ingress HTTPS is healthy' ($grafanaHealth -match '"database"\s*:\s*"ok"')

# --- MetalLB ---
$vip = (kubectl -n demo get svc web-lb -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>$null | Out-String).Trim()
Check 'MetalLB assigned EXTERNAL-IP to web-lb' ($vip -match '^\d+\.\d+\.\d+\.\d+$') "vip='$vip'"

$lbCount = (kubectl -n ingress-nginx exec deploy/ingress-nginx-controller -- sh -c "wget -q -T 4 -O - http://$vip/ 2>&1 | grep -c Kubernetes" 2>$null | Out-String).Trim()
Check 'MetalLB VIP serves web via LoadBalancer' ($lbCount -eq '1') "got '$lbCount'"

# --- Prometheus / Grafana stack ---
$promRaw = (kubectl get --raw '/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=count(up)' 2>$null | Out-String)
$prom = $promRaw | ConvertFrom-Json
$upCount = 0
if ($prom.status -eq 'success') { $upCount = [int]@($prom.data.result)[0].value[1] }
Check 'Prometheus has active scrape targets' ($upCount -gt 0) "up=$upCount"

$sm = (kubectl -n ingress-nginx get servicemonitor ingress-nginx-controller --no-headers 2>$null | Out-String).Trim()
Check 'ServiceMonitor ingress-nginx-controller exists' ($sm.Length -gt 0)

$ingRaw = (kubectl get --raw '/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=up%7Bnamespace%3D%22ingress-nginx%22%7D' 2>$null | Out-String)
$ingRes = $ingRaw | ConvertFrom-Json
$ingUp = $false
if ($ingRes.status -eq 'success') {
    $ingUp = @(@($ingRes.data.result) | Where-Object { @($_.value)[1] -eq '1' }).Count -ge 1
}
Check 'Prometheus scrapes ingress-nginx (up=1)' $ingUp

$releases = @(helm list -A -q 2>$null | Where-Object { $_ -match '\S' })
Check 'Helm releases installed (5)' ($releases.Count -eq 5) "got: $($releases -join ', ')"

Write-Output ''
if ($script:Failures -eq 0) {
    Write-Output '=== VERIFY RESULT: ALL CHECKS PASSED ==='
    exit 0
}
Write-Output "=== VERIFY RESULT: $($script:Failures) CHECK(S) FAILED ==="
exit 1
