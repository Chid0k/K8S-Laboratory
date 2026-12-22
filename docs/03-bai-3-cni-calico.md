# Bài 3 — CNI Calico

## Mục tiêu

- Hiểu CNI (Container Network Interface) làm gì trong Kubernetes.
- Cài Calico, kiểm tra IP Pool và kết nối pod giữa các node.
- Biết Calico là thành phần thực thi NetworkPolicy (dùng ở Bài 9).

## Nội dung chính

- Cụm kind được tạo với `disableDefaultCNI: true` và `podSubnet: 192.168.0.0/16`, nên ban đầu node `NotReady`.
- Manifest Calico v3.33.1 nằm ở `addons/calico.yaml` (đã bật `CALICO_IPV4POOL_CIDR = 192.168.0.0/16`).
- Calico cài vào `kube-system`:
  - DaemonSet `calico-node` (3 pod, mỗi node 1).
  - Deployment `calico-kube-controllers`.
  - CRD `ippools.crd.projectcalico.org`; pool mặc định `default-ipv4-ippool`.
- Chế độ lab: IPIP (`ipip=Always`), `blockSize=26`, `natOutgoing=true`.
- Mỗi pod nhận IP trong `192.168.0.0/16`; các node có subnet /26 riêng và định tuyến với nhau qua tunnel IPIP.

## Lý thuyết và khái niệm

- **CNI (Container Network Interface):** chuẩn giao diện để plugin mạng cấp IP cho pod và định tuyến giữa các node. Kubernetes không tự làm việc này.
- **Mô hình mạng của Kubernetes:** mọi pod nhận một IP riêng, và mọi pod đều nói chuyện được với mọi pod khác mà không cần NAT.
- **Calico:** CNI phổ biến. Ngoài cấp IP và định tuyến, Calico còn thực thi NetworkPolicy (Bài 9).
- **IPPool:** dải IP mà Calico cấp cho pod. Trong lab là `192.168.0.0/16`.
- **blockSize=26:** mỗi node nhận một khối IP /26 (64 địa chỉ) từ IPPool.
- **IPIP:** cách đóng gói traffic giữa các node. Lab dùng `ipip=Always` (đóng gói mọi traffic liên node). VXLAN là phương án khác, lab tắt.
- **natOutgoing:** cho phép pod ra ngoài cụm qua NAT trên node.

**Nhắc lại:** `podSubnet: 192.168.0.0/16` và `disableDefaultCNI: true` từ Bài 1 là lý do node `NotReady` và lý do phải cài Calico. kube-proxy và Service từ Bài 2 hoạt động trên nền mạng do CNI cung cấp.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Cài Calico (bỏ qua nếu đã cài) và chờ node Ready
.\scripts\03-install-calico.ps1

# 2. Xem pod Calico và trạng thái node
kubectl get pods -n kube-system -l k8s-app=calico-node -o wide
kubectl get nodes

# 3. Xem IP Pool
kubectl get ippools.crd.projectcalico.org default-ipv4-ippool -o yaml

# 4. Xem IP pod demo và node đang chạy
kubectl -n demo get pods -o wide

# 5. Kiểm tra pod nói chuyện liên node: gọi pod web (worker2) -> pod web (worker) bằng IP pod (xem phần Kết quả thực tế)
kubectl -n netpol-demo exec client-allowed -- wget -q -T 3 -O - http://server/ | Select-String "Welcome to nginx"
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `.\scripts\03-install-calico.ps1` | Áp dụng `addons\calico.yaml`, chờ DaemonSet và node Ready | Không tham số |
| `kubectl get pods -n kube-system -l k8s-app=calico-node -o wide` | Liệt kê pod Calico trên từng node | `-l`: lọc theo label selector |
| `kubectl get nodes` | Xem trạng thái node (Ready/NotReady) | Không tham số |
| `kubectl get ippools.crd.projectcalico.org default-ipv4-ippool -o yaml` | Xem đối tượng IPPool | Tên đầy đủ của CRD là `ippools.crd.projectcalico.org`; `-o yaml`: in toàn bộ spec |
| `kubectl get ... -o jsonpath="cidr={.spec.cidr} ..."` | Lấy đúng vài trường cần xem | `-o jsonpath`: trích giá trị theo đường dẫn JSON |
| `kubectl -n demo get pods -o wide` | Xem pod demo và node chạy chúng | `-n demo`: namespace |
| `kubectl -n netpol-demo exec client-allowed -- wget ...` | Chạy lệnh trong pod | `exec <pod> --`: dấu `--` ngăn kubectl hiểu nhầm cờ của lệnh bên trong |
| `wget -q -T 3 -O - URL` | Tải nội dung URL | `-q`: không in log; `-T 3`: timeout 3 giây; `-O -`: ghi ra stdout |
| `\| Select-String "..."` | Lọc dòng có chuỗi cần tìm (PowerShell) | Dòng đầu vào được giữ nếu khớp chuỗi |

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl get ippools.crd.projectcalico.org default-ipv4-ippool -o jsonpath=...
cidr=192.168.0.0/16 blockSize=26 ipip=Always vxlan=Never natOutgoing=true

$ kubectl get pods -n kube-system -l k8s-app=calico-node -o wide
calico-node-2fmfr  1/1 Running  1 restart  172.19.0.3  k8s-lab-worker
calico-node-5wjdq  1/1 Running  2 restarts 172.19.0.2  k8s-lab-worker2
calico-node-t28px  1/1 Running  1 restart  172.19.0.4  k8s-lab-control-plane

$ kubectl -n demo get pods -o wide   (IP pod theo node)
web-...-7qfmb   192.168.126.145  k8s-lab-worker2
web-...-dcjw4   192.168.217.178  k8s-lab-worker
redis-0         192.168.217.172  k8s-lab-worker         (đổi thành .179 sau khi tạo lại, xem Bài 7)
node-agent-9bj4d 192.168.107.205 k8s-lab-control-plane

$ Test liên node: pod web (worker2) gọi pod web (worker) bằng IP pod
<h1>Kubernetes Lab - Web</h1>
```

**Giải thích output:**
- **`cidr=192.168.0.0/16`:** toàn bộ dải IP pod của cụm. Khớp với `podSubnet` ở Bài 1.
- **`blockSize=26`:** mỗi node được cấp một khối /26 (64 địa chỉ). Trong output, các pod trên cùng một node có IP cùng tiền tố (ví dụ worker là `192.168.217.x`, worker2 là `192.168.126.x`). Đây là khối IP của từng node.
- **`ipip=Always` và `vxlan=Never`:** traffic giữa các node được đóng gói IPIP. Calico không dùng VXLAN.
- **`IP 172.19.0.x` của calico-node:** là IP của node (mạng Docker), không phải IP pod. calico-node dùng IP này để các node nói chuyện với nhau.
- **`RESTARTS`:** calico-node đã restart 1–2 lần cùng lúc với các pod hệ thống khác (xem Bài 2). Pod vẫn `1/1 Running`.
- **Test liên node thành công:** đây là bằng chứng traffic đi qua tunnel IPIP giữa `worker2` và `worker`.
- **Lưu ý về bài tập:** trong lần chạy này, `client-allowed` và `server` đều nằm trên `k8s-lab-worker`, nên chúng không phải "khác node" như ghi chú cũ. Muốn test liên node thật, dùng cặp pod web như trên.

## Xác minh

Kết quả mong đợi:

- `.\scripts\03-install-calico.ps1` kết thúc với `daemon set "calico-node" successfully rolled out` và cả 3 node `Ready`.
- `kubectl get pods -n kube-system -l k8s-app=calico-node -o wide`: 3 pod `1/1 Running`, node control-plane/worker/worker2.
- IP Pool:
  ```text
  cidr=192.168.0.0/16 blockSize=26 ipip=Always vxlan=Never natOutgoing=true
  ```
- Pod trong `demo` có IP dạng `192.168.x.y`; các pod nằm trên các node khác nhau vẫn gọi nhau thành công (`Welcome to nginx`).

Kiểm tra nhanh IPPool bằng lệnh:

```powershell
kubectl get ippools.crd.projectcalico.org default-ipv4-ippool -o jsonpath="cidr={.spec.cidr} blockSize={.spec.blockSize} ipip={.spec.ipipMode}"
```

## Đáp án

- Script: `scripts/03-install-calico.ps1` (apply `addons/calico.yaml`, chờ `ds/calico-node`, `deploy/calico-kube-controllers`, node Ready).
- Manifest: `addons/calico.yaml` — dòng cấu hình đáng chú ý:
  ```yaml
  - name: CALICO_IPV4POOL_CIDR
    value: "192.168.0.0/16"
  - name: CALICO_IPV4POOL_IPIP
    value: "Always"
  ```
- Muốn test liên node rõ hơn: `kubectl -n demo get pods -o wide`, chọn 2 pod ở 2 node khác nhau rồi dùng `wget`/`curl` từ pod này tới Service hoặc IP pod kia.
- Nếu node vẫn `NotReady`: xem `kubectl -n kube-system logs ds/calico-node` và chắc chắn `podSubnet` trong `cluster/kind-config.yaml` là `192.168.0.0/16`.
