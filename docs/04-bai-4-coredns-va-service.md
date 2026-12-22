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

## Lý thuyết và khái niệm

- **Service:** địa chỉ ổn định cho một nhóm pod. Service chọn pod qua `selector` (label). Pod đến rồi đi thì IP thay đổi, Service thì không.
- **EndpointSlice:** danh sách IP và cổng của các pod thực sự được Service chọn. Dùng `kubectl get endpointslice` để xem.
- **ClusterIP:** Service chỉ truy cập được bên trong cụm. Đây là loại mặc định.
- **NodePort:** mở một cổng (30000–32767) trên mọi node. Lab dùng `30080` để truy cập từ Windows.
- **Headless (`clusterIP: None`):** không có IP ảo. DNS trả về trực tiếp IP của từng pod. StatefulSet dùng loại này để mỗi pod có tên DNS riêng (ví dụ `redis-0.redis`).
- **LoadBalancer:** yêu cầu một IP bên ngoài từ nhà cung cấp hoặc từ MetalLB (Bài 11).
- **CoreDNS:** DNS nội bộ của cụm, chạy ở `kube-system`. Service `kube-dns` có IP `10.96.0.10`, pod được cấu hình dùng IP này làm DNS.
- **Tên DNS đầy đủ (FQDN):** `<service>.<namespace>.svc.cluster.local`. Có thể rút gọn thành `<service>` trong cùng namespace, hoặc `<service>.<namespace>` từ namespace khác.

**Nhắc lại:** Calico (Bài 3) cung cấp mạng để DNS và Service hoạt động. kube-proxy (Bài 2) là thành phần ghi luật để Service chuyển traffic tới pod.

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

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl -n kube-system get deploy,pods,svc -l k8s-app=kube-dns` | Xem Deployment, pod và Service của CoreDNS | `deploy,pods,svc`: nhiều loại cùng lúc; `-l`: lọc theo label |
| `kubectl -n demo get svc` | Liệt kê Service trong `demo` | Loại, ClusterIP, NodePort, EXTERNAL-IP |
| `kubectl -n demo get endpointslice -l kubernetes.io/service-name=redis` | Xem pod thực sự đứng sau Service `redis` | `-l kubernetes.io/service-name=<tên>`: EndpointSlice của Service đó |
| `kubectl -n netpol-demo exec client-allowed -- nslookup <tên>` | Phân giải DNS từ trong pod | `nslookup`: hỏi DNS, in IP tương ứng với tên |
| `Get-LabHostIp` | Hàm trong `env.ps1`, trả IPv4 của máy host | Dùng thay cho `127.0.0.1` vì `wslrelay.exe` giữ cổng localhost |
| `curl.exe -s "http://${ip}:30080/"` | Gọi NodePort từ Windows | `-s`: silent, không in tiến trình; `${ip}`: IP host |
| `\| Select-String "Kubernetes Lab"` | Lọc dòng có chuỗi cần tìm | Giữ dòng khớp |
| `kubectl -n ingress-nginx exec deploy/... -- sh -c '...'` | Chạy lệnh trong pod ingress-nginx | `deploy/<tên>`: chọn pod qua Deployment; `sh -c`: chạy chuỗi shell |
| `wget -q -T 3 -O - URL \| grep -c "..."` | Tải URL và đếm dòng khớp | `grep -c`: chỉ in số dòng khớp |
| `@' ... '@ \| kubectl apply -f -` | Đưa YAML từ here-string vào `kubectl apply` | `-f -`: đọc manifest từ stdin |
| `kubectl -n demo delete svc web-debug` | Xóa Service thử nghiệm | `delete svc <tên>`: xóa đúng một Service |

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl -n kube-system get deploy,pods,svc -l k8s-app=kube-dns
deployment.apps/coredns  2/2  2  2
pod/coredns-559f6c778d-5r2pz  1/1 Running
pod/coredns-559f6c778d-xvm4k  1/1 Running
service/kube-dns  ClusterIP  10.96.0.10  53/UDP,53/TCP,9153/TCP

$ kubectl -n demo get svc
redis          ClusterIP     None             6379/TCP
web            ClusterIP     10.101.40.25     80/TCP
web-lb         LoadBalancer  10.111.210.67    172.19.255.200   80:32255/TCP
web-nodeport   NodePort      10.98.79.43      80:30080/TCP

$ kubectl -n demo get endpointslice -l kubernetes.io/service-name=redis
redis-cl75h  IPv4  6379  192.168.217.172

$ nslookup server.netpol-demo.svc.cluster.local
Server: 10.96.0.10   Name: server.netpol-demo.svc.cluster.local   Address: 10.104.83.8
$ nslookup web.demo.svc.cluster.local
Server: 10.96.0.10   Name: web.demo.svc.cluster.local            Address: 10.101.40.25

$ curl.exe -s "http://172.29.96.1:30080/"  →  <h1>Kubernetes Lab - Web</h1>

$ Luyện tập thêm (web-debug): kết quả = 1
```

**Giải thích output:**
- **`kube-dns` có ClusterIP `10.96.0.10`:** đây là địa chỉ mà mọi pod dùng làm DNS server (xem dòng `Server:` trong nslookup). `9153/TCP` là cổng metric của CoreDNS.
- **Headless `redis` có `CLUSTER-IP None`:** không có IP ảo, DNS trả về IP của pod. Vì vậy `EXTERNAL-IP` và `CLUSTER-IP` đều không có giá trị ảo.
- **Cột `PORT(S)` dạng `80:30080/TCP`:** cổng Service 80 và NodePort 30080. `web-lb` tự sinh thêm NodePort `32255`.
- **EndpointSlice `192.168.217.172`:** là IP của pod `redis-0` tại thời điểm chạy. Sau khi pod được tạo lại (Bài 7), IP đổi sang `.179`, EndpointSlice cập nhật theo. Đây là minh họa cho việc Service ổn định còn IP pod thì không.
- **`nslookup` có `Server: 10.96.0.10`:** pod hỏi DNS qua CoreDNS, đúng như thiết kế.
- **`web-debug` trả `1`:** Service mới được tạo ngay, phân giải DNS được và trỏ đúng tới pod web. Đây là bằng chứng Service chỉ là một tầng chọn pod theo label.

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
