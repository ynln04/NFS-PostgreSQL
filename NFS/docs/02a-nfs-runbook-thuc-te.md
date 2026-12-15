# NFS HA — runbook triển khai thực tế (nguồn ngày 09/12/2026)

> Hồ sơ tái dựng, không phải script chạy hàng loạt. Lệnh bootstrap/format chỉ dành disk mới đã xác minh trống. Tài liệu mới ngày 12/12 và log mới được ưu tiên khi có khác biệt.


Cluster nfs-ha đã phục vụ NFSv4 qua VIP 192.168.150.200. Đã kiểm thử chuyển node có kế hoạch, mất nguồn một VM và cô lập hai NIC của node Active. Người triển khai xác nhận VM master tự Powered Off khi bị cô lập mạng; client tiếp tục ghi trên mount cũ. Hai node đã trở lại Online, dữ liệu UpToDate/UpToDate.

Đây là hướng dẫn tái dựng theo cấu hình thực tế và biên bản kết quả thu trên VM. Không chạy lại các lệnh khởi tạo disk, cluster hoặc tạo resource trên hệ thống đã hoàn tất. Các mục triển khai mới ghi rõ máy thực hiện; mục 2.10 dành cho vận hành hệ thống hiện có.


## 1. Kiến trúc và cấu hình đã xác nhận

DRBD đồng bộ mức block bằng Protocol C. Chỉ một node Primary và chỉ một XFS được mount. Pacemaker quản lý theo thứ tự DRBD promote → filesystem → NFS server → export → VIP; dừng theo thứ tự ngược. Tên nfsmaster/nfsslave là hostname, không khóa vai trò Active/Standby.

[Thiết kế DRBD và tích hợp Pacemaker — LINBIT](https://linbit.com/drbd-user-guide/drbd-guide-9_0-en/)

| Thành phần | Giá trị thực tế |
| --- | --- |
| nfsmaster | ens160: 192.168.150.152/24; ens224: 10.10.150.152/24 |
| nfsslave | ens160: 192.168.150.154/24; ens224: 10.10.150.154/24 |
| Gateway / DNS | 192.168.150.2 qua ens160; ens224 không default route |
| VMnet8 / VMnet2 | Client/NAT: 192.168.150.0/24; replication: 10.10.150.0/24 |
| DHCP / VIP | Pool đã đổi .210–.250; server IP manual; VIP 192.168.150.200/24 |
| Disk mỗi VM | OS /dev/nvme0n1 60 GB; disk riêng /dev/nvme0n2 20 GB |
| Dữ liệu | /dev/drbd0 → /srv/nfs-ha; data và nfs-state là thư mục con |
| Windows host | 192.168.150.1; tài khoản SSH WINDOWS_USER, identity WINDOWS_HOST\WINDOWS_USER |
| Client Ubuntu | 22.04.1 LTS; ens33 192.168.150.143/24 qua DHCP; gateway .2 |
| Tài khoản dữ liệu | nfsuser, UID/GID 2000 trên hai server và Ubuntu |
| Trạng thái cuối | nfsslave Active/Primary; nfsmaster Secondary; cả hai UpToDate |

Hai VM trên cùng máy Windows không bảo vệ mất host, mất điện host hoặc hỏng storage vật lý chung. Fencing Workstation là agent tùy biến cho lab, không phải chứng nhận production. HA không thay thế backup.

| Phần mềm | Phiên bản quan sát |
| --- | --- |
| OS ban đầu | AlmaLinux 9.5; không khẳng định toàn OS đã nâng lên minor mới |
| Kernel đang chạy | 5.14.0-741.29.1.el9_9.x86_64 |
| DRBD ELRepo | kmod-drbd9x 9.3.5-1.el9_9.elrepo; drbd9x-utils 9.36.1-1.el9.elrepo |
| Cluster | pcs 0.11.12-2.el9; Pacemaker 2.1.11-1.el9; Corosync 3.1.10-3.el9_9 |
| NFS / agents | nfs-utils 2.5.4-45.el9; resource-agents 4.10.0-130.el9_9.3.alma.1 |
| Workstation | 17.6.4 build 24832109 |

## 2. Chuẩn bị hai máy AlmaLinux

Chỉ triển khai mới. Trong Workstation, gắn mỗi VM một disk 20 GB riêng và NIC thứ hai vào VMnet2. Dùng console khi đổi IP; không thay VIP vào NetworkManager.

```text
# Cả hai node: khảo sát trước khi ghi disk
hostnamectl --static
ip -4 -br address
ip -4 route
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,MOUNTPOINTS
wipefs -n /dev/nvme0n2
findmnt -rn -S /dev/nvme0n2
```

Lab xác nhận disk mới không có partition, chữ ký hoặc mount. Nếu kiểm tra mới có dữ liệu, dừng; không dùng wipefs -a hay mkfs -f. OS nằm trên nvme0n1, không thao tác phá hủy lên disk này.

```text
# nfsmaster; trên nfsslave đổi .152 thành .154
nmcli con mod ens160 ipv4.method manual \
  ipv4.addresses 192.168.150.152/24 \
  ipv4.gateway 192.168.150.2 ipv4.dns 192.168.150.2
nmcli con up ens160
# Chỉ tạo profile nếu chưa có; không tạo trùng Wired connection 1.
nmcli con mod "Wired connection 1" connection.id ha-repl \
  ipv4.method manual ipv4.addresses 10.10.150.152/24 \
  ipv4.gateway "" ipv4.dns "" ipv4.never-default yes \
  ipv6.method disabled
nmcli con up ha-repl
```

Trên slave dùng 10.10.150.154/24. Kiểm tra ping qua ens224 và default route vẫn qua ens160. Sửa /etc/hosts trên cả hai máy, bỏ entry trùng; chỉ ánh xạ hostname cluster về mạng client:

```text
192.168.150.152 nfsmaster
192.168.150.154 nfsslave
```

```text
# Cả hai node: chỉ tạo user/group nếu UID/GID chưa được dùng
getent passwd 2000
getent group 2000
groupadd -g 2000 nfsuser
useradd -u 2000 -g nfsuser -M -s /sbin/nologin nfsuser
id nfsuser
```

Nếu đã có nfsuser thì bỏ lệnh tạo. Lab đã đổi tên từ nfsapp bằng usermod -l nfsuser nfsapp và groupmod -n nfsuser nfsapp; không tạo lại UID/GID 2000.

## 3. Gói, module và firewall

Cả hai node dùng BaseOS, AppStream, Extras, HighAvailability và ELRepo. Cài ELRepo 9 theo hướng dẫn chính thức, giữ kiểm tra chữ ký. Gói của repo thay đổi theo thời điểm; các phiên bản ở mục 1 là bằng chứng lab, không phải cam kết repo luôn cung cấp đúng bản đó.

[Repository ELRepo và khóa ký](https://elrepo.org/wiki/doku.php?id=start)

```text
dnf install -y dnf-plugins-core
dnf config-manager --set-enabled highavailability
dnf install -y pcs pacemaker corosync resource-agents \
  nfs-utils xfsprogs chrony firewalld openssh-clients \
  python3 policycoreutils-python-utils iputils
# Sau khi thêm repo ELRepo 9 theo nguồn chính thức:
dnf --refresh info kmod-drbd9x drbd9x-utils
dnf install --assumeno kmod-drbd9x drbd9x-utils
dnf install -y kmod-drbd9x drbd9x-utils
```

Dry-run lab cho thấy cần kernel mới; đã cài và reboot cả hai trước khi dựng cluster. Sau reboot kiểm tra đúng kernel và IP. Không áp dụng reboot đồng loạt vào cluster đang phục vụ.

```text
uname -r
modprobe drbd
modinfo -F version drbd
drbdadm --version
systemctl enable --now pcsd chronyd firewalld
passwd hacluster
pcs resource describe ocf:linbit:drbd
pcs resource describe ocf:heartbeat:nfsserver
```

Đặt mật khẩu hacluster trên hai node cho bước auth; không ghi password vào tài liệu. Agent nfsserver đã xác nhận có nfs_server_scope. Hai NIC ở zone public. Chạy trên cả hai node:

```text
for peer in 192.168.150.152 192.168.150.154 \
            10.10.150.152 10.10.150.154; do
  firewall-cmd --permanent --zone=public --add-rich-rule="rule family=ipv4 source address=$peer service name=high-availability accept"
done
for peer in 10.10.150.152 10.10.150.154; do
  firewall-cmd --permanent --zone=public --add-rich-rule="rule family=ipv4 source address=$peer port port=7789 protocol=tcp accept"
done
firewall-cmd --permanent --zone=public --add-rich-rule='rule family=ipv4 source address=192.168.150.0/24 port port=2049 protocol=tcp accept'
firewall-cmd --reload
```

## 4. Fencing Windows Workstation

Windows chạy OpenSSH Server, sshd Running/Automatic. Controller C:\NfsHa\Invoke-NfsVmPower.ps1 nhận health/status/off/on; agent /usr/sbin/fence_workstation_ssh gọi controller qua SSH. Cần cả hai file tùy biến đã cung cấp trong thư mục fencing của bộ lab, không thay bằng fence_vmware_soap dành cho hạ tầng khác.

PowerShell trên Windows, không chạy các lệnh này trong Bash:

```text
whoami
& 'F:\Program Files (x86)\VMware\VMware Workstation\vmrun.exe' -T ws list
Get-CimInstance Win32_Process -Filter "Name='vmware-vmx.exe'" | Select-Object ProcessId,CommandLine | Format-List
Get-Service sshd
```

Đã kiểm tra qua SSH rằng tài khoản WINDOWS_USER nhìn thấy đầy đủ hai VM và command line. Cấu hình host.json được thay bằng [mẫu đã loại định danh](../fencing/host.example.json); điền owner và VMX thực trước khi kiểm thử:

Lưu ý tên thư mục slave thực tế là nsf slave, còn file là nfs slave.vmx. Chỉ đặt OwnerAndVisibilityVerified=true sau khi kiểm tra quyền nhìn process và vmrun trong chính phiên SSH. Controller đối chiếu cả danh sách vmrun và process trước khi trả on/off; lỗi hoặc trạng thái mâu thuẫn phải trả thất bại.

```text
# Cả hai Linux node: tạo key riêng, không ghi đè key đã có
install -d -m 700 /root/.ssh
if [ ! -e /root/.ssh/nfs-ha-host ]; then
  ssh-keygen -t ed25519 -f /root/.ssh/nfs-ha-host -N ''
fi
cat /root/.ssh/nfs-ha-host.pub
```

Thêm hai public key vào C:\ProgramData\ssh\administrators_authorized_keys, bảo toàn key cũ. ACL chỉ SYSTEM và Administrators theo hướng dẫn Microsoft. Không đưa private key vào DOCX. Local account cần đúng owner VM; dùng login WINDOWS_USER, không dùng WINDOWS_HOST\WINDOWS_USER từ SSH Linux trong lab này.

[Windows OpenSSH public key và ACL](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_keymanagement)

```text
# Lần đầu: so fingerprint với console Windows trước khi nhập yes
ssh -i /root/.ssh/nfs-ha-host -o IdentitiesOnly=yes \
  -o BatchMode=no -o StrictHostKeyChecking=ask WINDOWS_USER@192.168.150.1 whoami
# Sau khi đã tin cậy host key:
ssh -i /root/.ssh/nfs-ha-host -o IdentitiesOnly=yes \
  -o BatchMode=yes -o StrictHostKeyChecking=yes WINDOWS_USER@192.168.150.1 whoami
# Agent đã copy vào /root trên từng node:
install -o root -g root -m 0755 /root/fence_workstation_ssh \
  /usr/sbin/fence_workstation_ssh
restorecon -v /usr/sbin/fence_workstation_ssh
pcs stonith describe fence_workstation_ssh
fence_workstation_ssh --action monitor --ipaddr 192.168.150.1 \
  --login WINDOWS_USER --identity-file /root/.ssh/nfs-ha-host \
  --known-hosts /root/.ssh/known_hosts
echo $?
```

Monitor đã trả 0 cả hai máy. Health/status của controller trả ok/on/on; thử off hai chiều tắt đúng VM và trả 0. Không dùng StrictHostKeyChecking=no. Nếu key thay đổi, so fingerprint ở console máy đích, sao lưu known_hosts rồi mới xóa entry cũ bằng ssh-keygen -R.

## 5. Tạo cluster và đăng ký fencing

Chỉ nfsmaster, chỉ cluster mới. Hai node đã phân giải đúng tên và auth được:

```text
pcs host auth nfsmaster nfsslave -u hacluster
pcs cluster setup nfs-ha \
  nfsmaster addr=192.168.150.152 addr=10.10.150.152 \
  nfsslave addr=192.168.150.154 addr=10.10.150.154
pcs cluster start --all
pcs cluster enable --all
pcs property set stonith-enabled=true startup-fencing=true \
  stonith-action=off stonith-timeout=180s no-quorum-policy=stop
pcs resource defaults update resource-stickiness=200
corosync-cfgtool -s
pcs quorum status
```

Đã xác nhận hai link knet Connected, quorum Yes, flags 2Node Quorate WaitForAll. DC có thể là bất kỳ node nào; DC không quyết định node Primary. Fencing được đăng ký bằng hai resource fence-master và fence-slave.

```text
mkdir -p /root/nfs-ha-fencing
cd /root/nfs-ha-fencing
pcs cluster cib original.xml
cp -a original.xml fencing.xml
```

```text
pcs -f fencing.xml stonith create fence-master fence_workstation_ssh \
  ipaddr=192.168.150.1 login=WINDOWS_USER \
  identity_file=/root/.ssh/nfs-ha-host known_hosts=/root/.ssh/known_hosts \
  pcmk_host_list=nfsmaster pcmk_host_check=static-list pcmk_host_argument=plug \
  pcmk_off_timeout=150s pcmk_delay_base=15s op monitor interval=60s timeout=30s
pcs -f fencing.xml stonith create fence-slave fence_workstation_ssh \
  ipaddr=192.168.150.1 login=WINDOWS_USER \
  identity_file=/root/.ssh/nfs-ha-host known_hosts=/root/.ssh/known_hosts \
  pcmk_host_list=nfsslave pcmk_host_check=static-list pcmk_host_argument=plug \
  pcmk_off_timeout=150s op monitor interval=60s timeout=30s
```

```text
pcs -f fencing.xml constraint location fence-master avoids nfsmaster=INFINITY
pcs -f fencing.xml constraint location fence-slave avoids nfsslave=INFINITY
crm_verify -x fencing.xml -V
pcs cluster cib-push fencing.xml diff-against=original.xml
pcs status --full
```

Chỉ push nếu verify không lỗi. Dùng bản CIB mới cho mỗi giai đoạn, không tái dùng file cũ sau thay đổi khác. Kiểm thử dưới đây trước khi tạo workload; mỗi lần phải bật lại peer và đợi cả hai Online rồi mới thử chiều còn lại:

```text
# Trên master, tắt slave qua Pacemaker
pcs stonith fence nfsslave --off
pcs stonith history show nfsslave
# Sau khi slave đã bật lại và Online: chạy trên slave
pcs stonith fence nfsmaster --off
pcs stonith history show nfsmaster
```

Lab đã đạt cả hai chiều: exit 0 và đúng VM Powered Off. Fencing cần quyền quản trị host/hypervisor; chỉ SSH vào VM không đủ để bảo đảm tắt peer bị cô lập.

## 6. Tạo DRBD và XFS trên disk mới

Chỉ triển khai mới. Cả hai node: /etc/drbd.conf phải include "drbd.d/*.res"; handler .9.sh phải tồn tại. Dùng [nfsdata.res.example](../config/nfsdata.res.example), đối chiếu disk rồi lưu /etc/drbd.d/nfsdata.res giống nhau trên cả hai:

```text
# Cả hai node; disk đã được xác nhận trống ở mục 2
systemctl disable drbd.service
drbdadm dump nfsdata
drbdadm -d up nfsdata
sha256sum /etc/drbd.d/nfsdata.res
drbdadm create-md nfsdata
drbdadm up nfsdata
drbdadm cstate nfsdata
```

Chờ Connected ở cả hai; Inconsistent trên hai disk mới là bình thường trước lần sync đầu. Chỉ nfsmaster chạy lệnh bootstrap dưới đây, đúng một lần:

```text
drbdadm primary --force nfsdata
watch -n 2 drbdadm status nfsdata
```

Đợi disk và peer-disk đều UpToDate, hoàn tất đồng bộ trước khi tạo filesystem và đưa vào phục vụ.

```text
# Chỉ master Primary, sau khi cả hai UpToDate
wipefs -n /dev/drbd0
# Chỉ tiếp tục nếu chưa có filesystem và chưa mount
mkfs.xfs /dev/drbd0
mkdir -p /srv/nfs-ha
mount /dev/drbd0 /srv/nfs-ha
mkdir -p /srv/nfs-ha/data /srv/nfs-ha/nfs-state
chown nfsuser:nfsuser /srv/nfs-ha/data
chmod 2770 /srv/nfs-ha/data
```

Slave chỉ mkdir -p /srv/nfs-ha. Lần mkfs thử trên Secondary trong lab bị từ chối Read-only file system trước khi ghi; đã tạo XFS thành công duy nhất trên master. Không format backing disk /dev/nvme0n2, không mount Secondary, không thêm DRBD vào fstab. Lab không có NFS/rsync cũ cần migration.

## 7. SELinux và bàn giao storage cho Pacemaker

SELinux toàn hệ thống vẫn Enforcing. Trong lab agent drbd_t bị chặn quyền log, netlink và CIB khi chạy dưới Pacemaker, dù lệnh thủ công trước đó chạy được. Audit xác nhận AVC của drbd_t. Đã áp dụng ngoại lệ permissive riêng drbd_t trên hai node, rồi cleanup để cluster khởi động thành công. Đây là ngoại lệ lab còn tồn tại, không phải policy production đã hoàn thiện.

```text
# Cả hai node: ngoại lệ lab đã dùng
semanage permissive -a drbd_t
getenforce
semanage permissive -l
# Quy tắc nhãn lâu dài trên cả hai node
semanage fcontext -a -t var_t '/srv/nfs-ha'
semanage fcontext -a -t public_content_rw_t '/srv/nfs-ha/data(/.*)?'
semanage fcontext -a -e /var/lib/nfs /srv/nfs-ha/nfs-state
# Chỉ node đang mount filesystem:
restorecon -v /srv/nfs-ha
restorecon -Rv /srv/nfs-ha/data /srv/nfs-ha/nfs-state
```

Không lặp -a nếu rule đã tồn tại; kiểm tra rule trước khi sửa. Nhãn đúng là var_t, public_content_rw_t, var_lib_nfs_t. Không cần bật nfs_export_all_rw theo hướng dẫn cũ trong lab này. Trước production phải kiểm tra/cập nhật policy phù hợp, kiểm thử Enforcing cho DRBD rồi mới bỏ ngoại lệ bằng semanage permissive -d drbd_t trong cửa sổ bảo trì.

```text
# Master: bàn giao sau khi tạo filesystem xong
cd /root
sync
umount /srv/nfs-ha
drbdadm secondary nfsdata
# Cả hai node
drbdadm down nfsdata
mkdir -p /srv/nfs-ha
systemctl disable drbd.service
# Chỉ master
mkdir -p /root/nfs-ha-storage
cd /root/nfs-ha-storage
pcs cluster cib original.xml
cp -a original.xml storage.xml
```

```text
pcs -f storage.xml resource create drbd_nfs ocf:linbit:drbd \
  drbd_resource=nfsdata \
  op start interval=0s timeout=240s \
  op stop interval=0s timeout=100s \
  op promote interval=0s timeout=90s \
  op demote interval=0s timeout=90s \
  op monitor interval=29s timeout=20s role=Promoted \
  op monitor interval=31s timeout=20s role=Unpromoted
pcs -f storage.xml resource promotable drbd_nfs \
  promoted-max=1 promoted-node-max=1 \
  clone-max=2 clone-node-max=1 notify=true
pcs -f storage.xml resource create fs_nfs ocf:heartbeat:Filesystem \
  device=/dev/drbd0 directory=/srv/nfs-ha fstype=xfs \
  op start interval=0s timeout=60s \
  op stop interval=0s timeout=60s \
  op monitor interval=20s timeout=40s --group nfs_group
pcs -f storage.xml constraint colocation add \
  nfs_group with promoted drbd_nfs-clone INFINITY
pcs -f storage.xml constraint order \
  promote drbd_nfs-clone then start nfs_group
crm_verify -x storage.xml -V
pcs cluster cib-push storage.xml diff-against=original.xml
pcs status --full
```

Nếu gặp lỗi start, thu journalctl -u pacemaker và ausearch -m AVC,USER_AVC -ts boot -i. Chỉ sau khi xử lý nguyên nhân mới chạy pcs resource cleanup drbd_nfs trên một node. Không chmod 777 log, không tắt STONITH. Từ đây Pacemaker sở hữu DRBD và mount; không chạy primary/secondary/down thủ công.

## 8. NFSv4, export và VIP

Cả hai node: NFS server không enable độc lập; /etc/exports và exports.d trống trước khi cấu hình. Chỉnh bằng nfsconf, không thêm section trùng:

```text
cp -a /etc/nfs.conf /etc/nfs.conf.before-ha
nfsconf --set nfsd vers3 n
nfsconf --set nfsd vers4 y
nfsconf --set nfsd vers4.0 y
nfsconf --set nfsd vers4.1 y
nfsconf --set nfsd vers4.2 y
nfsconf --set nfsd tcp y
nfsconf --set nfsd udp n
nfsconf --set nfsd rdma n
nfsconf --dump
systemctl disable nfs-server
# Trên master, trước khi VIP được cluster sở hữu
arping -D -I ens160 -c 3 192.168.150.200
```

Lab không nhận phản hồi ARP và exit 0; DHCP đã loại VIP khỏi pool. Không gán VIP bằng nmcli. Chỉ master tạo CIB mới:

```text
mkdir -p /root/nfs-ha-service
cd /root/nfs-ha-service
pcs cluster cib original.xml
cp -a original.xml service.xml
pcs -f service.xml resource create nfs_server ocf:heartbeat:nfsserver \
  nfs_shared_infodir=/srv/nfs-ha/nfs-state \
  nfs_server_scope=192.168.150.200 nfs_no_notify=true \
  op start interval=0s timeout=120s \
  op stop interval=0s timeout=120s \
  op monitor interval=30s timeout=30s --group nfs_group
pcs -f service.xml resource create nfs_export ocf:heartbeat:exportfs \
  directory=/srv/nfs-ha/data clientspec=192.168.150.0/24 \
  options=rw,sync,root_squash,no_subtree_check fsid=0 \
  wait_for_leasetime_on_stop=true \
  op start interval=0s timeout=60s \
  op stop interval=0s timeout=180s \
  op monitor interval=30s timeout=30s --group nfs_group
pcs -f service.xml resource create vip_nfs ocf:heartbeat:IPaddr2 \
  ip=192.168.150.200 cidr_netmask=24 nic=ens160 \
  op start interval=0s timeout=30s \
  op stop interval=0s timeout=30s \
  op monitor interval=10s timeout=20s --group nfs_group
pcs -f service.xml resource config
pcs -f service.xml constraint config
crm_verify -x service.xml -V
pcs cluster cib-push service.xml diff-against=original.xml
```

Chỉ push sau verify thành công. --group có cảnh báo deprecation trên pcs hiện tại nhưng đã áp dụng thành công. Nhóm theo thứ tự fs_nfs, nfs_server, nfs_export, vip_nfs. nfs_server_scope ổn định phục vụ phục hồi NFSv4; shared state được bind mount vào /var/lib/nfs. Export đợi hết lease khi dừng có kế hoạch, nên stop timeout là 180s.

[Agent NFS server và shared state](https://manpages.ubuntu.com/manpages/tenacious/man7/ocf_heartbeat_nfsserver.7.html)

```text
# Node Active
pcs status --full
ip -4 -br address show ens160
exportfs -v
cat /proc/fs/nfsd/versions
ss -lnt 'sport = :2049'
findmnt -T /var/lib/nfs
```

Kết quả thực tế: -3 +4 +4.1 +4.2; TCP 2049 lắng nghe; export data có fsid=0/rw/root_squash; /var/lib/nfs từ /dev/drbd0[/nfs-state]. Chỉ node Active giữ VIP và mount.

## 9. Client Ubuntu và kết quả nghiệm thu

Ubuntu 22.04.1, IP 192.168.150.143, user/group 2000 ban đầu chưa có. Chạy trên client mới:

```text
apt update
apt install -y nfs-common
groupadd -g 2000 nfsuser
useradd -u 2000 -g nfsuser -M -s /usr/sbin/nologin nfsuser
mkdir -p /mnt/nfs-ha
mount -t nfs -o vers=4.1,proto=tcp,hard \
  192.168.150.200:/ /mnt/nfs-ha
findmnt /mnt/nfs-ha
nfsstat -m
```

Client mount qua VIP và đường dẫn :/ vì fsid=0. Không dùng soft để che thời gian gián đoạn. Quyền ghi theo UID/GID 2000, root client bị root_squash. Client đã mount và kiểm tra đọc/ghi qua VIP.

```text
runuser -u nfsuser -- sh -c '
set -e
testdir=$(mktemp -d /mnt/nfs-ha/client-test.XXXXXX)
printf "NFS HA test from Ubuntu\n" > "$testdir/hello.txt"
sync
sha256sum "$testdir/hello.txt"
printf "Test directory: %s\n" "$testdir"
' 
```

Thư mục thực tế: /mnt/nfs-ha/client-test.HMNmIT. File hello.txt dài 24 byte, UID/GID 2000:2000; hash giữ nguyên qua các bài test:

```text
b8546eaf3d57138d284fa1d144737998762fbdd2f2a5986c3417eb5e1de1ba6f
```

Vòng ghi dùng trong kiểm thử: chạy trên client, giữ nguyên mount. Thay đường dẫn thư mục nếu tái dựng; dùng file riêng cho mỗi bài. Dòng WRITE OK xuất hiện sau sync -f thành công, nhưng timestamp bên trong file được lấy trước thao tác ghi.

```text
runuser -u nfsuser -- bash -c '
set -e
file=$(mktemp /mnt/nfs-ha/client-test.HMNmIT/probe.XXXXXX)
echo "Test file: $file"
i=1
while true; do
  printf "%s sequence=%s\n" "$(date -Is)" "$i" >> "$file"
  sync -f "$file"
  printf "WRITE OK sequence=%s completed=%s\n" "$i" "$(date -Is)"
  i=$((i + 1))
  sleep 2
done
' 
```

| Bài thử ngày 09/12/2026 | Bằng chứng và kết quả |
| --- | --- |
| Fencing hai chiều | Controller và Pacemaker tắt đúng VM, exit 0; cả hai hướng được xác nhận. |
| Đọc/ghi ban đầu | Mount NFSv4.1 hard; ghi bằng UID 2000; file xuất hiện trên server. |
| Chuyển có kế hoạch | pcs resource move nfs_group nfsslave --wait=300 thành công. VIP/mount/Primary sang slave, constraint move tự gỡ; client ghi tiếp, hash giữ nguyên. |
| Power Off slave Active | Master tự fencing, lịch sử 20:45:18 +07:00, client=pacemaker-controld. Master tiếp quản; log crash-test sequence 1–36, hash giữ nguyên. Slave trở lại Secondary UpToDate. |
| Cô lập master Active | Ngắt Connected cả NIC VMnet8 và VMnet2 của master; không Power Off thủ công. Slave tự fencing lúc 20:51:33 +07:00. Người triển khai xác nhận master tự Powered Off trong Workstation. |
| Client sau cô lập mạng | network-test.edvMie tiếp tục ghi sequence 16–30 trong đoạn log đã gửi, mount cũ giữ nguyên; checksum hello.txt không đổi. |
| Master quay lại | Nối lại NIC và bật master: master Secondary, slave Primary; hai node Online, UpToDate/UpToDate; không Failed Resource Actions. |
| Ràng buộc bảo vệ | drbd-fence-by-handler-nfsdata-drbd_nfs-clone xuất hiện khi mất peer; đã tự gỡ sau resync, xác nhận bằng pcs constraint config --full. |

Log slave hiển thị -05:00, master +07:00 và Ubuntu UTC. Ví dụ 08:51:33 -05:00 tương ứng 20:51:33 +07:00. Khác timezone hiển thị không tự chứng minh lệch đồng hồ; chronyd đã hoạt động.

## 10. Cách diễn tập và vận hành sau bàn giao

```text
# Kiểm tra thường xuyên, trên node còn hoạt động
pcs status --full
pcs constraint config --full
pcs stonith history show
drbdadm status nfsdata
ip -4 -br address
findmnt /srv/nfs-ha
# Chuyển có kế hoạch sang slave (đổi tên đích nếu cần)
pcs resource move nfs_group nfsslave --wait=300
```

Dùng pcs điều khiển cluster; không tự mount Secondary, primary --force, chạy lại create-md hoặc bật drbd.service/nfs-server độc lập. Giữ nguyên STONITH. Khi lỗi, lưu log trước, sửa nguyên nhân rồi cleanup đúng resource. Không tự xóa constraint drbd-fence-by-handler để ép failover.

Bài mất nguồn: bật vòng ghi trên client; Power Off đúng VM Active trong Workstation, không Suspend. Theo dõi node còn lại tự fencing rồi phục vụ. Chỉ bật lại node lỗi sau khi peer ổn định; đợi resync UpToDate/UpToDate.

Bài mất mạng: kiểm tra hai bản UpToDate, bật vòng ghi; ngắt Connected hai NIC của đúng VM Active (giữ Connect at power on). Giữ Windows host, node còn lại và client hoạt động; không ngắt VMnet hoặc adapter Windows. Xác nhận VM cô lập tự Powered Off, peer tiếp quản và client ghi tiếp. Sau đó nối lại NIC trước khi bật lại VM. Không tự promote khi bài test chưa phục hồi.

Nếu quá 5 phút chưa phục hồi, lưu pcs status --full, pcs stonith history show <node>, journalctl -u pacemaker và trạng thái DRBD, không cleanup hay bật lại node bị cô lập tùy ý. Tránh thử lỗi tiếp khi chỉ còn một bản dữ liệu hoạt động.

## Source bổ sung

- [DRBD](../config/nfsdata.res.example)
- [Fencing controller](../fencing/Invoke-NfsVmPower.ps1)
- [Host config mẫu](../fencing/host.example.json)
- CIB resource/STONITH: các khối lệnh trong runbook; không có CIB export live kèm theo.
