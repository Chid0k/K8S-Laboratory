# Bài 17 — Đánh giá lỗ hổng: Nessus và cách đọc báo cáo

> Bài 14 đã cài đặt Nessus và kiểm tra API. Bài này hướng dẫn quét, phân loại và đọc báo cáo. **Phần mẫu báo cáo trong bài là minh họa, không phải kết quả quét thật.** Khi bạn quét thật, ghi kết quả vào mục "Kết quả của bạn" ở cuối.

## Mục tiêu

- Quét một máy hoặc dải IP bằng Nessus và chọn policy phù hợp.
- Đọc báo cáo: mức độ nghiêm trọng, CVSS, plugin, cổng, lời giải thích và cách khắc phục.
- Phân loại (triage) từng phát hiện: thật, không áp dụng, hay dương tính giả.
- Xác minh một phát hiện bằng test thủ công, không tin mù quáng vào scanner.

## Lý thuyết và khái niệm

- **Lỗ hổng (vulnerability):** điểm yếu có thể bị khai thác. Thường có mã định danh CVE (ví dụ `CVE-2021-44228`).
- **CVSS (Common Vulnerability Scoring System):** điểm từ 0 đến 10 đo mức nghiêm trọng kỹ thuật. Thường dùng phiên bản 3.x.
  - Critical: 9.0–10.0. High: 7.0–8.9. Medium: 4.0–6.9. Low: 0.1–3.9.
- **Mức độ ưu tiên (severity) trong Nessus:** thường lấy theo CVSS nhưng có thể thay đổi theo ngữ cảnh.
- **Plugin:** một kiểm tra đơn lẻ của Nessus, có Plugin ID duy nhất. Một plugin có thể báo nhiều cổng hoặc nhiều host.
- **Policy (chính sách quét):** chọn plugin nào được chạy. Các mẫu thường gặp:
  - *Basic Network Scan:* quét nhanh, phát hiện dịch vụ và lỗ hổng phổ biến.
  - *Advanced Scan:* tùy chỉnh đầy đủ, có thể chọn từng nhóm plugin và timeout.
  - *Credentialed scan:* quét có tài khoản SSH hoặc Windows, cho kết quả chính xác hơn về cấu hình và phần mềm đã cài.
- **Dương tính giả (false positive):** scanner báo có lỗi nhưng thực tế không khai thác được.
- **Âm tính giả (false negative):** lỗi có thật nhưng scanner không báo.

**Nhắc lại:** Các cổng và dịch vụ trong cụm từ Bài 15; kubelet 10250 và etcd 2379 từ Bài 2 và 15; kube-bench FAIL từ Bài 14 và 16.

## Phần 1 — Quét với Nessus

### Chuẩn bị

1. Mở `https://localhost:8834` trên Windows, chấp nhận chứng chỉ tự ký, đăng nhập bằng tài khoản Nessus của bạn.
2. Kiểm tra trạng thái API:
   ```bash
   curl -sk https://localhost:8834/server/status
   ```
   Output mong đợi (rút gọn): `"status":"ready"`.

Giải thích: `-s` ẩn tiến trình, `-k` bỏ kiểm tra chứng chỉ tự ký. Trả về `ready` nghĩa là Nessus đã sẵn sàng quét.

### Tạo và chạy scan

Trong giao diện web:

1. **New Scan** → chọn **Basic Network Scan** (cho lần đầu).
2. Đặt tên, ví dụ `k8s-lab-nodes`.
3. Trường **Targets**: nhập IP của node, mỗi IP một dòng:
   ```text
   172.19.0.2
   172.19.0.3
   172.19.0.4
   ```
   Đây là địa chỉ node trên mạng Docker `kind` (xem Bài 1 và 14).
4. **Save** → **Launch**.

Lưu ý:
- Chỉ đặt target là máy trong lab của bạn.
- Quét các cổng `6443`, `10250`, `2379`, `30080` sẽ tạo lưu lượng đáng kể. Nên quét ngoài giờ làm việc nếu cụm dùng chung.

### Quét đa dạng hơn: Advanced Scan

Khi cần kiểm soát cổng, chọn **Advanced Scan** và đặt:
- **Port scanning → Scan for well-known ports**: bật.
- **Assessment → Thorough tests**: để tìm nhiều phát hiện hơn, đổi lại thời gian quét dài hơn.

## Phần 2 — Đọc báo cáo

### Cấu trúc một phát hiện

Mỗi phát hiện có các trường sau. Đây là mẫu minh họa (không phải kết quả thật):

```text
Severity : High (CVSS v3.0 Base Score: 7.5)
Plugin ID: 000000                        <- thay bằng ID thật trong báo cáo
Name     : Ví dụ: Service exposes unauthenticated HTTP endpoint
Host     : 172.19.0.3
Port     : 10250 / tcp
Solution : Enable authentication and disable anonymous access...
Output   : HTTP 200 returned for /pods without credentials
```

| Trường | Ý nghĩa | Cách dùng |
|---|---|---|
| Severity | Mức nghiêm trọng | Sắp xếp để xử lý High và Critical trước |
| CVSS | Điểm kỹ thuật | Dùng để so sánh tương đối |
| Plugin ID | Mã kiểm tra | Tra cứu trên trang của Tenable để đọc mô tả đầy đủ |
| Host, Port | Nơi xảy ra | Xác định có phải dịch vụ cần thiết không |
| Solution | Cách khắc phục đề xuất | Đọc trước khi tự nghĩ ra cách khác |
| Output | Bằng chứng scanner thu được | Quan trọng nhất để xác minh |

### Quy trình phân loại (triage)

Với mỗi phát hiện High hoặc Critical, trả lời lần lượt:

1. **Có thật không?** Đọc `Output`. Nếu output chỉ là phiên bản phần mềm mà không có bằng chứng khai thác, cần kiểm chứng.
2. **Có áp dụng cho môi trường không?** Ví dụ lỗi trên Windows không liên quan đến node Linux trong kind.
3. **Có khai thác được không?** Thử test thủ công, như mục dưới.
4. **Quyết định:** sửa, chấp nhận rủi ro có lý do (ghi kèm ngày và người chịu trách nhiệm), hoặc đánh dấu dương tính giả.

### Ví dụ xác minh một phát hiện bằng test thủ công

Giả sử báo cáo ghi: `kubelet 10250 cho phép truy cập không xác thực`. Trước khi sửa, kiểm chứng:

```bash
docker exec k8s-lab-worker sh -c 'curl -sk -m 5 -o /dev/null -w "%{http_code}\n" https://172.19.0.3:10250/pods'
```

Output đã chạy thật trên cụm này:
```text
401
```

Giải thích:
- `401 Unauthorized` nghĩa là kubelet **yêu cầu xác thực**. Nếu scanner báo anonymous access, đây là **dương tính giả** hoặc đã được cấu hình đúng.
- Nếu output là `200` và trả về danh sách pod, phát hiện là thật và có mức nghiêm trọng cao. Khi đó cần sửa `authentication.anonymous.enabled` trong cấu hình kubelet.
- Phương pháp này áp dụng chung: scanner đưa ra giả thuyết, bạn kiểm chứng bằng một request có thể lặp lại.

### Ví dụ đọc báo cáo mẫu (minh họa)

| Severity | Plugin | Host:Port | Nhận xét | Quyết định |
|---|---|---|---|---|
| High | Mẫu: kubelet anonymous | 172.19.0.3:10250 | Đã test: trả 401, không đúng | Dương tính giả, ghi nhận |
| Medium | Mẫu: TLS cũ được hỗ trợ | 172.19.0.4:6443 | Cần kiểm tra cấu hình TLS của API server | Điều tra thêm |
| Low | Mẫu: HTTP server banner | 172.19.0.3:30080 | Chỉ lộ phiên bản | Chấp nhận, ghi lại |

## Phần 3 — Quét image và cấu hình bằng Trivy (chưa chạy trong lab)

Nessus quét máy chủ. Trivy quét image container và manifest, phù hợp để tìm lỗ hổng trước khi deploy.

```powershell
trivy image nginx:1.27-alpine                 # quét CVE trong image
trivy config .\manifests                      # tìm sai cấu hình trong manifest
trivy k8s --report summary cluster            # quét cụm đang chạy
```

Giải thích:
- `image <tên:tag>`: quét các gói phần mềm trong image.
- `config <thư mục>`: đọc manifest YAML và báo cấu hình không an toàn, ví dụ thiếu `securityContext`.
- `k8s --report summary cluster`: quét cụm, báo cáo rút gọn. Cần kubeconfig trỏ đến cụm.

Đọc kết quả Trivy theo cùng quy trình: Severity, CVE hoặc mã check, đường dẫn tài nguyên, và cách sửa (`FixedVersion` nếu có).

## Luyện tập

1. Chạy Basic Network Scan trên ba IP node và lưu báo cáo dạng CSV.
2. Lọc báo cáo, chọn 5 phát hiện High hoặc Critical đầu tiên. Với mỗi phát hiện, điền vào bảng: Plugin ID, Host:Port, Output, và quyết định (sửa / chấp nhận / dương tính giả / điều tra thêm).
3. Chọn một phát hiện bất kỳ và xác minh bằng request thủ công, giống ví dụ kubelet ở trên. Ghi lại lệnh và output.
4. So sánh kết quả với kube-bench (Bài 14): những gì cả hai cùng phát hiện, những gì chỉ có một bên.

## Xác minh

- Nessus API trả `"status":"ready"`.
- Báo cáo có danh sách host, cổng và phát hiện với đủ các trường Severity, Plugin ID, Solution, Output.
- Mỗi phát hiện High hoặc Critical đã có quyết định và bằng chứng.

## Kết quả của bạn

Điền sau khi quét thật:

| Ngày quét | Policy | Số host | Critical | High | Medium | Low | Ghi chú |
|---|---|---|---|---|---|---|---|
| | | | | | | | |

## Đáp án gợi ý

- Phát hiện kubelet anonymous: đối chiếu với kết quả `401` ở trên, đa số trường hợp là dương tính giả nếu kubelet đã bật xác thực.
- Phát hiện TLS cũ: kiểm tra phiên bản TLS và cipher mà API server hỗ trợ. Nếu chỉ hỗ trợ TLS 1.2 trở lên, đa số cảnh báo sẽ không còn ý nghĩa.
- Cách ghi nhận một phát hiện chấp nhận được: ghi lý do, người chịu trách nhiệm, và ngày xem lại.
