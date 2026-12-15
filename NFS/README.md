# NFS HA

Hồ sơ riêng của cụm NFS HA với DRBD, Pacemaker/Corosync, fencing và NFS client.

## Tài liệu

- [Kiến trúc, inventory và topology](docs/kien-truc.md)
- [Hướng dẫn triển khai](docs/02-nfs-ha.md)
- [Runbook thực tế](docs/02a-nfs-runbook-thuc-te.md)
- [Checklist Excel](docs/Checklist-NFS.xlsx)
- [Bộ tài liệu Word](tai-lieu-word/)

## Cấu hình và script

- `config/`: cấu hình DRBD và fstab client.
- `fencing/`: agent và hướng dẫn fencing.
- `scripts/`: kiểm tra client NFS.

## Topology

Xem sơ đồ trong [tài liệu kiến trúc](docs/kien-truc.md).

NFS phục vụ file qua VIP cho client. PGDATA, backup và WAL PostgreSQL không được lưu trên NFS trong phạm vi hiện tại.
