# Bài 14 — Audit CIS và đánh giá bảo mật cụm

> Bài này nằm ngoài lộ trình 0–13. Làm sau khi đã hiểu các thành phần ở Bài 0–13.

## Mục tiêu

- Chạy kube-bench để kiểm tra cụm theo CIS Kubernetes Benchmark, và đọc kết quả PASS/FAIL/WARN.
- Biết cách dùng Nessus để quét lỗ hổng mạng và cấu hình máy chủ.
- Biết thêm các công cụ khác để quét image, manifest, RBAC và chính sách.
- Phân biệt được lỗi thật cần sửa với mục không áp dụng được cho kind.

## Hiện trạng trong lab

| Công cụ | Vị trí | Trạng thái |
|---|---|---|
| kube-bench v0.17.0 | `compliance\kube-bench\kube-bench-jobs.yaml` | Đã chạy 3 Job (control-plane, worker, worker2), kết quả trong `compliance\reports\kube-bench\` |
| Nessus (Tenable) | Cài trên Windows, service `Tenable Nessus` | Đang chạy, API `https://localhost:8834/server/status` trả `ready` |
| Các công cụ khác | — | Chưa cài |

Namespace `compliance` (không có trong README trước đây) chứa các Job kube-bench đã `Completed`.

## 1. kube-bench — kiểm tra CIS Kubernetes Benchmark

### Khái niệm

- **CIS Kubernetes Benchmark:** bộ tiêu chuẩn cấu hình an toàn do CIS (Center for Internet Security) công bố, gồm các mục như cờ của API server, quyền file của kubelet, cấu hình audit log.
- **kube-bench:** công cụ đọc cấu hình thật trên node và so với benchmark. Kết quả mỗi mục là một trong bốn trạng thái:
  - **PASS:** đạt yêu cầu.
  - **FAIL:** không đạt, nên sửa.
  - **WARN:** cần kiểm tra thủ công hoặc không tự động xác định được.
  - **INFO:** thông tin, không phải lỗi.
- **Mã mục:** `1.2.16` nghĩa là phần 1 (control plane), mục con 2 (API server), mục 16. Phần `4.x` là worker node.

### Cách chạy

Manifest tạo 3 Job, mỗi Job chạy trên một node cụ thể bằng `nodeName`:

```powershell
. .\scripts\env.ps1
kubectl apply -f .\compliance\kube-bench\kube-bench-jobs.yaml
kubectl -n compliance wait --for=condition=complete job --all --timeout 180s
kubectl -n compliance logs --all-containers --prefix -l job-name --tail=5
```

Giải thích:
- `kubectl apply -f <file>`: tạo các Job từ manifest.
- `kubectl -n compliance wait --for=condition=complete job --all`: chờ tất cả Job hoàn thành. `--timeout 180s` là thời gian tối đa.
- `kubectl logs --all-containers --prefix -l job-name`: lấy log của mọi container có label `job-name`; `--prefix` gắn tên pod vào mỗi dòng.
- Lệnh bên trong manifest: `kube-bench run` (control plane) và `kube-bench run --targets node` (worker).

Lưu kết quả đầy đủ ra file để đọc lại:

```powershell
kubectl -n compliance logs job/kube-bench-control-plane > compliance\reports\kube-bench\control-plane.txt
```

### Kết quả thực tế (chạy trước đó)

```text
[kube-bench-control-plane]  63 PASS   12 FAIL   56 WARN   0 INFO
[kube-bench-worker]         17 PASS    2 FAIL    6 WARN   0 INFO
[kube-bench-worker2]        17 PASS    2 FAIL    6 WARN   0 INFO
```

Các mục FAIL trên control plane:

| Mã | Nội dung | Ghi chú cho kind |
|---|---|---|
| 1.1.12 | Quyền sở hữu thư mục dữ liệu etcd là `etcd:etcd` | Trong kind, etcd chạy trong container; thường không đáng sửa |
| 1.2.5 | Cờ `--kubelet-certificate-authority` | Cần CA cho kubelet; kind dùng chứng chỉ tự ký |
| 1.2.15, 1.3.2, 1.4.1 | `--profiling` phải là `false` | **Nên sửa**: tắt profiling giảm bề mặt tấn công |
| 1.2.16 – 1.2.19 | Cấu hình audit log (`--audit-log-path`, maxage, maxbackup, maxsize) | **Nên sửa** nếu cần truy vết; cấu hình kind chưa bật audit |
| 1.2.30 | `--service-account-extend-token-expiration=false` | **Nên sửa**: token ServiceAccount nên có thời hạn ngắn |
| 4.1.1, 4.1.9 | Quyền file service và config của kubelet là 600 hoặc chặt hơn | Chỉnh trong node container; không bền sau khi tạo lại cụm |

Điểm cần nhớ:
- kube-bench báo kết quả theo cấu hình kind mặc định. Một số FAIL là hệ quả của cách kind dựng cụm, không phải lỗi của bạn.
- Nếu sửa, phải sửa qua `kubeadmConfigPatches` trong `cluster/kind-config.yaml` rồi tạo lại cụm, không sửa tay trong container vì thay đổi sẽ mất.
- Chạy lại kube-bench sau mỗi lần sửa để xác nhận FAIL đã chuyển thành PASS.

## 2. Nessus — quét lỗ hổng và cấu hình

### Khái niệm

- **Nessus:** scanner lỗ hổng của Tenable. Quét mạng và hệ thống, so với hàng nghìn plugin (kiểm tra cụ thể cho từng lỗ hổng hoặc cấu hình).
- **Plugin:** một kiểm tra đơn lẻ, ví dụ "cổng 10250 không yêu cầu xác thực".
- **Policy:** tập hợp plugin và cài đặt quét. Có thể chọn mẫu có sẵn như Basic Network Scan hoặc Advanced Scan.
- **Credentialed scan:** quét có tài khoản đăng nhập vào host, cho kết quả chính xác hơn quét không tài khoản.

### Cách dùng trong lab

1. Mở `https://localhost:8834` trên Windows (chấp nhận chứng chỉ tự ký).
2. Tạo scan mới, chọn policy, đặt target là IP các node: `172.19.0.2`, `172.19.0.3`, `172.19.0.4` (địa chỉ node trên mạng Docker `kind`).
3. Chạy scan và đọc kết quả theo mức nghiêm trọng: Critical, High, Medium, Low.

Kiểm tra API từ PowerShell hoặc Git Bash:

```bash
curl -sk https://localhost:8834/server/status
```

Giải thích:
- `-s`: silent, không in tiến trình.
- `-k`: bỏ qua kiểm tra chứng chỉ, cần vì Nessus dùng chứng chỉ tự ký.

Lưu ý:
- Nessus mặc định không kiểm tra từng mục CIS của Kubernetes. Dùng kube-bench cho việc đó, Nessus bổ sung phần lỗ hổng mạng và hệ điều hành.
- Các cổng cần chú ý trong cụm: `6443` (API server), `10250` (kubelet), `2379` (etcd, chỉ nên mở nội bộ), `30080` (NodePort của lab).
- Chỉ quét các địa chỉ thuộc lab của bạn.

## 3. Các công cụ khác (hướng dẫn, chưa chạy trong lab)

| Công cụ | Làm gì | Lệnh minh họa | Khi nào dùng |
|---|---|---|---|
| **Trivy** | Quét image, manifest (misconfiguration), và cụm | `trivy config .\manifests` | Trước khi deploy: tìm lỗi cấu hình trong YAML |
| **kubescape** | Quét theo framework (CIS, NSA, MITRE ATT&CK) | `kubescape scan framework cis-v1.23-k8s` | Thay thế hoặc bổ sung kube-bench, có báo cáo tổng hợp |
| **Polaris** | Kiểm tra best practice cho workload | `polaris audit --audit-path .\manifests` | Phát hiện thiếu `requests`, probe, chạy bằng root |
| **kube-linter** | Lint manifest trước khi apply | `kube-linter lint .\manifests` | Tích hợp CI để chặn manifest xấu |
| **Falco** | Phát hiện hành vi bất thường lúc runtime | Cài bằng Helm, xem log cảnh báo | Theo dõi exec vào container, đọc file nhạy cảm |
| **Kyverno** | Chính sách admission: chặn hoặc sửa tài nguyên | Áp `ClusterPolicy` | Ép buộc chuẩn, ví dụ cấm `privileged: true` |
| **kube-hunter** | Tìm điểm yếu từ góc nhìn kẻ tấn công | Chỉ chạy trên cụm của bạn | Kiểm thử nội bộ có cho phép; không dùng trên hệ thống người khác |

Lưu ý khi dùng công cụ bảo mật:
- Chỉ quét hệ thống bạn sở hữu hoặc được phép kiểm thử.
- Kết quả là gợi ý để xem xét, không phải kết luận tuyệt đối. Đối chiếu với nội dung từng bài trước khi sửa.
- Với mỗi lỗi FAIL, ghi lại: mã lỗi, lý do chấp nhận hoặc cách sửa, và ngày kiểm tra.

## Luyện tập

1. Chạy lại kube-bench và so số lượng PASS/FAIL với kết quả ở trên.
2. Chọn một mục FAIL thuộc nhóm "Nên sửa" (ví dụ `1.2.15`), tìm cờ tương ứng trong cấu hình kube-apiserver.
3. Quét `https://localhost:8834` bằng Nessus, liệt kê 5 kết quả mức High hoặc Critical đầu tiên và phân loại: cần sửa, chấp nhận được, hay không áp dụng cho kind.
4. Chạy `trivy config .\manifests` và xem có cảnh báo nào về `securityContext` hoặc `resources` không.

## Xác minh

```powershell
kubectl -n compliance get jobs
kubectl -n compliance logs job/kube-bench-control-plane --tail=5
curl.exe -sk https://localhost:8834/server/status
```

Kết quả mong đợi:
- Các Job `kube-bench-*` có `COMPLETIONS 1/1`.
- Log kube-bench có dòng tổng kết `PASS`, `FAIL`, `WARN`.
- Nessus trả JSON có `"status":"ready"`.

## Đáp án gợi ý

- Mục `1.2.15` (profiling): thêm `profiling: false` vào `apiServer.extraArgs` trong `kubeadmConfigPatches` của `cluster/kind-config.yaml`, rồi tạo lại cụm.
- Với Nessus: nếu thấy lỗ hổng trên `kubelet` port 10250 cho phép truy cập không xác thực, đó là vấn đề cấu hình kubelet. Kiểm tra `authentication.anonymous.enabled` trong kubelet config.
- Với Trivy: cảnh báo `securityContext` thiếu `runAsNonRoot` là gợi ý, nên xem xét thêm vào các Deployment trong `manifests\`.

## Ghi chú

- Bài này đã được thêm vào bảng bài học trong `README.md`. Các bài bảo mật tiếp theo: Bài 15–18.
- Các công cụ trong mục 3 chưa được cài và chưa chạy. Khi cài, ghi lại phiên bản và kết quả thật vào đây.
