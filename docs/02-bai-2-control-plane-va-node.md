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
