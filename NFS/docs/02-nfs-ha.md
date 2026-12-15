# NFS HA

## Thành phần và cấu hình

DRBD `nfsdata`, Protocol C, `allow-two-primaries no`, `auto-promote no`.
Pacemaker `nfs-ha` quản lý clone promotable `drbd_nfs-clone` và nhóm:

```text
fs_nfs -> nfs_server -> nfs_export -> vip_nfs
```

Colocation nhóm với DRBD Promoted, ordering promote trước start nhóm. Fencing luôn bật.
Nguồn đầy đủ theo từng bước: [runbook NFS thực tế](02a-nfs-runbook-thuc-te.md).

## Thứ tự triển khai mới

1. Tạo hai VM, hai NIC, disk riêng; xác minh IP/disk; thiết lập thời gian và hostname.
2. Cài DRBD/Pacemaker/Corosync/NFS; cấu hình firewall giữa peers và client.
3. Cài custom fence agent trên Linux và controller Windows; điền host.example.json,
   kiểm tra đúng owner/process visibility; xác thực SSH host key.
4. Tạo cluster, bật STONITH, đăng ký fence-master/fence-slave; kiểm thử tắt đúng VM hai chiều.
5. Chỉ trên disk mới: tạo DRBD metadata, initial sync; tạo XFS duy nhất trên DRBD Primary.
6. Tạo data/nfs-state, UID/GID 2000, SELinux labels; bàn giao DRBD/mount cho Pacemaker.
7. Tạo resource, constraints qua CIB offline; verify trước push; export fsid = 0 qua VIP.
8. Mount NFSv4.1 hard từ client; ghi/fsync/đọc lại; thử lỗi từng node và tái gia nhập.

## Kiểm tra vận hành

```bash
pcs status --full
drbdadm status nfsdata
ip -4 -br address
findmnt --mountpoint /srv/nfs-ha
exportfs -v
```

Node standby không mount `/srv/nfs-ha`; `df /srv/nfs-ha` có thể hiển thị root filesystem,
không phải disk DRBD. Không tạo thư mục dữ liệu trên standby lúc chưa mount.
Export thực tế `/srv/nfs-ha/data`, clientspec `192.168.150.0/24`, fsid=0,
rw/sync/root_squash/no_subtree_check. Client mount `.200:/`, không `.200:/srv/nfs-ha/data`.

## Fencing và SELinux

Source fencing trong `NFS/fencing` lấy từ bộ chia sẻ 2.1; không phải agent vendor-certified.
Không tự động bật `OwnerAndVisibilityVerified`; phải kiểm tra phiên SSH nhìn đúng VM.
Quyền SSH Windows admin vẫn rộng hơn allowlist trong controller.
SELinux giữ Enforcing; domain `drbd_t` được cấu hình permissive theo thiết lập lab đã triển khai.
