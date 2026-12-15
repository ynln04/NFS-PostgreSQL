# PostgreSQL HA

[Kiến trúc, inventory và topology](kien-truc.md)

- [Tổng quan triển khai](docs/03-postgresql-ha.md), [hướng dẫn chi tiết](docs/14-trien-khai-postgresql-chi-tiet.md), [kiểm soát restart Ubuntu](docs/20-kiem-soat-restart-ubuntu.md).
- [HAProxy và PgBouncer](docs/04-pgbouncer-haproxy.md), [HAProxy mẫu](proxy/haproxy.cfg), [SQL kiểm tra](sql/verify.sql).
- Dùng các phần **C–E** trong [checklist chung](../17-step-by-step-checklist.md); [Checklist Excel](Checklist-PostgreSQL.xlsx) nằm trong thư mục này. [Ma trận nghiệm thu](../test-matrix.csv) dùng chung.
- PGDATA trên đĩa local. Backup/restore chưa thuộc bộ bàn giao này.

## Topology

[Xem sơ đồ PostgreSQL trong tài liệu kiến trúc](kien-truc.md#2-topology).
