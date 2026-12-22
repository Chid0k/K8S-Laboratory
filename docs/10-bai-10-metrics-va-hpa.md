# Bài 10 — metrics-server và HPA

## Mục tiêu

- Hiểu metrics-server cung cấp số liệu CPU/RAM cho `kubectl top` và HPA.
- Cấu hình HorizontalPodAutoscaler (autoscaling/v2) theo CPU.
- Quan sát autoscaling thật: tăng replica khi có tải, giảm khi hết tải.

## Nội dung chính

- **metrics-server**: Helm release `metrics-server` (chart 3.14.0, app 0.9.0) trong `kube-system`; values thêm `--kubelet-insecure-tls` vì kubelet của kind dùng chứng chỉ tự ký. Lấy mẫu 15 giây/lần.
- **HPA `demo/web`** (`manifests/18-hpa-web.yaml`):
  - `minReplicas: 2`, `maxReplicas: 6`.
  - Chỉ số: CPU trung bình `50%` so với **requests** của pod web (`requests.cpu: 30m`) → ngưỡng ~15m CPU/pod.
  - `behavior`: scaleUp ổn định 15s, thêm tối đa 2 pod/30s; scaleDown ổn định 60s, giảm 50%/30s (rút ngắn để lab dễ thấy).
- **Loadgen** (`manifests/19-loadgen-web.yaml`): Deployment 4 pod busybox, mỗi pod chạy 10 lệnh `wget` song song liên tục vào `http://web.demo.svc.cluster.local/`; có thể bật/tắt độc lập.

## Lý thuyết và khái niệm

- **metrics-server:** thu thập CPU/RAM của pod và node từ kubelet, cung cấp qua API `metrics.k8s.io`. Đây là nguồn dữ liệu cho `kubectl top` và HPA.
- **kubectl top:** xem mức sử dụng hiện tại của node và pod.
- **HorizontalPodAutoscaler (HPA):** tự tăng/giảm số replica của Deployment theo metric.
- **Công thức HPA:** `desiredReplicas = ceil(currentReplicas × currentMetric / targetMetric)`. Ví dụ: 2 pod, CPU trung bình 173% so với mục tiêu 50% thì số pod mong muốn là `ceil(2 × 173 / 50) = 7`, rồi bị giới hạn bởi `maxReplicas`.
- **Phần trăm CPU:** tính theo `requests.cpu`, không theo giới hạn cứng. Vì vậy `requests` (Bài 6) là điều kiện bắt buộc để HPA hoạt động.
- **behavior / stabilization window:** cấu hình tốc độ và độ trễ khi scale up/down, tránh dao động liên tục.
- **Loadgen:** Deployment tạo tải giả để test autoscaling.

**Nhắc lại:** `resources.requests.cpu: 30m` của Deployment `web` (Bài 6) là mốc tính phần trăm; `maxReplicas` có thể bị giới hạn bởi ResourceQuota (Bài 8) nếu namespace có quota.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem metrics và HPA
kubectl top nodes
kubectl -n demo top pods
kubectl -n demo get hpa web

# 2. Chạy kịch bản test tự động (~4 phút): bật loadgen, chờ scale-up, tắt loadgen, chờ scale-down
.\scripts\07-test-hpa.ps1

# 3. Hoặc làm thủ công trong 2 terminal
kubectl apply -f .\manifests\19-loadgen-web.yaml
kubectl -n demo get hpa web -w

# Khi thấy replica tăng, bỏ tải:
kubectl -n demo delete deployment loadgen
# Tiếp tục theo dõi tới khi replica trở lại 2
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl top nodes` | Xem CPU/RAM của node | Cần metrics-server đang chạy |
| `kubectl -n demo top pods` | Xem CPU/RAM của pod trong `demo` | `-n demo`: namespace |
| `kubectl -n demo get hpa web` | Xem trạng thái HPA | Cột TARGETS: `hiện tại/mục tiêu`; MINPODS, MAXPODS, REPLICAS |
| `.\scripts\07-test-hpa.ps1` | Chạy kịch bản: bật tải, chờ scale up, tắt tải, chờ scale down | Không tham số; mất khoảng 3–5 phút |
| `kubectl apply -f .\manifests\19-loadgen-web.yaml` | Bật tải | Tạo Deployment `loadgen` |
| `kubectl -n demo get hpa web -w` | Theo dõi HPA theo thời gian thực | `-w` (`--watch`): in dòng mới khi có thay đổi; nhấn Ctrl+C để dừng |
| `kubectl -n demo delete deployment loadgen` | Tắt tải | Không tham số |
| `kubectl -n demo patch hpa web --type=merge -p '{...}'` | Sửa một phần của HPA | `--type=merge`: gộp trường; `-p`: nội dung JSON patch |

**Ghi nhớ:** `TARGETS <unknown>` thường chỉ là chưa đủ dữ liệu, chờ 15–30 giây.

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl top nodes
k8s-lab-control-plane   374m   2%    2410Mi  15%
k8s-lab-worker          503m   3%    2185Mi  13%
k8s-lab-worker2         173m   1%    1589Mi  10%

$ kubectl -n demo top pods
redis-0  6m 7Mi   web-...  1m 12Mi   web-...  1m 13Mi   node-agent-...  0m 3Mi

$ .\scripts\07-test-hpa.ps1
[hpa-up t=15s]   cpu: 3%/50%     replicas=2 ready=2
[hpa-up t=30s]   cpu: 141%/50%   replicas=4 ready=2
[hpa] removing load generator
[hpa-down t=15s] cpu: 155%/50%   replicas=4 ready=4
[hpa-down t=30s] cpu: 107%/50%   replicas=6 ready=5
[hpa-down t=60s] cpu: 11%/50%    replicas=6 ready=6
[hpa-down t=105s] cpu: 3%/50%    replicas=3 ready=3
[hpa-down t=135s] cpu: 3%/50%    replicas=2 ready=2
[hpa] PASS: scaled up to >=4 and scaled back to 2

$ patch maxReplicas=4 → horizontalpodautoscaler.autoscaling/web patched   (MAXPODS 4)
$ apply lại manifest  → MAXPODS 6
```

**Giải thích output:**
- **`top nodes` dùng số liệu của metrics-server:** `CPU(%)` là phần trăm so với tổng CPU của node (16 core). Node đang rảnh.
- **`top pods`:** pod `web` chỉ dùng khoảng 1m CPU lúc nghỉ, nên HPA ở mức `3%/50%`.
- **`cpu: 141%/50%`:** 141% là phần trăm theo `requests.cpu: 30m`, không phải theo core. Vì vậy 141% nghĩa là pod đang dùng khoảng 42m, cao gấp đôi mức `requests` (Bài 6).
- **Scale up 2 → 4 trong 30 giây:** đây là chính sách `thêm tối đa 2 pod/30s` trong `behavior`. HPA tính muốn 6 pod (`ceil(2 × 141/50) = 6`), nhưng chỉ được thêm 2 pod mỗi 30 giây.
- **Scale down chậm hơn:** mất khoảng 2 phút để về 2 pod. Đó là do `stabilizationWindowSeconds: 60` và giới hạn giảm 50% mỗi 30 giây, nhằm tránh dao động.
- **`patch` cần escape nháy:** lệnh gốc trong tài liệu lỗi trên PowerShell 5.1. Đã sửa ở phần Luyện tập.

## Xác minh

Kết quả mong đợi (từ lần chạy thực tế của `07-test-hpa.ps1`):

```text
[hpa-up t=15s]   cpu: 3%/50%     replicas=2 ready=2
[hpa-up t=30s]   cpu: 60%/50%    replicas=3 ready=2
[hpa-up t=45s]   cpu: 173%/50%   replicas=4 ready=3
[hpa-down t=75s] cpu: 11%/50%    replicas=6 ready=6
[hpa-down t=120s] cpu: 3%/50%    replicas=3 ready=3
[hpa-down t=150s] cpu: 3%/50%    replicas=2 ready=2
[hpa] PASS: scaled up to >=4 and scaled back to 2
```

- `kubectl top nodes` và `kubectl -n demo top pods` trả số liệu (không lỗi).
- HPA hiển thị `TARGETS` dạng `3%/50%`, không còn `<unknown>/50%` (nếu còn `<unknown>`, chờ 15–30 giây cho metrics-server lấy mẫu).
- Sau khi bỏ tải, HPA giảm dần về 2 replica (có độ trễ do stabilization window 60 giây + chu kỳ metrics).

## Luyện tập thêm và đáp án

Đổi `maxReplicas` của HPA xuống 4, bật loadgen và xác nhận Deployment không vượt quá 4 pod; sau đó khôi phục cấu hình.

```powershell
# PowerShell 5.1: phải escape nháy kép trong JSON, nếu không báo "invalid JSON patch"
kubectl -n demo patch hpa web --type=merge -p '{\"spec\":{\"maxReplicas\":4}}'
kubectl -n demo get hpa web
kubectl apply -f .\manifests\18-hpa-web.yaml   # khôi phục maxReplicas=6
```

- Kết quả mong đợi: cột `MAXPODS` đổi thành 4; dưới tải, số replica tối đa là 4; sau khi apply lại manifest trở về 6.
- Đáp án chính thức: `manifests/18-hpa-web.yaml`, `manifests/19-loadgen-web.yaml`, `manifests/helm/metrics-server-values.yaml`, `scripts/07-test-hpa.ps1`.
