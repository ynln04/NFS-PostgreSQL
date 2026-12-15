Bộ tài liệu và cấu hình triển khai mô hình High Availability gồm hai hệ thống độc lập: NFS HA và PostgreSQL HA.

## Cấu trúc repository

### NFS

Thư mục [`NFS/`](NFS/) chứa toàn bộ thành phần của cụm NFS HA:

- NFS, DRBD, Pacemaker/Corosync và fencing.
- Cấu hình mẫu, script kiểm tra client và topology.
- Tài liệu Word triển khai, vận hành và nghiệm thu riêng cho NFS.
- [`Checklist-NFS.xlsx`](NFS/Checklist-NFS.xlsx) dùng để theo dõi triển khai NFS.

### PostgreSQL

Thư mục [`PostgreSQL/`](PostgreSQL/) chứa toàn bộ thành phần của cụm PostgreSQL HA:

- PostgreSQL, Patroni và etcd trên ba DB node.
- HAProxy và PgBouncer trên máy proxy.
- Cấu hình mẫu, SQL kiểm tra và topology PostgreSQL.
- Tài liệu Word triển khai, vận hành và nghiệm thu riêng cho PostgreSQL.
- [`Checklist-PostgreSQL.xlsx`](PostgreSQL/Checklist-PostgreSQL.xlsx) dùng để theo dõi triển khai PostgreSQL.

## Kiến trúc tổng quát

- NFS cung cấp file qua NFS VIP cho client.
- PostgreSQL lưu PGDATA trên disk local của từng DB node và đồng bộ bằng replication.
- Patroni điều phối vai trò PostgreSQL qua etcd.
- HAProxy định tuyến tới primary; PgBouncer cung cấp endpoint cho ứng dụng.
- PostgreSQL không lưu PGDATA, backup hoặc WAL archive trên NFS trong phạm vi hiện tại.

## Thứ tự triển khai

1. Đọc README và topology trong thư mục tương ứng.
2. Kiểm tra inventory, IP, NIC và disk theo checklist Excel.
3. Triển khai NFS HA theo tài liệu trong `NFS/docs/`.
4. Triển khai PostgreSQL HA theo tài liệu trong `PostgreSQL/docs/`.
5. Thực hiện các bài kiểm thử và ghi kết quả vào checklist/evidence.

## Lưu ý

- Các file `.example` là template; thay `CHANGE_ME` bằng giá trị thực ở môi trường riêng.
- Không đưa mật khẩu, private key hoặc file secret thật lên repository.
- Không chạy lại thao tác format/bootstrap trên máy đã có dữ liệu.
- Backup và restore PostgreSQL chưa thuộc phạm vi của bộ bàn giao này.

Bộ hồ sơ được tách thành hai phần độc lập: NFS HA và PostgreSQL HA.
