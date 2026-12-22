# Bài 2 — Khám phá control plane và node

## Mục tiêu

- Nhận diện các thành phần control plane: kube-apiserver, etcd, kube-scheduler, kube-controller-manager.
- Nhận diện thành phần trên node: kubelet, containerd, kube-proxy.
- Kiểm tra sức khỏe API server và etcd.

## Nội dung chính

Trong kind, control plane chạy như **static pod** trên node `k8s-lab-control-plane` (namespace `kube-system`):

| Thành phần | Vai trò ngắn | Dạng chạy |
|---|---|---|
| kube-apiserver | Cổng API duy nhất của cụm | Static pod |
| etcd | Cơ sở dữ liệu trạng thái cụm | Static pod |
| kube-scheduler | Chọn node cho pod mới | Static pod |
| kube-controller-manager | Các controller (ReplicaSet, Node, Job...) | Static pod |
| kubelet | Agent chạy pod trên từng node | systemd trên node |
| containerd | Container runtime | systemd trên node |
| kube-proxy | Thực thi Service/NodePort (iptables) | DaemonSet `kube-system` |

Các node worker không chạy 4 static pod control plane, chỉ có kubelet + containerd + kube-proxy + Calico.

## Lý thuyết và khái niệm

- **Static pod:** pod do kubelet tự chạy từ file manifest trong `/etc/kubernetes/manifests/` trên node, không qua API server. Control plane trong kind chạy theo cách này, nên bạn thấy chúng trong `kubectl get pods -n kube-system` với hậu tố tên node. Xóa pod qua kubectl chỉ tạm thời, kubelet sẽ tạo lại.
- **kube-apiserver:** REST API của cụm. Mọi thao tác đều đi qua đây. `/healthz` là đường dẫn kiểm tra sức khỏe.
- **etcd:** lưu toàn bộ trạng thái cụm. Mất etcd là mất trạng thái cụm, nên production phải sao lưu.
- **kube-scheduler:** chọn node cho pod chưa có node (`Pending`).
- **kube-controller-manager:** chạy nhiều controller (ReplicaSet, Node, Job...). Ví dụ: ReplicaSet controller tạo lại pod khi thiếu.
- **kubelet:** agent trên mỗi node. Nhận danh sách pod cần chạy, gọi containerd tạo container, báo trạng thái về API server.
- **containerd:** container runtime. kubelet nói chuyện với nó qua giao diện CRI.
- **crictl:** công cụ dòng lệnh để kiểm tra container ở tầng CRI (tương tự `docker` nhưng cho Kubernetes).
- **kube-proxy:** chạy dạng DaemonSet, viết luật iptables để Service (ClusterIP, NodePort) chuyển traffic tới pod đúng.

**Nhắc lại:** Node và Service từ Bài 0; kubeconfig và context từ Bài 1; kube-proxy là một trong các add-on đã nêu ở Bài 0.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem các pod hệ thống
kubectl get pods -n kube-system -o wide

# 2. Xem container control plane trong node container
docker exec k8s-lab-control-plane crictl ps --name "kube-apiserver|etcd|kube-scheduler|kube-controller-manager"

# 3. Kiểm tra kubelet, containerd trên control-plane và worker
docker exec k8s-lab-control-plane sh -c "systemctl is-active kubelet containerd"
docker exec k8s-lab-worker sh -c "systemctl is-active kubelet containerd"

# 4. Kiểm tra sức khỏe API server
kubectl get --raw='/healthz'

# 5. Kiểm tra sức khỏe etcd
docker exec k8s-lab-control-plane sh -c 'cid=$(crictl ps -q --name etcd | head -1); crictl exec $cid etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key endpoint health'

# 6. Luyện tập thêm: so sánh worker (không có static pod control plane)
docker exec k8s-lab-worker crictl ps
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl get pods -n kube-system -o wide` | Xem pod hệ thống kèm IP và node | `-n`: namespace; `-o wide`: thêm IP và node |
| `docker exec k8s-lab-control-plane crictl ps --name "..."` | Chạy `crictl ps` bên trong container node để xem container control plane | `docker exec <container> <lệnh>`: chạy lệnh trong container; `--name`: lọc theo tên (hỗ trợ regex, `a\|b` là "a hoặc b") |
| `docker exec ... sh -c "systemctl is-active kubelet containerd"` | Kiểm tra service systemd đang chạy | `sh -c "..."`: chạy chuỗi lệnh trong shell; `is-active`: in `active` hoặc `inactive` |
| `kubectl get --raw='/healthz'` | Gọi trực tiếp đường dẫn API để kiểm tra sức khỏe | `--raw`: gửi đường dẫn HTTP thô, không qua resource; kết quả `ok` là khỏe |
| `crictl ps -q --name etcd \| head -1` | Lấy ID container etcd | `-q`: chỉ in ID; `head -1`: lấy dòng đầu |
| `crictl exec <id> etcdctl ...` | Chạy `etcdctl` bên trong container etcd | `exec <id>`: chạy lệnh trong container theo ID |
| `etcdctl endpoint health` | Kiểm tra etcd có khỏe và ghi được không | `--endpoints`: địa chỉ etcd; `--cacert`, `--cert`, `--key`: chứng chỉ TLS để xác thực |
| `docker exec k8s-lab-worker crictl ps` | Xem container trên worker để so sánh | Không tham số; worker không có 4 container control plane |

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ docker exec k8s-lab-control-plane crictl ps --name "kube-apiserver|etcd|kube-scheduler|kube-controller-manager"
CONTAINER    ...  STATE    ATTEMPT  POD                                            NAMESPACE
807c0cf94e946    Running  1        kube-scheduler-k8s-lab-control-plane           kube-system
fd0a12427f0a0    Running  1        kube-apiserver-k8s-lab-control-plane           kube-system
a1cd832095d22    Running  1        kube-controller-manager-k8s-lab-control-plane  kube-system
c6c65aed417fa    Running  1        etcd-k8s-lab-control-plane                     kube-system

$ ... systemctl is-active kubelet containerd   (control-plane và worker)
active
active

$ kubectl get --raw='/healthz'
ok

$ ... etcdctl endpoint health
https://127.0.0.1:2379 is healthy: successfully committed proposal: took = 5.897295ms

$ docker exec k8s-lab-worker crictl ps
...  client, grafana, cert-manager-cainjector, metrics-server, calico-node, kube-proxy, nginx (web), redis, agent (node-agent)...
(không có kube-apiserver, etcd, kube-scheduler, kube-controller-manager)
```

**Giải thích output:**
- **`ATTEMPT 1`:** container đã được tạo lại một lần (cột `RESTARTS` của các pod hệ thống cũng là 1, cùng thời điểm khoảng 92 phút trước). Điều này khớp với việc Docker/WSL đã khởi động lại. Lần khởi động lại này không làm mất dữ liệu etcd.
- **Cột `POD` và `NAMESPACE`:** cho thấy container nào thuộc pod hệ thống nào. Đây là cách để nối tầng container với tầng Kubernetes.
- **`active active`:** kubelet và containerd đang chạy trên cả hai loại node.
- **`ok`:** API server sẵn sàng nhận yêu cầu.
- **`took = 5.9ms`:** thời gian etcd commit một đề xuất ghi. Con số thấp là dấu hiệu tốt.
- **Worker không có 4 container control plane:** đúng như mô tả. Worker chỉ chạy workload và các agent (kube-proxy, calico-node, kubelet).

## Xác minh

Kết quả mong đợi (trích từ lab):

```text
# kubectl get pods -n kube-system -o wide
etcd-k8s-lab-control-plane                      1/1   Running
kube-apiserver-k8s-lab-control-plane            1/1   Running
kube-controller-manager-k8s-lab-control-plane   1/1   Running
kube-scheduler-k8s-lab-control-plane            1/1   Running
kube-proxy-*                                    1/1   Running (3 pod, mỗi node 1)
calico-node-*                                   1/1   Running (3 pod)
coredns-*                                       1/1   Running (2 pod)

# kubectl get --raw='/healthz'
ok

# etcd endpoint health
https://127.0.0.1:2379 is healthy: successfully committed proposal: took = 7.5ms
```

- `systemctl is-active kubelet containerd` → `active`, `active`.
- `crictl ps` trên control-plane thấy 4 container `etcd`, `kube-apiserver`, `kube-scheduler`, `kube-controller-manager` trạng thái `Running`.
- `crictl ps` trên worker không có 4 container trên.

## Đáp án

- Control plane = 4 static pod trong `kube-system`; kubelet/containerd là service systemd trong node container kind; kube-proxy là DaemonSet.
- Lệnh kiểm tra nhanh:
  ```powershell
  kubectl get pods -n kube-system -o wide
  kubectl get --raw='/healthz'
  ```
- Lệnh etcd health: dùng `crictl ps -q --name etcd` để lấy container id rồi `crictl exec` chạy `etcdctl endpoint health` với CA/cert/key trong `/etc/kubernetes/pki/etcd/`.
- Nếu `crictl` không tìm thấy container: kiểm tra `docker ps` để chắc chắn cụm `k8s-lab` đang chạy.
