# Bài 11 — MetalLB (Service LoadBalancer)

## Mục tiêu

- Hiểu vì sao cụm tự quản (kind) cần MetalLB để Service `type: LoadBalancer` có IP.
- Cấu hình IPAddressPool và L2Advertisement; kiểm tra VIP hoạt động.

## Nội dung chính

- Trong cloud, `Service type: LoadBalancer` sẽ xin cloud một IP/NLB. kind không có cloud nên EXTERNAL-IP luôn `<pending>` nếu không có thêm thành phần.
- **MetalLB** (Helm chart 0.16.2, namespace `metallb-system`) cài:
  - `metallb-controller`: cấp IP cho Service LoadBalancer.
  - `metallb-speaker` (DaemonSet): quảng bá IP theo L2 (trả lời ARP) từ các node.
  - `metallb-frr-k8s`: thành phần FRR đi kèm của chart (không dùng cho L2 trong lab).
- Cấu hình pool ở `manifests/helm/metallb-ip-pool.yaml`:
  ```yaml
  apiVersion: metallb.io/v1beta1
  kind: IPAddressPool
  metadata:
    name: lab-pool
    namespace: metallb-system
  spec:
    addresses:
      - 172.19.255.200-172.19.255.250
    autoAssign: true
  ---
  apiVersion: metallb.io/v1beta1
  kind: L2Advertisement
  metadata:
    name: lab-l2
    namespace: metallb-system
  spec:
    ipAddressPools:
      - lab-pool
  ```
- Dải IP này phải nằm trong subnet của Docker network `kind` (`172.19.0.0/16` trên máy này). Kiểm tra:
  ```powershell
  docker network inspect kind --format "{{json .IPAM.Config}}"
  ```
- Service `web-lb` (`manifests/20-service-web-lb.yaml`) kiểu LoadBalancer đã nhận `EXTERNAL-IP: 172.19.255.200`; MetalLB bầu một node quảng bá bằng L2 ARP.

## Lý thuyết và khái niệm

- **Service type LoadBalancer:** yêu cầu một IP bên ngoài. Trong cloud, nhà cung cấp cấp IP; trong kind, không có gì cấp nên EXTERNAL-IP là `<pending>`.
- **MetalLB:** triển khai LoadBalancer cho cụm tự quản (bare metal, kind). Gồm:
  - **controller:** cấp IP từ pool.
  - **speaker:** quảng bá IP ra mạng.
- **IPAddressPool:** dải IP MetalLB được phép cấp.
- **L2Advertisement (Layer 2):** một node trả lời ARP cho IP VIP. Node đó nhận traffic rồi chuyển tới pod. Nếu node đó hỏng, MetalLB bầu node khác.
- **ARP:** giao thức tìm địa chỉ MAC theo IP trong cùng mạng LAN.
- **VIP (Virtual IP):** IP ảo, không gắn cố định với một máy.
- **Điều kiện:** dải IP phải nằm trong subnet của mạng Docker `kind` (`172.19.0.0/16`), nếu không client sẽ không tới được.

**Nhắc lại:** Các loại Service từ Bài 4 (LoadBalancer là loại thứ tư); mạng Docker từ Bài 1 là nền để MetalLB quảng bá IP.

## Luyện tập

```powershell
. .\scripts\env.ps1

# 1. Xem thành phần MetalLB và pool
kubectl -n metallb-system get pods -o wide
kubectl -n metallb-system get ipaddresspool,l2advertisement
kubectl get svc -n demo web-lb

# 2. Xem event cấp IP / quảng bá
kubectl -n demo describe svc web-lb | Select-String "IPAllocated|nodeAssigned"

# 3. Test VIP từ trong cụm (pod ingress-nginx không bị NetworkPolicy chặn)
kubectl -n ingress-nginx exec deploy/ingress-nginx-controller -- sh -c 'wget -q -T 4 -O - http://172.19.255.200/ | grep -c Kubernetes'

# 4. Test VIP từ node (cùng mạng Docker với MetalLB)
docker exec k8s-lab-worker curl -s -m 4 -o /dev/null -w "vip_http=%{http_code}`n" -H "Host: web.local" http://172.19.255.200/
```

## Giải thích lệnh

| Lệnh | Ý nghĩa | Tham số quan trọng |
|---|---|---|
| `kubectl -n metallb-system get pods -o wide` | Xem pod MetalLB và node chạy speaker | `-o wide`: thêm node |
| `kubectl -n metallb-system get ipaddresspool,l2advertisement` | Xem pool và cấu hình L2 | Liệt kê hai loại CRD cùng lúc |
| `kubectl get svc -n demo web-lb` | Xem Service LoadBalancer và EXTERNAL-IP | Cột EXTERNAL-IP |
| `kubectl -n demo describe svc web-lb \| Select-String "..."` | Xem event cấp IP và node quảng bá | `describe`: in chi tiết và event |
| `kubectl -n ingress-nginx exec deploy/... -- sh -c 'wget ... \| grep -c Kubernetes'` | Test VIP từ trong cụm | `grep -c`: đếm dòng khớp |
| `docker exec k8s-lab-worker curl -s -m 4 -o /dev/null -w "vip_http=%{http_code}`n" -H "Host: web.local" http://172.19.255.200/` | Test VIP từ node | `-s`: silent; `-m 4`: timeout 4 giây; `-o /dev/null`: bỏ nội dung; `-w "%{http_code}"`: in mã HTTP; `-H "Host: ..."`: gửi tiêu đề Host để Ingress chọn đúng site |
| `docker network inspect kind --format "{{json .IPAM.Config}}"` | Xem subnet của mạng Docker `kind` | `--format`: trích trường bằng Go template; `{{json ...}}`: in dạng JSON |
| `kubectl -n demo expose deploy web --name=web-lb2 --type=LoadBalancer --port=80 --target-port=80` | Tạo Service từ Deployment | `--name`; `--type`; `--port`: cổng Service; `--target-port`: cổng container |

## Kết quả thực tế (chạy ngày 22/12/2026)

```text
$ kubectl -n metallb-system get ipaddresspool,l2advertisement
ipaddresspool.metallb.io/lab-pool   AUTO ASSIGN true   ADDRESSES ["172.19.255.200-172.19.255.250"]
l2advertisement.metallb.io/lab-l2   IPADDRESSPOOLS ["lab-pool"]

$ kubectl get svc -n demo web-lb
web-lb  LoadBalancer  10.111.210.67  172.19.255.200  80:32255/TCP

$ docker network inspect kind --format "{{json .IPAM.Config}}"
[{"Subnet":"fc00:f853:ccd:e793::/64", ...}, {"Subnet":"172.19.0.0/16","Gateway":"172.19.0.1"}]

$ Test VIP từ pod ingress-nginx:  1
$ Test VIP từ node (docker exec ... curl):  vip_http=200

$ expose web-lb2 (thử nghiệm):
web-lb2  LoadBalancer  10.102.212.154  172.19.255.201  80:31334/TCP
```

**Giải thích output:**
- **`AUTO ASSIGN true`:** MetalLB tự cấp IP từ pool khi có Service LoadBalancer mới, không cần chỉ định.
- **`EXTERNAL-IP 172.19.255.200`:** IP lấy từ pool. Nằm trong subnet `172.19.0.0/16` của mạng Docker `kind`, nên máy khác trong mạng này tới được.
- **Subnet IPv6 `fc00:...`:** mạng Docker có cả IPv4 và IPv6. Chỉ dải IPv4 `172.19.0.0/16` có liên quan đến MetalLB trong lab.
- **`web-lb2` nhận `172.19.255.201`:** đúng như dự đoán trong bài. IP được cấp tuần tự từ pool.
- **`vip_http=200`:** traffic tới VIP đi qua L2 ARP tới một node, rồi kube-proxy chuyển tới pod web. Đây là đường đi đầy đủ của Service LoadBalancer.

## Xác minh

Kết quả mong đợi:

- `metallb-controller` 1/1 Running; `metallb-speaker-*` 3 pod 1/1 Running (mỗi node 1 pod); `metallb-frr-k8s-*` 3 pod Running.
- `IPAddressPool lab-pool` có địa chỉ `172.19.255.200-172.19.255.250`; `L2Advertisement lab-l2` trỏ tới `lab-pool`.
- `kubectl -n demo get svc web-lb`: `TYPE=LoadBalancer`, `EXTERNAL-IP=172.19.255.200`, `PORT(S)=80:32255/TCP` (NodePort tự sinh có thể khác).
- Event có dạng:
  ```text
  Normal  IPAllocated    Assigned IP ["172.19.255.200"]
  Normal  nodeAssigned   announcing from node "k8s-lab-worker2" with protocol "layer2"
  ```
- Test VIP trả về `1` (grep đếm dòng chứa `Kubernetes`) và HTTP 200 từ node.

## Luyện tập thêm và đáp án

Tạo thêm Service LoadBalancer thứ hai cho `deploy/web`, kiểm tra IP được cấp tiếp theo rồi xóa.

```powershell
kubectl -n demo expose deploy web --name=web-lb2 --type=LoadBalancer --port=80 --target-port=80
kubectl -n demo get svc web-lb web-lb2
# Kết quả mong đợi: web-lb2 nhận EXTERNAL-IP 172.19.255.201
kubectl -n demo delete svc web-lb2
```

- Nếu EXTERNAL-IP cứ `<pending>`: kiểm tra pool có nằm trong subnet `kind` không, IP đã bị dùng chưa, và xem log `kubectl -n metallb-system logs ds/metallb-speaker`.
- Đáp án chính thức: `manifests/20-service-web-lb.yaml`, `manifests/helm/metallb-ip-pool.yaml`, cài đặt bằng `scripts/04-install-addons.ps1`.
