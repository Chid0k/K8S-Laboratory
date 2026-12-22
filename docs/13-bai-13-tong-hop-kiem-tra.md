# Bài 13 — Tổng hợp, kiểm chứng, xử lý sự cố và dọn dẹp

## Mục tiêu

- Chạy bộ kiểm tra tự động cho toàn hệ thống.
- Trả lời các câu hỏi tổng hợp về kiến trúc và vận hành.
- Biết xử lý các lỗi thường gặp và cách xóa/tạo lại cụm.

## 1. Kiểm chứng toàn hệ thống

```powershell
Set-Location D:\K8S-Lab
. .\scripts\env.ps1
.\scripts\06-verify.ps1
```

Script kiểm tra 40 mục: API health, 3 node Ready, toàn bộ pod Running, Calico, CoreDNS, kube-proxy, StorageClass/PVC, metrics-server + HPA, Deployment/StatefulSet/DaemonSet/Job/CronJob, Secret, NetworkPolicy allowed/blocked, DNS, RBAC, Quota/LimitRange, Ingress + Certificate + HTTP/HTTPS, NodePort, Grafana, MetalLB, Prometheus + ServiceMonitor, 5 Helm release.

Kết quả mong đợi:

```text
=== VERIFY RESULT: ALL CHECKS PASSED ===
```

Kiểm tra HPA (tuỳ chọn, mất khoảng 3–5 phút):

```powershell
.\scripts\07-test-hpa.ps1
# Kết quả: [hpa] PASS: scaled up to >=4 and scaled back to 2
```

### Bảng khái niệm nhanh (ôn lại Bài 0–12)

| Khái niệm | Ý nghĩa ngắn | Bài gốc |
|---|---|---|
| Cluster, Node, Control plane | Cụm, máy chạy pod, bộ não điều phối | 0, 2 |
| Pod, Namespace, Label | Đơn vị chạy, nhóm logic, nhãn chọn đối tượng | 0, 6 |
| kubeconfig, context | Thông tin kết nối và tài khoản dùng cho kubectl | 1 |
| CNI (Calico), IPPool | Mạng cho pod, dải IP cấp cho pod | 3 |
| Service, CoreDNS | Địa chỉ ổn định cho pod; DNS nội bộ | 4 |
| Ingress, cert-manager, TLS | Định tuyến HTTP theo host; cấp chứng chỉ tự động | 5 |
| Deployment, StatefulSet, DaemonSet, Job, CronJob | Các loại workload | 6 |
| PV, PVC, StorageClass | Lưu trữ bền vững | 7 |
| RBAC, Quota, LimitRange | Phân quyền và giới hạn tài nguyên | 8 |
| NetworkPolicy | Quy định ai được nói chuyện với ai | 9 |
| HPA, metrics-server | Tự co giãn số pod theo tải | 10 |
| LoadBalancer, MetalLB | IP bên ngoài cho Service trong cụm tự quản | 11 |
| Prometheus, ServiceMonitor, Grafana | Thu thập và hiển thị số liệu | 12 |

## 2. Luyện tập tổng hợp (câu hỏi + đáp án)

Trả lời trước khi xem đáp án:

1. Kể tên 4 static pod trên control-plane và cho biết chúng nằm ở namespace nào.
2. IP Pool của Calico và dải IP của MetalLB là gì?
3. Vì sao pod `client-blocked` (bị default-deny) vẫn phân giải được tên `server.netpol-demo.svc.cluster.local`?
4. Pod `web` lấy `APP_USER` và `APP_PASSWORD` từ đâu, kiểm tra bằng lệnh nào?
5. ServiceAccount `demo-viewer` có được phép xóa pod trong namespace `demo` không? Kiểm tra bằng lệnh nào?
6. Dữ liệu Redis được lưu ở đâu và vì sao vẫn còn sau khi xóa pod `redis-0`?
7. Pod web đang chạy trên những node nào? Lệnh kiểm tra?

**Đáp án:**

1. `etcd`, `kube-apiserver`, `kube-scheduler`, `kube-controller-manager` — trong namespace `kube-system` (xem `kubectl get pods -n kube-system`).
2. Calico: `192.168.0.0/16` (`kubectl get ippools.crd.projectcalico.org default-ipv4-ippool -o yaml`). MetalLB: `172.19.255.200-172.19.255.250` (`kubectl -n metallb-system get ipaddresspool`).
3. Vì có NetworkPolicy `allow-dns-egress` mở UDP/TCP 53 tới pod `k8s-app=kube-dns` trong `kube-system` (DNS vẫn hoạt động dù các traffic khác bị chặn).
4. Từ Secret `app-secret` qua `envFrom.secretRef` (manifest `03-secret-app.yaml`). Kiểm tra: `kubectl -n demo exec deploy/web -- printenv | Select-String "APP_"` → `APP_USER=demo`, `APP_PASSWORD=demo-pass-123`.
5. Không. Kiểm tra: `kubectl auth can-i delete pods --as=system:serviceaccount:demo:demo-viewer -n demo` → `no`.
6. Lưu trên PVC `data-redis-0` (1Gi, StorageClass `standard`, local-path provisioner) gắn qua `volumeClaimTemplates`; StatefulSet tạo lại pod `redis-0` và pod được xếp lại đúng node đang giữ PV nên dữ liệu còn nguyên.
7. Lệnh: `kubectl -n demo get pods -l app=web -o wide` → 2 pod, thường nằm trên `k8s-lab-worker` và `k8s-lab-worker2` (nhờ podAntiAffinity ưu tiên).

### Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ .\scripts\06-verify.ps1
[PASS] API server /healthz = ok
[PASS] All 3 nodes Ready
[PASS] All pods Running or Succeeded
[PASS] Calico calico-node 3/3 Ready
... (tổng cộng 39 mục PASS)
[FAIL] Grafana via Ingress HTTPS is healthy
[PASS] Helm releases installed (5)

=== VERIFY RESULT: 1 CHECK(S) FAILED ===

$ .\scripts\07-test-hpa.ps1
[hpa] PASS: scaled up to >=4 and scaled back to 2
```

**Giải thích output:**
- **`39 PASS, 1 FAIL`:** kết quả hiện tại **không** đạt `ALL CHECKS PASSED` như tài liệu mong đợi. Mục lỗi là Grafana, đã phân tích ở Bài 12 (readiness timeout, giới hạn CPU/bộ nhớ có thể quá thấp).
- **Các mục khác đều PASS:** mạng, DNS, storage, RBAC, NetworkPolicy, Ingress/TLS, MetalLB, Prometheus đang hoạt động.
- **Kịch bản HPA PASS:** autoscaling vẫn hoạt động đầy đủ.
- **Cách đọc kết quả verify:** mỗi mục in `[PASS]` hoặc `[FAIL]`. Khi có `FAIL`, đọc đúng dòng đó rồi tra bảng xử lý sự cố bên dưới, không cần chạy lại toàn bộ.

## 3. Xử lý sự cố thường gặp

| Triệu chứng | Nguyên nhân | Cách xử lý |
|---|---|---|
| `kubectl` báo `open C:\Users\User\.kube\config: ...` | Chưa set môi trường lab (`HOME`/kubeconfig) | Chạy `. .\scripts\env.ps1` trong terminal hiện tại |
| `curl 127.0.0.1:80/443/30080` timeout; truy cập IP host được | `wslrelay.exe` giữ cổng localhost trên Windows | Dùng `Get-LabHostIp` + `lab-curl.ps1`, hoặc `curl.exe --resolve ...:<hostIp>` |
| Node `NotReady` | Chưa cài CNI Calico | Chạy `.\scripts\03-install-calico.ps1`; kiểm tra `kubectl -n kube-system logs ds/calico-node` |
| Pod `Pending` | Thiếu tài nguyên, quota, PVC chưa bind, nodeSelector/taint | `kubectl -n <ns> describe pod <pod>` xem sự kiện |
| Pod `ImagePullBackOff` | Lỗi mạng/kéo image | Kiểm tra mạng Docker, thử `docker pull <image>` |
| HPA `TARGETS <unknown>` | metrics-server chưa có số liệu | Chờ 15–30s; kiểm tra `kubectl top pods` và pod metrics-server trong `kube-system` |
| Ingress trả 503 | Service backend chưa có endpoint | `kubectl -n demo get endpointslice -l kubernetes.io/service-name=web`; đợi pod web Ready |
| Ingress trả 404 | Host/path không khớp | Kiểm tra `kubectl -n demo get ingress web -o yaml`; dùng đúng `web.local` hoặc `grafana.local` |
| Certificate chưa `Ready=True` | cert-manager/ClusterIssuer lỗi | `kubectl -n demo describe certificate web-tls`; kiểm tra pod `cert-manager` |
| Service LoadBalancer `<pending>` | Pool MetalLB sai subnet hoặc hết IP | So subnet `docker network inspect kind`; sửa `manifests/helm/metallb-ip-pool.yaml`; xem log speaker |
| Calico IPPool sai dải | `podSubnet` không khớp `CALICO_IPV4POOL_CIDR` | Sửa `cluster/kind-config.yaml` và `addons/calico.yaml` rồi tạo lại cụm |
| Cổng 80/443 bận khi tạo cụm | Ứng dụng khác đang dùng cổng | Sửa `hostPort` trong `cluster/kind-config.yaml` và `controller.hostPort.ports` trong `ingress-nginx-values.yaml` |

Lệnh chẩn đoán hữu ích:

```powershell
kubectl get events -A --sort-by=.lastTimestamp | Select-Object -Last 30
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
kubectl -n <namespace> describe pod <pod>
kubectl -n <namespace> logs <pod> --tail=100
```

Giải thích các lệnh chẩn đoán:

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl get events -A --sort-by=.lastTimestamp` | Xem sự kiện cụm theo thời gian | `-A`: mọi namespace; `--sort-by`: sắp xếp theo thời điểm |
| `Select-Object -Last 30` | Chỉ giữ 30 dòng cuối (PowerShell) | `-Last`: số dòng |
| `kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded` | Chỉ liệt kê pod không ở trạng thái bình thường | `--field-selector`: lọc theo trường của object; `!=`: khác |
| `kubectl -n <ns> describe pod <pod>` | Xem chi tiết, gồm phần **Events** ở cuối | Phần Events cho biết nguyên nhân lỗi |
| `kubectl -n <ns> logs <pod> --tail=100` | Xem 100 dòng log cuối | `--tail=N`: số dòng cuối; `-c <container>`: chọn container nếu pod có nhiều container |

**Ghi nhớ:** Quy trình chẩn đoán chuẩn là `get` (xem trạng thái) → `describe` (xem Events) → `logs` (xem ứng dụng nói gì).

## 4. Dọn dẹp và tạo lại

Chỉ dọn các thứ thử nghiệm (giữ nguyên hệ thống):

```powershell
kubectl -n demo delete deploy loadgen --ignore-not-found
kubectl -n quota-demo delete deploy quota-demo-app --ignore-not-found
kubectl -n demo delete job report-manual --ignore-not-found
```

Xóa toàn bộ cụm lab (chỉ xóa cluster kind `k8s-lab`):

```powershell
.\scripts\99-delete-cluster.ps1
```

Tạo lại từ đầu (nếu cần):

```powershell
.\scripts\01-download-tools.ps1
.\scripts\02-create-cluster.ps1
.\scripts\03-install-calico.ps1
.\scripts\04-install-addons.ps1
.\scripts\05-deploy-demo.ps1
.\scripts\06-verify.ps1
```

Lưu ý khi tạo lại: image Docker đã kéo trước đó sẽ được dùng lại; nếu mạng Docker thay đổi subnet (mặc định vẫn `172.19.0.0/16`) hãy cập nhật dải IP trong `manifests/helm/metallb-ip-pool.yaml` trước khi chạy `04-install-addons.ps1`.
