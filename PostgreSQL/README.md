# PostgreSQL HA

Hồ sơ riêng của cụm PostgreSQL HA với Patroni, etcd, HAProxy và PgBouncer.

## Tài liệu

- [Kiến trúc, inventory và topology](docs/kien-truc.md)
- [Tổng quan triển khai](docs/03-postgresql-ha.md)
- [Hướng dẫn chi tiết](docs/14-trien-khai-postgresql-chi-tiet.md)
- [HAProxy và PgBouncer](docs/04-pgbouncer-haproxy.md)
- [Kiểm soát restart Ubuntu](docs/20-kiem-soat-restart-ubuntu.md)
- [Checklist Excel](docs/Checklist-PostgreSQL.xlsx)
- [Bộ tài liệu Word](tai-lieu-word/)

## Cấu hình và kiểm thử

- `pg01/`, `pg02/`, `pg03/`: cấu hình từng DB node.
- `proxy/`: HAProxy và PgBouncer.
- `sql/`: SQL kiểm tra.
- `systemd/`: override cho etcd và Patroni.

## Topology

Xem sơ đồ trong [tài liệu kiến trúc](docs/kien-truc.md).

PostgreSQL lưu PGDATA trên disk local từng node và replication qua Patroni. Backup/restore chưa thuộc phạm vi bộ bàn giao này.
