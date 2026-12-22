# Bài 6 — Workloads: Deployment, StatefulSet, DaemonSet, Job, CronJob

## Mục tiêu

- Hiểu và kiểm tra các loại workload chính trong Kubernetes.
- Biết cách cấu hình ConfigMap, Secret, probe, rolling update, PDB.
- Chạy và kiểm tra Job, CronJob.

## Nội dung chính (namespace `demo`)

| Manifest | Tài nguyên | Điểm chính |
|---|---|---|
| `01-namespace-demo.yaml` | Namespace `demo` | Chứa toàn bộ ứng dụng mẫu |
| `02-configmap-web.yaml` | ConfigMap `web-content` | File `index.html` mount vào nginx |
| `03-secret-app.yaml` | Secret `app-secret` | `APP_USER`, `APP_PASSWORD` (stringData) |
| `04-deployment-web.yaml` | Deployment `web` (2 replica) | RollingUpdate `maxUnavailable: 0`, readiness/liveness probe `/`, envFrom Secret, mount ConfigMap bằng `subPath`, anti-affinity ưu tiên trải pod khác node |
| `05-service-web.yaml` | Service `web` (ClusterIP) | Backend cho Ingress |
| `06-service-web-nodeport.yaml` | Service `web-nodeport` (NodePort 30080) | Truy cập trực tiếp từ host |
| `07-pdb-web.yaml` | PDB `web-pdb` | `minAvailable: 1` — luôn giữ ít nhất 1 pod khi drain |
| `08-statefulset-redis.yaml` | StatefulSet `redis` + Service headless | 1 replica `redis-0`, PVC 1Gi (xem Bài 7) |
| `09-daemonset-node-agent.yaml` | DaemonSet `node-agent` | Chạy đúng 3 pod, mỗi node 1 pod, có toleration control-plane |
| `10-job-migrate.yaml` | Job `db-migrate` | Chạy 1 lần, `backoffLimit: 2`, in thông báo migration |
| `11-cronjob-report.yaml` | CronJob `report` | `*/1 * * * *`, `concurrencyPolicy: Forbid`, giữ 3 job thành công |

Deployment `web` có `resources.requests.cpu: 30m` — đây là mốc để HPA tính % CPU ở Bài 10.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem toàn bộ workload trong demo
kubectl -n demo get deploy,rs,pods,statefulset,daemonset,job,cronjob,pdb -o wide

# 2. Kiểm tra ConfigMap và Secret đã được đưa vào pod
kubectl -n demo exec deploy/web -- cat /usr/share/nginx/html/index.html
kubectl -n demo exec deploy/web -- printenv | Select-String "APP_"

# 3. Xem log Job và CronJob
kubectl -n demo logs job/db-migrate
kubectl -n demo get jobs -l app=report
$j = kubectl -n demo get jobs -l app=report --sort-by=.metadata.creationTimestamp -o jsonpath="{.items[-1:].metadata.name}"
kubectl -n demo logs job/$j

# 4. Rolling update và rollback
kubectl -n demo set env deploy/web DEMO_VERSION=v2
kubectl -n demo rollout status deploy/web --timeout 120s
kubectl -n demo rollout history deploy/web
kubectl -n demo rollout undo deploy/web
kubectl -n demo rollout status deploy/web --timeout 120s
kubectl -n demo exec deploy/web -- printenv | Select-String "DEMO_VERSION"

# 5. Tạo job thủ công từ CronJob
kubectl -n demo create job report-manual --from=cronjob/report
kubectl -n demo wait --for=condition=complete job/report-manual --timeout 60s
kubectl -n demo logs job/report-manual
kubectl -n demo delete job report-manual
```

## Xác minh

Kết quả mong đợi:

- Deployment `web` có 2 pod `Running` (thường 1 pod trên worker, 1 pod trên worker2), mỗi pod 1/1 Ready.
- DaemonSet `node-agent` có 3 pod, mỗi node 1 pod.
- StatefulSet `redis` có pod `redis-0` 1/1 Running.
- Job `db-migrate`: `COMPLETIONS 1/1`, `STATUS Complete`; log có `Migration completed.`.
- CronJob `report` tạo job mỗi phút, các job cũ ở trạng thái `Complete`, log dạng `Report generated at Mon Dec 21 10:02:29 UTC 2026`.
- PDB `web-pdb`: `MIN AVAILABLE=1`, `ALLOWED DISRUPTIONS=1`.
- Sau `set env ... DEMO_VERSION=v2`, revision mới xuất hiện trong `rollout history`; sau `rollout undo`, pod không còn biến `DEMO_VERSION`.
- Job thủ công `report-manual` chạy xong và in 1 dòng `Report generated at ...`.

## Đáp án

- Các manifest: `manifests/02-configmap-web.yaml` … `manifests/11-cronjob-report.yaml`.
- Rolling update/undo: dùng `kubectl set env` (tạo revision mới) rồi `kubectl rollout undo` để quay lại; cảnh báo về annotation `last-applied-configuration` khi undo là bình thường.
- Job thủ công từ CronJob dùng `kubectl create job <tên> --from=cronjob/report` (đã kiểm chứng chạy thành công).
- ConfigMap mount bằng `subPath` **không tự cập nhật** khi sửa ConfigMap; muốn nhận nội dung mới phải `kubectl -n demo rollout restart deploy/web` (hoặc mount cả thư mục). Đây là điểm cần nhớ khi vận hành.
