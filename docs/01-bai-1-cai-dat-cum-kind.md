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
