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

# 5. Kiểm tra pod nói chuyện liên node (client-allowed ở node này gọi server ở node khác)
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
