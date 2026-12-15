# Triển khai PostgreSQL HA từ máy ảo mới

> Đường dẫn file mẫu trong lệnh tính từ thư mục gốc NFS-PostgreSQL-HA sau khi giải nén.

## 1. Điều kiện bắt đầu và thứ tự thực hiện

Phần này dành cho tái dựng trên máy ảo mới. Với cụm đã hoàn thành, dùng tài liệu vận hành;
không chạy lại lệnh format, tạo cluster hay khởi tạo metadata. Ba máy phải có hostname, MAC và IP riêng.
Chuẩn bị console VMware trước khi đổi mạng. Thứ tự phụ thuộc là network → local disk → package → etcd
→ Patroni primary → hai standby → synchronous replication → proxy.

| Máy | vCPU/RAM | Disk OS/data | NIC |
|---|---|---|---|
| pg01, pg02, pg03 | 2 vCPU / 4 GB mỗi máy | 30 GB / 20 GB | NAT ens33; VMnet2 ens37 |
| pgbouncer | RAM quan sát khoảng 4 GB | 20 GB OS, chưa có data disk riêng | NAT ens33 |

Mức tài nguyên trên là cấu hình lab nhỏ đã dùng, không phải sizing cho workload sản xuất.

## 2. Tạo máy ảo và cài Ubuntu

Trong VMware Workstation, tạo VM Ubuntu 64-bit, gắn ISO Ubuntu Server 24.04, tạo disk OS trước.
Với DB node, thêm disk SCSI 20 GB riêng và Network Adapter 2 kiểu Custom VMnet2.
Đánh dấu Connected và Connect at power on. NIC đầu là NAT, tương ứng VMnet8.
Cài Ubuntu lên disk OS, giữ disk data trống. Không bật dịch vụ PostgreSQL trong trình cài OS.

Sau cài đặt, xác nhận hostname và thiết bị:

```bash
hostnamectl
cat /etc/os-release
ip -br link
ip -4 -br address
ip route
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,MOUNTPOINTS
```

Đặt hostname tương ứng bằng `hostnamectl set-hostname pg01`, pg02, pg03 hoặc pgbouncer.
Nếu clone VM, chọn tạo MAC mới và xác minh identity hệ điều hành không trùng; không clone PGDATA đang chạy.

## 3. Cấu hình IP cố định

Copy file `PostgreSQL/pg01/netplan.yaml.example` vào `/etc/netplan/50-cloud-init.yaml` trên pg01;
hai node còn lại dùng file đúng hostname. Không copy nhầm IP 155 sang pg02/pg03.
Sao lưu file cũ trước khi thay; xác nhận chỉ có một cấu hình cho mỗi NIC.

```bash
cp -a /etc/netplan /root/netplan-before-ha
install -m 0600 PostgreSQL/pg01/netplan.yaml.example \
  /etc/netplan/50-cloud-init.yaml
install -m 0644 PostgreSQL/config/99-disable-network-config.cfg \
  /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg
netplan generate
netplan try
```

Hai lệnh install được chạy từ thư mục source đã copy lên node. Trên pg02/pg03 đổi đường dẫn nguồn.
`netplan try` cần xác nhận tại console nếu kết nối đúng. Internal NIC không có default gateway.

```bash
ip -4 -br address
ip route
ping -c 3 192.168.150.2
ping -c 3 10.10.150.156
ping -c 3 10.10.150.157
getent hosts apt.postgresql.org
timedatectl
```

Các IP ping peer phải thay cho phù hợp máy thực hiện. Đồng bộ giờ trên mọi VM; timezone hiển thị khác
không tự chứng minh clock skew, nhưng cần quy về cùng timezone khi so sánh log.
Proxy dùng `.158/24`, gateway `.2`; nếu dùng DHCP cần reservation để địa chỉ không đổi sau reboot.

## 4. Chuẩn bị disk dữ liệu trên ba DB node

Chỉ tiếp tục sau khi output lsblk xác nhận disk 20 GB trống là `/dev/sdb`, OS là `/dev/sda`.
Nếu device khác, dừng và đối chiếu VMDK; không sửa lệnh bằng phỏng đoán.

```bash
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,MOUNTPOINTS
wipefs -n /dev/sdb
findmnt -rn -S /dev/sdb
```

Trên VM mới đã xác minh disk trống, tạo ext4 trực tiếp trên toàn disk:

```bash
mkfs.ext4 /dev/sdb
mkdir -p /var/lib/postgresql
blkid /dev/sdb
```

Lấy UUID của chính node đó, thêm đúng một dòng vào `/etc/fstab` theo mẫu:

```text
UUID=UUID_CUA_SDB_NODE_NAY /var/lib/postgresql ext4 defaults 0 2
```

```bash
mount /var/lib/postgresql
findmnt --mountpoint /var/lib/postgresql
df -hT /var/lib/postgresql
```

Kết quả phải `/dev/sdb`, ext4, khoảng 20 GB. Không dùng UUID của node khác. Bản lab không có phân vùng sdb1.
Nên xác minh mount còn đúng sau reboot trước khi cài database. Không dùng nofail cho data disk:
Patroni có mount guard để tránh vô tình tạo dữ liệu trên root khi disk data vắng mặt.

## 5. Cài package và chặn cluster mặc định

Trên cả ba DB node, trước khi cài PostgreSQL server:

```bash
apt-get update
apt-get install -y postgresql-common
cp -a /etc/postgresql-common/createcluster.conf \
  /root/createcluster.conf.before-ha
```

Sửa `create_main_cluster = false` trong file cấu hình; bỏ dòng active trùng nếu có.
Không tiếp tục nếu vẫn còn một dòng active đặt true.

```bash
systemctl mask patroni.service
systemctl mask postgresql.service
systemctl mask postgresql@.service
apt-get install -y postgresql-16 postgresql-client-16 \
  patroni python3-etcd etcd-server etcd-client curl
pg_lsclusters
```

Kiểm tra symlink mask đã được tạo trước khi cài package.
`pg_lsclusters` không có 16/main. Nếu có cluster mặc định chứa dữ liệu, không xóa tự động để tiếp tục.
Trong hệ thống này chỉ Patroni điều khiển PostgreSQL, không unmask postgresql.service.

## 6. Cấu hình etcd ba thành viên

Trên mỗi node, dùng etcd.yml.example riêng hostname và IP. Chuẩn bị thư mục:

```bash
install -d -o etcd -g etcd -m 0700 /var/lib/etcd/patroni-ha
install -d -m 0755 /etc/etcd /etc/systemd/system/etcd.service.d
```

Copy cấu hình node đó tới `/etc/etcd/etcd.yml`, owner root:etcd 0640;
copy `PostgreSQL/systemd/etcd-override.conf` tới `etcd.service.d/override.conf`.

```bash
systemctl daemon-reload
systemctl enable etcd
systemctl restart --no-block etcd
systemctl status etcd --no-pager -l
```

Đây là restart trong bootstrap mới; cụm etcd đang phục vụ phải restart từng thành viên và kiểm tra quorum.
`initial-cluster-state: new` là cấu hình tạo cụm đầu tiên, không phải lệnh reset data-dir.
Với etcd 3.4.30 trong lab, `enable-grpc-gateway: true` phải có để Patroni dùng API etcd 3 qua HTTP.

```bash
export ETCDCTL_API=3
ETCD_ENDPOINTS=http://10.10.150.155:2379,http://10.10.150.156:2379,http://10.10.150.157:2379
etcdctl --endpoints="$ETCD_ENDPOINTS" endpoint health
etcdctl --endpoints="$ETCD_ENDPOINTS" --write-out=table endpoint status
etcdctl --endpoints="$ETCD_ENDPOINTS" --write-out=table member list
```

Điều kiện đạt: ba healthy, ba thành viên started, một etcd Leader. etcd Leader không phải PostgreSQL Leader.
Patroni kết nối etcd qua API v3 với enable-grpc-gateway được bật.

## 7. Chuẩn bị Patroni và secret

Tạo ba secret riêng: REST API, postgres superuser, replicator. Mỗi loại có cùng giá trị trên ba node;
ba loại không nhất thiết giống nhau. Tạo bằng trình quản lý secret hoặc openssl rand; không lưu vào Git.
File source có CHANGE_ME chỉ là template, PostgreSQL không tự thay placeholder.

```bash
install -d -o root -g postgres -m 0750 /etc/patroni
chown postgres:postgres /var/lib/postgresql
chmod 0755 /var/lib/postgresql
install -d -o postgres -g postgres -m 0700 \
  /var/lib/postgresql/16/patroni
install -d -m 0755 /etc/systemd/system/patroni.service.d
```

Copy template đúng node tới `/etc/patroni/config.yml`, điền secret ngoài Git và đặt root:postgres, mode 0640.
Copy patroni-override.conf thành override.conf, patroni-storage.conf thành storage.conf.
Kiểm tra scope postgres-ha, namespace/service/, name riêng từng node, data_dir và bin_dir chính xác.

HBA phải có replication replicator cho ba IP nội bộ và cho localhost 127.0.0.1/::1;
Các rule localhost hỗ trợ Patroni truy cập thông tin timeline.
Rule lab_app chỉ mở từ `.158`; superuser peer local dùng để vận hành tại node.

## 8. Bootstrap primary rồi join replicas

Chạy daemon-reload trên ba node. Chỉ pg01 khởi động trước:

```bash
systemctl daemon-reload
systemctl unmask patroni.service
systemctl enable --now patroni.service
patronictl -c /etc/patroni/config.yml list
runuser -u postgres -- psql -d postgres -c 'SELECT pg_is_in_recovery();'
```

Đợi pg01 Leader/running, recovery = f. Sau đó trên pg02, rồi pg03 chạy daemon-reload, unmask và enable --now Patroni.
Các standby tự lấy basebackup từ cluster; không initdb độc lập. Kiểm tra cả hai streaming, lag 0, recovery = t.
Nếu log báo bootstrap cluster khác hoặc system identifier khác, dừng node lỗi, không xóa dữ liệu tùy tiện.

## 9. Bật synchronous replication

Chỉ sau khi hai replicas streaming ổn định:

```bash
patronictl -c /etc/patroni/config.yml edit-config postgres-ha \
  --set synchronous_mode=true \
  --set synchronous_mode_strict=true \
  --set synchronous_node_count=1
```

Nhập y, rồi xác nhận bằng show-config. Trên primary:

```bash
runuser -u postgres -- psql -d postgres -c "
SHOW synchronous_commit;
SHOW synchronous_standby_names;
SELECT application_name, client_addr, state, sync_state
FROM pg_stat_replication ORDER BY application_name;"
```

Kết quả một sync và một async là phù hợp với synchronous_node_count = 1. Strict mode giữ yêu cầu đồng bộ,
nên khi không có standby phù hợp, giao dịch ghi có thể chờ. Không tắt strict chỉ để làm bài kiểm thử có vẻ thành công.

## 10. Kiểm tra trước khi tích hợp proxy

Kiểm tra ba etcd healthy, primary running, standby streaming, lag 0, một Sync Standby, mount data đúng trên cả ba.
Đọc REST/primary từ máy proxy qua IP 192.168.150.x:8008; chỉ primary trả 200.
Đối chiếu firewall có đường từ proxy tới 5432 và 8008, giữa DB peers tới 2379/2380 và 5432 nội bộ.
Sau đó triển khai PgBouncer/HAProxy theo phần tiếp theo. Không cấu hình WAL archiving sang NFS; backup triển khai riêng sau.
