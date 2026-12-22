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
kubectl -n demo patch hpa web --type=merge -p '{"spec":{"maxReplicas":4}}'
kubectl -n demo get hpa web
kubectl apply -f .\manifests\18-hpa-web.yaml   # khôi phục maxReplicas=6
```

- Kết quả mong đợi: cột `MAXPODS` đổi thành 4; dưới tải, số replica tối đa là 4; sau khi apply lại manifest trở về 6.
- Đáp án chính thức: `manifests/18-hpa-web.yaml`, `manifests/19-loadgen-web.yaml`, `manifests/helm/metrics-server-values.yaml`, `scripts/07-test-hpa.ps1`.
