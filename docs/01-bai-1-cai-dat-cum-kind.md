# Bài 1 — Tạo cụm kind 3 node và kubeconfig trong lab

## Mục tiêu

- Hiểu cách tạo cụm Kubernetes nhiều node bằng kind.
- Biết cổng nào được mở từ Windows vào cụm và kubeconfig được lưu ở đâu.
- Biết vì sao sau khi tạo cụm node ở trạng thái `NotReady`.

## Nội dung chính

Cấu hình cụm nằm ở `cluster/kind-config.yaml`:

```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  ipFamily: ipv4
  disableDefaultCNI: true          # để cài Calico ở Bài 3
  podSubnet: "192.168.0.0/16"
  serviceSubnet: "10.96.0.0/12"
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:             # cổng Windows -> cổng node control-plane
      - containerPort: 80
        hostPort: 80
      - containerPort: 443
        hostPort: 443
      - containerPort: 30080
        hostPort: 30080
  - role: worker
  - role: worker
```

Giải thích nhanh:

- **1 control-plane + 2 worker** = 3 container Docker, là 3 node Kubernetes.
- `disableDefaultCNI: true`: tắt CNI mặc định (kindnet) để cài Calico.
- `podSubnet: 192.168.0.0/16`: dải IP cho pod, khớp với Calico IPPool.
- Label `ingress-ready=true` trên control-plane để ingress-nginx chạy ở đó và mở cổng 80/443.
- `extraPortMappings`: Windows `80/443/30080` → container control-plane `80/443/30080`.
- Kubeconfig được ghi vào `.kube\config` trong lab (không dùng `C:\Users\...\.kube`).

Môi trường lab dùng `scripts/env.ps1` để đặt `HOME`, `PATH`, `KUBECONFIG`, `HELM_*` đều trong `D:\K8S-Lab`.

## Lý thuyết và khái niệm

- **kind (Kubernetes IN Docker):** công cụ tạo cụm K8s thử nghiệm, mỗi "node" là một container Docker. Phù hợp để học và test, không dùng cho production.
- **Cấu hình cụm (kind config):** file YAML mô tả số node, vai trò (`control-plane` hay `worker`), mạng và cổng mở ra ngoài.
- **disableDefaultCNI:** kind mặc định dùng mạng kindnet. Lab tắt nó để cài Calico (Bài 3). Vì vậy node ở trạng thái `NotReady` cho đến khi có CNI.
- **podSubnet / serviceSubnet:** dải IP cho pod và Service. `podSubnet` phải khớp với IPPool của Calico.
- **extraPortMappings:** ánh xạ cổng từ máy Windows vào container node (`hostPort` → `containerPort`).
- **Label `ingress-ready=true`:** nhãn gắn cho node, để ingress-nginx (Bài 5) biết chạy ở đâu.
- **Kubeconfig:** file YAML chứa thông tin kết nối (địa chỉ API server, chứng chỉ, tài khoản). Gồm ba phần: `cluster`, `user`, `context`.
- **Context:** tổ hợp cluster + user + namespace mặc định. `kind-k8s-lab` là context của cụm này.

**Nhắc lại từ Bài 0:** Cụm gồm control plane và worker; lệnh `kubectl` đi qua API server được cấu hình trong kubeconfig.

## Luyện tập

```powershell
Set-Location D:\K8S-Lab
. .\scripts\env.ps1

# 1. Kiểm tra công cụ (kind v0.33.0, helm v3.22.2, kubectl v1.37.0)
.\scripts\01-download-tools.ps1

# 2. Tạo cụm (bỏ qua nếu cụm đã tồn tại)
.\scripts\02-create-cluster.ps1

# 3. Tạo lại cụm từ đầu (tuỳ chọn)
.\scripts\02-create-cluster.ps1 -Recreate
```

Ghi chú khi tự làm lại:

- Lần đầu kind sẽ kéo image `kindest/node:v1.37.0` (khoảng 1 GB).
- Tạo xong, node sẽ `NotReady` cho tới khi cài Calico (Bài 3) — đây là bình thường.
- Nếu cổng 80/443 bị chương trình khác chiếm, sửa `hostPort` trong `cluster/kind-config.yaml` và sửa `controller.hostPort.ports` trong `manifests/helm/ingress-nginx-values.yaml` cho khớp.

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `.\scripts\01-download-tools.ps1` | Tải kind, helm, kubectl (phiên bản cố định) vào `bin\` | Không có tham số |
| `.\scripts\02-create-cluster.ps1` | Tạo cụm `k8s-lab` từ `cluster\kind-config.yaml`, ghi kubeconfig vào `.kube\config` | Bỏ qua nếu cụm đã có |
| `.\scripts\02-create-cluster.ps1 -Recreate` | Xóa cụm cũ rồi tạo lại | `-Recreate`: xóa toàn bộ dữ liệu trong cụm |
| `kind create cluster --name k8s-lab --config ... --kubeconfig ...` | Lệnh gốc mà script gọi | `--name`: tên cụm; `--config`: file cấu hình; `--kubeconfig`: nơi ghi kubeconfig |
| `kind get clusters` | Liệt kê các cụm kind | Không tham số |
| `kind get nodes --name k8s-lab` | Liệt kê node của cụm | `--name`: chọn cụm |
| `kubectl config current-context` | In context đang dùng | Không tham số |
| `kubectl get nodes -o wide` | Xem trạng thái và IP của node | `-o wide`: thêm IP, OS, kernel, runtime |
| `docker ps --filter "name=k8s-lab"` | Liệt kê container đang chạy có tên chứa `k8s-lab` | `--filter`: lọc theo điều kiện (`name=`, `status=`...) |

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kind get clusters
k8s-lab

$ kind get nodes --name k8s-lab
k8s-lab-control-plane
k8s-lab-worker
k8s-lab-worker2

$ kubectl config current-context
kind-k8s-lab

$ docker ps --filter "name=k8s-lab"
NAMES                   PORTS
k8s-lab-control-plane   0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp, 0.0.0.0:30080->30080/tcp,
                        127.0.0.1:55589->6443/tcp
k8s-lab-worker          (không có port mapping)
k8s-lab-worker2         (không có port mapping)
```

**Giải thích output:**
- **`kind get clusters`** chỉ liệt kê tên cụm. Nếu có nhiều cụm kind, mỗi cụm sẽ có một dòng.
- **Ba node** là ba container Docker. Chỉ control-plane có port mapping vì chỉ nó nhận traffic từ Windows.
- **`127.0.0.1:55589->6443`:** cổng `6443` của API server được ánh xạ ra một cổng ngẫu nhiên `55589` trên localhost. Đây là lý do kubeconfig trỏ tới `https://127.0.0.1:55589`. Cổng này có thể đổi khi tạo lại cụm.
- **Kết quả `kind-k8s-lab`:** `kubectl` đang dùng đúng context. Nếu thấy context khác, lệnh sẽ tác động sai cụm.

## Xác minh

```powershell
. .\scripts\env.ps1
kind get clusters
kind get nodes --name k8s-lab
kubectl config current-context
kubectl get nodes -o wide
docker ps --filter "name=k8s-lab"
```

Kết quả mong đợi:

- `kind get clusters` → `k8s-lab`.
- `kind get nodes --name k8s-lab` → `k8s-lab-control-plane`, `k8s-lab-worker`, `k8s-lab-worker2`.
- `kubectl config current-context` → `kind-k8s-lab`.
- 3 node `v1.37.0`; nếu đã cài Calico: `Ready`; nếu mới tạo: `NotReady`.
- Container `k8s-lab-control-plane` có port mapping `0.0.0.0:80->80`, `0.0.0.0:443->443`, `0.0.0.0:30080->30080`.
- Nếu `kubectl` báo lỗi mở `C:\Users\User\.kube\config`: bạn chưa dot-source `env.ps1` (xem Bài 13 — Xử lý sự cố).

## Đáp án

- File cấu hình: `cluster/kind-config.yaml`.
- Script tạo cụm: `scripts/02-create-cluster.ps1` (dùng `kind create cluster --name k8s-lab --config ... --kubeconfig .kube\config`).
- Script tải công cụ: `scripts/01-download-tools.ps1` (kind v0.33.0, helm v3.22.2, kubectl v1.37.0 vào `bin\`).
- Kubeconfig: `D:\K8S-Lab\.kube\config`; context `kind-k8s-lab`.
- Lệnh kiểm tra nhanh: `kind get clusters`, `kind get nodes --name k8s-lab`, `kubectl get nodes -o wide`.
