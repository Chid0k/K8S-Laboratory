# Bài 4 — CoreDNS và các loại Service

## Mục tiêu

- Hiểu cách Kubernetes phân giải tên dịch vụ bằng CoreDNS.
- Phân biệt Service: ClusterIP, NodePort, Headless, LoadBalancer.
- Truy cập ứng dụng qua NodePort từ Windows.

## Nội dung chính

- **CoreDNS**: Deployment `coredns` (2 replica) trong `kube-system`, Service `kube-dns` có ClusterIP `10.96.0.10` cổng 53.
- Tên đầy đủ của Service: `<tên-service>.<namespace>.svc.cluster.local`.
- Các Service trong lab (`demo`):

| Service | Loại | Chi tiết | Dùng để |
|---|---|---|---|
| `web` | ClusterIP | 10.101.40.25:80 → pod `app=web` | Backend cho Ingress và gọi nội bộ |
| `web-nodeport` | NodePort | 80:30080 → pod `app=web` | Truy cập trực tiếp từ Windows qua `http://<IP-host>:30080/` |
| `redis` | Headless (`clusterIP: None`) | 6379 → `redis-0` | DNS ổn định cho StatefulSet |
| `web-lb` | LoadBalancer | EXTERNAL-IP `172.19.255.200` | Học MetalLB ở Bài 11 |

- CoreDNS cũng là thành phần phải được phép trong NetworkPolicy (Bài 9): pod bị default-deny vẫn cần rule cho phép egress tới `kube-dns` cổng 53.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem CoreDNS
kubectl -n kube-system get deploy,pods,svc -l k8s-app=kube-dns

# 2. Xem Service trong demo và EndpointSlice
kubectl -n demo get svc
kubectl -n demo get endpointslice -l kubernetes.io/service-name=redis

# 3. Phân giải DNS từ trong pod
kubectl -n netpol-demo exec client-allowed -- nslookup server.netpol-demo.svc.cluster.local
kubectl -n netpol-demo exec client-allowed -- nslookup web.demo.svc.cluster.local

# 4. Truy cập NodePort từ Windows (dùng IP host, không dùng 127.0.0.1)
$ip = Get-LabHostIp
Write-Output "hostIp=$ip"
curl.exe -s "http://${ip}:30080/" | Select-String "Kubernetes Lab"
```

## Xác minh

Kết quả mong đợi:

- CoreDNS có 2 pod `Running`, Service `kube-dns` ClusterIP `10.96.0.10` (cổng 53/UDP và 53/TCP).
- `nslookup server.netpol-demo.svc.cluster.local` trả về IP Service (ví dụ `10.104.83.8`).
- `nslookup web.demo.svc.cluster.local` trả về `10.101.40.25`.
- `kubectl -n demo get svc`: `web` ClusterIP, `web-nodeport` NodePort 30080, `redis` ClusterIP `None`, `web-lb` LoadBalancer `172.19.255.200`.
- Curl NodePort trả về HTML có `Kubernetes Lab`; mã HTTP 200.
- Nếu curl `127.0.0.1:30080` bị timeout: đó là do `wslrelay.exe` giữ cổng localhost trên máy này — dùng IP host như hướng dẫn (xem Bài 13).

## Luyện tập thêm và đáp án

Tạo thêm một Service ClusterIP tên `web-debug` trong namespace `demo` trỏ tới pod `app=web`, rồi test từ pod `ingress-nginx` (pod này không bị NetworkPolicy chặn egress).

**Đáp án:**

```yaml
apiVersion: v1
kind: Service
metadata:
  name: web-debug
  namespace: demo
spec:
  selector:
    app: web
  ports:
    - port: 80
      targetPort: 80
```

```powershell
@'
apiVersion: v1
kind: Service
metadata:
  name: web-debug
  namespace: demo
spec:
  selector:
    app: web
  ports:
    - port: 80
      targetPort: 80
'@ | kubectl apply -f -

kubectl -n ingress-nginx exec deploy/ingress-nginx-controller -- sh -c 'wget -q -T 3 -O - http://web-debug.demo.svc.cluster.local/ | grep -c "Kubernetes Lab"'
# Kết quả: 1

kubectl -n demo delete svc web-debug
```

- Kết quả đã kiểm chứng: lệnh trả về `1`, tức Service mới phân giải DNS và trỏ đúng tới các pod web.
- Đáp án chính thức của bài: các manifest `manifests/05-service-web.yaml`, `06-service-web-nodeport.yaml`, `08-statefulset-redis.yaml` (phần Service `redis`).
