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

## Lý thuyết và khái niệm

- **NetworkPolicy:** tài nguyên quy định pod nào được phép nói chuyện với pod nào. Chỉ có hiệu lực khi CNI hỗ trợ (Calico trong lab, Bài 3).
- **podSelector:** chọn pod mà policy áp dụng. Pod trống `{}` nghĩa là mọi pod trong namespace.
- **policyTypes `Ingress` / `Egress`:** policy kiểm soát traffic vào (Ingress) hay ra (Egress).
- **Default deny:** policy chọn tất cả pod và không có rule cho phép. Khi đã có policy chọn một pod, mọi traffic không được rule nào cho phép sẽ bị chặn.
- **Allow-list:** thêm rule cho phép từng luồng cụ thể. Các rule cộng dồn, không có rule "deny" riêng.
- **from / to:** nguồn (Ingress) hoặc đích (Egress) được phép, chọn bằng `podSelector` và/hoặc `namespaceSelector`.
- **Cần mở DNS:** nếu default-deny chặn Egress, pod không hỏi được DNS. Phải mở UDP/TCP 53 tới CoreDNS.
- **Lưu ý:** NetworkPolicy chỉ có tác dụng khi CNI thực thi nó. Nếu cụm dùng CNI không hỗ trợ, policy được tạo nhưng không chặn gì. Lab dùng Calico nên policy có hiệu lực.

**Nhắc lại:** CoreDNS và Service `kube-dns` từ Bài 4 là đích của rule DNS; Calico (Bài 3) là thành phần thực thi policy; label của pod (Bài 6) là căn cứ để chọn pod.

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

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl -n netpol-demo get pods,svc,networkpolicy -o wide` | Xem đối tượng của bài | `networkpolicy` là tên viết đủ của `netpol` |
| `kubectl -n netpol-demo exec client-allowed -- wget -q -T 3 -O - http://server/` | Gọi `server` từ pod được phép | `-T 3`: timeout 3 giây, để không chờ lâu khi bị chặn |
| `kubectl -n netpol-demo exec client-blocked -- wget ...` | Gọi `server` từ pod bị chặn | Kết quả: timeout, do không có rule cho phép |
| `kubectl -n netpol-demo exec client-blocked -- nslookup ...` | Kiểm tra DNS vẫn chạy | Thành công nhờ rule `allow-dns-egress` |
| `kubectl -n demo exec deploy/web -- sh -c 'nc -w 2 redis 6379 </dev/null; echo EXIT=$?'` | Kiểm tra kết nối TCP tới Redis | `nc -w 2`: timeout 2 giây; `</dev/null`: không gửi dữ liệu; `echo EXIT=$?`: in mã thoát (0 = thành công) |
| `kubectl apply -f ...` / `kubectl delete -f ...` | Áp dụng hoặc gỡ policy từ file | `-f <file>`: đọc manifest từ file |
| `Start-Sleep -Seconds 5` | Chờ Calico cập nhật rule | Tránh test quá sớm |

**Ghi nhớ:** `EXIT=0` nghĩa là kết nối thành công, `EXIT=1` nghĩa là bị chặn.

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl -n netpol-demo get pods,svc,networkpolicy -o wide
client-allowed  1/1 Running  192.168.217.170  k8s-lab-worker
client-blocked  1/1 Running  192.168.217.171  k8s-lab-worker
server          1/1 Running  192.168.217.169  k8s-lab-worker
networkpolicy: allow-allowed-client-egress, allow-dns-egress, allow-server-ingress, default-deny-all

$ client-allowed → server:   <title>Welcome to nginx!</title> / <h1>Welcome to nginx!</h1>
$ client-blocked → server:   wget: download timed out     (EXIT=1)
$ client-blocked → DNS:      Address: 10.104.83.8          (DNS vẫn hoạt động)
$ web → redis:               EXIT=0
$ ingress-nginx → redis:     EXIT=1

--- Thử nghiệm: gỡ 4 policy ---
client-blocked → server:     <h1>Welcome to nginx!</h1>      (đã thông)
--- Áp dụng lại ---
client-blocked → server:     wget: download timed out       (đã chặn lại)
```

**Giải thích output:**
- **`download timed out` là kết quả đúng:** policy `default-deny-all` đã loại bỏ mọi egress của `client-blocked`. Không có lỗi `Connection refused` vì gói tin bị bỏ, không được trả lời.
- **`EXIT=0` và `EXIT=1`:** mã thoát của `nc`. `0` là kết nối TCP thành công, `1` là thất bại. Đây là cách kiểm tra cổng mà không cần công cụ phức tạp.
- **Web → Redis được phép, ingress-nginx → Redis bị chặn:** `allow-redis-ingress` chỉ cho pod có label `app=web` vào cổng 6379.
- **Thử nghiệm gỡ/áp dụng lại:** cho thấy policy là nguyên nhân chặn, không phải lỗi mạng. Lưu ý: các policy đã được xóa và tạo lại từ manifest nên tuổi (AGE) đã reset, nội dung không đổi.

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
