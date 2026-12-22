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

## Lý thuyết và khái niệm

- **Pod template:** phần `template` trong Deployment/StatefulSet/DaemonSet, mô tả pod sẽ được tạo.
- **ReplicaSet:** đảm bảo đủ số pod. Deployment không tạo pod trực tiếp mà tạo ReplicaSet, rồi ReplicaSet tạo pod.
- **Deployment:** workload cho ứng dụng không cần danh tính cố định. Hỗ trợ **rolling update** (thay dần pod cũ bằng pod mới) và **rollback** (quay lại revision trước). `maxUnavailable: 0` nghĩa là không giảm số pod sẵn sàng trong lúc cập nhật.
- **StatefulSet:** workload cho ứng dụng có trạng thái. Pod có tên cố định (`redis-0`), volume riêng qua `volumeClaimTemplates`, và được tạo/xóa theo thứ tự.
- **DaemonSet:** chạy đúng một pod trên mỗi node (hoặc mỗi node khớp điều kiện). Dùng cho agent như node-exporter, log collector.
- **Job:** chạy một tác vụ đến khi hoàn thành. `backoffLimit` là số lần thử lại tối đa khi lỗi.
- **CronJob:** tạo Job theo lịch cron (`*/1 * * * *` = mỗi phút). `concurrencyPolicy: Forbid` không cho chạy chồng job mới khi job cũ chưa xong.
- **ConfigMap:** lưu cấu hình không bí mật, mount vào pod như file hoặc biến môi trường.
- **Secret:** lưu dữ liệu nhạy cảm (mật khẩu, token), được mã hóa base64 trong etcd. `stringData` cho phép viết giá trị thường, K8s tự đổi sang base64.
- **Probe:** kiểm tra sức khỏe container.
  - **readinessProbe:** pod chưa sẵn sàng thì không nhận traffic từ Service.
  - **livenessProbe:** pod không khỏe thì kubelet khởi động lại container.
- **resources.requests / limits:** `requests` là lượng tài nguyên tối thiểu để lập lịch; `limits` là mức trần. HPA (Bài 10) tính phần trăm CPU dựa trên `requests`.
- **PodDisruptionBudget (PDB):** giới hạn số pod được phép tạm dừng khi bảo trì (như `kubectl drain`).
- **podAntiAffinity:** ưu tiên đặt các pod cùng ứng dụng lên các node khác nhau.

**Nhắc lại:** Pod và label từ Bài 0; Service dùng `selector` để chọn pod đã nói ở Bài 4; Secret và ConfigMap được dùng trong Deployment này.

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

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl -n demo get deploy,rs,pods,statefulset,daemonset,job,cronjob,pdb -o wide` | Xem nhiều loại workload cùng lúc | `rs` là ReplicaSet; `pdb` là PodDisruptionBudget |
| `kubectl -n demo exec deploy/web -- cat ...` | Đọc file trong một pod của Deployment | `deploy/web`: chọn một pod của Deployment `web` |
| `kubectl -n demo exec deploy/web -- printenv \| Select-String "APP_"` | Liệt kê biến môi trường của pod, lọc theo tiền tố | `printenv`: in biến môi trường |
| `kubectl -n demo logs job/db-migrate` | Xem log của Job | `logs job/<tên>`: log của pod thuộc Job |
| `kubectl -n demo get jobs -l app=report` | Liệt kê Job do CronJob `report` tạo ra | `-l app=report`: chọn theo label |
| `kubectl -n demo get jobs ... --sort-by=.metadata.creationTimestamp -o jsonpath="{.items[-1:].metadata.name}"` | Lấy tên Job mới nhất | `--sort-by`: sắp xếp theo trường; `jsonpath "{.items[-1:]...}"`: phần tử cuối |
| `kubectl -n demo set env deploy/web DEMO_VERSION=v2` | Đặt biến môi trường, tạo revision mới | `set env <kind>/<tên> KEY=VALUE`: sửa pod template |
| `kubectl -n demo rollout status deploy/web --timeout 120s` | Chờ rollout hoàn tất | `--timeout`: thời gian chờ tối đa |
| `kubectl -n demo rollout history deploy/web` | Xem danh sách revision | Không tham số |
| `kubectl -n demo rollout undo deploy/web` | Quay lại revision trước | Mặc định quay lại một bước; `--to-revision=N` để chọn revision |
| `kubectl -n demo create job report-manual --from=cronjob/report` | Tạo Job thủ công từ CronJob | `--from=cronjob/<tên>`: dùng template của CronJob |
| `kubectl -n demo wait --for=condition=complete job/report-manual --timeout 60s` | Chờ Job hoàn thành | `--for=condition=<trạng thái>`; `--timeout`: thời gian tối đa |
| `kubectl -n demo delete job report-manual` | Xóa Job thử nghiệm | Không tham số |

**Lưu ý:** cảnh báo về annotation `last-applied-configuration` khi `rollout undo` là bình thường, không phải lỗi.

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl -n demo get deploy,rs,pods,statefulset,daemonset,job,cronjob,pdb -o wide
deployment.apps/web          2/2  2  2  nginx:1.27-alpine  selector app=web
replicaset.apps/web-658b...  2/2  2  2                    (revision hiện tại)
replicaset.apps/web-68d6...  0/0  0  0                    (revision cũ, còn giữ để rollback)
statefulset.apps/redis       1/1  redis:7-alpine
daemonset.apps/node-agent    3    3  3  3  3  busybox:1.36
job.batch/db-migrate         Complete  1/1  17s
cronjob.batch/report         */1 * * * *  SUSPEND False  ACTIVE 0  LAST SCHEDULE 48s
poddisruptionbudget/web-pdb  MIN AVAILABLE 1  ALLOWED DISRUPTIONS 1

$ kubectl -n demo logs job/db-migrate
Running database migration...
Migration completed.

$ kubectl -n demo exec deploy/web -- printenv | Select-String "APP_"
APP_PASSWORD=demo-pass-123
APP_USER=demo

$ kubectl -n demo set env deploy/web DEMO_VERSION=v2
deployment "web" successfully rolled out
REVISION  CHANGE-CAUSE
3         <none>
4         <none>

$ kubectl -n demo rollout undo deploy/web
deployment.apps/web rolled back
(printenv | Select-String "DEMO_VERSION") → không có dòng nào

$ kubectl -n demo create job report-manual --from=cronjob/report
job.batch/report-manual condition met
Report generated at Tue Dec 22 03:01:36 UTC 2026
```

**Giải thích output:**
- **Hai ReplicaSet:** `web-658b...` có 2 pod (revision hiện tại), `web-68d6...` về 0 (revision cũ). Deployment giữ ReplicaSet cũ để `rollout undo` có thể quay lại nhanh.
- **`redis` StatefulSet `1/1`:** tên pod cố định `redis-0`, không có hậu tố ngẫu nhiên như pod của Deployment.
- **`daemonset node-agent 3 3 3`:** `DESIRED = CURRENT = READY = 3`, nghĩa là mỗi node đúng một pod.
- **`db-migrate COMPLETIONS 1/1`:** Job đã chạy xong một lần. Pod của Job ở trạng thái `Completed`, không tự restart.
- **Tên Job của CronJob** (`report-29965138`, `report-29965139`...): hậu tố là số phút kể từ epoch, nên tăng dần theo mỗi lần chạy.
- **`ALLOWED DISRUPTIONS 1`:** PDB cho phép tạm dừng 1 pod web khi bảo trì, vì còn 2 pod và `MIN AVAILABLE` là 1.
- **Rollout:** `set env` tạo revision mới (3, 4). `rollout undo` quay lại revision trước, và biến `DEMO_VERSION` biến mất khỏi pod. Cảnh báo `last-applied-configuration` là bình thường khi dùng `kubectl set env` cùng `kubectl apply`.
- **Job thủ công:** log có đúng một dòng `Report generated at ...`, đúng như mô tả CronJob.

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
