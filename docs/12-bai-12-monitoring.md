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

## Lý thuyết và khái niệm

- **Prometheus:** hệ thống thu thập metric theo mô hình **pull**: định kỳ gọi endpoint `/metrics` của từng target để lấy số liệu, rồi lưu thành chuỗi thời gian (time series).
- **Target và scrape:** target là một endpoint được Prometheus lấy số liệu. Mỗi lần lấy gọi là scrape.
- **metric `up`:** Prometheus tự tạo cho mỗi target; giá trị `1` nghĩa là scrape thành công, `0` là thất bại.
- **PromQL:** ngôn ngữ truy vấn của Prometheus. Ví dụ `count(up)` đếm số target đang hoạt động.
- **Prometheus Operator:** controller quản lý Prometheus qua CRD, như `ServiceMonitor` (khai báo target bằng selector Service) và `PrometheusRule` (luật cảnh báo).
- **ServiceMonitor:** nói cho Prometheus biết scrape Service nào, cổng nào, đường dẫn nào.
- **node-exporter:** DaemonSet, cung cấp metric phần cứng và hệ điều hành của node.
- **kube-state-metrics:** sinh metric trạng thái của đối tượng K8s (số replica, trạng thái pod).
- **Alertmanager:** nhận cảnh báo từ Prometheus, nhóm, lọc và gửi đi (email, Slack...).
- **Grafana:** giao diện hiển thị dashboard từ nguồn dữ liệu Prometheus.

**Nhắc lại:** Ingress và TLS (Bài 5) để truy cập Grafana qua `https://grafana.local/`; số liệu CPU của metrics-server (Bài 10) là một loại metric khác, không đi qua Prometheus.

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

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl -n monitoring get pods -o wide` | Xem các pod monitoring | `-o wide`: thêm IP và node |
| `kubectl -n monitoring get deploy,statefulset,daemonset,svc` | Xem các loại workload và Service của monitoring | Nhiều loại cùng lúc |
| `kubectl -n monitoring get ingress,certificate` | Xem Ingress và chứng chỉ của Grafana | Liên quan đến Bài 5 |
| `kubectl -n ingress-nginx get servicemonitor` | Xem ServiceMonitor đã được tạo | `servicemonitor` là CRD của Prometheus Operator |
| `.\scripts\lab-curl.ps1 -Url "https://grafana.local/api/health" -ResolveHost "grafana.local"` | Kiểm tra sức khỏe Grafana qua HTTPS | Tham số giống Bài 5 |
| `... \| Select-String "<title>"` | Lấy dòng chứa thẻ `<title>` của trang | Dùng để xác nhận đúng trang Grafana |
| `kubectl get --raw "/api/v1/namespaces/monitoring/services/<svc>:9090/proxy/api/v1/query?query=..."` | Gọi API Prometheus qua proxy của API server | `--raw`: gửi đường dẫn thô; `/services/<tên>:<cổng>/proxy/`: đi qua Service; `query=`: biểu thức PromQL |
| `query=count(up)` | Đếm số target đang `up` | Kết quả là số target |
| `query=up{namespace="ingress-nginx"}` | Lấy `up` của target trong namespace `ingress-nginx` | `%7B` = `{`, `%22` = `"`, `%3D` = `=`, `%7D` = `}` (mã hóa URL) |

**Ghi nhớ:** `--raw` với đường dẫn proxy giúp truy vấn Prometheus mà không cần `port-forward`.

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl -n monitoring get pods -o wide
alertmanager-...-0                    2/2  Running   2 restarts
monitoring-grafana-57874b68d-5nk24    2/3  Running   8 restarts     <-- KHÔNG ĐẠT
monitoring-kube-prometheus-operator   1/1  Running
monitoring-kube-state-metrics         1/1  Running
monitoring-prometheus-node-exporter   1/1 x3 (mỗi node một pod)
prometheus-...-0                      2/2  Running

$ kubectl -n monitoring get ingress,certificate
ingress/monitoring-grafana     nginx  grafana.local  10.96.187.107  80, 443
certificate/grafana-tls        True   grafana-tls

$ query count(up)
{"status":"success","data":{"resultType":"vector","result":[{"metric":{},"value":[...,"29"]}]}}

$ query up{namespace="ingress-nginx"}
{"metric":{"job":"ingress-nginx-controller-metrics","instance":"192.168.107.202:10254", ...},"value":[...,"1"]}

$ lab-curl.ps1 https://grafana.local/api/health
<html><title>503 Service Temporarily Unavailable</title></html>    <-- KHÔNG ĐẠT

$ Chẩn đoán Grafana
Readiness probe failed: Get "http://192.168.217.159:3000/api/health": context deadline exceeded
Last State: Terminated  Reason: Error  Exit Code: 137  (lặp lại nhiều lần)
grafana container:  requests cpu=50m mem=128Mi   limits cpu=300m mem=256Mi
kubectl top (grafana):  CPU 300m (= limit)   MEMORY 237Mi (sát limit 256Mi)
Node k8s-lab-worker: MemoryPressure=False, DiskPressure=False  (node không thiếu tài nguyên)
```

**Giải thích output:**
- **`2/3 Running` của Grafana:** pod có 3 container, một trong các container đang không sẵn sàng. Đây là lý do pod không nhận traffic.
- **`count(up)=29`:** Prometheus đang scrape được 29 target. Đây là chỉ số tổng quát để kiểm tra Prometheus còn hoạt động.
- **`up{...}=1`:** target ingress-nginx đang được scrape thành công. Địa chỉ `192.168.107.202` là IP pod hiện tại. Tài liệu ghi `.197` là giá trị của lần chạy khác, IP pod thay đổi theo lần tạo.
- **Chẩn đoán Grafana:**
  - `Exit Code 137` là tiến trình bị kill bằng SIGKILL, thường do hết bộ nhớ (OOM) hoặc bị kubelet kill. Output không ghi rõ `OOMKilled`, nên đây là giả thuyết, chưa xác nhận.
  - CPU đang chạm đúng giới hạn 300m, nghĩa là container bị throttle, khiến health check timeout.
  - Bộ nhớ 237Mi gần giới hạn 256Mi, khả năng cao là nguyên nhân.
  - Node không thiếu tài nguyên, nên vấn đề nằm ở giới hạn của chính container chứ không phải của cả node.
- **Hướng sửa (chưa áp dụng):** tăng `limits` của Grafana trong `manifests/helm/kube-prometheus-stack-values.yaml` rồi `helm upgrade`. Cần xác nhận trước khi thay đổi.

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
