# Bài 16 — Đánh giá tuân thủ: CIS và tiêu chuẩn tự định nghĩa

> Bài 14 đã giới thiệu kube-bench. Bài này đi sâu hơn: đọc kết quả CIS, và tự viết một tiêu chuẩn riêng (`LAB-STD`) với công cụ đánh giá do bạn kiểm soát.

## Mục tiêu

- Chạy và đọc kết quả CIS Benchmark bằng kube-bench, biết ánh xạ mã mục sang nội dung.
- Hiểu cách một **tiêu chuẩn** được định nghĩa: mỗi quy tắc là một điều kiện kiểm tra được.
- Chạy `scripts\audit-custom.ps1` để đánh giá workload theo `LAB-STD`, đọc kết quả và thoát bằng mã lỗi.
- Tự viết thêm một quy tắc mới và kiểm chứng.

## Lý thuyết và khái niệm

- **Tiêu chuẩn (benchmark/standard):** tập hợp quy tắc cấu hình an toàn. Có hai loại:
  - **Chuẩn công khai:** CIS Kubernetes Benchmark, NSA/CISA Kubernetes Hardening Guide. Được cộng đồng duyệt và cập nhật theo phiên bản Kubernetes.
  - **Chuẩn tự định nghĩa (custom):** do đội bạn đặt ra theo nhu cầu nội bộ, ví dụ "mọi workload phải có `requests`". Ngắn hơn, dễ kiểm soát, nhưng không có sự công nhận bên ngoài.
- **Quy tắc (rule):** một điều kiện có thể kiểm tra tự động, trả về PASS hoặc FAIL. Quy tắc tốt phải **đo được** và **nhất quán** (cùng đầu vào cho cùng kết quả).
- **Mã mục CIS:** ví dụ `1.2.15` là phần 1 (control plane), mục con 2 (API server), số 15. Số này được dùng để tra cứu mô tả và cách khắc phục.
- **Mã thoát (exit code):** `0` nghĩa là không có FAIL, khác `0` nghĩa là có lỗi. Đây là cách để tích hợp vào CI: pipeline dừng khi tiêu chuẩn không đạt.
- **Vì sao tự viết:** chuẩn công khai không biết chính sách riêng của bạn, ví dụ "image phải lấy từ registry nội bộ" hay "mọi namespace phải có quota". Tiêu chuẩn custom bổ sung chỗ trống đó.

**Nhắc lại:** Pod security (`securityContext`, `runAsNonRoot`) và `requests`/`limits` từ Bài 6 và 8; ServiceAccount token từ Bài 8 và 15; Ingress và Service từ Bài 4–5.

## Phần 1 — CIS với kube-bench

Chi tiết cài đặt và chạy nằm ở [Bài 14](14-bai-14-audit-bao-mat.md). Bài này tập trung vào **đọc và chọn việc cần làm**.

### Đọc một dòng kết quả

```text
[FAIL] 1.2.15 Ensure that the --profiling argument is set to false (Automated)
```

| Phần | Ý nghĩa |
|---|---|
| `[FAIL]` | Cấu hình hiện tại không đạt yêu cầu |
| `1.2.15` | Mã mục: control plane, API server, mục 15 |
| `Ensure that ...` | Yêu cầu cần đạt |
| `(Automated)` | Kiểm tra tự động được. `(Manual)` nghĩa là phải xem tay |

### Lọc kết quả để ưu tiên

```bash
grep "\[FAIL\]" compliance/reports/kube-bench/control-plane.txt | head -12
```

Output (rút gọn):
```text
[FAIL] 1.1.12 Ensure that the etcd data directory ownership is set to etcd:etcd (Automated)
[FAIL] 1.2.5 Ensure that the --kubelet-certificate-authority argument is set as appropriate (Automated)
[FAIL] 1.2.15 Ensure that the --profiling argument is set to false (Automated)
[FAIL] 1.2.16 Ensure that the --audit-log-path argument is set (Automated)
...
[FAIL] 4.1.9 If the kubelet config.yaml configuration file is being used validate permissions ...
```

Giải thích: `grep "\[FAIL\]"` lọc dòng FAIL, dấu `\[` là ký tự `[` thật. `head -12` giới hạn số dòng. Thứ tự ưu tiên thường là: mục ảnh hưởng đến truy cập (API server, kubelet), rồi đến mục ghi log và truy vết, cuối cùng là quyền file.

## Phần 2 — Tiêu chuẩn custom `LAB-STD`

### Định nghĩa các quy tắc

| Mã | Quy tắc | Lý do |
|---|---|---|
| LAB-01 | Mỗi container khai báo `requests` và `limits` cho cpu, memory | Bảo đảm lập lịch đúng và HPA hoạt động (Bài 6, 10) |
| LAB-02 | Không có container `privileged: true` | Privileged gần như tương đương quyền root trên node |
| LAB-03 | `runAsNonRoot: true` ở pod hoặc từng container | Giảm rủi ro khi container bị chiếm |
| LAB-04 | Không tự mount token ServiceAccount, trừ khi có label `allow-sa-token=true` | Token không cần thiết là bề mặt tấn công (Bài 15) |
| LAB-05 | Image có tag rõ ràng, không dùng `latest` | `latest` không cố định, khó truy vết phiên bản |
| LAB-06 | Không dùng `hostNetwork`, `hostPID`, `hostIPC` | Thoát khỏi cô lập namespace |

### Cách chạy

```powershell
.\scripts\audit-custom.ps1                       # mọi namespace, trừ hệ thống
.\scripts\audit-custom.ps1 -Namespaces ctf-lab   # chỉ một namespace
echo "exit=$LASTEXITCODE"
```

Giải thích:
- `-Namespaces`: mảng tên namespace. Để trống thì quét mọi namespace, bỏ qua `kube-system`, `kube-public`, `kube-node-lease`, `local-path-storage`.
- `$LASTEXITCODE`: mã thoát của lệnh vừa chạy. `1` nếu có FAIL.

### Output thật (namespace `ctf-lab` và `demo`)

```text
Workload                  Rule                                                 Result
ctf-lab/Deployment/diag   LAB-01 requests+limits set (cpu, memory)             FAIL
ctf-lab/Deployment/diag   LAB-02 no privileged container                       PASS
ctf-lab/Deployment/diag   LAB-03 runAsNonRoot = true                           FAIL
ctf-lab/Deployment/diag   LAB-04 SA token not auto-mounted ...                 FAIL
ctf-lab/Deployment/diag   LAB-05 image has explicit tag (not latest)           PASS
ctf-lab/Deployment/diag   LAB-06 no hostNetwork / hostPID / hostIPC            PASS
ctf-lab/Deployment/portal LAB-01 requests+limits set (cpu, memory)             FAIL
...
demo/Deployment/web       LAB-01 requests+limits set (cpu, memory)             PASS
demo/Deployment/web       LAB-03 runAsNonRoot = true                           FAIL
demo/Deployment/web       LAB-04 SA token not auto-mounted ...                 FAIL
...
SUMMARY: 18 PASS, 12 FAIL (standard LAB-STD, 6 rules)
exit=1
```

### Đọc kết quả

- **FAIL ở LAB-03 cho `demo/web`:** Deployment không đặt `runAsNonRoot`, nên container chạy với UID mặc định (root với image nginx). Đây là phát hiện thật cần xử lý.
- **FAIL ở LAB-04 cho `diag`:** `diag-sa` được gán và mount token là **chủ đích** trong Bài 18. Trong môi trường thật, phát hiện này phải được sửa hoặc ghi nhận là ngoại lệ có lý do.
- **PASS ở LAB-06 cho mọi workload:** không ai dùng `hostNetwork`, đúng như mong đợi.
- **`exit=1`:** pipeline sẽ dừng nếu tích hợp vào CI. Đây là điểm khác biệt chính với việc chỉ đọc báo cáo.

### Đoạn code của một quy tắc

Mỗi quy tắc là một scriptblock nhận `$w` (workload) và `$pod` (spec của pod), trả về `$true` hoặc `$false`. Ví dụ LAB-02:

```powershell
'LAB-02 no privileged container' = {
    param($w, $pod)
    foreach ($c in @($pod.containers)) {
        $sc = Get-Prop $c 'securityContext'
        if ((Get-Prop $sc 'privileged') -eq $true) { return $false }
    }
    return $true
}
```

Giải thích:
- `foreach ($c in @($pod.containers))`: duyệt mọi container. `@(...)` đảm bảo kết quả luôn là mảng, kể cả khi chỉ có một phần tử.
- `Get-Prop`: hàm đọc thuộc tính an toàn. Nếu thuộc tính không có, trả `$null` thay vì lỗi.
- `-eq $true`: so sánh với boolean. Dùng `-eq` để tránh coi chuỗi `"true"` là đúng.

## Luyện tập

1. **Thêm quy tắc LAB-07 (không mount hostPath):** một pod không được có volume kiểu `hostPath`, vì nó cho phép đọc và ghi file trên node. Viết scriptblock tương tự LAB-06, thêm vào `$rules`, rồi chạy lại `audit-custom.ps1 -Namespaces ctf-lab,demo`.
   - Gợi ý: volume nằm ở `$pod.volumes`, trường `hostPath` có thể không tồn tại.
2. **Chạy lại sau khi sửa:** sửa `demo/web` để thêm `runAsNonRoot` (thử với `securityContext.runAsUser: 101`, UID của nginx-unprivileged; cần đổi image cho đúng), rồi chạy lại và so sánh số FAIL.
3. **Thêm ngoại lệ có lý do:** cho `diag` một label `allow-sa-token=true` và xem LAB-04 chuyển sang PASS. Nhận xét: ngoại lệ có giúp tiêu chuẩn linh hoạt hơn không, và rủi ro là gì khi lạm dụng ngoại lệ?
4. **Đối chiếu CIS và LAB-STD:** chọn một mục CIS FAIL và một quy tắc LAB-STD FAIL, giải thích chúng đo cùng một rủi ro hay khác nhau.

## Xác minh

```powershell
.\scripts\audit-custom.ps1 -Namespaces demo | Select-Object -Last 1
```

Kết quả mong đợi: dòng `SUMMARY:` có số PASS và FAIL cho namespace `demo`. Số FAIL ở LAB-03 và LAB-04 là đúng với trạng thái hiện tại, vì hai quy tắc này chưa được thỏa mãn trong `demo`.

## Đáp án gợi ý

- LAB-07 (hostPath): thêm vào `$rules` một scriptblock kiểm tra `$pod.volumes`, trả `$false` nếu có volume có thuộc tính `hostPath`.
- Sửa LAB-03 cho `demo/web`: thêm `securityContext.runAsNonRoot: true` và đảm bảo image chạy được bằng UID không phải root. Image `nginx:1.27-alpine` mặc định chạy root, nên cần image khác hoặc cấu hình lại.
- Ngoại lệ: mọi ngoại lệ phải có người chịu trách nhiệm và ngày hết hạn. Nếu không, tiêu chuẩn sẽ mất tác dụng.

## Công cụ khác (chưa chạy trong lab)

| Công cụ | Dùng để | Lệnh minh họa |
|---|---|---|
| kubescape | Quét theo framework CIS, NSA, MITRE, cũng hỗ trợ framework tùy chỉnh | `kubescape scan framework cis-v1.23-k8s` |
| Polaris | Kiểm tra best practice cho workload, có file cấu hình để tự đặt quy tắc | `polaris audit --audit-path .\manifests` |
| Kyverno | Chính sách admission: chặn hoặc sửa tài nguyên khi tạo | Áp `ClusterPolicy` |
| Conftest (OPA) | Kiểm tra manifest bằng ngôn ngữ Rego trước khi apply | `conftest test .\manifests` |

Khi cài công cụ nào, ghi lại phiên bản và kết quả thật vào bài này. Kubescape và Conftest đều là lựa chọn thay thế hợp lý cho `audit-custom.ps1` khi tiêu chuẩn cần phức tạp hơn.
