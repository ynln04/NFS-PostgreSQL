# Kiến trúc NFS HA

## 1. Phạm vi

Cụm hai node AlmaLinux cung cấp NFSv4.1 cho Ubuntu client qua một IP ảo. Tại một thời điểm chỉ một node giữ VIP, mount XFS và phục vụ NFS. Hồ sơ này mô tả lab VMware Workstation; không phải cấu hình mạng hoặc fencing đã chốt cho máy trường. NFS không nhận PGDATA, backup hoặc WAL của PostgreSQL.

## 2. Topology

![Topology NFS HA: client, VIP, hai node DRBD và Windows fencing](topo-nfs-ha.png)

[Sơ đồ SVG](topo-nfs-ha.svg) · [Bản chỉnh sửa Draw.io](topo-nfs-ha.drawio)

## 3. Inventory và mạng

| Thành phần | IP dịch vụ / VMnet8 | IP đồng bộ / VMnet2 | Vai trò |
|---|---|---|---|
| Ubuntu client | `192.168.150.143` | — | Mount `/mnt/nfs-ha` |
| VIP NFS | `192.168.150.200` | — | Điểm truy cập NFS chung |
| `nfsmaster` | `192.168.150.152` | `10.10.150.152` | Node NFS/DRBD |
| `nfsslave` | `192.168.150.154` | `10.10.150.154` | Node NFS/DRBD |
| Windows host | `192.168.150.1` | — | VMware Workstation; đầu mối SSH fencing của lab |

VMnet8 (NAT): `192.168.150.0/24`, gateway `192.168.150.2`. Trên node NFS, `ens160` nối mạng dịch vụ; `ens224` nối VMnet2 (host-only) `10.10.150.0/24`, không có default gateway. Các luồng chính: client → VIP qua TCP 2049, DRBD giữa hai IP nội bộ qua TCP 7789, và node NFS → Windows host qua SSH TCP 22 để fencing. Xem runbook cho các luật cluster còn lại.

## 4. Luồng dữ liệu và lưu trữ

1. Client mount `192.168.150.200:/` qua NFSv4.1 tại `/mnt/nfs-ha`, theo tùy chọn `hard` trong file mẫu.
2. Node đang giữ VIP xuất `/srv/nfs-ha/data` với `fsid=0`, nên client dùng đường dẫn `:/`. Export lab dùng `rw,sync,root_squash,no_subtree_check` cho mạng client đã định.
3. Mỗi node có đĩa dữ liệu 20 GB; DRBD `nfsdata` dùng Protocol C sao chép theo khối. Hai đĩa là hai bản sao, không cộng thành 40 GB cho share.
4. XFS nằm trên `/dev/drbd0`, mount tại `/srv/nfs-ha` trên node phục vụ. Node dự phòng không mount XFS và không giữ VIP.

## 5. Điều phối và failover

Pacemaker/Corosync chạy trên cả hai node. Pacemaker quản lý DRBD single-primary, đặt nhóm NFS cùng node với DRBD Promoted, và khởi động theo thứ tự:

```text
DRBD Promoted → fs_nfs → nfs_server → nfs_export → vip_nfs
```

Khi lỗi đòi hỏi fencing, cluster phải cô lập node cũ trước khi kích hoạt node còn lại. Lab dùng STONITH qua SSH tới Windows rồi gọi `vmrun`. Nếu chưa xác nhận fencing thành công, không cưỡng ép node kia mount hoặc nhận VIP. Không suy ra vai trò từ tên `nfsmaster` hoặc `nfsslave`; cũng không mặc định rằng VIP sẽ tự chuyển về node cũ khi node đó quay lại.

## 6. Trạng thái và nghiệm thu

Hồ sơ lab trước đó ghi `nfsslave` phục vụ, `nfsmaster` dự phòng. Lượt chuyển đổi ngày 14/12/2026 chưa xác nhận lại vai trò hiện tại hoặc chạy lại fencing/failover NFS. Trước khi bàn giao, đối chiếu `pcs status --full`, `drbdadm status nfsdata` và vị trí VIP; trong lab, đo thời gian đọc/ghi phục hồi từ client đã mount sẵn và kiểm tra dữ liệu đọc lại. VIP chuyển thành công chưa đủ để kết luận client đã đọc/ghi lại được.

## 7. Tài liệu liên quan

- [Runbook NFS từng bước](docs/02a-nfs-runbook-thuc-te.md) · [Cấu hình DRBD mẫu](config/nfsdata.res.example) · [fstab client](config/client.fstab.example) · [Fencing](fencing/README.txt)
- [Checklist Excel](Checklist-NFS.xlsx) · [Ma trận nghiệm thu](../test-matrix.csv) · [Biên bản 14/12](../20261214-ket-qua-chuyen-doi.md)
