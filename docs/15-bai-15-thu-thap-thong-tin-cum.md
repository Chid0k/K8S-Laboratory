# Bài 15 — Thu thập thông tin về cụm (Reconnaissance)

> Dành cho mục đích **phòng thủ và đánh giá**: hiểu cụm đang lộ những gì, để biết cần bịt ở đâu. Chỉ thực hành trên cụm `k8s-lab` của bạn.

## Mục tiêu

- Phân biệt thông tin **unauthenticated** (không cần đăng nhập) và **authenticated** (cần tài khoản hợp lệ).
- Phân loại thông tin cần thu thập theo nhóm, và biết nhóm nào tự động, nhóm nào phải làm tay.
- Thu thập được từng nhóm bằng `curl`, `kubectl`, và lệnh trong pod, đọc được output.

## Lý thuyết và khái niệm

- **Attack surface (bề mặt tấn công):** tập hợp mọi điểm có thể tương tác với cụm: API server, kubelet, etcd, Service, Ingress, NodePort, và cả quyền của từng ServiceAccount.
- **Reconnaissance (do thám):** bước đầu tiên, thu thập thông tin trước khi đánh giá hay kiểm thử. Mục tiêu là biết "có gì" và "ai truy cập được gì".
- **Unauthenticated (ẩn danh):** request không có credential. API server gán cho người dùng `system:anonymous`.
- **Authenticated (đã xác thực):** request có credential hợp lệ (certificate, token, OIDC). Quyền phụ thuộc vào RBAC (Bài 8).
- **In-cluster vs external:** cùng một yêu cầu nhưng từ trong pod (dùng ServiceAccount token) hay từ máy ngoài cụm (dùng kubeconfig) có thể cho kết quả khác nhau.
- **Tự động vs thủ công:**
  - *Tự động:* script hoặc công cụ quét, cho kết quả lặp lại được, phù hợp kiểm tra định kỳ.
  - *Thủ công:* người đọc output, suy luận, và thử nghiệm. Tìm được những thứ tự động bỏ sót, ví dụ quan hệ giữa ServiceAccount và Secret.

**Nhắc lại:** RBAC và ServiceAccount từ Bài 8; Service và DNS từ Bài 4; kubelet, etcd, API server từ Bài 2.

## Phân loại thông tin cần thu thập

| Nhóm | Thông tin | Cách thu thập | Tự động / Thủ công | Auth / Unauth |
|---|---|---|---|---|
| 1. Phiên bản và sức khỏe | Phiên bản API server, healthz | `curl /version`, `/healthz` | Tự động | Unauth |
| 2. Khám phá API | Danh sách API group, OpenAPI | `curl /api`, `/apis` | Tự động | Unauth bị 403 trong lab |
| 3. Node | Tên, IP, phiên bản kubelet, runtime | `kubectl get nodes -o custom-columns` | Tự động | Auth |
| 4. Namespace và tài nguyên | Namespace, workload, Service | `kubectl get ... -A` | Tự động | Auth |
| 5. Service và cổng mở | ClusterIP, NodePort, LoadBalancer, cổng | `kubectl get svc -A` | Tự động | Auth |
| 6. Danh tính | Tôi là ai, nhóm nào, quyền gì | `kubectl auth whoami`, `auth can-i --list` | Tự động | Auth |
| 7. Secret | Tên Secret và loại (không đọc giá trị) | `kubectl get secrets -A` | Tự động | Auth |
| 8. Cấu hình ServiceAccount | Pod nào dùng SA nào, có tự mount token không | `kubectl get pods -A -o custom-columns` | Tự động | Auth |
| 9. Quan hệ quyền | SA nào đọc được Secret nào | Đọc Role/RoleBinding, `auth can-i --as` | **Thủ công** (suy luận) | Auth |
| 10. Mạng nội bộ | Tên DNS, cổng đang nghe | `nslookup`, `curl` từ trong pod | Tự động (script) | Unauth từ trong cụm |
| 11. Kubelet và etcd | Cổng 10250, 2379 có yêu cầu xác thực không | `curl` từ node hoặc pod | Thủ công | Unauth |
| 12. Identity trong pod | Token có quyền gì | `curl` API với token trong pod | Thủ công | Auth bằng SA |

**Quy tắc an toàn khi thu thập:** chỉ liệt kê **tên** Secret, không in giá trị. Giá trị Secret chỉ cần khi có lý do cụ thể, và phải được ghi lại.

## Thực hành

Các output dưới đây là kết quả thật chạy trên cụm này ngày 22/12/2026. Kubeconfig trỏ tới `https://127.0.0.1:55589`.

### Nhóm 1–2: Unauthenticated trên API server

```bash
S=https://127.0.0.1:55589
for p in /version /healthz /livez /readyz /api /apis /openapi/v2; do
  printf "%-14s %s\n" "$p" "$(curl -sk -m 5 -o /dev/null -w '%{http_code}' $S$p)"
done
```

Output:
```text
/version       200
/healthz       200
/livez         200
/readyz        200
/api           403
/apis          403
/openapi/v2    403
```

Giải thích:
- `-s`: không in tiến trình. `-k`: bỏ kiểm tra chứng chỉ (chứng chỉ tự ký của kind). `-m 5`: timeout 5 giây.
- `-o /dev/null -w '%{http_code}'`: bỏ nội dung, chỉ in mã HTTP.
- `200` cho `/version`, `/healthz`, `/livez`, `/readyz`: cấu hình mặc định của Kubernetes cho phép ẩn danh đọc các endpoint công khai này. Lộ phiên bản là một thông tin đáng chú ý, vì nó giúp tra cứu lỗ hổng đã biết.
- `403` cho `/api` và `/apis`: ẩn danh không được khám phá API. Đây là hành vi đúng.

### Nhóm 1 (tiếp): Thử đọc dữ liệu ẩn danh

```bash
curl -sk -m 5 $S/api/v1/namespaces/ctf-lab/secrets
```

Output (rút gọn):
```json
{
  "kind": "Status",
  "status": "Failure",
  "message": "secrets is forbidden: User \"system:anonymous\" cannot list r...",
  "reason": "Forbidden",
  "code": 403
}
```

Giải thích: thông báo cho biết chính xác danh tính ẩn danh là `system:anonymous`. Đây là bằng chứng RBAC đang hoạt động.

### Nhóm 6: Danh tính đang dùng (authenticated)

```bash
kubectl auth whoami
kubectl auth can-i --list | head -12
```

Output (rút gọn):
```text
ATTRIBUTE   VALUE
Username    kubernetes-admin
Groups      [kubeadm:cluster-admins system:authenticated]

Resources  Non-Resource URLs  Resource Names  Verbs
*.*        []                 []              [*]
           [*]                []              [*]
```

Giải thích:
- `Username kubernetes-admin` và nhóm `kubeadm:cluster-admins`: kubeconfig của lab là **cluster-admin**. Đây là lý do bạn có thể làm mọi thứ. Người tấn công thật thường không có quyền này.
- `*.*  [*]`: quyền trên mọi tài nguyên và mọi verb.

### Nhóm 3–5: Node, namespace và Service

```bash
kubectl get nodes -o custom-columns=NAME:.metadata.name,VER:.status.nodeInfo.kubeletVersion,IP:.status.addresses[0].address,RUNTIME:.status.nodeInfo.containerRuntimeVersion
kubectl get svc -A --no-headers -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,TYPE:.spec.type,PORTS:.spec.ports[*].port | grep -v '<none>'
```

Output (rút gọn):
```text
NAME                    VER       IP           RUNTIME
k8s-lab-control-plane   v1.37.0   172.19.0.4   containerd://2.3.4
k8s-lab-worker          v1.37.0   172.19.0.3   containerd://2.3.4
k8s-lab-worker2         v1.37.0   172.19.0.2   containerd://2.3.4

ctf-lab     diag     ClusterIP     8080
ctf-lab     portal   ClusterIP     8080
demo        web-lb   LoadBalancer  80
demo        web-nodeport NodePort  80
kube-system kube-dns ClusterIP     53,53,9153
kube-system monitoring-kube-prometheus-kube-etcd ClusterIP 2381
```

Giải thích:
- `custom-columns=NAME:.metadata.name,...`: chọn cột theo đường dẫn JSON. Dấu `.` đầu là gốc object.
- `ports[*].port`: lấy mọi cổng của Service. `grep -v '<none>'` bỏ các dòng không có thông tin.
- `monitoring-kube-prometheus-kube-etcd ... 2381`: Service của Prometheus lộ metric của etcd. Đây là bề mặt cần đánh giá: metric có thể chứa thông tin về cụm.
- `web-lb LoadBalancer`: Service có IP ngoài (MetalLB), là điểm vào từ mạng bên ngoài.

### Nhóm 7–8: Secret và ServiceAccount (chỉ tên và cấu hình)

```bash
kubectl get secrets -A --no-headers -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,TYPE:.type | head -12
kubectl get pods -A -o custom-columns=NS:.metadata.namespace,POD:.metadata.name,SA:.spec.serviceAccountName,AUTOMOUNT:.spec.automountServiceAccountToken | grep -E "ctf-lab|demo"
```

Output (rút gọn):
```text
ctf-lab          old-keys            Opaque
ctf-lab          vault-keys          Opaque
kube-system      bootstrap-token-abcdef  bootstrap.kubernetes.io/token
...
ctf-lab   diag-7d968858d7-s74k2   diag-sa   <none>
ctf-lab   portal-766bb6b64d-s42nw  default   <none>
demo      web-...                 default   <none>
```

Giải thích:
- Cột `TYPE` cho biết loại Secret. `bootstrap.kubernetes.io/token` trong `kube-system` là token dùng để thêm node; nếu còn hiệu lực, nó là mục tiêu quan trọng.
- `AUTOMOUNT <none>` nghĩa là **không khai báo**, nên mặc định là `true`. Vì vậy pod `portal` và pod `web` đều tự mount token của ServiceAccount `default`. Đây là điểm nhóm 8 cần chú ý.
- `diag-sa`: SA được gán riêng, có quyền đọc Secret trong `ctf-lab` (xem Bài 18).

### Nhóm 10–12: Thu thập từ bên trong cụm

Dùng một pod tạm để mô phỏng kẻ tấn công đã có chân trong cụm:

```bash
kubectl -n ctf-lab run recon --image=curlimages/curl:8.11.1 --restart=Never --command -- sleep 600
kubectl -n ctf-lab wait --for=condition=Ready pod/recon --timeout 180s
kubectl -n ctf-lab exec -i recon -- sh < scratch.sh   # script ở dưới
kubectl -n ctf-lab delete pod recon
```

Nội dung `scratch.sh` (đã chạy thật):
```sh
for t in portal:8080 diag:8080 kubernetes.default:443 172.19.0.3:10250 172.19.0.4:2379; do
  h=${t%:*}; p=${t#*:}
  code=$(curl -sk -m 3 -o /dev/null -w '%{http_code}' https://$h:$p/ 2>/dev/null)
  [ "$code" = "000" ] && code=$(curl -s -m 3 -o /dev/null -w '%{http_code}' http://$h:$p/ 2>/dev/null)
  echo "$t -> http_code=$code"
done
echo "SA token present: $(test -f /var/run/secrets/kubernetes.io/serviceaccount/token && echo yes)"
T=$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)
curl -sk -m 5 -o /dev/null -w 'default SA list pods in ctf-lab -> %{http_code}\n' \
  -H "Authorization: Bearer $T" https://kubernetes.default.svc/api/v1/namespaces/ctf-lab/pods
```

Output:
```text
portal:8080 -> http_code=200
diag:8080 -> http_code=404
kubernetes.default:443 -> http_code=403
172.19.0.3:10250 -> http_code=404
172.19.0.4:2379 -> http_code=000
SA token present: yes
default SA list pods in ctf-lab -> 403
```

Giải thích:
- `portal:8080 -> 200`: dịch vụ nội bộ mở, không xác thực. Đây là Thử thách A (Bài 18).
- `diag:8080 -> 404`: cổng đang mở, nhưng đường dẫn `/` không tồn tại. Cổng mở vẫn là thông tin cần ghi nhận.
- `kubernetes.default:443 -> 403`: API server có thể gọi được từ pod (nhờ DNS), nhưng cần token.
- `10250 -> 404` trên `http`: kubelet phản hồi, nhưng bản HTTPS trả 401 khi thử `/pods` (xem Bài 14). Điểm mấu chốt là kubelet không mở cho ẩn danh.
- `2379 -> 000`: etcd không truy cập được từ worker. Đây là kết quả đúng, etcd chỉ nên mở cho control plane.
- `default SA ... -> 403`: SA `default` tự mount token nhưng không có quyền. Mount token không nguy hiểm nếu không có quyền, nhưng vẫn là bề mặt không cần thiết (xem LAB-04 ở Bài 16).

### Nhóm 9: Quan hệ quyền (thủ công)

```bash
kubectl -n ctf-lab get role,rolebinding
kubectl -n ctf-lab describe role diag-reader
kubectl auth can-i get secrets --as=system:serviceaccount:ctf-lab:diag-sa -n ctf-lab
kubectl auth can-i get secrets --as=system:serviceaccount:ctf-lab:diag-sa -n demo
```

Output thật:
```text
Name:         diag-reader
PolicyRule:
  Resources  Non-Resource URLs  Resource Names  Verbs
  ---------  -----------------  --------------  -----
  secrets    []                 []              [get list]

yes     <- can-i get secrets trong ctf-lab
no      <- can-i get secrets trong demo
```

Giải thích: `diag-sa` đọc được Secret trong `ctf-lab` nhưng **không** trong `demo`. Đây là quyền tối thiểu đúng nghĩa, và chính quyền này tạo ra đường leo quyền ở Bài 18. Phát hiện kiểu này cần đọc quan hệ Role/RoleBinding, công cụ tự động không luôn tìm ra.

## Công cụ thu thập thông tin

Phần này phân loại công cụ theo cách dùng, rồi hướng dẫn từng nhóm. Mỗi công cụ được ghi rõ là **đã chạy trong lab** hay **chỉ hướng dẫn**.

### Tổng quan: tự động hay thủ công

| Tiêu chí | Tự động | Thủ công |
|---|---|---|
| Khi nào dùng | Lặp lại định kỳ, quét diện rộng, so sánh giữa các lần | Điều tra sâu, suy luận quan hệ quyền, xác minh một phát hiện |
| Ưu điểm | Nhanh, lặp lại được, ít sót | Tìm được điều máy bỏ qua, như quan hệ SA và Secret |
| Nhược điểm | Chỉ thấy điều đã được lập trình sẵn | Chậm, khó lặp lại nếu không ghi lại |
| Ví dụ trong bài | `recon-collect.ps1`, kube-bench, kube-hunter | `kubectl auth can-i`, `curl` từng endpoint, đọc Role |

Quy trình khuyến nghị: **tự động để có bức tranh tổng thể**, **thủ công để kiểm chứng và đào sâu**.

### Bảng công cụ theo nhóm

| Nhóm | Công cụ | Mục đích | Trạng thái trong lab |
|---|---|---|---|
| API client | `kubectl` | Truy vấn đối tượng, xác thực, kiểm tra quyền | Đã chạy |
| API client | `curl` | Gọi endpoint HTTP/HTTPS, kiểm tra ẩn danh | Đã chạy |
| Script tự viết | `scripts\recon-collect.ps1` | Thu thập 9 nhóm và ghi file | Đã chạy |
| Xử lý JSON | `jq` (hoặc `ConvertFrom-Json` của PowerShell) | Lọc output JSON | PowerShell đã dùng; `jq` chưa cài |
| Plugin kubectl | `kubectl-who-can`, `rakkess` | Liệt kê ai có quyền gì, ma trận quyền | Chỉ hướng dẫn |
| Mạng | `nmap` | Dò cổng mở trên IP cụ thể | Chỉ hướng dẫn |
| Cụm | `kube-hunter` | Dò điểm yếu từ góc nhìn tấn công, chế độ remote | Chỉ hướng dẫn |
| Kubelet | `kubeletctl` | Kiểm tra kubelet, liệt kê pod | Chỉ hướng dẫn |
| Cấu hình | `kubescape`, `trivy k8s` | Quét cấu hình theo framework | Chỉ hướng dẫn (xem Bài 16) |
| Giao diện | `k9s`, Lens | Duyệt cụm bằng giao diện | Thủ công, chỉ hướng dẫn |

### 1. Công cụ tự động: `recon-collect.ps1`

Script này chỉ **đọc** từ API server. Không quét mạng, không đọc giá trị Secret.

```powershell
.\scripts\recon-collect.ps1
```

Output thật:
```text
[recon] 1-unauth-endpoints           -> 20261222-110609-1-unauth-endpoints.txt
[recon] 2-identity                   -> 20261222-110609-2-identity.txt
[recon] 3-nodes                      -> 20261222-110609-3-nodes.txt
[recon] 4-namespaces-workloads       -> 20261222-110609-4-namespaces-workloads.txt
[recon] 5-services                   -> 20261222-110609-5-services.txt
[recon] 6-secret-names               -> 20261222-110609-6-secret-names.txt
[recon] 7-serviceaccounts            -> 20261222-110609-7-serviceaccounts.txt
[recon] 8-cluster-admin-bindings     -> 20261222-110609-8-cluster-admin-bindings.txt
[recon] 9-roles-reading-secrets      -> 20261222-110609-9-roles-reading-secrets.txt
[recon] Done. Output folder: D:\K8S-Lab\recon-reports
```

Đọc file `8-cluster-admin-bindings`:
```text
cluster-admin                            Group//system:masters
kubeadm:cluster-admins                   Group//kubeadm:cluster-admins
```
Giải thích: hai binding gán `cluster-admin` cho nhóm `system:masters` và `kubeadm:cluster-admins`. Mọi thành viên của nhóm đó có toàn quyền. Trong cụm thật, số binding này nên ít nhất có thể.

Đọc file `9-roles-reading-secrets`:
```text
ctf-lab      diag-reader  verbs=get,list
(cluster)    admin        verbs=get,list,watch
```
Giải thích: đây là danh sách Role và ClusterRole có quyền đọc Secret. `diag-reader` là quyền có chủ đích của Bài 18. `admin` là ClusterRole mặc định, cấp cho người quản trị namespace.

Đọc file `1-unauth-endpoints`: xem phần "Nhóm 1–2" ở trên.

**Lưu ý:** thư mục `recon-reports\` chứa sơ đồ cụm. Không chia sẻ ra ngoài, và xóa khi không còn cần.

### 2. Công cụ thủ công: `kubectl` và `curl`

Các lệnh đã dùng ở phần thực hành đều thuộc nhóm này. Hai mẫu hữu ích thêm:

```bash
# Kiểm tra một ServiceAccount có quyền gì (không cần đăng nhập bằng SA đó)
kubectl auth can-i --list --as=system:serviceaccount:ctf-lab:diag-sa -n ctf-lab
```

Giải thích: `--as` giả lập danh tính. Đây là cách điều tra quyền của một SA mà không cần lấy token của nó.

```bash
# Xem Role và RoleBinding trong một namespace để tìm quan hệ quyền
kubectl -n ctf-lab get rolebinding,role -o wide
kubectl -n ctf-lab describe rolebinding diag-reader
```

Output thật (đã chạy):
```text
Name:         diag-reader
Labels:       <none>
Annotations:  <none>
Role:
  Kind:  Role
  Name:  diag-reader
Subjects:
  Kind            Name     Namespace
  ----            ----     ---------
  ServiceAccount  diag-sa  ctf-lab
```

Giải thích: `describe rolebinding` cho thấy ai được gán Role nào. Kết hợp với `describe role` (xem Bài 15, nhóm 9), bạn biết SA nào đọc được Secret.

### 3. Xử lý JSON: `jq` và `ConvertFrom-Json`

`jq` là công cụ lọc JSON. Chưa cài trong lab, cài bằng `winget install jqlang.jq` rồi mở terminal mới.

```bash
# Liệt kê pod không khai báo automountServiceAccountToken=false
kubectl get pods -A -o json | jq -r '.items[] | select(.spec.automountServiceAccountToken != false) | "\(.metadata.namespace)/\(.metadata.name)"'
```

Giải thích:
- `.items[]`: duyệt từng pod.
- `select(... != false)`: chỉ giữ pod không tắt automount (mặc định là bật).
- `"\(...)"`: định dạng chuỗi `namespace/tên`.

Tương đương trong PowerShell, đã dùng trong `recon-collect.ps1`:
```powershell
kubectl get pods -A -o json | ConvertFrom-Json | ForEach-Object { $_.items } |
    Where-Object { $_.spec.automountServiceAccountToken -ne $false } |
    ForEach-Object { "$($_.metadata.namespace)/$($_.metadata.name)" }
```

### 4. Plugin kubectl: `kubectl-who-can`

Cài bằng Krew (trình quản lý plugin của kubectl), hoặc tải binary từ trang release chính thức:

```bash
kubectl who-can get secrets -n ctf-lab
```

Kỳ vọng output: danh sách subject (User, Group, ServiceAccount) có quyền `get secrets` trong `ctf-lab`. Đây là cách trả lời câu hỏi "ai đọc được Secret" trực tiếp, nhanh hơn duyệt từng Role.

*Chưa chạy trong lab này. Ghi lại output khi cài.*

### 5. Dò mạng: `nmap`

`nmap` xác định cổng nào đang mở trên một IP. Dùng để kiểm tra bề mặt mạng của node.

```bash
nmap -Pn -n -p 6443,10250,2379,30080 172.19.0.2 172.19.0.3 172.19.0.4
```

Giải thích:
- `-Pn`: bỏ qua bước ping, coi host đang sống.
- `-n`: không phân giải DNS, nhanh hơn.
- `-p`: danh sách cổng cần kiểm tra.

**Quy tắc:** chỉ quét các IP của lab, đúng danh sách node. Không quét dải mạng rộng hơn. Lần thử quét trong phiên này đã bị chặn bởi bộ phân loại an toàn, nên bài này **chưa có output** cho nmap. Khi chạy, dán output vào đây.

### 6. Điểm yếu từ góc nhìn tấn công: `kube-hunter`

kube-hunter có chế độ `--remote` để nhắm vào một IP cụ thể. Chạy qua Docker, cùng mạng `kind`:

```bash
docker run --rm --network kind aquasec/kube-hunter --remote 172.19.0.4 --report plain
```

Giải thích:
- `--network kind`: gắn container vào mạng Docker của cụm để tới được node.
- `--remote <IP>`: chỉ quét IP đã chọn.
- `--report plain`: báo cáo dạng văn bản.

*Chưa chạy trong lab này. Khi chạy, đọc output theo mức độ và đối chiếu từng phát hiện với Bài 15 (nhóm 11).*

### 7. Kubelet: `kubeletctl`

`kubeletctl` là công cụ tương tác với kubelet API (cổng 10250). Trước khi dùng, xem trợ giúp để biết cú pháp của phiên bản bạn cài:

```bash
kubeletctl --help
kubeletctl pods --server 172.19.0.3
```

Giải thích: `pods` liệt kê pod qua kubelet. Nếu kubelet yêu cầu xác thực, lệnh sẽ báo `401`, khớp với kết quả thủ công ở phần trên.

*Chưa chạy trong lab này.*

### Quy trình gợi ý khi thu thập

1. Chạy `recon-collect.ps1` để có bức tranh tổng thể (tự động, lặp lại được).
2. Đọc các file báo cáo, đánh dấu những điểm bất thường: nhóm unauth không mong đợi, binding `cluster-admin` ngoài dự kiến, Secret không dùng.
3. Với mỗi điểm đánh dấu, điều tra thủ công bằng `kubectl auth can-i --as`, `describe rolebinding`, `curl`.
4. Ghi lại lệnh và output. Sau đó chuyển sang Bài 16 (kiểm tra tuân thủ) hoặc Bài 17 (đánh giá lỗ hổng).

## Luyện tập

0. Chạy `.\scripts\recon-collect.ps1`, mở file `8-cluster-admin-bindings` và `9-roles-reading-secrets`, và giải thích từng dòng.
1. Lập bảng 12 nhóm ở trên cho cụm của bạn. Với mỗi nhóm, ghi là bạn đã thu thập được chưa và kết quả thế nào.
2. Tìm một Service có cổng mở không xác thực từ trong cụm. Ghi lại tên, cổng và lý do có thể chấp nhận hoặc cần bịt.
3. Tìm SA nào trong `demo` có quyền `list secrets`. Gợi ý: duyệt RoleBinding và dùng `auth can-i --as`.
4. Xác định xem có Secret nào có tên gợi ý thông tin nhạy cảm nhưng không dùng nữa (ví dụ `old-*`, `backup-*`) và ghi lại để xem xét.

## Xác minh

```powershell
. .\scripts\env.ps1
kubectl auth whoami
kubectl get --raw='/version'
kubectl -n ctf-lab get pods
```

Kết quả mong đợi: `Username kubernetes-admin` và `/version` trả JSON phiên bản. Nếu ctf-lab trống, chạy `.\scripts\ctf-up.ps1` (Bài 18).

## Đáp án gợi ý

- Nhóm unauth nguy hiểm nhất trong cụm này là lộ phiên bản qua `/version`, cổng `portal:8080` mở và `kube-system` có `bootstrap-token-*`.
- Hướng khắc phục: tắt automount cho SA không cần token, giới hạn quyền đọc Secret, và xóa Secret không dùng.
- Các output trong bài dựa trên một lần chạy. Lần chạy khác có thể khác về IP và tên pod, nhưng cấu trúc và kết luận giữ nguyên.
