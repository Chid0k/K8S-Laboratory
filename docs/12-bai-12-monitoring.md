# Bài 12 — Observability: Prometheus, Grafana, Alertmanager

## Mục tiêu

- Hiểu bộ giám sát chuẩn của Kubernetes: Prometheus Operator, Prometheus, Alertmanager, Grafana, node-exporter, kube-state-metrics.
- Truy cập Grafana qua Ingress TLS; truy vấn Prometheus qua API proxy.
- Biết cách Prometheus phát hiện target qua ServiceMonitor (ví dụ ingress-nginx).

## Nội dung chính

Cài bằng Helm release `monitoring` (chart `kube-prometheus-stack` 96.9.1, app v0.96.0) trong namespace `monitoring`, values ở `manifests/helm/kube-prometheus-stack-values.yaml`:

| Thành phần | Dạng | Ghi chú trong lab |
|---|---|---|
| Prometheus Operator | Deployment `monitoring-kube-prometheus-operator` | Quản lý Prometheus/Alertmanager qua CRD |
| Prometheus | StatefulSet `prometheus-monitoring-kube-prometheus-prometheus` | Retention 6h, không lưu đĩa (lab), resources giới hạn |
| Alertmanager | StatefulSet `alertmanager-monitoring-kube-prometheus-alertmanager` | 1 replica, chưa cấu hình route nhận cảnh báo |
| Grafana | Deployment `monitoring-grafana` | `admin` / `admin123`; Ingress `grafana.local`, TLS `grafana-tls` |
| kube-state-metrics | Deployment `monitoring-kube-state-metrics` | Sinh metric trạng thái object K8s |
| node-exporter | DaemonSet `monitoring-prometheus-node-exporter` | 3 pod, mỗi node 1 pod (metric CPU/RAM/disk của node) |

Điểm cấu hình quan trọng trong values:

- `prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues: false` → Prometheus nhận **mọi** ServiceMonitor/PodMonitor/Rule (không chỉ có label `release=monitoring`).
- `grafana.ingress` bật với `ingressClassName: nginx`, annotation `cert-manager.io/cluster-issuer: selfsigned-issuer`, host `grafana.local`.
- ingress-nginx bật metrics + ServiceMonitor (`manifests/helm/ingress-nginx-values.yaml`), nên Prometheus tự scrape `ingress-nginx-controller-metrics`.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem workload monitoring
kubectl -n monitoring get pods -o wide
kubectl -n monitoring get deploy,statefulset,daemonset,svc
kubectl -n monitoring get ingress,certificate

# 2. Xem ServiceMonitor của ingress-nginx
kubectl -n ingress-nginx get servicemonitor

# 3. Truy cập Grafana qua Ingress TLS
.\scripts\lab-curl.ps1 -Url "https://grafana.local/api/health" -ResolveHost "grafana.local"
.\scripts\lab-curl.ps1 -Url "https://grafana.local/login" -ResolveHost "grafana.local" | Select-String "<title>"
# Mở UI (nếu phân giải được grafana.local) bằng tài khoản admin / admin123

# 4. Truy vấn Prometheus qua Kubernetes API proxy (không cần port-forward)
kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=count(up)"
kubectl get --raw "/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query?query=up%7Bnamespace%3D%22ingress-nginx%22%7D"
```

## Xác minh

Kết quả mong đợi:

- Namespace `monitoring` có các pod Running: operator, grafana (3 container), kube-state-metrics, node-exporter (3 pod), Prometheus, Alertmanager.
- `kubectl -n monitoring get ingress`: `monitoring-grafana`, host `grafana.local`, `ADDRESS` là IP; Certificate `grafana-tls` Ready=True.
- `lab-curl.ps1` tới `/api/health` trả JSON:
  ```json
  { "database": "ok", "version": "13.4.0", ... }
  ```
- Trang `/login` có `<title>Grafana</title>`.
- Prometheus query `count(up)` trả giá trị `29` (số target đang up; có thể thay đổi nhẹ).
- Query `up{namespace="ingress-nginx"}` trả 1 kết quả với `job="ingress-nginx-controller-metrics"`, `instance="192.168.107.197:10254"`, value `1`.
- `kubectl -n ingress-nginx get servicemonitor` có `ingress-nginx-controller`.

## Luyện tập thêm và đáp án

1. Tự đặt câu hỏi: có bao nhiêu target đang `up` và target của ingress-nginx nằm ở đâu?
   - **Đáp án:** dùng 2 truy vấn ở mục Luyện tập; kết quả `count(up)=29`, target ingress `192.168.107.197:10254`, value `1`.
2. Kiểm tra Grafana có được cấp chứng chỉ bởi cert-manager không:
   - **Đáp án:** `kubectl -n monitoring get certificate grafana-tls` → Ready=True, SECRET `grafana-tls`; secret loại `kubernetes.io/tls`.
3. Đáp án cấu hình chính thức: `manifests/helm/kube-prometheus-stack-values.yaml`, `manifests/helm/ingress-nginx-values.yaml`.

Ghi chú lab: Prometheus không bật lưu trữ đĩa và Alertmanager chưa cấu hình nhận cảnh báo để tiết kiệm tài nguyên. Ở hệ thống lớn sẽ dùng PVC cho Prometheus/Alertmanager và cấu hình Alertmanager receiver (email/Slack/Webhook).
