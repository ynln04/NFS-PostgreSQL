# Kiểm soát restart dịch vụ HA khi Ubuntu cập nhật

## Mục tiêu và kết quả thực hiện

Ngày 14/12/2026, người triển khai đã áp dụng trên pg01, pg02 và pg03. Output chi tiết pg01 xác nhận cấu hình; người triển khai xác nhận pg02/pg03 cho kết quả giống nhau. Output needrestart -r l được cung cấp từ pg03, kèm xác nhận cả ba máy giống nhau.

Giữ cập nhật bảo mật tự động và cơ chế failover của Patroni. Chặn đường restart tự động qua needrestart đối với Patroni, etcd và PostgreSQL; tắt tự reboot bởi unattended-upgrades. Đây không phải cam kết mọi cập nhật đều không gây gián đoạn: script cài package có thể restart dịch vụ trực tiếp.

Phiên bản quan sát trên cả ba node: needrestart 3.6-7ubuntu4.6; unattended-upgrades 2.9.1+nmu4ubuntu1. Hook APT gọi apt-pinvoke -m u. Không sửa hook hoặc tắt cập nhật bảo mật.

## 1. Tạo ngoại lệ needrestart trên từng DB node

Chạy bằng root, lần lượt pg01, pg02, pg03. Đây là cấu hình đã áp dụng; khi tái dựng mới mới cần tạo lại. Nếu file đã có nội dung tùy chỉnh, lưu bản sao và đối chiếu trước khi ghi đè.

```bash
hostname
install -d -m 0755 /etc/needrestart/conf.d
cat > /etc/needrestart/conf.d/99-postgresql-ha.conf <<'EOF'
# Restart HA services manually during planned maintenance.
$nrconf{override_rc}{qr(^patroni\.service$)} = 0;
$nrconf{override_rc}{qr(^etcd\.service$)} = 0;
$nrconf{override_rc}{qr(^postgresql(?:@.*)?\.service$)} = 0;
EOF
chmod 0644 /etc/needrestart/conf.d/99-postgresql-ha.conf
perl -c /etc/needrestart/conf.d/99-postgresql-ha.conf
```

Kỳ vọng syntax OK. Giữ nguyên cấu hình mặc định; các rule chỉ bổ sung vào override_rc. Không restart Patroni/etcd và không cần daemon-reload để áp dụng file này.

## 2. Tắt tự reboot do unattended-upgrades

```bash
cat > /etc/apt/apt.conf.d/99-ha-no-auto-reboot <<'EOF'
Unattended-Upgrade::Automatic-Reboot "false";
EOF
chmod 0644 /etc/apt/apt.conf.d/99-ha-no-auto-reboot
```

Thiết lập này không chặn reboot do người quản trị hoặc tác vụ khác. Không thay đổi APT::Periodic::Unattended-Upgrade "1".

## 3. Kiểm tra cấu hình và cụm

```bash
cat /etc/needrestart/conf.d/99-postgresql-ha.conf
apt-config dump | grep -E 'APT::Periodic::Unattended-Upgrade|Unattended-Upgrade::Automatic-Reboot'
systemctl is-active patroni etcd
patronictl -c /etc/patroni/config.yml list
needrestart -r l
```

Kỳ vọng cập nhật tự động vẫn là 1, Automatic-Reboot false, hai service active. Chữ l thường là chế độ chỉ liệt kê; không dùng -r a để kiểm thử. Kết quả đã gửi: kernel up-to-date; mục Services to be restarted không có dịch vụ; chỉ unattended-upgrades.service nằm trong danh sách deferred. Không cần chạy lệnh restart được in trong danh sách đó để hoàn tất bước này.

Việc không liệt kê dịch vụ HA lúc kiểm tra chưa chứng minh ngoại lệ đã được thử dưới một đợt cập nhật mới. Đã xác nhận cấu hình và cú pháp; chưa chạy thử cập nhật gây restart sau thay đổi.

## 4. Bảo trì sau khi hoãn restart

Dịch vụ đang chạy có thể còn dùng thư viện cũ sau khi package đã cập nhật. Cần bố trí cửa sổ bảo trì để restart và áp dụng đầy đủ bản vá, không hoãn vô thời hạn.

Kiểm tra vai trò hiện tại và quorum trước mỗi thao tác. Bảo trì một standby mỗi lần; đợi streaming, lag 0 và etcd healthy trước node tiếp theo. Nếu cần bảo trì Leader, switchover sang Sync Standby khỏe đã bảo trì xong rồi mới xử lý Leader cũ. Không restart đồng thời các thành viên etcd; strict synchronous mode có thể làm ghi chờ trong lúc thiếu standby phù hợp. Với cập nhật package HA, lập kế hoạch riêng vì maintainer script có thể restart trực tiếp, ngoài needrestart.

## Nguồn đối chiếu

Ngoại lệ override_rc và chính sách cập nhật: [Ubuntu Server — Automatic updates](https://ubuntu.com/server/docs/how-to/software/automatic-updates/). Kết quả thực tế dựa trên output người triển khai cung cấp ngày 14/12/2026.
