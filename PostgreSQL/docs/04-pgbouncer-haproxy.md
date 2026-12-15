# PgBouncer và HAProxy trên .158

```bash
apt-get update
apt-get install -y haproxy pgbouncer postgresql-client-16 curl
```

Backup cấu hình package trước khi copy source. `PostgreSQL/proxy/haproxy.cfg` -> `/etc/haproxy/haproxy.cfg`.
Chạy `haproxy -c -f /etc/haproxy/haproxy.cfg` rồi enable/restart HAProxy.
GET http://DB_IP:8008/primary phải trả 200 trên primary,503 trên standby.
Backend standby DOWN do HTTP 503 là đúng với routing chỉ-primary, không kết luận replica hỏng.

Trên primary, mở psql bằng postgres peer, tạo role/database nếu chưa có:

```sql
CREATE ROLE lab_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
\password lab_app
CREATE DATABASE ha_lab OWNER lab_app;
```

Không chạy lại CREATE nếu role/database đã tồn tại. HBA trên cả ba Patroni có rule
`host ha_lab lab_app 192.168.150.158/32 scram-sha-256`, reload qua Patroni.
Copy PgBouncer ini; tạo userlist thật ngoài Git, owner root:postgres, mode 0640, điền đúng password lab_app.
Mẫu giữ cơ chế lab: plaintext secret trong file bảo vệ quyền, không đưa vào repository.

```bash
systemctl enable --now pgbouncer
psql -h 192.168.150.158 -p 6432 -U lab_app -d ha_lab -W \
  -c 'SELECT current_user, inet_server_addr(), pg_is_in_recovery();'
```

Kết quả đã xác nhận: endpoint .158:6432 trả IP của primary hiện tại, pg_is_in_recovery() = f và đọc/ghi thành công sau chuyển Leader.
