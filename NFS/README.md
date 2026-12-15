# NFS HA

[Kiến trúc, inventory và topology](kien-truc.md)

- [Tổng quan](docs/02-nfs-ha.md) và [runbook triển khai](docs/02a-nfs-runbook-thuc-te.md).
- [Cấu hình DRBD mẫu](config/nfsdata.res.example), [fstab client](config/client.fstab.example), [hướng dẫn fencing](fencing/README.txt), [kiểm tra client](scripts/client_probe.py).
- Dùng phần **B. NFS HA** trong [checklist chung](../17-step-by-step-checklist.md); [Checklist Excel](Checklist-NFS.xlsx) nằm trong thư mục này. [Ma trận nghiệm thu](../test-matrix.csv) dùng chung.
- NFS phục vụ file qua VIP cho client, không làm nơi lưu backup PostgreSQL trong phạm vi hiện tại.

## Topology

[SVG](topo-nfs-ha.svg) · [PNG](topo-nfs-ha.png) · [Sửa bằng Draw.io](topo-nfs-ha.drawio)
