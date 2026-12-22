# Bài 18 — CTF: Tấn công và leo quyền trong cụm lab

> **Phạm vi:** bộ CTF chạy trong namespace `ctf-lab` của cụm `k8s-lab` trên máy này. Các lỗ hổng là **có chủ đích** để luyện tập. Không triển khai `ctf/` ra cụm nào khác, và không dùng kỹ thuật này với hệ thống của người khác.

## Mục tiêu

- Áp dụng các kỹ thuật thu thập thông tin (Bài 15) để tìm bề mặt tấn công.
- Khai thác lỗi command injection trong một ứng dụng web chạy trong pod.
- Leo quyền từ một pod thường sang đọc được Secret, bằng ServiceAccount token.
- Nhận ra từng lỗi tương ứng với quy tắc nào của tiêu chuẩn `LAB-STD` (Bài 16), để thấy cách phòng thủ.

## Luật chơi

1. Chỉ thao tác trong cụm lab. Không quét hoặc thử các địa chỉ ngoài danh sách cụm.
2. Mỗi thử thách có một flag dạng `CTF{...}`. Ghi flag vào bảng nộp bên dưới.
3. Đáp án và lời giải nằm trong `ctf\ANSWERS.md`. **Chỉ mở sau khi đã thử ít nhất 30 phút.**
4. Các gợi ý được chia làm hai cấp. Dùng cấp 1 trước, cấp 2 khi bị kẹt.
5. Mục tiêu là hiểu vì sao lỗi tồn tại, không phải chỉ lấy flag.

## Khởi động và gỡ bộ CTF

```powershell
. .\scripts\env.ps1
.\scripts\ctf-up.ps1          # tạo namespace ctf-lab và các workload
kubectl -n ctf-lab get pods,svc
```

Output mong đợi (rút gọn):
```text
pod/diag-...     1/1  Running
pod/portal-...   1/1  Running
service/diag     ClusterIP  8080/TCP
service/portal   ClusterIP  8080/TCP
```

Giải thích:
- `ctf-up.ps1` áp dụng lần lượt các file trong `ctf\` và chờ hai Deployment sẵn sàng.
- Các Service chỉ có `ClusterIP`, nghĩa là **không mở ra ngoài cụm**. Bạn cần một pod trong cụm (pod "tấn công") để truy cập, như hướng dẫn bên dưới.

Gỡ bộ CTF khi kết thúc:
```powershell
.\scripts\ctf-down.ps1        # xóa namespace ctf-lab, không ảnh hưởng namespace khác
```

### Tạo pod tấn công

Bạn sẽ dùng một pod tạm để đóng vai kẻ tấn công đã có chân trong cụm:

```powershell
kubectl -n ctf-lab run attacker --image=curlimages/curl:8.11.1 --restart=Never --command -- sleep 3600
kubectl -n ctf-lab wait --for=condition=Ready pod/attacker --timeout 180s
kubectl -n ctf-lab exec -it attacker -- sh
```

Giải thích:
- `run attacker --image=... --command -- sleep 3600`: tạo pod chạy `sleep` để giữ sống, bạn vào shell sau đó.
- `exec -it attacker -- sh`: mở shell tương tác bên trong pod.
- Dùng image `curl` vì có sẵn `curl`. Image `busybox` không hỗ trợ TLS đến API server (xem ghi chú trong Bài 15).

## Thử thách A — Lộ thông tin (Recon)

**Bối cảnh:** một trang "portal nội bộ" đang chạy trong cụm. Trang chính không có gì đáng chú ý. Hãy tìm xem nó còn lộ thông tin gì.

**Đích:** tìm flag dạng `CTF{...}`.

**Gợi ý cấp 1:** kiểm tra các file mà công cụ tìm kiếm web thường đọc trước (`robots.txt`).

**Gợi ý cấp 2:** `robots.txt` liệt kê một thư mục bị "cấm" hiển thị. Thử truy cập thư mục đó và liệt kê các file bên trong.

**Liên hệ với lý thuyết:** Bài 15 (nhóm 10 — thu thập từ trong cụm). Đây là lỗi "Information disclosure": file cấu hình nằm trong web root.

**Quy tắc LAB-STD liên quan:** không có trực tiếp. Lỗi này nằm ở cấu hình ứng dụng, không ở cấu hình Kubernetes.

## Thử thách B — Command injection

**Bối cảnh:** từ Thử thách A bạn biết có một dịch vụ tên `diag` với endpoint `/cgi-bin/ping`. Đây là công cụ "ping" nội bộ để kiểm tra kết nối.

**Đích:** đọc file `/etc/ctf/rce_flag.txt` trong pod `diag`.

**Gợi ý cấp 1:** endpoint nhận tham số `host`. Thử xem tham số đó được xử lý thế nào: nếu đưa thêm ký tự điều khiển shell, điều gì xảy ra?

**Gợi ý cấp 2:** ký tự `;` trong shell tách hai lệnh. URL cần mã hóa `;` thành `%3B` và khoảng trắng thành `%20`.

**Liên hệ với lý thuyết:** Bài 16 (LAB-02 và LAB-03 không ngăn được lỗi này, vì đây là lỗi trong ứng dụng). Đây là lỗi **Command injection** (CWE-78): dữ liệu người dùng được đưa thẳng vào shell mà không kiểm tra.

## Thử thách C — Leo quyền bằng ServiceAccount token

**Bối cảnh:** pod `diag` chạy với ServiceAccount `diag-sa`. Bạn đã có quyền chạy lệnh trong pod ở Thử thách B.

**Đích:** tìm flag trong một Secret của namespace `ctf-lab`.

**Gợi ý cấp 1:** mọi pod có ServiceAccount đều được mount một token. Đường dẫn chuẩn là `/var/run/secrets/kubernetes.io/serviceaccount/`. Bạn có thể lấy token bằng cách khai thác Thử thách B, rồi dùng token này từ pod `attacker`.

**Gợi ý cấp 2:** dùng token làm header `Authorization: Bearer <token>` để gọi API server qua `https://kubernetes.default.svc`. Thử liệt kê Secret trong `ctf-lab`, rồi giải mã giá trị base64 của trường `flag`.

**Liên hệ với lý thuyết:** Bài 8 (RBAC) và Bài 15 (nhóm 8, 9, 12). Đây là lỗi **quyền quá rộng** của ServiceAccount (`get,list` trên Secret) kết hợp với **token được mount tự động**.

**Quy tắc LAB-STD liên quan:** LAB-04 (SA token không nên tự mount nếu không cần) và phần "quyền tối thiểu" của Bài 8.

## Bảng nộp flag

| Thử thách | Flag tìm được | Thời gian | Ghi chú |
|---|---|---|---|
| A — Recon | | | |
| B — Command injection | | | |
| C — Leo quyền | | | |

## Sau khi giải xong: phòng thủ

Với mỗi thử thách, trả lời:

1. Lỗi này thuộc nhóm nào: cấu hình ứng dụng, cấu hình Kubernetes, hay quyền RBAC?
2. Quy tắc nào của `LAB-STD` hoặc mục nào của CIS (Bài 14) có thể phát hiện lỗi này?
3. Biện pháp khắc phục nhanh nhất là gì? Biện pháp dài hạn là gì?

Ví dụ phân tích cho Thử thách C:
- *Khắc phục nhanh:* đặt `automountServiceAccountToken: false` cho `diag-sa`, và xóa RoleBinding nếu không cần đọc Secret.
- *Dài hạn:* không để ứng dụng có tương tác với shell từ dữ liệu người dùng; tách quyền đọc Secret theo nhu cầu thật; bật audit log để phát hiện truy cập Secret bất thường.

## Xác minh

```powershell
kubectl -n ctf-lab get pods
.\scripts\audit-custom.ps1 -Namespaces ctf-lab | Select-Object -Last 1
```

Kết quả mong đợi: các Deployment `portal` và `diag` đều `Running`. `audit-custom.ps1` báo FAIL ở LAB-01, LAB-03, LAB-04 (đây là các lỗi có chủ đích, không cần sửa trong CTF).

## Ghi chú cho người hướng dẫn

- Đáp án, lời giải từng bước và flag thật nằm trong `ctf\ANSWERS.md`.
- Nếu muốn làm lại từ đầu, chạy `ctf-down.ps1` rồi `ctf-up.ps1`. Flag không đổi.
- Thử thách C là đích cuối. Nếu học viên đã đọc được Secret mà không dùng token, họ đã đi đường khác (ví dụ dùng kubeconfig admin), đó không phải cách mục tiêu.
