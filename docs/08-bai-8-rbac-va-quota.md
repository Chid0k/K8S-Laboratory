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
