# Bài 5 — Ingress nginx và cert-manager

## Mục tiêu

- Cấu hình Ingress controller để đưa HTTP/HTTPS từ ngoài vào Service nội bộ.
- Dùng cert-manager tự động cấp chứng chỉ TLS cho tên miền.
- Hiểu luồng: `curl` → port 80/443 → ingress-nginx → Service `web` → pod `web`.

## Nội dung chính

### ingress-nginx

Cài bằng Helm với values `manifests/helm/ingress-nginx-values.yaml`:

```yaml
controller:
  hostPort:
    enabled: true          # pod bind trực tiếp cổng 80/443 của node
    ports: { http: 80, https: 443 }
  nodeSelector:
    ingress-ready: "true"  # chỉ chạy trên node control-plane (label từ kind)
  tolerations:
    - key: node-role.kubernetes.io/control-plane
      operator: Equal
      effect: NoSchedule
  service:
    type: ClusterIP
  metrics:
    enabled: true
    serviceMonitor:
      enabled: true        # để Prometheus scrape metrics (Bài 12)
      additionalLabels: { release: monitoring }
```

- `IngressClass` tên `nginx`.
- kind đã map Windows `80/443` → control-plane `80/443`, nên request đi thẳng vào pod ingress-nginx.
- HTTP mặc định bị chuyển hướng 308 sang HTTPS khi Ingress có cấu hình TLS.

### cert-manager

- Cài bằng Helm (`manifests/helm/cert-manager-values.yaml`) với `crds.enabled: true` để tạo các CRD `cert-manager.io/v1`.
- 3 thành phần: `cert-manager` (controller), `cert-manager-webhook`, `cert-manager-cainjector` trong namespace `cert-manager`.
- `ClusterIssuer` tự ký trong `manifests/12-clusterissuer-selfsigned.yaml`:

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: selfsigned-issuer
spec:
  selfSigned: {}
```

- Ingress `web` (`manifests/13-ingress-web.yaml`) có annotation `cert-manager.io/cluster-issuer: selfsigned-issuer` và `tls.secretName: web-tls`. cert-manager tự tạo `Certificate web-tls`, sinh cặp khóa và ghi vào Secret `web-tls` (loại `kubernetes.io/tls`).

## Lý thuyết và khái niệm

- **Ingress:** đối tượng định nghĩa quy tắc định tuyến HTTP/HTTPS theo **host** và **path** tới Service (lớp 7). Chỉ có tác dụng khi có Ingress Controller.
- **Ingress Controller:** pod thực sự xử lý traffic. Lab dùng **ingress-nginx**.
- **IngressClass:** nhãn chọn controller nào xử lý Ingress nào. Lab dùng `nginx`.
- **TLS termination:** Ingress giải mã HTTPS tại controller, rồi chuyển HTTP thường tới Service bên trong.
- **hostPort:** pod bind trực tiếp cổng 80/443 của node. Kết hợp với `extraPortMappings` (Bài 1) để truy cập từ Windows.
- **Helm và values:** Helm là trình quản lý gói K8s. Một **chart** là gói YAML, **values** là file cấu hình tham số hóa chart. `release` là một lần cài chart.
- **cert-manager:** controller tự cấp và gia hạn chứng chỉ TLS. Các khái niệm chính:
  - **Issuer / ClusterIssuer:** nguồn cấp chứng chỉ. `ClusterIssuer` dùng được cho mọi namespace.
  - **Certificate:** yêu cầu một chứng chỉ cụ thể.
  - **Secret kiểu `kubernetes.io/tls`:** nơi lưu `tls.crt`, `tls.key`, `ca.crt`.
- **selfSigned:** issuer tự ký, không có CA công khai. Phù hợp lab, trình duyệt sẽ cảnh báo.
- **Annotation `cert-manager.io/cluster-issuer`:** cho cert-manager biết cần tạo Certificate cho Ingress này.

**Nhắc lại:** Service `web` (ClusterIP, Bài 4) là backend của Ingress. Pod ingress-nginx chạy trên control-plane nhờ label `ingress-ready` (Bài 1).

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem controller và tài nguyên Ingress/Certificate/Secret
kubectl -n ingress-nginx get pods,svc
kubectl -n demo get ingress,certificate,secret

# 2. Xem nội dung Ingress
kubectl -n demo get ingress web -o yaml

# 3. Truy cập HTTPS web.local (helper tự chọn IP host và thêm --resolve)
.\scripts\lab-curl.ps1 -Url "https://web.local/" -ResolveHost "web.local" -ResolvePort 443

# 4. Kiểm tra HTTP bị chuyển hướng sang HTTPS (HTTP 308)
$ip = Get-LabHostIp
curl.exe -s -o NUL -w "http_status=%{http_code}`n" --resolve "web.local:80:$ip" http://web.local/

# 5. Truy cập Grafana qua Ingress (Ingress monitoring-grafana)
.\scripts\lab-curl.ps1 -Url "https://grafana.local/api/health" -ResolveHost "grafana.local" -ResolvePort 443
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl -n ingress-nginx get pods,svc` | Xem controller và Service của nó | `pods,svc`: hai loại cùng lúc |
| `kubectl -n demo get ingress,certificate,secret` | Xem Ingress, Certificate, Secret trong `demo` | Liệt kê ba loại tài nguyên liên quan đến TLS |
| `kubectl -n demo get ingress web -o yaml` | Xem đầy đủ khai báo Ingress | `-o yaml`: in toàn bộ manifest hiện tại |
| `.\scripts\lab-curl.ps1 -Url "..." -ResolveHost "web.local" -ResolvePort 443` | Gọi HTTPS, tự chọn IP host và thêm `--resolve` | `-Url`: địa chỉ; `-ResolveHost`: tên miền muốn ép; `-ResolvePort`: cổng |
| `curl.exe -s -o NUL -w "http_status=%{http_code}`n" --resolve "web.local:80:$ip" URL` | Gọi HTTP và chỉ in mã trạng thái | `-o NUL`: bỏ nội dung; `-w "%{http_code}"`: in mã HTTP; `--resolve host:port:ip`: ép tên miền tới IP mà không sửa file hosts |
| `Get-LabHostIp` | Lấy IPv4 của máy host | Không tham số |

**Nhắc nhanh:** HTTP `308` nghĩa là chuyển hướng vĩnh viễn sang HTTPS. `--resolve` giúp test tên miền `web.local` mà không cần sửa file hosts của Windows.

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl -n ingress-nginx get pods,svc
pod/ingress-nginx-controller-6d465d6766-xwg6d  1/1 Running  (IP 192.168.107.202, node k8s-lab-control-plane)
service/ingress-nginx-controller  ClusterIP  10.96.187.107  80/TCP,443/TCP

$ kubectl -n demo get ingress,certificate,secret
ingress.networking.k8s.io/web          nginx  web.local  10.96.187.107  80, 443
certificate.cert-manager.io/web-tls    True   web-tls
secret/app-secret   Opaque              DATA 2
secret/web-tls      kubernetes.io/tls   DATA 3

$ lab-curl.ps1 -Url "https://web.local/" ...
<h1>Kubernetes Lab - Web</h1>
<p>Noi dung trang nay duoc mount tu ConfigMap <code>web-content</code>.</p>

$ curl ... http://web.local/  →  http_status=308

$ lab-curl.ps1 -Url "https://grafana.local/api/health" ...
<h1>503 Service Temporarily Unavailable</h1>   <-- KHÔNG ĐẠT (xem Bài 12)
```

**Giải thích output:**
- **`ingress-nginx-controller` chạy trên control-plane:** nhờ label `ingress-ready=true` và `nodeSelector`. Đây là node có `hostPort` 80/443.
- **`ADDRESS 10.96.187.107`:** là ClusterIP của Service controller. Ingress dùng địa chỉ này để báo nó đang được phục vụ bởi controller nào.
- **`READY True` của `web-tls`:** cert-manager đã cấp chứng chỉ. `DATA 3` (`tls.crt`, `tls.key`, `ca.crt`) là số khóa trong Secret.
- **`app-secret Opaque DATA 2`:** Secret thường (không phải TLS), có 2 khóa `APP_USER` và `APP_PASSWORD`.
- **HTTPS trả HTML:** TLS đã hoạt động từ đầu đến cuối (curl chấp nhận chứng chỉ nhờ `lab-curl.ps1`, không cần `-k`).
- **`308`:** HTTP bị chuyển hướng sang HTTPS, đúng như kỳ vọng.
- **`503` của Grafana:** không phải lỗi TLS hay Ingress. Ingress có đường đi nhưng **không có backend nào sẵn sàng** (pod Grafana không Ready, chi tiết ở Bài 12). Phân biệt được điều này giúp khoanh vùng lỗi nhanh.

## Xác minh

Kết quả mong đợi:

- Pod `ingress-nginx-controller-*` chạy trên `k8s-lab-control-plane`, Service `ingress-nginx-controller` loại ClusterIP.
- `kubectl -n demo get ingress web` có `CLASS=nginx`, `HOSTS=web.local`, `ADDRESS` là IP (ví dụ `10.96.187.107`).
- `kubectl -n demo get certificate web-tls`: `READY=True`, `SECRET=web-tls`.
- `kubectl -n demo get secret web-tls`: loại `kubernetes.io/tls`, có 3 khóa (tls.crt, tls.key, ca.crt).
- `lab-curl.ps1` HTTPS trả về HTML có `<h1>Kubernetes Lab - Web</h1>`; HTTP trả `http_status=308`.
- `grafana.local/api/health` trả JSON có `"database": "ok"` (Grafana 13.4.0).

## Luyện tập thêm và đáp án

Tạo thêm Ingress `web-extra` cho host `extra.local` cũng trỏ tới Service `web`, dùng cert-manager tự cấp TLS, rồi truy cập thử bằng `lab-curl.ps1`.

**Đáp án:**

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: web-extra
  namespace: demo
  annotations:
    cert-manager.io/cluster-issuer: selfsigned-issuer
spec:
  ingressClassName: nginx
  tls:
    - hosts: [extra.local]
      secretName: web-extra-tls
  rules:
    - host: extra.local
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: web
                port:
                  number: 80
```

```powershell
# Lưu YAML trên vào file tạm (hoặc dùng here-string) rồi apply
kubectl -n demo wait --for=condition=Ready certificate/web-extra-tls --timeout 90s
.\scripts\lab-curl.ps1 -Url "https://extra.local/" -ResolveHost "extra.local" -ResolvePort 443 | Select-String "Kubernetes Lab"
# Sau khi thử xong:
kubectl -n demo delete ingress web-extra
kubectl -n demo delete secret web-extra-tls --ignore-not-found
```

- Kết quả mong đợi: `certificate/web-extra-tls` Ready và curl trả về HTML của web.
- Đáp án chính thức của bài: `manifests/12-clusterissuer-selfsigned.yaml`, `manifests/13-ingress-web.yaml`, `manifests/helm/ingress-nginx-values.yaml`.
