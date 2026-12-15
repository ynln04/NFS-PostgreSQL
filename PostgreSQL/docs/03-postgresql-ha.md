# PostgreSQL HA — triển khai theo giai đoạn

## 1. VM và network

Ba Ubuntu 24.04.3, mỗi VM 2 vCPU/4 GB RAM, OS30 GB + data20 GB, NAT ens33 + VMnet2 ens37.
Các file `PostgreSQL/pg0N/netplan.yaml.example` là mẫu theo IP đã dùng. Backup netplan trước khi thay;
dùng console và `netplan try`. Disable cloud-init network bằng file trong `PostgreSQL/config`.
Kiểm tra hostname không trùng, MAC riêng, gateway chỉ qua ens33; ping cả hai mạng.

## 2. Disk

Lab format **toàn disk /dev/sdb** ext4, không tạo sdb1. Chỉ disk mới được phép format:

```bash
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,MOUNTPOINTS
wipefs -n /dev/sdb
```

Sau khi đối chiếu VMDK và xác nhận disk trống mới dùng `mkfs.ext4 /dev/sdb`.
Mount bằng UUID vào `/var/lib/postgresql`; không mount che dữ liệu PostgreSQL đã có.
Lưu fstab theo mẫu, kiểm tra `findmnt --mountpoint /var/lib/postgresql` và reboot từng node.
Không chạy format trong quá trình bảo trì hoặc restore.

## 3. Cài package và tránh cluster mặc định

Trước cài PostgreSQL: cài postgresql-common, đặt `create_main_cluster = false` trong
`/etc/postgresql-common/createcluster.conf`. Mask postgresql.service và postgresql@.service;
mask patroni.service trước khi cài rồi chỉ unmask Patroni khi cấu hình hoàn tất.

```bash
apt-get update
apt-get install -y postgresql-common
# Sửa create_main_cluster=false trước lệnh tiếp theo.
systemctl mask patroni.service postgresql.service postgresql@.service
apt-get install -y postgresql-16 postgresql-client-16 patroni python3-etcd etcd-server etcd-client curl
pg_lsclusters
```

`pg_lsclusters` không có 16/main. Package/runtime cần đối chiếu phiên bản inventory; không cài RPM/yum trên Ubuntu.

## 4. etcd

Copy file etcd riêng từng node đến `/etc/etcd/etcd.yml`, tạo data dir owner etcd,
đặt override tại `/etc/systemd/system/etcd.service.d/override.conf`, daemon-reload và enable --now etcd.
`initial-cluster-state: new` chỉ dành bootstrap cụm mới; không xóa data-dir khi sửa gateway.
`enable-grpc-gateway: true` cần cho Patroni etcd 3 HTTP gateway trong lab etcd 3.4 này.

```bash
ETCDCTL_API=3 etcdctl --endpoints=http://10.10.150.155:2379,http://10.10.150.156:2379,http://10.10.150.157:2379 endpoint health
```

## 5. Patroni

Template riêng từng node dùng chung scope/namespace và ba secret tương ứng giống nhau giữa nodes.
Thay placeholder ngoài Git. Lưu `/etc/patroni/config.yml` root:postgres, mode 0640;
`/var/lib/postgresql` postgres:postgres0755 và `/var/lib/postgresql/16/patroni` postgres:postgres, mode 0700.
Đặt hai Patroni drop-in theo source; daemon-reload; unmask/enable Patroni.
Khởi động pg01 trước, đợi Leader/running; sau đó khởi động pg02, pg03 để clone bằng basebackup.
Không initdb riêng trên replicas. Check list, `pg_is_in_recovery()` f ở primary, t ở standby.
HBA localhost replication phải có trên cả ba để Patroni đọc timeline.

## 6. Bật synchronous sau khi hai replicas streaming

```bash
patronictl -c /etc/patroni/config.yml edit-config postgres-ha \
  --set synchronous_mode=true --set synchronous_mode_strict=true --set synchronous_node_count=1
patronictl -c /etc/patroni/config.yml show-config postgres-ha
patronictl -c /etc/patroni/config.yml list
```

Nhập y, kiểm tra một Sync Standby và sync_state=sync. `bootstrap.dcs` không thay đổi cấu hình cụm đã tồn tại.
File `dynamic-final.yml.example` mô tả cấu hình HA theo phạm vi mới: archive_mode off, archive_command rỗng; backup triển khai riêng sau.

## 7. Firewall

Giới hạn peer etcd 2379/2380 và replication5432 trên mạng 10.10.150.0/24 theo ba IP DB;
REST8008 giữa ba DB và proxy; SQL5432 từ .158; PgBouncer6432 từ client được phép.
Không bật firewall từ xa mà chưa giữ đường SSH/console. etcd sử dụng HTTP trên mạng nội bộ lab.

## 8. Failover

Switchover phải chọn Sync Standby, không dựa vào hostname. Kiểm tra etcd healthy và standby streaming trước đổi Leader.
Hard-failure đã thử: Power Off đúng VM primary trong VMware (không Shut Down Guest), giữ hai peers chạy;
kiểm tra primary mới, đường .158:6432, bản ghi trước/sau; bật node cũ để Patroni tự gia nhập.
Không dùng force promote, xóa PGDATA hoặc tắt synchronous strict để vượt lỗi.
