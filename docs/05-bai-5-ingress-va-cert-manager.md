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
