# Bài 9 — NetworkPolicy

## Mục tiêu

- Hiểu mô hình default-deny và allow-list của NetworkPolicy.
- Kiểm chứng policy chặn/cho phép traffic thật (do Calico thực thi).
- Nhớ rule đặc biệt cho DNS và policy bảo vệ Redis.

## Nội dung chính

Namespace `netpol-demo` (manifest `21-netpol-namespace.yaml`, `22-netpol-apps.yaml`, `23-netpol-policies.yaml`) gồm:

- `server`: pod nginx, Service `server` ClusterIP cổng 80.
- `client-allowed`: pod busybox, label `app=client, access=allowed`.
- `client-blocked`: pod busybox, label `app=client, access=blocked`.

4 NetworkPolicy trong `23-netpol-policies.yaml`:

| Policy | Tác dụng |
|---|---|
| `default-deny-all` | Chọn mọi pod trong `netpol-demo`, chặn toàn bộ Ingress + Egress |
| `allow-dns-egress` | Cho mọi pod egress tới pod `k8s-app=kube-dns` (kube-system) cổng 53 UDP/TCP |
| `allow-server-ingress` | Cho phép vào `server` cổng 80 chỉ từ pod `app=client, access=allowed` |
| `allow-allowed-client-egress` | Cho phép `client-allowed` egress tới `server` cổng 80 |

NetworkPolicy có tính **cộng dồn** (các rule cho phép cộng lại). Để một kết nối hai chiều thành công, cả phía nguồn (Egress) và phía đích (Ingress) đều phải được phép — đó là lý do cần cả 2 policy cho `client-allowed`. DNS phải được mở riêng vì default-deny chặn cả UDP 53.

Ngoài ra trong namespace `demo`, `manifests/15-networkpolicy-redis.yaml` có `allow-redis-ingress`: chỉ pod `app=web` được vào Redis cổng 6379 (điểm nhấn: policy chỉ áp dụng cho pod được chọn, không cần default-deny toàn namespace).

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem đối tượng trong netpol-demo
kubectl -n netpol-demo get pods,svc,networkpolicy -o wide

# 2. client-allowed gọi server -> THÀNH CÔNG
kubectl -n netpol-demo exec client-allowed -- wget -q -T 3 -O - http://server/ | Select-String "Welcome to nginx"

# 3. client-blocked gọi server -> BỊ CHẶN (timeout)
kubectl -n netpol-demo exec client-blocked -- wget -q -T 3 -O - http://server/

# 4. DNS vẫn hoạt động dù bị default-deny
kubectl -n netpol-demo exec client-blocked -- nslookup server.netpol-demo.svc.cluster.local

# 5. Policy Redis trong namespace demo
kubectl -n demo exec deploy/web -- sh -c 'nc -w 2 redis 6379 </dev/null; echo EXIT=$?'
kubectl -n ingress-nginx exec deploy/ingress-nginx-controller -- sh -c 'nc -w 2 redis.demo.svc.cluster.local 6379 </dev/null; echo EXIT=$?'
```

## Xác minh

Kết quả mong đợi:

- `client-allowed` → thấy `Welcome to nginx`.
- `client-blocked` → `wget: download timed out` sau ~3 giây (không có nội dung trang).
- `client-blocked` vẫn phân giải được `server.netpol-demo.svc.cluster.local` (nhờ `allow-dns-egress`).
- Web pod → Redis: `EXIT=0` (được phép); pod ingress-nginx → Redis: `EXIT=1` (bị chặn bởi `allow-redis-ingress`).

## Luyện tập thêm và đáp án

Thử bỏ toàn bộ policy để thấy `client-blocked` gọi được `server`, sau đó áp dụng lại để thấy bị chặn.

```powershell
# Gỡ 4 policy (chờ vài giây cho Calico cập nhật)
kubectl delete -f .\manifests\23-netpol-policies.yaml
Start-Sleep -Seconds 5
kubectl -n netpol-demo exec client-blocked -- wget -q -T 3 -O - http://server/ | Select-String "Welcome to nginx"

# Áp dụng lại
kubectl apply -f .\manifests\23-netpol-policies.yaml
Start-Sleep -Seconds 5
kubectl -n netpol-demo exec client-blocked -- wget -q -T 3 -O - http://server/
```

- Kết quả mong đợi: lần đầu thấy `Welcome to nginx`; sau khi apply lại thì timeout trở lại.
- Đáp án chính thức: `manifests/21-netpol-namespace.yaml`, `22-netpol-apps.yaml`, `23-netpol-policies.yaml`, `15-networkpolicy-redis.yaml`.
- Ghi nhớ: luôn mở DNS egress khi bật default-deny egress; policy không có `namespaceSelector`/`podSelector` phù hợp sẽ chặn hết.
