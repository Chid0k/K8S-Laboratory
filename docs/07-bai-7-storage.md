# Bài 7 — Storage: StorageClass, PVC và dữ liệu bền vững

## Mục tiêu

- Hiểu StorageClass, PersistentVolume (PV), PersistentVolumeClaim (PVC).
- Thấy dữ liệu của StatefulSet Redis còn nguyên sau khi pod bị xóa.

## Nội dung chính

- kind cài sẵn `StorageClass standard` (provisioner `rancher.io/local-path`, chế độ `WaitForFirstConsumer`, reclaim `Delete`). Đây là thành phần cấp phát volume động tương đương CSI/cloud disk ở hệ thống lớn.
- StatefulSet `redis` (`manifests/08-statefulset-redis.yaml`) dùng `volumeClaimTemplates` tên `data`, nên tạo PVC `data-redis-0` (1Gi, RWO, class `standard`), mount vào `/data`.
- Redis chạy với `--appendonly yes` để ghi dữ liệu xuống đĩa (AOF).
- Vì volume local nằm trên một node, PV có ràng buộc node; khi pod `redis-0` được tạo lại, nó phải quay lại đúng node cũ để dùng dữ liệu.

## Lý thuyết và khái niệm

- **Volume:** thư mục gắn vào pod. Dữ liệu trong container bình thường mất khi container bị xóa, volume thì không (tùy loại).
- **PersistentVolume (PV):** tài nguyên lưu trữ thực tế trong cụm, do admin hoặc provisioner tạo.
- **PersistentVolumeClaim (PVC):** yêu cầu lưu trữ của ứng dụng (dung lượng, access mode). K8s ghép PVC với PV phù hợp, gọi là **Bound**.
- **StorageClass:** định nghĩa "loại" lưu trữ và cách tạo PV tự động (dynamic provisioning). Lab dùng `standard` do kind cài sẵn.
- **Access mode:**
  - `ReadWriteOnce` (RWO): một node đọc/ghi.
  - `ReadWriteMany` (RWX): nhiều node đọc/ghi.
  - `ReadOnlyMany` (ROX): nhiều node chỉ đọc.
- **reclaimPolicy `Delete`:** khi xóa PVC, PV và dữ liệu cũng bị xóa.
- **volumeBindingMode `WaitForFirstConsumer`:** PVC chỉ được gắn PV sau khi có pod dùng. PVC `Pending` trong trường hợp này là bình thường.
- **local-path provisioner:** tạo PV là thư mục trên node. Vì vậy PV bị ràng buộc với một node cụ thể.
- **volumeClaimTemplates:** cơ chế của StatefulSet để tự tạo PVC riêng cho mỗi pod (`data-redis-0`).

**Nhắc lại:** StatefulSet và tên pod cố định từ Bài 6; StorageClass chỉ cho pod trên đúng node giữ PV, khác với Deployment không có trạng thái.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem StorageClass, PVC, PV
kubectl get sc
kubectl -n demo get pvc
kubectl get pv

# 2. Ghi dữ liệu vào Redis
kubectl -n demo exec redis-0 -- redis-cli SET lab:key "hello-persistent"
kubectl -n demo exec redis-0 -- redis-cli GET lab:key

# 3. Xóa pod redis-0 (StatefulSet sẽ tạo lại)
kubectl -n demo delete pod redis-0
kubectl -n demo wait --for=condition=Ready pod/redis-0 --timeout 120s

# 4. Đọc lại dữ liệu sau khi pod được tạo lại
kubectl -n demo exec redis-0 -- redis-cli GET lab:key
kubectl -n demo get pod redis-0 -o wide
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl get sc` | Liệt kê StorageClass | `sc` là `storageclass`; `(default)` đánh dấu class mặc định |
| `kubectl -n demo get pvc` | Liệt kê PVC trong `demo` | Cột STATUS: `Bound`, `Pending`... |
| `kubectl get pv` | Liệt kê PersistentVolume (cấp cụm, không theo namespace) | Không tham số |
| `kubectl -n demo exec redis-0 -- redis-cli SET lab:key "..."` | Ghi dữ liệu vào Redis | `redis-cli SET <key> <value>`: lệnh Redis |
| `kubectl -n demo exec redis-0 -- redis-cli GET lab:key` | Đọc dữ liệu | `GET <key>` |
| `kubectl -n demo delete pod redis-0` | Xóa pod; StatefulSet tạo lại pod mới cùng tên | Dữ liệu vẫn ở PVC |
| `kubectl -n demo wait --for=condition=Ready pod/redis-0 --timeout 120s` | Chờ pod Ready | `--for=condition=Ready`; `--timeout` |
| `kubectl -n demo get pod redis-0 -o wide` | Xem node đang chạy pod | `-o wide`: thêm cột NODE |

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl get sc
standard (default)   rancher.io/local-path   Delete   WaitForFirstConsumer   false

$ kubectl -n demo get pvc
data-redis-0   Bound   pvc-f9786e5d-...   1Gi   RWO   standard

$ kubectl get pv
pvc-f9786e5d-...   1Gi   RWO   Delete   Bound   demo/data-redis-0   standard

$ redis-cli GET lab:key                  →  hello-persistent
$ kubectl -n demo delete pod redis-0     →  pod "redis-0" deleted
$ kubectl -n demo wait ... pod/redis-0   →  condition met
$ redis-cli GET lab:key                  →  hello-persistent      (dữ liệu còn nguyên)
$ kubectl -n demo get pod redis-0 -o wide
redis-0   1/1  Running  0  7s   192.168.217.179   k8s-lab-worker

$ Luyện tập thêm: manual-pvc Bound; pvc-test ghi file rồi đọc → data-ok
```

**Giải thích output:**
- **`(default)`:** StorageClass mặc định, PVC không khai báo `storageClassName` sẽ dùng class này.
- **`RECLAIMPOLICY Delete`:** xóa PVC thì PV và dữ liệu cũng bị xóa. Đây là lý do không nên xóa PVC của Redis nếu cần giữ dữ liệu.
- **`WaitForFirstConsumer`:** PV chỉ được tạo khi có pod dùng PVC. Nếu thấy PVC `Pending` trước khi có pod, đó là bình thường.
- **`Bound` và `CLAIM demo/data-redis-0`:** cặp PVC-PV đã ghép đôi.
- **IP pod đổi, dữ liệu không đổi:** trước khi xóa, `redis-0` có IP `192.168.217.172`; sau khi tạo lại có IP `.179`, nhưng vẫn cùng node `k8s-lab-worker` và cùng PV. Đây là điểm cốt lõi: **volume gắn với PVC, không gắn với IP pod**.
- **`manual-pvc` chuyển sang `Bound`** sau khi `pvc-test` mount nó, đúng với `WaitForFirstConsumer`. Sau khi xóa pod và PVC, dữ liệu `data-ok` cũng biến mất.

## Xác minh

Kết quả mong đợi:

- `kubectl get sc` có `standard (default)`, provisioner `rancher.io/local-path`, `WaitForFirstConsumer`.
- PVC `data-redis-0` ở trạng thái `Bound`, dung lượng `1Gi`, access mode `RWO`.
- Trước khi xóa pod: `GET lab:key` → `"hello-persistent"`.
- Sau khi xóa pod: pod `redis-0` chạy lại (1/1 Running), `GET lab:key` vẫn → `"hello-persistent"`.
- Pod `redis-0` sau khi tạo lại vẫn nằm trên cùng node với trước đó (do PV local ràng buộc node).

## Luyện tập thêm và đáp án

Tự tạo PVC `manual-pvc` (1Gi, class `standard`) và pod `pvc-test` mount PVC đó, ghi file vào volume rồi kiểm tra.

**Đáp án:**

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: manual-pvc
  namespace: demo
spec:
  accessModes: ["ReadWriteOnce"]
  storageClassName: standard
  resources:
    requests:
      storage: 1Gi
---
apiVersion: v1
kind: Pod
metadata:
  name: pvc-test
  namespace: demo
spec:
  containers:
    - name: app
      image: busybox:1.36
      command: ["sh", "-c", "echo data-ok > /data/test.txt && sleep 3600"]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: manual-pvc
```

```powershell
kubectl -n demo wait --for=condition=Ready pod/pvc-test --timeout 90s
kubectl -n demo get pvc manual-pvc
kubectl -n demo exec pvc-test -- cat /data/test.txt
# Kết quả: data-ok; PVC manual-pvc chuyển Bound (WaitForFirstConsumer chỉ bind khi có pod dùng)
kubectl -n demo delete pod pvc-test
kubectl -n demo delete pvc manual-pvc
```

- Đáp án chính thức: `manifests/08-statefulset-redis.yaml`.
- Lưu ý: với `WaitForFirstConsumer`, PVC mới tạo sẽ `Pending` cho tới khi có pod sử dụng — đó là hành vi đúng, không phải lỗi.
