# Bài 8 — RBAC, ResourceQuota và LimitRange

## Mục tiêu

- Phân quyền theo nguyên tắc tối thiểu (RBAC): ServiceAccount + Role/RoleBinding và ClusterRole/ClusterRoleBinding.
- Giới hạn tài nguyên theo namespace bằng ResourceQuota và LimitRange.

## Nội dung chính

### RBAC (`manifests/16-rbac-demo.yaml`)

| Đối tượng | Phạm vi | Quyền |
|---|---|---|
| ServiceAccount `demo-viewer` (ns `demo`) | Namespace `demo` | `get/list/watch` trên `pods`, `services`, `configmaps` |
| ServiceAccount `node-viewer` (ns `demo`) | Toàn cụm | `get/list/watch` trên `nodes`, `namespaces` |

- Role + RoleBinding dùng cho quyền trong namespace; ClusterRole + ClusterRoleBinding dùng cho quyền toàn cụm.
- Tài khoản mặc định của pod (`default`) không có quyền đọc pod; muốn pod dùng quyền mới thì gán `serviceAccountName`.

### ResourceQuota + LimitRange (`manifests/17-namespace-quota-demo.yaml`)

Namespace `quota-demo`:

- **ResourceQuota `lab-quota`**: tối đa 5 pod, `requests.cpu` 500m, `requests.memory` 512Mi, `limits.cpu` 1, `limits.memory` 1Gi.
- **LimitRange `lab-limits`**: tự điền cho container không khai báo resources: request mặc định 50m CPU / 64Mi RAM, limit mặc định 200m CPU / 128Mi RAM.
- Nhờ LimitRange, pod tạo không ghi resources vẫn hợp lệ với quota: 5 pod × request 50m = 250m ≤ 500m; 5 × limit 200m = 1000m = 1 (đúng giới hạn); pod thứ 6 bị từ chối vì vượt `pods` và `limits.cpu`.

## Lý thuyết và khái niệm

- **Authentication (xác thực):** bạn là ai. **Authorization (phân quyền):** bạn được làm gì. RBAC thuộc phần phân quyền.
- **ServiceAccount:** danh tính cho pod hoặc ứng dụng, khác với người dùng. Mỗi namespace có ServiceAccount `default`.
- **Role:** tập quyền trong một namespace. **ClusterRole:** tập quyền toàn cụm (hoặc dùng cho tài nguyên không thuộc namespace như `nodes`).
- **RoleBinding / ClusterRoleBinding:** gắn Role/ClusterRole cho chủ thể (ServiceAccount, User, Group).
- **Verb:** hành động như `get`, `list`, `watch`, `create`, `update`, `delete`.
- **Nguyên tắc quyền tối thiểu (least privilege):** chỉ cấp đúng quyền cần thiết.
- **ResourceQuota:** giới hạn tổng tài nguyên của cả namespace (số pod, tổng `requests`, `limits`).
- **LimitRange:** đặt giá trị mặc định và giới hạn cho từng container trong namespace. Nhờ đó pod không khai báo tài nguyên vẫn qua được Quota.
- **Forbidden (403):** lỗi khi không đủ quyền hoặc vượt quota.

**Nhắc lại:** `requests` và `limits` từ Bài 6 là thứ mà ResourceQuota đếm. Namespace là đơn vị để gắn Quota và RBAC (Bài 0).

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Kiểm tra RBAC bằng kubectl auth can-i
kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n demo
kubectl auth can-i delete pods --as=system:serviceaccount:demo:demo-viewer -n demo
kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n default
kubectl auth can-i get nodes --as=system:serviceaccount:demo:node-viewer
kubectl auth can-i delete nodes --as=system:serviceaccount:demo:node-viewer

# 2. Thử vượt quota: tạo deployment 7 replica trong quota-demo
kubectl -n quota-demo create deployment quota-demo-app --image=nginx:1.27-alpine --replicas=7
Start-Sleep -Seconds 6
kubectl -n quota-demo get pods
kubectl -n quota-demo get resourcequota lab-quota -o jsonpath="{.status.used}"

# 3. Thêm 1 pod nữa (sẽ bị từ chối)
kubectl -n quota-demo run extra --image=busybox:1.36 --restart=Never

# 4. Dọn dẹp
kubectl -n quota-demo delete deployment quota-demo-app
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n demo` | Kiểm tra một ServiceAccount có quyền thực hiện thao tác không | `can-i <verb> <resource>`; `--as=system:serviceaccount:<ns>:<tên>`: giả danh ServiceAccount; `-n`: namespace |
| `kubectl auth can-i get nodes --as=system:serviceaccount:demo:node-viewer` | Kiểm tra quyền cấp cụm | Không có `-n` vì `nodes` không thuộc namespace |
| `kubectl -n quota-demo create deployment quota-demo-app --image=nginx:1.27-alpine --replicas=7` | Tạo Deployment 7 replica | `--image`; `--replicas`: số pod mong muốn |
| `Start-Sleep -Seconds 6` | Chờ 6 giây (PowerShell) | `-Seconds`: số giây |
| `kubectl -n quota-demo get resourcequota lab-quota -o jsonpath="{.status.used}"` | Xem mức đang dùng của Quota | `-o jsonpath`: chỉ lấy trường `status.used` |
| `kubectl -n quota-demo run extra --image=busybox:1.36 --restart=Never` | Tạo một pod đơn lẻ (sẽ bị Quota từ chối) | `run <tên> --image`; `--restart=Never`: tạo Pod, không tạo Deployment |
| `kubectl -n quota-demo delete deployment quota-demo-app` | Dọn dẹp | Xóa Deployment, kéo theo ReplicaSet và pod |

**Ghi nhớ:** `Forbidden: exceeded quota` là kết quả đúng khi test Quota. Lỗi này không phải lỗi cấu hình.

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n demo     → yes
$ kubectl auth can-i delete pods --as=system:serviceaccount:demo:demo-viewer -n demo   → no
$ kubectl auth can-i list pods --as=system:serviceaccount:demo:demo-viewer -n default  → no
$ kubectl auth can-i get nodes --as=system:serviceaccount:demo:node-viewer
Warning: resource 'nodes' is not namespace scoped
yes
$ kubectl auth can-i delete nodes --as=system:serviceaccount:demo:node-viewer
Warning: resource 'nodes' is not namespace scoped
no

$ quota lab-quota (trước khi test): {"limits.cpu":"0","pods":"0","requests.cpu":"0",...}

$ kubectl -n quota-demo create deployment quota-demo-app --replicas=7
$ kubectl -n quota-demo get pods
quota-demo-app-...  1/1 Running   (x5 pod)

$ kubectl -n quota-demo get resourcequota lab-quota -o jsonpath="{.status.used}"
{"limits.cpu":"1","limits.memory":"640Mi","pods":"5","requests.cpu":"250m","requests.memory":"320Mi"}

$ kubectl -n quota-demo run extra --image=busybox:1.36 --restart=Never
Error from server (Forbidden): pods "extra" is forbidden: exceeded quota: lab-quota,
requested: limits.cpu=200m,pods=1, used: limits.cpu=1,pods=5, limited: limits.cpu=1,pods=5
```

**Giải thích output:**
- **`yes`/`no` của `can-i`:** kết quả là `yes` khi ServiceAccount có quyền, `no` khi không. Đây là cách kiểm tra RBAC mà không cần thực hiện thao tác thật.
- **Cảnh báo `not namespace scoped`:** `nodes` là tài nguyên cấp cụm nên không có namespace. Cảnh báo chỉ là thông tin, không phải lỗi. Quyền `get nodes` do ClusterRole cấp.
- **`requested ... used ... limited`:** đây là cách đọc lỗi Quota. `requested` là thứ pod mới muốn dùng, `used` là đang dùng, `limited` là giới hạn. Ở đây `pods=5` đã đạt giới hạn.
- **Chỉ 5/7 pod được tạo:** Deployment vẫn mong muốn 7 replica, nhưng ReplicaSet không tạo được pod thứ 6 trở đi. Đây là hành vi đúng của Quota.
- **`used` của `limits.cpu=1` và `requests.cpu=250m`:** khớp với tính toán ở phần Lý thuyết: 5 × 200m = 1 và 5 × 50m = 250m.

## Xác minh

Kết quả mong đợi:

```text
list pods ... demo      => yes
delete pods ... demo    => no
list pods ... default   => no
get nodes (node-viewer) => yes
delete nodes            => no
```

- Sau khi tạo deployment 7 replica: chỉ có **5 pod** được tạo (5/7 Running); `quota lab-quota` used: `{"limits.cpu":"1","limits.memory":"640Mi","pods":"5","requests.cpu":"250m","requests.memory":"320Mi"}`.
- Lệnh `kubectl run extra ...` báo lỗi dạng:
  ```text
  Error from server (Forbidden): pods "extra" is forbidden: exceeded quota: lab-quota,
  requested: limits.cpu=200m,pods=1, used: limits.cpu=1,pods=5, limited: limits.cpu=1,pods=5
  ```
- Sau khi xóa deployment, namespace `quota-demo` không còn pod (quota/limitrange vẫn giữ).

## Đáp án

- Manifest: `manifests/16-rbac-demo.yaml`, `manifests/17-namespace-quota-demo.yaml`.
- RBAC kiểm tra bằng `kubectl auth can-i <verb> <resource> --as=system:serviceaccount:<ns>:<sa> [-n <ns>]`.
- Quota kiểm tra bằng `kubectl -n quota-demo describe resourcequota lab-quota` và thử tạo pod vượt giới hạn; lỗi `exceeded quota` là kết quả đúng mong đợi.
