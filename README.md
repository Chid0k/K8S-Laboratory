# K8S-Lab — Hệ thống Kubernetes đầy đủ thành phần (kind)

Lab dựng một cụm Kubernetes hoàn chỉnh nhưng gọn nhẹ trên Docker Desktop (Windows): **1 control-plane + 2 worker**, kèm các thành phần tương đương hệ thống production.

> Trạng thái hiện tại: đã cấu hình xong và kiểm chứng **40/40 mục PASS** bằng `scripts\06-verify.ps1`.

## Thành phần đã cài

| Lớp | Thành phần | Cài đặt trong lab |
|---|---|---|
| Cụm | kind v0.33.0, Kubernetes v1.37.0 | `cluster\kind-config.yaml` (3 node), kubeconfig `.kube\config` |
| Control Plane | kube-apiserver, etcd, kube-scheduler, kube-controller-manager | Static pod trong `kube-system` trên control-plane |
| Node | kubelet, containerd, kube-proxy | systemd + DaemonSet `kube-proxy` |
| CNI + NetworkPolicy | Calico v3.33.1 | Namespace `kube-system`, IPPool `192.168.0.0/16` |
| DNS | CoreDNS | Deployment 2 replica trong `kube-system` |
| Ingress | ingress-nginx (chart 4.15.1) | Namespace `ingress-nginx`, hostPort 80/443 |
| TLS | cert-manager v1.22.0 | Namespace `cert-manager`, ClusterIssuer `selfsigned-issuer` |
| Metrics + HPA | metrics-server (chart 3.14.0), HPA v2 | `kube-system` + `demo/web` |
| LoadBalancer | MetalLB 0.16.2 | Namespace `metallb-system`, pool `172.19.255.200-250` |
| Storage | local-path-provisioner | StorageClass `standard` (kind cài sẵn) |
| Observability | kube-prometheus-stack (chart 96.9.1) | Namespace `monitoring`: Prometheus, Grafana 13.4.0, Alertmanager, node-exporter, kube-state-metrics |
| Bảo mật | RBAC, NetworkPolicy, ResourceQuota, LimitRange | `demo`, `netpol-demo`, `quota-demo` |
| Ứng dụng mẫu | web, redis, node-agent, job, cronjob, HPA | Namespace `demo` |

## Cấu trúc thư mục

```text
D:\K8S-Lab\
├─ README.md
├─ cluster\kind-config.yaml          # Cấu hình cụm kind 3 node
├─ addons\calico.yaml                # Manifest Calico v3.33.1 (IPPool 192.168.0.0/16)
├─ manifests\                        # 01..23 (namespace, workload, network, RBAC, HPA...)
│  └─ helm\                          # Values Helm + MetalLB IP pool
├─ scripts\                          # Script tự động + lab-curl.ps1 + audit-custom.ps1 + ctf-up/down.ps1
├─ compliance\                       # kube-bench jobs và báo cáo CIS (Bài 14, 16)
├─ ctf\                              # CTF lab (namespace ctf-lab). ANSWERS.md chứa đáp án, KHÔNG đọc trước khi thử
├─ docs\                             # Tài liệu từng bài
├─ bin\                              # kind.exe, helm.exe, kubectl.exe (portable)
├─ .kube\config                      # Kubeconfig của cụm (nằm trong lab)
└─ .helm\                            # Cache/config của Helm (nằm trong lab)
```

## Bắt đầu nhanh

Mọi lệnh chạy trong `D:\K8S-Lab`. Mở PowerShell:

```powershell
Set-Location D:\K8S-Lab
. .\scripts\env.ps1
```

`env.ps1` đặt `PATH`, `KUBECONFIG`, `HELM_*` và `HOME` về thư mục lab. (Môi trường này bỏ qua `--kubeconfig`/`KUBECONFIG` khi `HOME` mặc định, nên đặt `HOME = D:\K8S-Lab` giúp kubectl luôn đọc `.kube\config` trong lab.)

Lệnh hay dùng:

```powershell
.\scripts\06-verify.ps1                                            # Kiểm tra toàn bộ hệ thống
.\scripts\07-test-hpa.ps1                                          # Thử HPA: scale 2 -> 4..6 -> 2
.\scripts\lab-curl.ps1 -Url "https://web.local/" -ResolveHost "web.local"
.\scripts\lab-curl.ps1 -Url "https://grafana.local/api/health" -ResolveHost "grafana.local"
$ip = Get-LabHostIp; curl.exe "http://${ip}:30080/"                # NodePort từ Windows
```

Dựng lại từ đầu (chỉ khi cần):

```powershell
.\scripts\01-download-tools.ps1
.\scripts\02-create-cluster.ps1 -Recreate
.\scripts\03-install-calico.ps1
.\scripts\04-install-addons.ps1
.\scripts\05-deploy-demo.ps1
.\scripts\06-verify.ps1
```

Xóa cụm: `.\scripts\99-delete-cluster.ps1` (chỉ xóa cụm kind `k8s-lab`, không đụng container khác).

## Truy cập nhanh

| Ứng dụng | Cách truy cập |
|---|---|
| Web HTTPS | `https://web.local/` (dùng `lab-curl.ps1` hoặc `curl --resolve`) |
| Web HTTP | `http://web.local/` → chuyển hướng 308 sang HTTPS |
| Web NodePort | `http://<IP host>:30080/` (IP lấy bằng `Get-LabHostIp`) |
| Web LoadBalancer | VIP `172.19.255.200` (test từ trong cụm/node, xem Bài 11) |
| Grafana | `https://grafana.local/` — tài khoản `admin` / `admin123` |
| Prometheus API | `kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=count(up)"` |

> **Lưu ý cổng localhost trên máy này:** `127.0.0.1:80/443/30080` đang bị tiến trình `wslrelay.exe` giữ nên kết nối vào `127.0.0.1` bị timeout. Hãy dùng IPv4 của máy (hàm `Get-LabHostIp`, ví dụ `172.29.96.1`) với `curl --resolve`; `scripts\lab-curl.ps1` tự động làm việc này. Không cần sửa file `hosts` của Windows.

## Danh sách bài học

Mỗi bài đều có: **Mục tiêu → Nội dung/Cấu hình → Luyện tập → Xác minh → Đáp án**.

| Bài | Nội dung | Tài liệu |
|---|---|---|
| 0 | Kiến trúc và các thành phần hệ thống K8s | [docs/00-kien-truc-he-thong.md](docs/00-kien-truc-he-thong.md) |
| 1 | Tạo cụm kind 3 node, kubeconfig trong lab | [docs/01-bai-1-cai-dat-cum-kind.md](docs/01-bai-1-cai-dat-cum-kind.md) |
| 2 | Khám phá control plane và node | [docs/02-bai-2-control-plane-va-node.md](docs/02-bai-2-control-plane-va-node.md) |
| 3 | CNI Calico | [docs/03-bai-3-cni-calico.md](docs/03-bai-3-cni-calico.md) |
| 4 | CoreDNS và các loại Service | [docs/04-bai-4-coredns-va-service.md](docs/04-bai-4-coredns-va-service.md) |
| 5 | Ingress nginx và cert-manager | [docs/05-bai-5-ingress-va-cert-manager.md](docs/05-bai-5-ingress-va-cert-manager.md) |
| 6 | Workloads: Deployment, StatefulSet, DaemonSet, Job, CronJob | [docs/06-bai-6-workloads.md](docs/06-bai-6-workloads.md) |
| 7 | Storage: StorageClass, PVC và dữ liệu bền vững | [docs/07-bai-7-storage.md](docs/07-bai-7-storage.md) |
| 8 | RBAC, ResourceQuota và LimitRange | [docs/08-bai-8-rbac-va-quota.md](docs/08-bai-8-rbac-va-quota.md) |
| 9 | NetworkPolicy | [docs/09-bai-9-networkpolicy.md](docs/09-bai-9-networkpolicy.md) |
| 10 | metrics-server và HPA | [docs/10-bai-10-metrics-va-hpa.md](docs/10-bai-10-metrics-va-hpa.md) |
| 11 | MetalLB (Service LoadBalancer) | [docs/11-bai-11-metallb.md](docs/11-bai-11-metallb.md) |
| 12 | Observability: Prometheus, Grafana, Alertmanager | [docs/12-bai-12-monitoring.md](docs/12-bai-12-monitoring.md) |
| 13 | Tổng hợp, kiểm chứng, xử lý sự cố, dọn dẹp | [docs/13-bai-13-tong-hop-kiem-tra.md](docs/13-bai-13-tong-hop-kiem-tra.md) |
| 14 | Audit CIS với kube-bench, tổng quan Nessus | [docs/14-bai-14-audit-bao-mat.md](docs/14-bai-14-audit-bao-mat.md) |
| 15 | Bảo mật: thu thập thông tin về cụm (auth / unauth) | [docs/15-bai-15-thu-thap-thong-tin-cum.md](docs/15-bai-15-thu-thap-thong-tin-cum.md) |
| 16 | Bảo mật: tuân thủ CIS và tiêu chuẩn tự định nghĩa (LAB-STD) | [docs/16-bai-16-audit-tuan-thu.md](docs/16-bai-16-audit-tuan-thu.md) |
| 17 | Bảo mật: đánh giá lỗ hổng với Nessus và đọc báo cáo | [docs/17-bai-17-danh-gia-lo-hong.md](docs/17-bai-17-danh-gia-lo-hong.md) |
| 18 | Bảo mật: CTF tấn công và leo quyền trong `ctf-lab` | [docs/18-bai-18-ctf-kubernetes.md](docs/18-bai-18-ctf-kubernetes.md) |
