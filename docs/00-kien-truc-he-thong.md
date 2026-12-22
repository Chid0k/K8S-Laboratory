# Bài 0 — Kiến trúc và các thành phần của hệ thống Kubernetes

## Mục tiêu

- Kể tên đầy đủ các thành phần của một hệ thống Kubernetes hoàn chỉnh.
- Biết thành phần nào trong lab tương đương với thành phần của hệ thống lớn.

## 1. Sơ đồ tổng quát

```text
                         Người dùng / curl
        ┌──────────────────────┼─────────────────────────────┐
   :80/:443              :30080 (NodePort)          172.19.255.200 (VIP)
  ingress-nginx               │                     MetalLB (L2 ARP)
        │                     ▼                             │
        └──────────────► Service web (ClusterIP) ◄──────────┘
                               │
                    Deployment web (2 → 6 pod, HPA)
                               │
                 StatefulSet redis-0 ── PVC 1Gi (StorageClass standard)

  Control plane: kube-apiserver · etcd · kube-scheduler · kube-controller-manager
  Mỗi node: kubelet · containerd · kube-proxy · Calico
  Add-on: CoreDNS · cert-manager · metrics-server · kube-prometheus-stack
```

## 2. Bảng thành phần đầy đủ và mapping với lab

| Lớp | Thành phần hệ thống lớn | Trong lab này |
|---|---|---|
| Control plane | kube-apiserver | Static pod `kube-apiserver-k8s-lab-control-plane` |
| Control plane | etcd (lưu trạng thái cụm) | Static pod `etcd-k8s-lab-control-plane` |
| Control plane | kube-scheduler | Static pod `kube-scheduler-k8s-lab-control-plane` |
| Control plane | kube-controller-manager | Static pod `kube-controller-manager-k8s-lab-control-plane` |
| Control plane | cloud-controller-manager | Không có trong kind; lab dùng MetalLB + local-path-provisioner thay thế |
| Node | kubelet + container runtime (containerd) | systemd trong từng node container của kind |
| Node | kube-proxy (Service/NodePort) | DaemonSet `kube-proxy` trong `kube-system` |
| Mạng | CNI + NetworkPolicy (Calico/Cilium) | Calico v3.33.1, IPPool `192.168.0.0/16` |
| DNS | CoreDNS | Deployment `coredns` (2 replica) trong `kube-system` |
| Ingress | Ingress Controller | ingress-nginx (Helm chart 4.15.1), hostPort 80/443 |
| TLS | cert-manager | Helm release `cert-manager` + ClusterIssuer `selfsigned-issuer` |
| Metrics | metrics-server | Helm release `metrics-server` trong `kube-system` |
| Autoscaling | HorizontalPodAutoscaler (v2) | `demo/web`, CPU 50%, min 2 / max 6 |
| LoadBalancer | MetalLB | Pool `172.19.255.200-172.19.255.250`, L2Advertisement |
| Storage | StorageClass + dynamic provisioner | `standard` (rancher.io/local-path, kind cài sẵn) |
| Observability | Prometheus Operator, Prometheus, Grafana, Alertmanager | Helm release `monitoring` (kube-prometheus-stack 96.9.1) |
| Observability | node-exporter, kube-state-metrics | DaemonSet node-exporter (3 pod), Deployment kube-state-metrics |
| Bảo mật | RBAC | ServiceAccount `demo-viewer` (Role/RoleBinding), `node-viewer` (ClusterRole/ClusterRoleBinding) |
| Giới hạn | ResourceQuota + LimitRange | Namespace `quota-demo` (tối đa 5 pod) |
| Chính sách mạng | NetworkPolicy | Namespace `netpol-demo` + policy Redis trong `demo` |
| Workload | Deployment, StatefulSet, DaemonSet, Job, CronJob, PDB | Namespace `demo` |
| Cấu hình | ConfigMap, Secret | `web-content`, `app-secret` |
| Service | ClusterIP, NodePort, Headless, LoadBalancer | `web`, `web-nodeport`, `redis`, `web-lb` |
| UI quản trị | Kubernetes Dashboard (tuỳ chọn) | Không cài; dùng kubectl + Grafana |

## 3. Namespace trong lab

| Namespace | Nội dung |
|---|---|
| `kube-system` | Static pods, CoreDNS, kube-proxy, Calico, metrics-server |
| `ingress-nginx` | Ingress controller |
| `cert-manager` | cert-manager controller, webhook, cainjector |
| `metallb-system` | MetalLB controller, speaker, frr-k8s |
| `monitoring` | Prometheus, Grafana, Alertmanager, operator, exporters |
| `local-path-storage` | local-path-provisioner |
| `demo` | Ứng dụng mẫu (web, redis, agent, job, cronjob, HPA, Ingress) |
| `netpol-demo` | Demo NetworkPolicy (server, client-allowed, client-blocked) |
| `quota-demo` | Demo ResourceQuota và LimitRange |

## Lý thuyết và khái niệm

- **Cluster (cụm):** tập hợp các máy (node) cùng chạy ứng dụng dạng container, được quản lý bởi Kubernetes (K8s).
- **Control plane:** "bộ não" của cụm, gồm:
  - **kube-apiserver:** cổng API duy nhất. Mọi lệnh `kubectl`, mọi thành phần khác đều đi qua đây.
  - **etcd:** kho lưu trạng thái cụm (key-value). Chỉ apiserver được đọc/ghi trực tiếp.
  - **kube-scheduler:** chọn node cho pod mới dựa trên tài nguyên và ràng buộc.
  - **kube-controller-manager:** chạy các vòng lặp (controller) so sánh trạng thái thực tế với trạng thái mong muốn và sửa chênh lệch.
- **Node:** máy (ở đây là container Docker) chạy pod. Gồm kubelet (agent đảm bảo container chạy đúng khai báo), container runtime (containerd) và kube-proxy (luật mạng cho Service).
- **Pod:** đơn vị triển khai nhỏ nhất, chứa một hoặc nhiều container dùng chung IP và storage.
- **Namespace:** nhóm logic để tách tài nguyên (ví dụ `demo`, `monitoring`). Không phải ranh giới bảo mật tuyệt đối nếu không có RBAC và NetworkPolicy.
- **Add-on:** thành phần mở rộng chạy trong cụm như CoreDNS (DNS), Calico (mạng), ingress-nginx (vào HTTP), metrics-server, Prometheus.
- **Mô hình khai báo (declarative):** bạn mô tả trạng thái mong muốn (YAML), controller liên tục đưa trạng thái thực tế về đúng mô tả đó. Đây là lý do pod bị xóa sẽ được tạo lại.

**Nhắc lại:** Bài này là bài đầu tiên, chưa có khái niệm nào cần nhắc lại.

## Luyện tập

1. Liệt kê toàn bộ namespace và pod hệ thống:
   ```powershell
   . .\scripts\env.ps1
   kubectl get ns
   kubectl get pods -A -o wide
   ```
2. Đối chiếu từng dòng trong bảng ở mục 2 với output (ví dụ `kubectl get ds -n kube-system`, `kubectl -n demo get all`).
3. Trả lời: từ ngoài cụm có thể vào web bằng những đường nào? Service nào chịu trách nhiệm?

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `. .\scripts\env.ps1` | Chạy script trong cùng phiên PowerShell để đặt `PATH`, `KUBECONFIG`, `HOME` | Dấu chấm đầu lệnh (dot-source) giữ biến môi trường lại cho phiên hiện tại |
| `kubectl get ns` | Liệt kê các namespace | `get` đọc tài nguyên; `ns` là viết tắt của `namespaces` |
| `kubectl get pods -A -o wide` | Liệt kê pod ở mọi namespace, kèm IP và node | `-A` (`--all-namespaces`): tất cả namespace; `-o wide`: thêm cột IP, NODE |
| `kubectl get ds -n kube-system` | Liệt kê DaemonSet trong `kube-system` | `ds` là `daemonset`; `-n` chọn namespace |
| `kubectl -n demo get all` | Liệt kê các loại tài nguyên chính trong `demo` | `all` gồm pod, service, deployment, replicaset... (không gồm ConfigMap, Secret, Ingress) |
| `helm list -A` | Liệt kê các release Helm đã cài | `-A` (`--all-namespaces`): mọi namespace |
| `kubectl get nodes -o wide` | Liệt kê node kèm IP, OS, kernel, container runtime | `-o wide`: thêm thông tin chi tiết của node |

## Xác minh

```powershell
kubectl get ns
helm list -A
kubectl get nodes -o wide
```

Kết quả mong đợi:

- Có các namespace: `cert-manager`, `demo`, `ingress-nginx`, `kube-system`, `local-path-storage`, `metallb-system`, `monitoring`, `netpol-demo`, `quota-demo`.
- `helm list -A` có đúng 5 release: `cert-manager`, `ingress-nginx`, `metallb`, `metrics-server`, `monitoring`.
- 3 node `k8s-lab-control-plane`, `k8s-lab-worker`, `k8s-lab-worker2` đều `Ready`, phiên bản `v1.37.0`.

## Đáp án

- Control plane: 4 static pod trong `kube-system` (xem Bài 2).
- Add-on: 5 Helm release + Calico + storage của kind (xem Bài 3–12).
- 3 đường vào web: Ingress `web.local` (80/443), NodePort `web-nodeport` (30080), LoadBalancer `web-lb` (172.19.255.200).
- Vị trí cấu hình: `cluster/` (cụm), `addons/` (Calico), `manifests/` (ứng dụng + policy), `manifests/helm/` (values add-on), `scripts/` (tự động hóa).
