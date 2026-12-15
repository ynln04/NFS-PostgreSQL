# Kiến trúc PostgreSQL HA

## 1. Phạm vi

Ba DB node Ubuntu chạy PostgreSQL, Patroni và etcd; một máy riêng chạy PgBouncer và HAProxy. Ứng dụng dùng một đầu mối qua PgBouncer, còn HAProxy chọn node đang là Primary. PGDATA nằm trên đĩa local của từng DB node. Thiết kế hiện tại không lưu PGDATA, backup hay WAL archive lên NFS. Backup và phục hồi sẽ được thiết kế, triển khai và nghiệm thu riêng.

## 2. Topology

```mermaid
flowchart TD
    APP["Ứng dụng / psql"] --> POOL["PgBouncer · 192.168.150.158:6432"]
    POOL --> PROXY["HAProxy · 127.0.0.1:5000"]
    PROXY -->|"SQL · TCP 5432"| P2["pg02 · Leader* · 192.168.150.156"]
    PROXY -.->|"GET /primary · 8008"| P1["pg01 · Sync Standby* · 192.168.150.155"]
    PROXY -.->|"GET /primary · 8008"| P2
    PROXY -.->|"GET /primary · 8008"| P3["pg03 · Replica* · 192.168.150.157"]
    P2 -->|"Streaming đồng bộ"| P1
    P2 -->|"Streaming bất đồng bộ"| P3
    P1 --- DCS["etcd · 3 thành viên · mạng VMnet2"]
    P2 --- DCS
    P3 --- DCS
```

\* Vai trò theo output ngày 14/12/2026; có thể đổi sau failover.

## 3. Inventory và mạng

| Thành phần | IP dịch vụ / VMnet8 | IP nội bộ / VMnet2 | Vai trò trong mô hình |
|---|---|---|---|
| `pg01` | `192.168.150.155` | `10.10.150.155` | PostgreSQL, Patroni, etcd |
| `pg02` | `192.168.150.156` | `10.10.150.156` | PostgreSQL, Patroni, etcd |
| `pg03` | `192.168.150.157` | `10.10.150.157` | PostgreSQL, Patroni, etcd |
| `pgbouncer` | `192.168.150.158` | — | PgBouncer và HAProxy cùng máy |

VMnet8 (NAT): `192.168.150.0/24`, gateway `192.168.150.2`. Trên DB node, `ens33` nối mạng dịch vụ; `ens37` nối VMnet2 (host-only) `10.10.150.0/24`, không có default gateway. Máy proxy dùng `ens33`.

| Luồng | Cổng / điểm kết nối |
|---|---|
| Ứng dụng → PgBouncer | `192.168.150.158:6432` |
| PgBouncer → HAProxy | `127.0.0.1:5000` trên cùng máy proxy |
| HAProxy → PostgreSQL | IP dịch vụ của Primary, TCP 5432 |
| HAProxy → Patroni | IP dịch vụ của từng DB node, TCP 8008, `GET /primary` |
| PostgreSQL streaming replication | IP nội bộ giữa các DB node, TCP 5432 |
| Patroni → etcd / etcd peer | IP nội bộ, TCP 2379 / TCP 2380 |

## 4. Luồng kết nối và dữ liệu

1. Ứng dụng kết nối `192.168.150.158:6432`. PgBouncer quản lý pool rồi chuyển kết nối tới HAProxy trên loopback.
2. HAProxy kiểm tra `GET /primary` trên cả ba DB node; chỉ backend trả HTTP 200 cho kiểm tra này được dùng cho kết nối tới Primary.
3. PostgreSQL ghi trên PGDATA local. Trong lab, XFS không tham gia luồng DB: mỗi DB node dùng đĩa dữ liệu 20 GB ext4, mount tại `/var/lib/postgresql`.
4. Primary gửi WAL qua streaming replication. Mẫu Patroni đặt synchronous mode strict với một standby đồng bộ; replica còn lại có thể chạy bất đồng bộ. Khi không còn standby đồng bộ đủ điều kiện, ghi có thể chờ thay vì tự hạ mức bảo vệ theo mẫu này.

## 5. Điều phối và failover

Patroni dùng etcd để lưu trạng thái cụm và khóa Leader. Cụm etcd ba thành viên cần đa số hai thành viên cho quyết định của cụm. Khi Patroni bầu Primary mới, HAProxy cập nhật tuyến theo health check; ứng dụng vẫn dùng cùng địa chỉ PgBouncer nhưng có thể phải kết nối lại. Máy proxy `.158` là một điểm lỗi đơn trong lab, không có proxy dự phòng hay VIP PostgreSQL trong hồ sơ này.

## 6. Trạng thái và nghiệm thu

Output cuối ngày 14/12/2026 ghi `pg02` Leader, `pg01` Sync Standby và `pg03` Replica; cả hai standby đang streaming. Qua `.158:6432` đã xác nhận kết nối và đọc bảng thử trên `pg02`. Chưa có kiểm thử ghi mới qua proxy hoặc mất nguồn DB node sau chuyển đổi. Khi nghiệm thu, kiểm tra vai trò bằng `patronictl list`, tình trạng etcd, khả năng ghi/đọc dữ liệu thử qua proxy và thời gian ứng dụng kết nối lại. Vai trò node có thể thay đổi.

## 7. Tài liệu liên quan

- [Triển khai PostgreSQL từng bước](docs/14-trien-khai-postgresql-chi-tiet.md) · [PgBouncer và HAProxy](docs/04-pgbouncer-haproxy.md) · [Cấu hình Patroni động mẫu](dynamic-final.yml.example)
- [Checklist Excel](Checklist-PostgreSQL.xlsx) · [Ma trận nghiệm thu](../test-matrix.csv) · [Biên bản 14/12](../20261214-ket-qua-chuyen-doi.md)
